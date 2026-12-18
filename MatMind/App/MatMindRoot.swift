import SwiftUI
import CryptoKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// The installed app renders the same screens as MatMindPrototype, backed by live services.
struct MatMindRoot: View {
    @State var model: SocialAppModel
    @State private var ui = AppModel(live: true)
    @State private var runtime: LiveMatMindRuntime?
    @State private var restoringSession = true
    /// A widget tap that arrived before the account finished loading.
    @State private var pendingWidget: WidgetDestination?
    @Environment(\.scenePhase) private var phase
#if DEBUG
    @State private var previewModel: AppModel?
#endif

    var body: some View {
#if DEBUG
        Group {
            if let previewModel {
                MMAppShell()
                    .environment(previewModel)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        HStack {
                            Text("UI preview · sample data").mmFont(.body, 12, .semibold)
                            Spacer()
                            Button("Exit preview") { self.previewModel = nil }
                                .mmFont(.body, 12, .bold)
                        }
                        .foregroundStyle(MMColor.ink900)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(MMColor.sun100)
                    }
                    .preferredColorScheme(.light)
                    .tint(MMColor.accent)
            } else {
                liveShell
            }
        }
#else
        liveShell
#endif
    }

    private var liveShell: some View {
        Group {
            if restoringSession {
                ZStack {
                    MMColor.paper.ignoresSafeArea()
                    ProgressView("Opening Mat Monkey…")
                        .tint(MMColor.accent)
                }
                .accessibilityIdentifier("session-restoration")
            } else {
                MMAppShell()
            }
        }
            // Keep navigation and cached content usable during network requests.
            // Save controls and model commands guard against duplicate submissions.
            .environment(ui)
            .environment(model)
            .task {
                let services = LiveMatMindRuntime(model: model, ui: ui)
                runtime = services
                ui.runtime = services
                ui.readGoalExport = { url in try LegacyGoalImporter.read(url).goals }
#if DEBUG
                ui.previewAction = {
                    model.error = nil
                    previewModel = AppModel.uiReviewPreview()
                }
#endif
                await model.start()
                services.syncIfNeeded()
                Task { await CalendarSync.retryPendingCleanup(excluding: model.userID) }
                // Reveal a resolved signed-out state or this account's cached content.
                // With no cache, keep the loading screen until the first read finishes.
                if model.userID == nil || model.snapshotOwner == model.userID {
                    restoringSession = false
                }
                let launchScreen = model.userID == nil ? "welcome" : "activity"
                Task {
                    await ProductTelemetry.shared.lifecycle(active: true, screen: launchScreen)
                    await model.backend.flushTelemetry()
                }
                // Download cached feed photos while the server refresh is in flight.
                if !restoringSession { openNotification() }
                let cachedPhotos = Task { await services.loadPhotos() }
                await model.refresh()
                services.syncIfNeeded()
                restoringSession = false
                openNotification()
                Task { await services.resumeMemories() }
                await cachedPhotos.value
                await services.loadPhotos()
                if let destination = WidgetLaunchRequest.take() { pendingWidget = destination }
                openPendingWidget()
                if model.me != nil { await SocialPushCoordinator.register(in: model) }
                if model.me != nil, let pending = model.pendingLink { await redeemLink(pending) }
            }
            .onChange(of: model.snapshot) { old, new in
                if runtime?.applyInteractionChanges(from: old, to: new) != true { runtime?.syncIfNeeded() }
                openPendingWidget()
                if old.profiles != new.profiles || old.shared_goals != new.shared_goals || old.media != new.media { Task { await runtime?.loadPhotos() } }
                if !old.profiles.contains(where: { $0.id == model.userID }), model.me != nil {
                    // Just signed in or finished profile setup: ask once for push, then keep the token current.
                    Task { await SocialPushCoordinator.register(in: model) }
                    if let pending = model.pendingLink { Task { await redeemLink(pending) } }
                }
            }
            .task(id: ui.path.last) {
                guard let route = ui.path.last else { return }
                switch route {
                case .session(let id), .complete(let id):
                    if model.snapshot.mobile_latency_v1 == true, model.session(id) == nil { await model.hydrateTraining(id) }
                default: break
                }
                await runtime?.loadPhotos()
            }
            .onChange(of: model.userID) { _, _ in runtime?.sync() }
            // Quick logs update locally before the delayed server refresh. Publish
            // additions, Undo and failed-save rollbacks while the app is still active.
            .onChange(of: ui.quickLogs) { _, _ in runtime?.publishWidgets() }
            .task(id: ui.tab.rawValue + (model.snapshot.server_time ?? "")) {
                if ui.tab == .training || ui.tab == .profile { await model.loadTrainingHistory() }
            }
            .task(id: ui.tab.rawValue + (model.userID ?? "")) {
                if ui.tab == .profile { await model.loadRhythm() }
                if ui.tab != .activity { await runtime?.loadPhotos() }
            }
            .onChange(of: model.accountEmail) { _, _ in runtime?.sync() }
            .onChange(of: model.accountCreatedAt) { _, _ in runtime?.sync(); openNotification() }
            .onReceive(NotificationCenter.default.publisher(for: WidgetLaunchRequest.notification)) { _ in
                if let destination = WidgetLaunchRequest.take() { openWidget(destination) }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                Task {
                    await ProductTelemetry.shared.lifecycle(active: true, screen: ui.isSignedIn ? (ui.tab == .profile ? "stats" : ui.tab.rawValue) : "welcome")
                    await model.backend.flushTelemetry()
                    await ui.syncContactSuggestions()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                Task { await ProductTelemetry.shared.lifecycle(active: false, screen: "unknown") }
            }
            .onChange(of: phase) { _, phase in
                if phase == .active, let destination = WidgetLaunchRequest.take() { openWidget(destination) }
                // Local saves (quick logs, Undo) reach the widgets even before the next refresh.
                if phase == .background { runtime?.publishWidgets() }
                if phase == .active {
                    Task {
                        await model.refresh()
                        runtime?.sync()
                        Task { await runtime?.resumeMemories() }
                        ui.calendarSync.refreshAccess()
                        await CalendarSync.retryPendingCleanup(excluding: model.userID)
                        await runtime?.loadPhotos()
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MatMindPushOpen"))) { _ in
                openNotification()
                if model.validatedOwner == nil || model.snapshot.mobile_latency_v1 != true { Task { await model.refresh(); openNotification() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MatMindPushToken"))) { _ in
                Task { await SocialPushCoordinator.uploadToken(in: model) }
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MatMindPushFailed"))) { note in
                SocialPushCoordinator.registrationFailed(note.userInfo?["message"] as? String ?? "Apple push registration failed.", in: model)
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MatMindPushReceived"))) { _ in
                Task { await model.refresh(); await runtime?.loadPhotos() }
            }
            .onOpenURL { url in
                if let destination = WidgetDestination(url: url) { openWidget(destination); return }
                model.handle(url)
                guard model.pendingLink == url else { return }
            }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL { model.handle(url) }
            }
            .onChange(of: model.pendingLink) { _, value in
                if let value, model.me != nil { Task { await redeemLink(value) } }
            }
            .overlay {
                if !restoringSession, let owner = model.userID,
                   model.snapshotOwner == owner, model.me == nil {
                    LiveProfileSetup {
                        // Contacts are matched after the remaining introduction sheets.
                        ui.onboardingRollCall = true
                        ui.beginOnboardingIntroductions()
                    }
                    .environment(model)
                }
            }
            .overlay(alignment: .top) {
                if model.busy {
                    ProgressView()
                        .padding(12)
                        .background(.regularMaterial, in: Capsule())
                        .allowsHitTesting(false)
                }
            }
            .alert("Couldn’t complete that", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") { model.error = nil }
            } message: { Text(model.error ?? "") }
            .refreshable { await model.refresh(); await runtime?.loadPhotos() }
            .preferredColorScheme(.light)
            .tint(MMColor.accent)
    }

    /// Widget taps open existing screens once the signed-in account is ready.
    private func openWidget(_ destination: WidgetDestination) {
        pendingWidget = destination
        openPendingWidget()
    }

    private func openPendingWidget() {
        // Signed out, the request waits; the widget itself only offers sign-in then.
        guard let destination = pendingWidget, model.userID != nil, ui.isSignedIn else { return }
        pendingWidget = nil
        ui.openWidget(destination)
    }

    private func redeemLink(_ url: URL) async {
        if let friendID = await runtime?.connect(url.absoluteString) { ui.go(.friend(id: friendID)) }
    }

    private func openNotification() {
        guard !restoringSession, let owner = model.userID, let info = SocialPushCoordinator.pending else { return }
        if let recipient = info["recipient"] as? String, recipient.lowercased() != owner.lowercased() {
            SocialPushCoordinator.pending = nil
            return
        }
        // "Your October, rolled up." carries no entity: it opens the review itself.
        if info["kind"] as? String == "month_review" {
            // Wait for this account's profile and join date before deciding eligibility.
            guard !ui.me.name.isEmpty, ui.accountCreatedAt != nil else { return }
            SocialPushCoordinator.pending = nil
            ui.openMonthReview()
            return
        }
        guard let id = info["entity_id"] as? String else { return }
        SocialPushCoordinator.pending = nil
        guard let rawKind = info["kind"] as? String,
              let kind = AppNotification.Kind(rawValue: rawKind),
              let destination = AppNotification.destination(kind: kind, entityID: id) else { return }
        ui.go(destination)
    }
}

/// First-run profile: photo, name, phone, home gym and belt, then the member's monkey
/// (meet → build → reveal). "Complete my profile" on the last step saves both. Stripes
/// are edited later from Profile; the required phone number is stored privately.
/// Supabase Auth must confirm the number by SMS before the member can leave Details.
private struct LiveProfileSetup: View {
    @Environment(SocialAppModel.self) private var app
    let onSaved: () -> Void

    var body: some View {
        FirstTimeProfileSetup(
            externalBusy: app.busy,
            signOut: { await app.logout() },
            confirmedPhone: {
                do { return try await app.backend.confirmedPhone() }
                catch { return nil }
            },
            requestPhoneCode: { try await app.backend.requestPhoneChange($0) },
            verifyPhoneCode: { try await app.backend.verifyPhoneChange($0, code: $1) },
            phoneProblem: { LiveMatMindRuntime.phoneProblem($0) },
            saveProfile: save,
            reportError: { app.error = $0 },
            onSaved: { _ in onSaved() }
        )
    }

    private func save(_ profile: ProfileSetupSubmission) async -> Bool {
        guard let userID = app.userID else { return false }
        var payload: [String: Any] = [
            "name": profile.name, "gym": profile.gym, "belt": profile.belt.rawValue, "stripes": 0,
            "timezone": TimeZone.current.identifier, "phone": profile.phone
        ]
        if let photo = profile.photo {
            let key = "\(userID.lowercased())/\(profile.photoKey.uuidString.lowercased()).jpg"
            do { try await app.backend.upload(photo, objectKey: key, bucket: "avatars") }
            catch {
                // A retry after a dropped response finds the earlier upload already stored.
                guard let existing = try? await app.backend.image(key: key, bucket: "avatars"), existing == photo else {
                    app.error = "Couldn't upload your photo: \(error.localizedDescription)"
                    return false
                }
            }
            payload["avatar_key"] = key
        }
        guard await app.perform("save_profile", payload, refresh: false) != nil else { return false }
        // The database trigger owns this default; the direct call makes it visible before refresh.
        _ = try? await app.backend.setContactDiscovery(true)
        // The profile exists now; if the monkey doesn't stick, Account still offers Build my monkey.
        if await app.perform("set_monkey", ["monkey": profile.monkey.code, "extras": profile.monkey.extrasCode]) == nil {
            await app.refresh(force: true)
        }
        return true
    }
}

@MainActor
final class LiveMatMindRuntime: AppRuntime, QuickLogDayRuntime {
    func trainingMemoryPostID(_ sessionID: String) async -> String? {
        let owner = model.userID
        guard owner != nil else { return nil }
        let id = try? await model.backend.trainingMemoryPostID(sessionID)
        return model.userID == owner ? id : nil
    }
    let model: SocialAppModel
    unowned let ui: AppModel
    private var photos: [String: String] = [:]
    private var avatarPhotos: [String: String] = [:]
    private var photoLoad: (id: UUID, task: Task<Void, Never>)?
    private var photoGeneration = UUID()
    /// Photos of people known only from a partner list (snapshot avatars are pruned to the snapshot).
    private var listAvatars: [String: String] = [:]
    private var prunedSnapshot: String?
    private var photoOwner: String?
    private var mediaSessionRows: [String: SocialRow] = [:]
    private let diskPhotos = TrainingPhotoFiles()
    private let usesProductionLoader: Bool
    private let imageLoader: (String, String) async throws -> Data
    private var connecting = false
    private let publishQueue = MemoryPublishQueue()
    private var sendingMemories = Set<String>()
    private var mediaKeys: [String: UUID] = [:]
    /// Source path → media ID, so a saved selection is reused even if its download cache path changes.
    private var uploadedSessionPhotos: [String: String] = [:]
    private var avatarUploadKey: UUID?
    private var avatarUploadPhoto: Data?
    /// Photos of goals shared with you: object key → downloaded file.
    private var goalPhotos: [String: String] = [:]
    /// Your own goal photos already in the goal-media bucket (named by content).
    private var uploadedGoalPhotos: Set<String> = []
    /// Posts deleted on this device whose delete is still in flight: hidden right away so the
    /// card leaves without waiting for the command and the follow-up snapshot refresh.
    private var deletingPosts: Set<String> = []
    /// Comments deleted on this device whose delete is still in flight, hidden the same way.
    private var deletingComments: Set<String> = []
    private struct PendingComment {
        let postID: String
        let owner: String
        let comment: Comment
        let knownIDs: Set<String>
        var saved = false
    }
    private var pendingComments: [PendingComment] = []
    private var commentIDs: [String: UUID] = [:]
    /// One quiet reload after a burst of quick logs, instead of a full reload per tap.
    private var quickLogRefresh: Task<Void, Never>?
    /// Creation presents from its acknowledged local row; one background read reconciles the batch.
    private var sessionCreationRefresh: Task<Void, Never>?
    /// A new habit appears from the acknowledged row; this read reconciles server metadata.
    private var badHabitRefresh: Task<Void, Never>?
    private var presentedLogMatches: Set<String> = []
    private let invitationLinks = SessionInvitationLinkCache()
    var busy: Bool { model.busy }

    init(model: SocialAppModel, ui: AppModel, imageLoader: ((String, String) async throws -> Data)? = nil) {
        self.model = model
        self.ui = ui
        self.usesProductionLoader = imageLoader == nil
        self.imageLoader = imageLoader ?? { key, bucket in try await model.backend.image(key: key, bucket: bucket) }
        model.beforeSignOut = { [weak self, weak ui] in
            self?.invitationLinks.reset(owner: nil)
            await ui?.calendarSync.signOut()
        }
    }
    private func localID(_ id: String) -> String { id == model.userID ? "me" : id }
    private func cloudID(_ id: String) -> String { id == "me" ? model.userID ?? "" : id }
    private var dateFormatters = [String: DateFormatter]()
    private func dateText(_ date: Date, _ format: String) -> String {
        if let formatter = dateFormatters[format] { return formatter.string(from: date) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = format
        dateFormatters[format] = formatter
        return formatter.string(from: date)
    }
    private func person(_ row: SocialRow) -> Person {
        Person(id: localID(row.id), name: row.text("name"), belt: BeltRank(rawValue: row.text("belt")) ?? .white,
               stripes: row.number("stripes"), gym: row.text("gym"), hue: .mint, photo: avatarPhotos[row.text("avatar_key")], username: row.text("username"),
               monkey: MMMonkeyLook(code: row.text("monkey"), extras: row.text("monkey_extras")))
    }
    private func quickLogHits(_ row: SocialRow) -> [QuickLogHit] {
        guard case .array(let values)? = row.values["hits"] else { return [] }
        return values.compactMap { value in
            guard case .object(let item) = value,
                  let id = item["id"]?.string, let name = item["name"]?.string,
                  case .number(let number)? = item["count"], number > 0,
                  number.rounded() == number else { return nil }
            return QuickLogHit(id: id, name: name, count: Int(number))
        }
    }
    func syncIfNeeded() {
        if projectedRevision != model.snapshotRevision || photoOwner != model.userID { sync() }
    }

    private var projectedRevision = -1
    func sync(now: Date = Date()) {
        projectedRevision = model.snapshotRevision
        ui.hasOlderFeed = model.moreFeed
        invitationLinks.reset(owner: model.userID)
        ui.calendarSnapshotReady = false
        if ui.calendarSync.accountID != model.userID {
            let previous = ui.calendarSync
            previous.prepareForSignOut()
            ui.calendarSync = CalendarSync(accountID: model.userID)
            Task { await previous.signOut() }
        }
        ui.analyticsEnabled = UserDefaults.standard.bool(forKey: "matmonkey.analyticsConsent")
        // Every exit, signed in or out, refreshes what the home-screen widgets show.
        defer {
            publishWidgets(now: now)
            // Only a real server snapshot (fresh or cached) may move calendar events,
            // so an unloaded or failed refresh never reads as "every plan was cancelled".
            if model.userID != nil, model.snapshotOwner == model.userID,
               model.snapshot.server_time != nil {
                ui.calendarSnapshotReady = true
                ui.syncCalendar(now: now)
            }
        }
        if photoOwner != model.userID {
            if let previous = photoOwner { Task { await diskPhotos.clear(owner: previous); await publishQueue.clear(owner: previous) } }
            prunedSnapshot = nil
            photoGeneration = UUID()
            photoLoad?.task.cancel()
            photoLoad = nil
            ui.resetTrainingActions()
            ui.resetPeopleLookup()
            ui.resetSessionCreation()
            for path in Array(photos.values) + Array(avatarPhotos.values) + Array(goalPhotos.values) + Array(listAvatars.values) { removeDownloadedFile(path) }
            photos = [:]
            avatarPhotos = [:]
            listAvatars = [:]
            goalPhotos = [:]
            uploadedGoalPhotos = []
            mediaKeys = [:]; sendingMemories.removeAll()
            uploadedSessionPhotos = [:]
            presentedLogMatches = []
            pendingComments = []
            commentIDs = [:]
            ui.failedCommentDrafts = [:]
            photoOwner = model.userID
            Task { await MMImageLoader.shared.removeAll() }
        }
        guard let userID = model.userID else { mediaSessionRows = [:]; ui.clearLiveData(); ui.isSignedIn = false; return }
        ui.accountCreatedAt = model.accountCreatedAt
        let hasProfile = model.me != nil
        // A brand-new authenticated account receives the feature flags before profile setup.
        // Do not let that empty snapshot start the automatic technique migration: every training
        // command intentionally requires a profile, so it would surface "Create a profile first"
        // over the setup form. The post-save refresh runs sync again and enables it immediately.
        ui.quickTrainingLogBackendAvailable = hasProfile && model.snapshot.quick_logs != nil && model.snapshot.training_days != nil
            && model.snapshot.log_matches != nil && model.snapshot.shared_session_ids != nil
        ui.participantPhotosAvailable = model.snapshot.participant_photos_available == true
        ui.photoCommentsAvailable = model.snapshot.session_photo_comments_available == true
        ui.participantPhotoCommentsAvailable = model.snapshot.participant_photo_comments_available == true
        ui.badHabitRemovalAvailable = hasProfile && model.snapshot.bad_habit_removal_available == true
        ui.privateReflectionsAvailable = hasProfile && model.snapshot.private_reflections_available == true
            && model.snapshot.bad_habits != nil && model.snapshot.private_reflections != nil
            && model.snapshot.bad_habit_check_ins != nil
        ui.fullyLoadedPhotoComments = model.fullyLoadedPhotoComments
        ui.isSignedIn = true
        if ui.quickTrainingLogEnabled, ui.trainingUndo == nil,
           let match = model.snapshot.log_matches?.first(where: { !presentedLogMatches.contains($0.id) }) {
            presentedLogMatches.insert(match.id)
            let title = model.session(match.text("session_id"))?.text("title") ?? "your session"
            ui.trainingToast("We matched your log to \(title)") { [weak self] in
                return await self?.perform("restore_matched_log", ["id": match.id]) ?? false
            }
            Task { [weak self] in _ = await self?.perform("acknowledge_log_match", ["id": match.id]) }
        }
        ui.loadGoals(account: userID)
        ui.loadQuickLogTechniques(account: userID)
        // Only once this account's snapshot is in: before that the profile row is missing
        // from the empty placeholder, which would read as profile setup and use up the
        // what's-new sheets (extras for good, the widget for this launch).
        if model.snapshotOwner == userID {
            if (model.me?.text("name") ?? "").isEmpty { track("onboarding_step_viewed", screen: "profile_setup", properties: ["step_id": "profile_setup"]) }
            ui.loadMonkeyPrompt(account: userID, settingUp: (model.me?.text("name") ?? "").isEmpty)
            Task { await ui.loadContactDiscovery(account: userID) }
        }
        ui.me = model.me.map(person) ?? Person(id: "me", name: "", belt: .white, stripes: 0, gym: "", hue: .coral)
        // Account email belongs only to you, never to the shared partner profiles.
        ui.me.email = model.accountEmail
        ui.people = Dictionary(uniqueKeysWithValues: model.snapshot.profiles.filter { $0.id != model.userID }.map { (localID($0.id), person($0)) })
        ui.gyms = Array(Set(model.snapshot.profiles.map { $0.text("gym") }.filter { !$0.isEmpty })).sorted()
        var calendar = Calendar(identifier: .gregorian); calendar.firstWeekday = 2; calendar.minimumDaysInFirstWeek = 4
        let creditsByFriend = Dictionary(grouping: model.snapshot.credits) { $0.text("friendship_id") }
        let guestsBySession = Dictionary(grouping: model.snapshot.participants) { $0.text("session_id") }
        let mediaBySession = Dictionary(grouping: model.snapshot.media) { $0.text("session_id") }
        let clock = ISO8601DateFormatter()
        clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let serverNow = model.snapshot.server_time.flatMap { clock.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) } ?? now
        ui.friends = model.snapshot.friendships.filter { $0.flag("active") }.map { row in
            calendar.timeZone = TimeZone(identifier: row.text("timezone")) ?? .current
            let week = calendar.dateInterval(of: .weekOfYear, for: serverNow)!.start
            let credits = creditsByFriend[row.id] ?? []
            let formatter = DateFormatter(); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone; formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"
            let buckets = Set(credits.map { $0.text("week_start") })
            let weeks = (-9 ... -1).map { offset in buckets.contains(formatter.string(from: calendar.date(byAdding: .weekOfYear, value: offset, to: week)!)) }
            let other = row.text("a") == model.userID ? row.text("b") : row.text("a")
            return Friendship(id: other, weeks: weeks, thisWeek: buckets.contains(formatter.string(from: week)) ? .done : .pending,
                              best: model.streak(row).best, together: credits.count, currentStreak: model.streak(row).current)
        }
        let historical: [SocialRow] = (model.snapshot.training_days ?? []).flatMap { row in
            guard case .array(let sessions)? = row.values["sessions"] else { return [] as [SocialRow] }
            return sessions.compactMap { item in
                guard case .object(let values) = item else { return nil }
                return SocialRow(values: values)
            }
        }
        var seenSessions = Set<String>()
        mediaSessionRows = [:]
        // Keyed "session|user" with cloud ids; only rows the server lets this account read arrive.
        var declineNotes: [String: String] = [:]
        for row in model.snapshot.decline_notes ?? [] where !row.text("note").isEmpty {
            declineNotes[row.text("session_id") + "|" + row.text("user_id")] = row.text("note")
        }
        func sessionValue(_ row: SocialRow) -> Session {
            mediaSessionRows[row.id] = row
            let date = row.date("starts_at") ?? Date()
            let content = SessionNoteCodec.decode(row.text("note"))
            let media = sessionMedia(row, indexed: mediaBySession[row.id] ?? [])
            return Session(id: row.id, title: row.text("title"), day: dateText(date, "EEE"), date: Int(dateText(date, "d")) ?? 1,
                           month: dateText(date, "MMM"), time: dateText(date, "h:mm a"), gym: row.text("venue"), organizer: localID(row.text("organizer")),
                           privacy: Privacy(rawValue: row.text("join_mode")) ?? .friends,
                           people: (guestsBySession[row.id] ?? []).map { guest in
                               let note = declineNotes[row.id + "|" + guest.text("user_id")]
                               return Attendee(id: localID(guest.text("user_id")), status: RSVP(rawValue: guest.text("rsvp")) ?? .invited, attended: guest.flag("attended"),
                                               declineNote: guest.text("rsvp") == "declined" ? note : nil)
                           },
                           note: content.note.isEmpty ? nil : content.note, focusItems: content.focus, startsAt: date,
                           photos: media.sources,
                           photoContributions: media.contributions, mediaLoading: media.loading, usesMediaGallery: media.usesGallery,
                           postAudience: PostAudience(rawValue: row.text("post_audience")) ?? .friends,
                           seriesID: row.text("series_id").isEmpty ? nil : row.text("series_id"))
        }
        let sessions = (model.snapshot.sessions + historical)
            .filter { seenSessions.insert($0.id).inserted }.filter { row in
                ["planned", "completed"].contains(row.text("status")) &&
                (row.text("organizer") == userID || model.attendees(row.id).contains { $0.text("user_id") == userID && $0.text("rsvp") == "going" })
            }.map(sessionValue)
        let plannedIDs = Set((model.snapshot.sessions + historical).filter { $0.text("status") == "planned" }.map(\.id))
        let completedIDs = Set((model.snapshot.sessions + historical).filter { $0.text("status") == "completed" }.map(\.id))
        ui.upcoming = sessions.filter { plannedIDs.contains($0.id) && ($0.organizer == "me" || $0.status(of: "me") != nil) }
        ui.sessionMediaAvailable = model.snapshot.session_media_available == true
        ui.sharedSessionIDs = Set((model.snapshot.shared_session_ids ?? []) + model.snapshot.posts.map { $0.text("session_id") })
        let quickLogDetailsAvailable = model.snapshot.quick_log_details_available == true
        let serverTechniques = model.snapshot.quick_log_techniques?.compactMap { row -> QuickLogTechnique? in
            let id = row.text("id"), name = row.text("name")
            return id.isEmpty || name.isEmpty ? nil : QuickLogTechnique(id: id, name: name)
        }
        ui.quickLogDayAvailable = hasProfile && model.snapshot.quick_log_day_available == true
        ui.quickLogHabitsAvailable = hasProfile && model.snapshot.quick_log_habit_check_ins != nil
        var quickMarks: [String: [String: BadHabitOutcome]] = [:]
        var matchedMarks: [String: [String: BadHabitOutcome]] = [:]
        for row in model.snapshot.quick_log_habit_check_ins ?? [] {
            guard let outcome = BadHabitOutcome(rawValue: row.text("outcome")) else { continue }
            let habit = row.text("habit_id"), log = row.text("quick_log_id")
            if log.isEmpty { matchedMarks[row.text("session_id"), default: [:]][habit] = outcome }
            else { quickMarks[log, default: [:]][habit] = outcome }
        }
        ui.matchedHabitOutcomes = matchedMarks
        ui.applyServerQuickLogs((model.snapshot.quick_logs ?? []).compactMap { row in
            guard let at = row.date("logged_at") else { return nil }
            return QuickLog(id: row.id, loggedOn: row.text("logged_on"), loggedAt: at,
                            timezone: row.text("timezone"), hits: quickLogHits(row), habitOutcomes: quickMarks[row.id] ?? [:])
        }, serverDetailsAuthoritative: quickLogDetailsAvailable && model.snapshot.quick_log_techniques != nil
            && !ui.preservingLegacyQuickLogDetails)
        if hasProfile {
            ui.applyServerQuickLogTechniques(serverTechniques, detailsAvailable: quickLogDetailsAvailable)
        }
        ui.completedSessions = sessions.filter { completedIDs.contains($0.id) }
        if ui.privateReflectionsAvailable {
            ui.badHabits = (model.snapshot.bad_habits ?? []).compactMap { row in
                let title = row.text("title")
                return title.isEmpty ? nil : BadHabit(id: row.id, title: title, createdAt: row.date("created_at") ?? .distantPast)
            }.sorted { $0.createdAt < $1.createdAt }
            let checkIns = (model.snapshot.bad_habit_check_ins ?? []).compactMap { row -> BadHabitCheckIn? in
                guard let outcome = BadHabitOutcome(rawValue: row.text("outcome")) else { return nil }
                return BadHabitCheckIn(id: row.id, habitID: row.text("habit_id"), sessionID: row.text("session_id"),
                                       outcome: outcome, createdAt: row.date("created_at") ?? .distantPast)
            }
            let bySession = Dictionary(grouping: checkIns, by: \.sessionID)
            ui.privateReflections = (model.snapshot.private_reflections ?? []).map { row in
                PrivateReflection(id: row.id, sessionID: row.text("session_id"), note: row.text("note"),
                                  updatedAt: row.date("updated_at") ?? .distantPast,
                                  checkIns: (bySession[row.text("session_id")] ?? []).sorted { $0.createdAt < $1.createdAt })
            }
        } else {
            ui.badHabits = []
            ui.privateReflections = []
        }
        let rhythm = model.snapshot.rhythm_sessions ?? model.snapshot.sessions.compactMap { row -> RhythmSession? in
            guard let start = row.date("starts_at") else { return nil }
            return RhythmSession(id: row.id, starts_at: ISO8601DateFormatter().string(from: start), status: row.text("status"),
                                 organizer: row.text("organizer"), session_participants: model.attendees(row.id).map {
                RhythmSession.Participation(user_id: $0.text("user_id"), rsvp: $0.text("rsvp"), attended: $0.flag("attended"))
            })
        }
        ui.rhythmSessionDates = rhythm.compactMap { $0.loggedDate(for: userID, now: now) }
        // Friends' open plans for Activity › Open from your crew, until you answer or they start.
        let personalSessionIDs = Set(sessions.map(\.id))
        ui.discoverableSessions = (model.snapshot.activity_sessions ?? []).filter { row in
            row.text("status") == "planned" && row.text("join_mode") == "link" && row.text("organizer") != userID &&
            !personalSessionIDs.contains(row.id) && (row.date("starts_at") ?? .distantPast) > now &&
            !model.attendees(row.id).contains { $0.text("user_id") == userID }
        }.map(sessionValue)
        let tagsByPost = Dictionary(grouping: model.snapshot.tags.filter { $0.flag("visible") }) { $0.text("post_id") }
        let likesByPost = Dictionary(grouping: model.snapshot.likes) { $0.text("post_id") }
        let commentsByPost = Dictionary(grouping: model.snapshot.comments) { $0.text("post_id") }
        ui.posts = model.snapshot.posts.filter { $0.text("deleted_at").isEmpty && !deletingPosts.contains($0.id) }.sorted(by: SocialRow.newestPostFirst).map { row in
            let date = row.date("occurred_at") ?? Date()
            return Post(id: row.id, organizer: localID(row.text("author")), title: row.text("title"), gym: row.text("venue"),
                        date: dateText(date, "EEE, MMM d"), ago: RelativeDateTimeFormatter().localizedString(for: row.date("published_at") ?? date, relativeTo: Date()),
                        photo: photos[row.text("media_id")], participants: (tagsByPost[row.id] ?? []).map { localID($0.text("user_id")) },
                        caption: row.text("caption"), likes: (likesByPost[row.id] ?? []).map { localID($0.text("user_id")) }, extraComments: row.number("extra_comments"), extraLikes: row.number("other_likes"),
                        comments: postComments(row.id, rows: commentsByPost[row.id] ?? []),
                        focusItems: model.session(row.text("session_id")).map { SessionNoteCodec.decode($0.text("note")).focus } ?? [],
                        occurredAt: date, media: (row.values["media_ids"]?.strings ?? []).compactMap { photos[$0] },
                        previewKeys: [model.validatedOwner ?? ""] + (mediaBySession[row.text("session_id")] ?? []).map { $0.id + ($0.flag("preview_ready") ? "+" : "") },
                        expectedMediaCount: row.values["media_ids"]?.strings.count ?? (row.text("media_id").isEmpty ? 0 : 1),
                        sessionID: row.text("session_id"), audience: PostAudience(rawValue: row.text("audience")) ?? .friends,
                        photoContributions: (mediaBySession[row.text("session_id")] ?? []).filter {
                            $0.flag("session_photo")
                                && $0.text("state") == "ready" && $0.text("owner") != row.text("author")
                        }.sorted { $0.id < $1.id }.map {
                            sessionPhoto($0)
                        })
        }
        ui.toComplete = ui.upcoming.filter { session in
            session.organizer == "me" && (session.startsAt ?? .distantFuture) <= now
        }.sorted {
            let first = $0.startsAt ?? .distantPast, second = $1.startsAt ?? .distantPast
            return first == second ? $0.id < $1.id : first > second
        }.first
        syncSharedGoals(userID)
        ui.circle = (model.snapshot.circle ?? []).map { row in
            CirclePerson(id: localID(row.text("id")), mutual: (row.values["mutual"]?.strings ?? []).map(localID))
        }
        // Older caches and QR connections also represent mutual follows.
        ui.following = Set((model.snapshot.follows ?? []).map { localID($0.text("followee")) }).union(ui.friends.map(\.id))
        // Once invitation_previews is available it is the authoritative list of
        // actionable invitations. A cancelled session can linger in an older
        // training_invitations projection, but it must not retain RSVP controls.
        let previewIDs = model.snapshot.invitation_previews.map { Set($0.map(\.id)) }
        ui.trainingInvitations = (model.snapshot.training_invitations ?? []).filter { row in
            previewIDs?.contains(row.text("id")) ?? true
        }.map { row in
            let host = localID(row.text("organizer"))
            if ui.people[host] == nil {
                ui.people[host] = Person(id: host, name: row.text("organizer_name"), belt: .white, stripes: 0, gym: "", hue: .coral)
            }
            let seriesID = row.text("series_id")
            return TrainingInvitation(id: row.text("id"), organizer: host,
                                      seriesID: seriesID.isEmpty ? nil : seriesID)
        }
        // Invitation details stay separate from accepted plans and training history.
        let previews = Dictionary((model.snapshot.invitation_previews ?? []).map { ($0.text("id"), $0) }, uniquingKeysWith: { first, _ in first })
        // Old caches may still contain invited sessions. Use them only when the
        // backend predates invitation_previews; otherwise an absent preview is a
        // revocation, cancellation, completion or block.
        if model.snapshot.invitation_previews == nil {
            for row in model.snapshot.sessions where row.text("organizer") != userID && model.attendees(row.id).contains(where: { $0.text("user_id") == userID && $0.text("rsvp") == "invited" }) {
                let seriesID = row.text("series_id")
                if let existing = ui.trainingInvitations.firstIndex(where: { $0.id == row.id }) {
                    if !seriesID.isEmpty { ui.trainingInvitations[existing].seriesID = seriesID }
                } else {
                    ui.trainingInvitations.append(TrainingInvitation(id: row.id, organizer: localID(row.text("organizer")),
                                                                     seriesID: seriesID.isEmpty ? nil : seriesID))
                }
            }
        }
        for i in ui.trainingInvitations.indices {
            guard let preview = previews[ui.trainingInvitations[i].id] else { continue }
            let title = preview.text("title"), venue = preview.text("venue")
            let seriesID = preview.text("series_id")
            ui.trainingInvitations[i].title = title.isEmpty ? nil : title
            ui.trainingInvitations[i].gym = venue.isEmpty ? nil : venue
            ui.trainingInvitations[i].seriesID = seriesID.isEmpty ? nil : seriesID
            guard let date = preview.date("starts_at"),
                  let value = preview.values["participants"], let data = try? JSONEncoder().encode(value),
                  let participants = try? JSONDecoder().decode([SocialRow].self, from: data) else { continue }
            for participant in participants {
                let pid = localID(participant.text("user_id"))
                if pid != "me", ui.people[pid] == nil {
                    ui.people[pid] = Person(id: pid, name: participant.text("name"), belt: .white, stripes: 0, gym: "", hue: .coral)
                }
            }
            let content = SessionNoteCodec.decode(preview.text("note"))
            ui.trainingInvitations[i].details = Session(
                id: preview.id, title: title, day: dateText(date, "EEE"), date: Int(dateText(date, "d")) ?? 1,
                month: dateText(date, "MMM"), time: dateText(date, "h:mm a z"), gym: venue,
                organizer: ui.trainingInvitations[i].organizer,
                privacy: Privacy(rawValue: preview.text("join_mode")) ?? .friends,
                people: participants.map { Attendee(id: localID($0.text("user_id")), status: RSVP(rawValue: $0.text("rsvp")) ?? .invited) },
                note: content.note.isEmpty ? nil : content.note, focusItems: content.focus, startsAt: date,
                seriesID: seriesID.isEmpty ? nil : seriesID)
        }
        // Session-day reminders are push-only (the server hides them too).
        ui.notifications = model.snapshot.notifications.filter { $0.text("kind") != "session_today" }.map { row in
            let kind = AppNotification.Kind(rawValue: row.text("kind")) ?? .published
            // Open mat reviews carry a headline (title) and the admin's note (message).
            // Other rows (a decline note) carry their quote separately.
            let quote = kind.isOpenMat ? row.text("message") : row.text("quote")
            return AppNotification(id: row.id, kind: kind,
                            who: localID(row.text("actor")), session: row.text("entity_id"),
                            text: kind.isOpenMat ? row.text("title") : row.text("message"),
                            quote: quote.isEmpty ? nil : quote,
                            time: RelativeDateTimeFormatter().localizedString(for: row.date("created_at") ?? Date(), relativeTo: Date()), unread: row.text("read_at").isEmpty)
        }
    }
    private func sessionMedia(_ row: SocialRow, indexed: [SocialRow]? = nil) -> (sources: [String], contributions: [SessionPhoto]?, loading: Bool, usesGallery: Bool) {
        let ready = (indexed ?? model.snapshot.media.filter { $0.text("session_id") == row.id }).filter { $0.text("state") == "ready" }
        let galleryIDs: [String]?
        if case .array(let values)? = row.values["media_ids"] { galleryIDs = values.compactMap(\.string) }
        else { galleryIDs = nil }
        let legacyHost = ready.sorted {
            let a = $0.text("created_at"), b = $1.text("created_at")
            return a == b ? $0.id < $1.id : a > b
        }.filter { model.snapshot.participant_photos_available != true || ($0.flag("session_photo") && $0.text("owner") == row.text("organizer")) }
        let sources = galleryIDs?.compactMap { photos[$0] } ?? legacyHost.compactMap { photos[$0.id] }
        let loading = galleryIDs?.contains { photos[$0] == nil } ?? legacyHost.contains { photos[$0.id] == nil }
        guard model.snapshot.participant_photos_available == true else { return (sources, nil, loading, galleryIDs != nil) }
        var contributions = ready.filter { $0.flag("session_photo") && (galleryIDs == nil || $0.text("owner") != row.text("organizer")) }
            .sorted {
                let a = $0.text("owner") == row.text("organizer"), b = $1.text("owner") == row.text("organizer")
                return a != b ? a : $0.id < $1.id
            }.map { sessionPhoto($0) }
        if let galleryIDs {
            contributions.insert(contentsOf: galleryIDs.map {
                SessionPhoto(id: $0, author: localID(row.text("organizer")), source: photos[$0], comments: photoComments($0))
            }, at: 0)
        }
        return (sources, contributions, loading, galleryIDs != nil)
    }

    private func photoComments(_ mediaID: String) -> [Comment] {
        (model.snapshot.photo_comments ?? []).filter { $0.text("media_id") == mediaID }
            .sorted { ($0.text("created_at"), $0.id) < ($1.text("created_at"), $1.id) }
            .map { Comment(who: localID($0.text("author")), text: $0.text("body"), cloudID: $0.id, createdAt: $0.date("created_at")) }
    }

    private func sessionPhoto(_ row: SocialRow) -> SessionPhoto {
        SessionPhoto(id: row.id, author: localID(row.text("owner")), source: photos[row.id], comment: row.text("comment"), comments: photoComments(row.id))
    }

    private struct PhotoRequest: Sendable {
        let id: String
        let key: String
        let bucket: String
    }

    private func isVisible(_ request: PhotoRequest) -> Bool {
        switch request.bucket {
        case "avatars":
            return model.snapshot.profiles.contains { $0.text("avatar_key") == request.key }
        case "goal-media":
            return (model.snapshot.shared_goals ?? []).contains {
                $0.text("owner") != model.userID && ($0.values["media"]?.strings ?? []).contains(request.key)
            }
        default:
            return model.snapshot.media.contains { $0.id == request.id && $0.text("object_key") == request.key }
        }
    }

    func feedPreviews(_ post: String) async -> [String] {
        guard usesProductionLoader, let owner = model.userID, model.validatedOwner == owner,
              model.snapshot.mobile_latency_v1 == true, let row = model.snapshot.posts.first(where: { $0.id == post }) else { return [] }
        let ids = row.values["media_ids"]?.strings ?? []
        let selected = ids.isEmpty ? [row.text("media_id")] : ids
        var sources: [String] = []
        for id in selected {
            guard !Task.isCancelled, model.userID == owner else { return [] }
            guard let m = model.snapshot.media.first(where: { $0.id == id }) else { continue }
            let key = m.text("object_key")
            if !m.flag("preview_ready") && SessionMedia.isVideo(key) { continue }
            let stored = m.flag("preview_ready") ? key + ".preview.jpg" : key
            let path = await diskPhotos.previewURL(owner: owner, key: stored)
            if !FileManager.default.fileExists(atPath: path.path) {
                guard let bytes = try? await imageLoader(stored, "session-photos"), !Task.isCancelled, model.userID == owner,
                      model.snapshot.media.contains(where: { $0.id == id && $0.text("object_key") == key }) else { continue }
                await diskPhotos.save(bytes, owner: owner, key: stored)
            }
            guard model.userID == owner, model.snapshot.media.contains(where: { $0.id == id && $0.text("object_key") == key }) else { return [] }
            sources.append(path.path)
        }
        return sources
    }

    private func removeDownloadedFile(_ path: String) {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard url.deletingLastPathComponent().path == FileManager.default.temporaryDirectory.standardizedFileURL.path,
              url.lastPathComponent.hasPrefix("matmind-photo-") || url.lastPathComponent.hasPrefix("matmind-avatar-") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func loadPhotos() async {
        syncIfNeeded()
        // Snapshot changes and pull-to-refresh can overlap. Share the running batch,
        // then check the latest snapshot for newly visible photos or failed downloads.
        while let active = photoLoad {
            await active.task.value
            guard !Task.isCancelled else { return }
        }
        guard let owner = model.userID else { return }
        let generation = photoGeneration
        if model.validatedOwner == owner, let stamp = model.snapshot.server_time, prunedSnapshot != stamp {
            prunedSnapshot = stamp
            let allowed = model.snapshot.media.flatMap { row -> [String] in
                let key = row.text("object_key")
                return row.flag("preview_ready") ? [key, key + ".preview.jpg"] : [key]
            }
            await diskPhotos.retain(owner: owner, keys: allowed)
            guard model.userID == owner, photoGeneration == generation else { return }
        }
        let avatarKeys = Set(model.snapshot.profiles.map { $0.text("avatar_key") }.filter { !$0.isEmpty })
        let goalKeys = Set((model.snapshot.shared_goals ?? []).filter { $0.text("owner") != owner }.flatMap { $0.values["media"]?.strings ?? [] })
        var revokedPaths: [String] = []
        for key in Array(avatarPhotos.keys) where !avatarKeys.contains(key) {
            if let path = avatarPhotos.removeValue(forKey: key) {
                revokedPaths.append(path)
                removeDownloadedFile(path)
            }
        }
        for key in Array(goalPhotos.keys) where !goalKeys.contains(key) {
            if let path = goalPhotos.removeValue(forKey: key) {
                revokedPaths.append(path)
                removeDownloadedFile(path)
            }
        }
        let mediaIDs = Set(model.snapshot.media.map(\.id))
        for id in Array(photos.keys) where !mediaIDs.contains(id) {
            if let path = photos.removeValue(forKey: id) {
                revokedPaths.append(path)
                removeDownloadedFile(path)
            }
        }
        if !revokedPaths.isEmpty {
            Task { await MMImageLoader.shared.revoke(sources: revokedPaths) }
        }
        // Put Activity media and avatars ahead of reference media for shared goals.
        let feedRanks = Dictionary(model.snapshot.posts.enumerated().map {
            ($0.element.text("session_id"), $0.offset)
        }, uniquingKeysWith: min)
        let selectedSession: String?
        switch ui.path.last {
        case .post(let id, _, _): selectedSession = model.snapshot.posts.first { $0.id == id }?.text("session_id")
        case .session(let id), .complete(let id): selectedSession = id
        default: selectedSession = nil
        }
        let viewportFeed = usesProductionLoader && model.snapshot.mobile_latency_v1 == true && ui.tab == .activity && ui.path.isEmpty
        let requests = model.snapshot.media.filter { row in
            guard photos[row.id] == nil, !viewportFeed else { return false }
            if usesProductionLoader && model.snapshot.mobile_latency_v1 == true && selectedSession == nil && SessionMedia.isVideo(row.text("object_key")) { return false }
            if usesProductionLoader, let selectedSession { return row.text("session_id") == selectedSession }
            return true
        }.sorted {
            (feedRanks[$0.text("session_id")] ?? Int.max) < (feedRanks[$1.text("session_id")] ?? Int.max)
        }.map {
            PhotoRequest(id: $0.id, key: $0.text("object_key"), bucket: "session-photos")
        }
        let avatars = avatarKeys.sorted().filter { avatarPhotos[$0] == nil }.map {
            PhotoRequest(id: $0, key: $0, bucket: "avatars")
        }
        let goalRequests = viewportFeed ? Set<String>() : goalKeys
        let goals = goalRequests.sorted().filter { goalPhotos[$0] == nil }.map {
            PhotoRequest(id: $0, key: $0, bucket: "goal-media")
        }
        // Alternate avatars and feed media so neither waits behind the other category.
        var pending: [PhotoRequest] = []
        for index in 0..<max(avatars.count, requests.count) {
            if index < avatars.count { pending.append(avatars[index]) }
            if index < requests.count { pending.append(requests[index]) }
        }
        pending.append(contentsOf: goals)
        guard !pending.isEmpty else { return }
        let batchID = UUID()
        let task = Task { @MainActor in
            defer { if self.photoLoad?.id == batchID { self.photoLoad = nil } }
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<min(4, pending.count) {
                    let request = pending.removeFirst()
                    group.addTask { @MainActor in
                        await self.loadPhoto(request, owner: owner, generation: generation)
                    }
                }
                while await group.next() != nil {
                    guard !Task.isCancelled else { group.cancelAll(); return }
                    if !pending.isEmpty {
                        let request = pending.removeFirst()
                        group.addTask { @MainActor in
                            await self.loadPhoto(request, owner: owner, generation: generation)
                        }
                    }
                }
            }
        }
        photoLoad = (batchID, task)
        await task.value
    }

    private func loadPhoto(_ request: PhotoRequest, owner: String, generation: UUID) async {
        guard !Task.isCancelled, model.userID == owner, photoGeneration == generation, isVisible(request) else { return }
        do {
            // Session object keys are immutable. Require a current server audience
            // before consulting files persisted by a previous process.
            let ext = URL(fileURLWithPath: request.key).pathExtension
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("matmind-photo-\(UUID().uuidString).\(ext)")
            if usesProductionLoader && SessionMedia.isVideo(request.key) {
                try await model.backend.download(key: request.key, bucket: request.bucket, owner: owner, to: path)
            } else {
                let reusable = usesProductionLoader && model.validatedOwner == owner && request.bucket == "session-photos"
                let cached = reusable ? await diskPhotos.read(owner: owner, key: request.key) : nil
                let data: Data
                if let cached { data = cached }
                else { data = try await imageLoader(request.key, request.bucket) }
                guard !Task.isCancelled, model.userID == owner, photoGeneration == generation, isVisible(request) else { return }
                if reusable && cached == nil { await diskPhotos.save(data, owner: owner, key: request.key) }
                try await Task.detached(priority: .utility) { try data.write(to: path, options: .atomic) }.value
            }
            guard !Task.isCancelled, model.userID == owner, photoGeneration == generation, isVisible(request) else {
                try? FileManager.default.removeItem(at: path)
                return
            }
            switch request.bucket {
            case "avatars": avatarPhotos[request.key] = path.path
            case "goal-media": goalPhotos[request.key] = path.path
            default: photos[request.id] = path.path
            }
            // Reveal every completed photo; a slow or failed neighbour must not hold it up.
            applyDownloadedPhoto(request, path: path.path)
        } catch {
            // Leave the entry missing so the next refresh can retry it.
        }
    }

    /// Downloads change media only. In particular, preserve comment identities,
    /// optimistic edits and the calendar/widget state while a batch arrives.
    private func applyDownloadedPhoto(_ request: PhotoRequest, path: String) {
        switch request.bucket {
        case "avatars":
            for row in model.snapshot.profiles where row.text("avatar_key") == request.key {
                let id = localID(row.id)
                if id == "me" { ui.me.photo = path }
                else if ui.people[id] != nil { ui.people[id]?.photo = path }
            }
        case "goal-media":
            // Only shared references depend on these downloads.
            syncSharedGoals(model.userID ?? "")
        default:
            guard let row = model.snapshot.media.first(where: { $0.id == request.id }) else { return }
            let sessionID = row.text("session_id")
            func update(_ sessions: inout [Session]) {
                for i in sessions.indices where sessions[i].id == sessionID {
                    let media = sessionMediaForDownloadedPhoto(sessions[i])
                    sessions[i] = media
                }
            }
            update(&ui.upcoming)
            update(&ui.completedSessions)
            update(&ui.discoverableSessions)
            if let session = ui.toComplete, session.id == sessionID {
                ui.toComplete = sessionMediaForDownloadedPhoto(session)
            }
            for i in ui.trainingInvitations.indices {
                if let session = ui.trainingInvitations[i].details, session.id == sessionID {
                    ui.trainingInvitations[i].details = sessionMediaForDownloadedPhoto(session)
                }
            }
            for i in ui.posts.indices {
                guard let post = model.snapshot.posts.first(where: { $0.id == ui.posts[i].id }),
                      post.text("session_id") == sessionID || post.text("media_id") == request.id else { continue }
                ui.posts[i].photo = photos[post.text("media_id")]
                ui.posts[i].media = (post.values["media_ids"]?.strings ?? []).compactMap { photos[$0] }
                for j in ui.posts[i].photoContributions.indices {
                    let id = ui.posts[i].photoContributions[j].id
                    ui.posts[i].photoContributions[j].source = photos[id]
                }
            }
        }
    }

    private func sessionMediaForDownloadedPhoto(_ session: Session) -> Session {
        // Historical training rows may not live in snapshot.sessions; keep the
        // already-resolved membership/order rather than rebuilding the session.
        var result = session
        if let row = mediaSessionRows[session.id] {
            let media = sessionMedia(row)
            result.photos = media.sources
            result.mediaLoading = media.loading
        } else if let slots = session.photoContributions {
            result.photos = slots.compactMap { photos[$0.id] }
            result.mediaLoading = slots.contains { photos[$0.id] == nil }
        }
        if var slots = result.photoContributions {
            for i in slots.indices { slots[i].source = photos[slots[i].id] }
            result.photoContributions = slots
        }
        return result
    }

    /// Goals shared with you (pending or accepted), and who your own shared goals went to.
    private func syncSharedGoals(_ userID: String) {
        let goalRows = model.snapshot.shared_goals ?? []
        let shareRows = model.snapshot.goal_shares ?? []
        let mine = goalRows.filter { $0.text("owner") == userID }
        ui.sharedGoalIDs = Dictionary(mine.map { ($0.text("client_id"), $0.id) }, uniquingKeysWith: { first, _ in first })
        for row in mine { uploadedGoalPhotos.formUnion(row.values["media"]?.strings ?? []) }
        let mineIDs = Set(mine.map(\.id))
        var answers: [String: [String: String]] = [:]
        for row in shareRows where mineIDs.contains(row.text("goal_id")) {
            answers[row.text("goal_id"), default: [:]][localID(row.text("recipient"))] = row.text("status")
        }
        ui.goalRecipients = answers
        ui.sharedGoals = goalRows.filter { $0.text("owner") != userID }.compactMap { row in
            guard let share = shareRows.first(where: { $0.text("goal_id") == row.id && $0.text("recipient") == userID }),
                  let status = SharedGoal.Status(rawValue: share.text("status")) else { return nil }
            return SharedGoal(id: row.id, owner: localID(row.text("owner")), title: row.text("title"), notes: row.text("notes"),
                              links: row.values["links"]?.strings ?? [],
                              photos: (row.values["photos"]?.strings ?? []).compactMap { goalPhotos[$0] },
                              parts: sharedParts(row.values["parts"], goal: row.id),
                              status: status, sharedAt: share.date("created_at"))
        }
    }

    private func sharedParts(_ value: ArchiveValue?, goal: String) -> [GoalPart] {
        guard let value, case .array(let items) = value else { return [] }
        return items.enumerated().compactMap { index, item in
            guard case .object(let part) = item else { return nil }
            var result = GoalPart(id: part["id"]?.string ?? "\(goal)-\(index)", title: part["title"]?.string ?? "",
                                  notes: part["notes"]?.string ?? "", link: part["link"]?.string ?? "",
                                  photos: (part["photos"]?.strings ?? []).compactMap { goalPhotos[$0] })
            if let raw = part["noteItems"], let data = try? JSONEncoder().encode(raw),
               var notes = try? JSONDecoder().decode([GoalNote].self, from: data) {
                for i in notes.indices {
                    notes[i].photos = notes[i].photos.compactMap { goalPhotos[$0] }
                    notes[i].videos = notes[i].videos.compactMap { goalPhotos[$0] }
                }
                result.noteItems = notes
            }
            return result
        }
    }
    func track(_ name: String, screen: String, properties: [String: String] = [:]) {
        Task {
            await ProductTelemetry.shared.record(name, screen: screen, properties: properties,
                eventID: name == "quick_log_tapped" ? (properties["creation_attempt_id"].flatMap(UUID.init(uuidString:)) ?? UUID()) : UUID())
            await model.backend.flushTelemetry()
        }
    }
    func setTelemetryConsent(_ enabled: Bool) {
        Task { await model.backend.telemetryConsent(enabled) }
    }
    func authenticate() async {
        await authenticate(provider: "google")
    }
    private func authenticate(provider: String) async {
        await model.authenticate(provider); sync()
        if model.userID != nil, model.me != nil, let pending = model.pendingLink { _ = await connect(pending.absoluteString) }
    }
    func signOut() async { await model.logout(); sync() }
    /// Publishes the widget snapshot, stamped with the server time of the last fetch so
    /// widgets can say "As of …" when the app hasn't refreshed in a while.
    func publishWidgets(now: Date = Date()) {
        let clock = ISO8601DateFormatter(); clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fetched = model.snapshot.server_time.flatMap { clock.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
        ui.publishWidgetSnapshot(now: now, updatedAt: fetched.map { min($0, now) } ?? now)
    }
    private func syncLikes(_ id: String) {
        guard let index = ui.posts.firstIndex(where: { $0.id == id }) else { return }
        ui.posts[index].likes = model.snapshot.likes.filter { $0.text("post_id") == id }.map { localID($0.text("user_id")) }
    }

    func applyInteractionChanges(from old: SocialSnapshot, to new: SocialSnapshot) -> Bool {
        if projectedRevision == model.snapshotRevision, photoOwner == model.userID { return true }
        guard photoOwner == model.userID, old.likes != new.likes || old.comments != new.comments else { return false }
        var core = old
        core.likes = new.likes
        core.comments = new.comments
        guard core == new else { return false }
        let oldLikes = Dictionary(grouping: old.likes) { $0.text("post_id") }
        let newLikes = Dictionary(grouping: new.likes) { $0.text("post_id") }
        for id in Set(oldLikes.keys).union(newLikes.keys) where oldLikes[id] != newLikes[id] { syncLikes(id) }
        let oldComments = Dictionary(grouping: old.comments) { $0.text("post_id") }
        let newComments = Dictionary(grouping: new.comments) { $0.text("post_id") }
        for id in Set(oldComments.keys).union(newComments.keys) where oldComments[id] != newComments[id] { syncComments(id) }
        projectedRevision = model.snapshotRevision
        return true
    }

    func setLike(_ postID: String, liked: Bool) {
        model.setLike(postID, liked: liked)
        syncLikes(postID)
    }
    /// Publish in the button handler, before scheduling any network work.
    func submitComment(_ postID: String, text: String) -> CommentSubmission? {
        if photoOwner != model.userID { sync() }
        guard let owner = model.userID,
              model.snapshot.posts.contains(where: { $0.id == postID }),
              !pendingComments.contains(where: { $0.postID == postID && $0.comment.text == text && !$0.saved }) else { return nil }
        let comment = Comment(who: "me", text: text, createdAt: Date(), sending: true)
        pendingComments.append(PendingComment(postID: postID, owner: owner, comment: comment,
                                             knownIDs: Set(model.snapshot.comments.map(\.id))))
        syncComments(postID)
        let save = Task { [self] in
            let saved = await model.addComment(postID: postID, body: text)
            guard model.userID == owner,
                  let index = pendingComments.firstIndex(where: { $0.comment.id == comment.id }) else { return false }
            if saved {
                pendingComments[index].saved = true
            } else {
                pendingComments.remove(at: index)
                ui.failedCommentDrafts[postID] = text
            }
            syncComments(postID)
            return saved
        }
        return CommentSubmission(id: comment.id, save: save)
    }

    private func syncComments(_ postID: String) {
        guard model.snapshot.posts.contains(where: { $0.id == postID }) else {
            ui.posts.removeAll { $0.id == postID }
            return
        }
        let comments = postComments(postID)
        if let index = ui.posts.firstIndex(where: { $0.id == postID }) {
            ui.posts[index].comments = comments
        }
    }

    private func postComments(_ postID: String, rows indexed: [SocialRow]? = nil) -> [Comment] {
        let rows = (indexed ?? model.snapshot.comments.filter { $0.text("post_id") == postID }).filter { !deletingComments.contains($0.id) }
        var unmatched: [Comment] = []
        var confirmed: Set<UUID> = []
        var matchedRows: Set<String> = []
        for pending in pendingComments where pending.postID == postID && pending.owner == model.userID {
            // The existing command returns no comment ID. Match only new rows by
            // this author, consuming each once even for repeated identical text.
            if let row = rows.first(where: { !pending.knownIDs.contains($0.id) && !matchedRows.contains($0.id)
                && (commentIDs[$0.id] == nil || commentIDs[$0.id] == pending.comment.id)
                && $0.text("author") == pending.owner && $0.text("body") == pending.comment.text }) {
                commentIDs[row.id] = pending.comment.id
                matchedRows.insert(row.id)
                if pending.saved { confirmed.insert(pending.comment.id) }
            } else {
                var comment = pending.comment
                comment.sending = !pending.saved
                unmatched.append(comment)
            }
        }
        pendingComments.removeAll { confirmed.contains($0.comment.id) }
        return rows.map { row in
            let id = commentIDs[row.id] ?? UUID(uuidString: row.id) ?? UUID()
            commentIDs[row.id] = id
            return Comment(id: id, who: localID(row.text("author")), text: row.text("body"),
                           cloudID: row.id, createdAt: row.date("created_at"))
        } + unmatched
    }
    /// A deliberate pull must read after the gesture, rather than joining a
    /// background snapshot that may predate a friend's latest publication.
    func refreshActivity() async {
        await model.refresh(force: true)
        sync()
        await loadPhotos()
    }

    func saveQuickLogDay(_ write: QuickLogDayWrite, owner: String) async -> QuickLogDaySave {
        guard model.userID == owner else { return .rejected }
        var payload: [String: Any] = ["logged_on": write.day, "timezone": write.timezone,
                                      "tracked": write.row != nil, "removed": write.removed.sorted()]
        if write.onlyRemoved == true { payload["only_removed"] = true }
        if let row = write.row {
            payload["id"] = row.id
            await ProductTelemetry.shared.record("quick_log_tapped", screen: "quick_log",
                                                properties: ["creation_attempt_id": write.key.uuidString.lowercased()], eventID: write.key)
        }
        do {
            let result = try await model.backend.command("set_quick_log_day", payload: payload, key: write.key, expectedOwner: owner)
            guard model.userID == owner else { return .rejected }
            var deleted = Set<String>()
            if case .array(let ids)? = result["removed"] { deleted = Set(ids.compactMap(\.string)) }
            model.snapshot.quick_logs?.removeAll { deleted.contains($0.id) }
            model.snapshot.quick_log_habit_check_ins?.removeAll { deleted.contains($0.text("quick_log_id")) }
            scheduleQuickLogRefresh()
            guard case .object(let fields)? = result["log"] else { return .accepted(nil, deleted) }
            let row = SocialRow(values: fields)
            model.snapshot.quick_logs?.removeAll { $0.id == row.id }
            model.snapshot.quick_logs?.append(row)
            return .accepted(QuickLog(id: row.id, loggedOn: write.day, loggedAt: row.date("logged_at") ?? Date(),
                                      timezone: row.text("timezone"), hits: quickLogHits(row),
                                      habitOutcomes: ui.quickLogs.first { $0.id == row.id }?.habitOutcomes ?? [:]), deleted)
        } catch let error as CloudError {
            if error.sessionExpired {
                let identity = await model.backend.identity()
                if model.userID == owner && (identity == nil || identity == owner) {
                    await signOut()
                    model.error = error.localizedDescription
                }
                return .retry
            }
            if let status = error.status, [408, 409, 429].contains(status) || status >= 500 { return .retry }
            if error.message == "Too many requests. Try again shortly" { return .retry }
            return .rejected
        } catch is URLError {
            return .retry
        } catch {
            return .rejected
        }
    }

    func perform(_ operation: String, _ payload: [String: Any]) async -> Bool {
        if operation == "add_comment", let id = payload["post_id"] as? String, let body = payload["body"] as? String {
            let saved = await model.addComment(postID: id, body: body)
            sync()
            return saved
        }
        if operation == "sign_in_apple" { await authenticate(provider: "apple"); return model.userID != nil }
        if operation == "enable_notifications" { return await enableNotifications() == nil }
        if operation == "delete_account" {
            let owner = model.userID
            await model.deleteAccount()
            if model.userID == nil, let owner {
                UserDefaults.standard.removeObject(forKey: "quick-log-days." + owner)
            }
            sync(); return model.userID == nil
        }
        if operation == "read_notifications" { await model.readInbox(); return true }
        if operation == "load_more_feed" { await model.loadMoreFeed(); await loadPhotos(); return true }
        if operation == "hydrate_post", let id = payload["post_id"] as? String { await model.hydratePost(id); sync(); Task { await loadPhotos() }; return true }
        if operation == "load_more_comments", let id = payload["post_id"] as? String { await model.loadMoreComments(id); sync(); return true }
        if operation == "load_photo_comments", let id = payload["media_id"] as? String,
           let time = payload["before_time"] as? String, let beforeID = payload["before_id"] as? String {
            let count = await model.loadPhotoComments(media: id, beforeTime: time, beforeID: beforeID)
            sync()
            return count != nil
        }
        var body = payload
        if let id = body["user_id"] as? String { body["user_id"] = cloudID(id) }
        if ["edit_post", "delete_post"].contains(operation), let id = body["post_id"] as? String {
            body["version"] = model.snapshot.posts.first { $0.id == id }?.number("version")
        }
        let deleting = operation == "delete_post" ? body["post_id"] as? String : nil
        let deletingComment = operation == "delete_comment" ? body["comment_id"] as? String : nil
        if let deleting { deletingPosts.insert(deleting); sync() }
        if let deletingComment { deletingComments.insert(deletingComment); sync() }
        // A delete is already applied on screen, so it doesn't lock the app while it runs.
        // Sharing a goal runs after its sheet has closed, so it doesn't lock the app either,
        // and Follow has already flipped its button.
        let receiptKey = (body["action_id"] as? String).flatMap(UUID.init(uuidString:))
            ?? (operation == "create_quick_log" ? (body["id"] as? String).flatMap(UUID.init(uuidString:)) : nil)
            ?? UUID()
        // A quick log is already on the card (or about to be), so its save neither locks the app nor
        // reloads everything; one reload follows a burst of taps.
        let quickLog = ["create_quick_log", "delete_quick_log", "save_quick_log_hits", "save_quick_log_habits",
                        "save_quick_log_techniques", "migrate_quick_log_details"].contains(operation)
        let addingBadHabit = operation == "add_bad_habit"
        // Acknowledging a suggestion is bookkeeping. It can be triggered by Undo's
        // follow-up sync and must never turn that local action into a global spinner.
        let acknowledgingMatch = operation == "acknowledge_log_match"
        // The open mats waitlist is bookkeeping too: the card shows its own state and
        // nothing in the snapshot changes, so it neither locks the app nor reloads.
        let waitlist = operation == "set_open_mat_waitlist"
            // Open mats live outside the snapshot: the board reloads itself after each write.
            || ["submit_open_mat", "review_open_mat", "set_open_mat_attendance", "unpublish_open_mat", "set_home_city", "set_open_mat_alerts"].contains(operation)
        if operation == "create_quick_log" {
            await ProductTelemetry.shared.record("quick_log_tapped", screen: "quick_log", properties: ["creation_attempt_id": receiptKey.uuidString.lowercased()], eventID: receiptKey)
            Task { await model.backend.flushTelemetry() }
        }
        let result = await model.perform(operation, body, key: receiptKey,
                                         blocking: deleting == nil && deletingComment == nil && !quickLog && !acknowledgingMatch && !waitlist && !["share_goal", "set_follow", "follow_username"].contains(operation),
                                         refresh: !quickLog && !addingBadHabit && !acknowledgingMatch && !waitlist)
        if acknowledgingMatch, result != nil, let id = body["id"] as? String {
            model.snapshot.log_matches?.removeAll { $0.id == id }
        }
        if quickLog, result != nil {
            if operation == "delete_quick_log", let id = body["id"] as? String {
                model.snapshot.quick_logs?.removeAll { $0.id == id }
                model.snapshot.quick_log_habit_check_ins?.removeAll { $0.text("quick_log_id") == id }
            }
            scheduleQuickLogRefresh()
        }
        // The snapshot observer reconciles the rest of the app. The editor only
        // needs the confirmed habit and this log's complete outcome map to close.
        if operation == "save_quick_log_habits", let id = result?["id"]?.string,
           let index = ui.quickLogs.firstIndex(where: { $0.id == id }),
           case .object(let outcomes)? = result?["outcomes"] {
            ui.quickLogs[index].habitOutcomes = outcomes.compactMapValues { value in
                value.string.flatMap(BadHabitOutcome.init(rawValue:))
            }
            if let habit = body["new_habit"] as? [String: String], let habitID = habit["id"] {
                publishConfirmedHabit(habitID)
            }
            return true
        }
        if addingBadHabit, let id = result?["id"]?.string,
           let title = body["title"] as? String {
            model.applyConfirmedBadHabit(id: id, title: title)
            publishConfirmedHabit(id)
            scheduleBadHabitRefresh()
            return true
        }
        // On failure the post or comment comes back and the error alert explains why.
        if let deleting { deletingPosts.remove(deleting) }
        if let deletingComment {
            // Drop it locally too: merged post details and older pages don't remove rows on their own.
            if result != nil { model.snapshot.comments.removeAll { $0.id == deletingComment } }
            deletingComments.remove(deletingComment)
        }
        sync()
        return result != nil
    }
    private func publishConfirmedHabit(_ id: String) {
        guard let row = model.snapshot.bad_habits?.first(where: { $0.id == id }) else { return }
        let habit = BadHabit(id: id, title: row.text("title"), createdAt: row.date("created_at") ?? .distantPast)
        if let index = ui.badHabits.firstIndex(where: { $0.id == id }) {
            ui.badHabits[index] = habit
        } else {
            ui.badHabits.append(habit)
        }
    }
    private func scheduleQuickLogRefresh() {
        quickLogRefresh?.cancel()
        quickLogRefresh = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, self.model.userID != nil else { return }
            await self.model.refresh(force: true)
            guard !Task.isCancelled else { return }
            self.sync()
        }
    }
    private func scheduleBadHabitRefresh() {
        badHabitRefresh?.cancel()
        let owner = model.userID
        badHabitRefresh = Task { [weak self] in
            guard let self, let owner, model.userID == owner else { return }
            await model.refresh(force: true)
            guard !Task.isCancelled, model.userID == owner else { return }
            sync()
        }
    }
    func enableNotifications() async -> String? {
        model.error = nil
        await SocialPushCoordinator.register(in: model, userInitiated: true)
        // Hand the failure to the caller instead of the root alert, which can't show over the Account sheet.
        defer { model.error = nil }
        return model.error
    }
    var supportsTrainingBatch: Bool { model.snapshot.mobile_latency_v1 == true }
    private func trainingFields(_ draft: SessionDraft, date: Date) -> [String: Any] {
        return ["title": draft.title, "starts_at": ISO8601DateFormatter().string(from: date), "timezone": draft.timezone,
                                                          "venue": draft.gym, "note": SessionNoteCodec.encode(note: draft.note, focus: draft.focusItems),
                                                          "invited": draft.past ? [] : draft.invited.map(cloudID), "join_mode": draft.privacy.rawValue]
    }
    func createBatch(_ requests: [SessionCreationRequest]) async -> [String]? {
        guard let owner = model.userID else { return nil }
        var items: [[String: Any]] = []
        for request in requests {
            guard let date = request.draft.startsAt else { return nil }
            var item: [String: Any] = ["key": request.id.uuidString, "payload": trainingFields(request.draft, date: date)]
            if let context = await ProductTelemetry.shared.context(key: request.id, screen: "create"),
               let data = try? JSONEncoder().encode(context) { item["context"] = try? JSONSerialization.jsonObject(with: data) }
            items.append(item)
        }
        guard model.userID == owner, let result = await model.perform("create_session_batch", ["items": items], refresh: false),
              model.userID == owner, case .array(let rows)? = result["items"] else { return nil }
        return rows.compactMap { value in
            guard case .object(let row) = value else { return nil }
            return row["id"]?.string
        }
    }
    func create(_ draft: SessionDraft, key: UUID) async -> String? {
        await ProductTelemetry.shared.record("training_session_creation_started", screen: "create", properties: ["creation_attempt_id": key.uuidString.lowercased(), "attempt_stage": "save"])
        Task { await model.backend.flushTelemetry() }
        guard let date = draft.startsAt, !draft.gym.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            track("training_session_creation_failed", screen: "create", properties: ["creation_attempt_id": key.uuidString.lowercased(), "error_code": "validation", "failure_stage": "frontend_validation"])
            model.error = "Choose a date, time and gym."; return nil
        }
        guard let owner = model.userID else { return nil }
        // A past session's partners are added below as attended, without an invitation
        // to something that already happened.
        var payload = trainingFields(draft, date: date)
        if let recurrence = draft.recurrence, !draft.past {
            payload["interval_weeks"] = recurrence.frequency.rawValue
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: draft.timezone) ?? .current
            if let end = recurrence.endDateKey(calendar: calendar) { payload["ends_on"] = end }
        }
        let atomicPast = draft.past && model.snapshot.mobile_latency_v1 == true
        if atomicPast { payload["attendees"] = draft.invited.map(cloudID) }
        let result = await model.perform(
            atomicPast ? "create_past_session" : draft.recurrence != nil && !draft.past ? "create_recurring_session" : "create_session",
            payload,
            key: key,
            refresh: false
        )
        guard model.userID == owner, let id = result?["id"]?.string else { return nil }
        if case .object(_)? = result?["session"] { return id }
        let alreadyCompleted = draft.past && (model.snapshot.sessions.contains {
            $0.id == id && $0.text("status") == "completed"
        } || ui.completedSessions.contains { $0.id == id })
        var confirmedPartners: [String] = []
        if draft.past && !alreadyCompleted {
            guard let completionKey = UUID(uuidString: id) else { return nil }
            // Past sessions add partners as going, then immediately become a private completed
            // session. None of these acknowledged writes needs a full snapshot in between.
            for person in draft.invited {
                guard model.userID == owner,
                      await model.perform(
                        "manage_participant",
                        ["session_id": id, "user_id": cloudID(person), "remove": false],
                        refresh: false
                      ) != nil else { return nil }
                confirmedPartners.append(person)
            }
            guard model.userID == owner,
                  await model.perform(
                    "mark_training_done",
                    ["session_id": id, "action_id": id, "timezone": draft.timezone],
                    key: completionKey,
                    refresh: false
                  ) != nil else { return nil }
        }
        guard model.userID == owner else { return nil }
        if !alreadyCompleted {
            var values: [String: ArchiveValue] = [
                "id": .string(id),
                "organizer": .string(owner),
                "title": .string(draft.title),
                "starts_at": .string(ISO8601DateFormatter().string(from: date)),
                "timezone": .string(draft.timezone),
                "venue": .string(draft.gym),
                "note": .string(SessionNoteCodec.encode(note: draft.note, focus: draft.focusItems)),
                "join_mode": .string(draft.privacy.rawValue),
                "status": .string(draft.past ? "completed" : "planned"),
                "version": .number(draft.past ? 1 : 0)
            ]
            if let seriesID = result?["series_id"]?.string { values["series_id"] = .string(seriesID) }
            let guests = (draft.past ? confirmedPartners : draft.invited).map { person in
                SocialRow(values: [
                    "session_id": .string(id),
                    "user_id": .string(cloudID(person)),
                    "rsvp": .string(draft.past ? "going" : "invited"),
                    "attended": .bool(draft.past)
                ])
            }
            let host = SocialRow(values: [
                "session_id": .string(id),
                "user_id": .string(owner),
                "rsvp": .string("going"),
                "attended": .bool(draft.past)
            ])
            model.applyConfirmedSession(SocialRow(values: values), participants: [host] + guests)
        }
        return id
    }
    func reconcileCreatedSessions() {
        // Publish every acknowledged row in one UI pass, even for a multi-day batch.
        sync()
        sessionCreationRefresh?.cancel()
        let owner = model.userID
        sessionCreationRefresh = Task { [weak self] in
            guard let self, let owner, model.userID == owner else { return }
            await model.refresh(force: true)
            guard !Task.isCancelled, model.userID == owner else { return }
            sync()
        }
    }
    /// Prepare/upload once per selection. Publishing reuses a photo already saved to the session.
    private func uploadSessionPhoto(_ sessionID: String, photo: String, participant: Bool = false, reservation: [String: ArchiveValue]? = nil) async throws -> String {
        guard let owner = model.userID else { throw CloudError(message: "Sign in to save your photo.") }
        let source = sessionID + ":" + photo
        if let id = uploadedSessionPhotos[source] { return id }
        if let saved = model.snapshot.media.first(where: {
            $0.text("session_id") == sessionID && $0.text("owner") == owner && photos[$0.id] == photo
        }) { return saved.id }
        let file = URL(fileURLWithPath: photo)
        let size = try await Task.detached(priority: .utility) {
            try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        }.value
        guard size > 0, size <= (SessionMedia.isVideo(photo) ? SessionMedia.maxVideoBytes : 10 * 1024 * 1024) else {
            throw CloudError(message: "Choose a smaller file (videos up to 50 MB).")
        }
        guard model.userID == owner else { throw CancellationError() }
        let media: [String: ArchiveValue]
        if let reservation { media = reservation }
        else {
            let mediaKey = reservationKey(source)
            media = try await model.backend.command(participant ? "prepare_participant_photo" : model.snapshot.session_media_available == true ? "prepare_session_media" : "prepare_media", payload: ["session_id": sessionID, "content_type": SessionMedia.contentType(photo)], key: mediaKey)
        }
        guard model.userID == owner else { throw CancellationError() }
        guard let id = media["id"]?.string, let objectKey = media["object_key"]?.string else { throw CloudError(message: "Could not prepare photo.") }
        do { try await model.backend.upload(file: file, objectKey: objectKey, contentType: SessionMedia.contentType(photo), owner: owner) }
        catch let error as ResumableUploadInterruption { throw error }
        catch {
            guard model.userID == owner, !Task.isCancelled else { throw CancellationError() }
            let remote = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: remote) }
            try await model.backend.download(key: objectKey, owner: owner, to: remote)
            let matches = await Task.detached(priority: .utility) {
                FileManager.default.contentsEqual(atPath: file.path, andPath: remote.path)
            }.value
            guard matches else { throw error }
        }
        guard model.userID == owner else { throw CancellationError() }
        if model.snapshot.mobile_latency_v1 == true {
            Task(priority: .utility) {
                guard let preview = await Task.detached(priority: .utility, operation: { Self.previewJPEG(file) }).value,
                      model.userID == owner else { return }
                try? await model.backend.upload(preview.data, objectKey: objectKey + ".preview.jpg", owner: owner, metadata: preview.metadata)
            }
        }
        uploadedSessionPhotos[source] = id
        return id
    }

    private nonisolated static func previewJPEG(_ file: URL) -> (data: Data, metadata: [String: Int])? {
        var metadata = [String: Int]()
        metadata["bytes"] = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        let image: CGImage?
        if SessionMedia.isVideo(file.path) {
            let asset = AVURLAsset(url: file)
            if let track = asset.tracks(withMediaType: .video).first {
                let size = track.naturalSize.applying(track.preferredTransform)
                metadata["width"] = Int(abs(size.width))
                metadata["height"] = Int(abs(size.height))
            }
            let duration = asset.duration.seconds
            if duration.isFinite && duration >= 0 && duration < 1_000_000 { metadata["duration_ms"] = Int(duration * 1000) }
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 768, height: 768)
            image = try? generator.copyCGImage(at: .zero, actualTime: nil)
        } else if let source = CGImageSourceCreateWithURL(file as CFURL, nil) {
            if let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                metadata["width"] = info[kCGImagePropertyPixelWidth] as? Int
                metadata["height"] = info[kCGImagePropertyPixelHeight] as? Int
            }
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 768] as CFDictionary)
        } else { return nil }
        let bytes = NSMutableData()
        guard let image, let destination = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? (bytes as Data, metadata) : nil
    }
    private func reservationKey(_ source: String) -> UUID {
        let mediaKey = mediaKeys[source] ?? model.draft(UUID.self, key: "media-upload:" + source) ?? UUID()
        mediaKeys[source] = mediaKey
        model.saveDraft(mediaKey, key: "media-upload:" + source)
        return mediaKey
    }
    private func uploadGallery(_ media: [String], session: String, onUploaded: ((Int, String) async throws -> Void)? = nil) async throws -> [String] {
        guard let owner = model.userID else { throw CancellationError() }
        var reservations: [Int: [String: ArchiveValue]] = [:]
        if model.snapshot.mobile_latency_v1 == true, model.snapshot.session_media_available == true, media.count > 1 {
            let missing = media.indices.filter { index in
                let path = media[index]
                return uploadedSessionPhotos[session + ":" + path] == nil && !model.snapshot.media.contains {
                    $0.text("session_id") == session && $0.text("owner") == owner && photos[$0.id] == path
                }
            }
            if missing.count > 1 {
                let items: [[String: Any]] = missing.map { index in
                    ["key": reservationKey(session + ":" + media[index]).uuidString,
                     "payload": ["session_id": session, "content_type": SessionMedia.contentType(media[index])]]
                }
                let prepared = try await model.backend.reserveGallery(items, owner: owner)
                guard prepared.count == missing.count, model.userID == owner else { throw CancellationError() }
                reservations = Dictionary(uniqueKeysWithValues: zip(missing, prepared))
            }
        }
        let reserved = reservations
        var ids = Array(repeating: "", count: media.count)
        try await withThrowingTaskGroup(of: (Int, String).self) { group in
            var next = 0
            func enqueue(_ index: Int, in group: inout ThrowingTaskGroup<(Int, String), Error>) {
                group.addTask { @MainActor [self] in
                    (index, try await uploadSessionPhoto(session, photo: media[index], reservation: reserved[index]))
                }
            }
            while next < min(2, media.count) { enqueue(next, in: &group); next += 1 }
            for try await (index, id) in group {
                ids[index] = id
                try await onUploaded?(index, id)
                if next < media.count { enqueue(next, in: &group); next += 1 }
            }
        }
        return ids
    }

    func saveSessionPhoto(_ sessionID: String, photo: String) async -> Bool {
        let owner = model.userID
        do {
            let id = try await uploadSessionPhoto(sessionID, photo: photo)
            guard model.userID == owner else { return false }
            guard await model.perform("save_session_photo", ["session_id": sessionID, "media_id": id], key: UUID(uuidString: id) ?? UUID()) != nil else { return false }
            guard model.userID == owner else { return false }
            photos[id] = photo
            sync()
            return true
        } catch { if model.userID == owner { model.error = error.localizedDescription }; return false }
    }

    func postParticipantPhoto(_ sessionID: String, photo: String, comment: String = "", replacing photoID: String?) async -> Bool {
        guard comment.unicodeScalars.count <= 2000 else { return false }
        guard comment.isEmpty || model.snapshot.participant_photo_comments_available == true || model.snapshot.session_photo_comments_available == true else {
            model.error = "Photo comments aren’t available yet. Please try again after updating."
            return false
        }
        let owner = model.userID
        do {
            let id = try await uploadSessionPhoto(sessionID, photo: photo, participant: true)
            guard model.userID == owner else { return false }
            let payload: [String: Any] = ["session_id": sessionID, "media_id": id, "comment": comment,
                                          "expected_media_id": photoID.map { $0 as Any } ?? NSNull()]
            guard await model.perform("post_participant_photo", payload, key: UUID(uuidString: id) ?? UUID()) != nil,
                  model.userID == owner else { return false }
            photos[id] = photo
            sync()
            ui.showToast("Your photo is in the session", .success)
            return true
        } catch { if model.userID == owner { model.error = error.localizedDescription }; return false }
    }

    func removeParticipantPhoto(_ sessionID: String, photoID: String) async -> Bool {
        guard await model.perform("remove_participant_photo", ["session_id": sessionID, "expected_media_id": photoID],
                                  key: UUID(uuidString: photoID) ?? UUID()) != nil else { return false }
        sync()
        ui.showToast("Your photo was removed")
        return true
    }

    func saveSessionMedia(_ sessionID: String, media: [String]) async -> Bool {
        guard SessionMedia.valid(media) else { return false }
        guard model.snapshot.session_media_available == true else {
            if media.count == 1, let photo = media.first, !SessionMedia.isVideo(photo) { return await saveSessionPhoto(sessionID, photo: photo) }
            model.error = "Couldn’t save your media. Please try again."
            return false
        }
        let owner = model.userID
        do {
            let ids = try await uploadGallery(media, session: sessionID)
            guard model.userID == owner else { return false }
            guard await model.perform("save_session_media", ["session_id": sessionID, "media_ids": ids]) != nil,
                  model.userID == owner else { return false }
            for (id, source) in zip(ids, media) { photos[id] = source }
            sync()
            return true
        } catch { if model.userID == owner { model.error = error.localizedDescription }; return false }
    }

    func publish(_ sessionID: String, photo: String?, caption: String, people: [String]) async -> PublishResult? {
        await publish(sessionID, media: photo.map { [$0] } ?? [], caption: caption, people: people)
    }

    func publish(_ sessionID: String, media: [String], caption: String, people: [String]) async -> PublishResult? {
        guard SessionMedia.valid(media), ui.findSession(sessionID)?.organizer == "me", ShareRule.canPublish(hasPhoto: !media.isEmpty, caption: caption) else { return nil }
        guard let owner = model.userID, sendingMemories.insert(sessionID).inserted else { return nil }
        defer { if model.userID == owner { sendingMemories.remove(sessionID) } }
        let knownIDs = media.map { path in
            uploadedSessionPhotos[sessionID + ":" + path] ?? model.snapshot.media.first {
                $0.text("session_id") == sessionID && $0.text("owner") == owner && photos[$0.id] == path
            }?.id
        }
        do {
            let job = try await publishQueue.stage(owner: owner, session: sessionID, media: media, knownIDs: knownIDs,
                                                   caption: caption, attendees: people.map(cloudID))
            guard model.userID == owner else { return nil }
            ui.showToast("Memory queued for sharing")
            return await sendMemory(job)
        } catch { if model.userID == owner { model.error = error.localizedDescription }; return nil }
    }

    func resumeMemories() async {
        guard let owner = model.userID, model.validatedOwner == owner else { return }
        for job in await publishQueue.pending(owner: owner) {
            guard model.userID == owner else { return }
            if !sendingMemories.insert(job.session).inserted { continue }
            // Another sender may have finished or replaced this job since enumeration.
            if let current = await publishQueue.current(job) { _ = await sendMemory(current) }
            if model.userID == owner { sendingMemories.remove(job.session) }
        }
    }

    private func sendMemory(_ job: MemoryPublishQueue.Job) async -> PublishResult? {
        let owner = job.owner
        let sessionID = job.session
        guard model.userID == owner else { return nil }
        let before = ui.friends
        do {
            let missing = job.files.indices.filter { job.knownIDs[$0] == nil }
            let paths = await publishQueue.paths(job)
            let uploaded = try await uploadGallery(missing.map { paths[$0] }, session: sessionID) { [publishQueue] index, id in
                try await publishQueue.record(job, index: missing[index], mediaID: id)
            }
            var ids = job.knownIDs
            for (index, id) in zip(missing, uploaded) { ids[index] = id }
            let saved = ids.compactMap { $0 }
            guard model.userID == owner, saved.count == job.files.count else { return nil }
            var payload: [String: Any] = ["session_id": sessionID, "caption": job.caption, "attendees": job.attendees]
            if model.snapshot.session_media_available == true { payload["media_ids"] = saved }
            else if saved.count <= 1, !job.files.contains(where: SessionMedia.isVideo) { payload["media_id"] = saved.first }
            else { throw CloudError(message: "Couldn’t share your media. Please try again.") }
            guard let result = await model.perform("complete_and_publish", payload, key: job.id, blocking: false),
                  let id = result["id"]?.string, model.userID == owner else { return nil }
            for (id, path) in zip(saved, job.sources) where FileManager.default.fileExists(atPath: path) { photos[id] = path }
            await publishQueue.complete(job)
            sync()
            Task { await loadPhotos() }
            guard model.userID == owner else { return nil }
            guard let post = ui.post(id) else { model.error = "Published. Refresh Activity to see your post."; return nil }
            let ticks = ui.friends.compactMap { friend -> StreakTick? in
                guard let old = before.first(where: { $0.id == friend.id }), friend.streak > old.streak else { return nil }
                return StreakTick(id: friend.id, from: old.streak, to: friend.streak, friendship: old)
            }
            return PublishResult(post: post, streaks: ticks)
        } catch { model.error = error.localizedDescription; return nil }
    }
    func saveAvatar(_ jpeg: Data) async -> Bool {
        guard let userID = model.userID, let row = model.me else { model.error = "Sign in to change your photo."; return false }
        if avatarUploadPhoto != jpeg { avatarUploadKey = UUID(); avatarUploadPhoto = jpeg }
        let key = "\(userID.lowercased())/\((avatarUploadKey ?? UUID()).uuidString.lowercased()).jpg"
        do { try await model.backend.upload(jpeg, objectKey: key, bucket: "avatars") }
        catch {
            // A retry after a dropped response finds the earlier upload already stored.
            guard let existing = try? await model.backend.image(key: key, bucket: "avatars"), existing == jpeg else {
                model.error = "Couldn't upload your photo: \(error.localizedDescription)"
                return false
            }
        }
        let payload: [String: Any] = ["name": row.text("name"), "belt": row.text("belt"), "stripes": row.number("stripes"),
                                      "gym": row.text("gym"), "timezone": TimeZone.current.identifier, "avatar_key": key]
        guard await model.perform("save_profile", payload) != nil else { sync(); return false }
        avatarUploadKey = nil; avatarUploadPhoto = nil
        await loadPhotos()
        return true
    }
    func friendCode() async -> String? {
        guard let result = await model.perform("friend_token", [:]), let token = result["token"]?.string else { return nil }
        return InvitationLinks.friendCode(token: token).absoluteString
    }
    func connect(_ value: String) async -> String? {
        guard !connecting, !model.busy else { return nil }
        connecting = true
        defer { connecting = false }
        guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)) else { model.error = "Invalid invitation link."; return nil }
        model.handle(url)
        guard model.pendingLink == url else { model.error = "Invalid invitation link."; return nil }
        guard model.userID != nil, let destination = InvitationLinks.parse(url, host: Bundle.main.object(forInfoDictionaryKey: "AppLinkHost") as? String) else {
            model.error = "Sign in and open a valid invitation link."; return nil
        }
        let kind = destination.kind
        let operation = kind == "friend" ? "redeem_friend" : kind == "goal" ? "redeem_goal_link" : "join_link"
        guard let result = await model.perform(operation, ["token": destination.token]) else { return nil }
        if model.pendingLink == url { model.pendingLink = nil }
        sync()
        if kind == "session", let id = result["open_mat_id"]?.string {
            let owner = model.userID
            await ui.loadOpenMats()
            guard owner != nil, model.userID == owner else { return nil }
            ui.go(.openMatDetail(id: id))
            return nil
        }
        if kind == "session", let id = result["id"]?.string { ui.go(.session(id: id)); return nil }
        if kind == "goal", let id = result["id"]?.string {
            // Your own link opens your goal; anyone else's opens the invitation.
            if result["own"] == .bool(true) {
                if let local = ui.sharedGoalIDs.first(where: { $0.value == id })?.key { ui.go(.goal(id: local)) }
            } else {
                ui.go(.sharedGoal(id: id))
            }
            return nil
        }
        return result["id"]?.string
    }
    func sessionInvitationURL(_ sessionID: String) async -> URL? {
        let owner = model.userID
        let url = await invitationURL(sessionID)
        if url == nil, owner != nil, model.userID == owner, !Task.isCancelled {
            ui.showToast("Couldn't prepare the invitation. Try again.")
        }
        return url
    }
    func prepareSessionInvitation(_ sessionID: String) async {
        _ = await invitationURL(sessionID)
    }
    func refreshTrainingInvitation(_ sessionID: String) async {
        guard model.userID != nil else { return }
        await model.hydrateTraining(sessionID)
        sync()
    }
    private func invitationURL(_ sessionID: String) async -> URL? {
        guard let owner = model.userID,
              let session = ui.findSession(sessionID), session.organizer == "me", !ui.isCompleted(session) else { return nil }
        let url = await invitationLinks.url(for: sessionID, owner: owner) { [self] in
            // No global spinner or snapshot refresh for an invitation capability.
            // Background failures stay quiet; the explicit Share action offers retry.
            guard let result = try? await model.backend.command("prepare_session_token", payload: ["session_id": sessionID]),
                  model.userID == owner, let token = result["token"]?.string,
                  let expiration = result["expires_at"]?.string else { return nil }
            let clock = ISO8601DateFormatter()
            clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let expiresAt = clock.date(from: expiration) ?? ISO8601DateFormatter().date(from: expiration) else { return nil }
            return SessionInvitationLinkCache.Link(url: model.link(kind: "session", token: token), expiresAt: expiresAt)
        }
        guard model.userID == owner, let current = ui.findSession(sessionID),
              current.organizer == "me", !ui.isCompleted(current) else { return nil }
        return url
    }
    func copySessionLink(_ sessionID: String) async {
        guard let url = await sessionInvitationURL(sessionID) else { return }
        UIPasteboard.general.url = url
        ui.showToast("Invite link copied", .success)
    }
    func copyOpenMatLink(_ openMatID: String) async -> Bool {
        var payload: [String: Any] = ["id": openMatID]
        if let day = ui.openMat(openMatID)?.nextOn { payload["occurs_on"] = day }
        guard let owner = model.userID,
              let result = await model.perform("open_mat_token", payload),
              model.userID == owner, let token = result["token"]?.string else { return false }
        UIPasteboard.general.url = model.link(kind: "session", token: token)
        return true
    }
    func saveFocus(_ sessionID: String, _ items: [TrainingFocus]) async -> Bool {
        await saveFocus(sessionID, items, blocking: true)
    }
    func saveFocusCompletion(_ sessionID: String, _ items: [TrainingFocus]) async -> Bool {
        await saveFocus(sessionID, items, blocking: false)
    }
    private func saveFocus(_ sessionID: String, _ items: [TrainingFocus], blocking: Bool) async -> Bool {
        guard let row = model.session(sessionID), TrainingFocusTree.isValid(items) else { return false }
        let old = SessionNoteCodec.decode(row.text("note"))
        let result = await model.perform("edit_session_focus", ["session_id": sessionID, "version": row.number("version"),
                                                       "note": SessionNoteCodec.encode(note: old.note, focus: items)], blocking: blocking)
        sync(); return result != nil
    }
    func editSession(_ sessionID: String, title: String, startsAt: Date, gym: String, note: String,
                     focusItems: [TrainingFocus], addedGuests: [String], removedGuests: [String]) async -> Bool {
        guard let row = model.session(sessionID) else { return false }
        let result = await model.perform("edit_session_details", ["session_id": sessionID, "version": row.number("version"), "title": title,
                                                       "starts_at": ISO8601DateFormatter().string(from: startsAt), "timezone": row.text("timezone"),
                                                       "venue": gym, "note": SessionNoteCodec.encode(note: note, focus: focusItems),
                                                       "added_guests": addedGuests, "removed_guests": removedGuests])
        sync(); return result != nil
    }
    func publishGoal(_ goal: MatGoal) async -> String? {
        guard let owner = model.userID else { model.error = "Sign in to share goals."; return nil }
        do {
            // Upload every photo at once rather than one after another, keeping their order.
            let keys = try await uploadGoalPhotos(goal.allMedia, owner: owner)
            let photos = goal.photos.compactMap { keys[$0] }
            let parts: [[String: Any]] = goal.parts.map { part in
                let notes = part.resolvedNotes
                // Legacy fields let older clients keep reading the content. Modern clients
                // use noteItems, where every reference retains its association.
                return ["id": part.id, "title": part.title,
                        "notes": String(notes.map(\.text).joined(separator: "\n").prefix(4000)),
                        "link": notes.flatMap(\.links).first ?? "",
                        "photos": notes.flatMap(\.photos).compactMap { keys[$0] },
                        "noteItems": notes.map { note -> [String: Any] in
                            ["id": note.id, "text": note.text, "links": note.links,
                             "photos": note.photos.compactMap { keys[$0] },
                             "videos": note.videos.compactMap { keys[$0] }]
                        }]
            }
            // Not `model.perform`: saving a shared goal republishes in the background
            // and must not be refused while another command is running.
            let result = try await model.backend.command("publish_goal", payload: [
                "client_id": goal.id, "title": goal.title, "notes": goal.notes,
                "links": goal.links, "photos": photos, "parts": parts])
            guard model.userID == owner, let id = result["id"]?.string else { return nil }
            // Don't make the caller wait for a full reload; a share right after refreshes anyway.
            Task { await model.refresh(force: true); sync() }
            return id
        } catch {
            if model.userID == owner { model.error = "Couldn't share \(goal.title): \(error.localizedDescription)" }
            return nil
        }
    }
    /// Uploads goal photos in parallel. Returns local file name → stored key; files missing
    /// from this device are left out.
    private func uploadGoalPhotos(_ files: [String], owner: String) async throws -> [String: String] {
        try await withThrowingTaskGroup(of: (String, String?).self) { group in
            // Movies can be much larger than photos. Keep only three file bodies
            // in flight rather than loading every attachment into memory at once.
            var remaining = Array(Set(files)).makeIterator()
            for _ in 0..<3 {
                if let file = remaining.next() {
                    group.addTask { @MainActor in (file, try await self.uploadGoalPhoto(file, owner: owner)) }
                }
            }
            var keys: [String: String] = [:]
            for try await (file, key) in group {
                if let key { keys[file] = key }
                if let next = remaining.next() {
                    group.addTask { @MainActor in (next, try await self.uploadGoalPhoto(next, owner: owner)) }
                }
            }
            return keys
        }
    }
    /// Uploads one goal photo, named by its content, so re-saves and retries reuse it.
    /// Files missing from this device (none in the installed app) are left out.
    private func uploadGoalPhoto(_ photo: String, owner: String) async throws -> String? {
        guard let data = try? Data(contentsOf: MatGoal.photoRoot.appendingPathComponent(photo)) else { return nil }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let ext = URL(fileURLWithPath: photo).pathExtension.lowercased()
        let type = ext == "mov" ? "video/quicktime" : ext == "mp4" ? "video/mp4" : ext == "m4v" ? "video/x-m4v" : "image/jpeg"
        let key = "\(owner.lowercased())/\(digest).\(ext)"
        if uploadedGoalPhotos.contains(key) { return key }
        do { try await model.backend.upload(data, objectKey: key, bucket: "goal-media", contentType: type) }
        catch {
            // Already there from an earlier save or a lost response: same name, same photo.
            guard let existing = try? await model.backend.image(key: key, bucket: "goal-media"), existing == data else { throw error }
        }
        uploadedGoalPhotos.insert(key)
        return key
    }
    func copyGoalLink(_ sharedID: String) async -> Bool {
        // Making a link changes nothing on screen, so skip the lock and the full reload.
        guard let result = await model.perform("goal_token", ["goal_id": sharedID], blocking: false, refresh: false),
              let token = result["token"]?.string else { return false }
        UIPasteboard.general.url = model.link(kind: "goal", token: token)
        return true
    }
    func partners(of personID: String) async -> [Person]? {
        // `try?` flattens the optional: nil for a failed request or a list you can't see.
        guard let owner = model.userID, let rows = try? await model.backend.partners(of: cloudID(personID)),
              model.userID == owner else { return nil }
        for key in Set(rows.map { $0.text("avatar_key") }) where !key.isEmpty && avatarPhotos[key] == nil && listAvatars[key] == nil {
            guard let data = try? await imageLoader(key, "avatars"), model.userID == owner else { continue }
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("matmind-avatar-\(UUID().uuidString).jpg")
            if (try? data.write(to: path, options: .atomic)) != nil { listAvatars[key] = path.path }
        }
        return rows.map { row in
            var found = person(row)
            if found.photo == nil { found.photo = listAvatars[row.text("avatar_key")] }
            return found
        }
    }
    func searchUsernames(_ query: String) async throws -> [Person] {
        guard let owner = model.userID else { throw CancellationError() }
        let rows = try await model.backend.searchUsernames(query)
        try Task.checkCancellation()
        guard model.userID == owner else { throw CancellationError() }
        return rows.map(person)
    }
    func monthReviewTopic(_ entries: [MonthReviewTopicEntry]) async -> MonthReviewTopicAnswer {
        // Unavailable on failure (offline, or before the function ships): the card keeps its on-device guess.
        guard let owner = model.userID else { return .unavailable }
        do {
            let topic = try await model.backend.monthReviewTopic(entries.map(\.payload))
            guard model.userID == owner else { return .unavailable }
            guard let topic else { return .none }
            return .topic(topic)
        } catch {
            return .unavailable
        }
    }
    func gymMates() async -> [Person]? {
        // nil on failure (or before the migration ships): the card just leaves gym mates out.
        guard let owner = model.userID, let rows = try? await model.backend.gymMates(), model.userID == owner else { return nil }
        return rows.map(person)
    }
    func openMatBoard(city: String) async -> OpenMatBoard? {
        // nil on failure (or before the migration ships): Activity keeps its last board.
        guard let owner = model.userID, let rows = try? await model.backend.openMatBoard(city: city), model.userID == owner else { return nil }
        let attendeeRows = (rows.mine + rows.live + rows.review).flatMap(openMatPeople)
        for key in Set(attendeeRows.map { $0.text("avatar_key") }) where !key.isEmpty && avatarPhotos[key] == nil && listAvatars[key] == nil {
            guard let data = try? await imageLoader(key, "avatars"), model.userID == owner else { continue }
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("matmind-avatar-\(UUID().uuidString).jpg")
            if (try? data.write(to: path, options: .atomic)) != nil { listAvatars[key] = path.path }
        }
        guard model.userID == owner else { return nil }
        return OpenMatBoard(admin: rows.admin, mine: rows.mine.map(openMat), live: rows.live.map(openMat), review: rows.review.map(openMat),
                            cancelled: (rows.cancelled ?? []).map(openMat), homeCity: rows.home_city, alerts: rows.alerts ?? true)
    }
    private func openMatPeople(_ row: SocialRow) -> [SocialRow] {
        guard case .array(let values) = row.values["going_people"] else { return [] }
        return values.compactMap { value in
            guard case .object(let fields) = value else { return nil }
            return SocialRow(values: fields)
        }
    }
    private func openMat(_ row: SocialRow) -> OpenMat {
        let amenities: [OpenMatAmenity] = row.values["amenities"]?.strings.compactMap(OpenMatAmenity.init(rawValue:)) ?? []
        let going: [String] = row.values["going_ids"]?.strings.map(localID) ?? []
        return OpenMat(id: row.id, createdBy: localID(row.text("created_by")), creatorName: row.text("creator_name"),
                       creatorUsername: row.text("creator_username"), title: row.text("title"), venue: row.text("venue"),
                       city: row.text("city"), weekday: row.number("weekday"),
                       occursOn: row.text("occurs_on").isEmpty ? nil : row.text("occurs_on"), startsMinute: row.number("starts_minute"),
                       endsMinute: row.number("ends_minute"), timezone: row.text("timezone"),
                       style: OpenMatStyle(rawValue: row.text("style")) ?? .both, amenities: amenities, note: row.text("note"),
                       status: OpenMatStatus(rawValue: row.text("status")) ?? .inReview, reviewNote: row.text("review_note"),
                       nextOn: row.text("next_on").isEmpty ? nil : row.text("next_on"), goingCount: row.number("going_count"),
                       goingIDs: going, goingPeople: openMatPeople(row).map { attendee in
                           var found = person(attendee)
                           if found.photo == nil { found.photo = listAvatars[attendee.text("avatar_key")] }
                           return found
                       }, meGoing: row.flag("me_going"))
    }
    func matchContacts(_ phones: [String]) async throws -> [ContactPhoneMatch] {
        guard let owner = model.userID else { throw CancellationError() }
        let rows: [SocialRow]
        do { rows = try await model.backend.matchContacts(phones) }
        catch { throw RollCallError.failed((error as? CloudError)?.message ?? "Check your connection and try again.") }
        guard model.userID == owner else { throw CancellationError() }
        return rows.map { ContactPhoneMatch(phone: $0.text("phone"), person: person($0)) }
    }
    func contactDiscovery() async -> ContactDiscovery? {
        try? await model.backend.contactDiscovery()
    }
    func setContactDiscovery(_ enabled: Bool) async -> ContactDiscovery? {
        try? await model.backend.setContactDiscovery(enabled)
    }
    func sendPhoneCode(_ phone: String) async -> String? {
        do { try await model.backend.requestPhoneChange(phone); return nil }
        catch { return Self.phoneProblem(error) }
    }
    func confirmPhoneCode(_ phone: String, code: String) async -> String? {
        do { try await model.backend.verifyPhoneChange(phone, code: code); return nil }
        catch { return Self.phoneProblem(error) }
    }
    static func phoneProblem(_ error: Error) -> String {
        guard let cloud = error as? CloudError else { return "Check your connection and try again." }
        switch cloud.code {
        case "otp_expired", "invalid_otp": return "That code didn't work. Check it, or send a new one."
        case "phone_exists": return "That number is already on another Mat Monkey account."
        case "over_sms_send_rate_limit", "over_request_rate_limit": return "Too many codes for now. Try again in a few minutes."
        case "sms_send_failed", "phone_provider_disabled": return "Couldn't text that number right now. Try again later."
        default: return cloud.message
        }
    }
    func scannerView(found: @escaping (String) -> Void) -> AnyView { AnyView(LiveScannerView(found: found)) }
    func exportView() -> AnyView {
        AnyView(NavigationStack { PreviousTrainingDataScreen(model: model.archive, exportOnly: true) })
    }
}


private actor TrainingPhotoFiles {
    private let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("TrainingPhotoFiles", isDirectory: true)
    private func location(owner: String, key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(owner).appendingPathComponent(digest)
    }
    func previewURL(owner: String, key: String) -> URL { location(owner: owner, key: key) }
    func read(owner: String, key: String) -> Data? {
        let url = location(owner: owner, key: key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }
    func save(_ bytes: Data, owner: String, key: String) {
        let url = location(owner: owner, key: key)
        let dir = url.deletingLastPathComponent()
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            let files = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
            let entries = try files.map { ($0, try $0.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])) }
            var size = entries.reduce(0) { $0 + ($1.1.fileSize ?? 0) }
            for (file, attributes) in entries.sorted(by: { ($0.1.contentModificationDate ?? .distantPast) < ($1.1.contentModificationDate ?? .distantPast) }) {
                if size <= 64 * 1024 * 1024 { break }
                try fm.removeItem(at: file)
                size -= attributes.fileSize ?? 0
            }
        } catch { /* Files in Caches are disposable. */ }
    }
    func retain(owner: String, keys: [String]) {
        let allowed = Set(keys.map { location(owner: owner, key: $0).lastPathComponent })
        let folder = root.appendingPathComponent(owner)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where !allowed.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
    }
    func clear(owner: String) { try? FileManager.default.removeItem(at: root.appendingPathComponent(owner)) }
}

/// A job becomes eligible to send only after the complete manifest and its local files are durable.
actor MemoryPublishQueue {
    struct Job: Codable {
        let id: UUID
        let owner: String
        let session: String
        let sources: [String]
        let files: [String]
        var knownIDs: [String?]
        let caption: String
        let attendees: [String]
    }
    private let fm = FileManager.default
    private let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PendingMemoryUploads", isDirectory: true)
    private func directory(_ owner: String, _ session: String) -> URL {
        root.appendingPathComponent(owner).appendingPathComponent(session)
    }
    func pending(owner: String) -> [Job] {
        let dirs = (try? fm.contentsOfDirectory(at: root.appendingPathComponent(owner), includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { dir in
            guard let bytes = try? Data(contentsOf: dir.appendingPathComponent("manifest")),
                  let job = try? JSONDecoder().decode(Job.self, from: bytes), job.owner == owner else { return nil }
            return job
        }
    }
    func paths(_ job: Job) -> [String] { job.files.map { directory(job.owner, job.session).appendingPathComponent($0).path } }
    func stage(owner: String, session: String, media: [String], knownIDs: [String?], caption: String, attendees: [String]) throws -> Job {
        let dir = directory(owner, session)
        let manifest = dir.appendingPathComponent("manifest")
        if let bytes = try? Data(contentsOf: manifest), let job = try? JSONDecoder().decode(Job.self, from: bytes),
           job.sources == media, job.caption == caption, job.attendees == attendees { return job }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var noBackup = URLResourceValues()
        noBackup.isExcludedFromBackup = true
        var folder = dir
        try folder.setResourceValues(noBackup)
        let id = UUID()
        let files = media.enumerated().map { index, path in
            id.uuidString + "-\(index)." + URL(fileURLWithPath: path).pathExtension
        }
        let job = Job(id: id, owner: owner, session: session, sources: media, files: files, knownIDs: knownIDs, caption: caption, attendees: attendees)
        for index in media.indices where knownIDs[index] == nil {
            let source = URL(fileURLWithPath: media[index])
            let dest = dir.appendingPathComponent(files[index])
            do { try fm.linkItem(at: source, to: dest) } catch { try fm.copyItem(at: source, to: dest) }
        }
        try JSONEncoder().encode(job).write(to: manifest, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // Directory enumeration can return a different URL representation of the same file.
        let retainedNames = Set(files + [manifest.lastPathComponent])
        for file in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where !retainedNames.contains(file.lastPathComponent) {
            try? fm.removeItem(at: file)
        }
        return job
    }
    func record(_ job: Job, index: Int, mediaID: String) throws {
        let manifest = directory(job.owner, job.session).appendingPathComponent("manifest")
        var current = try JSONDecoder().decode(Job.self, from: Data(contentsOf: manifest))
        guard current.id == job.id else { throw CancellationError() }
        current.knownIDs[index] = mediaID
        try JSONEncoder().encode(current).write(to: manifest, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func current(_ job: Job) -> Job? {
        let manifest = directory(job.owner, job.session).appendingPathComponent("manifest")
        guard let bytes = try? Data(contentsOf: manifest),
              let saved = try? JSONDecoder().decode(Job.self, from: bytes), saved.id == job.id else { return nil }
        return saved
    }
    func complete(_ job: Job) {
        guard current(job) != nil else { return }
        try? fm.removeItem(at: directory(job.owner, job.session))
    }
    func clear(owner: String) { try? fm.removeItem(at: root.appendingPathComponent(owner)) }
}
