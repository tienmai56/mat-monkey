import SwiftUI
import UIKit

/// Compatibility state on the full session page when an older server has no details.
private struct LegacyTrainingInvitationCard: View {
    @Environment(AppModel.self) private var mm
    let invitation: TrainingInvitation
    @State private var showDecline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(mm.person(invitation.organizer).firstName) invited you to train")
                .mmFont(.display, 20, .bold).foregroundStyle(MMColor.textPrimary)
            let preview = [invitation.title, invitation.gym].compactMap { $0 }.joined(separator: " · ")
            Text(preview.isEmpty ? "You're invited to train." : preview)
                .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
            Text("Details aren't available yet. Try again later.")
                .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
            HStack(spacing: 8) {
                MMButton("Decline", variant: .secondary, size: .sm, fullWidth: true) { showDecline = true }
                MMButton("Accept", size: .sm, iconLeft: "check", fullWidth: true) { mm.rsvp(invitation.id, .going) }
            }
            .disabled(mm.busy)
        }
        .padding(16)
        .mmCardSurface(radius: 22)
        .declineInvitationSheet(isPresented: $showDecline, sessionID: invitation.id,
                                hostName: mm.person(invitation.organizer).firstName)
    }
}

/// Declining an invitation (or saying Can't make it) asks for an optional note the
/// organizer alone sees: "Note for Jamie", starter chips, then Decline.
private struct DeclineInvitationSheet: ViewModifier {
    @Environment(AppModel.self) private var mm
    @Binding var isPresented: Bool
    let sessionID: String
    let hostName: String
    var onDeclined: () -> Void

    @State private var note = ""
    @State private var declined = false

    private static let starters = ["Can't make the time", "Nursing an injury", "Next one for sure"]

    private var hasNote: Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func body(content: Content) -> some View {
        content
            .mmSheet(isPresented: $isPresented, title: "Note for \(hostName)") {
                VStack(alignment: .leading, spacing: MMSpace.s5) {
                    MMTextField(placeholder: "Anything \(hostName) should know?", text: $note,
                                hint: "Optional. Only \(hostName) sees it.", multiline: true, rows: 3)
                    MMFlowLayout(spacing: MMSpace.s4, lineSpacing: MMSpace.s4) {
                        ForEach(Self.starters, id: \.self) { starter in
                            MMTag(starter, selected: note.contains(starter), size: .sm) { add(starter) }
                                .accessibilityHint("Adds it to your note")
                        }
                    }
                }
            } actions: {
                MMButton(hasNote ? "Decline & send note" : "Decline", fullWidth: true) {
                    declined = true
                    mm.rsvp(sessionID, .declined, note: note)
                    isPresented = false
                }
                .disabled(mm.busy)
            }
            .onChange(of: note) { _, value in
                if value.count > AppModel.declineNoteLimit { note = String(value.prefix(AppModel.declineNoteLimit)) }
            }
            .onChange(of: isPresented) { _, open in
                if open {
                    note = ""
                    declined = false
                } else if declined {
                    declined = false
                    onDeclined()
                }
            }
    }

    /// A starter phrase lands at the end of the note, once.
    private func add(_ starter: String) {
        guard !note.contains(starter) else { return }
        let base = note.trimmingCharacters(in: .whitespacesAndNewlines)
        note = (base.isEmpty ? "" : base + " ") + starter + ". "
    }
}

extension View {
    fileprivate func declineInvitationSheet(isPresented: Binding<Bool>, sessionID: String, hostName: String,
                                            onDeclined: @escaping () -> Void = {}) -> some View {
        modifier(DeclineInvitationSheet(isPresented: isPresented, sessionID: sessionID, hostName: hostName, onDeclined: onDeclined))
    }
}

private struct UnavailableTrainingInvitationCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            Text("This invitation is no longer available.")
                .mmFont(.display, 20, .bold)
                .foregroundStyle(MMColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("It may have been deleted by the organizer, or the session is no longer open.")
                .mmFont(.body, 15, lineHeight: 1.45)
                .foregroundStyle(MMColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(MMSpace.s6)
        .mmCardSurface(radius: MMRadius.lg)
    }
}

/// Tab 2: upcoming and past training, using the same session tickets.
struct TrainingScreen: View {
    @Environment(AppModel.self) private var mm
    /// The hosted session being edited, or waiting for delete confirmation.
    @State private var editingSession: Session?
    @State private var deletingSession: Session?
    @State private var section = "upcoming"
    @State private var preparingShareID: String?
    @State private var shareTask: Task<Void, Never>?
    @State private var invitationShare: TrainingInvitationShare?
    @State private var memoryPhotoDraft: ParticipantPhotoDraft?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            training(now: context.date)
        }
        .sheet(item: $editingSession) { s in
            MatSessionEditorSheet(session: s, startsAt: mm.startDate(of: s))
        }
        .sheet(item: $memoryPhotoDraft) { draft in
            ParticipantPhotoComposer(draft: draft)
        }
        .onDisappear { shareTask?.cancel(); preparingShareID = nil }
        .sheet(item: $invitationShare, onDismiss: { preparingShareID = nil }) { share in
            TrainingInvitationShareSheet(share: share)
                .onAppear { preparingShareID = nil }
        }
        .confirmationDialog("Delete \(deletingSession?.title ?? "this session")?",
                            isPresented: Binding(get: { deletingSession != nil }, set: { if !$0 { deletingSession = nil } }),
                            titleVisibility: .visible, presenting: deletingSession) { s in
            Button("Delete session", role: .destructive) { mm.deleteSession(s.id) }
            if s.seriesID != nil {
                Button("Stop all future repeats", role: .destructive) { mm.stopRepeating(s.id) }
            }
            Button("Keep it", role: .cancel) {}
        } message: { s in
            Text(s.seriesID != nil
                 ? "Delete just this session, or stop every future training in this repeat schedule. Past training stays saved."
                 : s.people.count > 1 ? "It comes off everyone's schedule." : "It comes off your schedule.")
        }
    }

    private func training(now: Date) -> some View {
        let past = section == "past"
        let list = mm.trainingSessions(past: past, relativeTo: now).filter {
            $0.status(of: "me") != .invited && (!past || !mm.isRetiredTrainingCard($0, now: now))
        }
        let prepareIDs = past ? [] : Array(list.lazy.filter { $0.organizer == "me" && !self.mm.isCompleted($0) }.prefix(4).map(\.id))
        return MMScreen(tabPadding: true) {
            MMHeader(title: "Training", large: true, trailing: {
                MMHeaderActions()
            })

        } content: {
            MMTabs(items: [MMTabItem("upcoming", "Upcoming"), MMTabItem("past", "Past")], selection: $section)
                .padding(MMSpace.s6)
            if list.isEmpty {
                if past {
                    MMEmptyState(artwork: .plan, title: "Your past training",
                                 message: "Sessions show up here once their start time has passed. No photo needed.",
                                 actionTitle: "Log a past session", actionIcon: "history") {
                        mm.go(.create(past: true))
                    }
                } else {
                    EmptyTraining()
                }
            }
            if !list.isEmpty {
                if past {
                    MMEyebrow("Past training", topPadding: MMSpace.s4)
                }
                LazyVStack(spacing: 16) {
                    ForEach(list) { s in sessionCard(s, now: now) }
                }
                .padding(.horizontal, 16)
            }
        }
        .animation(MMMotion.easeOut(), value: list.map(\.id))
        .task(id: prepareIDs) {
            await withTaskGroup(of: Void.self) { group in
                for id in prepareIDs {
                    group.addTask { @MainActor in
                        guard !Task.isCancelled else { return }
                        await self.mm.prepareSessionInvitation(id)
                    }
                }
            }
        }
    }

    private func sessionCard(_ s: Session, now: Date) -> some View {
        let showsMenu = s.organizer == "me" && !mm.isCompleted(s)
        let canComplete = section == "past" && mm.canCompleteTraining(s, now: now)
        let canShareMemory = section == "past" && mm.canShareTrainingMemory(s, now: now)
        let canViewMemory = section == "past" && mm.canViewTrainingMemory(s, now: now)
        let canCheckIn = section == "past" && mm.canCheckInTraining(s, now: now)
        return VStack(alignment: .leading, spacing: 8) {
            SessionTicket(session: s, reservesMenuSpace: showsMenu,
                          completionStatus: section == "past" ? mm.trainingCompletionStatus(s) : nil,
                          onComplete: canComplete ? {
                              Task { await mm.completeTrainingAndContinue(s) }
                          } : nil,
                          onShareMemory: (canShareMemory || canViewMemory) ? {
                              if canViewMemory { Task { await mm.openTrainingMemory(s) } }
                              else if s.organizer == "me" { mm.go(.complete(id: s.id)) }
                              else { memoryPhotoDraft = ParticipantPhotoDraft(sessionID: s.id, replacingPhotoID: mm.findSession(s.id)?.sessionPhotos.first { $0.author == "me" }?.id) }
                          } : nil,
                          onCheckIn: canCheckIn ? { mm.go(.reflection(id: s.id, afterCompletion: false)) } : nil,
                          memoryShared: canViewMemory,
                          checkedIn: mm.reflection(forSession: s.id)?.checkIns.isEmpty == false,
                          onTap: { mm.go(.session(id: s.id)) })
                .overlay(alignment: .topTrailing) {
                    if showsMenu { sessionMenu(s) }
                }
            if preparingShareID == s.id { PreparingTrainingShare() }
        }
    }

    /// The host can share a private invitation link, edit or delete the plan.
    private func sessionMenu(_ s: Session) -> some View {
        Menu {
            if section == "upcoming" {
                if mm.isLive && s.organizer == "me" {
                    Button {
                        guard preparingShareID == nil, invitationShare == nil else { return }
                        preparingShareID = s.id
                        shareTask = Task {
                            let url = await mm.sessionInvitationURL(s.id)
                            guard !Task.isCancelled else { return }
                            if let url {
                                invitationShare = TrainingInvitationShare(url: url, title: "Training invitation")
                            } else { preparingShareID = nil }
                        }
                    } label: {
                        Label("Share session", image: "share-2")
                    }
                    .disabled(preparingShareID != nil || invitationShare != nil)
                }
            }
            if s.organizer == "me" && !mm.isCompleted(s) {
                Button { editingSession = s } label: { Label("Edit session", image: "pencil") }
                Button(role: .destructive) { deletingSession = s } label: { Label("Delete session", image: "trash-2") }
            }
        } label: {
            MMIcon("ellipsis", size: 20, color: MMColor.ink700)
                .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Options for \(s.title)")
        .simultaneousGesture(TapGesture().onEnded {
            Task { await mm.prepareSessionInvitation(s.id) }
        })
        .padding(.top, 2)
        .padding(.trailing, 2)
    }
}

private struct PreparingTrainingShare: View {
    var body: some View {
        HStack(spacing: MMSpace.s2) {
            ProgressView().tint(MMColor.textSecondary)
            Text("Preparing share…").mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TrainingInvitationShare: Identifiable {
    let url: URL
    let title: String
    var id: String { url.absoluteString }
}

/// Share the actual URL so receiving apps can fetch its Open Graph preview.
private struct TrainingInvitationShareSheet: UIViewControllerRepresentable {
    let share: TrainingInvitationShare
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [share.url], applicationActivities: nil)
        controller.setValue(share.title, forKey: "subject")
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Host-only editor. Additional times become independent sessions; partial saves can be retried.
private struct MatSessionEditorSheet: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.dismiss) private var dismiss
    let session: Session
    @State private var title: String
    @State private var startsAt: Date
    @State private var gym: String
    @State private var note: String
    @State private var focusItems: [TrainingFocus]
    @State private var guestIDs: Set<String>
    @State private var saving = false
    @State private var saveFailed = false
    @State private var additionalTimes: [SessionEditTime] = []
    @State private var requests: [SessionCreationRequest] = []
    @State private var originalSaved = false

    private struct SessionEditTime: Identifiable {
        let id = UUID()
        var date: Date
    }

    private var hasDuplicateTimes: Bool {
        let minutes = ([startsAt] + additionalTimes.map(\.date)).compactMap {
            Calendar.current.dateInterval(of: .minute, for: $0)?.start
        }
        return Set(minutes).count != minutes.count
    }

    private var saveTitle: String {
        if saving { return "Saving…" }
        if originalSaved { return "Retry remaining times" }
        return additionalTimes.isEmpty ? "Save changes" : "Save \(additionalTimes.count + 1) sessions"
    }

    init(session: Session, startsAt: Date) {
        self.session = session
        _title = State(initialValue: session.title)
        _startsAt = State(initialValue: startsAt)
        _gym = State(initialValue: session.gym)
        _note = State(initialValue: session.note ?? "")
        _focusItems = State(initialValue: session.focusItems.isEmpty ? [TrainingFocus()] : session.focusItems)
        _guestIDs = State(initialValue: Set(session.people.map(\.id).filter { $0 != session.organizer }))
    }

    private var canSave: Bool {
        !saving && !mm.busy && !hasDuplicateTimes
            && !gym.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && TrainingFocusTree.isValid(TrainingFocusTree.optionalOutline(focusItems))
    }

    private var guestOptions: [String] {
        let existing = session.people.map(\.id).filter { $0 != session.organizer }
        return existing + mm.invitees.map(\.id).filter { $0 != session.organizer && !existing.contains($0) }
    }

    private var invited: Binding<[String]> {
        Binding(get: { guestIDs.sorted() }, set: { guestIDs = Set($0) })
    }

    private var submittedFocusItems: [TrainingFocus] { TrainingFocusTree.optionalOutline(focusItems) }

    var body: some View {
        MMScreen {
            MMHeader(title: "Edit session", leading: {
                MMIconButton("x", label: "Close") { dismiss() }
                    .disabled(saving)
            })
        } content: {
            Group {
                SessionTitleField(title: $title)
                    .padding(.horizontal, 16)
                    .padding(.top, 18)
                scheduleFields
                SessionFormField("Location") {
                    MMPlaceSearchField(text: $gym)
                }
                SessionFormField("Description", hint: "Optional") {
                    MMTextField(placeholder: "Gi or no-gi? Bring anything?", text: $note, multiline: true, rows: 3)
                        .accessibilityLabel("Session description")
                }
                SessionFormField("What are we working on?", hint: submittedFocusItems.isEmpty ? "Optional" : "\(submittedFocusItems.filter(\.isCompleted).count)/\(submittedFocusItems.count)") {
                    TrainingFocusComposer(items: $focusItems, allowsCompletion: startsAt <= Date(),
                                          goals: mm.goals.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                }
                SessionFormField("Invite friends", hint: "\(guestIDs.count) picked") {
                    SessionInviteRail(title: "Invite friends", people: guestOptions.map { mm.person($0) }, invited: invited)
                    Text("Unselect a guest to remove them. Guests you keep retain their RSVP.")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                        .padding(.top, 10)
                }
                Color.clear.frame(height: 24)
            }
            .disabled(saving || originalSaved)
        } footer: {
            VStack(spacing: 10) {
                if saveFailed {
                    Text(originalSaved
                         ? "Session updated. \(mm.createdCount(for: requests)) of \(requests.count) additional sessions saved. Retry to save the rest, or close to keep what's saved."
                         : "Couldn't save your changes. Try again, or reopen the session to get its latest details.")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                }
                MMButton(saveTitle, size: .lg, fullWidth: true) { save() }
                    .disabled(!canSave)
            }
        }
        .background(MMColor.bgApp)
        .interactiveDismissDisabled(saving)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .presentationBackground(MMColor.bgApp)
    }

    private var scheduleFields: some View {
        VStack(spacing: 0) {
            SessionFormField("When", hint: "1 selected") {
                SessionEditSchedule(date: $startsAt, locked: saving || originalSaved)
            }
            ForEach($additionalTimes) { $time in
                SessionFormField("Additional session") {
                    HStack {
                        MMMeta("Creates a separate session")
                        Spacer()
                        MMIconButton("x", label: "Remove time") {
                            additionalTimes.removeAll { $0.id == time.id }
                        }
                    }
                    SessionEditSchedule(date: $time.date, locked: saving || originalSaved)
                }
            }
            VStack(alignment: .leading, spacing: MMSpace.s4) {
                MMButton("Add another time", variant: .ghost, size: .sm, iconLeft: "plus") {
                    let last = additionalTimes.last?.date ?? startsAt
                    let next = Calendar.current.date(byAdding: .hour, value: 1, to: last) ?? last
                    additionalTimes.append(SessionEditTime(date: next))
                }
                Text("The first time updates this session. Each added time creates a separate session with the same details and guest list.")
                    .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                if hasDuplicateTimes {
                    Text("Choose a different date or time for each session.")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
    }

    private func save() {
        guard canSave else { return }
        saving = true
        saveFailed = false
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { title = SessionDraft.defaultTitle }
        if !originalSaved {
            let draft = SessionDraft(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                     day: "", date: 0, month: "", time: "", gym: gym.trimmingCharacters(in: .whitespacesAndNewlines),
                                     note: note.trimmingCharacters(in: .whitespacesAndNewlines), invited: guestIDs.sorted(),
                                     privacy: session.privacy, past: false,
                                     focusItems: TrainingFocusTree.optionalOutline(focusItems))
            requests = draft.scheduled(at: additionalTimes.map(\.date)).map { SessionCreationRequest(draft: $0) }
        }
        Task {
            if !originalSaved {
                let saved = await mm.editSession(session.id, title: title, startsAt: startsAt, gym: gym, note: note,
                                                 focusItems: TrainingFocusTree.optionalOutline(focusItems), guestIDs: guestIDs)
                guard saved else {
                    saving = false
                    saveFailed = true
                    return
                }
                originalSaved = true
            }
            let saved: Bool
            if requests.isEmpty { saved = true }
            else { saved = await mm.createSessions(requests, presentingResult: false) }
            saving = false
            if saved {
                mm.showToast(requests.isEmpty ? "Session updated" : "\(requests.count + 1) sessions saved", .success)
                dismiss()
            } else { saveFailed = true }
        }
    }

}

/// The creation calendar and time chips, prefilled with one existing session.
private struct SessionEditSchedule: View {
    @Environment(\.scenePhase) private var scenePhase
    @Binding var date: Date
    let locked: Bool
    @State private var selection: SessionDaySelection

    init(date: Binding<Date>, locked: Bool) {
        _date = date
        self.locked = locked
        _selection = State(initialValue: SessionDaySelection(editing: date.wrappedValue))
    }

    private var time: Binding<String> {
        Binding(get: {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = selection.calendar
            formatter.timeZone = selection.calendar.timeZone
            formatter.dateFormat = "h:mm a"
            return formatter.string(from: date)
        }, set: { value in
            guard !locked else { return }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = selection.calendar
            formatter.timeZone = selection.calendar.timeZone
            formatter.dateFormat = "h:mm a"
            guard let clock = formatter.date(from: value) else { return }
            let parts = selection.calendar.dateComponents([.hour, .minute], from: clock)
            if let updated = selection.calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: date) {
                date = updated
            }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SessionMonthCalendar(selection: $selection, mode: .upcoming)
            SessionTimeChoices(time: time, calendar: selection.calendar)
                .padding(.top, 10)
        }
        .onChange(of: selection.selectedDates) { _, days in
            guard !locked, let day = days.first else { return }
            let parts = selection.calendar.dateComponents([.hour, .minute, .second], from: date)
            if let updated = selection.calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0,
                                                      second: parts.second ?? 0, of: day) {
                date = updated
            }
        }
        .onAppear { refreshCalendar() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshCalendar() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshCalendar() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in refreshCalendar() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refreshCalendar() }
    }

    private func refreshCalendar() {
        guard !locked else { return }
        selection.refresh()
    }
}

/// The next session is an invitation, not a missing-data error.
private struct EmptyTraining: View {
    @Environment(AppModel.self) private var mm

    var body: some View {
        MMEmptyState(artwork: .plan, title: "Summon\nyour crew",
                     message: "Pick a day. Bring your people.\nThe rounds will follow.",
                     actionTitle: "Plan a training session", actionIcon: "plus",
                     secondaryTitle: "Already trained? Log it", secondaryIcon: "history",
                     secondaryAction: { mm.go(.create(past: true)) }) {
            mm.go(.create())
        }
    }
}

// MARK: - Session detail

enum SessionDetailSectionVisibility {
    static func showsFocus(hasFocus: Bool, isOrganizer: Bool, isCompleted: Bool) -> Bool {
        hasFocus || (isOrganizer && !isCompleted)
    }

    static func showsMedia(for session: Session, isCompleted: Bool) -> Bool {
        !isCompleted || !session.sessionPhotos.isEmpty
    }
}

struct SessionDetailScreen: View {
    @Environment(AppModel.self) private var mm
    let id: String
    var initialFocus: SessionDetailFocus? = nil

    @State private var showAdd = false
    @State private var showDeleteSession = false
    @State private var deletingSession = false
    @State private var editingSession: Session?
    @State private var picked: Set<String> = []
    @State private var showFocusEditor = false
    @State private var focusDraft: [TrainingFocus] = []
    @State private var photoDraft: ParticipantPhotoDraft?
    @State private var preparingShare = false
    @State private var shareTask: Task<Void, Never>?
    @State private var invitationShare: TrainingInvitationShare?
    @State private var removingPhoto: SessionPhoto?
    @State private var removing = false
    @State private var invitationChecked = false
    @State private var showDecline = false
    private var pickableGoals: [MatGoal] {
        mm.goals.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        Group {
            if shouldCheckInvitation && !invitationChecked {
                checkingInvitation
            } else {
                sessionContent
            }
        }
        .task(id: id) {
            guard shouldCheckInvitation else {
                invitationChecked = true
                return
            }
            await mm.refreshTrainingInvitation(id)
            invitationChecked = true
        }
    }

    private var shouldCheckInvitation: Bool {
        mm.isLive && (mm.pendingTrainingInvitations.contains { $0.id == id } || mm.findSession(id) == nil)
    }

    private var checkingInvitation: some View {
        MMScreen {
            MMHeader(title: "Training invitation", leading: {
                MMIconButton("chevron-left", label: "Back") { mm.back() }
            })
        } content: {
            HStack(spacing: MMSpace.s4) {
                ProgressView().tint(MMColor.accent)
                Text("Checking invitation…")
                    .mmFont(.body, 15)
                    .foregroundStyle(MMColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, MMSpace.s6)
        }
    }

    @ViewBuilder
    private var sessionContent: some View {
        if let invitation = mm.pendingTrainingInvitations.first(where: { $0.id == id }), let session = invitation.details {
            detail(session)
        } else if let invitation = mm.pendingTrainingInvitations.first(where: { $0.id == id }) {
            MMScreen {
                MMHeader(title: "Training invitation", leading: {
                    MMIconButton("chevron-left", label: "Back") { mm.back() }
                })
            } content: {
                LegacyTrainingInvitationCard(invitation: invitation).padding(.horizontal, 16)
            }
        } else if let s = mm.findSession(id) {
            detail(s)
        } else {
            MMScreen {
                MMHeader(title: "Training", leading: {
                    MMIconButton("chevron-left", label: "Back") { mm.back() }
                })
            } content: {
                UnavailableTrainingInvitationCard()
                    .padding(.horizontal, MMSpace.s6)
            }
        }
    }

    private func detail(_ s: Session) -> some View {
        ScrollViewReader { proxy in
            sessionDetail(s)
                .onChange(of: scrollTarget(in: s), initial: true) { _, target in
                    if let target { proxy.scrollTo(target, anchor: .top) }
                }
        }
    }

    private func scrollTarget(in session: Session) -> SessionDetailFocus? {
        guard session.organizer == "me", let initialFocus else { return nil }
        guard case let .attendee(id) = initialFocus,
              session.people.contains(where: { $0.id == id }) else { return .guestList }
        // Keep the organizer visible when the reply is directly below them.
        if session.people.first(where: { $0.id != session.organizer })?.id == id {
            return .guestList
        }
        return .attendee(id)
    }

    private func sessionDetail(_ s: Session) -> some View {
        let isOrganizer = s.organizer == "me"
        let completed = mm.isCompleted(s) || s.people.contains { $0.id == "me" && $0.attended }
        let hasFocus = !TrainingFocusTree.optionalOutline(s.focusItems).isEmpty
        let mine = s.status(of: "me")
        // Organizer first, everyone else in invite order.
        let rows = s.people.filter { $0.id == s.organizer } + s.people.filter { $0.id != s.organizer }
        let addable = mm.invitees.map(\.id).filter { fid in s.status(of: fid) == nil }
        return MMScreen {
            MMHeader(title: mine == .invited ? "Training invitation" : "", leading: {
                MMIconButton("chevron-left", label: "Back") { mm.back() }
            }, trailing: {
                if isOrganizer && completed {
                    Menu {
                        if mm.canShareMemory(for: s) {
                            Button { mm.go(.complete(id: s.id)) } label: { Label("Share a memory", image: "camera") }
                        }
                        Button { shareInvitation(s) } label: { Label("Share session link", image: "share-2") }
                            .disabled(preparingShare || invitationShare != nil)
                        Button(role: .destructive) { showDeleteSession = true } label: {
                            Label("Delete session", image: "trash-2")
                        }
                        .disabled(deletingSession)
                    } label: {
                        MMIcon("ellipsis", size: 20)
                            .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Session options")
                } else if isOrganizer {
                    HStack(spacing: MMSpace.s2) {
                        if mm.trainingSessions(past: true).contains(where: { $0.id == s.id }) {
                            MMIconButton("trash-2", label: "Delete planned session") { showDeleteSession = true }
                                .disabled(deletingSession)
                        }
                        MMButton("Edit session", variant: .ghost, size: .sm, iconLeft: "pencil") { editingSession = s }
                        MMIconButton("share-2", label: "Share session") { shareInvitation(s) }
                            .disabled(preparingShare || invitationShare != nil)
                    }
                }
            })
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if preparingShare { PreparingTrainingShare().padding(.bottom, MMSpace.s2) }
                SessionTicket(session: s, big: true)
                VStack(spacing: 0) {
                    infoRow(icon: "map-pin", text: s.gym, divider: true)
                    infoRow(icon: "clock", text: "\(s.day), \(s.month) \(s.date) · \(s.time)", divider: true)
                    if s.seriesID != nil {
                        infoRow(icon: "repeat-2", text: "Recurring training", divider: true)
                    }
                    infoRow(icon: s.privacy == .link ? "globe" : "lock",
                            text: s.privacy == .link ? "Anyone with the link (Mat Monkey account required)" : "Friends only",
                            divider: false)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .mmCardSurface(radius: 22)
                .padding(.top, 14)
                if let note = s.note {
                    Text("“\(note)”").mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.ink700)
                        .padding(.horizontal, 4)
                        .padding(.top, 14)
                }
                if SessionDetailSectionVisibility.showsFocus(
                    hasFocus: hasFocus,
                    isOrganizer: isOrganizer,
                    isCompleted: completed
                ) {
                    HStack {
                        Text("What we're working on").mmFont(.display, 18)
                        Spacer()
                        if isOrganizer {
                            MMIconButton("pencil", label: "Edit session focus") {
                                focusDraft = s.focusItems
                                showFocusEditor = true
                            }
                        }
                    }
                    .padding(.top, MMSpace.s6)
                    if hasFocus {
                        TrainingSessionFocusChecklist(session: s)
                            .padding(.top, MMSpace.s4)
                    } else {
                        MMButton("Add a focus", variant: .secondary, iconLeft: "plus", fullWidth: true) {
                            focusDraft = []
                            showFocusEditor = true
                        }
                        .padding(.top, MMSpace.s4)
                    }
                }
                if completed && mm.canReflect(on: s) {
                    privateReflection(s)
                        .padding(.top, MMLayout.sectionGap)
                }
                if mine != .invited && SessionDetailSectionVisibility.showsMedia(for: s, isCompleted: completed) {
                    sessionPhotos(s)
                        .padding(.top, MMSpace.s9)
                }
                Text("Who's coming").mmFont(.display, 18)
                    .padding(.top, MMSpace.s9)
                    .padding(.bottom, 10)
                    .id(SessionDetailFocus.guestList)
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                        AttendeeRow(session: s, attendee: row, canRemove: isOrganizer && row.id != "me",
                                    showsDeclineNote: isOrganizer, divider: i < rows.count - 1)
                            .id(SessionDetailFocus.attendee(row.id))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .mmCardSurface(radius: 22)
                .animation(MMMotion.bounce(), value: rows.map(\.id))
                let notes = isOrganizer ? rows.filter { $0.status == .declined && $0.declineNote != nil } : []
                if !notes.isEmpty {
                    HStack(spacing: 6) {
                        MMIcon("lock", size: 14, color: MMColor.textTertiary)
                        Text(notes.count == 1 ? "Only you can see \(mm.person(notes[0].id).firstName)'s note." : "Only you can see these notes.")
                            .mmFont(.body, 13, lineHeight: 1.3)
                            .foregroundStyle(MMColor.textTertiary)
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 10)
                }
                Color.clear.frame(height: 16)
            }
            .padding(.horizontal, 16)
        } footer: {
            if completed {
                VStack(spacing: 8) {
                    MMBadge("Completed", variant: .success, dot: true)
                    if mm.canShareMemory(for: s) {
                        MMButton("Share a memory", variant: .secondary, iconLeft: "camera", fullWidth: true) {
                            mm.go(.complete(id: s.id))
                        }
                    } else if !isOrganizer && s.people.contains(where: { $0.id == "me" && $0.attended }) {
                        if mm.canPostParticipantPhoto(s) {
                            let hasPhoto = s.sessionPhotos.contains { $0.author == "me" }
                            if !hasPhoto {
                                Text("One photo per person, per session.")
                                    .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                            }
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: MMSpace.s4) { guestPhotoActions(hasPhoto: hasPhoto, session: s) }
                                VStack(spacing: MMSpace.s4) { guestPhotoActions(hasPhoto: hasPhoto, session: s) }
                            }
                        } else {
                            Text("\(mm.person(s.organizer).firstName) can share a photo from this session.")
                                .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                                .multilineTextAlignment(.center)
                            MMButton("I didn't attend", variant: .secondary) {
                                Task { await mm.removeOwnTrainingAttendance(s) }
                            }
                        }
                    }
                }
            } else if isOrganizer {
                VStack(spacing: 10) {
                    let photoReady = mm.isReadyToShare(s.id)
                    let canComplete = mm.canCompleteTraining(s)
                    MMButton(canComplete ? "Complete session" : "Take a photo", variant: .secondary, size: .lg,
                             iconLeft: canComplete ? "check" : "camera", fullWidth: true) {
                        if canComplete { Task { await mm.completeTrainingAndContinue(s) } }
                        else { mm.go(.complete(id: s.id)) }
                    }
                    .disabled(mm.busy || (!canComplete && !photoReady))
                    if !photoReady && !canComplete {
                        Text("Available after your session")
                            .mmFont(.body, 12)
                            .foregroundStyle(MMColor.textTertiary)
                            .multilineTextAlignment(.center)
                    }
                    HStack(spacing: 8) {
                        MMButton("Add people", variant: .secondary, iconLeft: "user-plus", fullWidth: true) {
                            picked = []
                            showAdd = true
                        }
                        MMButton("Copy link", variant: .soft, iconLeft: "link", fullWidth: true) { mm.copySessionLink(s.id) }
                    }
                }
            } else if mine == .invited || mine == .declined {
                HStack(spacing: 8) {
                    if mine == .invited {
                        MMButton("Decline", variant: .secondary, fullWidth: true) { showDecline = true }
                    } else {
                        MMBadge("Declined", variant: .neutral)
                    }
                    MMButton("Accept", iconLeft: "check", fullWidth: true) { mm.rsvp(s.id, .going) }
                }
                .disabled(mm.busy)
            } else if mine == .going {
                HStack(spacing: 8) {
                    MMBadge("You're going", variant: .success, dot: true, height: 34, fontSize: 14, paddingX: 14)
                    MMButton("Can't make it", variant: .ghost, size: .sm) { showDecline = true }
                }
                .frame(maxWidth: .infinity)
            } else if s.privacy == .link && mm.startDate(of: s) > Date() {
                MMButton("Join session", iconLeft: "check", fullWidth: true) { mm.rsvp(s.id, .going) }
            }
        }
        .sheet(item: $editingSession) { session in
            MatSessionEditorSheet(session: session, startsAt: mm.startDate(of: session))
        }
        .declineInvitationSheet(isPresented: $showDecline, sessionID: s.id,
                                hostName: mm.person(s.organizer).firstName) { mm.back() }
        .sheet(item: $photoDraft) { draft in
            ParticipantPhotoComposer(draft: draft)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(MMRadius.xl)
                .presentationBackground(MMColor.bgApp)
        }
        .task(id: s.id) { await mm.prepareSessionInvitation(s.id) }
        .onDisappear { shareTask?.cancel(); preparingShare = false }
        .sheet(item: $invitationShare, onDismiss: { preparingShare = false }) { share in
            TrainingInvitationShareSheet(share: share)
                .onAppear { preparingShare = false }
        }
        .confirmationDialog(mm.isCompleted(s) ? "Delete completed session?" : "Delete planned session?",
                            isPresented: $showDeleteSession, titleVisibility: .visible) {
            Button("Delete session", role: .destructive) {
                deletingSession = true
                if mm.isCompleted(s) {
                    Task {
                        let deleted = await mm.deleteCompletedSession(s.id)
                        deletingSession = false
                        if deleted { mm.back() }
                    }
                } else {
                    mm.deleteSession(s.id) { deleted in
                        deletingSession = false
                        if deleted { mm.back() }
                    }
                }
            }
            Button("Keep session", role: .cancel) {}
        } message: {
            if mm.isCompleted(s) {
                Text("This permanently deletes the session and everyone's photos, videos, comments and shared memory. It also removes this session from training history and streaks. This can't be undone.")
            } else {
                Text(s.people.count > 1
                     ? "This planned session comes off everyone's schedule. Other sessions in a repeat schedule stay saved."
                     : "This planned session comes off your schedule. Other sessions in a repeat schedule stay saved.")
            }
        }
        .confirmationDialog("Remove your photo?", isPresented: Binding(get: { removingPhoto != nil }, set: { if !$0 { removingPhoto = nil } }),
                            titleVisibility: .visible, presenting: removingPhoto) { photo in
            Button("Remove photo", role: .destructive) {
                removing = true
                Task {
                    let saved = await mm.removeParticipantPhoto(id, photoID: photo.id)
                    removing = false
                    if !saved { mm.showToast("Couldn't remove your photo. Reopen the session and try again.", .danger) }
                }
            }
            Button("Keep photo", role: .cancel) {}
        } message: { _ in Text("Your training attendance stays recorded.") }
        .sheet(isPresented: $showFocusEditor) {
            ScrollView {
                MMDialogBody(title: "What are we working on?",
                             onClose: { showFocusEditor = false }) {
                    TrainingFocusComposer(items: $focusDraft, allowsCompletion: completed || mm.isReadyToShare(s.id), goals: pickableGoals)
                } actions: {
                    EmptyView()
                }
                .padding(MMSpace.s7)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                MMButton("Save focus plan", fullWidth: true) {
                    if let runtime = mm.runtime {
                        Task { if await runtime.saveFocus(s.id, TrainingFocusTree.optionalOutline(focusDraft)) { showFocusEditor = false } }
                    } else if mm.updateSessionFocus(s.id, TrainingFocusTree.optionalOutline(focusDraft)) { showFocusEditor = false }
                }
                .disabled(!TrainingFocusTree.isValid(TrainingFocusTree.optionalOutline(focusDraft)))
                .padding(MMSpace.s6)
                .background(MMColor.bgApp)
            }
            .background(MMColor.bgApp)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(MMRadius.xl)
            .presentationBackground(MMColor.bgApp)
        }
        .mmSheet(isPresented: $showAdd, title: "Add people", description: "They're added straight to the session.") {
            VStack(alignment: .leading, spacing: 14) {
                if addable.isEmpty {
                    Text("All your friends are already in.").mmFont(.body, 15).foregroundStyle(MMColor.textTertiary)
                }
                ForEach(addable, id: \.self) { fid in
                    let p = mm.person(fid)
                    HStack(spacing: 12) {
                        MMAvatar(name: p.name, size: 36)
                        Text(p.name).mmFont(.body, 15, .semibold).foregroundStyle(MMColor.textPrimary)
                            .mmMonkey(p.monkey, size: 18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        MMCheckbox(isOn: Binding(
                            get: { picked.contains(fid) },
                            set: { on in if on { picked.insert(fid) } else { picked.remove(fid) } }
                        ))
                    }
                }
            }
        } actions: {
            MMButton(picked.isEmpty ? "Add" : "Add \(picked.count)", fullWidth: true) {
                let ids = addable.filter { picked.contains($0) }
                showAdd = false
                mm.addParticipants(s.id, ids)
            }
            .disabled(picked.isEmpty)
        }
    }

    private func shareInvitation(_ session: Session) {
        guard !preparingShare, invitationShare == nil else { return }
        preparingShare = true
        shareTask = Task {
            let url = await mm.sessionInvitationURL(session.id)
            guard !Task.isCancelled else { return }
            if let url { invitationShare = TrainingInvitationShare(url: url, title: "Training invitation") }
            else { preparingShare = false }
        }
    }

    private func privateReflection(_ session: Session) -> some View {
        let reflection = mm.reflection(forSession: session.id)
        return Button {
            mm.go(.reflection(id: session.id, afterCompletion: false))
        } label: {
            VStack(alignment: .leading, spacing: MMSpace.s5) {
                HStack {
                    Text("Bad habits")
                        .mmFont(.display, 18)
                        .foregroundStyle(MMColor.textPrimary)
                    Spacer()
                    if reflection == nil { MMMeta("Check in") }
                    MMIcon("chevron-right", size: 17, color: MMColor.textTertiary)
                }
                if let reflection {
                    ForEach(reflection.checkIns) { check in
                        HStack(alignment: .firstTextBaseline, spacing: MMSpace.s5) {
                            Text(mm.badHabits.first { $0.id == check.habitID }?.title ?? "Bad habit")
                                .mmFont(.body, 15, .medium, lineHeight: 1.2)
                                .foregroundStyle(MMColor.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            MMBadge(check.outcome.title, variant: check.outcome.badgeVariant)
                                .fixedSize()
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if !reflection.note.isEmpty {
                        Text(reflection.note)
                            .mmFont(.body, 15, lineHeight: 1.45)
                            .foregroundStyle(MMColor.textSecondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: MMLayout.tapTarget, alignment: .leading)
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle())
        .accessibilityHint("Only you can see this reflection")
    }

    private func sessionPhotos(_ session: Session) -> some View {
        let photos = session.sessionPhotos
        return VStack(alignment: .leading, spacing: MMSpace.s4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Photos & videos").mmFont(.display, 18)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                MMMeta(photos.isEmpty ? "None yet" : photos.count == 1 ? "1 item" : "\(photos.count) items")
            }
            if photos.isEmpty {
                HStack(spacing: MMSpace.s5) {
                    SessionPhotoReminderArtwork()
                    Text("Post-roll photos land here.")
                        .mmFont(.display, 18)
                        .foregroundStyle(MMColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 128)
            } else {
                VStack(spacing: MMSpace.s8) {
                    ForEach(photos) { photo in
                        VStack(alignment: .leading, spacing: MMSpace.s4) {
                            Group {
                                if let source = photo.source { MMSessionMediaTile(source: source, height: 240, radius: MMRadius.md) }
                                else { MMPhotoTile(photo: nil, height: 240, radius: MMRadius.md) }
                            }
                            .accessibilityLabel("Session photo from \(mm.person(photo.author).name)")
                            HStack(spacing: MMSpace.s4) {
                                PersonProfileButton(person: mm.person(photo.author)) {
                                    MMMeta(mm.person(photo.author).name + (photo.author == "me" ? " (you)" : ""))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                if photo.author == "me" && (session.organizer != "me" || !session.usesMediaGallery) && mm.canPostParticipantPhoto(session) {
                                    Menu {
                                        Button {
                                            photoDraft = ParticipantPhotoDraft(sessionID: id, replacingPhotoID: photo.id)
                                        } label: { Label("Replace photo", image: "repeat-2") }
                                        Button(role: .destructive) { removingPhoto = photo } label: { Label("Remove photo", image: "trash-2") }
                                    } label: {
                                        MMIcon("ellipsis", size: 20)
                                            .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                                            .contentShape(Rectangle())
                                    }
                                    .accessibilityLabel("Your photo options")
                                    .disabled(removing || mm.busy)
                                }
                            }
                            .frame(minHeight: MMLayout.tapTarget)
                            if mm.photoCommentsAvailable || !mm.isLive {
                                SessionPhotoComments(photo: photo, host: session.organizer)
                            } else if !photo.comment.isEmpty {
                                Text(photo.comment).mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func guestPhotoActions(hasPhoto: Bool, session: Session) -> some View {
        if !hasPhoto {
            MMButton("Add photo", iconLeft: "camera") {
                photoDraft = ParticipantPhotoDraft(sessionID: id, replacingPhotoID: nil)
            }
            .disabled(mm.busy || removing)
        }
        MMButton("I didn't attend", variant: .secondary) {
            Task { await mm.removeOwnTrainingAttendance(session) }
        }
        .disabled(mm.busy || removing)
    }

    private func infoRow(icon: String, text: String, divider: Bool) -> some View {
        HStack(spacing: 12) {
            MMIcon(icon, size: 18, color: MMColor.textTertiary)
            Text(text).mmFont(.body, 15, .medium).foregroundStyle(MMColor.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            if divider { Rectangle().fill(MMColor.borderSubtle).frame(height: 1) }
        }
    }
}

/// A decorative photo reminder, kept separate from the session's photo action.
private struct SessionPhotoReminderArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase: CaseIterable { case hidden, peek, click, nod, hold }

    var body: some View {
        Group {
            if reduceMotion {
                scene(.hold)
            } else {
                PhaseAnimator(Phase.allCases) { phase in
                    scene(phase)
                } animation: { phase in
                    switch phase {
                    case .hidden: MMMotion.easeOut(0.4).delay(1)
                    case .peek: MMMotion.bounce(MMMotion.slow).delay(0.7)
                    case .click: MMMotion.easeOut(0.08).delay(0.6)
                    case .nod: MMMotion.bounce().delay(0.1)
                    case .hold: MMMotion.easeOut().delay(0.4)
                    }
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func scene(_ phase: Phase) -> some View {
        let out = phase != .hidden
        let click = phase == .click
        return ZStack(alignment: .topLeading) {
            Image("SilverbackMark")
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 50)
                .rotationEffect(.degrees(out ? (phase == .nod ? 20 : 12) : 0), anchor: .bottomLeading)
                .offset(x: out ? 49 : 13, y: out ? 6 : 34)
            RoundedRectangle(cornerRadius: MMRadius.xs, style: .continuous)
                .fill(MMColor.surfaceSunken)
                .frame(width: 56, height: 47)
                .overlay {
                    MMIcon("camera", size: 23, color: MMColor.textTertiary)
                        .scaleEffect(click ? 0.86 : 1)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: MMRadius.xs, style: .continuous)
                        .fill(MMColor.surfaceCard)
                        .opacity(click ? 0.95 : 0)
                }
                .padding(MMSpace.s3)
                .padding(.bottom, MMSpace.s4)
                .background(MMColor.surfaceCard, in: RoundedRectangle(cornerRadius: MMRadius.sm, style: .continuous))
                .mmShadowCard()
                .rotationEffect(.degrees(click ? -6 : -9))
                .offset(x: 10, y: 34)
        }
        .frame(width: 104, height: 112, alignment: .topLeading)
    }
}

private struct AttendeeRow: View {
    @Environment(AppModel.self) private var mm
    let session: Session
    let attendee: Attendee
    let canRemove: Bool
    /// The organizer sees the note a guest left when declining.
    var showsDeclineNote = false
    let divider: Bool

    @State private var joined = false

    var body: some View {
        let p = mm.person(attendee.id)
        let badge = attendee.status.badge
        let isFresh = mm.fresh == session.id + attendee.id
        VStack(alignment: .leading, spacing: MMSpace.s4) {
            HStack(spacing: 12) {
                PersonProfileButton(person: p) {
                    HStack(spacing: 12) {
                        MMAvatar(name: p.name, photo: p.photo, size: 40, belt: p.belt, ring: .white)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(attendee.id == "me" ? "You" : p.name).mmFont(.body, 15, .bold).foregroundStyle(MMColor.textPrimary)
                                .mmMonkey(p.monkey, size: 18)
                            Text(attendee.id == session.organizer ? "Organizer" : p.gym).mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                MMBadge(badge.label, variant: badge.variant)
                    .contentTransition(.opacity)
                if canRemove {
                    MMIconButton("x", size: 32, label: "Remove \(p.name)") { mm.removeParticipant(session.id, attendee.id) }
                }
            }
            if showsDeclineNote, attendee.status == .declined, let note = attendee.declineNote {
                HStack(alignment: .top, spacing: MMSpace.s4) {
                    MMIcon("message-circle", size: 16, color: MMColor.textTertiary)
                        .padding(.top, 2)
                    Text("“\(note)”")
                        .mmFont(.body, 14, lineHeight: 1.4)
                        .foregroundStyle(MMColor.ink700)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous).fill(MMColor.surfaceSunken))
                // Aligned under the name: 40pt avatar + 12pt gap.
                .padding(.leading, 52)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(p.firstName)'s note: \(note)")
            }
        }
        .padding(.vertical, 10)
        .background(isFresh && !joined ? MMColor.mint100 : Color.clear)
        .scaleEffect(isFresh && !joined ? 0.96 : 1)
        .overlay(alignment: .bottom) {
            if divider { Rectangle().fill(MMColor.borderSubtle).frame(height: 1) }
        }
        .onChange(of: isFresh, initial: true) { _, nowFresh in
            guard nowFresh else { return }
            joined = false
            withAnimation(MMMotion.bounce(0.6).delay(0.05)) { joined = true }
        }
    }
}
