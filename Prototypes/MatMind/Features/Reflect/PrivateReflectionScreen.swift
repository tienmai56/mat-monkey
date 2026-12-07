import SwiftUI

/// Private reflection is deliberately separate from CompleteScreen: nothing typed
/// here is copied into the public caption.
struct PrivateReflectionScreen: View {
    @Environment(AppModel.self) private var mm
    let id: String
    let afterCompletion: Bool

    @State private var outcomes: [String: BadHabitOutcome] = [:]
    @State private var originalOutcomes: [String: BadHabitOutcome] = [:]
    @State private var newHabits: [BadHabit] = []
    @State private var addingHabit = false
    @State private var habitTitle = ""
    @State private var loaded = false
    @State private var saving = false

    private var habits: [BadHabit] { mm.badHabits + newHabits }

    var body: some View {
        if let session = mm.findSession(id) {
            MMScreen {
                MMHeader(title: "Bad habits", leading: {
                    MMIconButton("x", label: "Close") { mm.back() }
                        .disabled(saving)
                })
            } content: {
                VStack(alignment: .leading, spacing: 0) {
                    sessionHeading(session)
                    patternTracking
                        .padding(.top, MMLayout.sectionGap)
                    Color.clear.frame(height: MMSpace.s8)
                }
                .padding(.horizontal, MMLayout.gutter)
            } footer: {
                MMButton(primaryTitle, size: .lg, fullWidth: true) {
                    Task { await save() }
                }
                .disabled(saving || mm.busy)
            }
            .onAppear { loadReflection() }
        } else {
            MMColor.bgApp.ignoresSafeArea().toolbar(.hidden, for: .navigationBar)
        }
    }

    private var primaryTitle: String {
        guard afterCompletion else { return "Save check-in" }
        return hasCheckInChanges ? "Save & continue" : "Skip habit tracking"
    }

    private var hasCheckInChanges: Bool {
        outcomes != originalOutcomes
            || !newHabits.isEmpty || !habitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sessionHeading(_ session: Session) -> some View {
        VStack(alignment: .leading, spacing: MMSpace.s4) {
            HStack(spacing: MMSpace.s4) {
                MMBadge("Session complete", variant: .success, dot: true)
                MMMeta("\(session.day), \(session.month) \(session.date)")
            }
            Text(session.title)
                .mmFont(.display, 24, tracking: -0.03, lineHeight: 1.1)
                .foregroundStyle(MMColor.textPrimary)
            HStack(spacing: MMSpace.s3) {
                MMIcon("lock", size: 14, color: MMColor.textTertiary)
                Text(afterCompletion ? "Only you · Optional" : "Only you")
                    .mmFont(.body, 13, .medium, lineHeight: 1)
                    .foregroundStyle(MMColor.textTertiary)
            }
        }
        .padding(.top, MMSpace.s4)
    }

    private var patternTracking: some View {
        VStack(alignment: .leading, spacing: MMSpace.s7) {
            if habits.isEmpty {
                VStack(spacing: MMSpace.s5) {
                    PeekABooCardArtwork(techniques: true)
                        .scaleEffect(0.82)
                        .frame(height: 128)
                        .accessibilityHidden(true)
                    Text("Track a bad habit you want to fix")
                        .mmFont(.display, 16, lineHeight: 1.15)
                        .foregroundStyle(MMColor.textPrimary)
                        .multilineTextAlignment(.center)
                    Text("Check it after training. Track your progress in Stats.")
                        .mmFont(.body, 13, lineHeight: 1.35)
                        .foregroundStyle(MMColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    let labels = ForEach(BadHabitOutcome.checkInChoices, id: \.self) { outcome in
                        MMTag(outcome.title, size: .sm, fill: outcome.chipFill)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: MMSpace.s3) { labels }
                        VStack(spacing: MMSpace.s3) { labels }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .frame(maxWidth: .infinity)
            } else {
                ForEach(habits) { habit in
                    habitRow(habit)
                }
            }

            if addingHabit {
                inlineHabitField
            } else {
                ReflectionTextAction("Add a bad habit", icon: "plus") {
                    withAnimation(MMMotion.easeOut()) { addingHabit = true }
                }
                .frame(maxWidth: .infinity, alignment: habits.isEmpty ? .center : .leading)
            }
        }
    }

    private func habitRow(_ habit: BadHabit) -> some View {
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            Text(habit.title)
                .mmFont(.display, 16, lineHeight: 1.2)
                .foregroundStyle(MMColor.textPrimary)
            HabitOutcomeChoices(selection: $outcomes[habit.id])
        }
    }

    private var inlineHabitField: some View {
        HStack(alignment: .bottom, spacing: MMSpace.s4) {
            MMTextField(placeholder: "Habit you want to fix", text: $habitTitle, autoFocus: addingHabit,
                        onSubmit: commitHabit)
            Button("Add", action: commitHabit)
                .mmFont(.body, 14, .bold, lineHeight: 1)
                .foregroundStyle(MMColor.coral700)
                .frame(minWidth: MMLayout.tapTarget, minHeight: 50)
                .buttonStyle(.plain)
                .disabled(habitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func loadReflection() {
        guard !loaded else { return }
        loaded = true
        guard let reflection = mm.reflection(forSession: id) else { return }
        outcomes = Dictionary(uniqueKeysWithValues: reflection.checkIns.map { ($0.habitID, $0.outcome) })
        originalOutcomes = outcomes
    }

    private func commitHabit() {
        let title = habitTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty,
              !habits.contains(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame }) else { return }
        newHabits.append(BadHabit(id: UUID().uuidString.lowercased(), title: title, createdAt: Date()))
        habitTitle = ""
        addingHabit = false
    }

    @MainActor
    private func save() async {
        guard !saving else { return }
        guard hasCheckInChanges else {
            mm.finishHabitCheckIn(id, afterCompletion: afterCompletion)
            return
        }
        var pendingHabits = newHabits
        let pendingTitle = habitTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pendingTitle.isEmpty,
           !habits.contains(where: { $0.title.caseInsensitiveCompare(pendingTitle) == .orderedSame }) {
            pendingHabits.append(BadHabit(id: UUID().uuidString.lowercased(), title: pendingTitle, createdAt: Date()))
            newHabits = pendingHabits
            habitTitle = ""
        }
        let existing = mm.reflection(forSession: id)
        let mustWrite = existing?.checkIns.isEmpty == false || !outcomes.isEmpty || !pendingHabits.isEmpty
        saving = true
        let saved: Bool
        if mustWrite {
            saved = await mm.savePrivateReflection(sessionID: id, note: existing?.note ?? "",
                                                    outcomes: outcomes, newHabits: pendingHabits)
        } else {
            saved = true
        }
        saving = false
        guard saved else {
            mm.showToast("Couldn't save reflection. Try again.", .danger)
            return
        }
        mm.finishHabitCheckIn(id, afterCompletion: afterCompletion)
    }
}

/// Chronological history only: no scores or performance analytics.
struct BadHabitDetailScreen: View {
    @State private var confirmingDeletion = false
    // The model removes the habit before the navigation pop finishes.
    @State private var deletionSnapshot: (habit: BadHabit, entries: [HabitSessionEntry])?
    @Environment(AppModel.self) private var mm
    let id: String

    var body: some View {
        if let habit = deletionSnapshot?.habit ?? mm.badHabits.first(where: { $0.id == id }) {
            let entries = deletionSnapshot?.entries ?? mm.habitSessionHistory(habit)
            MMScreen {
                MMHeader(title: "Bad habit", leading: {
                    MMIconButton("chevron-left", label: "Back") { mm.back() }
                }, trailing: {
                    if mm.badHabitRemovalAvailable {
                        MMIconButton("trash-2", label: "Delete bad habit") { confirmingDeletion = true }
                            .disabled(deletionSnapshot != nil || mm.busy)
                    }
                })
            } content: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(habit.title)
                        .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.08)
                        .foregroundStyle(MMColor.textPrimary)
                        .padding(.top, MMSpace.s4)
                    if entries.isEmpty {
                        Text("No check-ins yet")
                            .mmFont(.body, 15)
                            .foregroundStyle(MMColor.textSecondary)
                            .padding(.top, MMLayout.sectionGap)
                    } else {
                        let tracked = entries.filter { $0.outcome != .untracked }
                        if !tracked.isEmpty {
                            pattern(tracked)
                                .padding(.top, MMSpace.s7)
                        }
                        MMEyebrow("Session history", topPadding: MMLayout.sectionGap)
                            .padding(.horizontal, -MMLayout.gutter)
                        VStack(alignment: .leading, spacing: MMSpace.s7) {
                            ForEach(entries) { entry in
                                sessionRow(entry)
                            }
                        }
                    }
                    Color.clear.frame(height: MMSpace.s8)
                }
                .padding(.horizontal, MMLayout.gutter)
            }
            .confirmationDialog("Delete “\(habit.title)”?", isPresented: $confirmingDeletion, titleVisibility: .visible) {
                Button("Delete bad habit", role: .destructive) {
                    Task { await removeHabit(habit, entries: entries) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes the habit and all its check-ins.")
            }
        } else {
            MMColor.bgApp.ignoresSafeArea().toolbar(.hidden, for: .navigationBar)
        }
    }

    @MainActor
    private func removeHabit(_ habit: BadHabit, entries: [HabitSessionEntry]) async {
        guard deletionSnapshot == nil else { return }
        deletionSnapshot = (habit, entries)
        guard await mm.deleteBadHabit(id) else {
            deletionSnapshot = nil
            mm.showToast("Couldn’t delete the habit. Try again.", .danger)
            return
        }
        if mm.path.last == .badHabit(id: id) { mm.back() }
        mm.showToast("Bad habit deleted", .success)
    }

    private func pattern(_ entries: [HabitSessionEntry]) -> some View {
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            MMFlowLayout(spacing: MMSpace.s3, lineSpacing: MMSpace.s3) {
                ForEach(Array(entries.prefix(24).reversed())) { entry in
                    entry.outcome.mark(RoundedRectangle(cornerRadius: MMRadius.xs, style: .continuous))
                        .frame(width: 26, height: 34)
                        .accessibilityLabel(entry.outcome.title)
                }
            }
            HabitOutcomeLegend()
        }
    }

    private func sessionRow(_ entry: HabitSessionEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: MMSpace.s5) {
            VStack(alignment: .leading, spacing: MMSpace.s2) {
                Text(entry.title)
                    .mmFont(.body, 15, .medium, lineHeight: 1.2)
                    .foregroundStyle(MMColor.textPrimary)
                Text(entry.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .mmFont(.body, 13, lineHeight: 1.2)
                    .foregroundStyle(MMColor.textTertiary)
            }
            Spacer(minLength: MMSpace.s4)
            HStack(spacing: MMSpace.s3) {
                entry.outcome.mark(Circle()).frame(width: 7, height: 7)
                Text(entry.outcome.title)
                    .mmFont(.body, 14, .semibold, lineHeight: 1)
                    .foregroundStyle(MMColor.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct HabitOutcomeChoices: View {
    @Binding var selection: BadHabitOutcome?

    var body: some View {
        MMFlowLayout(spacing: MMSpace.s4, lineSpacing: MMSpace.s4) {
            ForEach(BadHabitOutcome.checkInChoices, id: \.self) { outcome in
                MMTag(outcome.title, selected: selection == outcome, fill: outcome.chipFill) {
                    withAnimation(MMMotion.easeOut(MMMotion.fast)) {
                        selection = selection == outcome ? nil : outcome
                    }
                }
                .accessibilityAddTraits(selection == outcome ? .isSelected : [])
            }
        }
    }
}

struct ReflectionTextAction: View {
    let title: String
    let icon: String?
    let action: () -> Void

    init(_ title: String, icon: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: MMSpace.s3) {
                if let icon { MMIcon(icon, size: 16, weight: .bold) }
                Text(title).mmFont(.body, 14, .bold, lineHeight: 1)
            }
            .foregroundStyle(MMColor.coral700)
            .frame(minHeight: MMLayout.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PatternProgressCard: View {
    @Environment(AppModel.self) private var mm
    let habit: BadHabit
    let action: () -> Void

    var body: some View {
        let entries = mm.habitSessionHistory(habit)
        let tracked = entries.filter { $0.outcome != .untracked }
        let countLabel = "\(tracked.count) of \(entries.count) \(entries.count == 1 ? "session" : "sessions") tracked"
        Button(action: action) {
            VStack(alignment: .leading, spacing: MMSpace.s5) {
                HStack(alignment: .firstTextBaseline, spacing: MMSpace.s4) {
                    Text(habit.title)
                        .mmFont(.display, 18, lineHeight: 1.2)
                        .foregroundStyle(MMColor.textPrimary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: MMSpace.s4)
                    MMIcon("chevron-right", size: 18, color: MMColor.textTertiary)
                }
                if entries.isEmpty {
                    MMMeta("No check-ins yet")
                } else {
                    if !tracked.isEmpty {
                        MMFlowLayout(spacing: MMSpace.s3, lineSpacing: MMSpace.s3) {
                            ForEach(Array(tracked.prefix(18).reversed())) { entry in
                                entry.outcome.mark(RoundedRectangle(cornerRadius: MMRadius.xs, style: .continuous))
                                    .frame(width: 24, height: 30)
                            }
                        }
                    }
                    MMMeta(countLabel)
                }
            }
            .padding(MMSpace.s6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .mmCardSurface(radius: MMRadius.lg)
        }
        .buttonStyle(MMPressStyle())
        .accessibilityLabel("\(habit.title), \(entries.isEmpty ? "No check-ins yet" : countLabel)")
    }
}

extension BadHabitOutcome {
    var badgeVariant: MMBadgeVariant {
        switch self {
        case .didAgain: .danger
        case .caughtMyself: .success
        case .untracked: .white
        }
    }

    var chipFill: Color { badgeVariant.colors.bg }

    func mark<S: InsettableShape>(_ shape: S) -> some View {
        shape.fill(color).overlay {
            if self == .untracked { shape.strokeBorder(MMColor.controlBorder, lineWidth: 1) }
        }
    }

    private var color: Color {
        switch self {
        case .didAgain: MMColor.danger500
        case .caughtMyself: MMColor.mint500
        case .untracked: MMColor.white
        }
    }
}

struct HabitOutcomeLegend: View {
    var body: some View {
        MMFlowLayout(spacing: MMSpace.s6, lineSpacing: MMSpace.s3) {
            ForEach(BadHabitOutcome.checkInChoices, id: \.self) { outcome in
                HStack(spacing: MMSpace.s3) {
                    outcome.mark(Circle()).frame(width: 7, height: 7)
                    Text(outcome.title)
                        .mmFont(.body, 12, .medium, lineHeight: 1)
                        .foregroundStyle(MMColor.textTertiary)
                }
            }
        }
    }
}
