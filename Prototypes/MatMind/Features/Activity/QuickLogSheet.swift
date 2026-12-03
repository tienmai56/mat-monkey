import SwiftUI

private struct QuickLogSheetHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The day is already logged. All habit edits stay in this sheet until Save.
struct QuickLogHabitSheet: View {
    @Environment(AppModel.self) private var mm
    let log: QuickLog
    let date: Date
    let onClose: () -> Void

    @State private var original: [String: BadHabitOutcome]
    @State private var choices: [String: BadHabitOutcome]
    @State private var adding = false
    @State private var name = ""
    @State private var newID = UUID().uuidString.lowercased()
    @State private var saving = false
    @State private var saveFailed = false
    @State private var height: CGFloat = 320

    init(log: QuickLog, date: Date, onClose: @escaping () -> Void) {
        self.log = log
        self.date = date
        self.onClose = onClose
        _original = State(initialValue: log.habitOutcomes)
        _choices = State(initialValue: log.habitOutcomes)
    }

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameError: String? {
        if title.unicodeScalars.count > 80 { return "Use 80 characters or fewer." }
        if mm.badHabits.contains(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame }) {
            return "You’re already tracking this habit."
        }
        return nil
    }
    private var canSave: Bool {
        !saving && !mm.busy && (adding ? !title.isEmpty && nameError == nil : choices != original)
    }

    var body: some View {
        ScrollView {
            MMDialogBody(title: "Bad habits", description: "Only you · \(date.formatted(.dateTime.month(.abbreviated).day()))",
                         onClose: onClose) {
                VStack(alignment: .leading, spacing: MMSpace.s7) {
                    if mm.badHabits.isEmpty && !adding {
                        HStack {
                            PeekABooCardArtwork(techniques: true).scaleEffect(0.45)
                                .frame(width: 110, height: 70).accessibilityHidden(true)
                            Text("Track bad habits and observe your progress over time")
                                .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
                        }
                    }
                    ForEach(mm.badHabits) { habit in
                        VStack(alignment: .leading, spacing: MMSpace.s4) {
                            Text(habit.title).mmFont(.display, 16, lineHeight: 1.2)
                            HabitOutcomeChoices(selection: $choices[habit.id])
                        }
                    }
                    if adding {
                        MMTextField(placeholder: "Habit you want to fix", text: $name,
                                    error: nameError, autoFocus: true, onSubmit: save)
                        if !title.isEmpty {
                            HabitOutcomeChoices(selection: $choices[newID])
                        }
                    } else {
                        ReflectionTextAction("Add a bad habit", icon: "plus") { adding = true }
                    }
                    if saveFailed {
                        Text("Couldn’t save. Try again.").mmFont(.body, 13).foregroundStyle(MMColor.danger500)
                    }
                }
            } actions: {
                if adding || !mm.badHabits.isEmpty {
                    MMButton(saving ? "Saving…" : (adding ? "Save habit" : "Save check-in"), fullWidth: true, action: save)
                        .disabled(!canSave)
                }
            }
            .disabled(saving)
            .padding(.horizontal, MMLayout.gutter)
            .padding(.top, MMSpace.s8)
            .padding(.bottom, MMSpace.s6)
            .background {
                GeometryReader { g in Color.clear.preference(key: QuickLogSheetHeightKey.self, value: g.size.height) }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .onPreferenceChange(QuickLogSheetHeightKey.self) { if $0 > 0 { height = $0 } }
        .presentationBackground(MMColor.surfaceCard)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .interactiveDismissDisabled(saving)
        .onChange(of: mm.quickLogAccount) { _, _ in onClose() }
        .onChange(of: mm.quickLogs.contains { $0.id == log.id }) { _, exists in if !exists { onClose() } }
    }

    private func save() {
        guard canSave else { return }
        saving = true
        saveFailed = false
        let habit = adding ? BadHabit(id: newID, title: title, createdAt: Date()) : nil
        Task {
            let saved = await mm.saveQuickLogHabits(log.id, original: original, outcomes: choices, newHabit: habit)
            saving = false
            if saved { onClose() } else { saveFailed = true }
        }
    }
}

// MARK: - What's new: Stats → Activity monkey stamps

/// The real monthly stamp calendar, backed by isolated example history.
struct CalendarStampPromptSheet: View {
    var onboarding = false
    var onShowCalendar: () -> Void
    var onLater: () -> Void
    @State private var previewDate = Date()

    var body: some View {
        ScrollView {
            VStack(spacing: MMSpace.s7) {
                VStack(spacing: MMSpace.s4) {
                    Text(onboarding ? "Your training story" : "What's new")
                        .mmFont(.body, 12, .bold)
                        .foregroundStyle(MMColor.textAccent)
                    Text("Your monkey. Every mat memory.")
                        .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05)
                        .foregroundStyle(MMColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Your training memories now wear your monkey. Browse each month in Stats → Activity, and tap a stamp to revisit that day's sessions.")
                        .mmFont(.body, 17, lineHeight: 1.45)
                        .foregroundStyle(MMColor.textSecondary)
                }
                .multilineTextAlignment(.center)

                TrainingStampCalendar(history: exampleHistory, previewOnly: true)
                    .accessibilityIdentifier("profile-monkey-stamp-preview")
                Text("An example month with your monkey. Tap a stamp to try it.")
                    .mmFont(.body, 13, lineHeight: 1.4)
                    .foregroundStyle(MMColor.textTertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, MMLayout.gutter)
            .padding(.top, MMSpace.s8)
            .padding(.bottom, MMSpace.s6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: MMSpace.s3) {
                MMButton("See my stamps", size: .lg, fullWidth: true, action: onShowCalendar)
                    .accessibilityIdentifier("calendar-stamp-show-calendar")
                MMButton("Maybe later", variant: .ghost, fullWidth: true, action: onLater)
                    .accessibilityIdentifier("calendar-stamp-maybe-later")
            }
            .padding(.horizontal, MMLayout.gutter)
            .padding(.vertical, MMSpace.s5)
            .background(MMColor.bgApp)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .presentationBackground(MMColor.bgApp)
        .background(MMColor.bgApp)
        .accessibilityIdentifier("calendar-stamp-introduction")
    }

    /// These records exist only in the illustration and never enter the account's posts.
    private var exampleHistory: ProfileHistory {
        let calendar = TrainingCalendar.calendar
        let start = calendar.dateInterval(of: .month, for: previewDate)!.start
        let today = calendar.component(.day, from: previewDate)
        let days = Set([today - 5, today - 4, today - 3, today - 1].map { max(1, $0) }).sorted()
        let posts = days.map { day in
            Post(id: "stamp-preview-\(day)", organizer: "me", title: "Training memory", gym: "",
                 date: "", ago: "", participants: ["me"], caption: "", likes: [], extraLikes: 0, comments: [],
                 occurredAt: calendar.date(byAdding: .day, value: day - 1, to: start))
        }
        return ProfileHistory(posts: posts, now: previewDate)
    }
}

// MARK: - What's new: the widget

/// The one-time "Log training in one tap" sheet for members who haven't put Your rhythm
/// on a Home Screen. Show me how swaps the widget preview for three visual setup cards
/// with platform-specific Home Screen directions.
struct WidgetPromptSheet: View {
    struct SetupStep: Equatable {
        var title: String
        var detail: String
        var icon: String
    }

    static let setupTitle = "Track your training"
    static let setupSteps = [
        SetupStep(title: "Press and hold", detail: "An empty area on your Home Screen.", icon: "hand"),
        SetupStep(title: "Open the widget gallery", detail: "Tap Edit, then Add Widget.", icon: "layout-dashboard"),
        SetupStep(title: "Add Your rhythm", detail: "Pick Mat Monkey, choose a size, and place it.", icon: "plus"),
    ]

    var onDone: () -> Void
    @State private var showingSteps = false

    var body: some View {
        ScrollView {
            Group {
                if showingSteps { steps } else { intro }
            }
            .transition(.opacity)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, MMLayout.gutter)
        .padding(.bottom, 12)
        .presentationDetents([.height(showingSteps ? 560 : 530), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .presentationBackground(MMColor.bgApp)
        .animation(.easeOut(duration: MMMotion.base), value: showingSteps)
    }

    private var intro: some View {
        VStack(spacing: 18) {
            RhythmWidgetPreview()
                .frame(maxWidth: .infinity, minHeight: 168)
                .background(RoundedRectangle(cornerRadius: MMRadius.xl, style: .continuous).fill(MMColor.surfaceSunken))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("The Your rhythm widget, with a Log training button")
                .padding(.top, 18)
            VStack(spacing: 8) {
                Text("Log training in one tap")
                    .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05)
                    .foregroundStyle(MMColor.ink900)
                Text("Your rhythm opens today’s quick log from your home screen.")
                    .mmFont(.body, 17, lineHeight: 1.45)
                    .foregroundStyle(MMColor.textSecondary)
            }
            .multilineTextAlignment(.center)
            VStack(spacing: 6) {
                MMButton("Show me how", size: .lg, fullWidth: true) { showingSteps = true }
                MMButton("Maybe later", variant: .ghost, fullWidth: true, action: onDone)
            }
            .padding(.top, 4)
        }
    }

    private var steps: some View {
        VStack(spacing: 20) {
            Text(Self.setupTitle)
                .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05)
                .foregroundStyle(MMColor.ink900)
                .multilineTextAlignment(.center)
                .padding(.top, 24)
            VStack(spacing: 12) {
                ForEach(Array(Self.setupSteps.enumerated()), id: \.offset) { index, item in
                    step(index + 1, item)
                }
            }
            VStack(spacing: 6) {
                MMButton("Got it", size: .lg, fullWidth: true, action: onDone)
                MMButton("Maybe later", variant: .ghost, fullWidth: true, action: onDone)
            }
        }
    }

    private func step(_ number: Int, _ item: SetupStep) -> some View {
        HStack(spacing: 12) {
            Text("\(number)").mmFont(.body, 14, .bold)
                .foregroundStyle(MMColor.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(MMColor.ink900))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).mmFont(.body, 16, .bold).foregroundStyle(MMColor.textPrimary)
                Text(item.detail).mmFont(.body, 14, lineHeight: 1.35).foregroundStyle(MMColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MMIcon(item.icon, size: 20, color: MMColor.textPrimary)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous).fill(MMColor.surfaceSunken))
        }
        .padding(16)
        .mmCardSurface(radius: MMRadius.lg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(number). \(item.title). \(item.detail)")
    }
}

/// The small Your rhythm widget at sheet size: a count, five weeks of Mon–Sun cells
/// (coral trained, paper-3 no entry, outlined future, ink ring on today) and the button.
/// Illustration only; the real widget lives in MatMonkeyWidgets.
private struct RhythmWidgetPreview: View {
    /// Five weeks, oldest first, Monday to Sunday. 1 trained, 0 no entry, 2 today, 3 future.
    private let weeks: [[Int]] = [
        [1, 0, 1, 0, 0, 1, 0], [0, 1, 0, 0, 1, 0, 0], [1, 0, 0, 1, 0, 1, 0],
        [0, 1, 0, 1, 0, 0, 1], [1, 0, 1, 0, 0, 2, 3],
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("12").mmFont(.display, 30, tracking: -0.04)
                    Text("sessions").mmFont(.display, 12, tracking: -0.015)
                    Text("this month").mmFont(.body, 11, .semibold).foregroundStyle(MMColor.textSecondary)
                }
                .foregroundStyle(MMColor.ink900)
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    ForEach(weeks.indices, id: \.self) { w in
                        VStack(spacing: 2) {
                            ForEach(weeks[w].indices, id: \.self) { d in cell(weeks[w][d]) }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                MMIcon("plus-bold", size: 13, color: MMColor.textOnAccent)
                Text("Log training").mmFont(.display, 12, tracking: -0.015).foregroundStyle(MMColor.textOnAccent)
            }
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(Capsule().fill(MMColor.accent))
        }
        .padding(12)
        .frame(width: 140, height: 140)
        .mmCardSurface(radius: 26, fill: MMColor.paper)
    }

    @ViewBuilder
    private func cell(_ state: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2)
        switch state {
        case 1: shape.fill(MMColor.accent).frame(width: 7, height: 7)
        case 2: shape.fill(MMColor.paper3).frame(width: 7, height: 7).overlay(shape.stroke(MMColor.ink900, lineWidth: 1.5))
        case 3: shape.strokeBorder(MMColor.ink200, lineWidth: 1).frame(width: 7, height: 7)
        default: shape.fill(MMColor.paper3).frame(width: 7, height: 7)
        }
    }
}
