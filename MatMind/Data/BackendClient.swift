import Foundation
import Security
import AuthenticationServices
import CryptoKit
import SwiftUI
import SwiftData

struct BackendConfiguration {
    let url: URL
    let key: String
    static var configured: BackendConfiguration? {
        guard let string = Bundle.main.object(forInfoDictionaryKey: "SupabaseURL") as? String,
              let url = URL(string: string), url.scheme == "https", url.host != nil,
              let key = Bundle.main.object(forInfoDictionaryKey: "SupabasePublishableKey") as? String,
              !key.isEmpty, !key.contains("$("), !string.contains("example") else { return nil }
        return BackendConfiguration(url: url, key: key)
    }
}
struct CloudCredential: Codable, Equatable, Sendable {
    var access_token: String
    var refresh_token: String
    var user: CloudUser
    var expires_at: TimeInterval? = nil

    /// Old Keychain records kept only the user ID. Their token still carries the
    /// account email for display; these locally decoded claims never authorize requests.
    var accountEmail: String? { user.email ?? (tokenClaims?["email"] as? String) }

    private var tokenClaims: [String: Any]? {
        let parts = access_token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    func needsRefresh(at date: Date = Date()) -> Bool {
        // Older Keychain sessions predate expires_at. Read exp only to schedule
        // refresh; the server still validates the token and all authorization.
        let expiration = expires_at ?? (tokenClaims?["exp"] as? TimeInterval)
        return expiration.map { $0 <= date.timeIntervalSince1970 + 60 } ?? false
    }
}
struct CloudUser: Codable, Equatable, Sendable {
    var id: String
    var email: String? = nil
    var phone: String? = nil
    var phone_confirmed_at: String? = nil
    var created_at: String? = nil

    var confirmedE164Phone: String? {
        guard phone_confirmed_at != nil, let phone else { return nil }
        let digits = phone.filter(\.isNumber)
        return digits.isEmpty ? nil : "+" + digits
    }

    var createdAt: Date? {
        guard let created_at else { return nil }
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return precise.date(from: created_at) ?? ISO8601DateFormatter().date(from: created_at)
    }
}
struct SocialRow: Codable, Identifiable, Equatable {
    var values: [String: ArchiveValue]
    init(values: [String: ArchiveValue]) { self.values = values }
    var id: String { text("id").isEmpty ? [text("session_id"),text("post_id"),text("user_id"),text("friendship_id")].joined(separator:":") : text("id") }
    init(from decoder: Decoder) throws { values = try decoder.singleValueContainer().decode([String: ArchiveValue].self) }
    func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(values) }
    func text(_ key: String) -> String { values[key]?.string ?? "" }
    /// Match feed_page's (published_at, id) descending cursor, including ties.
    static func newestPostFirst(_ first: SocialRow, _ second: SocialRow) -> Bool {
        let a = first.date("published_at") ?? .distantPast
        let b = second.date("published_at") ?? .distantPast
        return a == b ? first.id > second.id : a > b
    }
    func flag(_ key: String) -> Bool { values[key] == .bool(true) }
    func number(_ key: String) -> Int { if case .number(let n) = values[key] { return Int(n) }; return 0 }
    func date(_ key: String) -> Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text(key)) ?? ISO8601DateFormatter().date(from: text(key))
    }
}
struct OpenMatBoardRows: Decodable {
    var cancelled: [SocialRow]? = nil
    var admin: Bool
    var mine: [SocialRow]
    var live: [SocialRow]
    var review: [SocialRow]
    var home_city: String? = nil
    var alerts: Bool? = nil
}
struct MobileTrainingHistory: Decodable {
    let training_days: [SocialRow]
    let shared_session_ids: [String]
}
struct MobilePrivateHistory: Decodable {
    let private_reflections_available: Bool?
    let bad_habit_removal_available: Bool?
    let bad_habits: [SocialRow]?
    let private_reflections: [SocialRow]?
    let bad_habit_check_ins: [SocialRow]?
    let quick_log_habit_check_ins: [SocialRow]?
}

struct SocialSnapshot: Codable, Equatable {
    var training_history_deferred: Bool?
    var private_history_deferred: Bool?
    var mobile_latency_v1: Bool? = nil
    var session_media_available: Bool? = nil
    var participant_photos_available: Bool? = nil
    var participant_photo_comments_available: Bool? = nil
    var session_photo_comments_available: Bool? = nil
    var photo_comments: [SocialRow]? = nil
    /// Notes left when declining, scoped by the server: organizers get their guests', guests their own.
    var decline_notes: [SocialRow]? = nil
    /// Owner-only post-training reflections. Optional so pre-migration caches decode.
    var private_reflections_available: Bool? = nil
    var bad_habit_removal_available: Bool? = nil
    var bad_habits: [SocialRow]? = nil
    var private_reflections: [SocialRow]? = nil
    var bad_habit_check_ins: [SocialRow]? = nil
    var quick_log_habit_check_ins: [SocialRow]? = nil
    var quick_logs: [SocialRow]? = nil
    /// Optional rollout fields. A present `available` flag with nil techniques means
    /// this account has not migrated its device cache to the server yet.
    var quick_log_day_available: Bool? = nil
    var quick_log_details_available: Bool? = nil
    var quick_log_techniques: [SocialRow]? = nil
    var log_matches: [SocialRow]? = nil
    var training_days: [SocialRow]? = nil
    var shared_session_ids: [String]? = nil
    var rhythm_sessions: [RhythmSession]? = nil
    var server_time: String?
    var profiles: [SocialRow] = [], friendships: [SocialRow] = [], sessions: [SocialRow] = []
    var participants: [SocialRow] = [], posts: [SocialRow] = [], tags: [SocialRow] = []
    var likes: [SocialRow] = [], comments: [SocialRow] = [], credits: [SocialRow] = []
    var media: [SocialRow] = [], notifications: [SocialRow] = []
    /// Optional so caches saved before goal sharing still decode.
    var shared_goals: [SocialRow]? = nil, goal_shares: [SocialRow]? = nil
    /// Friends' open plans have their own limit, so discovery cannot crowd out your schedule.
    var activity_sessions: [SocialRow]? = nil
    var training_invitations: [SocialRow]? = nil
    /// Read-only pending invitation details. Older backends may send only title and venue.
    var invitation_previews: [SocialRow]? = nil
    /// Optional so older caches still decode. `circle`: people who share a training partner
    /// with you (`id`, `mutual` partner ids). `follows`: who you follow.
    var circle: [SocialRow]? = nil, follows: [SocialRow]? = nil
}

@Model final class CachedSocialState {
    @Attribute(.unique) var owner: String
    var payload: Data
    init(owner: String, payload: Data) { self.owner = owner; self.payload = payload }
}
@Model final class LocalSocialDraft {
    @Attribute(.unique) var key: String
    var payload: Data
    init(key: String, payload: Data) { self.key = key; self.payload = payload }
}

struct CloudError: LocalizedError {
    let message: String
    /// HTTP status and the server's machine-readable code, when the error came from a response.
    var status: Int? = nil
    var code: String? = nil
    /// The saved sign-in can't be renewed; the member has to sign in again.
    var sessionExpired = false
    var errorDescription: String? { message }

    static let expired = CloudError(message: "Your sign-in expired. Sign in again to keep going.", sessionExpired: true)

    /// Supabase Auth's codes for a refresh token that is gone for good: revoked, already
    /// rotated (for example by a refresh whose response never arrived) or its session ended.
    static let deadRefreshCodes: Set<String> = ["refresh_token_not_found", "refresh_token_already_used", "session_not_found", "session_expired"]
}

enum CloudSignInError: LocalizedError, Equatable {
    case googleUnavailable, appleUnavailable, appleInterrupted, cancelled, invalidCallback, providerRejected

    var errorDescription: String? {
        switch self {
        case .googleUnavailable: "Google sign-in is currently unavailable. Please try again later."
        case .appleUnavailable: "Apple sign-in is currently unavailable. Please try again later."
        case .appleInterrupted: "Apple couldn’t finish sign-in. Tap Continue with Apple and try once more."
        case .cancelled: "Sign-in was cancelled."
        case .invalidCallback: "Couldn’t finish Google sign-in. Please try again."
        case .providerRejected: "Google couldn’t complete sign-in. Please try again."
        }
    }
}

struct CloudAuthSettings: Decodable {
    let external: [String: Bool]

    func requireGoogle() throws {
        guard external["google"] == true else { throw CloudSignInError.googleUnavailable }
    }

    func requireApple() throws {
        guard external["apple"] == true else { throw CloudSignInError.appleUnavailable }
    }
}

enum GoogleOAuthCallback {
    static func authorizationCode(from url: URL) throws -> String {
        guard url.scheme == "matmind", url.host == "auth",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            throw CloudSignInError.invalidCallback
        }
        if let failure = items.first(where: { $0.name == "error" }) {
            if failure.value == "access_denied" { throw CloudSignInError.cancelled }
            throw CloudSignInError.providerRejected
        }
        let codes = items.filter { $0.name == "code" }
        guard codes.count == 1, let code = codes.first?.value,
              !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CloudSignInError.invalidCallback
        }
        return code
    }
}

actor BackendClient {
    private let configuration: BackendConfiguration?
    private let session: URLSession
    private let saveCredential: (Data) throws -> Void
    private let deleteCredential: () -> Void
    private var credential: CloudCredential?
    private var refreshTask: Task<Void, Error>?
    init(configuration: BackendConfiguration? = .configured, session: URLSession = .shared,
         loadCredential: () -> Data? = BackendClient.readKeychain,
         saveCredential: @escaping (Data) throws -> Void = BackendClient.saveKeychain,
         deleteCredential: @escaping () -> Void = { SecItemDelete(BackendClient.keychainQuery() as CFDictionary) }) {
        self.configuration = configuration
        self.session = session
        self.saveCredential = saveCredential
        self.deleteCredential = deleteCredential
        if let data = loadCredential() { credential = try? JSONDecoder().decode(CloudCredential.self, from: data) }
    }
    func identity() -> String? { credential?.user.id }
    func accountEmail() -> String? { credential?.accountEmail }
    /// Auth creation time gates month review eligibility.
    func accountCreatedAt() -> Date? { credential?.user.createdAt }
    func requireGoogleSignIn() async throws {
        let data = try await request(path: "auth/v1/settings", body: nil, authenticated: false)
        try JSONDecoder().decode(CloudAuthSettings.self, from: data).requireGoogle()
    }
    func requireAppleSignIn() async throws {
        let data = try await request(path: "auth/v1/settings", body: nil, authenticated: false)
        try JSONDecoder().decode(CloudAuthSettings.self, from: data).requireApple()
    }
    func signIn(provider: String, idToken: String, nonce: String) async throws -> String {
        let response = try await request(path: "auth/v1/token?grant_type=id_token", body: ["provider": provider, "id_token": idToken, "nonce": nonce], authenticated: false)
        try await accept(response)
        return credential!.user.id
    }
    func exchange(code: String, verifier: String) async throws {
        let response = try await request(path: "auth/v1/token?grant_type=pkce", body: ["auth_code":code,"code_verifier":verifier], authenticated:false)
        try await accept(response)
    }
    private func accept(_ data: Data) async throws {
        let candidate = try JSONDecoder().decode(CloudCredential.self, from: data)
        syncBaseline = nil; syncRequest = UUID()
        credential = candidate
        do {
            // Verify identity against the auth service rather than trusting a local ID.
            let verified = try await request(path:"auth/v1/user", body:nil)
            let user = try JSONDecoder().decode(CloudUser.self, from: verified)
            guard user.id == candidate.user.id else { throw CloudError(message:"Identity verification failed.") }
            var accepted = candidate
            accepted.user = user
            credential = accepted
            try saveCredential(JSONEncoder().encode(accepted))
        } catch { credential = nil; throw error }
    }
    func signOut() async {
        syncBaseline = nil; syncRequest = UUID()
        if let owner = credential?.user.id { try? FileManager.default.removeItem(at: Self.uploadReceiptDirectory(owner)) }
        _ = try? await request(path:"auth/v1/logout",body:[:])
        credential = nil
        SecItemDelete(Self.keychainQuery() as CFDictionary)
    }
    private struct SyncBaseline {
        let owner: String
        let sections: [String: Any]
        let versions: [String: String]
    }
    private var syncBaseline: SyncBaseline?
    private var syncRequest = UUID()
    private var recordedRestoration = false
    func snapshot() async throws -> SocialSnapshot {
        let owner = credential?.user.id
        let attempt = UUID()
        syncRequest = attempt
        var sections: [String: Any]?
        var versions: [String: String]?
        if let previous = syncBaseline, previous.owner == owner {
            var ids: [String: [String]] = [:]
            for key in ["posts", "sessions", "profiles", "media"] {
                ids[key] = (previous.sections[key] as? [[String: Any]])?.prefix(128).compactMap { $0["id"] as? String }
            }
            do {
                let delta = try await request(path: "rest/v1/rpc/mobile_sync", body: ["known": previous.versions, "known_rows": ids])
                if let envelope = try JSONSerialization.jsonObject(with: delta) as? [String: Any],
                   let changed = envelope["changed"] as? [String: Any], let dropped = envelope["dropped"] as? [String],
                   let next = envelope["versions"] as? [String: String] {
                    var merged = previous.sections
                    for key in dropped { merged.removeValue(forKey: key) }
                    // Each changed section replaces its previous authorized membership, including removals.
                    merged.merge(changed) { _, new in new }
                    sections = merged
                    versions = next
                }
            } catch let error as CloudError where error.status == 404 { /* A server rollback requires a fresh baseline. */ }
        }
        if sections == nil {
            let full = try await request(path: "rest/v1/rpc/snapshot", body: [:])
            sections = try JSONSerialization.jsonObject(with: full) as? [String: Any]
            versions = sections?.removeValue(forKey: "mobile_versions") as? [String: String]
        }
        guard let sections, credential?.user.id == owner else { throw CancellationError() }
        let latest = try JSONDecoder().decode(SocialSnapshot.self, from: JSONSerialization.data(withJSONObject: sections))
        if syncRequest == attempt {
            if let versions, let owner { syncBaseline = SyncBaseline(owner: owner, sections: sections, versions: versions) }
            else { syncBaseline = nil }
        }
        if !recordedRestoration {
            recordedRestoration = true
            await ProductTelemetry.shared.record("auth_succeeded", screen: "activity", properties: ["auth_mode": "restored", "auth_provider": "unknown"])
            Task { await self.flushTelemetry() }
        }
        return latest
    }
    static func rhythmPath(owner: String, from: Date, through: Date, offset: Int, pageSize: Int) -> String {
        let f = ISO8601DateFormatter()
        var parts = URLComponents()
        parts.path = "rest/v1/sessions"
        parts.queryItems = [
            URLQueryItem(name: "select", value: "id,starts_at,status,organizer,session_participants!inner(user_id,rsvp,attended)"),
            URLQueryItem(name: "session_participants.user_id", value: "eq." + owner),
            URLQueryItem(name: "session_participants.rsvp", value: "eq.going"),
            URLQueryItem(name: "status", value: "in.(planned,completed)"),
            URLQueryItem(name: "starts_at", value: "gte." + f.string(from: from)),
            URLQueryItem(name: "starts_at", value: "lte." + f.string(from: through)),
            URLQueryItem(name: "order", value: "starts_at.asc,id.asc"),
            URLQueryItem(name: "limit", value: String(pageSize)),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        return parts.string!
    }
    func rhythmSessions(owner: String, now: Date = Date(), pageSize: Int = 200) async throws -> [RhythmSession] {
        precondition(pageSize > 0)
        let firstDay = ProfileRhythmHistory(dates: [], now: now).weeks[0][0]
        var rows: [RhythmSession] = [], offset = 0
        while true {
            try Task.checkCancellation()
            let path = Self.rhythmPath(owner: owner, from: firstDay, through: now, offset: offset, pageSize: pageSize)
            let page = try JSONDecoder().decode([RhythmSession].self, from: await request(path: path, body: nil))
            rows += page
            if page.count < pageSize { return rows }
            offset += page.count
        }
    }
    private var telemetryFlushing = false
    func flushTelemetry() async {
        guard !telemetryFlushing else { return }
        telemetryFlushing = true
        defer { telemetryFlushing = false }
        if let pending = await ProductTelemetry.shared.pendingConsent(owner: credential?.user.id) {
            do {
                let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(pending)) as! [String: Any]
                _ = try await request(path: "rest/v1/rpc/telemetry_consent", body: body, authenticated: credential != nil)
                await ProductTelemetry.shared.acknowledgeConsent(pending)
            } catch { return } // Persist withdrawals until the next successful delivery.
        }
        // Bounded work on a foreground visit; failed batches stay on disk.
        for _ in 0..<10 {
            let batch = await ProductTelemetry.shared.batch(owner: credential?.user.id)
            guard !batch.isEmpty else { return }
            do {
                let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(batch))
                let data = try await request(path: "rest/v1/rpc/telemetry_ingest", body: ["batch": object], authenticated: credential != nil)
                struct Ack: Decodable { let accepted: [String] }
                let ack = try JSONDecoder().decode(Ack.self, from: data)
                guard !ack.accepted.isEmpty else { return }
                await ProductTelemetry.shared.acknowledge(ack.accepted)
            } catch { return } // Telemetry never presents an app error.
        }
    }
    func telemetryConsent(_ enabled: Bool) async {
        _ = await ProductTelemetry.shared.consent(enabled)
        if enabled { await ProductTelemetry.shared.lifecycle(active: true, screen: credential == nil ? "welcome" : "activity") }
        await flushTelemetry()
    }
    func command(_ operation: String, payload: [String: Any], key: UUID = UUID(), trainingReceipt: Bool = false, expectedOwner: String? = nil) async throws -> [String: ArchiveValue] {
        if let expectedOwner, credential?.user.id != expectedOwner { throw CloudError.expired }
        var telemetryContext: Any?
        let creatingQuickLog = operation == "create_quick_log" || (operation == "set_quick_log_day" && payload["tracked"] as? Bool == true)
        if creatingQuickLog || ["create_session", "create_past_session", "save_profile"].contains(operation),
           let context = await ProductTelemetry.shared.context(key: key, screen: creatingQuickLog ? "quick_log" : operation == "save_profile" ? "profile_setup" : "create") {
            telemetryContext = try JSONSerialization.jsonObject(with: JSONEncoder().encode(context))
        }
        let data: Data
        do {
            var arguments: [String: Any] = ["operation": operation, "payload": payload, "idempotency_key": key.uuidString]
            if let telemetryContext { arguments["context"] = telemetryContext }
            data = try await request(path: "rest/v1/rpc/" + (trainingReceipt ? "training_write" : telemetryContext == nil ? "command" : "telemetry_command"), body: arguments, expectedOwner: expectedOwner)
        } catch {
            if creatingQuickLog || ["create_session", "create_past_session"].contains(operation) {
                await ProductTelemetry.shared.record(operation == "create_session" ? "training_session_creation_failed" : "quick_log_failed", screen: operation == "create_session" ? "create" : "quick_log", properties: ["creation_attempt_id": key.uuidString.lowercased(), "error_code": ProductTelemetry.errorCode(error), "failure_stage": "server_request"])
                Task { await self.flushTelemetry() }
            }
            throw error
        }
        let result = try JSONDecoder().decode([String: ArchiveValue].self, from: data)
        if case .object(let failure)? = result["_telemetry_error"] {
            throw CloudError(message: failure["message"]?.string ?? "Could not save. Please try again.", code: failure["code"]?.string)
        }
        return result
    }
    func reserveGallery(_ items: [[String: Any]], owner: String) async throws -> [[String: ArchiveValue]] {
        guard credential?.user.id == owner else { throw CancellationError() }
        return try JSONDecoder().decode([[String: ArchiveValue]].self, from: await request(path: "rest/v1/rpc/reserve_media_batch", body: ["items": items]))
    }
    func feedCards(before: SocialRow) async throws -> [String: [SocialRow]] {
        let data = try await request(path: "rest/v1/rpc/feed_cards", body: [
            "before_time": before.text("published_at"), "before_id": before.id
        ])
        return try JSONDecoder().decode([String: [SocialRow]].self, from: data)
    }

    func markInboxRead(_ ids: [String]) async throws {
        _ = try await request(path: "rest/v1/rpc/read_inbox", body: ["ids": ids])
    }

    func feed(before: SocialRow) async throws -> [SocialRow] {
        let data = try await request(path:"rest/v1/rpc/feed_page",body:["before_time":before.text("published_at"),"before_id":before.id])
        return try JSONDecoder().decode([SocialRow].self,from:data)
    }
    /// Explicit username prefix lookup, including people outside the caller's circle.
    func searchUsernames(_ query: String) async throws -> [SocialRow] {
        try JSONDecoder().decode([SocialRow].self, from: await request(path:"rest/v1/rpc/search_usernames", body:["query":query]))
    }

    /// People who list the caller's home gym (Activity suggestions). Public profile card fields only.
    /// Free open mats for `city`, your own submissions and (admins) the review list.
    func openMatBoard(city: String) async throws -> OpenMatBoardRows {
        try JSONDecoder().decode(OpenMatBoardRows.self, from: await request(path:"rest/v1/rpc/open_mat_board", body:["city":city]))
    }
    /// A month in review › New topic. Sends last month's goal and session-goal lines;
    /// returns the one new topic, or nil when there isn't a clear one. Nothing is stored.
    func monthReviewTopic(_ entries: [[String: Any]]) async throws -> String? {
        let data = try await request(path: "functions/v1/month-review-topic", body: ["entries": entries])
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return object?["topic"] as? String
    }
    func gymMates() async throws -> [SocialRow] {
        try JSONDecoder().decode([SocialRow].self, from: await request(path:"rest/v1/rpc/gym_mates", body:[:]))
    }

    /// Contact suggestions: members whose confirmed number is among these E.164 numbers and
    /// who remain discoverable. Nothing sent here is stored.
    func matchContacts(_ phones: [String]) async throws -> [SocialRow] {
        try JSONDecoder().decode([SocialRow].self, from: await request(path:"rest/v1/rpc/match_contacts", body:["phones":phones]))
    }
    func contactDiscovery() async throws -> ContactDiscovery {
        try JSONDecoder().decode(ContactDiscovery.self, from: await request(path:"rest/v1/rpc/contact_discovery", body:[:]))
    }
    func setContactDiscovery(_ enabled: Bool) async throws -> ContactDiscovery {
        try JSONDecoder().decode(ContactDiscovery.self, from: await request(path:"rest/v1/rpc/set_contact_discovery", body:["enabled":enabled]))
    }
    /// Supabase Auth texts a code to confirm a new number for the signed-in account.
    func requestPhoneChange(_ phone: String) async throws {
        _ = try await request(path:"auth/v1/user", body:["phone":phone], method:"PUT")
    }
    /// Restores a phone that was confirmed before profile setup was interrupted.
    func confirmedPhone() async throws -> String? {
        let data = try await request(path:"auth/v1/user", body:nil)
        return try JSONDecoder().decode(CloudUser.self, from: data).confirmedE164Phone
    }
    /// Confirms the texted code. A fresh session in the response replaces the saved one.
    func verifyPhoneChange(_ phone: String, code: String) async throws {
        let data = try await request(path:"auth/v1/verify", body:["type":"phone_change","phone":phone,"token":code])
        if let fresh = try? JSONDecoder().decode(CloudCredential.self, from: data), fresh.user.id == credential?.user.id {
            try saveCredential(JSONEncoder().encode(fresh))
            credential = fresh
        }
    }

    /// Someone's training partners (profile rows), or nil when you can't see their list.
    func partners(of person: String) async throws -> [SocialRow]? {
        try JSONDecoder().decode([SocialRow]?.self, from: await request(path:"rest/v1/rpc/partners_of", body:["person":person]))
    }
    func trainingHistory() async throws -> MobileTrainingHistory {
        try JSONDecoder().decode(MobileTrainingHistory.self, from: await request(path: "rest/v1/rpc/mobile_training_history", body: [:]))
    }
    func privateHistory() async throws -> MobilePrivateHistory {
        try JSONDecoder().decode(MobilePrivateHistory.self, from: await request(path: "rest/v1/rpc/mobile_private_history", body: [:]))
    }
    func trainingDestination(_ id: String) async throws -> [String:[SocialRow]] {
        try JSONDecoder().decode([String:[SocialRow]].self, from: await request(path: "rest/v1/rpc/training_destination", body: ["target": id]))
    }
    func postDetails(_ id: String) async throws -> [String:[SocialRow]] {
        try JSONDecoder().decode([String:[SocialRow]].self,from:await request(path:"rest/v1/rpc/post_details",body:["post_id":id]))
    }
    func trainingMemoryPostID(_ sessionID: String) async throws -> String? {
        guard let id = UUID(uuidString: sessionID) else { return nil }
        let rows = try JSONDecoder().decode([SocialRow].self, from: await request(
            path: "rest/v1/posts?session_id=eq.\(id.uuidString.lowercased())&select=id&limit=1", body: nil))
        return rows.first?.id
    }
    func photoComments(media: String, beforeTime: String, beforeID: String) async throws -> [SocialRow] {
        try JSONDecoder().decode([SocialRow].self, from: await request(path: "rest/v1/rpc/session_photo_comment_page",
            body: ["target_media": media, "before_time": beforeTime, "before_id": beforeID]))
    }

    func comments(post: String, before: SocialRow) async throws -> [SocialRow] {
        try JSONDecoder().decode([SocialRow].self,from:await request(path:"rest/v1/rpc/comment_page",body:["target_post":post,"before_time":before.text("created_at"),"before_id":before.id]))
    }
    func upload(_ data: Data, objectKey: String, bucket: String = "session-photos", contentType: String = "image/jpeg") async throws {
        _ = try await request(path:"storage/v1/object/\(bucket)/" + objectKey, body:nil, bytes:data, contentType:contentType)
    }
    func upload(_ jpeg: Data, objectKey: String, owner: String, metadata: [String: Int]) async throws {
        guard credential?.user.id == owner else { throw CancellationError() }
        let header = try JSONEncoder().encode(metadata).base64EncodedString()
        _ = try await request(path: "storage/v1/object/session-photos/" + objectKey, body: nil, bytes: jpeg,
                              contentType: "image/jpeg", storageMetadata: header)
    }
    func download(key: String, bucket: String = "session-photos", owner: String, to target: URL) async throws {
        guard credential?.user.id == owner else { throw CancellationError() }
        _ = try await request(path: "storage/v1/object/authenticated/\(bucket)/" + key, body: nil, downloadTo: target)
    }
    /// Content-addressed objects survive interrupted shares and app restarts. Check
    /// Storage before sending bytes, including when the final response was lost.
    func uploadGoalAttachment(_ file: URL, owner: String) async throws -> String {
        guard credential?.user.id == owner else { throw CancellationError() }
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        var hash = SHA256()
        while let chunk = try reader.read(upToCount: 65536), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        let ext = file.pathExtension.lowercased()
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        let key = "\(owner.lowercased())/\(digest).\(ext)"
        let type = ["mov": "video/quicktime", "mp4": "video/mp4", "m4v": "video/x-m4v"][ext] ?? "image/jpeg"
        func alreadyUploaded() async throws -> Bool {
            do {
                _ = try await request(path: "storage/v1/object/info/goal-media/" + key, body: nil, expectedOwner: owner)
                return true
            } catch let error as CloudError where error.code == "NoSuchKey"
                || (error.status == 404 && error.code == nil)
                || (error.status == 400 && error.message.lowercased() == "object not found") {
                return false
            }
        }
        if try await alreadyUploaded() { return key }
        for attempt in 0...1 {
            do {
                try await upload(file: file, objectKey: key, contentType: type, owner: owner, bucket: "goal-media")
                return key
            } catch {
                try Task.checkCancellation()
                if (try? await alreadyUploaded()) == true { return key }
                guard attempt == 0, let interruption = error as? ResumableUploadInterruption,
                      interruption.canRetry else { throw error }
                // Reopen the saved transfer and ask Storage which bytes it received.
            }
        }
        throw URLError(.cannotCompleteRequest)
    }
    func upload(file: URL, objectKey: String, contentType: String, owner: String, bucket: String = "session-photos") async throws {
        guard credential?.user.id == owner else { throw CancellationError() }
        if contentType.hasPrefix("video/"), let length = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           length > Self.uploadChunkSize || (bucket == "goal-media" && length > 0) {
            do {
                if try await resumableUpload(file: file, objectKey: objectKey, contentType: contentType, owner: owner, length: length, bucket: bucket) { return }
            } catch let error as CloudError where [400, 409].contains(error.status ?? 0) {
                throw error
            } catch {
                throw ResumableUploadInterruption(underlying: error)
            }
        }
        _ = try await request(path: "storage/v1/object/\(bucket)/" + objectKey, body: nil,
                              contentType: contentType, method: "POST", file: file, expectedOwner: owner)
    }
    func image(key: String, bucket: String = "session-photos") async throws -> Data {
        try await request(path:"storage/v1/object/authenticated/\(bucket)/" + key, body:nil)
    }
    func deleteAccount() async throws {
        _ = try await request(path:"functions/v1/delete-account",body:[:])
        credential = nil; SecItemDelete(Self.keychainQuery() as CFDictionary)
    }

    private func refreshCredential(rejected: CloudCredential) async throws {
        guard credential == rejected else { return } // Another request already refreshed.
        if let refreshTask { return try await refreshTask.value }
        let task = Task {
            let data: Data
            do {
                data = try await request(path: "auth/v1/token?grant_type=refresh_token",
                                         body: ["refresh_token": rejected.refresh_token], authenticated: false, retry: false)
            } catch let error as CloudError where error.code.map(CloudError.deadRefreshCodes.contains) == true {
                // Retrying can't revive this token, and every later request would fail the same
                // way. End the session so the member signs in again instead of seeing "Request failed".
                if credential == rejected { credential = nil; deleteCredential() }
                throw CloudError.expired
            }
            let refreshed = try JSONDecoder().decode(CloudCredential.self, from: data)
            guard credential == rejected, refreshed.user.id == rejected.user.id else {
                throw CloudError(message: "Sign-in changed. Please try again.")
            }
            try saveCredential(JSONEncoder().encode(refreshed))
            credential = refreshed
        }
        refreshTask = task
        defer { refreshTask = nil }
        try await task.value
    }

    private static func needsAuthRetry(status: Int, path: String, data: Data) -> Bool {
        if status == 401 { return true }
        // Storage also uses legacy 400/403 responses for JWT failures. Do not
        // refresh on ordinary upload validation or row-level permission errors.
        guard path.hasPrefix("storage/v1/"), [400, 403].contains(status),
              let error = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        if error["code"] as? String == "InvalidJWT" || error["error"] as? String == "InvalidJWT" { return true }
        let message = (error["message"] as? String ?? "").lowercased()
        return message.contains("\"exp\" claim timestamp check failed") || message.contains("jwt expired")
    }

    private func request(path: String, body: [String: Any]?, authenticated: Bool = true, bytes: Data? = nil, contentType: String = "application/json", method: String? = nil, retry: Bool = true, file: URL? = nil, downloadTo: URL? = nil, storageMetadata: String? = nil, expectedOwner: String? = nil) async throws -> Data {
        guard let configuration else { throw CloudError(message:"Cloud services are not configured for this build. Local training data remains available in Settings.") }
        if authenticated, retry, let credential, credential.needsRefresh() {
            try await refreshCredential(rejected: credential)
        }
        guard !authenticated || credential != nil else { throw CloudError(message:"Sign in to use shared training.") }
        if let expectedOwner, credential?.user.id != expectedOwner { throw CloudError.expired }
        let sentCredential = authenticated ? credential : nil
        let url = URL(string:configuration.url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn:"/")) + "/" + path)!
        var req = URLRequest(url:url); req.timeoutInterval = 30
        req.httpMethod = method ?? (body != nil || bytes != nil ? "POST" : "GET")
        if path == "rest/v1/rpc/snapshot" || path == "rest/v1/rpc/mobile_sync" { req.setValue("cards-v1", forHTTPHeaderField: "x-matmonkey-feed") }
        req.setValue(configuration.key,forHTTPHeaderField:"apikey")
        if let sentCredential { req.setValue("Bearer " + sentCredential.access_token,forHTTPHeaderField:"Authorization") }
        req.setValue(contentType,forHTTPHeaderField:"Content-Type")
        if let storageMetadata { req.setValue(storageMetadata, forHTTPHeaderField: "x-metadata") }
        req.httpBody = try bytes ?? body.map { try JSONSerialization.data(withJSONObject:$0) }
        let data: Data
        let response: URLResponse
        if let downloadTo {
            let (temporary, result) = try await session.download(for: req)
            defer { try? FileManager.default.removeItem(at: temporary) }
            response = result
            if let http = result as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                try Task.checkCancellation()
                guard credential?.user.id == sentCredential?.user.id else { throw CancellationError() }
                try FileManager.default.moveItem(at: temporary, to: downloadTo)
                data = Data()
            } else { data = try Data(contentsOf: temporary) }
        } else if let file { (data, response) = try await session.upload(for: req, fromFile: file) }
        else { (data, response) = try await session.data(for: req) }
        guard let http = response as? HTTPURLResponse else { throw CloudError(message:"No server response.") }
        if authenticated, retry, let sentCredential, Self.needsAuthRetry(status: http.statusCode, path: path, data: data) {
            try await refreshCredential(rejected: sentCredential)
            guard credential?.user.id == sentCredential.user.id else { throw CloudError(message: "Sign-in changed. Please try again.") }
            return try await request(path:path,body:body,authenticated:authenticated,bytes:bytes,contentType:contentType,method:method,retry:false,file:file,downloadTo:downloadTo,storageMetadata:storageMetadata,expectedOwner:expectedOwner)
        }
        guard (200..<300).contains(http.statusCode) else {
            let object = try? JSONSerialization.jsonObject(with:data) as? [String:Any]
            // PostgREST and Storage use "message"; Supabase Auth uses "msg" and "error_code".
            let message = object?["message"] as? String ?? object?["msg"] as? String ?? object?["error_description"] as? String
            let code = object?["error_code"] as? String ?? object?["code"] as? String ?? object?["error"] as? String
            throw CloudError(message: message ?? "Request failed (\(http.statusCode)). Try again.", status: http.statusCode, code: code)
        }
        return data
    }
    private static func keychainQuery() -> [String:Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"com.tienmai.matmind.cloud",kSecAttrAccount as String:"session"] }
    private static func readKeychain() -> Data? {
        var query = keychainQuery(); query[kSecReturnData as String] = true
        var result: CFTypeRef?; guard SecItemCopyMatching(query as CFDictionary,&result) == errSecSuccess else { return nil }; return result as? Data
    }
    private static func saveKeychain(_ data: Data) throws {
        let query = keychainQuery()
        let status = SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query; insert[kSecValueData as String] = data; insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(insert as CFDictionary,nil) == errSecSuccess else { throw CloudError(message:"Could not securely save sign-in.") }; return
        }
        guard status == errSecSuccess else { throw CloudError(message:"Could not securely save sign-in.") }
    }
}

@MainActor final class NativeCloudSignIn: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding, ASWebAuthenticationPresentationContextProviding {
    private var continuation: CheckedContinuation<(String,String),Error>?
    private var nonce = ""
    // Keep the window and controller alive while Apple's sheet sends the app to
    // Settings. Looking up the key window during the return transition can fail,
    // and a newly-created detached UIWindow makes AuthenticationServices abort
    // the otherwise valid request with ASAuthorizationError.unknown (1000).
    private var appleAnchor: ASPresentationAnchor?
    private var appleController: ASAuthorizationController?
    private var appleRequestEnteredBackground = false
    private var appleRetryCount = 0
    private var web: ASWebAuthenticationSession?
    func apple() async throws -> (String,String) {
        guard let anchor = Self.currentPresentationAnchor() else {
            throw CloudError(message:"Couldn’t open Apple sign-in. Please try again.")
        }
        appleAnchor = anchor
        appleRequestEnteredBackground = false
        appleRetryCount = 0
        NotificationCenter.default.addObserver(self, selector:#selector(appDidEnterBackgroundDuringAppleSignIn), name:UIApplication.didEnterBackgroundNotification, object:nil)
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            startAppleAuthorization()
        }
    }
    func google(configuration: BackendConfiguration) async throws -> (String,String) {
        let verifier = UUID().uuidString.replacingOccurrences(of:"-",with:"") + UUID().uuidString.replacingOccurrences(of:"-",with:"")
        let challenge = Data(SHA256.hash(data:Data(verifier.utf8))).base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
        var components = URLComponents(url:configuration.url.appendingPathComponent("auth/v1/authorize"),resolvingAgainstBaseURL:false)!
        components.queryItems = [.init(name:"provider",value:"google"),.init(name:"redirect_to",value:"matmind://auth"),.init(name:"code_challenge",value:challenge),.init(name:"code_challenge_method",value:"s256")]
        return try await withCheckedThrowingContinuation { continuation in
            web = ASWebAuthenticationSession(url:components.url!,callbackURLScheme:"matmind") { url,error in
                Task { @MainActor in
                    defer { self.web = nil }
                    if let error {
                        let failure = error as NSError
                        let cancelled = failure.domain == ASWebAuthenticationSessionError.errorDomain && failure.code == ASWebAuthenticationSessionError.Code.canceledLogin.rawValue
                        continuation.resume(throwing: cancelled ? CloudSignInError.cancelled : error)
                        return
                    }
                    guard let url else { continuation.resume(throwing: CloudSignInError.invalidCallback); return }
                    do { continuation.resume(returning: (try GoogleOAuthCallback.authorizationCode(from: url), verifier)) }
                    catch { continuation.resume(throwing: error) }
                }
            }
            web?.presentationContextProvider = self
            if web?.start() != true { continuation.resume(throwing:CloudError(message:"Could not open sign-in.")); web = nil }
        }
    }
    func authorizationController(controller: ASAuthorizationController,didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential, let token = credential.identityToken, let string = String(data:token,encoding:.utf8) else { finishApple(.failure(CloudError(message:"Missing Apple identity token."))); return }
        finishApple(.success((string,nonce)))
    }
    func authorizationController(controller: ASAuthorizationController,didCompleteWithError error: Error) {
        if Self.shouldRetryAppleSignIn(error, afterAppBackgrounded: appleRequestEnteredBackground, retryCount: appleRetryCount) {
            appleRetryCount += 1
            appleRequestEnteredBackground = false
            appleController = nil
            Task { @MainActor [weak self] in
                try? await Task.sleep(for:.milliseconds(300))
                for _ in 0..<20 {
                    guard let self, self.continuation != nil else { return }
                    if UIApplication.shared.applicationState == .active,
                       let anchor = Self.currentPresentationAnchor() {
                        self.appleAnchor = anchor
                        self.startAppleAuthorization()
                        return
                    }
                    try? await Task.sleep(for:.milliseconds(100))
                }
                self?.finishApple(.failure(CloudSignInError.appleInterrupted))
            }
            return
        }
        finishApple(.failure(Self.appleSignInError(error)))
    }
    static func shouldRetryAppleSignIn(_ error: Error, afterAppBackgrounded: Bool, retryCount: Int) -> Bool {
        let failure = error as NSError
        return afterAppBackgrounded && retryCount == 0
            && failure.domain == ASAuthorizationError.errorDomain
            && failure.code == ASAuthorizationError.Code.unknown.rawValue
    }
    static func appleSignInError(_ error: Error) -> Error {
        let failure = error as NSError
        if failure.domain == ASAuthorizationError.errorDomain {
            if failure.code == ASAuthorizationError.Code.canceled.rawValue {
                return CloudSignInError.cancelled
            }
            if failure.code == ASAuthorizationError.Code.unknown.rawValue {
                return CloudSignInError.appleInterrupted
            }
        }
        return error
    }
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        appleAnchor ?? Self.currentPresentationAnchor() ?? ASPresentationAnchor()
    }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        Self.currentPresentationAnchor() ?? ASPresentationAnchor()
    }
    private func finishApple(_ result: Result<(String,String),Error>) {
        let pending = continuation
        continuation = nil
        appleController = nil
        appleAnchor = nil
        NotificationCenter.default.removeObserver(self, name:UIApplication.didEnterBackgroundNotification, object:nil)
        pending?.resume(with: result)
    }
    @objc private func appDidEnterBackgroundDuringAppleSignIn() {
        if continuation != nil { appleRequestEnteredBackground = true }
    }
    private func startAppleAuthorization() {
        nonce = UUID().uuidString + UUID().uuidString
        let hash = SHA256.hash(data:Data(nonce.utf8)).map { String(format:"%02x",$0) }.joined()
        let request = ASAuthorizationAppleIDProvider().createRequest(); request.requestedScopes = [.fullName,.email]; request.nonce = hash
        let controller = ASAuthorizationController(authorizationRequests:[request]); controller.delegate = self; controller.presentationContextProvider = self
        appleController = controller
        controller.performRequests()
    }
    private static func currentPresentationAnchor() -> ASPresentationAnchor? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.filter { $0.activationState == .foregroundActive }
        let candidates = active.isEmpty ? scenes : active
        return candidates.lazy.compactMap { scene in
            scene.windows.first(where: \.isKeyWindow)
                ?? scene.windows.first(where: { !$0.isHidden && $0.alpha > 0 && $0.windowLevel == .normal })
        }.first
    }
}

/// Enable HTTPS generation only after the host's association file and fallback
/// routes are deployed and verified. Existing custom-scheme links still work.
enum InvitationLinks {
    private static let matMonkeyRoutes: Set<String> = ["goal", "session"]

    struct Destination: Equatable {
        let kind: String
        let token: String
    }

    /// Share URLs and universal links use the same exact route shape. Restrict
    /// tokens to ASCII hex (Character.isHexDigit also accepts non-ASCII digits).
    static func parse(_ url: URL, host: String?) -> Destination? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.user == nil, components.password == nil, components.port == nil else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        let kind: String
        let token: String
        switch components.scheme?.lowercased() {
        case "https":
            guard let host, let incomingHost = components.host?.lowercased(), parts.count == 2 else { return nil }
            // Codes already displayed by older builds retain the former web host.
            // Redeem their capability locally; never open or fetch the retired site.
            let productionHosts: Set<String> = ["mymatmonkey.com", "matmonkey.lovable.app", "matmindbjj.lovable.app"]
            let configuredHost = host.lowercased()
            guard incomingHost == configuredHost ||
                    (productionHosts.contains(configuredHost) && productionHosts.contains(incomingHost)) else { return nil }
            kind = parts[0]; token = parts[1]
            guard url.path == "/\(kind)/\(token)" else { return nil }
        case "matmind", "matmonkey":
            guard parts.count == 1, let route = components.host else { return nil }
            guard components.scheme?.lowercased() != "matmonkey" || matMonkeyRoutes.contains(route) else { return nil }
            kind = route; token = parts[0]
            guard url.path == "/\(token)" else { return nil }
        default: return nil
        }
        guard ["friend", "session", "goal"].contains(kind), token.utf8.count == 64,
              token.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { return nil }
        return Destination(kind: kind, token: token.lowercased())
    }

    static func make(kind: String, token: String, host: String?, httpsEnabled: Bool) -> URL {
        var components = URLComponents()
        if httpsEnabled, let host, !host.isEmpty {
            components.scheme = "https"
            components.host = host
            components.path = "/" + kind + "/" + token
        } else {
            components.scheme = matMonkeyRoutes.contains(kind) ? "matmonkey" : "matmind"
            components.host = kind
            components.path = "/" + token
        }
        return components.url!
    }

    /// In-app QR codes must work across builds with different website hosts.
    /// Shared invitations still use HTTPS for previews and the install page.
    static func friendCode(token: String) -> URL {
        make(kind: "friend", token: token, host: nil, httpsEnabled: false)
    }
}

/// Opt-in, first-party usage events. The disk queue contains identifiers and fixed
/// codes only; credentials remain exclusively in BackendClient/Keychain.
actor ProductTelemetry {
    static let shared = ProductTelemetry()
    private struct State: Codable {
        var anonymous = UUID().uuidString
        var session = UUID().uuidString
        var owner: String?
        var lastActive: Date?
        var hasOpened = false
        var enabled = false
        var queue: [[String: ArchiveValue]] = []
        var contexts: [String: [String: ArchiveValue]] = [:]
        var viewedSteps: [String] = []
        var pendingConsents: [[String: ArchiveValue]] = []
    }
    private var state: State
    private let defaults: UserDefaults
    private let storageKey = "matmonkey.productTelemetry.v1"
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        state = defaults.data(forKey: "matmonkey.productTelemetry.v1")
            .flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
        // A process launch is a fresh visit. The anonymous ID and queue survive it.
        state.session = UUID().uuidString
        state.hasOpened = false
        state.viewedSteps = []
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: storageKey) }
    }
    func enabled() -> Bool { state.enabled }
    func consent(_ enabled: Bool) -> String {
        let previousAnonymous = state.anonymous
        state.enabled = enabled
        var pending: [String: ArchiveValue] = ["enabled": .bool(enabled), "anonymous": .string(previousAnonymous)]
        if let owner = state.owner { pending["owner"] = .string(owner) }
        let consentOwner = state.owner
        state.pendingConsents.removeAll { $0["owner"]?.string == consentOwner }
        state.pendingConsents.append(pending)
        if !enabled { state.queue = []; state.contexts = [:] }
        persist()
        return previousAnonymous
    }
    func pendingConsent(owner: String?) -> [String: ArchiveValue]? {
        guard var pending = state.pendingConsents.first(where: { $0["owner"]?.string == owner }) else { return nil }
        pending.removeValue(forKey: "owner")
        return pending
    }
    func acknowledgeConsent(_ sent: [String: ArchiveValue]) {
        state.pendingConsents.removeAll { $0["enabled"] == sent["enabled"] && $0["anonymous"] == sent["anonymous"] }
        persist()
    }
    func identify(_ owner: String?) {
        if state.owner != nil && state.owner != owner {
            // Keep queued events scoped to their original account. Start an unclaimed
            // anonymous segment for the next person using this installation.
            state.anonymous = UUID().uuidString
            state.session = UUID().uuidString
            state.hasOpened = false
            state.contexts = [:]
            state.enabled = false
            defaults.set(false, forKey: "matmonkey.analyticsConsent")
        }
        state.owner = owner
        persist()
    }
    func lifecycle(active: Bool, now: Date = Date(), screen: String) {
        guard state.enabled else { return }
        if active {
            if !state.hasOpened || state.lastActive.map({ now.timeIntervalSince($0) >= 1800 }) == true {
                if state.hasOpened { state.session = UUID().uuidString }
                state.hasOpened = true
                record("app_opened", screen: screen)
            }
        }
        state.lastActive = now
        persist()
    }
    private func base(screen: String) -> [String: ArchiveValue] {
        var result: [String: ArchiveValue] = [
            "schema_version": .number(1), "anonymous_id": .string(state.anonymous),
            "session_id": .string(state.session), "platform": .string("ios"),
            "screen": .string(screen),
            "app_version": .string((Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "unknown")
        ]
#if DEBUG
        result["environment"] = .string("development")
#else
        result["environment"] = .string("production")
#endif
        if let owner = state.owner { result["user_id"] = .string(owner) }
        return result
    }
    func record(_ name: String, screen: String, properties: [String: String] = [:], eventID: UUID = UUID()) {
        guard state.enabled else { return }
        if name == "onboarding_step_viewed", let step = properties["step_id"] {
            let key = state.session + ":" + step
            guard !state.viewedSteps.contains(key) else { return }
            state.viewedSteps.append(key)
        }
        var e = base(screen: screen)
        e["event_id"] = .string(eventID.uuidString)
        e["name"] = .string(name)
        e["occurred_at"] = .string(ISO8601DateFormatter().string(from: Date()))
        e["properties"] = .object(properties.mapValues { .string($0) })
        state.queue.append(e)
        if state.queue.count > 2000 { state.queue.removeFirst(state.queue.count - 2000) }
        persist()
    }
    /// A command retry must send precisely the same payload, including metadata.
    func context(key: UUID, screen: String) -> [String: ArchiveValue]? {
        guard state.enabled else { return nil }
        if let context = state.contexts[key.uuidString] { return context }
        var context = base(screen: screen)
        context["consent"] = .bool(true)
        state.contexts[key.uuidString] = context
        // Command receipts remain authoritative if a very old retry leaves this cache.
        if state.contexts.count > 1000 { state.contexts = [key.uuidString: context] }
        persist()
        return context
    }
    func batch(owner: String?) -> [[String: ArchiveValue]] {
        guard state.enabled else { return [] }
        return Array(state.queue.filter { e in
            if let account = e["user_id"]?.string { return account == owner }
            return e["anonymous_id"]?.string == state.anonymous
        }.prefix(50))
    }
    func acknowledge(_ ids: [String]) {
        let accepted = Set(ids)
        state.queue.removeAll { accepted.contains($0["event_id"]?.string ?? "") }
        persist()
    }
    static func errorCode(_ error: Error) -> String {
        if error as? CloudSignInError == .cancelled { return "cancelled" }
        if error as? CloudSignInError == .googleUnavailable || error as? CloudSignInError == .appleUnavailable { return "provider_unavailable" }
        if error as? CloudSignInError == .appleInterrupted { return "provider_interrupted" }
        if error as? CloudSignInError == .invalidCallback { return "invalid_callback" }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return "network" }
        if ns.domain == ASAuthorizationError.errorDomain && ns.code == ASAuthorizationError.canceled.rawValue { return "cancelled" }
        return "save_rejected"
    }
}

private final class UploadRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct ResumableUploadInterruption: LocalizedError {
    let underlying: Error
    var canRetry: Bool {
        if let network = underlying as? URLError {
            return [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(network.code)
        }
        guard let status = (underlying as? CloudError)?.status else { return false }
        return status == 408 || (500...599).contains(status)
    }
    var errorDescription: String? { underlying.localizedDescription }
}

private extension BackendClient {
    static let uploadChunkSize = 6 * 1024 * 1024

    static func uploadReceiptDirectory(_ owner: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PendingUploadOffsets", isDirectory: true).appendingPathComponent(owner, isDirectory: true)
    }

    func resumableUpload(file: URL, objectKey: String, contentType: String, owner: String, length: Int, bucket: String) async throws -> Bool {
        guard let configuration else { throw CloudError(message: "Cloud services are unavailable.") }
        let endpoint = configuration.url.appendingPathComponent("storage/v1/upload/resumable")
        func trustedLocation(_ location: String) -> URL? {
            guard let url = URL(string: location, relativeTo: endpoint)?.absoluteURL,
                  url.scheme == endpoint.scheme, url.port == endpoint.port, url.user == nil, url.password == nil,
                  let host = endpoint.host, url.host == host || (host.hasSuffix(".supabase.co") &&
                    url.host == String(host.dropLast(".supabase.co".count)) + ".storage.supabase.co"),
                  url.standardized.path.hasPrefix(endpoint.path + "/") else { return nil }
            return url
        }

        var directory = Self.uploadReceiptDirectory(owner)
        if bucket != "session-photos" { directory.appendPathComponent(bucket, isDirectory: true) }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        var hash = SHA256()
        hash.update(data: Data(objectKey.utf8))
        while let data = try reader.read(upToCount: 65536), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        let record = directory.appendingPathComponent(hash.finalize().map { String(format: "%02x", $0) }.joined())
        func send(_ method: String, _ url: URL, headers: [String: String] = [:], body: Data? = nil) async throws -> HTTPURLResponse {
            for attempt in 0...1 {
                guard let current = credential, current.user.id == owner else { throw CancellationError() }
                if current.needsRefresh() { try await refreshCredential(rejected: current) }
                guard let sent = credential, sent.user.id == owner else { throw CancellationError() }
                var req = URLRequest(url: url)
                req.httpMethod = method
                req.httpBody = body
                req.setValue(configuration.key, forHTTPHeaderField: "apikey")
                req.setValue("Bearer " + sent.access_token, forHTTPHeaderField: "Authorization")
                req.setValue("1.0.0", forHTTPHeaderField: "Tus-Resumable")
                if method == "PATCH" { req.setValue("application/offset+octet-stream", forHTTPHeaderField: "Content-Type") }
                for (key, value) in headers { req.setValue(value, forHTTPHeaderField: key) }
                let (data, response) = try await session.data(for: req, delegate: UploadRedirectDelegate())
                guard credential?.user.id == owner else { throw CancellationError() }
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                if attempt == 0 && Self.needsAuthRetry(status: http.statusCode, path: "storage/v1/upload/resumable", data: data) {
                    try await refreshCredential(rejected: sent)
                    continue
                }
                return http
            }
            throw CloudError.expired
        }

        func check(_ response: HTTPURLResponse) throws {
            guard (200..<300).contains(response.statusCode) else {
                throw CloudError(message: "Video upload failed (HTTP \(response.statusCode)).", status: response.statusCode)
            }
        }
        var target = (try? String(contentsOf: record, encoding: .utf8)).flatMap(trustedLocation)
        var offset = 0
        if let targetURL = target {
            let head = try await send("HEAD", targetURL)
            if [404, 410].contains(head.statusCode) {
                try? fm.removeItem(at: record)
                target = nil
            } else {
                try check(head)
                guard let value = head.value(forHTTPHeaderField: "Upload-Offset").flatMap(Int.init),
                      (0...length).contains(value),
                      head.value(forHTTPHeaderField: "Upload-Length").map({ Int($0) == length }) ?? true
                else { throw URLError(.badServerResponse) }
                offset = value
            }
        }
        if target == nil {
            let metadata = [("bucketName", bucket), ("objectName", objectKey), ("contentType", contentType)]
                .map { $0.0 + " " + Data($0.1.utf8).base64EncodedString() }.joined(separator: ",")
            let opened = try await send("POST", endpoint, headers: ["Upload-Length": String(length), "Upload-Metadata": metadata])
            if [404, 405, 501].contains(opened.statusCode) { return false }
            try check(opened)
            guard let url = opened.value(forHTTPHeaderField: "Location").flatMap(trustedLocation) else { throw URLError(.badServerResponse) }
            try Data(url.absoluteString.utf8).write(to: record, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            target = url
        }
        guard let target else { throw URLError(.badServerResponse) }
        try reader.seek(toOffset: UInt64(offset))
        while offset < length {
            try Task.checkCancellation()
            let count = min(Self.uploadChunkSize, length - offset)
            guard let chunk = try reader.read(upToCount: count), chunk.count == count else { throw URLError(.cannotOpenFile) }
            let response = try await send("PATCH", target, headers: ["Upload-Offset": String(offset)], body: chunk)
            try check(response)
            offset += count
            guard response.value(forHTTPHeaderField: "Upload-Offset").flatMap(Int.init) == offset else { throw URLError(.badServerResponse) }
        }
        try? fm.removeItem(at: record)
        return true
    }
}
