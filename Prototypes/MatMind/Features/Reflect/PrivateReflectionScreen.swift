import SwiftUI

/// Private reflection is deliberately separate from CompleteScreen: nothing typed
/// here is copied into the public caption.
struct PrivateReflectionScreen: View {
    @Environment(AppModel.self) private var mm
    let id: String
    let shareAfter: Bool

    @State private var expanded = false
    @State private var note = ""
    @State private var outcomes: [String: BadHabitOutcome] = [:]
    @State private var newHabits: [BadHabit] = []
    @State private var addingHabit = false
    @State private var habitTitle = ""
    @State private var loaded = false
    @State private var saving = false

    private var habits: [BadHabit] { mm.badHabits + newHabits }
    private var hasReflection: Bool {
        !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !outcomes.isEmpty
    }

    var body: some View {
        if let session = mm.findSession(id) {
            MMScreen {
                MMHeader(title: "Private reflection", leading: {
                    MMIconButton("x", label: "Close") { mm.back() }
                })
            } content: {
                VStack(alignment: .leading, spacing: 0) {
                    sessionHeading(session)
                    badHabits
                        .padding(.top, MMLayout.sectionGap)
                    noteField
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
        if shareAfter && !hasReflection && newHabits.isEmpty && habitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Continue without reflection"
        }
        return shareAfter ? "Save reflection & continue" : "Save reflection"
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
                Text("Only you")
                    .mmFont(.body, 13, .medium, lineHeight: 1)
                    .foregroundStyle(MMColor.textTertiary)
            }
        }
        .padding(.top, MMSpace.s4)
    }

    private var badHabits: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(MMMotion.easeOut()) { expanded.toggle() }
            } label: {
                HStack(spacing: MMSpace.s4) {
                    MMIcon("repeat-2", size: 20, color: MMColor.textPrimary)
                    Text("Tracking a pattern")
                        .mmFont(.display, 17, lineHeight: 1.1)
                        .foregroundStyle(MMColor.textPrimary)
                    Spacer(minLength: MMSpace.s4)
                    MMMeta(habits.isEmpty ? "Optional" : "\(habits.count) tracking")
                    MMIcon("chevron-down", size: 18, color: MMColor.textTertiary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .frame(minHeight: MMLayout.tapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tracking a pattern, \(habits.isEmpty ? "optional" : "\(habits.count) tracking")")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")

            if expanded {
                VStack(alignment: .leading, spacing: MMSpace.s7) {
                    if habits.isEmpty {
                        VStack(spacing: MMSpace.s5) {
                            PeekABooCardArtwork(techniques: true)
                                .scaleEffect(0.82)
                                .frame(height: 128)
                                .accessibilityHidden(true)
                            Text("A pattern is a habit you want to fix")
                                .mmFont(.display, 16, lineHeight: 1.15)
                                .foregroundStyle(MMColor.textPrimary)
                                .multilineTextAlignment(.center)
                            Text("Check it after training. Track your progress in Stats.")
                                .mmFont(.body, 13, lineHeight: 1.35)
                                .foregroundStyle(MMColor.textSecondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                            MMFlowLayout(spacing: MMSpace.s3, lineSpacing: MMSpace.s3) {
                                ForEach(BadHabitOutcome.allCases, id: \.self) { outcome in
                                    MMBadge(outcome.title, variant: .neutral, dot: true,
                                            dotColor: outcome.color, height: 32,
                                            fontSize: 12, paddingX: 10)
                                }
                            }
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
                        ReflectionTextAction("Add a pattern", icon: "plus") {
                            withAnimation(MMMotion.easeOut()) { addingHabit = true }
                        }
                        .frame(maxWidth: .infinity, alignment: habits.isEmpty ? .center : .leading)
                    }
                }
                .padding(.top, MMSpace.s5)
                .padding(.bottom, MMSpace.s2)
            }
        }
        .padding(.horizontal, MMSpace.s6)
        .padding(.vertical, MMSpace.s4)
        .mmCardSurface(radius: MMRadius.lg)
    }

    private func habitRow(_ habit: BadHabit) -> some View {
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            Text(habit.title)
                .mmFont(.display, 16, lineHeight: 1.2)
                .foregroundStyle(MMColor.textPrimary)
            MMFlowLayout(spacing: MMSpace.s4, lineSpacing: MMSpace.s4) {
                ForEach(BadHabitOutcome.allCases, id: \.self) { outcome in
                    MMTag(outcome.title, selected: outcomes[habit.id] == outcome) {
                        withAnimation(MMMotion.easeOut(MMMotion.fast)) {
                            if outcomes[habit.id] == outcome { outcomes.removeValue(forKey: habit.id) }
                            else { outcomes[habit.id] = outcome }
                        }
                    }
                }
            }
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

    private var noteField: some View {
        VStack(alignment: .leading, spacing: MMSpace.s4) {
            HStack(alignment: .firstTextBaseline) {
                MMFieldLabel("Note for next time")
                Spacer()
                MMMeta("Optional")
            }
            MMTextField(placeholder: "What do you want to remember?", text: $note,
                        multiline: true, rows: 3, growsWithContent: true)
        }
    }

    private func loadReflection() {
        guard !loaded else { return }
        loaded = true
        guard let reflection = mm.reflection(forSession: id) else { return }
        note = reflection.note
        outcomes = Dictionary(uniqueKeysWithValues: reflection.checkIns.map { ($0.habitID, $0.outcome) })
        expanded = !outcomes.isEmpty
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
        var pendingHabits = newHabits
        let pendingTitle = habitTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pendingTitle.isEmpty,
           !habits.contains(where: { $0.title.caseInsensitiveCompare(pendingTitle) == .orderedSame }) {
            pendingHabits.append(BadHabit(id: UUID().uuidString.lowercased(), title: pendingTitle, createdAt: Date()))
            newHabits = pendingHabits
            habitTitle = ""
        }
        let mustWrite = mm.reflection(forSession: id) != nil || hasReflection || !pendingHabits.isEmpty
        saving = true
        let saved: Bool
        if mustWrite {
            saved = await mm.savePrivateReflection(sessionID: id, note: note,
                                                    outcomes: outcomes, newHabits: pendingHabits)
        } else {
            saved = true
        }
        saving = false
        guard saved else {
            mm.showToast("Couldn't save reflection. Try again.", .danger)
            return
        }
        if shareAfter { mm.replace(.complete(id: id)) }
        else { mm.back() }
    }
}

/// Chronological history only: no scores or performance analytics.
struct BadHabitDetailScreen: View {
    @Environment(AppModel.self) private var mm
    let id: String

    var body: some View {
        if let habit = mm.badHabits.first(where: { $0.id == id }) {
            let entries = mm.checkIns(forHabit: id)
            MMScreen {
                MMHeader(title: "Pattern", leading: {
                    MMIconButton("chevron-left", label: "Back") { mm.back() }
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
                        pattern(entries)
                            .padding(.top, MMSpace.s7)
                        MMEyebrow("Every check-in", topPadding: MMLayout.sectionGap)
                            .padding(.horizontal, -MMLayout.gutter)
                        VStack(alignment: .leading, spacing: MMSpace.s7) {
                            ForEach(entries) { entry in
                                checkInRow(entry)
                            }
                        }
                    }
                    Color.clear.frame(height: MMSpace.s8)
                }
                .padding(.horizontal, MMLayout.gutter)
            }
        } else {
            MMColor.bgApp.ignoresSafeArea().toolbar(.hidden, for: .navigationBar)
        }
    }

    private func pattern(_ entries: [BadHabitCheckIn]) -> some View {
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            MMFlowLayout(spacing: MMSpace.s3, lineSpacing: MMSpace.s3) {
                ForEach(entries.prefix(24)) { entry in
                    RoundedRectangle(cornerRadius: MMRadius.xs, style: .continuous)
                        .fill(entry.outcome.color)
                        .frame(width: 26, height: 34)
                        .accessibilityLabel(entry.outcome.title)
                }
            }
            MMFlowLayout(spacing: MMSpace.s6, lineSpacing: MMSpace.s3) {
                ForEach(BadHabitOutcome.allCases, id: \.self) { outcome in
                    HStack(spacing: MMSpace.s3) {
                        Circle().fill(outcome.color).frame(width: 7, height: 7)
                        Text(outcome.title)
                            .mmFont(.body, 12, .medium, lineHeight: 1)
                            .foregroundStyle(MMColor.textTertiary)
                    }
                }
            }
        }
    }

    private func checkInRow(_ entry: BadHabitCheckIn) -> some View {
        let date = mm.findSession(entry.sessionID).map { mm.startDate(of: $0) } ?? entry.createdAt
        return HStack(alignment: .firstTextBaseline, spacing: MMSpace.s5) {
            VStack(alignment: .leading, spacing: MMSpace.s2) {
                Text(mm.findSession(entry.sessionID)?.title ?? "Training")
                    .mmFont(.body, 15, .medium, lineHeight: 1.2)
                    .foregroundStyle(MMColor.textPrimary)
                Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .mmFont(.body, 13, lineHeight: 1.2)
                    .foregroundStyle(MMColor.textTertiary)
            }
            Spacer(minLength: MMSpace.s4)
            HStack(spacing: MMSpace.s3) {
                Circle().fill(entry.outcome.color).frame(width: 7, height: 7)
                Text(entry.outcome.title)
                    .mmFont(.body, 14, .semibold, lineHeight: 1)
                    .foregroundStyle(MMColor.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ReflectionTextAction: View {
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
        let entries = mm.checkIns(forHabit: habit.id)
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
                    MMFlowLayout(spacing: MMSpace.s3, lineSpacing: MMSpace.s3) {
                        ForEach(Array(entries.prefix(18).reversed())) { entry in
                            RoundedRectangle(cornerRadius: MMRadius.xs, style: .continuous)
                                .fill(entry.outcome.color)
                                .frame(width: 24, height: 30)
                        }
                    }
                    MMMeta(entries.count == 1 ? "1 check-in" : "\(entries.count) check-ins")
                }
            }
            .padding(MMSpace.s6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .mmCardSurface(radius: MMRadius.lg)
        }
        .buttonStyle(MMPressStyle())
        .accessibilityLabel("\(habit.title), \(entries.count) check-ins")
    }
}

extension BadHabitOutcome {
    var color: Color {
        switch self {
        case .didAgain: MMColor.warning500
        case .caughtMyself: MMColor.mint500
        case .didntComeUp: MMColor.paper3
        }
    }
}
