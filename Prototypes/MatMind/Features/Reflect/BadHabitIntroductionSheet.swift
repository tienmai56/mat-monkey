import SwiftUI

/// Practice data lives in the sheet. Only the final navigation action reaches the app.
struct BadHabitIntroductionSheet: View {
    let monkey: MMMonkeyLook?
    var onboarding = false
    let onClose: () -> Void
    let onFinish: () -> Void

    private enum Step: Int {
        case name = 1, checkIn, history

        var title: String {
            switch self {
            case .name: "Track a bad habit"
            case .checkIn: "Check in after training"
            case .history: "See your pattern"
            }
        }

        var action: String {
            switch self {
            case .name: "Try a check-in"
            case .checkIn: "See my example"
            case .history: "View Bad habits in Stats"
            }
        }
    }

    @State private var step = Step.name
    @State private var name = "Late frames"
    @State private var path = "Quick log"
    @State private var outcome: BadHabitOutcome?
    private var habitTitle: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Late frames" : trimmed
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                MMIconButton("chevron-left", label: "Previous step") {
                    step = step == .history ? .checkIn : .name
                }
                .opacity(step == .name ? 0 : 1)
                .disabled(step == .name)
                .accessibilityHidden(step == .name)
                Spacer()
                Text(onboarding ? "Your training guide" : "What’s new")
                    .mmFont(.body, 12, .bold)
                    .foregroundStyle(MMColor.textAccent)
                Spacer()
                MMIconButton("x", label: "Close introduction", action: onClose)
            }
            .padding(.horizontal, MMLayout.gutter)
            .padding(.top, MMSpace.s6)

            ScrollView {
                VStack(spacing: MMSpace.s7) {
                    VStack(spacing: MMSpace.s4) {
                        MMMeta("Step \(step.rawValue) of 3")
                        Text(step.title)
                            .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05)
                            .accessibilityAddTraits(.isHeader)
                        Text(description)
                            .mmFont(.body, 17, lineHeight: 1.45)
                            .foregroundStyle(MMColor.textSecondary)
                    }
                    .multilineTextAlignment(.center)

                    switch step {
                    case .name:
                        PeekABooCardArtwork(techniques: true)
                            .scaleEffect(0.82).frame(height: 128)
                            .accessibilityHidden(true)
                        MMTextField(label: "Try a habit name", placeholder: "e.g. Late frames", text: $name,
                                    hint: "Add yours in Stats → Progress or during a check-in.",
                                    onSubmit: advance)
                    case .checkIn:
                        MMTabs(["Quick log", "Planned session"], selection: $path)
                        if path == "Quick log" { quickLogPreview } else { plannedPreview }
                        VStack(alignment: .leading, spacing: MMSpace.s4) {
                            Text(habitTitle).mmFont(.display, 16)
                            HabitOutcomeChoices(selection: $outcome)
                            MMMeta("Try a label, or leave it blank.")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    case .history:
                        history
                    }
                }
                .padding(.horizontal, MMLayout.gutter)
                .padding(.vertical, MMSpace.s6)
                .frame(maxWidth: .infinity)
            }
            .id(step)
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)

            MMButton(onboarding && step == .history ? "Continue to stamps" : step.action, size: .lg, fullWidth: true, action: advance)
                .padding(.horizontal, MMLayout.gutter)
                .padding(.vertical, MMSpace.s5)
        }
        .foregroundStyle(MMColor.textPrimary)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .presentationBackground(MMColor.bgApp)
        .background(MMColor.bgApp)
        .accessibilityIdentifier("bad-habit-introduction")
    }

    private var description: String {
        switch step {
        case .name: "Name something you want to fix on the mat. Check in over time to see what changes."
        case .checkIn where path == "Quick log": "Tap a day in Activity. Once it’s logged, you can track a habit."
        case .checkIn: "Complete a planned session. You can track a habit before you share a memory."
        case .history: "In Stats → Progress, each block is a session where you tracked this habit. See when the habit repeats and when you correct it."
        }
    }

    private func advance() {
        switch step {
        case .name: step = .checkIn
        case .checkIn: step = .history
        case .history: onFinish()
        }
    }

    private var quickLogPreview: some View {
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            Text("This week").mmFont(.display, 18)
            HStack(spacing: MMSpace.s2) {
                ForEach(1...7, id: \.self) { day in
                    VStack(spacing: MMSpace.s2) {
                        Text(["M", "T", "W", "T", "F", "S", "S"][day - 1])
                            .mmFont(.body, 12, .bold).foregroundStyle(MMColor.ink300)
                        ZStack {
                            Circle().fill(day == 5 ? MMColor.sun100 : MMColor.paper.opacity(0.1))
                            if day == 5 {
                                TrainingMonkeyStamp(monkey: monkey, day: day)
                            } else {
                                Text("\(day)").mmFont(.display, 14)
                            }
                        }
                        .frame(maxWidth: 36, maxHeight: 36).aspectRatio(1, contentMode: .fit)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack {
                Text("Not now").foregroundStyle(MMColor.ink300)
                Spacer()
                Text("＋ Track a bad habit")
                    .padding(.horizontal, MMSpace.s6).padding(.vertical, MMSpace.s3)
                    .overlay { Capsule().strokeBorder(MMColor.paper.opacity(0.35), lineWidth: 1.5) }
            }
            .mmFont(.display, 14, .bold)
        }
        .foregroundStyle(MMColor.paper)
        .padding(MMSpace.s6)
        .mmCardSurface(radius: MMRadius.lg, fill: MMColor.ink900, shadow: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example week with a logged day. Choose Track a bad habit or Not now.")
    }

    private var plannedPreview: some View {
        VStack(alignment: .leading, spacing: MMSpace.s4) {
            MMBadge("Session complete", variant: .success, dot: true)
            Text("Gi fundamentals").mmFont(.display, 18)
            MMMeta("Only you · Optional")
            Text("Skip habit tracking").mmFont(.body, 14, .bold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(MMSpace.s6)
        .mmCardSurface(radius: MMRadius.lg)
        .accessibilityElement(children: .combine)
    }

    private var history: some View {
        let outcomes: [BadHabitOutcome] = [.didAgain, .didAgain, .untracked, .caughtMyself, .caughtMyself, outcome ?? .untracked]
        let trackedIndices = outcomes.indices.filter { outcomes[$0] != .untracked }
        return VStack(alignment: .leading, spacing: MMSpace.s5) {
            MMMeta("Example history")
            VStack(alignment: .leading, spacing: MMSpace.s5) {
                Text(habitTitle).mmFont(.display, 18)
                MMFlowLayout(spacing: MMSpace.s3, lineSpacing: MMSpace.s3) {
                    ForEach(trackedIndices, id: \.self) { index in
                        outcomes[index].mark(RoundedRectangle(cornerRadius: MMRadius.xs, style: .continuous))
                            .frame(width: 24, height: 30)
                            .accessibilityLabel("Session \(index + 1), \(outcomes[index].title)")
                    }
                }
                MMMeta("\(trackedIndices.count) of \(outcomes.count) sessions tracked")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(MMSpace.s6)
            .mmCardSurface(radius: MMRadius.lg)
            HabitOutcomeLegend()
            LabeledContent("First two sessions", value: BadHabitOutcome.didAgain.title)
            LabeledContent("Latest session", value: (outcome ?? .untracked).title)
        }
        .mmFont(.body, 14)
    }
}
