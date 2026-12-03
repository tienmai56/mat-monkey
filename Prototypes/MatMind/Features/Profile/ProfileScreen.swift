import SwiftUI
import PhotosUI
import UserNotifications

/// Tab 4: me, my belt and friends, then three sections: Progress (stats),
/// Activity (past sessions) and Gallery (photos from every session).
struct ProfileScreen: View {
    @Environment(AppModel.self) private var mm
    @State private var showSettings = false
    @State private var name = ""
    @State private var username = ""
    @State private var savingUsername = false
    @State private var gym = ""
    @State private var showExport = false
    @State private var deleteAccount = false
    @State private var email = ""
    @State private var belt = BeltRank.purple.rawValue
    @State private var stripes = "2"
    @State private var section: ProfileSection = .progress
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var savingPhoto = false
    @State private var pushStatus: UNAuthorizationStatus?
    @State private var pushNote: (text: String, ok: Bool)?
    @State private var enablingPush = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL

    var body: some View {
        let me = mm.me
        let galleryHistory = ProfileHistory(posts: mm.posts.filter { $0.participants.contains("me") })
        let history = mm.trainingStampHistory()
        MMScreen(tabPadding: true) {
            MMHeader(title: "Stats", large: true, showMark: false, trailing: {
                MMIconButton("settings", variant: .filled, label: "Settings") { openSettings() }
            })
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    MMAvatar(name: me.name, photo: me.photo, size: 80, belt: me.belt)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 7) {
                            Text(me.name).mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
                            if let monkey = me.monkey {
                                Button {
                                    mm.monkeyEditorStartsOnExtras = false
                                    mm.editingMonkey = true
                                } label: {
                                    MMMonkey(look: monkey, size: 28)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Edit my monkey")
                                .accessibilityIdentifier("profile-edit-monkey")
                            }
                        }
                        if !me.username.isEmpty {
                            Text("@" + me.username).mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                        }
                        if !me.gym.isEmpty {
                            Text(me.gym).mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                        }
                        MMBelt(rank: me.belt, stripes: me.stripes, size: .sm, width: 120, showLabel: true)
                    }
                    Spacer(minLength: 0)
                }
                streakLine(history)
                friendsRow
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)

            ProfileSectionTabs(selection: $section)
                .padding(.top, 18)

            switch section {
            case .progress: ProfileProgressSection()
            case .activity: ProfileActivitySection(history: history).accessibilityIdentifier("profile-activity-calendar")
            case .gallery: ProfileGallerySection(history: galleryHistory)
            }
        }
        .onAppear { openRequestedSection() }
        // Admins see Open mat review in Account.
        .task(id: mm.me.gym) { await mm.loadOpenMats() }
        .onChange(of: mm.widgetProfileSectionRequest) { _, _ in openRequestedSection() }
        .onChange(of: mm.profileActivityRequest) { _, _ in openRequestedSection() }
        .mmSheet(isPresented: $showSettings, title: "Account") {
            VStack(alignment: .leading, spacing: 16) {
                // Build my monkey (Maybe later, or never asked) or Edit my monkey.
                MonkeyAccountRow {
                    showSettings = false
                    Task {
                        // Let the sheet finish closing before the builder covers the screen.
                        try? await Task.sleep(for: .seconds(0.35))
                        mm.editingMonkey = true
                    }
                }
                photoRow
                MMTextField(label: "Name", text: $name)
                if mm.isLive {
                    MMTextField(label: "Username", placeholder: "hippo", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Use 3–40 letters, numbers or underscores. Friends can tag you with @username.")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                    MMButton("Save username", variant: .secondary) {
                        savingUsername = true
                        Task {
                            defer { savingUsername = false }
                            if await mm.runtime?.perform("set_username", ["username": username]) == true {
                                username = mm.me.username
                                mm.showToast("Username saved")
                            }
                        }
                    }
                    .disabled(savingUsername || username == mm.me.username)
                }
                if mm.isLive {
                    MMPlaceSearchField(label: "Home gym", placeholder: "Search for your academy", text: $gym)
                }
                VStack(alignment: .leading, spacing: 8) {
                    MMTextField(label: "Email", text: mm.isLive ? .constant(mm.me.email ?? "") : $email, iconLeft: "mail")
                        .disabled(mm.isLive)
                    HStack(spacing: 6) {
                        MMIcon("lock", size: 14, color: MMColor.textTertiary)
                        Text("Private. Only you can see this.").mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                    }
                }
                HStack(alignment: .bottom, spacing: 10) {
                    MMSelect(label: "Belt", options: BeltRank.adultRanks.map(\.rawValue), selection: $belt)
                    MMSelect(label: "Stripes", options: ["0", "1", "2", "3", "4"], selection: $stripes)
                        .frame(width: 110)
                }
                FindMeByNumberSection()
                    .padding(.top, 4)
                if mm.openMatBoard.admin {
                    let waiting = mm.openMatsWaitingForReview
                    MMSettingsAction(waiting > 0 ? "Open mat review (\(waiting) waiting)" : "Open mat review", icon: "shield") {
                        showSettings = false
                        Task {
                            // Let the sheet finish closing before pushing the review screen.
                            try? await Task.sleep(for: .seconds(0.35))
                            mm.go(.openMatReview)
                        }
                    }
                }
                if mm.isLive {
                    CalendarSyncSection()
                        .padding(.top, 4)
                    MMSettingsAction("Export local sessions", icon: "download") { showExport = true }
                    notificationsRow
                }
                if mm.isLive {
                    MMSettingsAction("Delete account", icon: "trash-2") { deleteAccount = true }
                }
                MMSettingsAction("Sign out", icon: "log-out") {
                    showSettings = false
                    mm.signOutOfDemo()
                }
            }
            .sheet(isPresented: $showExport) { mm.runtime?.exportView() }
            .mmSheet(isPresented: $deleteAccount,
                     title: "Delete account?",
                     description: "Your cloud account and shared training data will be deleted. This cannot be undone.") {
                VStack(spacing: 12) {
                    MMButton("Delete account", variant: .danger, iconLeft: "trash-2", fullWidth: true) {
                        deleteAccount = false
                        Task { _ = await mm.runtime?.perform("delete_account", [:]) }
                    }
                    MMButton("Cancel", variant: .secondary, fullWidth: true) { deleteAccount = false }
                }
            }
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            savingPhoto = true
            Task {
                defer { savingPhoto = false; pickedPhoto = nil }
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    mm.showToast("That photo couldn't be read")
                    return
                }
                await mm.updatePhoto(data)
            }
        }
        .onChange(of: showSettings) { _, open in
            guard !open, mm.isSignedIn else { return }
            if mm.isLive { mm.me.gym = gym }
            mm.updateMe(name: name.isEmpty ? mm.me.name : name, email: email,
                        belt: BeltRank(rawValue: belt) ?? mm.me.belt, stripes: Int(stripes) ?? mm.me.stripes)
        }
    }

    /// Account sheet: push permission. Results show here because the app's alert and toasts
    /// sit under this sheet, and iOS never re-asks once someone has declined.
    private var notificationsRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            if pushStatus == .denied {
                MMSettingsAction("Turn on in Settings", icon: "bell") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
                Text("Notifications are off for Mat Monkey, so you could miss an invite to train.")
                    .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
            } else {
                MMSettingsAction(enablingPush ? "Enabling…" : "Enable notifications", icon: "bell") {
                    Task { await enablePush() }
                }
                .disabled(enablingPush)
            }
            if let pushNote {
                HStack(spacing: 6) {
                    MMIcon(pushNote.ok ? "circle-check" : "circle-alert", size: 14,
                           color: pushNote.ok ? MMColor.mint700 : MMColor.coral700)
                    Text(pushNote.text).mmFont(.body, 13)
                        .foregroundStyle(pushNote.ok ? MMColor.mint700 : MMColor.coral700)
                }
            }
        }
        .task { pushNote = nil; await refreshPushStatus() }
        .onChange(of: phase) { _, phase in
            // Back from iOS Settings: register right away if they switched notifications on.
            guard phase == .active else { return }
            Task {
                let wasDenied = pushStatus == .denied
                await refreshPushStatus()
                if wasDenied, pushStatus != .denied, pushStatus != .notDetermined { await enablePush() }
            }
        }
    }

    private func refreshPushStatus() async {
        pushStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func enablePush() async {
        guard !enablingPush, let runtime = mm.runtime else { return }
        enablingPush = true
        defer { enablingPush = false }
        let failure = await runtime.enableNotifications()
        await refreshPushStatus()
        if pushStatus == .denied { pushNote = nil }
        else if let failure { pushNote = (failure, false) }
        else { pushNote = ("Notifications are on. We'll ping you when friends invite you to train.", true) }
    }

    /// Account sheet: tap the avatar (or the link beside it) to pick a new profile photo.
    private var photoRow: some View {
        let me = mm.me
        return HStack(spacing: 16) {
            PhotosPicker(selection: $pickedPhoto, matching: .images, photoLibrary: .shared()) {
                MMAvatar(name: me.name.isEmpty ? name : me.name, photo: me.photo, size: 72)
                    .overlay {
                        if savingPhoto {
                            Circle().fill(MMColor.ink900.opacity(0.35))
                            ProgressView().tint(MMColor.white)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        MMIcon("camera", size: 14, color: MMColor.ink900)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(MMColor.white))
                            .mmShadowCard()
                    }
            }
            .buttonStyle(MMPressStyle())
            .disabled(savingPhoto)
            .accessibilityLabel(me.photo == nil ? "Add a profile photo" : "Change profile photo")
            VStack(alignment: .leading, spacing: 2) {
                Text("Profile photo").mmFont(.body, 15, .bold).foregroundStyle(MMColor.textPrimary)
                PhotosPicker(selection: $pickedPhoto, matching: .images, photoLibrary: .shared()) {
                    Text(savingPhoto ? "Saving…" : me.photo == nil ? "Add a photo" : "Change photo")
                        .mmFont(.body, 14, .semibold)
                        .foregroundStyle(MMColor.textLink)
                        .frame(minHeight: MMLayout.tapTarget)
                }
                .disabled(savingPhoto)
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
    }

    private func streakLine(_ history: ProfileHistory) -> some View {
        let streak = history.currentStreak
        return HStack(spacing: 8) {
            MMIcon("flame", size: 20, filled: streak > 0, color: streak > 0 ? MMColor.flame500 : MMColor.ink300)
            Text(streak > 0 ? "\(streak)-week streak" : "No streak yet")
                .mmFont(.body, 15, .bold).foregroundStyle(MMColor.textPrimary)
            Text("·").mmFont(.body, 15).foregroundStyle(MMColor.textTertiary)
            Text(history.items.count == 1 ? "1 session" : "\(history.items.count) sessions")
                .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var friendsRow: some View {
        Button { mm.friends.isEmpty ? mm.go(.qr()) : mm.go(.friends) } label: {
            HStack(spacing: 10) {
                if mm.friends.isEmpty {
                    MMIcon("user-plus", size: 20, color: MMColor.ink700)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(MMColor.paper2))
                    Text("Add your first training partner").mmFont(.body, 15, .semibold).foregroundStyle(MMColor.textPrimary)
                } else {
                    MMAvatarStack(people: mm.friends.map { mm.person($0.id).avatar }, size: 30, max: 3, ring: MMColor.bgApp)
                    Text(mm.friends.count == 1 ? "1 training partner" : "\(mm.friends.count) training partners")
                        .mmFont(.body, 15, .semibold).foregroundStyle(MMColor.textPrimary)
                }
                Spacer(minLength: 4)
                MMIcon("chevron-right", size: 18, color: MMColor.ink500)
            }
            .frame(minHeight: MMLayout.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle())
    }

    private func openSettings() {
        gym = mm.me.gym
        name = mm.me.name
        username = mm.me.username
        email = mm.me.email ?? ""
        belt = mm.me.belt.rawValue
        stripes = String(mm.me.stripes)
        showSettings = true
    }

    private func openRequestedSection() {
        if mm.profileActivityRequest != nil {
            mm.profileActivityRequest = nil
            section = .activity
        } else if mm.widgetProfileSectionRequest != nil {
            mm.widgetProfileSectionRequest = nil
            section = .progress
        }
    }
}

// MARK: - Profile sections

enum ProfileSection: String, CaseIterable, Identifiable {
    case progress, activity, gallery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .progress: "Progress"
        case .activity: "Activity"
        case .gallery: "Gallery"
        }
    }

    var icon: String {
        switch self {
        case .progress: "chart-column"
        case .activity: "activity"
        case .gallery: "images"
        }
    }
}

/// Icon + label tabs across the full width, with a coral underline on the active one.
private struct ProfileSectionTabs: View {
    @Binding var selection: ProfileSection
    /// Someone else's profile leaves out Progress: it's private to its owner.
    var sections: [ProfileSection] = ProfileSection.allCases

    var body: some View {
        HStack(spacing: 0) {
            ForEach(sections) { item in
                let on = item == selection
                Button {
                    withAnimation(MMMotion.easeOut(MMMotion.base)) { selection = item }
                } label: {
                    VStack(spacing: 4) {
                        MMIcon(item.icon, size: 24, weight: on ? .bold : .regular, color: on ? MMColor.textPrimary : MMColor.textTertiary)
                        Text(item.title)
                            .mmFont(.display, 13, on ? .extraBold : .bold, tracking: -0.01, lineHeight: 1)
                            .foregroundStyle(on ? MMColor.textPrimary : MMColor.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 64)
                    .overlay(alignment: .bottom) {
                        if on {
                            Capsule().fill(MMColor.accent)
                                .frame(height: 3)
                                .padding(.horizontal, 24)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(MMColor.borderDefault).frame(height: 1)
        }
    }
}

// MARK: - History (my completed sessions, dated)

/// My completed sessions with a real calendar day each, newest first,
/// bucketed into Monday–Sunday weeks to match the friendship streaks.
struct ProfileHistory {
    struct Item: Identifiable {
        let post: Post
        let day: Date
        var quickLogID: String? = nil
        var unsharedSessionID: String? = nil
        var id: String { post.id }
    }

    struct Group: Identifiable {
        let title: String
        var items: [Item]
        var id: String { title }
    }

    let items: [Item]
    let calendar: Calendar
    let now: Date

    init(items: [Item], now: Date = Date()) {
        self.calendar = TrainingCalendar.calendar
        self.now = now
        self.items = items.sorted { $0.day > $1.day }
    }

    init(posts: [Post], now: Date = Date()) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        self.calendar = calendar
        self.now = now
        items = posts
            .map { Item(post: $0, day: $0.occurredAt ?? Self.parse($0.date, now: now, calendar: calendar) ?? now) }
            .sorted { $0.day > $1.day }
    }

    /// Preview posts only carry "Sun, Nov 1": read the month and day, in the most recent year that isn't in the future.
    private static func parse(_ text: String, now: Date, calendar: Calendar) -> Date? {
        let monthDay = text.split(separator: ",").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? text
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        guard let parsed = formatter.date(from: monthDay) else { return nil }
        let parts = calendar.dateComponents([.month, .day], from: parsed)
        var components = DateComponents()
        components.year = calendar.component(.year, from: now)
        components.month = parts.month
        components.day = parts.day
        components.hour = 12
        guard let guess = calendar.date(from: components) else { return nil }
        return guess > now ? calendar.date(byAdding: .year, value: -1, to: guess) : guess
    }

    var thisWeek: DateInterval { calendar.dateInterval(of: .weekOfYear, for: now)! }

    func sessions(in interval: DateInterval) -> [Item] {
        items.filter { $0.day >= interval.start && $0.day < interval.end }
    }

    private func week(_ offset: Int) -> DateInterval {
        let start = calendar.date(byAdding: .weekOfYear, value: offset, to: thisWeek.start)!
        return calendar.dateInterval(of: .weekOfYear, for: start)!
    }

    private func monthName(_ date: Date, _ format: String = "MMM") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// The last `count` completed weeks, oldest first: did I train?
    func pastWeeks(_ count: Int) -> [Bool] {
        (0..<count).map { i in !sessions(in: week(i - count)).isEmpty }
    }

    var trainedThisWeek: Bool { !sessions(in: thisWeek).isEmpty }

    /// Consecutive weeks with a session, ending now (this week counts once trained).
    var currentStreak: Int {
        var n = trainedThisWeek ? 1 : 0
        var offset = -1
        while !sessions(in: week(offset)).isEmpty {
            n += 1
            offset -= 1
        }
        return n
    }

    /// The longest run of consecutive trained weeks.
    var bestStreak: Int {
        let weeks = Set(items.map { calendar.dateInterval(of: .weekOfYear, for: $0.day)!.start })
        var best = 0
        for start in weeks {
            let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: start)!
            guard !weeks.contains(previous) else { continue }
            var run = 1
            var next = calendar.date(byAdding: .weekOfYear, value: 1, to: start)!
            while weeks.contains(next) {
                run += 1
                next = calendar.date(byAdding: .weekOfYear, value: 1, to: next)!
            }
            best = max(best, run)
        }
        return best
    }

    /// Newest first, grouped by month.
    func photoGroups() -> [Group] {
        group(items.filter { $0.post.photo != nil }, by: { monthTitle($0.day) })
    }

    private func monthTitle(_ date: Date) -> String {
        calendar.component(.year, from: date) == calendar.component(.year, from: now)
            ? monthName(date, "MMMM") : monthName(date, "MMMM yyyy")
    }

    private func group(_ source: [Item], by key: (Item) -> String) -> [Group] {
        var groups: [Group] = []
        for item in source {
            let title = key(item)
            if groups.last?.title == title {
                groups[groups.count - 1].items.append(item)
            } else {
                groups.append(Group(title: title, items: [item]))
            }
        }
        return groups
    }
}

extension AppModel {
    /// Posts decorate confirmed sessions; they never create another training entry.
    /// Quick logs use their selected calendar day, regardless of when they were saved.
    func trainingStampHistory(now: Date = Date()) -> ProfileHistory {
        guard quickTrainingLogEnabled else {
            return ProfileHistory(posts: posts.filter { $0.participants.contains("me") }, now: now)
        }
        var items = confirmedTrainingSessions.compactMap { session -> ProfileHistory.Item? in
            guard let day = session.startsAt else { return nil }
            let post = posts.first { $0.sessionID == session.id && $0.participants.contains("me") }
            let ticket = post ?? Post(id: "session-\(session.id)", organizer: session.organizer,
                                     title: session.title, gym: session.gym, date: "", ago: "",
                                     participants: session.people.filter { $0.attended }.map(\.id),
                                     caption: "", likes: [], extraLikes: 0, comments: [],
                                     occurredAt: day, sessionID: session.id)
            return ProfileHistory.Item(post: ticket, day: day, unsharedSessionID: post == nil ? session.id : nil)
        }
        let formatter = DateFormatter()
        formatter.calendar = TrainingCalendar.calendar
        formatter.timeZone = TrainingCalendar.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        for log in quickLogs {
            guard let day = formatter.date(from: log.loggedOn) else { continue }
            let ticket = Post(id: "quick-log-\(log.id)", organizer: "me", title: "Quick training log",
                              gym: "", date: "", ago: "", participants: ["me"], caption: "",
                              likes: [], extraLikes: 0, comments: [], occurredAt: day)
            items.append(ProfileHistory.Item(post: ticket, day: day, quickLogID: log.id))
        }
        return ProfileHistory(items: items, now: now)
    }
}

// MARK: - Progress

private struct ProfileProgressSection: View {
    @Environment(AppModel.self) private var mm

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if mm.quickTrainingLogEnabled {
                TrainingRhythm()
                    .padding(.horizontal, MMSpace.s6)
                    .padding(.top, MMSpace.s6)
            } else {
                ProfileTrainingHeatmap()
                    .padding(MMSpace.s6)
                    .mmCardSurface(radius: MMRadius.lg)
                    .padding(.horizontal, MMSpace.s6)
                    .padding(.top, MMSpace.s6)
            }
            PatternStatsSection()
            TechniqueStatsSection()
        }
    }
}

private struct PatternStatsSection: View {
    @Environment(AppModel.self) private var mm

    @State private var addingHabit = false
    @State private var title = ""
    @State private var saving = false
    @State private var saveError: String?

    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tooLong: Bool { name.unicodeScalars.count > 80 }

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            Text("Bad habits")
                .mmFont(.display, 18)
                .foregroundStyle(MMColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if mm.badHabits.isEmpty && !addingHabit {
                HStack(spacing: MMSpace.s5) {
                    PeekABooCardArtwork(techniques: true)
                        .scaleEffect(0.4)
                        .frame(width: 112, height: 66)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: MMSpace.s2) {
                        Text("Track bad habits and observe your progress over time")
                            .mmFont(.body, 15)
                            .foregroundStyle(MMColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        addButton
                    }
                }
            } else if !mm.badHabits.isEmpty {
                MMFlowLayout(spacing: MMSpace.s6, lineSpacing: MMSpace.s3) {
                    ForEach(BadHabitOutcome.allCases, id: \.self) { outcome in
                        HStack(spacing: MMSpace.s3) {
                            outcome.mark(Circle()).frame(width: 7, height: 7)
                            Text(outcome.title)
                                .mmFont(.body, 12, .medium, lineHeight: 1)
                                .foregroundStyle(MMColor.textTertiary)
                        }
                    }
                }
                VStack(spacing: 10) {
                    ForEach(mm.badHabits) { habit in
                        PatternProgressCard(habit: habit) {
                            mm.go(.badHabit(id: habit.id))
                        }
                    }
                }
            }
            if addingHabit {
                HStack(alignment: .top, spacing: MMSpace.s3) {
                    MMTextField(placeholder: "Habit you want to fix", text: $title,
                                error: tooLong ? "Use 80 characters or fewer." : saveError,
                                autoFocus: true, onSubmit: submit)
                    if name.isEmpty {
                        MMButton("Cancel", variant: .ghost, action: closeEditor)
                    } else {
                        MMButton(saving ? "Adding…" : "Add", action: submit)
                            .disabled(tooLong || mm.busy)
                    }
                }
                .disabled(saving)
                .onChange(of: title) { _, _ in saveError = nil }
            } else if !mm.badHabits.isEmpty {
                addButton
            }
        }
        .padding(.horizontal, MMSpace.s6)
        .padding(.top, MMSpace.s6)
    }

    private var addButton: some View {
        MMButton("Add a bad habit", variant: .ghost, size: .sm, iconLeft: "plus") {
            addingHabit = true
        }
    }

    private func closeEditor() {
        title = ""
        saveError = nil
        addingHabit = false
    }

    private func submit() {
        guard !saving, !mm.busy, !name.isEmpty, !tooLong else { return }
        saving = true
        let habitName = name
        Task { @MainActor in
            defer { saving = false }
            if await mm.addBadHabit(habitName) {
                closeEditor()
            } else {
                saveError = "Couldn’t add this habit. Try again."
            }
        }
    }
}

// MARK: - Activity

private struct ProfileActivitySection: View {
    @Environment(AppModel.self) private var mm
    let history: ProfileHistory
    /// Whose profile this is: the ticket's "with …" line lists everyone else.
    var owner = "me"
    var emptyText = "Your stamps will appear here as you finish sessions."

    var body: some View {
        TrainingStampCalendar(history: history, owner: owner, emptyText: emptyText)
    }
}

private struct ProfileDashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return p
    }
}

/// A finished session as a ticket stub, tinted with the organizer's hue.
struct PastSessionTicket: View {
    @Environment(AppModel.self) private var mm
    let item: ProfileHistory.Item
    var owner = "me"
    let onTap: () -> Void

    private let stubWidth: CGFloat = 76

    private func text(_ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: item.day)
    }

    var body: some View {
        let post = item.post
        let organizer = mm.person(post.organizer)
        let hue: FriendHue = post.organizer == "me" ? .coral : organizer.hue
        let partnerIDs = ([post.organizer] + post.participants).reduce(into: [String]()) { ids, id in
            if id != owner && !ids.contains(id) { ids.append(id) }
        }
        let partners = partnerIDs.map { mm.person($0).avatar }
        let withLabel = partnerIDs.count == 1 ? "with \(partnerIDs[0] == "me" ? "you" : mm.person(partnerIDs[0]).firstName)" : "\(partnerIDs.count) partners"
        HStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(text("EEE").uppercased()).mmFont(.display, 12, tracking: 0.04, lineHeight: 1)
                Text(text("d")).mmFont(.display, 30, tracking: -0.04, lineHeight: 1)
                Text(text("MMM")).mmFont(.body, 12, .bold, lineHeight: 1)
            }
            .foregroundStyle(hue.ink)
            .padding(.vertical, 14)
            .frame(width: stubWidth)
            .frame(maxHeight: .infinity)
            .background(hue.tint)

            ProfileDashedLine()
                .stroke(MMColor.ink200, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .frame(width: 2)
                .padding(.vertical, 10)

            VStack(alignment: .leading, spacing: 6) {
                Text(post.title)
                    .mmFont(.display, 16, tracking: -0.015, lineHeight: 1.25)
                    .foregroundStyle(MMColor.textPrimary)
                    .multilineTextAlignment(.leading)
                if !post.gym.isEmpty {
                    HStack(spacing: 6) {
                        MMIcon("map-pin", size: 14, color: MMColor.textTertiary)
                        Text(post.gym).mmFont(.body, 12, .medium).foregroundStyle(MMColor.textTertiary).lineLimit(1)
                    }
                }
                if !post.caption.isEmpty {
                    Text(post.caption)
                        .mmFont(.body, 13, lineHeight: 1.4)
                        .foregroundStyle(MMColor.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 8) {
                    if !partners.isEmpty {
                        if partnerIDs.count == 1 {
                            PersonProfileButton(person: mm.person(partnerIDs[0])) {
                                MMAvatarStack(people: partners, size: 24, max: 3, ring: .white, label: withLabel)
                            }
                        } else {
                            MMAvatarStack(people: partners, size: 24, max: 3, ring: .white, label: withLabel)
                        }
                    }
                    Spacer(minLength: 0)
                    if post.photo != nil {
                        MMIcon("image", size: 14, color: MMColor.textTertiary)
                    }
                }
                .padding(.top, 2)
            }
            .padding(.vertical, 14)
            .padding(.leading, 16)
            .padding(.trailing, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: MMRadius.lg, style: .continuous))
        .mmCardSurface(radius: MMRadius.lg)
        .overlay(alignment: .topLeading) {
            Circle().fill(MMColor.bgApp).frame(width: 16, height: 16).offset(x: stubWidth - 7, y: -8)
        }
        .overlay(alignment: .bottomLeading) {
            Circle().fill(MMColor.bgApp).frame(width: 16, height: 16).offset(x: stubWidth - 7, y: 8)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityAction(named: Text("Open memory"), onTap)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Gallery

private struct ProfileGallerySection: View {
    @Environment(AppModel.self) private var mm
    let history: ProfileHistory
    var emptyText = "Photos from your sessions collect here. Add one when you finish a session."

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        let groups = history.photoGroups()
        VStack(alignment: .leading, spacing: 0) {
            if groups.isEmpty {
                emptyNote(emptyText)
            }
            ForEach(groups) { group in
                MMEyebrow(title: group.title, topPadding: 18) {
                    MMMeta(group.items.count == 1 ? "1 photo" : "\(group.items.count) photos")
                }
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(group.items) { item in
                        Button { mm.go(.post(id: item.post.id)) } label: {
                            MMColor.paper3
                                .aspectRatio(1, contentMode: .fit)
                                .overlay {
                                    if let photo = item.post.photo {
                                        MMPhoto(source: photo).scaledToFill()
                                    }
                                }
                                .clipped()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(MMPressStyle(scale: 0.97))
                        .accessibilityLabel("Photo from \(item.post.title), \(item.post.date)")
                    }
                }
            }
        }
    }
}

private func emptyNote(_ text: String) -> some View {
    Text(text)
        .mmFont(.body, 15, lineHeight: 1.45)
        .foregroundStyle(MMColor.textSecondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.top, 40)
}

// MARK: - Notifications

struct NotificationsScreen: View {
    @Environment(AppModel.self) private var mm
    @State private var section: NotificationsSection

    init(startsOnInvites: Bool = false) {
        _section = State(initialValue: startsOnInvites ? .invites : .all)
    }

    var body: some View {
        MMScreen {
            MMHeader(title: "Notifications", leading: {
                MMIconButton("chevron-left", label: "Back") { mm.back() }
            })
        } content: {
            NotificationsTabs(selection: $section, inviteCount: mm.pendingTrainingInvitations.count)
            switch section {
            case .all: allNotifications
            case .invites: NotificationInvites()
            }
        }
        .onDisappear { mm.readAll() }
    }

    @ViewBuilder
    private var allNotifications: some View {
        let fresh = mm.notifications.filter(\.unread)
        let old = mm.notifications.filter { !$0.unread }
        if !fresh.isEmpty {
            MMEyebrow("New", topPadding: MMSpace.s7)
            ForEach(fresh) { n in NotificationRow(note: n) }
        }
        MMEyebrow("Earlier", topPadding: fresh.isEmpty ? MMSpace.s7 : MMLayout.sectionGap)
        ForEach(old) { n in NotificationRow(note: n) }
        Color.clear.frame(height: 30)
    }
}

enum NotificationsSection: String, CaseIterable, Identifiable {
    case all, invites
    var id: String { rawValue }
    var title: String { self == .all ? "All" : "Invites" }
}

/// All | Invites across the full width, coral underline on the active one, like profile sections.
private struct NotificationsTabs: View {
    @Binding var selection: NotificationsSection
    var inviteCount: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(NotificationsSection.allCases) { item in
                let on = item == selection
                Button {
                    withAnimation(MMMotion.easeOut(MMMotion.base)) { selection = item }
                } label: {
                    HStack(spacing: MMSpace.s4) {
                        Text(item.title)
                            .mmFont(.display, 16, on ? .extraBold : .bold, tracking: -0.015, lineHeight: 1)
                            .foregroundStyle(on ? MMColor.textPrimary : MMColor.textTertiary)
                        if item == .invites && inviteCount > 0 {
                            Text("\(inviteCount)")
                                .mmFont(.body, 12, .bold, lineHeight: 1)
                                .foregroundStyle(MMColor.textOnAccent)
                                .padding(.horizontal, 6)
                                .frame(minWidth: 22, minHeight: 22)
                                .background(Capsule().fill(MMColor.accent))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .overlay(alignment: .bottom) {
                        if on {
                            Capsule().fill(MMColor.accent)
                                .frame(height: 3)
                                .padding(.horizontal, 24)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item == .invites && inviteCount > 0 ? "Invites, \(inviteCount) waiting" : item.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(MMColor.borderDefault).frame(height: 1)
        }
    }
}

/// Every training you were invited or added to: waiting on you, you're in, and declined.
private struct NotificationInvites: View {
    @Environment(AppModel.self) private var mm

    var body: some View {
        let now = Date()
        let pending = mm.pendingTrainingInvitations
        let joined = mm.joinedInvitations(at: now)
        let declined = mm.declinedInvitations(at: now)
        if pending.isEmpty && joined.isEmpty && declined.isEmpty {
            MMEmptyState(artwork: .plan, title: "No invites\nright now",
                         message: "When a partner invites you to train, it lands here. Rolls are better with friends.",
                         actionTitle: "Plan a training", actionIcon: "plus") {
                mm.go(.create())
            }
            .padding(.horizontal, MMSpace.s9)
            .padding(.top, MMSpace.s6)
        } else {
            if !pending.isEmpty {
                MMEyebrow("Waiting on you", topPadding: MMSpace.s7)
                VStack(spacing: MMSpace.s5) {
                    ForEach(pending) { invitation in PendingInviteCard(invitation: invitation) }
                }
                .padding(.horizontal, MMSpace.s6)
            }
            if !joined.isEmpty {
                MMEyebrow("You're in", topPadding: pending.isEmpty ? MMSpace.s7 : MMLayout.sectionGap)
                VStack(spacing: MMSpace.s5) {
                    ForEach(joined) { session in JoinedInviteCard(session: session) }
                }
                .padding(.horizontal, MMSpace.s6)
            }
            if !declined.isEmpty {
                Text("Declined")
                    .mmFont(.body, 13, .bold, lineHeight: 1.2)
                    .foregroundStyle(MMColor.textTertiary)
                    .padding(.horizontal, 20)
                    .padding(.top, MMLayout.sectionGap)
                    .accessibilityAddTraits(.isHeader)
                ForEach(declined) { session in
                    HStack(spacing: MMSpace.s5) {
                        Text("You passed on \(session.title)")
                            .mmFont(.body, 14, lineHeight: 1.3)
                            .foregroundStyle(MMColor.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("View details") { mm.go(.session(id: session.id)) }
                            .mmFont(.display, 14, .bold, lineHeight: 1)
                            .foregroundStyle(MMColor.textLink)
                            .frame(minWidth: MMLayout.tapTarget, minHeight: MMLayout.tapTarget)
                            .accessibilityLabel("View details for \(session.title)")
                    }
                    .padding(.horizontal, 20)
                }
            }
            Color.clear.frame(height: 30)
        }
    }
}

/// The host's monkey on their friend-hue tint. No monkey yet: the Silverback on paper.
struct InviteMonkeyTile: View {
    let person: Person
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            if let look = person.monkey {
                MMMonkey(look: look, size: size * 0.77, label: "\(person.firstName)'s monkey")
            } else {
                Image("SilverbackMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.62)
                    .accessibilityLabel("Mat Monkey")
            }
        }
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous)
            .fill(person.monkey == nil ? MMColor.paper2 : person.hue.tint))
    }
}

/// A pending invitation with a separate action to inspect its details before answering.
private struct PendingInviteCard: View {
    @Environment(AppModel.self) private var mm
    let invitation: TrainingInvitation

    var body: some View {
        let host = mm.person(invitation.organizer)
        let sent = mm.notifications.first { $0.kind == .invite && $0.session == invitation.id }?.time
        let byline: [MMRun] = [MMRun.body(host.firstName, 13, .bold), MMRun.body(" invited you", 13, color: MMColor.textSecondary)]
            + (sent.map { [MMRun.body(" · \($0)", 13, color: MMColor.textTertiary)] } ?? [])
        VStack(alignment: .leading, spacing: MMSpace.s3) {
            HStack(spacing: MMSpace.s5) {
                InviteMonkeyTile(person: host)
                VStack(alignment: .leading, spacing: 3) {
                    mmRich(byline)
                        .lineLimit(1)
                    Text(invitation.title ?? "A training with \(host.firstName)")
                        .mmFont(.display, 17, tracking: -0.015, lineHeight: 1.15)
                        .foregroundStyle(MMColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: MMSpace.s2) {
                        if let gym = invitation.gym {
                            MMIcon("map-pin", size: 14, color: MMColor.textTertiary)
                            Text(gym).lineLimit(1).truncationMode(.tail)
                        } else {
                            Text("You're invited to train.")
                        }
                    }
                    .mmFont(.body, 13, lineHeight: 1.3)
                    .foregroundStyle(MMColor.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            MMButton("View details", variant: .secondary, size: .sm, fullWidth: true) { mm.go(.session(id: invitation.id)) }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .mmCardSurface(radius: MMRadius.lg)
    }
}

/// A session someone else invited or added you to, and you're going. Adding a partner
/// sends them an invitation too, so both read "invited you".
private struct JoinedInviteCard: View {
    @Environment(AppModel.self) private var mm
    let session: Session

    var body: some View {
        let host = mm.person(session.organizer)
        Button { mm.go(.session(id: session.id)) } label: {
            HStack(spacing: MMSpace.s5) {
                InviteMonkeyTile(person: host)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: MMSpace.s4) {
                        mmRich([.body(host.firstName, 13, .bold), .body(" invited you", 13, color: MMColor.textSecondary)])
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        MMBadge("Going", variant: .success, dot: true)
                    }
                    Text(session.title)
                        .mmFont(.display, 17, tracking: -0.015, lineHeight: 1.15)
                        .foregroundStyle(MMColor.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(session.day), \(session.month) \(session.date) · \(session.time) · \(session.gym)")
                        .mmFont(.body, 13, lineHeight: 1.3)
                        .foregroundStyle(MMColor.textTertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .mmCardSurface(radius: MMRadius.lg)
            .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle())
        .accessibilityHint("Opens the session")
    }
}

private struct NotificationRow: View {
    @Environment(AppModel.self) private var mm
    let note: AppNotification

    private var kindIcon: (name: String, color: Color) {
        switch note.kind {
        case .invite, .sessionToday: ("calendar", MMColor.accent)
        case .joined: ("user-check", MMColor.mint500)
        case .declined: ("user-minus", MMColor.ink500)
        case .comment, .mention: ("message-circle", MMColor.sky500)
        case .published, .sessionPhoto: ("images", MMColor.plum500)
        case .like: ("heart", MMColor.coral500)
        case .friend: ("user-plus", MMColor.sun600)
        case .goalShare, .goalUpdate: ("notebook-pen", MMColor.sky500)
        case .openMatLive: ("map-pin", MMColor.mint500)
        case .openMatSentBack: ("pencil", MMColor.sun600)
        case .openMatReview: ("shield", MMColor.accent)
        case .openMatCancelled, .sessionCancelled: ("circle-x", MMColor.ink500)
        case .openMatNearby: ("map-pin", MMColor.accent)
        }
    }

    var body: some View {
        let p = mm.person(note.who)
        let session = note.session.flatMap { sid in mm.upcoming.first { $0.id == sid } }
        HStack(alignment: .top, spacing: 12) {
            // Names and avatars belong to the row's notification tap target.
            // Open mat reviews come from the Mat Monkey team, shown as the Silverback.
            Group {
                if note.kind.isOpenMat {
                    InviteMonkeyTile(person: Self.team, size: 46)
                } else {
                    MMAvatar(name: p.name, photo: p.photo, size: 46)
                }
            }
                .overlay(alignment: .bottomTrailing) {
                    MMIcon(kindIcon.name, size: 12, weight: .bold, color: .white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(kindIcon.color))
                        .background(Circle().fill(MMColor.bgApp).padding(-2.5))
                        .offset(x: 3, y: 3)
                }
            VStack(alignment: .leading, spacing: 0) {
                if note.kind.isOpenMat {
                    openMatMessage
                } else if note.kind == .invite, let invitation = mm.pendingTrainingInvitations.first(where: { $0.id == note.session }) {
                    if let title = invitation.title {
                        message(from: p, runs: [.body("invited you to ", 15), .body(title, 15, .bold)])
                    } else {
                        message(from: p, runs: [.body("invited you to train", 15, .bold)])
                    }
                    Text(invitation.gym ?? "You're invited to train.").mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                        .padding(.top, 6)
                    MMButton("View details", variant: .ghost, size: .sm) { mm.go(.session(id: invitation.id)) }
                } else if note.kind == .invite, let s = session {
                    message(from: p, runs: [.body("invited you to ", 15), .body(s.title, 15, .bold)])
                    Text("\(s.day), \(s.month) \(s.date) · \(s.time) · \(s.gym)").mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                        .padding(.top, 6)
                    if s.status(of: "me") == .invited {
                        MMButton("View details", variant: .ghost, size: .sm) { mm.go(.session(id: s.id)) }
                            .padding(.top, 10)
                    } else {
                        let going = s.status(of: "me") == .going
                        MMBadge(going ? "You're going" : "Declined", variant: going ? .success : .neutral, dot: true)
                            .padding(.top, 8)
                    }
                } else if note.kind == .declined, let s = session {
                    // "Lena can't make Saturday open mat" and the note she left, if any.
                    message(from: p, runs: [.body("can't make ", 15), .body(s.title, 15, .bold)])
                    if let quote = note.quote {
                        Text("“\(quote)”").mmFont(.body, 14).foregroundStyle(MMColor.textSecondary).padding(.top, 4)
                    }
                } else {
                    message(from: p, runs: [.body(note.kind == .invite ? "invited you to train" : note.text, 15)])
                    if let quote = note.quote {
                        Text("“\(quote)”").mmFont(.body, 14).foregroundStyle(MMColor.textSecondary).padding(.top, 4)
                    }
                }
                Text(note.time).mmFont(.body, 12, .semibold).foregroundStyle(MMColor.textTertiary).padding(.top, 6)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let photo = note.photo {
                Button { openNotification() } label: {
                    MMPhotoTile(photo: photo, height: 48, radius: 10).frame(width: 48)
                }
                .buttonStyle(MMPressStyle(scale: 0.95))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(note.unread ? MMColor.coral500.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { openNotification() }
    }

    private static let team = Person(id: "mat-monkey", name: "Mat Monkey", belt: .white, stripes: 0, gym: "", hue: .coral)

    /// "Mat Monkey  Your Saturday open mat needs a tweak" and the admin's note.
    @ViewBuilder private var openMatMessage: some View {
        (mmRich([.body("Mat Monkey", 15, .bold), .body("\u{2002}", 15)]) + mmRich([.body(note.text, 15)]))
            .mmFont(.body, 15, lineHeight: 1)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: MMLayout.tapTarget, alignment: .leading)
        if let quote = note.quote, !quote.isEmpty {
            Text("“\(quote)”").mmFont(.body, 14).foregroundStyle(MMColor.textSecondary).padding(.top, 4)
        }
        if note.kind == .openMatNearby, let id = note.session {
            MMButton("View", variant: .ghost, size: .sm) { mm.go(.openMatDetail(id: id)) }
        }
    }

    private func message(from person: Person, runs: [MMRun]) -> some View {
        // Keep the name, monkey and message in one text flow so continuation
        // lines use the full column width, including under a long name.
        (mmRich([.body(person.firstName, 15, .bold)])
            + mmMonkeyText(person.monkey, size: 18)
            + mmRich([.body("\u{2002}", 15)])
            + mmRich(runs))
            .mmFont(.body, 15, lineHeight: 1)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: MMLayout.tapTarget, alignment: .leading)
    }

    private func openNotification() {
        guard let destination = note.destination else { return }
        mm.go(destination)
    }
}

// MARK: - Someone else's profile

/// Another practitioner's profile: the personal profile without Progress, which stays private.
/// It shows only sessions you can already see: ones you or your training partners were in.
struct PersonProfileScreen: View {
    @Environment(AppModel.self) private var mm
    let id: String
    @State private var section: ProfileSection = .activity
    @State private var confirmUnfollow = false
    @State private var confirmBlock = false

    var body: some View {
        let p = mm.person(id)
        let history = ProfileHistory(posts: mm.posts.filter { $0.organizer == id || $0.participants.contains(id) })
        MMScreen {
            HStack(spacing: 8) {
                MMIconButton("chevron-left", label: "Back") { mm.back() }
                Spacer()
                if mm.isLive {
                    Menu {
                        Button("Block \(p.firstName)", role: .destructive) { confirmBlock = true }
                    } label: {
                        MMIcon("ellipsis", size: 20, weight: .bold, color: MMColor.textPrimary)
                            .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                            .background(Circle().fill(MMColor.paper2))
                    }
                    .accessibilityLabel("More options")
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    MMAvatar(name: p.name, photo: p.photo, size: 80, belt: p.belt)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(p.name).mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
                            .mmMonkey(p.monkey, size: 28)
                        let handle = [p.username.isEmpty ? nil : "@" + p.username, p.gym.isEmpty ? nil : p.gym].compactMap { $0 }
                        if !handle.isEmpty {
                            Text(handle.joined(separator: " · ")).mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                        }
                        MMBelt(rank: p.belt, stripes: p.stripes, size: .sm, width: 120, showLabel: true)
                    }
                    Spacer(minLength: 0)
                }
                if let f = mm.friendship(id) { streakLine(f) }
                partnersRow
                HStack(spacing: 10) {
                    if mm.canFollow(id) { followButton(p).disabled(mm.pendingFollows.contains(id)) }
                    if mm.canInvite(id) {
                        MMButton("Invite to train", variant: .secondary, iconLeft: "calendar-plus", fullWidth: true) {
                            mm.go(.create(friend: id))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)

            ProfileSectionTabs(selection: $section, sections: [.activity, .gallery])
                .padding(.top, 18)

            switch section {
            case .gallery:
                ProfileGallerySection(history: history,
                                      emptyText: "No photos yet from sessions with you or your training partners.")
            default:
                ProfileActivitySection(history: history, owner: id,
                                       emptyText: "No sessions yet with you or your training partners.")
            }

            Text("You see the sessions \(p.firstName) trained in with you or your training partners.")
                .mmFont(.body, 13, lineHeight: 1.45).foregroundStyle(MMColor.textTertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 32)
                .padding(.top, 24)
                .padding(.bottom, 16)
        }
        .mmSheet(isPresented: $confirmUnfollow, title: "Unfollow \(p.firstName)?",
                 description: "This removes your training-partner connection for both of you. You can connect again through your partners or a QR code.") {
            VStack(spacing: 12) {
                MMButton("Unfollow", variant: .danger, iconLeft: "user-minus", fullWidth: true) {
                    confirmUnfollow = false
                    mm.setFollowing(id, false)
                }
                MMButton("Keep following", variant: .secondary, fullWidth: true) { confirmUnfollow = false }
            }
        }
        .task(id: id) { await mm.loadPartners(of: id) }
        .confirmationDialog("Block \(p.firstName)?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block user", role: .destructive) {
                Task { if await mm.runtime?.perform("block_user", ["user_id": id]) == true { mm.back() } }
            }
        }
    }

    /// Your weekly streak with a training partner, in the same shape as the line on your own profile.
    private func streakLine(_ f: Friendship) -> some View {
        let n = f.streak
        return HStack(spacing: 8) {
            MMIcon("flame", size: 20, filled: n > 0, color: n > 0 ? MMColor.flame500 : MMColor.ink300)
            Text(n > 0 ? "\(n)-week streak together" : "No streak yet")
                .mmFont(.body, 15, .bold).foregroundStyle(MMColor.textPrimary)
            Text("·").mmFont(.body, 15).foregroundStyle(MMColor.textTertiary)
            Text(f.together == 1 ? "1 session together" : "\(f.together) sessions together")
                .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// "12 training partners", like your own profile. Opens the full list.
    @ViewBuilder
    private var partnersRow: some View {
        if let list = mm.partnerLists[id] {
            Button { mm.go(.partners(of: id)) } label: {
                HStack(spacing: 10) {
                    if !list.isEmpty {
                        MMAvatarStack(people: list.map { mm.person($0).avatar }, size: 30, max: 3, ring: MMColor.bgApp)
                    }
                    Text(list.count == 1 ? "1 training partner" : "\(list.count) training partners")
                        .mmFont(.body, 15, .semibold).foregroundStyle(MMColor.textPrimary)
                    Spacer(minLength: 4)
                    if !list.isEmpty { MMIcon("chevron-right", size: 18, color: MMColor.ink500) }
                }
                .frame(minHeight: MMLayout.tapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(MMPressStyle())
            .disabled(list.isEmpty)
        }
    }

    @ViewBuilder
    private func followButton(_ p: Person) -> some View {
        if mm.isFollowing(id) {
            MMButton("Following", variant: .secondary, iconLeft: "user-check", fullWidth: true) { confirmUnfollow = true }
                .accessibilityHint("Opens unfollow options")
        } else {
            MMButton("Follow \(p.firstName)", iconLeft: "user-plus", fullWidth: true) { mm.setFollowing(id, true) }
        }
    }
}


/// A static picture of trained days for backends without quick-log support.
private struct ProfileTrainingHeatmap: View {
    @Environment(AppModel.self) private var mm
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let history = mm.trainingRhythm(now: context.date)
            VStack(alignment: .leading, spacing: MMSpace.s6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Your rhythm").mmFont(.display, 22)
                    Spacer(minLength: MMSpace.s4)
                    Text("Since \(history.weeks[0][0].formatted(.dateTime.month(.abbreviated).day()))")
                        .mmFont(.body, 12).foregroundStyle(MMColor.textTertiary)
                }
                HStack(alignment: .top, spacing: MMSpace.s4) {
                    VStack(spacing: MMSpace.s2) {
                        Color.clear.frame(width: 14, height: 16)
                        ForEach(0..<7) { row in
                            Text(["M", "", "W", "", "F", "", "S"][row])
                                .mmFont(.body, 10).foregroundStyle(MMColor.textTertiary)
                                .frame(width: 14, height: 14)
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: MMSpace.s2) {
                            ForEach(0..<17) { index in weekColumn(index, history: history) }
                        }
                    }
                }
                HStack(spacing: MMSpace.s6) {
                    legend("Trained", color: MMColor.accent)
                    legend("No entry", color: MMColor.paper3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel("Your rhythm, \(history.visibleCount) trained days over the last 17 weeks. Monday to Sunday, oldest week first. Coral means trained; paper means no entry; outlines are future days.")
        }
    }
    private func weekColumn(_ index: Int, history: ProfileRhythmHistory) -> some View {
        let days = history.weeks[index]
        let monthStarts = index == 0 || history.calendar.component(.month, from: days[0]) != history.calendar.component(.month, from: history.weeks[index - 1][0])
        return VStack(alignment: .leading, spacing: MMSpace.s2) {
            Text(monthStarts ? days[0].formatted(.dateTime.month(.abbreviated)) : "")
                .mmFont(.body, 10).foregroundStyle(MMColor.textTertiary)
                .fixedSize().frame(width: 14, height: 16, alignment: .leading)
            ForEach(days, id: \.self) { date in
                let future = history.isFuture(date)
                RoundedRectangle(cornerRadius: MMSpace.s2)
                    .fill(future ? .clear : history.isTrained(date) ? MMColor.accent : MMColor.paper3)
                    .frame(width: 14, height: 14)
                    .overlay {
                        if future { RoundedRectangle(cornerRadius: MMSpace.s2).stroke(MMColor.borderDefault, lineWidth: 1) }
                    }
            }
        }
    }
    private func legend(_ title: String, color: Color) -> some View {
        HStack(spacing: MMSpace.s3) {
            RoundedRectangle(cornerRadius: MMSpace.s2).fill(color).frame(width: 12, height: 12)
            Text(title).mmFont(.body, 12).foregroundStyle(MMColor.textSecondary)
        }
    }
}
