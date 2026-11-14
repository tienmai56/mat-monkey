import SwiftUI

/// Plan a training (invite friends) or log one that already happened.
struct CreateScreen: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.scenePhase) private var scenePhase

    @State private var mode: String
    @State private var name = SessionDraft.defaultTitle
    @State private var dateSelection = SessionDaySelection()
    @State private var requests: [SessionCreationRequest] = []
    @State private var submitting = false
    @State private var time: String
    @State private var gym = ""
    @State private var note = ""
    @State private var invited: [String]
    @State private var privacy = Privacy.friends.rawValue
    @State private var link: String? = nil
    @State private var focusItems: [TrainingFocus]
    @State private var recurrence: SessionRecurrence?
    @State private var showingRepeat = false

    init(startPast: Bool = false, friend: String? = nil, initialFocus: [TrainingFocus] = []) {
        _mode = State(initialValue: startPast ? "past" : "plan")
        _time = State(initialValue: startPast ? "6:00 PM" : "10:00 AM")
        _invited = State(initialValue: friend.map { [$0] } ?? [])
        _focusItems = State(initialValue: initialFocus.isEmpty ? [TrainingFocus()] : initialFocus)
    }

    private var isPast: Bool { mode == "past" }
    /// Named goals, offered as one-tap focuses.
    private var pickableGoals: [MatGoal] {
        mm.goals.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    private var calendar: Calendar { dateSelection.calendar }
    private var completedCount: Int { mm.createdCount(for: requests) }
    private var selectionCount: Int { isPast ? 1 : dateSelection.selectedDates.count }
    /// Logging today: only times that already passed.
    private var pastTimeLimit: Date? { isPast && dateSelection.pastDateIsToday ? Date() : nil }
    private var timeIsLoggable: Bool {
        guard let limit = pastTimeLimit else { return true }
        return SessionTimeChoices.isAllowed(time, latest: limit, calendar: calendar)
    }
    private var buttonTitle: String {
        if submitting { return "Creating \(completedCount) of \(requests.count)…" }
        if completedCount > 0 { return "Retry remaining \(requests.count - completedCount)" }
        if isPast { return "Next: add a photo" }
        if recurrence != nil {
            return invited.isEmpty ? "Create recurring training" : "Send recurring invites to \(invited.count)"
        }
        if selectionCount > 1 { return "Create \(selectionCount) sessions" }
        return invited.isEmpty ? "Create session" : "Send invites to \(invited.count)"
    }

    var body: some View {
        MMScreen {
            MMHeader(title: isPast ? "Log a past session" : "Plan a training", leading: {
                MMIconButton("x", label: "Close") { mm.back() }
                    .disabled(mm.busy || submitting)
            })
        } content: {
            Group {
                MMTabs(items: [MMTabItem("plan", "Upcoming"), MMTabItem("past", "Already happened")], selection: Binding(
                    get: { mode },
                    set: { newMode in
                        refreshCalendar()
                        mode = newMode
                        dateSelection.resetPast()
                        if newMode == "plan" {
                            for index in focusItems.indices { focusItems[index].isCompleted = false }
                        }
                    }
                ))
                .padding(.horizontal, 16)

                SessionTitleField(title: $name)
                    .padding(.horizontal, 16)
                    .padding(.top, 18)

                field("When", hint: isPast ? dateSelection.pastDateHint : "\(dateSelection.selectedDates.count) selected") {
                    SessionMonthCalendar(selection: $dateSelection, mode: isPast ? .past : .upcoming)
                    SessionTimeChoices(time: $time, calendar: calendar, latest: pastTimeLimit)
                        .padding(.top, 10)
                }

                if !isPast {
                    repeatRow
                        .padding(.horizontal, 16)
                        .padding(.top, 22)
                }

                field("Location") {
                    MMPlaceSearchField(text: $gym)
                }

                field("Description", hint: "Optional") {
                    MMTextField(placeholder: "Gi or no-gi? Bring anything?", text: $note, multiline: true, rows: 3)
                        .accessibilityLabel("Session description")
                }

                field("What are we working on?", hint: submittedFocusItems.isEmpty ? "Optional" : "\(submittedFocusItems.filter(\.isCompleted).count)/\(submittedFocusItems.count)") {
                    TrainingFocusComposer(items: $focusItems, allowsCompletion: isPast, goals: pickableGoals)
                }

                field(isPast ? "Who was there" : "Invite friends", hint: "\(invited.count) picked") {
                    SessionInviteRail(title: isPast ? "Who was there" : "Invite friends", people: mm.invitees, invited: $invited)
                }

                if !isPast {
                    field("Who can join") {
                        MMTabs(items: [MMTabItem("friends", "Invited people"), MMTabItem("link", "Anyone with link")], selection: $privacy)
                        if privacy == Privacy.link.rawValue {
                            Text("Friends can see this upcoming plan in Activity and join. Others can join using your invitation link.")
                                .mmFont(.body, 14).foregroundStyle(MMColor.textSecondary).padding(.top, MMSpace.s4)
                        }
                        if mm.isLive {
                            Text("Create the session, then share its invitation link.")
                                .mmFont(.body, 14).foregroundStyle(MMColor.textSecondary).padding(.top, 12)
                        } else {
                        HStack(spacing: 12) {
                            if let link {
                                MMIcon("link", size: 18, color: MMColor.accent)
                                Text("matmonkeys.app/s/\(link)").mmFont(.mono, 14, .semibold, lineHeight: 1).foregroundStyle(MMColor.ink900)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                MMButton("Copy", variant: .soft, size: .sm, iconLeft: "copy") { mm.showToast("Invite link copied", .success) }
                            } else {
                                Text(privacy == Privacy.link.rawValue
                                     ? "Anyone with a Mat Monkey account can accept an invitation from the link."
                                     : "People you follow can receive an invitation.")
                                    .mmFont(.body, 14).foregroundStyle(MMColor.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                MMButton("Get link", variant: .secondary, size: .sm, iconLeft: "link") {
                                    withAnimation(MMMotion.easeOut()) { link = "k3x9q" }
                                }
                            }
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(MMColor.white))
                        .mmOutline(radius: 18)
                        .padding(.top, 12)
                        }
                    }
                }
                Color.clear.frame(height: 24)
            }
            .disabled(mm.busy || submitting || completedCount > 0)
        } footer: {
            VStack(spacing: 10) {
                if completedCount > 0 && !submitting {
                    Text("\(completedCount) of \(requests.count) sessions created. Retry to create the rest, or close to keep the sessions already created.")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                }
                MMButton(buttonTitle, size: .lg, iconLeft: isPast ? "camera" : "send", fullWidth: true) { submit() }
                    .disabled(!TrainingFocusTree.isValid(submittedFocusItems) || mm.busy || submitting || selectionCount == 0 || !timeIsLoggable || (mm.isLive && gym.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
        .onAppear {
            refreshCalendar()
            if gym.isEmpty { gym = mm.me.gym }
        }
        .onChange(of: dateSelection.pastDate) { fitPastTime() }
        .onChange(of: mode) { fitPastTime() }
        .onChange(of: recurrence) { _, value in dateSelection.setRepeating(value != nil) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshCalendar() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshCalendar() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in refreshCalendar() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refreshCalendar() }
    }

    private var repeatRow: some View {
        Button { showingRepeat = true } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 12) {
                    MMIcon("repeat-2", size: 22)
                    Text("Repeat").mmFont(.display, 17, .bold)
                    Spacer(minLength: 8)
                    Text(recurrence?.frequency.title ?? "Doesn't repeat").mmFont(.body, 15, .semibold)
                    MMIcon("chevron-right", size: 18)
                }
                .frame(minHeight: 44)
                if let recurrence, let start = dateSelection.sortedSelectedDates.first {
                    Text(repeatSummary(recurrence, start: start))
                        .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                        .padding(.leading, 34)
                }
            }
            .foregroundStyle(MMColor.textPrimary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Repeat training")
        .accessibilityValue(recurrence?.frequency.title ?? "Doesn't repeat")
        .mmSheet(isPresented: $showingRepeat, title: "Repeat training") {
            SessionRepeatOptions(recurrence: $recurrence,
                                 start: dateSelection.sortedSelectedDates.first ?? dateSelection.today,
                                 calendar: calendar) { showingRepeat = false }
        }
    }

    private func repeatSummary(_ recurrence: SessionRecurrence, start: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE"
        let weekday = formatter.string(from: start)
        let end: String
        if let endsOn = recurrence.endsOn {
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            end = "Until \(formatter.string(from: endsOn))"
        } else { end = "No end date" }
        return "\(weekday)s at \(time) · \(end)"
    }

    /// Picking today moves a time that hasn't happened yet back to one that has.
    private func fitPastTime() {
        guard let limit = pastTimeLimit else { return }
        time = SessionTimeChoices.fit(time, latest: limit, calendar: calendar)
    }

    private var submittedFocusItems: [TrainingFocus] {
        TrainingFocusTree.optionalOutline(focusItems)
    }

    @discardableResult
    private func refreshCalendar() -> Bool {
        // Once a request has started, retries must keep its original dates.
        guard !submitting, completedCount == 0 else { return false }
        return dateSelection.refresh()
    }

    private func submit() {
        guard !submitting, !mm.busy else { return }
        if completedCount == 0 {
            guard !refreshCalendar() else {
                mm.showToast("The calendar changed. Check your dates and try again.")
                return
            }
            let dates = isPast ? [dateSelection.pastDate] : dateSelection.sortedSelectedDates
            let draft = SessionDraft(
                title: name.trimmingCharacters(in: .whitespacesAndNewlines), day: "", date: 0, month: "",
                time: time, gym: gym, note: note, invited: invited,
                privacy: Privacy(rawValue: privacy) ?? .friends, past: isPast, focusItems: submittedFocusItems,
                recurrence: isPast ? nil : recurrence
            )
            let scheduled = draft.scheduled(on: dates, calendar: calendar)
            if !isPast, recurrence != nil {
                guard let start = scheduled.first?.startsAt, start > Date() else {
                    mm.showToast("Choose a future date and time for repeating training.")
                    return
                }
                if let end = recurrence?.endsOn, calendar.startOfDay(for: end) < calendar.startOfDay(for: start) {
                    mm.showToast("The end date must be on or after the first training.")
                    return
                }
            }
            if isPast, let start = scheduled.first?.startsAt, start > Date() {
                mm.showToast("Pick a time that already happened.")
                return
            }
            // Reuse request keys when retrying unchanged input, including a lost response.
            if requests.map(\.draft) != scheduled { requests = scheduled.map { SessionCreationRequest(draft: $0) } }
        }
        guard !requests.isEmpty else { return }
        submitting = true
        Task {
            await mm.createSessions(requests)
            submitting = false
        }
    }

    private func field<Content: View>(_ label: String, hint: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        SessionFormField(label, hint: hint, content: content)
    }
}

/// Settings live in a sheet so the planning form only gains one unboxed row.
private struct SessionRepeatOptions: View {
    @Binding var recurrence: SessionRecurrence?
    let start: Date
    let calendar: Calendar
    let close: () -> Void
    @State private var frequency = 0
    @State private var hasEnd = false
    @State private var end = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            option("Doesn't repeat", value: 0)
            ForEach(SessionRecurrence.Frequency.allCases, id: \.rawValue) { choice in
                option(choice.title, value: choice.rawValue)
            }
            if frequency != 0 {
                Divider()
                Toggle("End on a date", isOn: $hasEnd)
                    .mmFont(.body, 15).tint(MMColor.accent)
                if hasEnd {
                    DatePicker("Last training", selection: $end,
                               in: calendar.startOfDay(for: start)..., displayedComponents: .date)
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, calendar.timeZone)
                        .tint(MMColor.accent)
                }
                Text("One invitation covers the series. Accepting joins every future training. You can decline or delete one date, or stop all future repeats from Training.")
                    .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
            }
            MMButton("Done", fullWidth: true) {
                recurrence = SessionRecurrence.Frequency(rawValue: frequency).map {
                    SessionRecurrence(frequency: $0, endsOn: hasEnd ? max(end, calendar.startOfDay(for: start)) : nil)
                }
                close()
            }
        }
        .onAppear {
            frequency = recurrence?.frequency.rawValue ?? 0
            hasEnd = recurrence?.endsOn != nil
            end = max(recurrence?.endsOn ?? calendar.date(byAdding: .month, value: 3, to: start) ?? start,
                      calendar.startOfDay(for: start))
        }
    }

    private func option(_ title: String, value: Int) -> some View {
        Button { frequency = value } label: {
            HStack {
                Text(title).mmFont(.body, 16, .semibold)
                Spacer()
                if frequency == value { MMIcon("check", size: 20, color: MMColor.accent) }
            }
            .foregroundStyle(MMColor.textPrimary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(frequency == value ? .isSelected : [])
    }
}

/// Shared friend rail and search used by both creation and editing.
struct SessionInviteRail: View {
    @Environment(AppModel.self) private var mm
    let title: String
    let people: [Person]
    @Binding var invited: [String]
    @State private var invitePicker: InvitePickerMode?
    private static let railLimit = 8

    var body: some View {
        inviteRail
            .sheet(item: $invitePicker) { mode in
                InviteFriendsSheet(title: title, people: people, streaks: inviteeStreaks,
                                   focusSearch: mode == .search, invited: $invited)
            }
    }

    private var inviteeStreaks: [String: Int] {
        Dictionary(people.map { ($0.id, mm.friendship($0.id)?.streak ?? 0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Streak friends first (longest streak first), then whoever you trained with most recently, then A–Z.
    private var rankedInvitees: [Person] {
        let streaks = inviteeStreaks
        let sessions = mm.completedSessions.enumerated().sorted { a, b in
            switch (a.element.startsAt, b.element.startsAt) {
            case let (x?, y?): return x > y
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return a.offset < b.offset
            }
        }
        var lastTrained: [String: Int] = [:]
        for (rank, entry) in sessions.enumerated() {
            for id in entry.element.going where lastTrained[id] == nil { lastTrained[id] = rank }
        }
        return people.sorted { a, b in
            let sa = streaks[a.id] ?? 0, sb = streaks[b.id] ?? 0
            if sa != sb { return sa > sb }
            let ra = lastTrained[a.id] ?? .max, rb = lastTrained[b.id] ?? .max
            if ra != rb { return ra < rb }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    /// One sideways row, so the section keeps the same height however many friends you have.
    /// Friends picked from the sheet join the front of the row so they stay visible.
    @ViewBuilder private var inviteRail: some View {
        let ranked = rankedInvitees
        if ranked.isEmpty {
            Text("Follow friends to invite them here.")
                .mmFont(.body, 14).foregroundStyle(MMColor.textTertiary)
        } else {
            let base = Array(ranked.prefix(Self.railLimit))
            let baseIDs = Set(base.map(\.id))
            let extras = invited.filter { !baseIDs.contains($0) }.map { mm.person($0) }
            let shownIDs = baseIDs.union(extras.map(\.id))
            let hidden = ranked.filter { !shownIDs.contains($0.id) }.count
            let showsMore = ranked.count > Self.railLimit
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 8) {
                    if showsMore {
                        railTile("Search", accessibility: "Search friends") {
                            invitePicker = .search
                        } glyph: {
                            MMIcon("search", size: 20, color: MMColor.textSecondary)
                        }
                    }
                    ForEach(extras + base) { p in friendPick(p) }
                    if showsMore {
                        railTile("See all", accessibility: "See all \(ranked.count) friends") {
                            invitePicker = .all
                        } glyph: {
                            if hidden > 0 {
                                Text("+\(hidden)").mmFont(.display, 16, lineHeight: 1).foregroundStyle(MMColor.textSecondary)
                            } else {
                                MMIcon("users", size: 20, color: MMColor.textSecondary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 4)
            }
            .padding(.horizontal, -16)
        }
    }

    private func railTile<Glyph: View>(_ label: String, accessibility: String, action: @escaping () -> Void, @ViewBuilder glyph: () -> Glyph) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                glyph()
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(MMColor.surfaceSunken))
                Text(label).mmFont(.body, 13, .medium, lineHeight: 1).foregroundStyle(MMColor.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 64)
        }
        .buttonStyle(MMPressStyle(scale: 0.95))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(.isButton)
    }

    private func friendPick(_ p: Person) -> some View {
        let on = invited.contains(p.id)
        let streak = mm.friendship(p.id)?.streak ?? 0
        return Button {
            withAnimation(MMMotion.bounce()) {
                if on { invited.removeAll { $0 == p.id } } else { invited.append(p.id) }
            }
        } label: {
            VStack(spacing: 6) {
                MMAvatar(name: p.name, photo: p.photo, size: 52)
                    .background {
                        Circle().fill(MMColor.accent).padding(-5.5)
                            .overlay(Circle().fill(MMColor.bgApp).padding(-3))
                            .opacity(on ? 1 : 0)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if on {
                            MMIcon("check", size: 14, weight: .bold, color: .white)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(MMColor.accent))
                                .background(Circle().fill(MMColor.bgApp).padding(-3))
                                .offset(x: 3, y: 3)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if !on && streak > 0 {
                            HStack(spacing: 2) {
                                MMIcon("flame", size: 11, filled: true, color: MMColor.flame500)
                                Text("\(streak)").mmFont(.body, 11, .bold, lineHeight: 1).foregroundStyle(MMColor.flameInk)
                            }
                            .padding(.horizontal, 6)
                            .frame(height: 22)
                            .background(Capsule().fill(MMColor.flame100))
                            .background(Capsule().fill(MMColor.bgApp).padding(-2))
                            .offset(x: 6, y: -4)
                        }
                    }
                    .scaleEffect(on ? 1.04 : 1)
                Text(p.firstName).mmFont(.body, 13, on ? .bold : .medium, lineHeight: 1).foregroundStyle(MMColor.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: 64)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private enum InvitePickerMode: String, Identifiable {
    case search, all
    var id: String { rawValue }
}

/// Every friend in one A–Z list, with search. Picks apply straight away to the planning form.
private struct InviteFriendsSheet: View {
    let title: String
    let people: [Person]
    let streaks: [String: Int]
    let focusSearch: Bool
    @Binding var invited: [String]

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var needle: String {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return q.hasPrefix("@") ? String(q.dropFirst()) : q
    }

    private var results: [Person] {
        let sorted = people.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let n = needle
        guard !n.isEmpty else { return sorted }
        return sorted.filter { p in
            p.name.lowercased().split(whereSeparator: \.isWhitespace).contains { $0.hasPrefix(n) }
                || p.username.lowercased().hasPrefix(n)
        }
    }

    private var picked: [Person] {
        invited.compactMap { id in people.first { $0.id == id } }
    }

    private var listLabel: String {
        let n = results.count
        if needle.isEmpty { return n == 1 ? "1 friend" : "\(n) friends" }
        return n == 1 ? "1 match" : "\(n) matches"
    }

    private var doneTitle: String {
        switch picked.count {
        case 0: return "Done"
        case 1: return "Add \(picked[0].firstName)"
        default: return "Add \(picked.count) friends"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title).mmFont(.display, 18).foregroundStyle(MMColor.ink900)
                HStack {
                    MMIconButton("x", label: "Close") { dismiss() }
                    Spacer()
                }
            }
            .frame(minHeight: 54)
            .padding(.horizontal, 6)
            .padding(.top, 10)

            MMTextField(placeholder: "Search your friends", text: $query, iconLeft: "search", autoFocus: focusSearch)
                .padding(.horizontal, 16)

            if !picked.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(picked) { p in pickedChip(p) }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 12)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if results.isEmpty {
                        VStack(spacing: 6) {
                            Text(people.isEmpty ? "No friends yet" : "No friends by that name")
                                .mmFont(.display, 18).foregroundStyle(MMColor.ink900)
                            Text("Only people who follow you show up here. Have them scan your code first.")
                                .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        Text(listLabel)
                            .mmFont(.body, 13, .semibold, lineHeight: 1).foregroundStyle(MMColor.textTertiary)
                            .padding(.top, 16).padding(.bottom, 4)
                        ForEach(results) { p in row(p) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)

            MMButton(doneTitle, size: .lg, fullWidth: true) { dismiss() }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
        }
        .background(MMColor.white)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .presentationBackground(MMColor.white)
    }

    private func toggle(_ id: String) {
        withAnimation(MMMotion.bounce()) {
            if invited.contains(id) { invited.removeAll { $0 == id } } else { invited.append(id) }
        }
    }

    private func pickedChip(_ p: Person) -> some View {
        Button { toggle(p.id) } label: {
            HStack(spacing: 6) {
                MMAvatar(name: p.name, photo: p.photo, size: 24)
                Text(p.firstName).mmFont(.body, 13, .semibold, lineHeight: 1).lineLimit(1)
                MMIcon("x", size: 14, weight: .bold, color: MMColor.paper)
            }
            .foregroundStyle(MMColor.paper)
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .frame(height: 32)
            .background(Capsule().fill(MMColor.ink900))
        }
        .buttonStyle(MMPressStyle(scale: 0.95))
        .frame(minHeight: MMLayout.tapTarget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Remove \(p.name)")
        .accessibilityAddTraits(.isButton)
    }

    private func row(_ p: Person) -> some View {
        let on = invited.contains(p.id)
        let streak = streaks[p.id] ?? 0
        return Button { toggle(p.id) } label: {
            HStack(spacing: 12) {
                MMAvatar(name: p.name, photo: p.photo, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).mmFont(.display, 16, lineHeight: 1.25).foregroundStyle(MMColor.ink900)
                        .lineLimit(1).truncationMode(.tail)
                    HStack(spacing: 4) {
                        if streak > 0 {
                            MMIcon("flame", size: 13, filled: true, color: MMColor.flame500)
                            Text("\(streak)-week streak together")
                        } else if !p.username.isEmpty {
                            Text("@\(p.username)")
                        } else if !p.gym.isEmpty {
                            Text(p.gym)
                        }
                    }
                    .mmFont(.body, 13, lineHeight: 1.3)
                    .foregroundStyle(MMColor.textTertiary)
                    .lineLimit(1)
                }
                Spacer(minLength: 8)
                ZStack {
                    Circle().strokeBorder(MMColor.controlBorder, lineWidth: 1.5).opacity(on ? 0 : 1)
                    Circle().fill(MMColor.accent).opacity(on ? 1 : 0)
                    MMIcon("check", size: 14, weight: .bold, color: .white)
                        .opacity(on ? 1 : 0)
                        .scaleEffect(on ? 1 : 0.5)
                }
                .frame(width: 24, height: 24)
                .animation(MMMotion.bounce(), value: on)
            }
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(streak > 0 ? "\(p.name), \(streak)-week streak" : p.name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Session calendar

/// Compact date picker for planning and logging. Collapsed it shows two
/// Monday-to-Sunday weeks (like streak weeks); the grab handle opens the whole
/// month. Upcoming picks any number of days ahead; past picks one day back.
/// Today has a coral ring and picked days fill ink.
struct SessionMonthCalendar: View {
    @Binding var selection: SessionDaySelection
    var mode: SessionDaySelection.Mode

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    private var expanded: Bool { selection.window(mode).isExpanded }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(selection.title(mode))
                    .mmFont(.display, 18, tracking: -0.02, lineHeight: 1)
                    .foregroundStyle(MMColor.ink900)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                pageButton(forward: false)
                pageButton(forward: true)
            }
            .padding(.leading, 8)

            HStack(spacing: 0) {
                ForEach(Array(selection.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .mmFont(.body, 13, .semibold, lineHeight: 1)
                        .foregroundStyle(MMColor.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 8)
            .accessibilityHidden(true)

            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(selection.visibleGrid(mode).enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 44).accessibilityHidden(true)
                    }
                }
            }

            if let elsewhere = selection.elsewhereSummary(mode) {
                MMMeta(elsewhere)
                    .padding(.top, 10)
                    .padding(.leading, 8)
            }

            expandHandle
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .mmCardSurface()
        .sensoryFeedback(.selection, trigger: selection.selectedDates)
        .sensoryFeedback(.selection, trigger: selection.pastDate)
    }

    private func pageButton(forward: Bool) -> some View {
        let enabled = forward ? selection.canPageForward(mode) : selection.canPageBack(mode)
        let unit = expanded ? "month" : "two weeks"
        return MMIconButton(forward ? "chevron-right" : "chevron-left", iconSize: 18,
                            label: forward ? "Next \(unit)" : "Previous \(unit)") {
            withAnimation(MMMotion.easeOut(MMMotion.fast)) { selection.page(mode, forward: forward) }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
    }

    /// Grab handle: tap to show the whole month, tap again for two weeks.
    private var expandHandle: some View {
        Button {
            withAnimation(MMMotion.easeOut()) { selection.setExpanded(!expanded, mode: mode) }
        } label: {
            Capsule()
                .fill(MMColor.ink200)
                .frame(width: 36, height: 4)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle(scale: 0.9))
        .accessibilityLabel(expanded ? "Show two weeks" : "Show whole month")
    }

    private func dayCell(_ day: Date) -> some View {
        let enabled = selection.isPickable(day, mode: mode)
        let on = selection.isSelected(day, mode: mode)
        let isToday = selection.calendar.isDate(day, inSameDayAs: selection.today)
        return Button {
            withAnimation(MMMotion.bounce(MMMotion.fast)) { selection.pick(day, mode: mode) }
        } label: {
            Text("\(selection.calendar.component(.day, from: day))")
                .mmFont(.body, 16, on ? .semibold : .regular, lineHeight: 1)
                .foregroundStyle(on ? MMColor.paper : enabled ? MMColor.ink900 : MMColor.textDisabled)
                .frame(width: 40, height: 40)
                .overlay(alignment: .top) {
                    if let marker = selection.monthMarker(for: day, mode: mode) {
                        Text(marker.uppercased())
                            .mmFont(.body, 9, .bold, lineHeight: 1)
                            .foregroundStyle(on ? MMColor.ink300 : MMColor.coral700)
                            .offset(y: -3)
                    }
                }
                .background {
                    if on {
                        Circle().fill(MMColor.ink900)
                    } else if isToday {
                        Circle().strokeBorder(MMColor.accent, lineWidth: 1.5)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(MMPressStyle(scale: 0.9, bounce: true))
        .disabled(!enabled)
        .accessibilityLabel(selection.accessibilityLabel(for: day))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}


/// Identical field labels, hints and gutters in the creation and edit forms.
struct SessionFormField<Content: View>: View {
    let label: String
    let hint: String?
    let content: Content

    init(_ label: String, hint: String? = nil, @ViewBuilder content: () -> Content) {
        self.label = label
        self.hint = hint
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(label).mmFont(.display, 16).foregroundStyle(MMColor.ink900)
                Spacer()
                if let hint { MMMeta(hint) }
            }
            .padding(.bottom, 10)
            content
        }
        .padding(.horizontal, 16)
        .padding(.top, 22)
    }
}

struct SessionTitleField: View {
    @Binding var title: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            TextField("Session title", text: $title)
                .mmFont(.display, 30, tracking: -0.035, lineHeight: 1.1)
                .foregroundStyle(MMColor.ink900)
                .tint(MMColor.accent)
                .focused($focused)
                .accessibilityLabel("Session title")
            if !title.isEmpty {
                Button {
                    title = ""
                    focused = true
                } label: {
                    MMIcon("x", size: 16, color: MMColor.textTertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear session title")
            }
        }
    }
}

/// Preset chips and the same custom-time wheel in both forms.
struct SessionTimeChoices: View {
    @Binding var time: String
    var calendar: Calendar
    /// When set (logging today), times after this can't be picked.
    var latest: Date? = nil
    /// Preset chips; sessions use the standard set.
    var presets: [String]? = nil
    @State private var customTime = false
    @State private var chosenTime = Date()
    private static let times = ["6:30 AM", "12:15 PM", "6:00 PM", "7:30 PM"]

    private var formatter: DateFormatter { Self.makeFormatter(calendar) }

    private static func makeFormatter(_ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "h:mm a"
        return formatter
    }

    private var options: [String] {
        var seen = Set<String>()
        return ((presets ?? Self.times) + [time]).filter { seen.insert($0).inserted }
    }

    /// Minutes after midnight for "h:mm a", or nil if it doesn't parse.
    private static func minutes(_ time: String, calendar: Calendar) -> Int? {
        guard let clock = makeFormatter(calendar).date(from: time) else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: clock)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private static func minutes(of date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    static func isAllowed(_ time: String, latest: Date?, calendar: Calendar) -> Bool {
        guard let latest else { return true }
        guard let value = minutes(time, calendar: calendar) else { return false }
        return value <= minutes(of: latest, calendar: calendar)
    }

    /// Keeps `time` if it already passed; otherwise the latest preset that has,
    /// or now rounded down to the quarter hour.
    static func fit(_ time: String, latest: Date, calendar: Calendar) -> String {
        if isAllowed(time, latest: latest, calendar: calendar) { return time }
        if let preset = times.last(where: { isAllowed($0, latest: latest, calendar: calendar) }) { return preset }
        let now = minutes(of: latest, calendar: calendar) / 15 * 15
        let start = calendar.startOfDay(for: latest)
        let rounded = calendar.date(bySettingHour: now / 60, minute: now % 60, second: 0, of: start) ?? latest
        return makeFormatter(calendar).string(from: rounded)
    }

    var body: some View {
        MMFlowLayout(spacing: 8, lineSpacing: 8) {
            ForEach(options, id: \.self) { t in
                MMTag(t, selected: time == t, size: .sm) { time = t }
                    .disabled(!Self.isAllowed(t, latest: latest, calendar: calendar))
            }
            MMTag("Other", icon: "clock", size: .sm) {
                chosenTime = todayAt(time)
                customTime = true
            }
        }
        .mmSheet(isPresented: $customTime, title: "Choose a time") {
            Group {
                if let latest {
                    DatePicker("Time", selection: $chosenTime, in: ...latest, displayedComponents: .hourAndMinute)
                } else {
                    DatePicker("Time", selection: $chosenTime, displayedComponents: .hourAndMinute)
                }
            }
            .datePickerStyle(.wheel)
            .labelsHidden()
        } actions: {
            MMButton("Use this time", fullWidth: true) {
                time = formatter.string(from: latest.map { min(chosenTime, $0) } ?? chosenTime)
                customTime = false
            }
        }
    }

    /// The picked clock time on today's date, so it can be capped at `latest`.
    private func todayAt(_ time: String) -> Date {
        let now = Date()
        guard let value = Self.minutes(time, calendar: calendar),
              let date = calendar.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: now) else { return latest ?? now }
        return latest.map { min(date, $0) } ?? date
    }
}
