import os.signpost
import Observation
import SwiftUI

/// Live services are supplied by the installed app; the preview keeps its demo adapter.
@MainActor
protocol AppRuntime: AnyObject {
    var busy: Bool { get }
    func track(_ name: String, screen: String, properties: [String: String])
    func setTelemetryConsent(_ enabled: Bool)
    func authenticate() async
    func signOut() async
    func refreshActivity() async
    func trainingMemoryPostID(_ sessionID: String) async -> String?
    func perform(_ operation: String, _ payload: [String: Any]) async -> Bool
    func setLike(_ postID: String, liked: Bool)
    func submitComment(_ postID: String, text: String) -> CommentSubmission?
    /// Someone's training partners, or nil when you can't see their list.
    func partners(of personID: String) async -> [Person]?
    func searchUsernames(_ query: String) async throws -> [Person]
    /// People who list the same home gym, for Activity's suggestions. nil when unavailable.
    func gymMates() async -> [Person]?
    /// Free open mats for a city, plus your own submissions and, for admins, the review list.
    func openMatBoard(city: String) async -> OpenMatBoard?
    /// Contact suggestions: members whose confirmed number is among these E.164 numbers and
    /// who remain discoverable. Up to 1000 numbers per call.
    func matchContacts(_ phones: [String]) async throws -> [ContactPhoneMatch]
    func contactDiscovery() async -> ContactDiscovery?
    func setContactDiscovery(_ enabled: Bool) async -> ContactDiscovery?
    /// Texts a code to confirm the number. Returns nil when sent, or the message to show.
    func sendPhoneCode(_ phone: String) async -> String?
    func confirmPhoneCode(_ phone: String, code: String) async -> String?
    /// Your reusable friend link as an HTTPS URL that opens the invitation page.
    func friendInviteURL() async -> URL?
    /// Asks for push permission and registers this device. Returns nil on success, or the
    /// message to show, so a caller inside a sheet can display it (the app-level alert sits under sheets).
    func enableNotifications() async -> String?
    func create(_ draft: SessionDraft, key: UUID) async -> String?
    /// Reconcile locally applied creations with the server after the complete batch has presented.
    func feedPreviews(_ post: String) async -> [String]
    var supportsTrainingBatch: Bool { get }
    func createBatch(_ requests: [SessionCreationRequest]) async -> [String]?
    func reconcileCreatedSessions()
    func saveSessionMedia(_ sessionID: String, media: [String]) async -> Bool
    func publish(_ sessionID: String, media: [String], caption: String, people: [String]) async -> PublishResult?
    func saveSessionPhoto(_ sessionID: String, photo: String) async -> Bool
    func postParticipantPhoto(_ sessionID: String, photo: String, comment: String, replacing: String?) async -> Bool
    func removeParticipantPhoto(_ sessionID: String, photoID: String) async -> Bool
    func publish(_ sessionID: String, photo: String?, caption: String, people: [String]) async -> PublishResult?
    /// Uploads a square JPEG (from `AppModel.avatarJPEG`) and makes it the signed-in member's profile photo.
    func saveAvatar(_ jpeg: Data) async -> Bool
    func friendCode() async -> String?
    func connect(_ value: String) async -> String?
    func sessionInvitationURL(_ sessionID: String) async -> URL?
    func prepareSessionInvitation(_ sessionID: String) async
    /// Revalidates an invitation before its detail screen offers RSVP actions.
    func refreshTrainingInvitation(_ sessionID: String) async
    func copySessionLink(_ sessionID: String) async
    func copyOpenMatLink(_ openMatID: String) async -> Bool
    func saveFocus(_ sessionID: String, _ items: [TrainingFocus]) async -> Bool
    func saveFocusCompletion(_ sessionID: String, _ items: [TrainingFocus]) async -> Bool
    func editSession(_ sessionID: String, title: String, startsAt: Date, gym: String, note: String,
                     focusItems: [TrainingFocus], addedGuests: [String], removedGuests: [String]) async -> Bool
    /// Creates or updates the shared copy of one of your goals (photos included) and
    /// returns its id. Recipients see whatever was published last.
    func publishGoal(_ goal: MatGoal) async -> String?
    /// Copies a link to a shared goal. Anyone with an account who opens it gets an invitation.
    func copyGoalLink(_ sharedID: String) async -> Bool
    /// A month in review › New topic: names the one new thing in last month's goals and notes.
    func monthReviewTopic(_ entries: [MonthReviewTopicEntry]) async -> MonthReviewTopicAnswer
    func scannerView(found: @escaping (String) -> Void) -> AnyView
    func exportView() -> AnyView
}

extension AppRuntime {
    func feedPreviews(_ post: String) async -> [String] { [] }
    var supportsTrainingBatch: Bool { false }
    func createBatch(_ requests: [SessionCreationRequest]) async -> [String]? { nil }

    func trainingMemoryPostID(_ sessionID: String) async -> String? { nil }
    func refreshActivity() async {}
    func reconcileCreatedSessions() {}
    func prepareSessionInvitation(_ sessionID: String) async {}
    func refreshTrainingInvitation(_ sessionID: String) async {}
    func submitComment(_ postID: String, text: String) -> CommentSubmission? {
        CommentSubmission(id: UUID(), save: Task { await perform("add_comment", ["post_id": postID, "body": text]) })
    }
    func monthReviewTopic(_ entries: [MonthReviewTopicEntry]) async -> MonthReviewTopicAnswer { .unavailable }
    func gymMates() async -> [Person]? { nil }
    func openMatBoard(city: String) async -> OpenMatBoard? { nil }
    func copyOpenMatLink(_ openMatID: String) async -> Bool { false }
    func matchContacts(_ phones: [String]) async throws -> [ContactPhoneMatch] { [] }
    func contactDiscovery() async -> ContactDiscovery? { nil }
    func setContactDiscovery(_ enabled: Bool) async -> ContactDiscovery? { nil }
    func sendPhoneCode(_ phone: String) async -> String? { "Adding a number isn't available yet." }
    func confirmPhoneCode(_ phone: String, code: String) async -> String? { "Adding a number isn't available yet." }
    func friendInviteURL() async -> URL? { nil }
    func saveSessionMedia(_ sessionID: String, media: [String]) async -> Bool { false }
    func publish(_ sessionID: String, media: [String], caption: String, people: [String]) async -> PublishResult? { nil }

    func saveFocusCompletion(_ sessionID: String, _ items: [TrainingFocus]) async -> Bool {
        await saveFocus(sessionID, items)
    }
}

/// Shared UI state. Live models start empty; only an explicit preview model loads fixtures.
extension AppRuntime {
    func track(_ name: String, screen: String, properties: [String: String]) {}
    func setTelemetryConsent(_ enabled: Bool) {}
}

@MainActor
@Observable
final class AppModel {
    /// Live clients wait for the migration's snapshot capability before offering writes.
    var participantPhotosAvailable = false
    var photoCommentsAvailable = false
    var participantPhotoCommentsAvailable = false
    var fullyLoadedPhotoComments: Set<String> = []
    var sessionMediaAvailable = false
    var runtime: (any AppRuntime)?
    /// Profile › Account › Add to my calendar. Live accounts only; see `syncCalendar`.
    var calendarSync = CalendarSync()
    var calendarSnapshotReady = false
#if DEBUG
    var previewAction: (() -> Void)?

    /// A separate local model: entering review mode never authenticates the live app.
    static func uiReviewPreview() -> AppModel {
        let preview = AppModel(live: false)
        preview.enterDemo()
        return preview
    }
#endif
#if DEBUG || MAT_MIND_PROTOTYPE
    static func trainingInvitationMock() -> AppModel {
        let model = AppModel(live: false)
        model.loadTrainingInvitationMock()
        return model
    }

    /// A fresh pending invite for testing View details, Accept and Decline locally.
    func loadTrainingInvitationMock(now: Date = Date()) {
        guard !isLive, runtime == nil else { return }
        reset()
        let calendar = TrainingCalendar.calendar
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        let start = calendar.date(bySettingHour: 18, minute: 30, second: 0, of: tomorrow)!
        upcoming = [Session(
            id: "mock-training-invitation", title: "Guard passing rounds",
            day: start.formatted(.dateTime.weekday(.abbreviated)), date: calendar.component(.day, from: start),
            month: start.formatted(.dateTime.month(.abbreviated)), time: start.formatted(.dateTime.hour().minute().timeZone()),
            gym: "North Shore Grappling", organizer: "jamie", privacy: .friends,
            people: [Attendee(id: "jamie", status: .going), Attendee(id: "sarah", status: .going),
                     Attendee(id: "alex", status: .invited), Attendee(id: "me", status: .invited)],
            note: "Bring your gi. We'll warm up, drill passing for 20 minutes, then finish with positional rounds.",
            focusItems: [
                TrainingFocus(title: "Knee-cut passing", children: [TrainingFocus(title: "Control the hip before clearing the knee")]),
                TrainingFocus(title: "Guard retention", children: [TrainingFocus(title: "Frame early and recover inside position")]),
            ], startsAt: start)]
        notifications = [AppNotification(id: "mock-invite-notification", kind: .invite, who: "jamie",
                                         session: "mock-training-invitation", time: "Just now", unread: true)]
        posts = []; completedSessions = []; toComplete = nil; quickLogs = []
        sharedSessionIDs = []; sharedGoals = []
        monkeyPromptAnswered = true
        isSignedIn = true
        setTab(.activity)
        go(.notifications(invites: true))
    }

    private(set) var quickLogMockScenario: QuickLogMockScenario = .hostPlan
    private(set) var quickLogMockRevision = UUID()

    static func quickTrainingLogMock(_ scenario: QuickLogMockScenario = .upcomingPrompt) -> AppModel {
        let model = AppModel(live: false)
        model.loadQuickLogMock(scenario)
        return model
    }

    static func monthReviewMock(now: Date = Date()) -> AppModel {
        let model = AppModel(live: false)
        model.loadMonthReviewMock(now: now)
        return model
    }

    /// Loads a complete Month Review without writing to a live account or Supabase.
    func loadMonthReviewMock(now: Date = Date()) {
        guard !isLive, runtime == nil else { return }
        reset()
        let sample = SeedData.monthReview(now: now)
        upcoming = []
        completedSessions = sample.sessions
        toComplete = nil
        quickLogs = sample.quickLogs
        quickLogHitsByID = sample.hitsByID
        goals = sample.goals
        sessionGoals = [:]
        notifications = []
        posts = []
        monkeyPromptAnswered = true
        isSignedIn = true
        monthReviewPreview = true
        setTab(.activity)
    }

    /// UI-only fixtures can never replace or use a live account/runtime.
    func loadQuickLogMock(_ scenario: QuickLogMockScenario, now: Date = Date()) {
        guard !isLive, runtime == nil else { return }
        let techniqueAccount = quickLogAccount
        let techniqueDefaults = quickLogDefaults
        reset()
        if let techniqueAccount { loadQuickLogTechniques(account: techniqueAccount, defaults: techniqueDefaults) }
        quickLogMockRevision = UUID()
        quickLogMockScenario = scenario
        upcoming = SeedData.quickLogMockPlans(scenario, now: now)
        quickLogs = SeedData.quickLogMockLogs(scenario, now: now)
        if scenario == .quickLogs {
            quickLogHitsByID.merge(SeedData.quickLogMockTodayHits) { _, sample in sample }
        }
        if scenario == .techniqueStats {
            let samples = SeedData.quickLogMockTechniques(now: now)
            quickLogs += samples.logs
            quickLogHitsByID.merge(samples.hits) { _, sample in sample }
        }
        let shared = SeedData.quickLogMockShared(now: now)
        completedSessions = [shared.session] + SeedData.quickLogMockCompleted(now: now)
        sharedSessionIDs = [shared.session.id]
        toComplete = nil
        notifications = []
        posts = [shared.post] + SeedData.posts.enumerated().map { index, source in
            var post = source
            let date = TrainingCalendar.calendar.date(byAdding: .day, value: -(index + 1), to: now)!
            post.date = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            post.ago = index == 0 ? "Yesterday" : "\(index + 1)d"
            post.occurredAt = date
            return post
        }
        monkeyPromptAnswered = true
        isSignedIn = true
        setTab(scenario == .techniqueStats || scenario == .noQuickLogs ? .profile : .activity)
    }

    /// Simulator-only time shortcut; no runtime or backend operation is used.
    func startMockPromptPlan(now: Date = Date()) {
        guard !isLive, runtime == nil, quickLogMockScenario == .upcomingPrompt,
              let session = findSession("mock-today"), trainingCompletionStatus(session) == nil else { return }
        let c = TrainingCalendar.calendar
        let start = max(c.startOfDay(for: now), now.addingTimeInterval(-60))
        updateSession(session.id) {
            $0.startsAt = start
            $0.day = start.formatted(.dateTime.weekday(.abbreviated))
            $0.date = c.component(.day, from: start)
            $0.month = start.formatted(.dateTime.month(.abbreviated))
            $0.time = start.formatted(.dateTime.hour().minute())
        }
    }
#endif
    let isLive: Bool
    /// Live quick logging stays off until the server exposes the deferred feature's snapshot fields.
    var quickTrainingLogBackendAvailable = false
    var quickTrainingLogEnabled: Bool { !isLive || quickTrainingLogBackendAvailable }
    var busy: Bool { creatingSessions || savingTraining || (runtime?.busy ?? false) }
    private(set) var creatingSessions = false
    private var createdSessions: [UUID: String] = [:]
    private var creationGeneration = UUID()

    init(live: Bool = true) {
#if DEBUG || MAT_MIND_PROTOTYPE
        isLive = live
#else
        isLive = true
#endif
        if !isLive { reset() }
    }

    func clearLiveData() {
        participantPhotosAvailable = false
        photoCommentsAvailable = false
        participantPhotoCommentsAvailable = false
        privateReflectionsAvailable = false
        quickLogHabitsAvailable = false
        matchedHabitOutcomes = [:]
        badHabitRemovalAvailable = false
        fullyLoadedPhotoComments = []
        resetTrainingActions()
        accountCreatedAt = nil
        quickLogs = []; sharedSessionIDs = []

        resetPeopleLookup()
        rhythmSessionDates = nil
        resetSessionCreation()
        me = Person(id: "me", name: "", belt: .white, stripes: 0, gym: "", hue: .coral)
        gyms = []; cameraRoll = []
        gymMates = []; contactSuggestions = []; dismissedSuggestionIDs = nil; gymMatesLoaded = nil
        people = [:]; friends = []; circle = []; following = []; trainingInvitations = []; partnerLists = [:]; listedPeople = [:]; posts = []; upcoming = []; discoverableSessions = []; completedSessions = []; toComplete = nil
        notifications = []; drafts = []; path = []; toast = nil; highlight = nil; fresh = nil
        editingMonkey = false; monkeyPromptVisible = false; monkeyPromptAnswered = true; monkeyAccount = nil
        extrasPromptVisible = false; extrasPromptAnswered = true; monkeyEditorStartsOnExtras = false
        widgetPromptVisible = false; widgetPromptAnswered = true; hasRhythmWidget = nil; announcedThisLaunch = false
        phoneDiscoveryPromptVisible = false; phoneDiscoveryPromptAnswered = true
        calendarStampPromptVisible = false; calendarStampPromptAnswered = true; profileActivityRequest = nil
        habitIntroductionVisible = false; habitIntroductionAnswered = true; badHabitStatsRequest = nil
        openMatsWaitlisted = false; savingOpenMatsWaitlist = false; openMatsConfirmationVisible = false
        openMatBoard = OpenMatBoard(); openMatCity = nil; openMatCityGym = nil; savingOpenMat = false; openMatPreviewSeeded = false
        goals = []; sessionGoals = [:]; goalAccount = nil
        badHabits = []; privateReflections = []
        sharedGoals = []; sharedGoalIDs = [:]; goalRecipients = [:]; goalPublishes = [:]
        widgetQuickLogRequest = nil; widgetProfileSectionRequest = nil
        monthReviewOpen = nil; monthReviewTopics = [:]; monthReviewTopicRequests = []
        sessionMediaAvailable = false
    }

    private func send(_ operation: String, _ payload: [String: Any], success: (() -> Void)? = nil) {
        guard let runtime else { return }
        Task { if await runtime.perform(operation, payload) { success?() } }
    }

    // MARK: Data
    var me = Person(id: "me", name: "", belt: .white, stripes: 0, gym: "", hue: .coral)
    var people: [String: Person] = [:]
    var friends: [Friendship] = []
    /// People who train with your training partners, with the partners you share.
    var circle: [CirclePerson] = []
    /// Activity's "Train with people you know": people at your home gym (from the server) and
    /// members matched from the address book (kept on this device only).
    var gymMates: [Person] = []
    var contactSuggestions: [Person] = []
    @ObservationIgnored private var contactSuggestionSyncing = false
    /// Who was suggested when you dismissed the card. nil until you dismiss it; a new face brings it back.
    private(set) var dismissedSuggestionIDs: Set<String>?
    @ObservationIgnored var gymMatesLoaded: (gym: String, at: Date)?
    /// Follow and QR scanning create mutual training partnerships for activity, invitations and note sharing.
    var following: Set<String> = []
    var trainingInvitations: [TrainingInvitation] = []
    var pendingTrainingInvitations: [TrainingInvitation] {
        let existing = Set(trainingInvitations.map(\.id))
        let candidates = trainingInvitations + upcoming.filter { $0.status(of: "me") == .invited && !existing.contains($0.id) }
            .map { TrainingInvitation(id: $0.id, organizer: $0.organizer, title: $0.title, gym: $0.gym,
                                      seriesID: $0.seriesID, details: $0) }
        let acceptedSeries = Set(upcoming.compactMap { session in
            session.status(of: "me") == .going ? session.seriesID : nil
        })
        var order: [String] = []
        var invitationBySeries: [String: TrainingInvitation] = [:]
        for invitation in candidates {
            let key = invitation.seriesID ?? invitation.details?.seriesID ?? invitation.id
            guard !acceptedSeries.contains(key) else { continue }
            guard let current = invitationBySeries[key] else {
                order.append(key)
                invitationBySeries[key] = invitation
                continue
            }
            if (invitation.details?.startsAt ?? .distantFuture) < (current.details?.startsAt ?? .distantFuture) {
                invitationBySeries[key] = invitation
            }
        }
        return order.compactMap { invitationBySeries[$0] }
    }
    /// Sessions someone else invited you to (or added you to) that you're going to, soonest first.
    func joinedInvitations(at now: Date = Date()) -> [Session] {
        invitationSessions(.going, at: now)
    }
    /// Upcoming invitations you turned down, soonest first. You can still join them.
    func declinedInvitations(at now: Date = Date()) -> [Session] {
        invitationSessions(.declined, at: now)
    }
    private func invitationSessions(_ status: RSVP, at now: Date) -> [Session] {
        let sessions = upcoming.filter { $0.organizer != "me" && $0.status(of: "me") == status && !isCompleted($0) && startDate(of: $0) > now }
            .sorted {
                let first = startDate(of: $0), second = startDate(of: $1)
                return first == second ? $0.id < $1.id : first < second
            }
        guard status == .going else { return sessions }
        var seen: Set<String> = []
        return sessions.filter { seen.insert($0.seriesID ?? $0.id).inserted }
    }
    var hasOlderFeed = true
    var feedPosts: [Post] {
        posts.filter { $0.organizer == "me" || following.contains($0.organizer) || $0.participants.contains("me") || $0.participants.contains { following.contains($0) } }
    }
    var invitees: [Person] { following.map(person).sorted { $0.name < $1.name } }
    func canInvite(_ id: String) -> Bool { id != "me" && following.contains(id) }
    /// Training partner lists loaded for profiles: person id → partner ids, your own partners first.
    var partnerLists: [String: [String]] = [:]
    /// People known only from a partner list (not your partners or in your circle).
    var listedPeople: [String: Person] = [:]
    /// Minimal profiles returned by an explicit username search, retained while opening a profile.
    private(set) var usernamePeople: [String: Person] = [:]
    private(set) var pendingFollows: Set<String> = []
    private var followGeneration = UUID()

    func resetPeopleLookup() {
        usernamePeople = [:]; pendingFollows = []; followGeneration = UUID()
        gymMates = []; gymMatesLoaded = nil
        contactDiscovery = nil; contactDiscoveryChecked = false; contactDiscoverySyncing = false
        contactDiscoveryGeneration = UUID()
        phoneDiscoveryPromptVisible = false; phoneDiscoveryPromptAnswered = true
        onboardingRollCall = false; onboardingPhone = nil
        onboardingIntroductionVisible = false; onboardingIntroduction = .widgets; onboardingIntroductionAccount = nil
        onboardingIntroductionsStarted = false
    }

    /// Contact matches use an explicit username when followed, just like username search.
    func rememberContactMatches(_ found: [Person]) {
        for p in found where p.id != "me" && !p.username.isEmpty { usernamePeople[p.id] = p }
        // Activity keeps suggesting the ones you haven't followed yet.
        contactSuggestions = found.filter { $0.id != "me" && !$0.username.isEmpty }
        saveContactSuggestions()
    }

    /// "Let people with my number find me". nil until loaded.
    var contactDiscovery: ContactDiscovery?
    /// The account check finished, even if the network could not return a status. What's-new
    /// prompts wait for this so the phone invitation always gets first choice.
    var contactDiscoveryChecked = false
    @ObservationIgnored var contactDiscoverySyncing = false
    @ObservationIgnored var contactDiscoveryGeneration = UUID()
    /// Profile onboarding stays active through the widget, habit and monkey-stamp introductions.
    /// Contact matching happens after these sheets finish and never adds another onboarding screen.
    var onboardingRollCall = false
    /// Retained for older preview fixtures; live onboarding confirms and stores the number before this point.
    var onboardingPhone: String?

    enum OnboardingIntroduction: Equatable { case widgets, habits, stamps }
    private(set) var onboardingIntroduction: OnboardingIntroduction = .widgets
    var onboardingIntroductionVisible = false
    @ObservationIgnored private var onboardingIntroductionAccount: String?
    @ObservationIgnored private var onboardingIntroductionsStarted = false

    private var isCurrentOnboardingIntroduction: Bool {
        isSignedIn && onboardingRollCall && onboardingIntroductionsStarted && onboardingIntroductionAccount == quickLogAccount
    }

    func beginOnboardingIntroductions() {
        guard isSignedIn, onboardingRollCall, !onboardingIntroductionsStarted else { return }
        runtime?.track("onboarding_step_viewed", screen: "widgets", properties: ["step_id": "widgets"])
        onboardingIntroductionsStarted = true
        onboardingIntroductionAccount = quickLogAccount
        onboardingIntroduction = .widgets
        onboardingIntroductionVisible = true
        noteAnnouncementShown()
    }

    func continueOnboardingAfterWidgets() {
        guard isCurrentOnboardingIntroduction, onboardingIntroduction == .widgets else { return }
        runtime?.track("onboarding_step_completed", screen: "widgets", properties: ["step_id": "widgets"])
        answerWidgetPrompt()
        runtime?.track("onboarding_step_viewed", screen: "bad_habits", properties: ["step_id": "bad_habits"])
        onboardingIntroduction = .habits
    }

    func continueOnboardingAfterHabits() {
        guard isCurrentOnboardingIntroduction, onboardingIntroduction == .habits else { return }
        finishHabitIntroduction(showStats: false)
        runtime?.track("onboarding_step_completed", screen: "bad_habits", properties: ["step_id": "bad_habits"])
        runtime?.track("onboarding_step_viewed", screen: "stamps", properties: ["step_id": "stamps"])
        onboardingIntroduction = .stamps
    }

    /// The return value tells the view to re-present the next step after dismissal.
    func dismissOnboardingIntroduction(showStamps: Bool = false) -> Bool {
        guard isCurrentOnboardingIntroduction else { return false }
        switch onboardingIntroduction {
        case .widgets:
            continueOnboardingAfterWidgets()
            return true
        case .habits:
            continueOnboardingAfterHabits()
            return true
        case .stamps:
            finishProfileOnboarding(showStamps: showStamps)
            return false
        }
    }

    func resumeOnboardingIntroduction(account: String?) {
        guard isCurrentOnboardingIntroduction, onboardingIntroductionAccount == account,
              onboardingIntroduction != .widgets else { return }
        onboardingIntroductionVisible = true
    }

    /// The final stamp step was dismissed. Both answers are shared with what's-new prompts.
    func finishProfileOnboarding(showStamps: Bool = false) {
        guard onboardingRollCall else { return }
        runtime?.track("onboarding_step_completed", screen: "stamps", properties: ["step_id": "stamps"])
        answerWidgetPrompt()
        answerCalendarStampPrompt()
        noteAnnouncementShown()
        onboardingIntroductionVisible = false
        onboardingIntroductionAccount = nil
        onboardingIntroductionsStarted = false
        onboardingPhone = nil
        onboardingRollCall = false
        if showStamps { showActivityCalendar() }
        // Let the final sheet finish dismissing before iOS presents Contacts permission.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            await self?.syncContactSuggestions(requestAccess: true)
        }
    }
    var posts: [Post] = []
    var upcoming: [Session] = []
    var completedSessions: [Session] = []
    var sharedSessionIDs: Set<String> = []
    var quickLogs: [QuickLog] = []
    private(set) var quickLogTechniques = QuickLogTechnique.defaults
    private(set) var quickLogHitsByID: [String: [QuickLogHit]] = [:]
    private(set) var quickLogAccount: String?
    /// Auth account creation time; live month reviews stay hidden until this is known.
    var accountCreatedAt: Date?
    @ObservationIgnored private var quickLogDefaults = UserDefaults.standard
    /// Server detail saves are serialized so a slower earlier tap cannot overwrite a later count.
    @ObservationIgnored private var quickLogTechniqueSave: Task<Void, Never>?
    @ObservationIgnored private(set) var quickLogHitSaves: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private(set) var quickLogMigration: Task<Bool, Never>?
    @ObservationIgnored private var quickLogNeedsMigration = false
    /// Captured before any server snapshot can replace the legacy device-only cache.
    @ObservationIgnored private var recoveryQuickLogTechniques: [QuickLogTechnique]?
    @ObservationIgnored private var recoveryQuickLogHitsByID: [String: [QuickLogHit]] = [:]
    @ObservationIgnored private var quickLogRecoveryPending = false
    var preservingLegacyQuickLogDetails: Bool { quickLogRecoveryPending || quickLogMigration != nil }
    var activityQuickLogPromptID: String?
    /// Activity logs added during the current three-second Undo window, newest last.
    private var activityLogHistory: [String] = []
    private var activityUndoWindowID: UUID?
    var activityUndoLogIDs: [String] {
        let existing = Set(quickLogs.map(\.id))
        return activityLogHistory.filter { existing.contains($0) }
    }
    var canUndoActivityTraining: Bool { quickTrainingLogEnabled && !activityUndoLogIDs.isEmpty }
    var trainingUndo: (() async -> Bool)?
    var trainingUndoToastID: UUID?
    var trainingUndoSessionID: String?
    private(set) var savingTraining = false
    private var removingQuickLogDays: Set<String> = []
    private var trainingGeneration = UUID()
    /// Live quick logs saved (or still saving) on this device that no snapshot has returned yet.
    /// A snapshot replaces the list, so these stay on screen until the server sends them back.
    @ObservationIgnored private var localQuickLogs: [String: QuickLog] = [:]
    /// Background saves for one-tap logs, by log ID. Server deletes wait for their save;
    /// Undo and removal update the UI first.
    @ObservationIgnored private(set) var quickLogSaves: [String: Task<Bool, Never>] = [:]
    @ObservationIgnored private var deletedQuickLogIDs: Set<String> = []
    @ObservationIgnored private var quickLogDeletes: [String: Task<Bool, Never>] = [:]
    /// The quick log whose "Training logged" toast currently offers Undo.
    @ObservationIgnored private var trainingUndoQuickLogID: String?

    private var pendingFocusChecks: [String: [UUID: Bool]] = [:]
    @ObservationIgnored private(set) var focusCheckSaves: [String: Task<Void, Never>] = [:]

    func resetTrainingActions() {
        for task in focusCheckSaves.values { task.cancel() }
        focusCheckSaves = [:]; pendingFocusChecks = [:]
        quickLogTechniques = QuickLogTechnique.defaults
        quickLogHitsByID = [:]
        for worker in dayWorkers.values { worker.cancel() }
        dayWorkers = [:]
        pendingDays = [:]
        quickLogDayAvailable = false
        quickLogAccount = nil
        quickLogTechniqueSave?.cancel(); quickLogTechniqueSave = nil
        for task in quickLogHitSaves.values { task.cancel() }
        quickLogHitSaves = [:]
        quickLogMigration?.cancel(); quickLogMigration = nil
        quickLogNeedsMigration = false
        recoveryQuickLogTechniques = nil
        recoveryQuickLogHitsByID = [:]
        quickLogRecoveryPending = false
        activityQuickLogPromptID = nil
        dismissActivityTrainingUndo()
        quickTrainingLogBackendAvailable = false
        trainingGeneration = UUID()
        savingTraining = false
        trainingUndo = nil; trainingUndoToastID = nil; trainingUndoSessionID = nil
        localQuickLogs = [:]; quickLogSaves = [:]; trainingUndoQuickLogID = nil
        deletedQuickLogIDs = []; quickLogDeletes = [:]; removingQuickLogDays = []
    }

    /// Full 17-week read, separate from the bounded Training list. nil uses the loaded session page.
    var rhythmSessionDates: [Date]? = nil
    /// Friends' open plans from Activity. They enter Training only after joining.
    var discoverableSessions: [Session] = []
    var toComplete: Session?
    var notifications: [AppNotification] = []
    var drafts: [Session] = []
    var gyms: [String] = []
    var cameraRoll: [String] = []
    /// What you're working on. Personal and local to this device.
    var goals: [MatGoal] = []
    /// Private reflection data. Live accounts receive only their own rows through RLS.
    var privateReflectionsAvailable = false
    var quickLogDayAvailable = false
    @ObservationIgnored private var pendingDays: [String: PendingQuickLogDay] = [:]
    @ObservationIgnored private var dayWorkers: [String: Task<Void, Never>] = [:]
    var quickLogHabitsAvailable = false
    var matchedHabitOutcomes: [String: [String: BadHabitOutcome]] = [:]
    var badHabitRemovalAvailable = false
    var badHabits: [BadHabit] = []
    var privateReflections: [PrivateReflection] = []
    /// Session id → goal id for sessions you've attached a goal to.
    var sessionGoals: [String: String] = [:]
    /// A goal waiting to be attached to the session being planned from its page.
    var pendingPlanGoal: String?
    /// Goals training partners shared with you: invitations and the ones you accepted.
    var sharedGoals: [SharedGoal] = []
    /// Your goal's id → the id of its shared copy, for goals you've shared.
    var sharedGoalIDs: [String: String] = [:]
    /// Shared copy id → who it's shared with and how they answered (person id → pending / accepted / declined).
    var goalRecipients: [String: [String: String]] = [:]
    /// Publishes of each goal, run one after another so the latest save always lands last.
    @ObservationIgnored private var goalPublishes: [String: Task<String?, Never>] = [:]
    /// The signed-in account whose goals are loaded (installed app only).
    @ObservationIgnored private var goalAccount: String?
    /// Reads an old-notebook export into goals. Supplied by the installed app, which
    /// owns the archive format; the shared preview has no importer.
    @ObservationIgnored var readGoalExport: (@Sendable (URL) throws -> [MatGoal])?
    var canImportGoals: Bool { readGoalExport != nil }

    // MARK: Navigation & feedback
    var tab: AppTab = .activity {
        didSet { if tab != oldValue { dismissActivityTrainingUndo() } }
    }
    /// Which list Goals shows. Accepting a shared goal switches it to Shared.
    var goalsSection: GoalsSection = .mine
    var path: [Route] = []
    var toast: MMToastData?
    /// Post to highlight in the feed right after publishing.
    var highlight: String?
    /// "sessionId + personId" of the attendee row that just joined (plays the join animation).
    var fresh: String?
    var showDemoPanel = false
    /// Set by a widget's Log training tap; Activity's This week card opens today's Quick Log
    /// (or its planned-session chooser) and clears it.
    var widgetQuickLogRequest: UUID?
    /// Set by a Your rhythm widget tap; Profile switches to Progress and clears it.
    var widgetProfileSectionRequest: UUID?
    /// A month in review: the story on show, opened from Activity or its push.
    var monthReviewOpen: MonthReviewPeriod?
    /// Period key → the topic service's answer ("" when it found nothing new). Missing until asked.
    var monthReviewTopics: [String: String] = [:]
    @ObservationIgnored var monthReviewTopicRequests: Set<String> = []
    /// Prototype tools: show the Activity entry outside the first two days of a month.
    var monthReviewPreview = false
    /// Prototype-only entry state; this is not a Google authentication session.
    var isSignedIn = false

    @ObservationIgnored private var timers: [Task<Void, Never>] = []

    // MARK: Lookups

    func person(_ id: String) -> Person {
        if id == "me" { return me }
        return people[id] ?? listedPeople[id] ?? usernamePeople[id] ?? Person(id: id, name: "Someone", belt: .white, stripes: 0, gym: "", hue: .coral)
    }

    func post(_ id: String) -> Post? { posts.first { $0.id == id } }

    func findSession(_ id: String) -> Session? {
        if let s = upcoming.first(where: { $0.id == id }) { return s }
        if let s = toComplete, s.id == id { return s }
        if let s = discoverableSessions.first(where: { $0.id == id }) { return s }
        return drafts.first(where: { $0.id == id }) ?? completedSessions.first(where: { $0.id == id })
    }

    func reflection(forSession id: String) -> PrivateReflection? {
        guard var reflection = privateReflections.first(where: { $0.sessionID == id }) else { return nil }
        reflection.checkIns.removeAll { $0.outcome == .untracked }
        return reflection.checkIns.isEmpty && reflection.note.isEmpty ? nil : reflection
    }

    /// Plot one block per attended session from the day tracking started. Keep explicit
    /// historical check-ins, including ones entered when logging a backdated session.
    func habitSessionHistory(_ habit: BadHabit, calendar: Calendar = .current) -> [HabitSessionEntry] {
        let sessions = calendarSessions
        let byID = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        var entries: [String: HabitSessionEntry] = [:]
        let firstDay = calendar.startOfDay(for: habit.createdAt)
        for session in sessions where session.people.contains(where: { $0.id == "me" && $0.attended }) {
            let date = startDate(of: session)
            let matched = matchedHabitOutcomes[session.id]?[habit.id]
            guard matched != nil || date >= firstDay else { continue }
            entries[session.id] = HabitSessionEntry(id: session.id, title: session.title, date: date, outcome: matched ?? .untracked)
        }
        if quickLogHabitsAvailable {
            let formatter = TrainingCalendar.dayFormatter(calendar: calendar)
            for log in quickLogs {
                let outcome = log.habitOutcomes[habit.id]
                guard let date = formatter.date(from: log.loggedOn), outcome != nil || date >= firstDay else { continue }
                entries[log.id] = HabitSessionEntry(id: log.id, title: "Quick training log", date: date, outcome: outcome ?? .untracked)
            }
        }
        for reflection in privateReflections {
            guard let check = reflection.checkIns.first(where: { $0.habitID == habit.id }) else { continue }
            let session = byID[check.sessionID]
            entries[check.sessionID] = HabitSessionEntry(id: check.sessionID, title: session?.title ?? "Training",
                                                         date: session.map { startDate(of: $0) } ?? check.createdAt,
                                                         outcome: check.outcome)
        }
        return entries.values.sorted { $0.date == $1.date ? $0.id > $1.id : $0.date > $1.date }
    }

    func saveQuickLogHabits(_ logID: String, original: [String: BadHabitOutcome],
                           outcomes: [String: BadHabitOutcome], newHabit: BadHabit?) async -> Bool {
        let generation = trainingGeneration
        if let day = quickLogs.first(where: { $0.id == logID })?.loggedOn { await dayWorkers[day]?.value }
        guard quickLogHabitsAvailable, await quickLogSaves[logID]?.value != false,
              generation == trainingGeneration, let index = quickLogs.firstIndex(where: { $0.id == logID }),
              !outcomes.values.contains(.untracked) else { return false }
        let edited = Set(original.keys).union(outcomes.keys).filter { original[$0] != outcomes[$0] }
        if let runtime {
            var changes: [String: Any] = [:]
            for id in edited {
                if let outcome = outcomes[id] { changes[id] = outcome.rawValue }
                else { changes[id] = NSNull() }
            }
            var payload: [String: Any] = ["id": logID, "changes": changes]
            if let newHabit { payload["new_habit"] = ["id": newHabit.id, "title": newHabit.title] }
            return await runtime.perform("save_quick_log_habits", payload)
        }
        guard !isLive else { return false }
        if let newHabit { badHabits.append(newHabit) }
        for id in edited { quickLogs[index].habitOutcomes[id] = outcomes[id] }
        return true
    }

    func addBadHabit(_ title: String) async -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, (1...80).contains(name.unicodeScalars.count) else { return false }
        if badHabits.contains(where: { $0.title.caseInsensitiveCompare(name) == .orderedSame }) { return true }
        if let runtime {
            return await runtime.perform("add_bad_habit", ["title": name])
        }
        guard !isLive, badHabits.count < 100 else { return false }
        badHabits.append(BadHabit(id: UUID().uuidString.lowercased(), title: name, createdAt: Date()))
        return true
    }

    func deleteBadHabit(_ id: String) async -> Bool {
        guard badHabitRemovalAvailable, !busy else { return false }
        if let runtime {
            return await runtime.perform("delete_bad_habit", ["habit_id": id])
        }
        guard !isLive else { return false }
        badHabits.removeAll { $0.id == id }
        for index in quickLogs.indices { quickLogs[index].habitOutcomes[id] = nil }
        for index in privateReflections.indices {
            privateReflections[index].checkIns.removeAll { $0.habitID == id }
        }
        privateReflections.removeAll { $0.note.isEmpty && $0.checkIns.isEmpty }
        return true
    }

    func canReflect(on session: Session) -> Bool {
        privateReflectionsAvailable && session.status(of: "me") == .going
            && trainingCompletionStatus(session) != nil
    }

    /// Saves the private note and the selected outcome for each habit. New habits
    /// are created in the same command so the reflection never references a half-save.
    @discardableResult
    func savePrivateReflection(sessionID: String, note: String,
                               outcomes: [String: BadHabitOutcome], newHabits: [BadHabit]) async -> Bool {
        guard !busy, let session = findSession(sessionID), canReflect(on: session),
              note.count <= 4_000, newHabits.count <= 20, !outcomes.values.contains(.untracked) else { return false }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload: [String: Any] = [
            "session_id": sessionID,
            "note": cleanNote,
            "new_habits": newHabits.map { ["id": $0.id, "title": $0.title] },
            "check_ins": outcomes.map { ["habit_id": $0.key, "outcome": $0.value.rawValue] }
        ]
        if let runtime {
            return await runtime.perform("save_private_reflection", payload)
        }
        guard !isLive else { return false }
        let existingIDs = Set(badHabits.map(\.id))
        badHabits.append(contentsOf: newHabits.filter { !existingIDs.contains($0.id) })
        privateReflections.removeAll { $0.sessionID == sessionID }
        guard !cleanNote.isEmpty || !outcomes.isEmpty else { return true }
        let now = Date()
        let checks = outcomes.map { habitID, outcome in
            BadHabitCheckIn(id: "\(sessionID):\(habitID)", habitID: habitID,
                            sessionID: sessionID, outcome: outcome, createdAt: now)
        }
        privateReflections.append(PrivateReflection(id: sessionID, sessionID: sessionID,
                                                     note: cleanNote, updatedAt: now, checkIns: checks))
        return true
    }

    func friendship(_ id: String) -> Friendship? { friends.first { $0.id == id } }

    /// Your training partners who also train with this person, most connected first.
    func mutualPartners(_ id: String) -> [String] { circle.first { $0.id == id }?.mutual ?? [] }

    func isFollowing(_ id: String) -> Bool { following.contains(id) }

    /// Username lookup lets you follow someone just as you would by scanning their code.
    func canFollow(_ id: String) -> Bool {
        id != "me" && (usernamePeople[id] != nil || isFollowing(id) || friendship(id) != nil || circle.contains { $0.id == id } || partnerLists.values.contains { $0.contains(id) }
            || contactSuggestions.contains { $0.id == id } || gymMates.contains { $0.id == id })
    }

    static func usernameQuery(_ query: String) -> String {
        var value = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("@") { value.removeFirst() }
        return value
    }

    static func canSearchUsername(_ query: String) -> Bool {
        let value = usernameQuery(query)
        return (3...40).contains(value.count) && value.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
    }

    func searchUsernames(_ query: String) async throws -> [Person] {
        guard Self.canSearchUsername(query) else { return [] }
        let value = Self.usernameQuery(query)
        let generation = followGeneration
        let found: [Person]
        if let runtime {
            found = try await runtime.searchUsernames(value)
        } else {
            guard !isLive else { return [] }
            found = people.values.filter { $0.id != "me" && $0.username.hasPrefix(value) }
                .sorted { $0.username < $1.username }
        }
        try Task.checkCancellation()
        guard generation == followGeneration else { throw CancellationError() }
        let matches = Array(found.filter { $0.id != "me" }.prefix(20))
        for p in matches { usernamePeople[p.id] = p }
        return matches
    }

    /// Loads (or refreshes) someone's training partner list into `partnerLists`.
    func loadPartners(of id: String) async {
        var list: [String]
        if let runtime {
            guard let found = await runtime.partners(of: id) else { partnerLists[id] = nil; return }
            for p in found where p.id != "me" && people[p.id] == nil { listedPeople[p.id] = p }
            list = found.map(\.id)
        } else {
            guard !isLive else { return }
#if DEBUG || MAT_MIND_PROTOTYPE
            list = SeedData.partnerLists[id] ?? []
#else
            list = []
#endif
        }
        func yours(_ p: String) -> Bool { p == "me" || friendship(p) != nil }
        partnerLists[id] = list.sorted { yours($0) != yours($1) ? yours($0) : person($0).name < person($1).name }
    }

    /// Suggested for you: everyone sharing at least one training partner with you, most shared partners first.
    var suggestedPeople: [Person] {
        circle.filter { !$0.mutual.isEmpty && people[$0.id] != nil && friendship($0.id) == nil }
            .sorted { $0.mutual.count != $1.mutual.count ? $0.mutual.count > $1.mutual.count : person($0.id).name < person($1.id).name }
            .map { person($0.id) }
    }

    /// Name search over your training partners and the people they train with.
    /// Matches the start of any word in the name, or the username.
    func searchPeople(_ query: String) -> [Person] {
        var q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.hasPrefix("@") { q.removeFirst() }
        guard !q.isEmpty else { return [] }
        let ids = Set(friends.map(\.id)).union(following).union(circle.filter { !$0.mutual.isEmpty }.map(\.id))
        func rank(_ p: Person) -> Int { friendship(p.id) != nil ? 1000 : mutualPartners(p.id).count }
        return ids.map(person)
            .filter { p in
                let name = p.name.lowercased()
                return name.hasPrefix(q) || name.split(separator: " ").contains { $0.hasPrefix(q) } || p.username.lowercased().hasPrefix(q)
            }
            .sorted { rank($0) != rank($1) ? rank($0) > rank($1) : $0.name < $1.name }
    }

    func goal(_ id: String) -> MatGoal? { goals.first { $0.id == id } }

    func sharedGoal(_ id: String) -> SharedGoal? { sharedGoals.first { $0.id == id } }

    /// Shared goals waiting for your answer, newest first.
    var goalInvites: [SharedGoal] {
        sharedGoals.filter { $0.status == .pending }.sorted { ($0.sharedAt ?? .distantPast) > ($1.sharedAt ?? .distantPast) }
    }

    /// Shared goals you accepted, newest first.
    var acceptedSharedGoals: [SharedGoal] {
        sharedGoals.filter { $0.status == .accepted }.sorted { ($0.sharedAt ?? .distantPast) > ($1.sharedAt ?? .distantPast) }
    }

    /// Who one of your goals is shared with (person id → pending / accepted / declined).
    func recipients(ofGoal goalID: String) -> [String: String] {
        sharedGoalIDs[goalID].flatMap { goalRecipients[$0] } ?? [:]
    }

    /// The goal you attached to a session, if it still exists.
    func goal(forSession sessionID: String) -> MatGoal? { sessionGoals[sessionID].flatMap { goal($0) } }

    /// The soonest planned session this goal is attached to.
    func nextSession(forGoal goalID: String) -> Session? {
        plannedSessions.first { sessionGoals[$0.id] == goalID }
    }

    /// Sessions you organized that have already happened but aren't shared yet, newest first.
    /// Every one of them can be completed, not just the most recent, so a logged past
    /// session always has a way into Activity.
    var readyToShare: [Session] {
        guard isLive else { return toComplete.map { [$0] } ?? [] }
        let now = Date()
        return upcoming.filter { $0.organizer == "me" && startDate(of: $0) <= now }
            .sorted { startDate(of: $0) > startDate(of: $1) }
    }

    func isReadyToShare(_ sessionID: String) -> Bool { readyToShare.contains { $0.id == sessionID } }

    /// Invitations and accepted future plans, soonest first.
    var plannedSessions: [Session] { trainingSessions(past: false) }

    /// Date, not publication or photo state, determines which Training tab owns a session.
    /// Label-only sample plans remain upcoming; draft and completion samples remain past.
    func trainingSessions(past: Bool, relativeTo now: Date = Date()) -> [Session] {
        let completedIDs = Set(completedSessions.map(\.id))
        let draftIDs = Set(drafts.map(\.id))
        var seen: Set<String> = []
        let sessions = upcoming + drafts + (toComplete.map { [$0] } ?? []) + completedSessions
        return sessions.filter { session in
            guard seen.insert(session.id).inserted,
                  session.status(of: "me") == .going || session.status(of: "me") == .invited else { return false }
            let elapsed = completedIDs.contains(session.id) || (session.startsAt.map { $0 <= now }
                ?? (draftIDs.contains(session.id) || session.id == toComplete?.id))
            return elapsed == past
        }.sorted {
            let first = startDate(of: $0), second = startDate(of: $1)
            return first == second ? $0.id < $1.id : (past ? first > second : first < second)
        }
    }

    func isCompleted(_ session: Session) -> Bool { completedSessions.contains { $0.id == session.id } }

    func trainingCompletionStatus(_ session: Session) -> TrainingCompletionStatus? {
        let current = findSession(session.id) ?? session
        if sharedSessionIDs.contains(current.id) || isCompleted(current)
            || current.people.contains(where: { $0.id == "me" && $0.attended }) { return .completed }
        return nil
    }

    /// The Training card action applies only to hosted past sessions with no attendance log or post.
    func canCompleteTraining(_ session: Session, now: Date = Date()) -> Bool {
        guard let current = findSession(session.id), current.organizer == "me",
              current.status(of: "me") == .going, trainingCompletionStatus(current) == nil else { return false }
        return trainingSessions(past: true, relativeTo: now).contains { $0.id == current.id }
    }

    /// Completion and sharing are separate: a checked-in session can still need a memory.
    /// Published memories use the separate View memory action.
    func canShareTrainingMemory(_ session: Session, now: Date = Date()) -> Bool {
        guard let current = findSession(session.id), current.status(of: "me") == .going,
              trainingCompletionStatus(current) == .completed,
              !sharedSessionIDs.contains(current.id),
              trainingSessions(past: true, relativeTo: now).contains(where: { $0.id == current.id }) else { return false }
        if current.organizer == "me" {
            return quickTrainingLogEnabled
        }
        return canPostParticipantPhoto(current, now: now)
    }

    func canViewTrainingMemory(_ session: Session, now: Date = Date()) -> Bool {
        guard let current = findSession(session.id), current.status(of: "me") == .going,
              trainingCompletionStatus(current) == .completed,
              trainingSessions(past: true, relativeTo: now).contains(where: { $0.id == current.id }) else { return false }
        return sharedSessionIDs.contains(current.id) || posts.contains { $0.sessionID == current.id }
    }

    func openTrainingMemory(_ session: Session) async {
        guard canViewTrainingMemory(session) else { return }
        let generation = trainingGeneration, startingPath = path, startingTab = tab
        let cached = posts.first { $0.sessionID == session.id }?.id
        let id: String?
        if let cached { id = cached }
        else { id = await runtime?.trainingMemoryPostID(session.id) }
        guard generation == trainingGeneration, path == startingPath, tab == startingTab else { return }
        guard let id else { showToast("Couldn't open the memory. Try again.", .danger); return }
        go(.post(id: id))
    }

    /// Keep the private check-in available for reviewing and editing saved outcomes.
    func canCheckInTraining(_ session: Session, now: Date = Date()) -> Bool {
        guard let current = findSession(session.id), canReflect(on: current),
              current.people.contains(where: { $0.id == "me" && $0.attended }),
              trainingSessions(past: true, relativeTo: now).contains(where: { $0.id == current.id }) else { return false }
        return true
    }

    /// Retirement only affects the Past list, never the sessions behind rhythm or history.
    func isRetiredTrainingCard(_ session: Session, now: Date = Date()) -> Bool {
        let current = findSession(session.id) ?? session
        guard let start = current.startsAt, start <= now.addingTimeInterval(-3 * 86_400) else { return false }
        return !sharedSessionIDs.contains(current.id) && reflection(forSession: current.id)?.checkIns.isEmpty != false
    }

    /// Coming up includes only future personal plans whose attendance is not yet confirmed.
    func activityPlans(at now: Date = Date()) -> [Session] {
        var seen: Set<String> = []
        return (calendarSessions + discoverableSessions)
            .filter { seen.insert($0.id).inserted }
            .filter { trainingCompletionStatus($0) == nil && $0.status(of: "me") != .declined && $0.status(of: "me") != .invited && ($0.organizer == "me" || $0.status(of: "me") == .going) }
            .filter { startDate(of: $0) > now }
            .sorted {
                let first = startDate(of: $0), second = startDate(of: $1)
                return first == second ? $0.id < $1.id : first < second
            }
    }

    /// Unanswered crew plans are discoverable here; joined plans belong in Coming up.
    func openCrewSessions(at now: Date = Date()) -> [Session] {
        var seen: Set<String> = []
        return (calendarSessions + discoverableSessions)
            .filter { seen.insert($0.id).inserted }
            .filter { $0.organizer != "me" && $0.privacy == .link && $0.status(of: "me") == nil && startDate(of: $0) > now && trainingCompletionStatus($0) == nil }
            .sorted {
                let first = startDate(of: $0), second = startDate(of: $1)
                return first == second ? $0.id < $1.id : first < second
            }
    }

    /// Keep Activity tied to the nearest unshared session, on either side of now.
    /// Invitations and declined plans aren't training the member has committed to.
    func activityPrompt(at now: Date) -> Session? {
        var sessions = upcoming
        if let toComplete, !sessions.contains(where: { $0.id == toComplete.id }) {
            sessions.append(toComplete)
        }
        return sessions.filter { $0.organizer == "me" || $0.status(of: "me") == .going }
            .min {
                let first = startDate(of: $0), second = startDate(of: $1)
                let firstDistance = abs(first.timeIntervalSince(now))
                let secondDistance = abs(second.timeIntervalSince(now))
                if firstDistance != secondDistance { return firstDistance < secondDistance }
                // Prefer the past session on a tie, then keep equal-time rows stable.
                return first == second ? $0.id < $1.id : first < second
            }
    }

    /// Keep the selected plan after its start; day-only quick logs never complete a session.
    func quickLogActivityPrompt(keeping sessionID: String?, now: Date = Date()) -> Session? {
        let candidates = calendarSessions.filter {
            ($0.organizer == "me" || $0.status(of: "me") == .going)
                && $0.status(of: "me") != .declined && $0.status(of: "me") != .invited
                && trainingCompletionStatus($0) == nil
        }
        if let sessionID, let current = candidates.first(where: { $0.id == sessionID }) { return current }
        let future = candidates.filter { startDate(of: $0) >= now }
        return (future.isEmpty ? candidates : future).min {
            let a = startDate(of: $0), b = startDate(of: $1)
            let distanceA = abs(a.timeIntervalSince(now)), distanceB = abs(b.timeIntervalSince(now))
            return distanceA == distanceB ? $0.id < $1.id : distanceA < distanceB
        }
    }

    var unreadCount: Int { notifications.filter(\.unread).count }

    /// Offer known partners only. The server independently checks visibility for
    /// every recipient, including blocks and changes made since this snapshot.
    func mentionCandidates(for post: Post? = nil, including attendees: [String] = []) -> [Person] {
        var ids = Set(attendees)
        if let post {
            ids.formUnion(post.participants)
            ids.insert(post.organizer)
            if post.participants.contains("me") || post.organizer == "me" {
                ids.formUnion(friends.map(\.id))
            }
        } else {
            ids.formUnion(friends.map(\.id))
        }
        return ids.filter { $0 != "me" }.compactMap { people[$0] }
            .filter { !$0.username.isEmpty }.sorted { $0.username < $1.username }
    }

    // MARK: Navigation

    func enterDemo() {
        if let runtime { Task { await runtime.authenticate() }; return }
        guard !isLive else { return }
        setTab(.activity)
        isSignedIn = true
    }

    func signOutOfDemo() {
        if let runtime { Task { await runtime.signOut() }; return }
        reset()
        showDemoPanel = false
        isSignedIn = false
    }

    var analyticsEnabled = UserDefaults.standard.bool(forKey: "matmonkey.analyticsConsent")
    func setAnalyticsEnabled(_ enabled: Bool) {
        analyticsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "matmonkey.analyticsConsent")
        runtime?.setTelemetryConsent(enabled)
    }
    func go(_ route: Route) {
        if case .create = route {
            runtime?.track("training_session_creation_started", screen: "create", properties: ["creation_attempt_id": UUID().uuidString, "attempt_stage": "editor"])
        }
        path.append(route)
    }

    /// Opens someone's profile: yours is the Profile tab; everyone else, partners included, gets the same profile page.
    func openPerson(_ id: String) {
        if id == "me" { setTab(.profile); return }
        go(.person(id: id))
    }

    /// Follow or unfollow. The button flips right away; live, the next refresh confirms it.
    func setFollowing(_ id: String, _ follow: Bool) {
        guard id != "me", !pendingFollows.contains(id) else { return }
        guard !follow || canFollow(id) else { return }
        let previous = following.contains(id)
        if follow { following.insert(id) } else { following.remove(id) }
        if isLive, let runtime {
            let generation = followGeneration
            let username = follow ? usernamePeople[id]?.username : nil
            pendingFollows.insert(id)
            Task {
                guard generation == followGeneration else { return }
                let saved: Bool
                if let username {
                    saved = await runtime.perform("follow_username", ["username": username, "user_id": id])
                } else {
                    saved = await runtime.perform("set_follow", ["user_id": id, "follow": follow])
                }
                guard generation == followGeneration else { return }
                if !saved {
                    if previous { following.insert(id) } else { following.remove(id) }
                }
                pendingFollows.remove(id)
            }
        } else if !isLive, follow {
            addFriend(id)
        } else if !isLive {
            friends.removeAll { $0.id == id }
        }
    }

    func back() {
        guard !path.isEmpty else { return }
        if case .create = path.last { pendingPlanGoal = nil }
        path.removeLast()
    }

    func replace(_ route: Route) {
        if !path.isEmpty { path.removeLast() }
        path.append(route)
    }

    func setTab(_ newTab: AppTab) {
        pendingPlanGoal = nil
        path = []
        tab = newTab
    }

    func copySessionLink(_ id: String) {
        if let runtime { Task { await runtime.copySessionLink(id) } }
        else { showToast("Invite link copied", .success) }
    }

    func sessionInvitationURL(_ id: String) async -> URL? {
        await runtime?.sessionInvitationURL(id)
    }

    func prepareSessionInvitation(_ id: String) async {
        guard isLive, let session = findSession(id), session.organizer == "me", !isCompleted(session) else { return }
        await runtime?.prepareSessionInvitation(id)
    }

    func refreshTrainingInvitation(_ id: String) async {
        guard isLive else { return }
        await runtime?.refreshTrainingInvitation(id)
    }

    // MARK: Feedback

    func showToast(_ message: String, _ variant: MMToastVariant = .neutral, inline: Bool = false) {
        let data = MMToastData(message: message, variant: variant, inline: inline)
        toast = data
        later(2.6) { [weak self] in
            if self?.toast?.id == data.id { self?.toast = nil }
        }
    }

    // MARK: Monkey

    /// The monkey builder, open over whatever screen the member was on.
    var editingMonkey = false
    /// The one-time "Your monkey's waiting" sheet for members who joined before monkeys.
    var monkeyPromptVisible = false
    /// Whether this account already answered that sheet (Build my monkey or Maybe later).
    private(set) var monkeyPromptAnswered = true
    /// The one-time "Your monkey got new gear" sheet for members whose monkey predates extras.
    var extrasPromptVisible = false
    /// Whether this account already answered it, or met extras in the builder anyway.
    private(set) var extrasPromptAnswered = true
    /// The builder opens on the Extras tab when it comes from that sheet.
    var monkeyEditorStartsOnExtras = false
    @ObservationIgnored private var monkeyAccount: String?

    // MARK: Free open mats (coming soon)

    /// Whether this account tapped Notify me on the Activity teaser. Live accounts are on
    /// the server's waitlist; this device remembers the answer per account.
    private(set) var openMatsWaitlisted = false
    /// A join or leave is on its way, so the card doesn't take a second tap.
    private(set) var savingOpenMatsWaitlist = false
    /// The full "You're on the list" confirmation shows only in the visit where you joined.
    /// Once the app goes to the background, the card shrinks to just its map.
    private(set) var openMatsConfirmationVisible = false

    // MARK: Free open mats

    /// Live open mats near you, your submissions and (for admins) the review list. See OpenMats.swift.
    var openMatBoard = OpenMatBoard()
    /// Your city, from Apple Maps' answer for your home gym. Nil until known.
    var openMatCity: String?
    /// The home gym `openMatCity` was looked up for.
    var openMatCityGym: String?
    /// A submit, review or join is on its way.
    var savingOpenMat = false
    /// The preview's local board is set up once per sign-in.
    var openMatPreviewSeeded = false

    // MARK: What's new

    /// Existing members without an Auth-confirmed number get this once on Activity.
    var phoneDiscoveryPromptVisible = false
    private(set) var phoneDiscoveryPromptAnswered = true
    var calendarStampPromptVisible = false
    private(set) var calendarStampPromptAnswered = true
    /// Open Stats → Activity after the introduction closes. Never changes training history.
    var profileActivityRequest: UUID?

    var habitIntroductionVisible = false
    private(set) var habitIntroductionAnswered = true
    var badHabitStatsRequest: UUID?

    private var habitIntroductionPending: Bool {
        !habitIntroductionAnswered && quickTrainingLogEnabled && quickLogHabitsAvailable && privateReflectionsAvailable
    }

    var shouldIntroduceHabits: Bool {
        habitIntroductionPending && isSignedIn && !me.name.isEmpty && contactDiscoveryReadyForAnnouncements
            && !phoneDiscoveryAnnouncementPending && !calendarStampAnnouncementPending && !announcedThisLaunch
            && path.isEmpty && tab == .activity && !busy && !onboardingRollCall && !showDemoPanel
            && !editingMonkey && !phoneDiscoveryPromptVisible && !calendarStampPromptVisible
            && !monkeyPromptVisible && !extrasPromptVisible && !widgetPromptVisible && widgetQuickLogRequest == nil
    }

    func finishHabitIntroduction(showStats: Bool) {
        habitIntroductionAnswered = true
        if isLive, let monkeyAccount {
            UserDefaults.standard.set(true, forKey: Self.habitIntroductionKey(monkeyAccount))
        }
        guard showStats, tab == .activity, path.isEmpty else { return }
        profileActivityRequest = nil
        widgetProfileSectionRequest = nil
        badHabitStatsRequest = UUID()
        setTab(.profile)
    }

    private var calendarStampAnnouncementPending: Bool {
        !calendarStampPromptAnswered
    }

    private var phoneDiscoveryAnnouncementPending: Bool {
        isLive && contactDiscoveryChecked && contactDiscovery?.phoneConfirmed == false
            && !phoneDiscoveryPromptAnswered
    }

    private var contactDiscoveryReadyForAnnouncements: Bool {
        !isLive || contactDiscoveryChecked
    }

    /// Confirmed new members skip this; existing members can answer once or keep Account
    /// as the permanent way to add a number later.
    var shouldAskForPhoneDiscovery: Bool {
        isSignedIn && !me.name.isEmpty && phoneDiscoveryAnnouncementPending && !announcedThisLaunch
            && path.isEmpty && tab == .activity && !busy && !onboardingRollCall && !showDemoPanel
            && !editingMonkey && !monkeyPromptVisible && !extrasPromptVisible && !widgetPromptVisible
            && !calendarStampPromptVisible && widgetQuickLogRequest == nil
    }

    /// Introduce Stats → Activity monkey stamps before older announcements, once per account.
    var shouldAnnounceCalendarStamp: Bool {
        isSignedIn && !me.name.isEmpty && contactDiscoveryReadyForAnnouncements
            && !phoneDiscoveryAnnouncementPending && calendarStampAnnouncementPending && !announcedThisLaunch
            && path.isEmpty && tab == .activity && !busy && !onboardingRollCall && !showDemoPanel
            && !editingMonkey && !phoneDiscoveryPromptVisible && !monkeyPromptVisible && !extrasPromptVisible && !widgetPromptVisible
            && widgetQuickLogRequest == nil
    }

    /// Maybe later, a swipe, or a successful confirmation all retire this invitation.
    func answerPhoneDiscoveryPrompt() {
        phoneDiscoveryPromptAnswered = true
        if isLive, let monkeyAccount {
            UserDefaults.standard.set(true, forKey: Self.phoneDiscoveryPromptKey(monkeyAccount))
        }
    }

    func answerCalendarStampPrompt() {
        calendarStampPromptAnswered = true
        if isLive, let monkeyAccount {
            UserDefaults.standard.set(true, forKey: Self.calendarStampPromptKey(monkeyAccount))
        }
    }

    func showActivityCalendar() {
        // This request normally comes from the one-time stamp sheet on Activity. Its
        // dismissal completes asynchronously, so do not let a stale callback steal
        // navigation after the member has already chosen Training or Goals.
        guard tab == .activity || tab == .profile else { return }
        widgetProfileSectionRequest = nil
        setTab(.profile)
        profileActivityRequest = UUID()
    }

    /// The one-time "Log training in one tap" sheet for members without Your rhythm.
    var widgetPromptVisible = false
    /// Whether this account already answered it (Got it, Maybe later or a swipe).
    private(set) var widgetPromptAnswered = true
    /// Whether a Your rhythm widget is on a home screen. Nil until WidgetKit answers,
    /// and the sheet never shows on a guess.
    var hasRhythmWidget: Bool?
    /// What's-new sheets show one per launch, so they never stack. Never saved.
    private(set) var announcedThisLaunch = false

    /// Called as a what's-new sheet appears.
    func noteAnnouncementShown() { announcedThisLaunch = true }

    /// Ask once, on Activity with nothing pushed, after the profile exists.
    var shouldAskForMonkey: Bool {
        isSignedIn && !me.name.isEmpty && me.monkey == nil && !monkeyPromptAnswered
            && path.isEmpty && tab == .activity && !editingMonkey && !announcedThisLaunch
            && contactDiscoveryReadyForAnnouncements && !phoneDiscoveryAnnouncementPending
            && !calendarStampAnnouncementPending && !habitIntroductionPending
    }

    /// Ask once, on Activity with nothing pushed, if their monkey has no extras yet.
    /// Never on top of (or right after) the "Your monkey's waiting" sheet.
    var shouldAnnounceExtras: Bool {
        isSignedIn && !me.name.isEmpty && me.monkey?.hasExtras == false && !extrasPromptAnswered
            && path.isEmpty && tab == .activity && !editingMonkey && !monkeyPromptVisible
            && !announcedThisLaunch
            && contactDiscoveryReadyForAnnouncements && !phoneDiscoveryAnnouncementPending
            && !calendarStampAnnouncementPending && !habitIntroductionPending
    }

    /// Existing members (or an interrupted setup) hear about Your rhythm after the monkey
    /// sheets, unless they already answered in onboarding or have the widget on a home screen.
    var shouldAnnounceWidget: Bool {
        isSignedIn && !me.name.isEmpty && !widgetPromptAnswered && quickTrainingLogEnabled
            && hasRhythmWidget == false && !announcedThisLaunch
            && contactDiscoveryReadyForAnnouncements && !phoneDiscoveryAnnouncementPending
            && (me.monkey != nil || monkeyPromptAnswered)
            && (me.monkey?.hasExtras != false || extrasPromptAnswered)
            && path.isEmpty && tab == .activity && !editingMonkey && !onboardingRollCall
            && !monkeyPromptVisible && !extrasPromptVisible
            && !calendarStampAnnouncementPending && !habitIntroductionPending
    }

    private static func monkeyPromptKey(_ account: String) -> String { "matmonkeys.monkeyPrompt.\(account)" }
    // The original key could be set by the launch race before a member's profile
    // loaded. It cannot distinguish a real dismissal from that false answer.
    // Give eligible members one invitation again, then persist their answer here.
    private static func extrasPromptKey(_ account: String) -> String { "matmonkeys.extrasPrompt.v2.\(account)" }
    private static func widgetPromptKey(_ account: String) -> String { "matmonkeys.widgetPrompt.\(account)" }
    private static func habitIntroductionKey(_ account: String) -> String { "matmonkeys.badHabitIntroduction.v1.\(account)" }
    private static func calendarStampPromptKey(_ account: String) -> String { "matmonkeys.profileStampPrompt.v1.\(account)" }
    private static func phoneDiscoveryPromptKey(_ account: String) -> String { "matmonkeys.phoneDiscoveryPrompt.v1.\(account)" }
    private static func openMatsWaitlistKey(_ account: String) -> String { "matmonkeys.openMatsWaitlist.\(account)" }

    /// Installed app: reads whether the signed-in account already answered the invitations.
    /// Someone still setting up their profile meets extras in the builder, so they're
    /// never told about them.
    func loadMonkeyPrompt(account: String, settingUp: Bool = false) {
        guard isLive, monkeyAccount != account else { return }
        monkeyAccount = account
        monkeyPromptAnswered = UserDefaults.standard.bool(forKey: Self.monkeyPromptKey(account))
        extrasPromptAnswered = UserDefaults.standard.bool(forKey: Self.extrasPromptKey(account))
        widgetPromptAnswered = UserDefaults.standard.bool(forKey: Self.widgetPromptKey(account))
        calendarStampPromptAnswered = UserDefaults.standard.bool(forKey: Self.calendarStampPromptKey(account))
        habitIntroductionAnswered = UserDefaults.standard.bool(forKey: Self.habitIntroductionKey(account))
        phoneDiscoveryPromptAnswered = UserDefaults.standard.bool(forKey: Self.phoneDiscoveryPromptKey(account))
        openMatsWaitlisted = UserDefaults.standard.bool(forKey: Self.openMatsWaitlistKey(account))
        loadFollowSuggestionState(account: account)
        // Someone setting up meets extras in the builder, then widgets, bad habits and stamps.
        // Suppress what's-new sheets while that onboarding flow is in progress.
        if settingUp { answerExtrasPrompt(); announcedThisLaunch = true }
    }

    /// Got it, Maybe later or a swipe: either way the widget sheet doesn't come back.
    func answerWidgetPrompt() {
        widgetPromptAnswered = true
        if isLive, let monkeyAccount { UserDefaults.standard.set(true, forKey: Self.widgetPromptKey(monkeyAccount)) }
    }

    /// Try on extras or Maybe later: either way the sheet doesn't come back.
    func answerExtrasPrompt() {
        extrasPromptAnswered = true
        if isLive, let monkeyAccount { UserDefaults.standard.set(true, forKey: Self.extrasPromptKey(monkeyAccount)) }
    }

    /// Build or Maybe later: either way the sheet doesn't come back. Account keeps the row.
    func answerMonkeyPrompt() {
        monkeyPromptAnswered = true
        if isLive, let monkeyAccount { UserDefaults.standard.set(true, forKey: Self.monkeyPromptKey(monkeyAccount)) }
    }

    /// Notify me / Undo on the free open mats teaser. Live, the set_open_mat_waitlist command
    /// keeps the server's list (the launch push goes to it) and joining asks for push
    /// permission, since that's how the news arrives. The preview only flips the card.
    func setOpenMatsWaitlist(_ joined: Bool) async {
        guard !savingOpenMatsWaitlist, openMatsWaitlisted != joined else { return }
        if isLive {
            guard let runtime, let account = monkeyAccount else { return }
            savingOpenMatsWaitlist = true
            let saved = await runtime.perform("set_open_mat_waitlist", ["joined": joined])
            savingOpenMatsWaitlist = false
            // On failure the app's error alert explains it and the card stays as it was.
            guard saved else { return }
            UserDefaults.standard.set(joined, forKey: Self.openMatsWaitlistKey(account))
            openMatsWaitlisted = joined
            openMatsConfirmationVisible = joined
            if joined, let failure = await runtime.enableNotifications() { showToast(failure) }
        } else {
            openMatsWaitlisted = joined
            openMatsConfirmationVisible = joined
        }
    }

    /// Leaving the app ends the visit where you joined: next time, just the map.
    func settleOpenMatsConfirmation() {
        openMatsConfirmationVisible = false
    }

    /// Saves the signed-in member's monkey: the set_monkey command when live, this device in preview.
    func saveMonkey(_ look: MMMonkeyLook) async -> Bool {
        if isLive {
            guard let runtime else { return false }
            // Closing Account (where Build my monkey lives) saves the profile. A command
            // that starts while another is running is dropped, so wait for that save first.
            let deadline = Date().addingTimeInterval(8)
            while runtime.busy && Date() < deadline {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard !runtime.busy else {
                showToast("Still saving your profile. Try again in a moment.")
                return false
            }
            guard await runtime.perform("set_monkey", ["monkey": look.code, "extras": look.extrasCode]) else { return false }
        }
        me.monkey = look
        answerMonkeyPrompt()
        // They've been in the builder, Extras tab included.
        answerExtrasPrompt()
        return true
    }

    private func later(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        let task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            work()
        }
        timers.append(task)
    }

    // MARK: Mutations

    private func updatePost(_ id: String, _ change: (inout Post) -> Void) {
        if let i = posts.firstIndex(where: { $0.id == id }) { change(&posts[i]) }
    }

    private func updateSession(_ id: String, _ change: (inout Session) -> Void) {
        if let i = upcoming.firstIndex(where: { $0.id == id }) { change(&upcoming[i]) }
        if let i = drafts.firstIndex(where: { $0.id == id }) { change(&drafts[i]) }
        if let i = completedSessions.firstIndex(where: { $0.id == id }) { change(&completedSessions[i]) }
        if var session = toComplete, session.id == id {
            change(&session)
            toComplete = session
        }
        if !isLive, let session = findSession(id) {
            for i in posts.indices where posts[i].sessionID == id {
                posts[i].photoContributions = session.sessionPhotos.filter { $0.author != session.organizer }
            }
        }
    }

    func like(_ id: String) {
        guard let post = post(id) else { return }
        if isLive { runtime?.setLike(id, liked: !post.likes.contains("me")); return }
        updatePost(id) { p in
            if p.likes.contains("me") { p.likes.removeAll { $0 == "me" } } else { p.likes.insert("me", at: 0) }
        }
    }

    var failedCommentDrafts: [String: String] = [:]

    func submitComment(_ id: String, _ text: String) -> CommentSubmission? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        if isLive {
            guard let submission = runtime?.submitComment(id, text: body) else { return nil }
            failedCommentDrafts[id] = nil
            return submission
        }
        failedCommentDrafts[id] = nil
        let comment = Comment(who: "me", text: body, createdAt: Date())
        updatePost(id) { $0.comments.append(comment) }
        return CommentSubmission(id: comment.id, save: Task { true })
    }

    func comment(_ id: String, _ text: String) {
        _ = submitComment(id, text)
    }

    /// Your own comments, and any comment on a post you organized, can be deleted.
    func canDelete(_ comment: Comment, on postID: String) -> Bool {
        comment.who == "me" || post(postID)?.organizer == "me"
    }

    /// Deletes a comment. Live, the runtime hides it right away and brings it back if the delete fails.
    func deleteComment(_ comment: Comment, on postID: String) {
        if isLive {
            guard let cloudID = comment.cloudID else { return }
            send("delete_comment", ["comment_id": cloudID], success: { self.showToast("Comment deleted") })
            return
        }
        updatePost(postID) { $0.comments.removeAll { $0.id == comment.id } }
        showToast("Comment deleted")
    }

    /// Reasons offered when reporting a post or comment (sent as the report's text).
    static let reportReasons = ["Spam or scam", "Harassment or bullying", "Nudity or sexual content",
                                "Violence or threats", "Hate speech", "Something else"]

    /// Reports a post, or one of its comments when `commentID` is set. Reports go to the
    /// Mat Monkey team only; the person reported isn't told.
    @discardableResult
    func report(postID: String, commentID: String? = nil, reason: String) async -> Bool {
        if isLive {
            guard let runtime else { return false }
            let ok: Bool
            if let commentID {
                ok = await runtime.perform("report_comment", ["comment_id": commentID, "reason": reason])
            } else {
                ok = await runtime.perform("report_post", ["post_id": postID, "reason": reason])
            }
            guard ok else { return false }
        }
        showToast("Thanks for telling us. We'll take a look.", .success)
        return true
    }

    func editCaption(_ id: String, _ caption: String) {
        if isLive {
            send("edit_post", ["post_id": id, "caption": caption], success: { self.showToast("Caption updated", .success) })
            return
        }
        updatePost(id) { $0.caption = caption }
        showToast("Caption updated", .success)
    }

    func deletePost(_ id: String) {
        if isLive {
            // The runtime hides the post immediately; leave its page now rather than after the round trip.
            back()
            send("delete_post", ["post_id": id], success: { self.showToast("Post deleted from every profile") })
            return
        }
        posts.removeAll { $0.id == id }
        back()
        showToast("Post deleted from every profile")
    }

    func removeMe(from id: String) {
        if isLive { send("remove_tag", ["post_id": id], success: { self.back() }); return }
        updatePost(id) { $0.participants.removeAll { $0 == "me" } }
        back()
        showToast("You're off that post. It's gone from your profile.")
    }

    /// Longest note a guest can leave the organizer when declining (the server enforces it too).
    static let declineNoteLimit = 200

    /// `note` is only sent when declining; blank notes are dropped.
    func rsvp(_ sessionID: String, _ status: RSVP, note: String? = nil) {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let declineNote = status == .declined && !trimmed.isEmpty ? String(trimmed.prefix(Self.declineNoteLimit)) : nil
        let host = (findSession(sessionID)?.organizer ?? trainingInvitations.first { $0.id == sessionID }?.organizer).map { person($0).firstName }
        let declinedToast = declineNote != nil ? host.map { "Declined. \($0) got your note." } ?? "Declined. Your note is on its way." : "Declined. No hard feelings."
        if isLive, let runtime {
            Task {
                var payload: [String: Any] = ["session_id": sessionID, "rsvp": status.rawValue]
                if let declineNote { payload["note"] = declineNote }
                let saved = await runtime.perform("set_rsvp", payload)
                // The organizer can delete the invitation after this screen was checked.
                // Refresh a rejected RSVP so stale controls immediately become unavailable.
                if !saved { await runtime.refreshTrainingInvitation(sessionID) }
                else if status == .declined { showToast(declinedToast) }
            }
            return
        }
        let acceptedSeries = findSession(sessionID).flatMap { session in
            session.status(of: "me") == .invited && status == .going ? session.seriesID : nil
        }
        trainingInvitations.removeAll { invitation in
            invitation.id == sessionID || (acceptedSeries != nil && invitation.details?.seriesID == acceptedSeries)
        }
        // Joining a friend's open session from Activity makes it one of your plans.
        let opened = discoverableSessions.firstIndex { $0.id == sessionID }.map { discoverableSessions.remove(at: $0) }
        if let opened, status == .going { upcoming.append(opened) }
        updateSession(sessionID) { $0.set("me", status, declineNote: declineNote) }
        if let acceptedSeries {
            for i in upcoming.indices where upcoming[i].seriesID == acceptedSeries {
                upcoming[i].set("me", .going)
            }
        }
        for i in notifications.indices where notifications[i].session == sessionID { notifications[i].unread = false }
        if status == .going {
            fresh = sessionID + "me"
            if let opened {
                showToast("You're in. \(person(opened.organizer).firstName)'s been told.", .success)
            } else {
                showToast("You're in. See you on the mat.", .success)
            }
        } else {
            showToast(declinedToast)
        }
    }

    func removeParticipant(_ sessionID: String, _ personID: String) {
        if isLive { send("manage_participant", ["session_id": sessionID, "user_id": personID, "remove": true]); return }
        updateSession(sessionID) { $0.people.removeAll { $0.id == personID } }
        showToast("\(person(personID).firstName) removed")
    }

    func addParticipants(_ sessionID: String, _ ids: [String]) {
        if let runtime {
            Task { for id in ids { guard await runtime.perform("manage_participant", ["session_id": sessionID, "user_id": id, "remove": false]) else { return } } }
            return
        }
        guard !isLive else { return }
        updateSession(sessionID) { s in ids.forEach { s.set($0, .going) } }
        if let first = ids.first { fresh = sessionID + first }
        showToast("Added \(ids.count) to the session", .success)
    }

    func createSession(_ d: SessionDraft) {
        if runtime != nil {
            Task { await createSessions([SessionCreationRequest(draft: d)]) }
            return
        }
        guard !isLive else { return }
        guard TrainingFocusTree.isValid(d.focusItems) else {
            showToast("Name each focus, or remove the blank one.")
            return
        }
        let id = createPreviewTraining(d)
        if !d.past, let goal = pendingPlanGoal { setGoal(goal, forSession: id) }
        pendingPlanGoal = nil
        presentCreatedSession(id, past: d.past)
        showToast(d.invited.isEmpty ? "Session created" : "Invites sent to \(d.invited.count)", .success)
    }

    private func presentCreatedSession(_ id: String, past: Bool) {
        replace(.session(id: id))
        if past, let session = findSession(id) { openPostTrainingSteps(for: session) }
    }

    func canShareMemory(for session: Session) -> Bool {
        session.organizer == "me" && trainingCompletionStatus(session) != nil
            && quickTrainingLogEnabled && !sharedSessionIDs.contains(session.id)
    }

    func completeTrainingAndContinue(_ session: Session) async {
        guard !busy else { return }
        guard quickTrainingLogEnabled else {
            go(.complete(id: session.id))
            return
        }
        let startingPath = path
        let startingTab = tab
        guard await markTrainingDone(session), path == startingPath, tab == startingTab,
              let completed = findSession(session.id) else { return }
        if path.last != .session(id: session.id) { go(.session(id: session.id)) }
        openPostTrainingSteps(for: completed)
    }

    private func openPostTrainingSteps(for session: Session) {
        if canReflect(on: session) {
            go(.reflection(id: session.id, afterCompletion: true))
        } else if canShareMemory(for: session) {
            go(.complete(id: session.id))
        }
    }

    func finishHabitCheckIn(_ id: String, afterCompletion: Bool) {
        guard path.last == .reflection(id: id, afterCompletion: afterCompletion) else { return }
        if afterCompletion, let session = findSession(id), canShareMemory(for: session) {
            replace(.complete(id: id))
        } else {
            back()
        }
    }

    func createdCount(for requests: [SessionCreationRequest]) -> Int {
        requests.filter { createdSessions[$0.id] != nil }.count
    }

    /// Account changes invalidate both retry receipts and any in-flight batch.
    func resetSessionCreation() {
        creationGeneration = UUID()
        createdSessions = [:]
        creatingSessions = false
    }

    /// Editors use `presentingResult: false` to retain their route and leave pending planning goals alone.
    @discardableResult
    func createSessions(_ requests: [SessionCreationRequest], presentingResult: Bool = true) async -> Bool {
        guard !busy, !requests.isEmpty,
              requests.allSatisfy({ TrainingFocusTree.isValid($0.draft.focusItems) }),
              requests.count == 1 || requests.allSatisfy({ !$0.draft.past }),
              runtime != nil || !isLive else { return false }
        if isLive {
            guard requests.allSatisfy({ $0.draft.startsAt != nil && !$0.draft.gym.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return false }
        }
        let generation = creationGeneration
        let goalToAttach = !presentingResult || requests[0].draft.past ? nil : pendingPlanGoal
        var needsReconciliation = false
        var didReconcile = false
        creatingSessions = true
        defer {
            if generation == creationGeneration {
                creatingSessions = false
                if needsReconciliation && !didReconcile { runtime?.reconcileCreatedSessions() }
            }
        }
        let pending = requests.filter { createdSessions[$0.id] == nil }
        if let runtime, runtime.supportsTrainingBatch, pending.count > 1,
           pending.allSatisfy({ !$0.draft.past && $0.draft.recurrence == nil }) {
            for start in stride(from: 0, to: pending.count, by: 16) {
                guard generation == creationGeneration, !Task.isCancelled else { return false }
                let batch = Array(pending[start..<min(start + 16, pending.count)])
                guard let ids = await runtime.createBatch(batch), ids.count == batch.count, generation == creationGeneration else { return false }
                needsReconciliation = true
                for (request, id) in zip(batch, ids) {
                    createdSessions[request.id] = id
                    if let goalToAttach { setGoal(goalToAttach, forSession: id) }
                }
            }
        }
        for request in requests {
            guard generation == creationGeneration, !Task.isCancelled else { return false }
            if createdSessions[request.id] != nil { continue }
            let id: String?
            if let runtime {
                needsReconciliation = true
                id = await runtime.create(request.draft, key: request.id)
            }
            else { id = createPreviewTraining(request.draft) }
            guard generation == creationGeneration, let id else { return false }
            createdSessions[request.id] = id
            if let goalToAttach { setGoal(goalToAttach, forSession: id) }
        }
        if needsReconciliation {
            runtime?.reconcileCreatedSessions()
            didReconcile = true
        }
        guard generation == creationGeneration else { return false }
        guard presentingResult else { return true }
        pendingPlanGoal = nil
        if requests.count == 1, let request = requests.first, let id = createdSessions[request.id] {
            presentCreatedSession(id, past: request.draft.past)
            if request.draft.past {
                showToast("Session saved", .success)
            } else if request.draft.recurrence != nil {
                showToast(request.draft.invited.isEmpty ? "Recurring training created" : "Recurring invites sent", .success)
            } else {
                showToast(request.draft.invited.isEmpty ? "Session created" : "Invites sent to \(request.draft.invited.count)", .success)
            }
        } else {
            setTab(.training)
            showToast("\(requests.count) sessions created", .success)
        }
        return true
    }

    private func createPreviewTraining(_ d: SessionDraft) -> String {
        guard !d.past, let recurrence = d.recurrence, let start = d.startsAt else { return createPreviewSession(d) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: d.timezone) ?? .current
        let seriesID = UUID().uuidString
        let occurrences = d.scheduled(at: recurrence.dates(starting: start, calendar: calendar), calendar: calendar)
        let ids = occurrences.map { createPreviewSession($0, seriesID: seriesID) }
        return ids.first ?? createPreviewSession(d, seriesID: seriesID)
    }

    private func createPreviewSession(_ d: SessionDraft, seriesID: String? = nil) -> String {
        let id = "n\(UUID().uuidString)"
        var people = [Attendee(id: "me", status: .going, attended: d.past)]
        people += d.invited.map { Attendee(id: $0, status: d.past ? .going : .invited, attended: d.past) }
        let session = Session(id: id, title: d.title, day: d.day, date: d.date, month: d.month, time: d.time, gym: d.gym,
                              organizer: "me", privacy: d.privacy, people: people, note: d.note.isEmpty ? nil : d.note,
                              focusItems: TrainingFocusTree.normalized(d.focusItems), startsAt: d.startsAt, seriesID: seriesID)
        if d.past { completedSessions.append(session); return id }
        upcoming.append(session)
        // The first two invitees accept live, so the plan-together journey feels real.
        for (i, pid) in d.invited.prefix(2).enumerated() {
            later(2.2 + Double(i) * 2) { [weak self] in
                guard let self else { return }
                self.updateSession(id) { $0.set(pid, .going) }
                self.notifications.insert(AppNotification(id: "j\(UUID().uuidString)", kind: .joined, who: pid, session: id,
                                                          text: "joined \(d.title)", time: "now", unread: true), at: 0)
                self.fresh = id + pid
                self.showToast("\(self.person(pid).firstName) joined \(d.title)", .friend)
            }
        }
        return id
    }

    /// Pending checks survive navigation and overlay refreshes until the versioned save finishes.
    func displayedFocusItems(for session: Session) -> [TrainingFocus] {
        var items = session.focusItems
        for (id, completed) in pendingFocusChecks[session.id] ?? [:] {
            TrainingFocusTree.update(id, in: &items) { $0.isCompleted = completed }
        }
        return items
    }

    func setSessionFocusCompleted(_ sessionID: String, itemID: UUID, completed: Bool) {
        guard let session = findSession(sessionID), session.organizer == "me",
              trainingSessions(past: true).contains(where: { $0.id == sessionID }),
              session.focusItems.contains(where: { $0.id == itemID }) else { return }
        guard let runtime else {
            updateSession(sessionID) { session in
                TrainingFocusTree.update(itemID, in: &session.focusItems) { $0.isCompleted = completed }
            }
            return
        }
        pendingFocusChecks[sessionID, default: [:]][itemID] = completed
        guard focusCheckSaves[sessionID] == nil else { return }
        let generation = trainingGeneration
        focusCheckSaves[sessionID] = Task { [weak self] in
            guard let self else { return }
            defer { if generation == trainingGeneration { focusCheckSaves[sessionID] = nil } }
            // One in-flight versioned write per session. Each following write starts from
            // the refreshed outline, preserving edits to titles, details and linked goals.
            while !Task.isCancelled, generation == trainingGeneration,
                  let checks = pendingFocusChecks[sessionID], !checks.isEmpty,
                  let session = findSession(sessionID) {
                var items = session.focusItems
                for (id, completed) in checks {
                    TrainingFocusTree.update(id, in: &items) { $0.isCompleted = completed }
                }
                let saved = await runtime.saveFocusCompletion(sessionID, items)
                guard !Task.isCancelled, generation == trainingGeneration else { return }
                guard saved else {
                    pendingFocusChecks[sessionID] = nil
                    showToast("Couldn't save your checks. Please try again.", .danger)
                    return
                }
                updateSession(sessionID) { session in
                    for (id, completed) in checks {
                        TrainingFocusTree.update(id, in: &session.focusItems) { $0.isCompleted = completed }
                    }
                }
                for (id, completed) in checks where pendingFocusChecks[sessionID]?[id] == completed {
                    pendingFocusChecks[sessionID]?[id] = nil
                }
            }
            if generation == trainingGeneration { pendingFocusChecks[sessionID] = nil }
        }
    }

    @discardableResult
    func updateSessionFocus(_ sessionID: String, _ items: [TrainingFocus]) -> Bool {
        if let runtime {
            Task { _ = await runtime.saveFocus(sessionID, items) }
            return false
        }
        guard let session = findSession(sessionID), session.organizer == "me", TrainingFocusTree.isValid(items) else { return false }
        let normalized = TrainingFocusTree.normalized(items)
        if let i = upcoming.firstIndex(where: { $0.id == sessionID }) {
            upcoming[i].focusItems = normalized
        } else if let i = drafts.firstIndex(where: { $0.id == sessionID }) {
            drafts[i].focusItems = normalized
        } else if let i = completedSessions.firstIndex(where: { $0.id == sessionID }) {
            completedSessions[i].focusItems = normalized
        } else if toComplete?.id == sessionID {
            toComplete?.focusItems = normalized
        } else {
            return false
        }
        showToast("Focus plan updated", .success)
        return true
    }

    @discardableResult
    func saveSessionPhoto(_ sessionID: String, photo: String) async -> Bool {
        guard let session = findSession(sessionID), session.organizer == "me", !isCompleted(session) else { return false }
        if let runtime { return await runtime.saveSessionPhoto(sessionID, photo: photo) }
        guard !isLive else { return false }
        updateSession(sessionID) { session in
            session.photos = [photo]
            if session.photoContributions != nil {
                session.photoContributions = session.sessionPhotos.filter { $0.author != "me" }
                    + [SessionPhoto(id: photo, author: "me", source: photo)]
            }
        }
        return true
    }

    func canPostParticipantPhoto(_ session: Session, now: Date = Date()) -> Bool {
        (!isLive || participantPhotosAvailable) && startDate(of: session) <= now
            && session.people.contains { $0.id == "me" && $0.status == .going && $0.attended }
    }

    @discardableResult
    func postParticipantPhoto(_ sessionID: String, photo: String, comment: String = "", replacing photoID: String?) async -> Bool {
        let body = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard body.unicodeScalars.count <= 2000, body.isEmpty || !isLive || photoCommentsAvailable || participantPhotoCommentsAvailable else { return false }
        guard let session = findSession(sessionID), canPostParticipantPhoto(session),
              session.sessionPhotos.first(where: { $0.author == "me" })?.id == photoID else { return false }
        if let runtime {
            return await runtime.postParticipantPhoto(sessionID, photo: photo, comment: body, replacing: photoID)
        }
        guard !isLive else { return false }
        updateSession(sessionID) { session in
            var contributions = session.sessionPhotos.filter { $0.author != "me" }
            contributions.append(SessionPhoto(id: UUID().uuidString, author: "me", source: photo, comment: body,
                comments: body.isEmpty ? [] : [Comment(who: "me", text: body, cloudID: UUID().uuidString, createdAt: Date())]))
            session.photoContributions = contributions
            if session.organizer == "me" { session.photos = [photo] }
        }
        showToast("Your photo is in the session", .success)
        return true
    }

    func setPostAudience(_ sessionID: String, audience: PostAudience, expected: PostAudience) async -> Bool {
        guard !isLive || photoCommentsAvailable else { return false }
        if let runtime {
            return await runtime.perform("set_session_post_audience", ["session_id": sessionID,
                "audience": audience.rawValue, "expected_audience": expected.rawValue])
        }
        guard let session = findSession(sessionID), session.organizer == "me", session.postAudience == expected else { return false }
        updateSession(sessionID) { $0.postAudience = audience }
        for i in posts.indices where posts[i].sessionID == sessionID { posts[i].audience = audience }
        return true
    }

    func addPhotoComment(_ photoID: String, text: String, actionID: UUID) async -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.unicodeScalars.count <= 2000, !isLive || photoCommentsAvailable else { return false }
        if let runtime {
            return await runtime.perform("add_session_photo_comment", ["media_id": photoID, "body": body,
                "action_id": actionID.uuidString])
        }
        let sessions = upcoming + completedSessions + drafts
        guard let session = sessions.first(where: { $0.sessionPhotos.contains { $0.id == photoID } }) else { return false }
        if session.sessionPhotos.contains(where: { photo in photo.id == photoID && photo.comments.contains { $0.cloudID == actionID.uuidString } }) { return true }
        updateSession(session.id) { session in
            var photos = session.sessionPhotos
            if let i = photos.firstIndex(where: { $0.id == photoID }) {
                photos[i].comments.append(Comment(who: "me", text: body, cloudID: actionID.uuidString, createdAt: Date()))
            }
            session.photoContributions = photos
        }
        return true
    }

    func deletePhotoComment(_ photoID: String, comment: Comment) async -> Bool {
        guard let id = comment.cloudID else { return false }
        if let runtime { return await runtime.perform("delete_session_photo_comment", ["comment_id": id]) }
        for session in upcoming + completedSessions + drafts where session.sessionPhotos.contains(where: { $0.id == photoID }) {
            guard comment.who == "me" || session.organizer == "me" else { return false }
            updateSession(session.id) { session in
                var photos = session.sessionPhotos
                if let i = photos.firstIndex(where: { $0.id == photoID }) { photos[i].comments.removeAll { $0.id == comment.id } }
                session.photoContributions = photos
            }
        }
        return true
    }

    @discardableResult
    func removeParticipantPhoto(_ sessionID: String, photoID: String) async -> Bool {
        guard let session = findSession(sessionID), canPostParticipantPhoto(session),
              session.sessionPhotos.contains(where: { $0.id == photoID && $0.author == "me" }) else { return false }
        if let runtime { return await runtime.removeParticipantPhoto(sessionID, photoID: photoID) }
        guard !isLive else { return false }
        updateSession(sessionID) { session in
            session.photoContributions = session.sessionPhotos.filter { $0.id != photoID }
            if session.organizer == "me" { session.photos = [] }
        }
        showToast("Your photo was removed")
        return true
    }

    @discardableResult
    func saveSessionMedia(_ sessionID: String, media: [String]) async -> Bool {
        guard SessionMedia.valid(media), let session = findSession(sessionID),
              session.organizer == "me", startDate(of: session) <= Date() else { return false }
        if let runtime { return await runtime.saveSessionMedia(sessionID, media: media) }
        guard !isLive else { return false }
        updateSession(sessionID) { session in
            session.photos = media
            session.usesMediaGallery = true
            if session.photoContributions != nil {
                session.photoContributions = session.sessionPhotos.filter { $0.author != "me" }
                    + media.map { SessionPhoto(id: $0, author: "me", source: $0) }
            }
        }
        return true
    }

    func publish(_ sessionID: String, media: [String], caption: String, people: [String]) -> PublishResult? {
        guard SessionMedia.valid(media), let result = publish(sessionID, photo: media.first, caption: caption, people: people) else { return nil }
        updatePost(result.post.id) { $0.media = media }
        updateSession(sessionID) { session in
            session.photos = media
            session.usesMediaGallery = true
            if session.photoContributions != nil {
                session.photoContributions = session.sessionPhotos.filter { $0.author != "me" }
                    + media.map { SessionPhoto(id: $0, author: "me", source: $0) }
            }
        }
        var updated = result
        updated.post.media = media
        return updated
    }

    func publish(_ sessionID: String, photo: String?, caption: String, people: [String]) -> PublishResult? {
        if isLive { return nil }
        guard var s = findSession(sessionID), s.organizer == "me", ShareRule.canPublish(hasPhoto: photo != nil, caption: caption) else { return nil }
        if let photo {
            s.photos = [photo]
            if s.photoContributions != nil {
                s.photoContributions = s.sessionPhotos.filter { $0.author != "me" }
                    + [SessionPhoto(id: photo, author: "me", source: photo)]
            }
        }
        let post = Post(id: "p\(Int(Date().timeIntervalSince1970 * 1000))", organizer: "me", title: s.title, gym: s.gym,
                        date: "\(s.day), \(s.month) \(s.date)", ago: "now", photo: photo, participants: people,
                        caption: caption, likes: [], extraLikes: 0, comments: [], focusItems: s.focusItems,
                        occurredAt: s.startsAt ?? Date(), time: s.time, sessionID: s.id, audience: s.postAudience,
                        photoContributions: s.sessionPhotos.filter { $0.author != s.organizer })
        let streaks = friends
            .filter { people.contains($0.id) && $0.thisWeek != .done }
            .map { StreakTick(id: $0.id, from: $0.streak, to: $0.streak + 1, friendship: $0) }
        posts.insert(post, at: 0)
        sharedSessionIDs.insert(s.id)
        completedSessions.removeAll { $0.id == s.id }
        var attended = s
        for i in attended.people.indices { attended.people[i].attended = people.contains(attended.people[i].id) }
        completedSessions.append(attended)
        upcoming.removeAll { $0.id == sessionID }
        drafts.removeAll { $0.id == sessionID }
        if toComplete?.id == sessionID { toComplete = nil }
        for i in friends.indices where people.contains(friends[i].id) { friends[i].thisWeek = .done }
        return PublishResult(post: post, streaks: streaks)
    }

    /// After publishing: jump to the feed, highlight the post, and let friends react.
    func showPost(_ id: String) {
        if isLive { path = []; tab = .activity; highlight = id; return }
        path = []
        tab = .activity
        highlight = id
        later(2.5) { [weak self] in self?.highlight = nil }
        later(1.8) { [weak self] in
            self?.updatePost(id) { $0.likes = ["sarah"]; $0.extraLikes = 0 }
            self?.showToast("Sarah liked your post", .friend)
        }
        later(3.8) { [weak self] in
            self?.updatePost(id) {
                $0.likes.append("alex")
                $0.comments.append(Comment(who: "alex", text: "Great rounds today. Same time next week?", fresh: true, createdAt: Date()))
            }
            self?.showToast("Alex commented on your post")
        }
    }

    func addFriend(_ id: String) {
        if isLive { return }
        guard id != "me" else { return }
        following.insert(id)
        if people[id] == nil, let person = listedPeople[id] ?? usernamePeople[id] { people[id] = person }
        guard !friends.contains(where: { $0.id == id }) else { return }
        friends.insert(Friendship(id: id, weeks: Array(repeating: false, count: 9), thisWeek: .pending, best: 0, together: 0), at: 0)
    }

    func readAll() {
        if isLive { send("read_notifications", [:]); return }
        for i in notifications.indices { notifications[i].unread = false }
    }

    func updateMe(name: String, email: String, belt: BeltRank, stripes: Int) {
        if isLive {
            send("save_profile", ["name": name, "belt": belt.rawValue, "stripes": stripes, "gym": me.gym, "timezone": TimeZone.current.identifier])
            return
        }
        me.name = name
        me.email = email
        me.belt = belt
        me.stripes = stripes
    }

    /// Sets the profile photo from picked image data. Live: uploaded to the cloud; preview: kept on this device.
    @discardableResult
    func updatePhoto(_ data: Data) async -> Bool {
        guard let image = UIImage(data: data), let jpeg = Self.avatarJPEG(image) else {
            showToast("That photo couldn't be read")
            return false
        }
        if isLive {
            guard let runtime, await runtime.saveAvatar(jpeg) else { return false }
            showToast("Profile photo updated", .success)
            return true
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("matmind-preview-avatar-\(UUID().uuidString).jpg")
        do { try jpeg.write(to: url, options: .atomic) } catch {
            showToast("That photo couldn't be saved")
            return false
        }
        if let old = me.photo, old.hasPrefix(FileManager.default.temporaryDirectory.path) { try? FileManager.default.removeItem(atPath: old) }
        me.photo = url.path
        showToast("Profile photo updated", .success)
        return true
    }

    /// Center-crops to a square, caps at 640px, and re-renders to strip EXIF (including location).
    nonisolated static func avatarJPEG(_ image: UIImage) -> Data? {
        let side = min(image.size.width, image.size.height)
        guard side > 0 else { return nil }
        let target = min(640, side)
        let scale = target / side
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).image { _ in
            image.draw(in: CGRect(x: (target - drawn.width) / 2, y: (target - drawn.height) / 2, width: drawn.width, height: drawn.height))
        }.jpegData(compressionQuality: 0.82)
    }

    // MARK: Hosting

    /// Host only. Omitted focus/guests keep their current values; retained guests keep their RSVPs.
    func editSession(_ id: String, title: String, startsAt: Date, gym: String, note: String,
                     focusItems: [TrainingFocus]? = nil, guestIDs: Set<String>? = nil) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let gym = gym.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !gym.isEmpty, let session = findSession(id), session.organizer == "me" else { return false }
        let focus = focusItems ?? session.focusItems
        guard TrainingFocusTree.isValid(focus) else { return false }
        let existing = Set(session.people.map(\.id).filter { $0 != session.organizer })
        let guests = (guestIDs ?? existing).subtracting([session.organizer])
        let added = guests.subtracting(existing).sorted()
        let removed = existing.subtracting(guests).sorted()
        guard added.allSatisfy({ id in friends.contains { $0.id == id } }) else { return false }
        if let runtime {
            guard await runtime.editSession(id, title: title, startsAt: startsAt, gym: gym, note: note,
                                            focusItems: focus, addedGuests: added, removedGuests: removed) else { return false }
            showToast("Session updated", .success)
            return true
        }
        guard !isLive else { return false }
        updateSession(id) { s in
            s.title = title
            s.gym = gym
            s.note = note.isEmpty ? nil : note
            s.focusItems = TrainingFocusTree.normalized(focus)
            s.people.removeAll { removed.contains($0.id) }
            added.forEach { s.set($0, startsAt > Date() ? .invited : .going) }
            s.startsAt = startsAt
            s.day = Self.sessionText(startsAt, "EEE")
            s.date = Int(Self.sessionText(startsAt, "d")) ?? s.date
            s.month = Self.sessionText(startsAt, "MMM")
            s.time = Self.sessionText(startsAt, "h:mm a")
        }
        showToast("Session updated", .success)
        return true
    }

    /// Host only: stops the saved repeat rule and cancels its future sessions.
    func stopRepeating(_ id: String) {
        guard let session = findSession(id), session.organizer == "me", let seriesID = session.seriesID else { return }
        if isLive {
            send("stop_recurring_session", ["series_id": seriesID], success: {
                self.showToast("Future repeats stopped", .success)
            })
            return
        }
        let removed = upcoming.filter { $0.seriesID == seriesID && startDate(of: $0) > Date() }.map(\.id)
        upcoming.removeAll { removed.contains($0.id) }
        removed.forEach { forgetGoal(forSession: $0) }
        showToast("Future repeats stopped", .success)
    }

    /// Permanently removes a completed session and all contributions, for everyone.
    func deleteCompletedSession(_ id: String) async -> Bool {
        guard let session = findSession(id), session.organizer == "me", isCompleted(session) else { return false }
        if isLive {
            guard let runtime, await runtime.perform("delete_completed_session", ["session_id": id]) else { return false }
        }
        let postIDs = Set(posts.filter { $0.sessionID == id }.map(\.id))
        posts.removeAll { $0.sessionID == id }
        completedSessions.removeAll { $0.id == id }
        upcoming.removeAll { $0.id == id }
        drafts.removeAll { $0.id == id }
        discoverableSessions.removeAll { $0.id == id }
        sharedSessionIDs.remove(id)
        notifications.removeAll { $0.session == id || $0.session.map(postIDs.contains) == true }
        if toComplete?.id == id { toComplete = nil }
        forgetGoal(forSession: id)
        showToast("Session deleted", .success)
        return true
    }

    /// Host only: calls one planned session off. Other repeats remain scheduled.
    func deleteSession(_ id: String, completion: @escaping (Bool) -> Void = { _ in }) {
        guard let session = findSession(id), session.organizer == "me", !isCompleted(session) else {
            completion(false)
            return
        }
        if isLive {
            guard let runtime else { completion(false); return }
            Task {
                let deleted = await runtime.perform("cancel_session", ["session_id": id])
                if deleted {
                    self.forgetGoal(forSession: id)
                    self.showToast("Session deleted")
                }
                completion(deleted)
            }
            return
        }
        upcoming.removeAll { $0.id == id }
        drafts.removeAll { $0.id == id }
        if toComplete?.id == id { toComplete = nil }
        forgetGoal(forSession: id)
        showToast("Session deleted")
        completion(true)
    }

    /// Where an edit starts: the exact start when known, else the ticket's day and time this year.
    func startDate(of session: Session) -> Date {
        if let startsAt = session.startsAt { return startsAt }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy MMM d h:mm a"
        let year = Calendar.current.component(.year, from: Date())
        return formatter.date(from: "\(year) \(session.month) \(session.date) \(session.time)") ?? Date()
    }

    private static func sessionText(_ date: Date, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    private func forgetGoal(forSession id: String) {
        guard sessionGoals[id] != nil else { return }
        sessionGoals[id] = nil
        persistGoals()
    }

    // MARK: Goals

    /// Adds a new goal (newest first) or updates an existing one. Returns false for a blank name.
    @discardableResult
    func saveGoal(_ goal: MatGoal) -> Bool {
        var goal = goal
        goal.title = goal.title.trimmingCharacters(in: .whitespacesAndNewlines)
        goal.notes = goal.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.title.isEmpty else { return false }
        if let i = goals.firstIndex(where: { $0.id == goal.id }) {
            goals[i] = goal
            showToast("Goal updated", .success)
        } else {
            goals.insert(goal, at: 0)
            showToast("Added to what you're working on", .success)
        }
        persistGoals()
        goalChanged(goal.id)
        return true
    }

    /// Saves a goal together with its parts as edited on screen. New photos are written
    /// privately to disk, photos taken out of a part lose their file, and parts with
    /// nothing in them are dropped. Returns false for a blank goal name.
    @discardableResult
    func saveGoal(_ goal: MatGoal, parts drafts: [GoalPartDraft]) -> Bool {
        var goal = goal
        guard !goal.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard !drafts.contains(where: \.isLoadingMedia) else {
            showToast("Wait for your photos and videos to finish adding")
            return false
        }
        // Build the complete replacement before touching existing files or persisted data.
        var written: [String] = []
        var committed = false
        defer { if !committed { written.forEach(Self.deleteGoalPhotoFile) } }
        var parts: [GoalPart] = []
        for draft in drafts {
            var part = GoalPart(id: draft.id,
                                title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines))
            for entry in draft.noteItems {
                var note = GoalNote(id: entry.id, text: entry.text.trimmingCharacters(in: .whitespacesAndNewlines))
                for link in entry.links {
                    guard let normalized = Self.normalizedLink(link) else {
                        showToast("One of your note links isn't valid")
                        return false
                    }
                    if !note.links.contains(normalized) { note.links.append(normalized) }
                }
                for photo in entry.photos {
                    if let stored = photo.stored { note.photos.append(stored) }
                    else if let data = photo.data, let saved = storeGoalPhoto(data, goalID: goal.id) {
                        note.photos.append(saved); written.append(saved)
                    } else { return false }
                }
                for video in entry.videos {
                    if let stored = video.stored { note.videos.append(stored) }
                    else if let source = video.file?.url, let saved = storeGoalVideo(source, goalID: goal.id) {
                        note.videos.append(saved); written.append(saved)
                    } else { return false }
                }
                if !note.isBlank { part.noteItems.append(note) }
            }
            if !part.isBlank { parts.append(part) }
        }
        goal.parts = parts
        let previousFiles = self.goal(goal.id)?.allMedia ?? []
        guard saveGoal(goal) else { return false }
        committed = true
        let kept = Set(goal.allMedia)
        previousFiles.filter { !kept.contains($0) }.forEach(Self.deleteGoalPhotoFile)
        return true
    }

    func deleteGoal(_ id: String) {
        // People it was shared with lose it too.
        let publishing = goalPublishes.removeValue(forKey: id)
        if let shared = sharedGoalIDs.removeValue(forKey: id) {
            goalRecipients[shared] = nil
            if isLive, let runtime {
                // A save still being published would bring the shared copy back: unshare after it.
                Task { _ = await publishing?.value; _ = await runtime.perform("unshare_goal", ["goal_id": shared]) }
            }
        }
        goal(id)?.allMedia.forEach(Self.deleteGoalPhotoFile)
        goals.removeAll { $0.id == id }
        sessionGoals = sessionGoals.filter { $0.value != id }
        persistGoals()
        showToast("Goal removed")
    }

    /// Attaches a goal to one of your sessions, or clears it with `nil`.
    func setGoal(_ goalID: String?, forSession sessionID: String) {
        if let goalID, goal(goalID) != nil {
            sessionGoals[sessionID] = goalID
        } else {
            sessionGoals[sessionID] = nil
        }
        persistGoals()
    }

    /// Adds goals brought over from an old-notebook export, newest import first.
    /// Goals already imported (same id) are skipped. Returns how many were added.
    @discardableResult
    func importGoals(_ imported: [MatGoal]) -> Int {
        let fresh = imported.filter { goal($0.id) == nil }
        goals.insert(contentsOf: fresh, at: 0)
        persistGoals()
        return fresh.count
    }

    /// "Plan a training for this": opens the plan form; the new session gets this goal.
    func planSession(forGoal id: String) {
        guard goal(id) != nil else { return }
        go(.create())
        pendingPlanGoal = id
    }

    /// Adds a reference link to a goal. Bare domains get https://. Returns false if it isn't a web link.
    @discardableResult
    func addLink(_ raw: String, toGoal id: String) -> Bool {
        guard let text = Self.normalizedLink(raw), let i = goals.firstIndex(where: { $0.id == id }) else {
            showToast("That doesn't look like a link")
            return false
        }
        if !goals[i].links.contains(text) { goals[i].links.append(text) }
        persistGoals()
        goalChanged(id)
        showToast("Link added", .success)
        return true
    }

    /// A web link with https:// added to bare domains, or nil when it isn't one.
    static func normalizedLink(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !text.contains("://") { text = "https://" + text }
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host?.isEmpty == false else { return nil }
        return text
    }

    /// Saves a reference photo for a goal, privately on this device. The image is
    /// re-encoded as JPEG (no location or camera metadata) and capped at 2048 px.
    @discardableResult
    func addPhoto(_ data: Data, toGoal id: String, announce: Bool = true) -> Bool {
        guard let i = goals.firstIndex(where: { $0.id == id }) else { return false }
        guard let relative = storeGoalPhoto(data, goalID: id) else { return false }
        goals[i].photos.append(relative)
        persistGoals()
        goalChanged(id)
        if announce { showToast("Photo added", .success) }
        return true
    }

    func removePhoto(_ photo: String, fromGoal id: String) {
        guard let i = goals.firstIndex(where: { $0.id == id }), goals[i].photos.contains(photo) else { return }
        goals[i].photos.removeAll { $0 == photo }
        Self.deleteGoalPhotoFile(photo)
        persistGoals()
        goalChanged(id)
        showToast("Photo removed")
    }

    // MARK: Sharing goals

    /// A saved goal that's already shared: send the new version so recipients see it.
    private func goalChanged(_ id: String) {
        guard sharedGoalIDs[id] != nil else { return }
        _ = publishLatest(id)
    }

    /// Publishes the goal as it is when the publish runs, after any earlier one finishes.
    private func publishLatest(_ goalID: String) -> Task<String?, Never>? {
        guard let runtime else { return nil }
        let previous = goalPublishes[goalID]
        let task = Task { @MainActor [weak self] () -> String? in
            _ = await previous?.value
            guard !Task.isCancelled, let self, let goal = self.goal(goalID) else { return nil }
            let shared = await runtime.publishGoal(goal)
            if let shared, self.goal(goalID) != nil { self.sharedGoalIDs[goalID] = shared }
            return shared
        }
        goalPublishes[goalID] = task
        return task
    }

    /// The shared copy's id. A goal that's already shared is republished on every save, so
    /// reuse it (after any save still on its way) instead of uploading everything again.
    private func sharedCopy(_ goalID: String) async -> String? {
        if let shared = sharedGoalIDs[goalID] {
            if let pending = goalPublishes[goalID] {
                if let id = await pending.value { return id }
                return await publishLatest(goalID)?.value
            }
            return shared
        }
        return await publishLatest(goalID)?.value
    }

    /// Shares one of your goals with training partners. Everything in it goes along:
    /// notes, parts, videos, photos and links. They get an invitation to accept or decline.
    @discardableResult
    func shareGoal(_ goalID: String, with people: [String]) async -> Bool {
        let people = people.filter { $0 != "me" }
        guard let goal = goal(goalID), !people.isEmpty else { return false }
        let names = people.count == 1 ? person(people[0]).firstName : "\(people.count) training partners"
        if let runtime {
            let preparing = MMToastData(message: goal.allMedia.isEmpty ? "Preparing note…" : "Uploading attachments…")
            toast = preparing
            guard let shared = await sharedCopy(goalID) else {
                if toast?.id == preparing.id { toast = nil }
                return false
            }
            let inviting = MMToastData(message: "Sharing with \(names)…")
            toast = inviting
            guard await runtime.perform("share_goal", ["goal_id": shared, "recipients": people]) else {
                if toast?.id == inviting.id { toast = nil }
                return false
            }
        } else {
            guard !isLive else { return false }
            sharedGoalIDs[goalID] = goalID
            var answers = goalRecipients[goalID] ?? [:]
            for person in people where answers[person] != "accepted" { answers[person] = "pending" }
            goalRecipients[goalID] = answers
        }
        showToast("Shared with \(names)", .success)
        return true
    }

    /// Copies a link to one of your goals for people who aren't training partners yet.
    @discardableResult
    func copyGoalLink(_ goalID: String) async -> Bool {
        guard goal(goalID) != nil else { return false }
        if let runtime {
            guard let shared = await sharedCopy(goalID), await runtime.copyGoalLink(shared) else { return false }
        } else {
            guard !isLive else { return false }
            sharedGoalIDs[goalID] = goalID
        }
        showToast("Goal link copied", .success)
        return true
    }

    /// Accepts a shared goal (it moves to Shared) or declines it. Declining one you
    /// already accepted removes it from Shared; the owner can share it again.
    @discardableResult
    func respondToSharedGoal(_ id: String, accept: Bool) async -> Bool {
        guard let shared = sharedGoal(id) else { return false }
        let wasAccepted = shared.status == .accepted
        if let runtime {
            guard await runtime.perform("respond_goal_share", ["goal_id": id, "accept": accept]) else { return false }
        } else {
            guard !isLive else { return false }
            if accept, let i = sharedGoals.firstIndex(where: { $0.id == id }) {
                sharedGoals[i].status = .accepted
            } else if !accept {
                sharedGoals.removeAll { $0.id == id }
            }
            for i in notifications.indices where notifications[i].kind == .goalShare && notifications[i].session == id {
                notifications[i].unread = false
            }
        }
        if accept {
            showToast("\(shared.title) is in Shared", .success)
        } else {
            showToast(wasAccepted ? "Removed from Shared" : "Declined. No hard feelings.")
        }
        return true
    }

    static let goalVideoSizeLimit = 50 * 1024 * 1024

    private func storeGoalVideo(_ source: URL, goalID id: String) -> String? {
        let ext = source.pathExtension.lowercased()
        guard ["mov", "mp4", "m4v"].contains(ext),
              let size = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size <= Self.goalVideoSizeLimit else {
            showToast("Choose a video under 50 MB")
            return nil
        }
        let folder = id.replacingOccurrences(of: "/", with: "-")
        let relative = "\(folder)/\(UUID().uuidString.lowercased()).\(ext)"
        let url = MatGoal.photoRoot.appendingPathComponent(relative)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: url)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            return relative
        } catch {
            try? FileManager.default.removeItem(at: url)
            showToast("That video couldn't be saved")
            return nil
        }
    }

    /// Writes a goal photo privately on this device (JPEG, no metadata, at most 2048 px)
    /// and returns its path relative to `MatGoal.photoRoot`, or nil with a toast.
    private func storeGoalPhoto(_ data: Data, goalID id: String) -> String? {
        guard let image = UIImage(data: data), let jpeg = Self.goalPhotoJPEG(image) else {
            showToast("That photo couldn't be read")
            return nil
        }
        let folder = id.replacingOccurrences(of: "/", with: "-")
        let relative = "\(folder)/\(UUID().uuidString.lowercased()).jpg"
        let url = MatGoal.photoRoot.appendingPathComponent(relative)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try jpeg.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            showToast("That photo couldn't be saved")
            return nil
        }
        return relative
    }

    /// Deletes a goal photo saved under `MatGoal.photoRoot` (sample asset names are left alone).
    private static func deleteGoalPhotoFile(_ photo: String) {
        let url = MatGoal.photoRoot.appendingPathComponent(photo).standardizedFileURL
        guard url.path.hasPrefix(MatGoal.photoRoot.standardizedFileURL.path + "/"),
              FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func goalPhotoJPEG(_ image: UIImage) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, 2048 / longest)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format)
            .image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.85)
    }

    private struct StoredGoals: Codable {
        var goals: [MatGoal]
        var sessionGoals: [String: String]
    }

    private static func goalsKey(_ account: String) -> String { "matmonkeys.goals.\(account)" }

    /// Installed app: loads the signed-in account's goals from this device.
    func loadGoals(account: String) {
        guard isLive, goalAccount != account else { return }
        goalAccount = account
        let stored = UserDefaults.standard.data(forKey: Self.goalsKey(account))
            .flatMap { try? JSONDecoder().decode(StoredGoals.self, from: $0) }
        goals = stored?.goals ?? []
        sessionGoals = stored?.sessionGoals ?? [:]
    }

    private func persistGoals() {
        guard isLive, let goalAccount else { return }
        if let data = try? JSONEncoder().encode(StoredGoals(goals: goals, sessionGoals: sessionGoals)) {
            UserDefaults.standard.set(data, forKey: Self.goalsKey(goalAccount))
        }
    }

    // MARK: Demo

    func reset() {
        if isLive { return }
        accountCreatedAt = nil
        monthReviewOpen = nil; monthReviewPreview = false
        resetPeopleLookup()
        resetSessionCreation()
        timers.forEach { $0.cancel() }
        timers = []
        completedSessions = []
        resetTrainingActions()
#if DEBUG || MAT_MIND_PROTOTYPE
        me = SeedData.me
        people = SeedData.people
        friends = SeedData.friends
        circle = SeedData.circle
        contactSuggestions = SeedData.contactSuggestions
        gymMates = []; gymMatesLoaded = nil; dismissedSuggestionIDs = nil
        following = Set(SeedData.friends.map(\.id))
        for id in SeedData.following { addFriend(id) }
        partnerLists = [:]
        listedPeople = [:]
        posts = SeedData.posts
        trainingInvitations = []
        upcoming = SeedData.upcoming + SeedData.calendarPlans
        quickLogs = SeedData.quickLogs
        completedSessions = SeedData.calendarCompleted
        sharedSessionIDs = []
        discoverableSessions = SeedData.openCrewSessions
        toComplete = SeedData.toComplete
        notifications = SeedData.notifications
        gyms = SeedData.gyms
        cameraRoll = SeedData.cameraRoll
        goals = SeedData.goals
        sessionGoals = SeedData.sessionGoals
        privateReflectionsAvailable = true
        quickLogHabitsAvailable = true
        matchedHabitOutcomes = [:]
        badHabitRemovalAvailable = true
        badHabits = []
        privateReflections = []
        sharedGoals = SeedData.sharedGoals
        sharedGoalIDs = [:]
        goalRecipients = [:]
        // The preview account predates monkeys, so reviewers see the invitation.
        monkeyPromptAnswered = false
#endif
        drafts = []
        path = []
        toast = nil
        highlight = nil
        fresh = nil
        editingMonkey = false
        monkeyPromptVisible = false
        extrasPromptVisible = false
        extrasPromptAnswered = true
        monkeyEditorStartsOnExtras = false
        widgetPromptVisible = false
        widgetPromptAnswered = true
        hasRhythmWidget = nil
        announcedThisLaunch = false
        phoneDiscoveryPromptVisible = false
        phoneDiscoveryPromptAnswered = true
        calendarStampPromptVisible = false
        calendarStampPromptAnswered = true
        profileActivityRequest = nil
        habitIntroductionVisible = false
        habitIntroductionAnswered = true
        badHabitStatsRequest = nil
        openMatBoard = OpenMatBoard(); openMatCity = nil; openMatCityGym = nil; savingOpenMat = false; openMatPreviewSeeded = false
    }

    /// Deep links from the web prototype's review panel (`index.html#…`).
    enum Preset: String, CaseIterable, Identifiable {
        case welcome, activity, training, create, complete, friends, qr, profile, notifications
        case people, person, monkeyExtras, widgetAnnouncement, calendarStampAnnouncement, habitIntroduction, onboardingRollCall
        case monthReview
        case empty, firstSession, awaitingPhoto, focusPlan, participantPhotos, invite, active, broken, scan, post
        var id: String { rawValue }
    }

    func run(_ preset: Preset) {
        if isLive { return }
#if DEBUG || MAT_MIND_PROTOTYPE
        if preset == .monthReview {
            loadMonthReviewMock()
            return
        }
#endif
        reset()
        isSignedIn = preset != .welcome
        switch preset {
        case .welcome: break
        case .activity: setTab(.activity)
        case .monthReview: setTab(.activity); monthReviewPreview = true
        case .training: setTab(.training)
        case .friends: setTab(.profile); go(.friends)
        case .profile: setTab(.profile)
        case .create: setTab(.training); go(.create())
        case .focusPlan: setTab(.training); go(.create(focus: TrainingFocusTree.example))
        case .participantPhotos:
            let session = Session(id: "participant-photos", title: "Night training", day: "Wed", date: 4, month: "Nov", time: "8:00 PM",
                                  gym: "Ralph Gracie Jiu-Jitsu", organizer: "sarah",
                                  people: [Attendee(id: "sarah", status: .going, attended: true), Attendee(id: "me", status: .going, attended: true)],
                                  focusItems: [TrainingFocus(title: "Guard passing")], startsAt: Date().addingTimeInterval(-3600), photos: ["roll-gi"])
            completedSessions.append(session)
            setTab(.training); go(.session(id: session.id))
        case .complete: setTab(.training); go(.complete(id: "c1"))
        case .qr: setTab(.profile); go(.qr())
        case .scan: setTab(.profile); go(.qr(scan: true))
        case .notifications: setTab(.activity); go(.notifications())
        case .post: setTab(.activity); go(.post(id: "p1"))
        case .people: setTab(.activity); go(.people)
        case .onboardingRollCall:
            // A new member who just tapped Complete my profile.
            setTab(.activity)
            noteAnnouncementShown()
            // Wait for the review panel to finish closing before presenting the sheet.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.6))
                onboardingRollCall = true
                beginOnboardingIntroductions()
            }
        case .person: setTab(.activity); go(.people); go(.person(id: "rafa"))
        case .monkeyExtras:
            // A member whose monkey predates extras: the new-gear sheet on Activity.
            monkeyPromptAnswered = true
            me.monkey = MMMonkeyLook(mood: .happy, fur: .midnight, haircut: .fringe)
            extrasPromptAnswered = false
            setTab(.activity)
        case .widgetAnnouncement:
            // A member who answered the monkey sheets and has no Your rhythm widget yet.
            monkeyPromptAnswered = true
            me.monkey = MMMonkeyLook(mood: .happy, fur: .midnight, haircut: .fringe)
            extrasPromptAnswered = true
            widgetPromptAnswered = false
            hasRhythmWidget = false
            setTab(.activity)
        case .habitIntroduction:
            habitIntroductionAnswered = false
            setTab(.activity)
        case .calendarStampAnnouncement:
            monkeyPromptAnswered = true
            me.monkey = MMMonkeyLook(mood: .happy, head: .earguards, eyes: .specs)
            calendarStampPromptAnswered = false
            setTab(.activity)
        case .empty:
            upcoming = []
            toComplete = nil
            notifications.removeAll { $0.kind == .invite || $0.kind == .joined }
            setTab(.training)
        case .firstSession:
            posts = []
            upcoming = []
            friends = []
            toComplete = nil
            notifications = []
            setTab(.activity)
        case .awaitingPhoto:
            posts = []
            toComplete = nil
            setTab(.activity)
        case .invite: setTab(.training); go(.session(id: "s2"))
        case .broken: setTab(.profile); go(.friends); go(.friend(id: "jamie"))
        case .active: setTab(.profile); go(.friends); go(.friend(id: "sarah"))
        }
    }
}


extension AppModel {
    var calendarSessions: [Session] {
        var seen = Set<String>()
        return (upcoming + completedSessions + drafts + (toComplete.map { [$0] } ?? []))
            .filter { seen.insert($0.id).inserted }
    }
    func dayLogs(_ date: Date) -> [QuickLog] {
        let day = TrainingCalendar.key(date)
        return quickLogs.filter { $0.loggedOn == day }
    }
    func isQuickLogDayTracked(_ date: Date) -> Bool {
        let day = TrainingCalendar.key(date)
        return quickLogs.contains { $0.loggedOn == day }
    }
    /// Confirmed sessions contribute to training history.
    var confirmedTrainingSessions: [Session] {
        calendarSessions.filter { $0.startsAt != nil && $0.people.contains { $0.id == "me" && $0.attended } }
    }
    func daySessions(_ date: Date) -> [Session] {
        confirmedTrainingSessions.filter { s in
            s.startsAt.map { TrainingCalendar.calendar.isDate($0, inSameDayAs: date) } == true
        }
    }
    func openPlans(_ date: Date) -> [Session] {
        calendarSessions.filter { s in
            s.startsAt.map { TrainingCalendar.calendar.isDate($0, inSameDayAs: date) } == true
                && (s.organizer == "me" || s.status(of: "me") == .going)
                && !s.people.contains { $0.id == "me" && $0.attended }
                && !isCompleted(s)
        }.sorted { startDate(of: $0) < startDate(of: $1) }
    }
    func entryCount(_ date: Date) -> Int { dayLogs(date).count + daySessions(date).count }
    /// Start-of-day dates of planned sessions you host or joined whose start has passed.
    /// The rhythm counts them as trained, like the static heatmap; live data comes from its 17-week query.
    func rhythmPlanDays(now: Date = Date()) -> Set<Date> {
        let calendar = TrainingCalendar.calendar
        let dates = isLive
            ? (rhythmSessionDates ?? [])
            : trainingSessions(past: true, relativeTo: now)
                .filter { $0.organizer == "me" || $0.status(of: "me") == .going }
                .map { startDate(of: $0) }
        return Set(dates.filter { $0 <= now }.map { calendar.startOfDay(for: $0) })
    }
    func quickLogRhythm(now: Date = Date()) -> ProfileRhythmHistory {
        let calendar = TrainingCalendar.calendar
        let confirmedDays = confirmedTrainingSessions.compactMap(\.startsAt).map { calendar.startOfDay(for: $0) }
        let sessionDays = rhythmPlanDays(now: now).union(confirmedDays)
        return ProfileRhythmHistory(dates: Array(sessionDays), now: now,
                                    calendar: calendar, loggedDays: Set(quickLogs.map(\.loggedOn)))
    }
    /// A quick log, a confirmed session or a started planned session each make a trained day.
    func isTrainedDay(_ date: Date, planDays: Set<Date>) -> Bool {
        entryCount(date) > 0 || planDays.contains(TrainingCalendar.calendar.startOfDay(for: date))
    }
    func trainedDays(_ week: [Date], planDays: Set<Date>) -> Int { week.filter { isTrainedDay($0, planDays: planDays) }.count }
    func trainedDays(_ week: [Date], now: Date = Date()) -> Int { trainedDays(week, planDays: rhythmPlanDays(now: now)) }
    /// Every past or current day logs straight away, planned or not. Older weeks open their entries once filled.
    func trainingTap(_ date: Date, now: Date = Date(), isActivity: Bool = false) -> TrainingTap {
        let future = TrainingCalendar.calendar.startOfDay(for: date) > TrainingCalendar.calendar.startOfDay(for: now)
        if future { return .disabled }
        return isActivity || entryCount(date) == 0 ? .quickLog : .entries
    }
    func canMarkTrainingDone(_ session: Session, now: Date = Date()) -> Bool {
        guard let current = findSession(session.id), let start = current.startsAt else { return false }
        return start <= now && !isCompleted(current) && !sharedSessionIDs.contains(current.id)
            && current.status(of: "me") == .going
            && !current.people.contains { $0.id == "me" && $0.attended }
    }

    func canUndoTrainingToast(_ id: UUID) -> Bool {
        quickTrainingLogEnabled && trainingUndoToastID == id && trainingUndo != nil
            && !savingTraining && !(trainingUndoSessionID.map { sharedSessionIDs.contains($0) } ?? false)
    }
    func trainingToast(_ text: String, sessionID: String? = nil, inline: Bool = false, quickLogID: String? = nil, undo: @escaping () async -> Bool) {
        trainingUndoQuickLogID = quickLogID
        let data = MMToastData(message: text, variant: .success, inline: inline)
        toast = data; trainingUndo = undo; trainingUndoToastID = data.id; trainingUndoSessionID = sessionID
        // Activity Undo has its own window, independent of other toast messages.
        guard !inline || quickLogID == nil else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, self.trainingUndoToastID == data.id else { return }
            if self.toast?.id == data.id { self.toast = nil }
            self.trainingUndo = nil; self.trainingUndoToastID = nil; self.trainingUndoSessionID = nil
        }
    }
    private func beginActivityTrainingUndoWindow() {
        let id = UUID()
        activityUndoWindowID = id
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.activityUndoWindowID == id else { return }
            self.dismissActivityTrainingUndo()
        }
    }

    private func dismissActivityTrainingUndo() {
        let logIDs = activityLogHistory
        activityUndoWindowID = nil
        activityLogHistory.removeAll()
        guard let logID = trainingUndoQuickLogID, logIDs.contains(logID) else { return }
        if toast?.id == trainingUndoToastID { toast = nil }
        trainingUndo = nil; trainingUndoToastID = nil; trainingUndoSessionID = nil
        trainingUndoQuickLogID = nil
    }

    /// Button actions apply quick-log Undo synchronously; only persistence is scheduled.
    @discardableResult
    func undoTrainingToastNow(_ id: UUID) -> Task<Void, Never>? {
        guard canUndoTrainingToast(id) else { return nil }
        guard let logID = trainingUndoQuickLogID else {
            return Task { await undoTrainingToast(id) }
        }
        return undoQuickLogNow(logID)
    }

    /// Each press removes one log immediately, so rapid Undo taps walk backwards
    /// through additions even while their saves/deletes are still in flight.
    @discardableResult
    func undoActivityTrainingNow() -> Task<Void, Never>? {
        guard canUndoActivityTraining, let id = activityUndoLogIDs.last else { return nil }
        return undoQuickLogNow(id)
    }

    private func restoreActivityUndo(message: String = "Training logged") {
        guard let id = activityUndoLogIDs.last else { return }
        trainingToast(message, inline: true, quickLogID: id) { [weak self] in
            await self?.deleteQuickLog(id) ?? false
        }
    }

    private func undoQuickLogNow(_ logID: String) -> Task<Void, Never> {
        if quickLogDayAvailable, let log = quickLogs.first(where: { $0.id == logID }),
           quickLogs.lazy.filter({ $0.loggedOn == log.loggedOn }).prefix(2).count == 1,
           let date = TrainingCalendar.dayFormatter(calendar: TrainingCalendar.calendar).date(from: log.loggedOn) {
            _ = toggleQueuedDay(date, undo: true)
            return dayWorkers[log.loggedOn] ?? Task {}
        }
        let generation = trainingGeneration
        let inline = activityUndoLogIDs.contains(logID) || toast?.inline == true
        let undoWindowID = activityUndoWindowID
        if trainingUndoQuickLogID == logID {
            if toast?.id == trainingUndoToastID { toast = nil }
            trainingUndo = nil; trainingUndoToastID = nil; trainingUndoSessionID = nil; trainingUndoQuickLogID = nil
        }
        let deletion = beginDeletingQuickLog(logID)
        restoreActivityUndo()
        return Task { [weak self] in
            let saved = await deletion.value
            guard let self, generation == self.trainingGeneration else { return }
            if !saved {
                guard !inline || (undoWindowID != nil && self.activityUndoWindowID == undoWindowID) else { return }
                if self.trainingUndo == nil || self.trainingUndoQuickLogID != nil {
                    if !self.activityUndoLogIDs.isEmpty {
                        self.restoreActivityUndo(message: "Couldn't undo. Try again.")
                    } else {
                        self.trainingToast("Couldn't undo. Try again.", inline: inline, quickLogID: logID) { [weak self] in
                            await self?.deleteQuickLog(logID) ?? false
                        }
                    }
                }
            }
        }
    }

    func undoTrainingToast(_ id: UUID) async {
        if trainingUndoQuickLogID != nil {
            await undoTrainingToastNow(id)?.value
            return
        }
        guard canUndoTrainingToast(id), let undo = trainingUndo else { return }
        guard !busy else { return }
        let generation = trainingGeneration
        savingTraining = true
        defer { if generation == trainingGeneration { savingTraining = false } }
        let saved = await undo()
        guard generation == trainingGeneration else { return }
        if saved {
            if toast?.id == id { toast = nil }
            if trainingUndoToastID == id { trainingUndo = nil; trainingUndoToastID = nil; trainingUndoSessionID = nil }
        } else if toast?.id == id {
            toast?.message = "Couldn't undo. Try again."
        }
    }
    // The device copy makes the sheet instant/offline; live accounts reconcile it with the
    // owner-private server snapshot and use it once to migrate pre-sync installs.
    private struct StoredQuickLogTechniques: Codable {
        var techniques: [QuickLogTechnique]
        var hitsByID: [String: [QuickLogHit]]
    }

    private static func quickLogKey(_ account: String) -> String { "matmonkeys.quickLogTechniques.\(account)" }
    private static func quickLogRecoveryKey(_ account: String) -> String { "matmonkeys.quickLogRecoveryMerge.v2.\(account)" }

    func loadQuickLogTechniques(account: String, defaults: UserDefaults = .standard) {
        guard quickLogAccount != account else { return }
        if quickLogAccount != nil {
            quickLogTechniqueSave?.cancel(); quickLogTechniqueSave = nil
            for task in quickLogHitSaves.values { task.cancel() }
            quickLogHitSaves = [:]
            quickLogMigration?.cancel(); quickLogMigration = nil
            quickLogNeedsMigration = false
            recoveryQuickLogTechniques = nil
            recoveryQuickLogHitsByID = [:]
            quickLogRecoveryPending = false
            activityLogHistory = []
            trainingUndoQuickLogID = nil
            trainingGeneration = UUID()
            localQuickLogs = [:]
            quickLogSaves = [:]
            savingTraining = false
            trainingUndo = nil; trainingUndoToastID = nil; trainingUndoSessionID = nil
            deletedQuickLogIDs = []; quickLogDeletes = [:]; removingQuickLogDays = []
        }
        for worker in dayWorkers.values { worker.cancel() }
        dayWorkers = [:]
        pendingDays = defaults.data(forKey: "quick-log-days." + account)
            .flatMap { try? JSONDecoder().decode([String: PendingQuickLogDay].self, from: $0) } ?? [:]
        quickLogAccount = account
        quickLogDefaults = defaults
        let stored = defaults.data(forKey: Self.quickLogKey(account))
            .flatMap { try? JSONDecoder().decode(StoredQuickLogTechniques.self, from: $0) }
        quickLogTechniques = stored?.techniques ?? QuickLogTechnique.defaults
        let savedHits = stored?.hitsByID ?? [:]
        quickLogHitsByID = [:]
        for id in savedHits.keys.sorted() {
            let canonical = QuickLog.canonicalID(id)
            // Prefer a canonical entry if an older cache contains both spellings.
            if id == canonical || quickLogHitsByID[canonical] == nil {
                quickLogHitsByID[canonical] = savedHits[id]
            }
        }
        // Every install gets one additive recovery attempt. A current server value can block
        // overwrites, but it must never prevent an untouched legacy log from filling its details.
        quickLogRecoveryPending = stored != nil && !defaults.bool(forKey: Self.quickLogRecoveryKey(account))
        recoveryQuickLogTechniques = quickLogRecoveryPending ? quickLogTechniques : nil
        recoveryQuickLogHitsByID = quickLogRecoveryPending ? quickLogHitsByID : [:]
        if quickLogHitsByID != savedHits { persistQuickLogTechniques() }
    }

    /// Merge a captured legacy cache before accepting the server snapshot. This also runs when a
    /// server settings row already exists, because another device may have created it first.
    func applyServerQuickLogTechniques(_ techniques: [QuickLogTechnique]?, detailsAvailable: Bool) {
        guard detailsAvailable, quickLogAccount != nil else { return }
        if quickLogRecoveryPending {
            quickLogNeedsMigration = techniques == nil
            migrateLocalQuickLogDetails()
            return
        }
        if let techniques {
            guard quickLogTechniqueSave == nil, quickLogMigration == nil else { return }
            quickLogNeedsMigration = false
            quickLogTechniques = techniques
            persistQuickLogTechniques()
        } else {
            quickLogNeedsMigration = true
            migrateLocalQuickLogDetails()
        }
    }

    private func persistQuickLogTechniques() {
        guard let quickLogAccount,
              let data = try? JSONEncoder().encode(StoredQuickLogTechniques(techniques: quickLogTechniques, hitsByID: quickLogHitsByID)) else { return }
        quickLogDefaults.set(data, forKey: Self.quickLogKey(quickLogAccount))
    }

    private func techniquePayload(_ techniques: [QuickLogTechnique]) -> [[String: Any]] {
        techniques.map { ["id": $0.id, "name": $0.name] }
    }

    private func hitPayload(_ hits: [QuickLogHit]) -> [[String: Any]] {
        hits.map { ["id": $0.id, "name": $0.name, "count": $0.count] }
    }

    private func createPayload(_ log: QuickLog, hits: [QuickLogHit], includeTechniques: Bool = true) -> [String: Any] {
        var payload: [String: Any] = ["id": log.id, "logged_on": log.loggedOn, "timezone": log.timezone,
                                      "hits": hitPayload(hits)]
        if includeTechniques { payload["techniques"] = techniquePayload(quickLogTechniques) }
        return payload
    }

    private func migrateLocalQuickLogDetails() {
        guard (quickLogNeedsMigration || quickLogRecoveryPending), quickLogMigration == nil, isLive,
              let runtime, let account = quickLogAccount else { return }
        let generation = trainingGeneration
        let recovering = quickLogRecoveryPending
        let techniques = recovering ? recoveryQuickLogTechniques ?? quickLogTechniques : quickLogTechniques
        let hitsByID = recovering ? recoveryQuickLogHitsByID : quickLogHitsByID
        let logIDs = Set(quickLogs.map(\.id))
        let logs: [[String: Any]] = hitsByID.keys.sorted().compactMap { id in
            guard logIDs.contains(id), let hits = hitsByID[id] else { return nil }
            return ["id": id, "hits": hitPayload(hits)]
        }
        quickLogMigration = Task { [weak self] in
            let saved = await runtime.perform("migrate_quick_log_details",
                                              ["techniques": self?.techniquePayload(techniques) ?? [], "logs": logs])
            guard let self, generation == self.trainingGeneration, account == self.quickLogAccount else { return false }
            self.quickLogMigration = nil
            if saved {
                self.quickLogNeedsMigration = false
                if recovering {
                    self.quickLogDefaults.set(true, forKey: Self.quickLogRecoveryKey(account))
                    self.quickLogRecoveryPending = false
                    self.recoveryQuickLogTechniques = nil
                    self.recoveryQuickLogHitsByID = [:]
                }
            }
            else { self.persistQuickLogTechniques() }
            return saved
        }
    }

    private func scheduleTechniqueSave() {
        guard quickLogTechniqueSave == nil, isLive, let runtime else { return }
        if quickLogNeedsMigration || quickLogRecoveryPending { migrateLocalQuickLogDetails() }
        let migration = quickLogMigration
        let generation = trainingGeneration
        quickLogTechniqueSave = Task { [weak self] in
            guard let self else { return }
            if await migration?.value == false || self.quickLogNeedsMigration || self.quickLogRecoveryPending {
                self.quickLogTechniqueSave = nil
                return
            }
            while generation == self.trainingGeneration {
                let desired = self.quickLogTechniques
                guard await runtime.perform("save_quick_log_techniques", ["techniques": self.techniquePayload(desired)]) else {
                    self.quickLogTechniqueSave = nil
                    return
                }
                guard generation == self.trainingGeneration else { return }
                if self.quickLogTechniques == desired {
                    self.quickLogTechniqueSave = nil
                    return
                }
            }
        }
    }

    private func scheduleHitSave(_ logID: String) {
        guard quickLogHitSaves[logID] == nil, isLive, let runtime else { return }
        if quickLogNeedsMigration || quickLogRecoveryPending { migrateLocalQuickLogDetails() }
        let migration = quickLogMigration
        let generation = trainingGeneration
        quickLogHitSaves[logID] = Task { [weak self] in
            guard let self else { return }
            _ = await migration?.value
            if await self.quickLogSaves[logID]?.value == false {
                self.quickLogHitSaves[logID] = nil
                return
            }
            while generation == self.trainingGeneration, self.quickLogs.contains(where: { $0.id == logID }) {
                let desired = self.quickLogHitsByID[logID] ?? []
                guard await runtime.perform("save_quick_log_hits", ["id": logID, "hits": self.hitPayload(desired)]) else {
                    self.quickLogHitSaves[logID] = nil
                    return
                }
                guard generation == self.trainingGeneration else { return }
                if (self.quickLogHitsByID[logID] ?? []) == desired {
                    self.quickLogHitSaves[logID] = nil
                    return
                }
            }
            self.quickLogHitSaves[logID] = nil
        }
    }

    @discardableResult func addQuickLogTechnique(_ name: String) -> QuickLogTechnique? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !quickLogTechniques.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return nil }
        let technique = QuickLogTechnique(name: trimmed)
        quickLogTechniques.append(technique)
        persistQuickLogTechniques()
        scheduleTechniqueSave()
        return technique
    }

    func removeQuickLogTechnique(_ id: String) {
        quickLogTechniques.removeAll { $0.id == id }
        persistQuickLogTechniques()
        scheduleTechniqueSave()
    }

    func restoreQuickLogTechnique(_ technique: QuickLogTechnique, at index: Int) {
        guard !quickLogTechniques.contains(where: { $0.id == technique.id || $0.name.caseInsensitiveCompare(technique.name) == .orderedSame }) else { return }
        quickLogTechniques.insert(technique, at: min(max(0, index), quickLogTechniques.count))
        persistQuickLogTechniques()
        scheduleTechniqueSave()
    }

    /// Each sheet begins with fresh counts; only positive reps enter the saved log.
    func quickLogHits(counts: [String: Int]) -> [QuickLogHit] {
        quickLogTechniques.compactMap { technique in
            guard let count = counts[technique.id], count > 0 else { return nil }
            return QuickLogHit(id: technique.id, name: technique.name, count: count)
        }
    }

    @discardableResult func addQuickLog(_ date: Date, counts: [String: Int]? = nil, attemptID: String? = nil) async -> Bool {
        await createQuickLog(date, counts: counts, attemptID: attemptID) != nil
    }
    /// One tap logs the day. `inline` keeps "Training logged · Undo" on Activity's week card.
    @discardableResult func createQuickLog(_ date: Date, counts: [String: Int]? = nil, inline: Bool = false, attemptID: String? = nil) async -> QuickLog? {
        guard quickTrainingLogEnabled, !busy, !isLive || runtime != nil, trainingTap(date) != .disabled else { return nil }
        let hits = counts.map { quickLogHits(counts: $0) } ?? []
        guard counts == nil || !hits.isEmpty else { return nil }
        let generation = trainingGeneration
        savingTraining = true
        defer { if generation == trainingGeneration { savingTraining = false } }
        let log = QuickLog(id: attemptID ?? UUID().uuidString.lowercased(), loggedOn: TrainingCalendar.key(date), loggedAt: Date(), timezone: TimeZone.current.identifier, hits: hits)
        if let runtime {
            if quickLogNeedsMigration || quickLogRecoveryPending { migrateLocalQuickLogDetails() }
            _ = await quickLogMigration?.value
            let saved = await runtime.perform("create_quick_log",
                                              createPayload(log, hits: hits, includeTechniques: !quickLogNeedsMigration))
            guard generation == trainingGeneration else { return nil }
            guard saved else { showToast("Couldn't save training. Try again.", .danger, inline: inline); return nil }
            // The live save skips its full reload, so show the log until the next snapshot includes it.
            localQuickLogs[log.id] = log
            if !quickLogs.contains(where: { $0.id == log.id }) { quickLogs.append(log) }
        } else { quickLogs.append(log) }
        if !hits.isEmpty {
            quickLogHitsByID[log.id] = hits
            persistQuickLogTechniques()
        }
        if inline {
            activityLogHistory.append(log.id)
            beginActivityTrainingUndoWindow()
        }
        trainingToast("Training logged", inline: inline, quickLogID: log.id) { [weak self] in await self?.deleteQuickLog(log.id) ?? false }
        return log
    }
    /// Activity's one-tap log. The day, Undo and the follow-up appear in the same frame as the tap;
    /// the live save runs behind them without locking the app, so rapid taps each add a log.
    /// The client-made ID is the save's idempotency key. A failed save takes the log back off the card.
    @discardableResult func logTrainingNow(_ date: Date) -> QuickLog? {
        guard quickTrainingLogEnabled, !isLive || runtime != nil, trainingTap(date) != .disabled else { return nil }
        let log = QuickLog(id: UUID().uuidString.lowercased(), loggedOn: TrainingCalendar.key(date), loggedAt: Date(), timezone: TimeZone.current.identifier)
        quickLogs.append(log)
        if let runtime {
            localQuickLogs[log.id] = log
            let generation = trainingGeneration
            quickLogSaves[log.id] = Task { [weak self] in
                guard let self else { return false }
                if self.quickLogNeedsMigration || self.quickLogRecoveryPending { self.migrateLocalQuickLogDetails() }
                _ = await self.quickLogMigration?.value
                let saved = await runtime.perform("create_quick_log",
                                                  self.createPayload(log, hits: [], includeTechniques: !self.quickLogNeedsMigration))
                guard generation == self.trainingGeneration else { return false }
                self.quickLogSaves[log.id] = nil
                if !saved { self.rollBackQuickLog(log.id) }
                return saved
            }
        }
        activityLogHistory.append(log.id)
        beginActivityTrainingUndoWindow()
        restoreActivityUndo()
        return log
    }
    private func rollBackQuickLog(_ id: String) {
        quickLogHitSaves[id]?.cancel(); quickLogHitSaves[id] = nil
        activityLogHistory.removeAll { $0 == id }
        localQuickLogs[id] = nil
        quickLogs.removeAll { $0.id == id }
        if quickLogHitsByID.removeValue(forKey: id) != nil { persistQuickLogTechniques() }
        if trainingUndoQuickLogID == id {
            trainingUndo = nil; trainingUndoToastID = nil; trainingUndoSessionID = nil; trainingUndoQuickLogID = nil
            restoreActivityUndo()
        }
        if !deletedQuickLogIDs.contains(id) { showToast("Couldn't save training. Try again.", .danger, inline: true) }
    }
    /// Live snapshots replace the list; logs saved here that the server hasn't returned yet stay.
    func applyServerQuickLogs(_ logs: [QuickLog], serverDetailsAuthoritative: Bool = false) {
        let serverIDs = Set(logs.map(\.id))
        localQuickLogs = localQuickLogs.filter { !serverIDs.contains($0.key) }
        // IDs are unique and never reused. Keep tombstones for this account's lifetime
        // so even a read started before the delete cannot bring an undone log back.
        quickLogs = (logs + localQuickLogs.values.sorted { $0.loggedAt == $1.loggedAt ? $0.id < $1.id : $0.loggedAt < $1.loggedAt })
            .filter { !deletedQuickLogIDs.contains($0.id) }
        for (day, pending) in pendingDays {
            projectDay(day, rows: pending.latest.row.map { [$0] } ?? [], removed: pending.latest.removed)
            if quickLogDayAvailable { startDayWorker(day) }
        }
        if serverDetailsAuthoritative {
            for log in logs where quickLogHitSaves[log.id] == nil && !deletedQuickLogIDs.contains(log.id) {
                quickLogHitsByID[log.id] = log.hits.isEmpty ? nil : log.hits
            }
            let liveIDs = Set(quickLogs.map(\.id))
            let pendingRemoval = Set(pendingDays.values.flatMap { $0.confirmed.map(\.id) })
            for id in Array(quickLogHitsByID.keys) where !liveIDs.contains(id) && !pendingRemoval.contains(id) && quickLogHitSaves[id] == nil {
                quickLogHitsByID[id] = nil
            }
            persistQuickLogTechniques()
        }
    }
    /// Techniques counted after a one-tap log. The local update is instant; live accounts
    /// serialize the same private details to the server.
    /// Hits for techniques no longer in the list keep their saved snapshot.
    func setQuickLogHits(_ logID: String, counts: [String: Int]) {
        guard quickTrainingLogEnabled, quickLogs.contains(where: { $0.id == logID }) else { return }
        let listed = Set(quickLogTechniques.map(\.id))
        let kept = (quickLogHitsByID[logID] ?? []).filter { !listed.contains($0.id) }
        let hits = quickLogHits(counts: counts) + kept
        quickLogHitsByID[logID] = hits.isEmpty ? nil : hits
        persistQuickLogTechniques()
        scheduleHitSave(logID)
    }
    @discardableResult func deleteQuickLog(_ id: String) async -> Bool {
        await beginDeletingQuickLog(id).value
    }

    private func beginDeletingQuickLog(_ id: String) -> Task<Bool, Never> {
        guard quickTrainingLogEnabled, !isLive || runtime != nil else { return Task { false } }
        if let pending = quickLogDeletes[id] { return pending }
        if deletedQuickLogIDs.contains(id) { return Task { true } }
        let generation = trainingGeneration
        let index = quickLogs.firstIndex { $0.id == id }
        let log = index.map { quickLogs[$0] }
        let hits = quickLogHitsByID[id]
        let creation = quickLogSaves[id]
        let detailSave = quickLogHitSaves[id]
        detailSave?.cancel(); quickLogHitSaves[id] = nil
        deletedQuickLogIDs.insert(id)
        localQuickLogs[id] = nil
        quickLogs.removeAll { $0.id == id }
        // Hiding the log also removes its visible counts. Keep the private rep data
        // until confirmation so a failed delete or app restart cannot lose it.
        guard let runtime else {
            quickLogHitsByID.removeValue(forKey: id)
            persistQuickLogTechniques()
            return Task { true }
        }
        let task = Task { [weak self] in
            // Only the network delete waits; the log has already left the screen. Let an
            // already-started detail request settle first so it cannot finish after the delete.
            let created = await creation?.value ?? true
            await detailSave?.value
            guard let self, generation == self.trainingGeneration else { return false }
            defer { if generation == self.trainingGeneration { self.quickLogDeletes[id] = nil } }
            if !created { return true } // There is no server log left to delete.
            let saved = await runtime.perform("delete_quick_log", ["id": id])
            guard generation == self.trainingGeneration else { return false }
            if saved {
                self.quickLogHitsByID.removeValue(forKey: id)
                self.persistQuickLogTechniques()
            } else {
                self.deletedQuickLogIDs.remove(id)
                if let log {
                    self.localQuickLogs[id] = log
                    if !self.quickLogs.contains(where: { $0.id == id }) {
                        self.quickLogs.insert(log, at: min(index ?? self.quickLogs.count, self.quickLogs.count))
                    }
                }
                self.quickLogHitsByID[id] = hits
                self.persistQuickLogTechniques()
                if hits != nil { self.scheduleHitSave(id) }
            }
            return saved
        }
        quickLogDeletes[id] = task
        return task
    }
    @discardableResult func removeOwnTrainingAttendance(_ session: Session) async -> Bool {
        guard !busy, let current = findSession(session.id),
              current.people.contains(where: { $0.id == "me" && $0.attended }) else { return false }
        if let runtime {
            return await runtime.perform("correct_attendance", ["session_id": session.id, "user_id": "me", "attended": false])
        }
        guard !isLive else { return false }
        updateSession(session.id) { session in
            session.photoContributions = session.sessionPhotos.filter { $0.author != "me" }
            for i in session.people.indices where session.people[i].id == "me" { session.people[i].attended = false }
        }
        showToast("Attendance removed")
        return true
    }
    func canRemoveQuickLog(on date: Date) -> Bool {
        quickTrainingLogEnabled && trainingTap(date) != .disabled
            && !removingQuickLogDays.contains(TrainingCalendar.key(date)) && isQuickLogDayTracked(date)
    }
    func isUntrackingQuickLogDay(_ date: Date) -> Bool {
        removingQuickLogDays.contains(TrainingCalendar.key(date))
    }

    /// Quick Log tracks days, so a second tap clears every private log on that date,
    /// including duplicates from older versions. Plans and attendance stay untouched.
    /// Hide all logs synchronously; only their persistence waits for pending creates.
    @discardableResult func untrackQuickLogDayNow(_ date: Date) -> Task<Bool, Never>? {
        guard !busy, !isLive || runtime != nil, canRemoveQuickLog(on: date) else { return nil }
        let generation = trainingGeneration
        let day = TrainingCalendar.key(date)
        removingQuickLogDays.insert(day)
        let deletions = dayLogs(date).map { beginDeletingQuickLog($0.id) }
        if let id = trainingUndoQuickLogID, !quickLogs.contains(where: { $0.id == id }) {
            trainingUndo = nil; trainingUndoToastID = nil; trainingUndoSessionID = nil; trainingUndoQuickLogID = nil
            restoreActivityUndo()
        }
        return Task { [weak self] in
            var saved = true
            for deletion in deletions {
                let removed = await deletion.value
                saved = removed && saved
            }
            guard let self, generation == self.trainingGeneration else { return false }
            self.removingQuickLogDays.remove(day)
            if saved {
                self.showToast("Day untracked", inline: true)
            } else {
                self.restoreActivityUndo()
                self.showToast("Couldn't untrack the day. Try again.", .danger, inline: true)
            }
            return saved
        }
    }
    /// The strip removes one private log, never a planned session or confirmed attendance.
    @discardableResult func removeLatestQuickLog(on date: Date, inline: Bool = false) async -> Bool {
        guard !busy, !isLive || runtime != nil, canRemoveQuickLog(on: date),
              let log = dayLogs(date).max(by: {
                  $0.loggedAt == $1.loggedAt ? $0.id < $1.id : $0.loggedAt < $1.loggedAt
              }) else { return false }
        let generation = trainingGeneration
        let day = TrainingCalendar.key(date)
        removingQuickLogDays.insert(day)
        defer { if generation == trainingGeneration { removingQuickLogDays.remove(day) } }
        let saved = await deleteQuickLog(log.id)
        guard generation == trainingGeneration else { return false }
        guard saved else { showToast("Couldn't remove the quick log. Try again.", .danger, inline: inline); return false }
        trainingUndo = nil; trainingUndoToastID = nil; trainingUndoSessionID = nil
        showToast("Quick log removed", inline: inline)
        return true
    }
    @discardableResult func markTrainingDone(_ session: Session) async -> Bool {
        guard quickTrainingLogEnabled, !busy, !isLive || runtime != nil, canMarkTrainingDone(session),
              let current = findSession(session.id) else { return false }
        let generation = trainingGeneration
        savingTraining = true
        defer { if generation == trainingGeneration { savingTraining = false } }
        let actionID = UUID().uuidString
        var done = current
        let changed = current.people.filter { $0.status == .going && !$0.attended && (current.organizer == "me" || $0.id == "me") }.map(\.id)
        for i in done.people.indices where changed.contains(done.people[i].id) { done.people[i].attended = true }
        if let runtime {
            let saved = await runtime.perform("mark_training_done", ["session_id": current.id, "action_id": actionID, "timezone": TimeZone.current.identifier])
            guard generation == trainingGeneration else { return false }
            guard saved else { showToast("Couldn't mark training done. Try again.", .danger); return false }
        } else if current.organizer == "me" {
            completedSessions.removeAll { $0.id == current.id }; completedSessions.append(done)
            upcoming.removeAll { $0.id == current.id }
            if toComplete?.id == current.id { toComplete = nil }
        } else if let i = upcoming.firstIndex(where: { $0.id == current.id }) { upcoming[i] = done }
        let others = current.going.filter { $0 != "me" }.map { person($0).firstName }.joined(separator: " and ")
        let message = "Marked done for you" + (current.organizer == "me" && !others.isEmpty ? " and " + others : "")
        let applied = done
        trainingToast(message, sessionID: current.id) { [weak self] in
            guard let self, !self.sharedSessionIDs.contains(current.id) else { return false }
            if let runtime = self.runtime {
                return await runtime.perform("undo_training_done", ["action_id": actionID])
            }
            guard !self.isLive, self.findSession(current.id) == applied else { return false }
            self.completedSessions.removeAll { $0.id == current.id }
            self.upcoming.removeAll { $0.id == current.id }; self.upcoming.append(current)
            return true
        }
        return true
    }
}

extension AppModel {
    func trainingRhythm(now: Date = Date(), calendar: Calendar = .current) -> ProfileRhythmHistory {
        if isLive, let rhythmSessionDates {
            return ProfileRhythmHistory(dates: rhythmSessionDates, now: now, calendar: calendar)
        }
        let dates = trainingSessions(past: true, relativeTo: now)
            .filter { $0.organizer == "me" || $0.status(of: "me") == .going }
            .map { startDate(of: $0) }
        // Preview posts have no backing server session rows. Live history never depends on feed pagination.
        let previewDates = isLive ? [] : ProfileHistory(posts: posts.filter { $0.organizer == "me" || $0.participants.contains("me") }, now: now).items.map(\.day)
        return ProfileRhythmHistory(dates: dates + previewDates, now: now, calendar: calendar)
    }
}

/// One person on Activity's "Train with people you know" card, with the single reason they're there.
struct FollowSuggestion: Identifiable, Hashable {
    enum Reason: Hashable {
        /// Private matching found them in your contacts.
        case contact
        /// They train with these training partners of yours.
        case partners([String])
        /// They list the same home gym.
        case gym(String)
    }

    let person: Person
    let reason: Reason
    var id: String { person.id }
}

/// Device-only copy of a contact match, so Activity can still suggest it after a relaunch.
private struct StoredSuggestion: Codable {
    var id, name, username, belt, gym: String
    var stripes: Int
    var monkey: String?
    var extras: String?

    init(_ p: Person) {
        id = p.id; name = p.name; username = p.username; belt = p.belt.rawValue; gym = p.gym
        stripes = p.stripes; monkey = p.monkey?.code; extras = p.monkey?.extrasCode
    }

    var person: Person {
        Person(id: id, name: name, belt: BeltRank(rawValue: belt) ?? .white, stripes: stripes, gym: gym, hue: .mint,
               username: username, monkey: monkey.flatMap { MMMonkeyLook(code: $0, extras: extras ?? "") })
    }
}

extension AppModel {
    /// The card shows up to this many people, then See all.
    static let followSuggestionLimit = 8
    /// Gym mates refresh at most this often while the gym stays the same.
    static let gymMatesRefresh: TimeInterval = 10 * 60

    private static func dismissedSuggestionsKey(_ account: String) -> String { "matmonkeys.followSuggestions.dismissed.\(account)" }
    private static func contactSuggestionsKey(_ account: String) -> String { "matmonkeys.followSuggestions.contacts.\(account)" }
    private static func contactSuggestionSyncKey(_ account: String) -> String { "matmonkeys.followSuggestions.contactsSynced.\(account)" }
    static let contactSuggestionRefresh: TimeInterval = 24 * 60 * 60

    /// Keeps Activity's contact suggestions current without a separate matching screen.
    /// The onboarding completion may ask for Contacts access once; ordinary home refreshes
    /// only run when access already exists and are capped to once per day.
    func syncContactSuggestions(requestAccess: Bool = false, now: Date = Date(), defaults: UserDefaults = .standard) async {
        guard isLive, isSignedIn, runtime != nil, !onboardingRollCall,
              !contactSuggestionSyncing, let account = quickLogAccount else { return }
        guard requestAccess || ContactBook.isAuthorized else { return }
        if let last = defaults.object(forKey: Self.contactSuggestionSyncKey(account)) as? Date,
           now.timeIntervalSince(last) < Self.contactSuggestionRefresh { return }
        contactSuggestionSyncing = true
        defer { contactSuggestionSyncing = false }
        do {
            _ = try await runRollCall()
            defaults.set(now, forKey: Self.contactSuggestionSyncKey(account))
        } catch {
            // Denied access and transient failures leave existing suggestions in place. A later
            // app activation can retry after the member changes Contacts access in Settings.
        }
    }

    /// Everyone you could follow from Activity, one reason each, strongest first: people in
    /// your contacts, then people who train with your partners (most shared partners first),
    /// then people at your gym. `keeping` holds people you just followed from the card, so
    /// their tile can say Following before it leaves.
    func followSuggestions(keeping: Set<String> = []) -> [FollowSuggestion] {
        var seen: Set<String> = ["me"]
        func open(_ id: String) -> Bool {
            (keeping.contains(id) || (!isFollowing(id) && friendship(id) == nil)) && seen.insert(id).inserted
        }
        var list: [FollowSuggestion] = []
        for p in contactSuggestions.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) where open(p.id) {
            list.append(FollowSuggestion(person: people[p.id] ?? p, reason: .contact))
        }
        let partners = circle.filter { !$0.mutual.isEmpty && people[$0.id] != nil }
            .sorted { $0.mutual.count != $1.mutual.count ? $0.mutual.count > $1.mutual.count : person($0.id).name < person($1.id).name }
        for c in partners where open(c.id) {
            list.append(FollowSuggestion(person: person(c.id), reason: .partners(c.mutual)))
        }
        let home = me.gym.trimmingCharacters(in: .whitespacesAndNewlines)
        for p in gymMates where !home.isEmpty && open(p.id) {
            list.append(FollowSuggestion(person: p, reason: .gym(home)))
        }
        return list
    }

    /// The card appears whenever someone qualifies, unless you dismissed it and nobody new has
    /// qualified since.
    func showsFollowSuggestions(keeping: Set<String> = []) -> Bool {
        let ids = Set(followSuggestions(keeping: keeping).map(\.id))
        guard !ids.isEmpty else { return false }
        guard let dismissedSuggestionIDs else { return true }
        return !ids.isSubset(of: dismissedSuggestionIDs)
    }

    /// Hides the card. Returns what Undo puts back.
    @discardableResult
    func dismissFollowSuggestions() -> Set<String>? {
        let previous = dismissedSuggestionIDs
        dismissedSuggestionIDs = (previous ?? []).union(followSuggestions().map(\.id))
        saveDismissedSuggestions()
        return previous
    }

    func undoDismissFollowSuggestions(_ previous: Set<String>?) {
        dismissedSuggestionIDs = previous
        saveDismissedSuggestions()
    }

    /// Loads people at your gym. Live, it asks the server at most every 10 minutes unless your
    /// gym changed; the preview uses sample teammates.
    func loadFollowSuggestions(now: Date = Date()) async {
        let gym = me.gym.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !gym.isEmpty else { gymMates = []; gymMatesLoaded = nil; return }
        if let loaded = gymMatesLoaded, loaded.gym == gym, now.timeIntervalSince(loaded.at) < Self.gymMatesRefresh { return }
        if let runtime {
            guard let found = await runtime.gymMates() else { return }
            // The gym changed while loading: the next pass asks again.
            guard me.gym.trimmingCharacters(in: .whitespacesAndNewlines) == gym else { return }
            setGymMates(found, gym: gym, at: now)
        } else {
            guard !isLive else { return }
#if DEBUG || MAT_MIND_PROTOTYPE
            setGymMates(SeedData.gymMates(for: gym), gym: gym, at: now)
#endif
        }
    }

    private func setGymMates(_ found: [Person], gym: String, at now: Date) {
        let mates = found.filter { $0.id != "me" && !$0.username.isEmpty }
        // Follow uses their username, exactly like a username search or contact match.
        for p in mates where usernamePeople[p.id] == nil { usernamePeople[p.id] = p }
        gymMates = mates
        gymMatesLoaded = (gym, now)
    }

    func loadFollowSuggestionState(account: String, defaults: UserDefaults = .standard) {
        dismissedSuggestionIDs = (defaults.array(forKey: Self.dismissedSuggestionsKey(account)) as? [String]).map(Set.init)
        let stored = defaults.data(forKey: Self.contactSuggestionsKey(account))
            .flatMap { try? JSONDecoder().decode([StoredSuggestion].self, from: $0) } ?? []
        contactSuggestions = stored.map(\.person)
        for p in contactSuggestions where usernamePeople[p.id] == nil { usernamePeople[p.id] = p }
    }

    private func saveDismissedSuggestions() {
        guard isLive, let account = monkeyAccount else { return }
        if let dismissedSuggestionIDs {
            UserDefaults.standard.set(dismissedSuggestionIDs.sorted(), forKey: Self.dismissedSuggestionsKey(account))
        } else {
            UserDefaults.standard.removeObject(forKey: Self.dismissedSuggestionsKey(account))
        }
    }

    private func saveContactSuggestions() {
        guard isLive, let account = monkeyAccount,
              let data = try? JSONEncoder().encode(contactSuggestions.map(StoredSuggestion.init)) else { return }
        UserDefaults.standard.set(data, forKey: Self.contactSuggestionsKey(account))
    }
}


let quickLogPerformance = OSLog(subsystem: "com.tienmai.matmonkey", category: "QuickLog")

struct QuickLogDayWrite: Codable {
    let key: UUID
    let day: String
    let timezone: String
    let row: QuickLog?
    var removed: Set<String>
    var onlyRemoved: Bool? = nil
    var tappedAt: Date? = Date()
}

private struct PendingQuickLogDay: Codable {
    var confirmed: [QuickLog]
    var first: QuickLogDayWrite
    var latest: QuickLogDayWrite
}

enum QuickLogDaySave {
    case accepted(QuickLog?, Set<String>)
    case retry
    case rejected
}

@MainActor protocol QuickLogDayRuntime: AnyObject {
    func saveQuickLogDay(_ write: QuickLogDayWrite, owner: String) async -> QuickLogDaySave
}

extension AppModel {
    private func persistDayQueue() {
        guard let account = quickLogAccount else { return }
        quickLogDefaults.set(try? JSONEncoder().encode(pendingDays), forKey: "quick-log-days." + account)
    }

    private func projectDay(_ day: String, rows: [QuickLog], removed: Set<String>) {
        let visible = Set(rows.map(\.id))
        let hidden = removed.union(quickLogs.filter { $0.loggedOn == day }.map(\.id)).subtracting(visible)
        deletedQuickLogIDs.formUnion(hidden)
        for id in hidden { localQuickLogs[id] = nil }
        for log in rows {
            deletedQuickLogIDs.remove(log.id)
            localQuickLogs[log.id] = log
            if !log.hits.isEmpty { quickLogHitsByID[log.id] = log.hits }
        }
        quickLogs = quickLogs.filter { $0.loggedOn != day } + rows
    }

    func toggleQueuedDay(_ date: Date, undo: Bool = false) -> QuickLog? {
        guard quickLogDayAvailable, quickTrainingLogEnabled, trainingTap(date) != .disabled,
              quickLogAccount != nil else { return nil }
        let day = TrainingCalendar.key(date)
        let current = dayLogs(date)
        let zone = TimeZone.current.identifier
        let log = current.isEmpty ? QuickLog(id: UUID().uuidString.lowercased(), loggedOn: day, loggedAt: Date(), timezone: zone) : nil
        let removed = (pendingDays[day]?.latest.removed ?? []).union(current.map(\.id))
        let write = QuickLogDayWrite(key: UUID(), day: day, timezone: zone, row: log, removed: removed, onlyRemoved: undo ? true : nil)
        if pendingDays[day] == nil {
            pendingDays[day] = PendingQuickLogDay(confirmed: current, first: write, latest: write)
        } else {
            pendingDays[day]?.latest = write
        }
        persistDayQueue()
        projectDay(day, rows: log.map { [$0] } ?? [], removed: removed)
        if let log {
            activityLogHistory.append(log.id)
            beginActivityTrainingUndoWindow()
        } else if let id = trainingUndoQuickLogID, removed.contains(id) {
            trainingUndoQuickLogID = nil
            trainingUndo = nil
            if toast?.id == trainingUndoToastID { toast = nil }
        }
        restoreActivityUndo()
        startDayWorker(day)
        return log
    }

    private func startDayWorker(_ day: String) {
        guard dayWorkers[day] == nil, let account = quickLogAccount,
              let service = runtime as? QuickLogDayRuntime else { return }
        let generation = trainingGeneration
        dayWorkers[day] = Task { [weak self] in
            guard let self else { return }
            var delay = 1
            while !Task.isCancelled, self.trainingGeneration == generation, let pending = self.pendingDays[day] {
                for id in pending.first.removed {
                    _ = await self.quickLogSaves[id]?.value
                    await self.quickLogHitSaves[id]?.value
                }
                guard !Task.isCancelled, self.trainingGeneration == generation else { return }
                let interval = OSSignpostID(log: quickLogPerformance)
                os_signpost(.begin, log: quickLogPerformance, name: "Day save", signpostID: interval)
                let result = await service.saveQuickLogDay(pending.first, owner: account)
                os_signpost(.end, log: quickLogPerformance, name: "Day save", signpostID: interval)
                guard !Task.isCancelled, self.trainingGeneration == generation, var current = self.pendingDays[day] else { return }
                var confirmed = current.confirmed
                var removed = current.latest.removed
                switch result {
                case .retry:
                    try? await Task.sleep(for: .seconds(delay))
                    delay = min(delay * 2, 60)
                    continue
                case .accepted(let row, let deleted):
                    if let tappedAt = current.first.tappedAt {
                        os_signpost(.event, log: quickLogPerformance, name: "Day confirmed",
                                    "Milliseconds since tap %{public}.1f", Date().timeIntervalSince(tappedAt) * 1000)
                    }
                    confirmed = row.map { [$0] } ?? []
                    removed.formUnion(deleted)
                    self.deletedQuickLogIDs.formUnion(deleted)
                    for id in deleted { self.quickLogHitsByID[id] = nil }
                case .rejected:
                    if current.first.key == current.latest.key {
                        self.showToast("Couldn't save the day. Tap to try again.", .danger, inline: true)
                    }
                }
                if current.first.key == current.latest.key {
                    self.projectDay(day, rows: confirmed, removed: removed)
                    self.pendingDays[day] = nil
                } else {
                    current.confirmed = confirmed
                    current.latest.removed.formUnion(removed)
                    current.latest.removed.formUnion(confirmed.map(\.id).filter { $0 != current.latest.row?.id })
                    current.first = current.latest
                    self.pendingDays[day] = current
                }
                self.persistDayQueue()
                delay = 1
            }
            if self.trainingGeneration == generation { self.dayWorkers[day] = nil }
        }
    }
}
