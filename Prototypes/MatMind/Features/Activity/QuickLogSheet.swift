import SwiftUI

private struct QuickLogSheetHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Two modes. With `logID`, Activity's "Log techniques" counts hits on a quick log that
/// already exists, saving each tap. Without it (Stats' first log), counts stay a draft
/// until Save log creates the log. List edits always save immediately.
struct QuickLogSheet: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let date: Date
    var logID: String? = nil
    var onClose: () -> Void

    @State private var telemetryAttempt = UUID().uuidString.lowercased()
    @State private var counts: [String: Int] = [:]
    @State private var editing = false
    @State private var adding = false
    @State private var name = ""
    @State private var nameError: String?
    @State private var saveFailed = false
    @State private var removed: RemovedTechnique?
    @State private var contentHeight: CGFloat = 320

    private struct RemovedTechnique {
        var technique: QuickLogTechnique
        var index: Int
        var count: Int
    }

    private var canSave: Bool { !mm.quickLogHits(counts: counts).isEmpty && !adding && !mm.busy }
    private var title: String {
        logID == nil ? "What did you hit today?" : "What landed on \(date.formatted(.dateTime.weekday(.wide)))?"
    }

    var body: some View {
        ScrollView {
            MMDialogBody(title: title,
                         description: logID == nil ? nil : "Subs, sweeps, passes. Optional, and it saves as you tap.",
                         onClose: onClose) {
                VStack(alignment: .leading, spacing: MMSpace.s6) {
                    HStack {
                        Spacer(minLength: 0)
                        MMButton(editing ? (logID == nil ? "Done" : "Done editing") : "Edit", variant: .ghost) {
                            withAnimation(reduceMotion ? nil : MMMotion.easeOut()) { editing.toggle() }
                        }
                        .accessibilityLabel(editing ? "Finish editing techniques" : "Edit techniques")
                    }
                    .padding(.bottom, -MMSpace.s6)

                    techniqueList
                    addTechnique

                    if let removed {
                        MMToast(message: "\(removed.technique.name) removed", actionLabel: "Undo") {
                            withAnimation(reduceMotion ? nil : MMMotion.easeOut()) {
                                mm.restoreQuickLogTechnique(removed.technique, at: removed.index)
                                counts[removed.technique.id] = removed.count
                                if let logID { mm.setQuickLogHits(logID, counts: counts) }
                                self.removed = nil
                            }
                        }
                    }
                    if saveFailed {
                        Text("Couldn't save your log. Try again.")
                            .mmFont(.body, 13).foregroundStyle(MMColor.danger500)
                            .accessibilityIdentifier("quick-log-save-error")
                    }
                }
            } actions: {
                if logID != nil {
                    HStack(spacing: MMSpace.s5) {
                        if !mm.quickLogHits(counts: counts).isEmpty {
                            HStack(spacing: MMSpace.s2) {
                                MMIcon("circle-check", size: 14, color: MMColor.mint500)
                                Text("Saved to Stats").mmFont(.body, 12).foregroundStyle(MMColor.textTertiary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        Spacer(minLength: 0)
                        MMButton("Done", variant: .inverse, action: onClose)
                            .accessibilityIdentifier("quick-log-done")
                    }
                } else {
                    MMButton(mm.savingTraining ? "Saving…" : "Save log", fullWidth: true) { save() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("quick-log-save")
                }
            }
            .padding(.horizontal, MMLayout.gutter)
            .padding(.top, MMSpace.s8)
            .padding(.bottom, MMSpace.s6)
            .background {
                // Match the shared sheet pattern: measure the full content so short
                // lists keep Save log close and longer lists scroll at the system cap.
                GeometryReader { geometry in
                    Color.clear.preference(key: QuickLogSheetHeightKey.self, value: geometry.size.height)
                }
            }
            .disabled(mm.busy)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .onPreferenceChange(QuickLogSheetHeightKey.self) { height in
            if height > 0 { contentHeight = height }
        }
        .background(MMColor.surfaceCard)
        .presentationBackground(MMColor.surfaceCard)
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .interactiveDismissDisabled(mm.savingTraining)
        .onChange(of: mm.quickLogAccount) { _, _ in onClose() }
        // Undo or removal deletes the log being edited, so there is nothing left to count on.
        .onChange(of: mm.quickLogs.map(\.id)) { _, ids in
            if let logID, !ids.contains(logID) { onClose() }
        }
        .onAppear {
            if logID == nil { mm.runtime?.track("quick_log_tapped", screen: "quick_log", properties: ["creation_attempt_id": telemetryAttempt]) }
            guard let logID else { return }
            counts = Dictionary((mm.quickLogHitsByID[logID] ?? []).map { ($0.id, $0.count) }, uniquingKeysWith: +)
        }
    }

    private var techniqueList: some View {
        VStack(spacing: 0) {
            ForEach(mm.quickLogTechniques) { technique in
                HStack(alignment: .center, spacing: MMSpace.s4) {
                    Text(technique.name)
                        .mmFont(.display, 16)
                        .foregroundStyle(MMColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if editing {
                        MMIconButton("circle-minus", active: true, activeColor: MMColor.coral700,
                                     label: "Remove \(technique.name)") { remove(technique) }
                    } else {
                        repControls(technique)
                    }
                }
                .padding(.vertical, MMSpace.s4)
                if technique.id != mm.quickLogTechniques.last?.id {
                    Divider().overlay(MMColor.borderSubtle)
                }
            }
        }
    }

    private func repControls(_ technique: QuickLogTechnique) -> some View {
        let count = counts[technique.id, default: 0]
        return HStack(spacing: MMSpace.s2) {
            MMIconButton("minus", variant: .filled, label: "One fewer \(technique.name)") {
                changeCount(technique.id, by: -1)
            }
            .disabled(count == 0)
            .opacity(count == 0 ? 0.45 : 1)
            Text("\(count)")
                .mmFont(.body, 16, .bold)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(count == 0 ? MMColor.textTertiary : MMColor.textPrimary)
                .frame(minWidth: MMSpace.s8)
                .accessibilityLabel("\(technique.name), \(count) reps")
            MMIconButton("plus", variant: .inverse, label: "One more \(technique.name)") {
                changeCount(technique.id, by: 1)
            }
            .disabled(count == Int.max)
        }
    }

    @ViewBuilder private var addTechnique: some View {
        if adding {
            VStack(alignment: .leading, spacing: MMSpace.s5) {
                MMTextField(label: "Technique name", placeholder: "e.g. Triangle", text: $name,
                            error: nameError, autoFocus: true, onSubmit: add)
                    .submitLabel(.done)
                    .onChange(of: name) { _, _ in nameError = nil }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: MMSpace.s5) {
                        cancelAdd
                        Spacer(minLength: MMSpace.s5)
                        confirmAdd
                    }
                    VStack(alignment: .leading, spacing: MMSpace.s5) {
                        cancelAdd
                        confirmAdd
                    }
                }
            }
        } else {
            MMButton("Add technique", variant: .secondary, iconLeft: "plus", fullWidth: true) {
                adding = true
                name = ""
                nameError = nil
            }
            .accessibilityIdentifier("quick-log-add-technique")
        }
    }

    private var cancelAdd: some View {
        Button { adding = false; name = "" } label: {
            Text("Cancel")
                .mmFont(.display, MMButtonSize.md.fontSize, .bold, tracking: -0.01, lineHeight: 1)
                .foregroundStyle(MMColor.textPrimary)
                .frame(minWidth: MMLayout.tapTarget, minHeight: MMButtonSize.md.height, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle())
    }

    // Secondary, so the sheet's own action (Done or Save log) stays the clear main button.
    private var confirmAdd: some View {
        MMButton("Add technique", variant: .secondary, action: add)
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func changeCount(_ id: String, by delta: Int) {
        withAnimation(reduceMotion ? nil : MMMotion.easeOut(MMMotion.fast)) {
            counts[id] = max(0, counts[id, default: 0] + delta)
        }
        if let logID { mm.setQuickLogHits(logID, counts: counts) }
    }

    private func add() {
        guard let technique = mm.addQuickLogTechnique(name) else {
            nameError = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Enter a technique name." : "That technique is already in your list."
            return
        }
        if removed?.technique.name.caseInsensitiveCompare(technique.name) == .orderedSame { removed = nil }
        adding = false
        name = ""
        nameError = nil
    }

    private func remove(_ technique: QuickLogTechnique) {
        guard let index = mm.quickLogTechniques.firstIndex(where: { $0.id == technique.id }) else { return }
        withAnimation(reduceMotion ? nil : MMMotion.easeOut()) {
            removed = RemovedTechnique(technique: technique, index: index, count: counts[technique.id, default: 0])
            counts.removeValue(forKey: technique.id)
            mm.removeQuickLogTechnique(technique.id)
        }
    }

    private func save() {
        guard canSave else { return }
        saveFailed = false
        Task {
            if await mm.addQuickLog(date, counts: counts, attemptID: telemetryAttempt) { onClose() }
            else { saveFailed = true }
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
/// on a Home Screen. Show me how swaps the widget preview for three visual setup cards,
/// with platform-specific Home and Lock Screen directions.
struct WidgetPromptSheet: View {
    struct SetupStep: Equatable {
        var title: String
        var detail: String
        var icon: String
    }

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
        .presentationDetents([.height(showingSteps ? 620 : 530), .large])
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
            VStack(spacing: 8) {
                Text("Add Your rhythm")
                    .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05)
                    .foregroundStyle(MMColor.ink900)
                Text("Three quick steps. Your log stays private.")
                    .mmFont(.body, 15, lineHeight: 1.4)
                    .foregroundStyle(MMColor.textSecondary)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 24)
            VStack(spacing: 12) {
                ForEach(Array(Self.setupSteps.enumerated()), id: \.offset) { index, item in
                    step(index + 1, item)
                }
            }
            lockScreenNote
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

    private var lockScreenNote: some View {
        HStack(spacing: 12) {
            MMIcon("lock", size: 20, color: MMColor.textTertiary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Add it to your Lock Screen too")
                    .mmFont(.body, 14, .semibold)
                    .foregroundStyle(MMColor.textPrimary)
                Text("Touch and hold, choose Customize → Lock Screen, then pick Mat Monkey.")
                    .mmFont(.body, 13, lineHeight: 1.35)
                    .foregroundStyle(MMColor.textTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: MMLayout.tapTarget)
        .padding(.horizontal, 8)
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
