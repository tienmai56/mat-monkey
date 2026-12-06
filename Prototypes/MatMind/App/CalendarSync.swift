import AuthenticationServices
import CryptoKit
import EventKit
import Foundation
import Observation
import Security

/// One Mat Monkey session as it should appear on the member's calendar.
struct CalendarSyncEvent: Equatable {
    let sessionID: String
    let title: String
    let location: String
    let notes: String
    let start: Date
    let end: Date

    /// Changes whenever anything shown on the calendar changes, so unchanged events aren't rewritten.
    var fingerprint: String {
        [title, location, notes, String(start.timeIntervalSince1970), String(end.timeIntervalSince1970)]
            .joined(separator: "\u{1F}")
    }
}

enum CalendarProvider: String, CaseIterable {
    case apple, google

    var name: String { self == .apple ? "Apple Calendar" : "Google Calendar" }
    var detail: String { self == .apple ? "On this iPhone" : "Uses your Google account" }
}

/// Profile › Account › Add to my calendar. Keeps the sessions you host or joined on Apple
/// Calendar (EventKit) or Google Calendar (Calendar API), adding, moving and removing events
/// as plans change. Only events Mat Monkey created are ever touched.
@MainActor @Observable
final class CalendarSync {
    enum Status: Equatable {
        /// Off, or nothing to report yet.
        case idle
        /// Upcoming sessions currently on the calendar.
        case synced(Int)
        /// The member declined (or a profile restricts) calendar access in iOS Settings.
        case appleAccessOff
        /// Google picked but no account connected yet.
        case googleNotConnected
        /// This build has no Google client ID configured.
        case googleUnavailable
        case failed(String)
    }

    private(set) var isOn: Bool
    private(set) var provider: CalendarProvider
    private(set) var status: Status = .idle
    private(set) var connectingGoogle = false
    let accountID: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let apple: any AppleCalendarWriting
    @ObservationIgnored private let google: any GoogleCalendarWriting
    @ObservationIgnored private var connection: Task<Void, Never>?
    @ObservationIgnored private var latest: [CalendarSyncEvent]?
    @ObservationIgnored private var latestNow = Date()
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var pending = false

    private static let cleanupKey = "matmonkeys.calendarSync.pendingCleanup"
    private var prefix: String { "matmonkeys.calendarSync.\(accountID ?? "preview")" }
    private var onKey: String { "\(prefix).on" }
    private var providerKey: String { "\(prefix).provider" }
    private func recordsKey(_ provider: CalendarProvider) -> String { "\(prefix).records.\(provider.rawValue)" }
    var cleanupPending: Bool {
        guard let accountID else { return false }
        return (defaults.stringArray(forKey: Self.cleanupKey) ?? []).contains(accountID)
    }

    /// `GoogleCalendarClientID` in Info.plist: an iOS OAuth client from Google Cloud with the Calendar API enabled.
    static var googleClientID: String? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GoogleCalendarClientID") as? String,
              !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return id
    }

    init(defaults: UserDefaults = .standard, accountID: String? = nil,
         apple: (any AppleCalendarWriting)? = nil, google: (any GoogleCalendarWriting)? = nil) {
        self.defaults = defaults
        self.accountID = accountID
        self.apple = apple ?? AppleCalendarWriter()
        self.google = google ?? GoogleCalendarWriter(clientID: Self.googleClientID, accountID: accountID)
        let prefix = "matmonkeys.calendarSync.\(accountID ?? "preview")"
        isOn = accountID != nil && defaults.bool(forKey: "\(prefix).on")
        provider = CalendarProvider(rawValue: defaults.string(forKey: "\(prefix).provider") ?? "") ?? .apple
        status = isOn ? currentBlocker() ?? .idle : .idle
    }

    /// Old accounts retain only removal work and their own token until cleanup succeeds.
    /// Never load their sessions or enable sync when retrying this work.
    static func retryPendingCleanup(excluding accountID: String?, defaults: UserDefaults = .standard) async {
        guard !retryingCleanup else { return }
        retryingCleanup = true
        defer { retryingCleanup = false }
        for owner in defaults.stringArray(forKey: cleanupKey) ?? [] where owner != accountID {
            await CalendarSync(defaults: defaults, accountID: owner).signOut()
        }
    }

    private static var retryingCleanup = false
    private static var cleaningAccounts = Set<String>()

    func waitForPendingWork() async { await running?.value }

    private func markCleanup(_ pending: Bool) {
        guard let accountID else { return }
        var owners = Set(defaults.stringArray(forKey: Self.cleanupKey) ?? [])
        if pending { owners.insert(accountID) } else { owners.remove(accountID) }
        defaults.set(Array(owners).sorted(), forKey: Self.cleanupKey)
    }

    // MARK: Settings

    func setOn(_ on: Bool) {
        guard accountID != nil else { return }
        if on, cleanupPending {
            enqueue { await self.finishCleanup() }
            return
        }
        guard on != isOn else { return }
        isOn = on
        defaults.set(on, forKey: onKey)
        if on {
            status = currentBlocker() ?? .idle
            if provider == .apple, apple.accessStatus == .notDetermined {
                Task { @MainActor in
                    _ = await apple.requestAccess()
                    schedule()
                }
            } else {
                schedule()
            }
        } else {
            status = .idle
            markCleanup(true)
            enqueue { await self.finishCleanup(disconnectGoogle: false) }
        }
    }

    /// Switching moves upcoming sessions: they leave the old calendar and join the new one.
    func choose(_ newProvider: CalendarProvider) {
        guard newProvider != provider else { return }
        let old = provider
        provider = newProvider
        defaults.set(newProvider.rawValue, forKey: providerKey)
        guard isOn else { return }
        status = currentBlocker() ?? .idle
        enqueue { await self.removeUpcoming(from: old) }
        if newProvider == .apple, apple.accessStatus == .notDetermined {
            Task { @MainActor in
                _ = await apple.requestAccess()
                schedule()
            }
        } else {
            schedule()
        }
    }

    var googleConnected: Bool { google.isConnected }
    var googleCleanupNeedsConnection: Bool { cleanupPending && !loadRecords(.google).isEmpty && !google.isConnected }

    /// Runs Google's sign-in in the system browser sheet, then syncs.
    func connectGoogle(_ authenticate: @escaping (URL, String) async throws -> URL) {
        guard accountID != nil, isOn || cleanupPending else { return }
        guard !connectingGoogle else { return }
        guard google.clientID != nil else { status = .googleUnavailable; return }
        connectingGoogle = true
        connection = Task { @MainActor in
            defer { connectingGoogle = false }
            do {
                try await google.connect(authenticate)
                try Task.checkCancellation()
                status = .idle
                if cleanupPending {
                    enqueue { await self.finishCleanup() }
                } else {
                    schedule()
                }
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                status = currentBlocker() ?? .idle
            } catch {
                status = .failed("Couldn't connect Google Calendar. Try again.")
            }
        }
    }

    /// Back from iOS Settings: access may have changed while the app was away.
    func refreshAccess() {
        if cleanupPending {
            enqueue { await self.finishCleanup() }
            return
        }
        guard isOn else { return }
        schedule()
    }

    // MARK: Sessions

    /// The member's upcoming plans from the latest server snapshot.
    func update(_ events: [CalendarSyncEvent], now: Date = Date()) {
        // Feed-only revisions can arrive several times during one foreground refresh.
        if isOn, !cleanupPending, case .synced = status, latest == events,
           (0..<60).contains(now.timeIntervalSince(latestNow)) { return }
        latest = events
        latestNow = now
        if cleanupPending {
            enqueue { await self.finishCleanup() }
            return
        }
        guard isOn else { return }
        schedule()
    }

    /// Signing out takes this account's upcoming sessions off the calendar and turns sync off,
    /// so the next person to sign in on this phone starts clean.
    func prepareForSignOut() {
        guard accountID != nil else { return }
        latest = nil
        isOn = false
        defaults.set(false, forKey: onKey)
        status = .idle
        markCleanup(true)
        queued.removeAll()
        pending = false
        connection?.cancel()
        running?.cancel()
    }

    func signOut() async {
        guard accountID != nil else { return }
        prepareForSignOut()
        await running?.value
        running = nil
        await finishCleanup()
    }

    private func finishCleanup(disconnectGoogle: Bool = true) async {
        guard let accountID, !Self.cleaningAccounts.contains(accountID) else { return }
        Self.cleaningAccounts.insert(accountID)
        defer { Self.cleaningAccounts.remove(accountID) }
        for provider in CalendarProvider.allCases { await removeUpcoming(from: provider) }
        guard CalendarProvider.allCases.allSatisfy({ loadRecords($0).isEmpty }) else {
            status = .failed("Some sessions still need to be removed from your calendar. We'll retry when you're online.")
            return
        }
        if disconnectGoogle { await google.disconnect() }
        markCleanup(false)
        status = .idle
    }

    // MARK: Work queue

    @ObservationIgnored private var queued: [() async -> Void] = []

    private func enqueue(_ job: @escaping () async -> Void) {
        queued.append(job)
        start()
    }

    private func schedule() {
        pending = true
        start()
    }

    /// One pass at a time; a change mid-pass runs another pass after it.
    private func start() {
        guard running == nil else { return }
        running = Task { @MainActor in
            while !Task.isCancelled, !queued.isEmpty || pending {
                if !queued.isEmpty {
                    let job = queued.removeFirst()
                    await job()
                    continue
                }
                pending = false
                await reconcile()
            }
            running = nil
        }
    }

    private func currentBlocker() -> Status? {
        switch provider {
        case .apple:
            switch apple.accessStatus {
            case .denied, .restricted, .writeOnly: return .appleAccessOff
            default: return nil
            }
        case .google:
            if google.clientID == nil { return .googleUnavailable }
            return google.isConnected ? nil : .googleNotConnected
        }
    }

    @MainActor
    private func reconcile() async {
        guard isOn, !cleanupPending, let events = latest else { return }
        if let blocker = currentBlocker() { status = blocker; return }
        if provider == .apple, !apple.hasAccess { status = .appleAccessOff; return }

        let target = provider
        // Retry a failed removal from the previous provider after a calendar switch.
        for previous in CalendarProvider.allCases where previous != target {
            await removeUpcoming(from: previous)
        }
        var records = loadRecords(target)
        var failed = CalendarProvider.allCases.contains { $0 != target && !loadRecords($0).isEmpty }
        let wanted = Set(events.map(\.sessionID))

        for event in events {
            guard !Task.isCancelled, isOn, provider == target else { break }
            let record = records[event.sessionID]
            if record?.fingerprint == event.fingerprint { continue }
            if target == .google, record == nil {
                // Persist the deterministic ID before I/O: cancellation can hide a successful insert.
                records[event.sessionID] = CalendarRecord(eventID: GoogleCalendarWriter.eventID(for: event.sessionID),
                                                         fingerprint: "", start: event.start)
                saveRecords(records, target)
            }
            do {
                let eventID: String
                switch target {
                case .apple: eventID = try apple.upsert(event, existingID: record?.eventID)
                case .google: eventID = try await google.upsert(event)
                }
                records[event.sessionID] = CalendarRecord(eventID: eventID, fingerprint: event.fingerprint, start: event.start)
            } catch GoogleCalendarError.disconnected {
                saveRecords(records, target)
                status = .googleNotConnected
                return
            } catch {
                failed = true
            }
        }

        // Sessions that left your plans: cancelled, declined or left. Remove the ones still
        // ahead; ones that already happened stay on the calendar as history.
        for (sessionID, record) in records where !wanted.contains(sessionID) {
            guard !Task.isCancelled, isOn, provider == target else { break }
            if record.start > latestNow {
                do {
                    switch target {
                    case .apple: try apple.remove(eventID: record.eventID)
                    case .google: try await google.remove(eventID: record.eventID)
                    }
                    records[sessionID] = nil
                } catch {
                    failed = true
                }
            } else {
                records[sessionID] = nil
            }
        }

        saveRecords(records, target)
        guard isOn, provider == target else { return }
        status = failed ? .failed("Couldn't update your calendar. We'll try again soon.") : .synced(events.count)
    }

    @MainActor
    private func removeUpcoming(from target: CalendarProvider) async {
        var records = loadRecords(target)
        let now = Date()
        for (sessionID, record) in records {
            guard record.start > now else { records[sessionID] = nil; continue }
            do {
                switch target {
                case .apple:
                    guard apple.hasAccess else { continue }
                    try apple.remove(eventID: record.eventID)
                case .google:
                    guard google.isConnected else { continue }
                    try await google.remove(eventID: record.eventID)
                }
                records[sessionID] = nil
            } catch {
                // Keep the record so a later pass can retry.
            }
        }
        saveRecords(records, target)
    }

    // MARK: Records

    private struct CalendarRecord: Codable {
        var eventID: String
        var fingerprint: String
        var start: Date
    }

    private func loadRecords(_ provider: CalendarProvider) -> [String: CalendarRecord] {
        guard let data = defaults.data(forKey: recordsKey(provider)),
              let records = try? JSONDecoder().decode([String: CalendarRecord].self, from: data) else { return [:] }
        return records
    }

    private func saveRecords(_ records: [String: CalendarRecord], _ provider: CalendarProvider) {
        if records.isEmpty { defaults.removeObject(forKey: recordsKey(provider)); return }
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: recordsKey(provider)) }
    }
}

// MARK: - Apple Calendar

private enum CalendarSyncError: Error { case noCalendar }

/// EventKit needs full access to find and update events it added earlier.
@MainActor
protocol AppleCalendarWriting: AnyObject {
    var accessStatus: EKAuthorizationStatus { get }
    var hasAccess: Bool { get }
    func requestAccess() async -> Bool
    func upsert(_ draft: CalendarSyncEvent, existingID: String?) throws -> String
    func remove(eventID: String) throws
}

@MainActor
private final class AppleCalendarWriter: AppleCalendarWriting {
    private let store = EKEventStore()

    var accessStatus: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }
    var hasAccess: Bool { accessStatus == .fullAccess }

    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    func upsert(_ draft: CalendarSyncEvent, existingID: String?) throws -> String {
        let existing = existingID.flatMap { store.event(withIdentifier: $0) }
        let event = existing ?? EKEvent(eventStore: store)
        if existing == nil {
            guard let calendar = store.defaultCalendarForNewEvents else { throw CalendarSyncError.noCalendar }
            event.calendar = calendar
            event.addAlarm(EKAlarm(relativeOffset: -3600))
        }
        event.title = draft.title
        event.location = draft.location.isEmpty ? nil : draft.location
        event.notes = draft.notes
        event.startDate = draft.start
        event.endDate = draft.end
        try store.save(event, span: .thisEvent, commit: true)
        return event.eventIdentifier
    }

    func remove(eventID: String) throws {
        // Already deleted in the Calendar app: nothing left to do.
        guard let event = store.event(withIdentifier: eventID) else { return }
        try store.remove(event, span: .thisEvent, commit: true)
    }
}

// MARK: - Google Calendar

private enum GoogleCalendarError: Error {
    case notConfigured
    case disconnected
    case badResponse(Int)
}

/// Google Calendar API with OAuth 2.0 for installed apps (PKCE, no client secret).
/// Scope is limited to events; the refresh token lives in the Keychain.
@MainActor
protocol GoogleCalendarWriting: AnyObject {
    var clientID: String? { get }
    var isConnected: Bool { get }
    func connect(_ authenticate: (URL, String) async throws -> URL) async throws
    func disconnect() async
    func upsert(_ draft: CalendarSyncEvent) async throws -> String
    func remove(eventID: String) async throws
}

@MainActor
final class GoogleCalendarWriter: GoogleCalendarWriting {
    let clientID: String?
    private var accessToken: String?
    private var expiry = Date.distantPast
    private let keychain: KeychainItem
    private let session: URLSession
    private static let scope = "https://www.googleapis.com/auth/calendar.events"
    private static let api = "https://www.googleapis.com/calendar/v3/calendars/primary/events"

    init(clientID: String?, accountID: String?, session: URLSession = .shared) {
        self.clientID = clientID
        self.session = session
        keychain = KeychainItem(service: "com.matmonkey.calendarSync.google", account: accountID ?? "preview")
    }

    var isConnected: Bool { keychain.read() != nil }

    /// Google's iOS clients redirect to the reversed client ID.
    private var redirect: (scheme: String, uri: String)? {
        guard let clientID else { return nil }
        let scheme = clientID.split(separator: ".").reversed().joined(separator: ".")
        return (scheme, "\(scheme):/oauthredirect")
    }

    func connect(_ authenticate: (URL, String) async throws -> URL) async throws {
        guard let clientID, let redirect else { throw GoogleCalendarError.notConfigured }
        let verifier = try Self.randomVerifier()
        let state = try Self.randomVerifier()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var auth = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        auth.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirect.uri),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Self.scope),
            .init(name: "state", value: state),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "prompt", value: "consent"),
        ]
        let callback = try await authenticate(auth.url!, redirect.scheme)
        try Task.checkCancellation()
        let returned = URLComponents(url: callback, resolvingAgainstBaseURL: false)
        guard callback.scheme == redirect.scheme, callback.path == "/oauthredirect",
              returned?.queryItems?.first(where: { $0.name == "state" })?.value == state,
              let code = returned?.queryItems?.first(where: { $0.name == "code" })?.value else {
            throw GoogleCalendarError.badResponse(0)
        }
        let tokens = try await tokenRequest([
            "client_id": clientID, "code": code, "code_verifier": verifier,
            "grant_type": "authorization_code", "redirect_uri": redirect.uri,
        ])
        guard let refresh = tokens["refresh_token"] as? String else { throw GoogleCalendarError.badResponse(0) }
        try Task.checkCancellation()
        try keychain.write(refresh)
        store(tokens)
    }

    func disconnect() async {
        if let token = keychain.read() ?? accessToken,
           var revoke = URLComponents(string: "https://oauth2.googleapis.com/revoke") {
            revoke.queryItems = [.init(name: "token", value: token)]
            var request = URLRequest(url: revoke.url!)
            request.timeoutInterval = 15
            request.httpMethod = "POST"
            _ = try? await session.data(for: request)
        }
        keychain.delete()
        accessToken = nil
        expiry = .distantPast
    }

    /// Event IDs come from the session, so a retry updates the same event instead of adding another.
    static func eventID(for sessionID: String) -> String {
        "mm" + Data(sessionID.utf8).map { String(format: "%02x", $0) }.joined()
    }

    func upsert(_ draft: CalendarSyncEvent) async throws -> String {
        let id = Self.eventID(for: draft.sessionID)
        let formatter = ISO8601DateFormatter()
        let zone = TimeZone.current.identifier
        let body: [String: Any] = [
            "id": id,
            "status": "confirmed",
            "summary": draft.title,
            "location": draft.location,
            "description": draft.notes,
            "start": ["dateTime": formatter.string(from: draft.start), "timeZone": zone],
            "end": ["dateTime": formatter.string(from: draft.end), "timeZone": zone],
            "reminders": ["useDefault": false, "overrides": [["method": "popup", "minutes": 60] as [String: Any]]] as [String: Any],
        ]
        let json = try JSONSerialization.data(withJSONObject: body)
        // PUT revives an event the member deleted earlier; 404 means it never existed.
        let (_, update) = try await send("PUT", "\(Self.api)/\(id)", body: json)
        if update.statusCode == 404 {
            let (_, insert) = try await send("POST", Self.api, body: json)
            guard (200..<300).contains(insert.statusCode) else { throw GoogleCalendarError.badResponse(insert.statusCode) }
        } else if !(200..<300).contains(update.statusCode) {
            throw GoogleCalendarError.badResponse(update.statusCode)
        }
        return id
    }

    func remove(eventID: String) async throws {
        let (_, response) = try await send("DELETE", "\(Self.api)/\(eventID)", body: nil)
        guard (200..<300).contains(response.statusCode) || response.statusCode == 404 || response.statusCode == 410 else {
            throw GoogleCalendarError.badResponse(response.statusCode)
        }
    }

    private func send(_ method: String, _ url: String, body: Data?, retried: Bool = false) async throws -> (Data, HTTPURLResponse) {
        let bearer = try await token()
        var request = URLRequest(url: URL(string: url)!)
        request.timeoutInterval = 15
        request.httpMethod = method
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GoogleCalendarError.badResponse(0) }
        if http.statusCode == 401, !retried {
            accessToken = nil
            return try await send(method, url, body: body, retried: true)
        }
        return (data, http)
    }

    private func token() async throws -> String {
        if let accessToken, expiry > Date().addingTimeInterval(60) { return accessToken }
        guard let clientID else { throw GoogleCalendarError.notConfigured }
        guard let refresh = keychain.read() else { throw GoogleCalendarError.disconnected }
        do {
            let tokens = try await tokenRequest(["client_id": clientID, "refresh_token": refresh, "grant_type": "refresh_token"])
            store(tokens)
        } catch GoogleCalendarError.badResponse(let code) where code == 400 || code == 401 {
            // Revoked from the Google account page, or expired: ask to connect again.
            keychain.delete()
            throw GoogleCalendarError.disconnected
        }
        guard let accessToken else { throw GoogleCalendarError.disconnected }
        return accessToken
    }

    private func store(_ tokens: [String: Any]) {
        accessToken = tokens["access_token"] as? String
        let seconds = (tokens["expires_in"] as? Double) ?? (tokens["expires_in"] as? Int).map(Double.init) ?? 3600
        expiry = Date().addingTimeInterval(seconds)
    }

    private func tokenRequest(_ form: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.timeoutInterval = 15
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = form
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GoogleCalendarError.badResponse(code)
        }
        return json
    }

    private static func randomVerifier() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { throw GoogleCalendarError.badResponse(Int(status)) }
        return Data(bytes).base64URL
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// A single generic-password Keychain entry, readable after the first unlock.
private struct KeychainItem {
    let service: String
    let account: String

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ value: String) throws {
        delete()
        var q = query
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw GoogleCalendarError.badResponse(Int(status)) }
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - App model

extension AppModel {
    /// Sessions you host or said yes to that haven't happened yet: the same plans
    /// the Next session widget shows, written the way the calendar event reads.
    func calendarSyncEvents(now: Date = Date()) -> [CalendarSyncEvent] {
        upcoming
            .filter { s in
                (s.organizer == "me" || s.status(of: "me") == .going)
                    && !isCompleted(s)
                    && !s.people.contains { $0.id == "me" && $0.attended }
            }
            .compactMap { s -> CalendarSyncEvent? in
                let start = startDate(of: s)
                guard start > now else { return nil }
                var seen = Set<String>()
                let partners = ([s.organizer] + s.going)
                    .filter { $0 != "me" && seen.insert($0).inserted }
                    .map { person($0).firstName }
                    .filter { !$0.isEmpty }
                var lines = [partners.isEmpty ? "Solo training" : "Training with \(Self.calendarNameList(partners))"]
                let focus = s.focusItems.map(\.title).filter { !$0.isEmpty }
                if !focus.isEmpty { lines.append("Working on: \(focus.joined(separator: ", "))") }
                if let note = s.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty { lines.append(note) }
                lines.append("Added by Mat Monkey")
                return CalendarSyncEvent(
                    sessionID: s.id, title: "BJJ · \(s.title)", location: s.gym,
                    notes: lines.joined(separator: "\n\n"), start: start,
                    end: start.addingTimeInterval(Self.widgetSessionLength))
            }
    }

    /// Called after each live refresh. Demo sessions never reach a real calendar.
    func syncCalendar(now: Date = Date()) {
        guard isLive, calendarSnapshotReady else { return }
        calendarSync.update(calendarSyncEvents(now: now), now: now)
    }

    /// "Sarah", "Sarah & Alex", "Sarah, Alex & Priya".
    static func calendarNameList(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " & " + names.last!
    }
}
