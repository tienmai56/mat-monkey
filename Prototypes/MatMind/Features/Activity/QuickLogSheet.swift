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
            if await mm.addQuickLog(date, counts: counts) { onClose() }
            else { saveFailed = true }
        }
    }
}

// MARK: - What's new: Activity calendar stamps

/// An interactive illustration only. Trying a stamp never touches the account's logs.
struct CalendarStampPromptSheet: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onShowCalendar: () -> Void
    var onLater: () -> Void
    @State private var sampleCounts: [String: Int] = [:]

    var body: some View {
        ScrollView {
            VStack(spacing: MMSpace.s8) {
                VStack(spacing: MMSpace.s4) {
                    Text("What's new")
                        .mmFont(.body, 12, .bold)
                        .foregroundStyle(MMColor.textAccent)
                    Text("A stamp for every roll.")
                        .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05)
                        .foregroundStyle(MMColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Your training calendar is at the top of Activity. Tap a day you trained to stamp it. No photo or planned session needed.")
                        .mmFont(.body, 17, lineHeight: 1.45)
                        .foregroundStyle(MMColor.textSecondary)
                }
                .multilineTextAlignment(.center)

                VStack(spacing: MMSpace.s5) {
                    calendarPreview
                    Text(sampleCounts.isEmpty
                         ? "Try tapping a day. This preview won't save a log."
                         : "That's it. On Activity, each tap logs a session.")
                        .mmFont(.body, 13, lineHeight: 1.4)
                        .foregroundStyle(MMColor.textTertiary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("calendar-stamp-preview-caption")
                }

                HStack(alignment: .top, spacing: MMSpace.s4) {
                    MMIcon("lock", size: 16, color: MMColor.textTertiary)
                        .accessibilityHidden(true)
                    Text("Stamps stay private. Undo a tap, or add the techniques you hit after logging.")
                        .mmFont(.body, 13, lineHeight: 1.4)
                        .foregroundStyle(MMColor.textSecondary)
                }
                .accessibilityElement(children: .combine)

                VStack(spacing: MMSpace.s3) {
                    MMButton("Show my calendar", size: .lg, fullWidth: true, action: onShowCalendar)
                        .accessibilityIdentifier("calendar-stamp-show-calendar")
                    MMButton("Maybe later", variant: .ghost, fullWidth: true, action: onLater)
                        .accessibilityIdentifier("calendar-stamp-maybe-later")
                }
            }
            .padding(.horizontal, MMLayout.gutter)
            .padding(.top, MMSpace.s9)
            .padding(.bottom, MMSpace.s6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(620), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .presentationBackground(MMColor.bgApp)
        .background(MMColor.bgApp)
        .accessibilityIdentifier("calendar-stamp-introduction")
    }

    private var calendarPreview: some View {
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            Text("This week")
                .mmFont(.display, 18)
                .foregroundStyle(MMColor.paper)
            Text(sampleCounts.isEmpty ? "Tap a day you trained." : "Training logged")
                .mmFont(.body, 13)
                .foregroundStyle(MMColor.ink200)
            HStack(spacing: 0) {
                ForEach(TrainingCalendar.week(Date()), id: \.self) { day in
                    previewDay(day)
                }
            }
        }
        .padding(MMSpace.s6)
        .mmCardSurface(radius: MMRadius.lg, fill: MMColor.ink900, shadow: false)
    }

    private func previewDay(_ day: Date) -> some View {
        let count = sampleCounts[TrainingCalendar.key(day), default: 0]
        let today = TrainingCalendar.calendar.isDateInToday(day)
        let future = TrainingCalendar.calendar.startOfDay(for: day) > TrainingCalendar.calendar.startOfDay(for: Date())
        return Button {
            withAnimation(reduceMotion ? nil : MMMotion.easeOut()) {
                sampleCounts[TrainingCalendar.key(day), default: 0] += 1
            }
        } label: {
            VStack(spacing: MMSpace.s4) {
                Text(day.formatted(.dateTime.weekday(.narrow)))
                    .mmFont(.body, 11, .semibold, lineHeight: 1)
                    .foregroundStyle(today ? MMColor.coral300 : MMColor.ink300)
                Text(day.formatted(.dateTime.day()))
                    .mmFont(.display, 16, lineHeight: 1)
                    .foregroundStyle(count > 0 ? MMColor.white : future ? MMColor.ink400 : MMColor.paper)
                    .frame(width: 36, height: 36)
                    .background(count > 0 ? MMColor.accent : MMColor.paper.opacity(future ? 0 : 0.10), in: Circle())
                    .overlay {
                        Circle().strokeBorder(today ? MMColor.accent : future ? MMColor.paper.opacity(0.14) : .clear, lineWidth: today ? 2 : 1)
                    }
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text("×\(count)")
                                .mmFont(.body, 9, .bold, lineHeight: 1)
                                .foregroundStyle(MMColor.ink900)
                                .padding(3)
                                .background(MMColor.paper, in: Capsule())
                                .offset(x: 4, y: -4)
                        }
                    }
            }
            .frame(maxWidth: .infinity, minHeight: 66)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).month(.wide).day())), \(count) sample stamps")
        .accessibilityHint(future ? "Future day" : "Try a stamp. This preview does not save training.")
        .accessibilityIdentifier(today ? "calendar-stamp-preview-today" : "calendar-stamp-preview-\(TrainingCalendar.key(day))")
    }
}

// MARK: - What's new: the widget

/// The one-time "Log training in one tap" sheet for members who haven't put Your rhythm
/// on a home screen. Same shape as the new-gear sheet: their kind of widget in the
/// picture, one primary, a ghost Maybe later. Show me how swaps in three steps.
struct WidgetPromptSheet: View {
    @Environment(AppModel.self) private var mm
    var onDone: () -> Void
    @State private var showingSteps = false

    var body: some View {
        Group {
            if showingSteps { steps } else { intro }
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.bottom, 12)
        .presentationDetents([.height(showingSteps ? 480 : 530)])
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
                Text("Log training in one tap, \(mm.me.firstName).")
                    .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05)
                    .foregroundStyle(MMColor.ink900)
                Text("Put Your rhythm on your home screen. Log training opens today's quick log.")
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
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Text("Add Your rhythm")
                    .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05)
                    .foregroundStyle(MMColor.ink900)
                Text("Takes ten seconds. Your log stays private to you.")
                    .mmFont(.body, 17, lineHeight: 1.45)
                    .foregroundStyle(MMColor.textSecondary)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 30)
            VStack(alignment: .leading, spacing: 0) {
                step(1, "Touch and hold the Mat Monkey app icon.")
                Divider().overlay(MMColor.borderSubtle)
                step(2, "Pick the size you like, small or medium, and add it.")
                Divider().overlay(MMColor.borderSubtle)
                step(3, "Log training in one tap, right from your home screen.")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .mmCardSurface()
            Text("Next session works the same way: when and where you're training next.")
                .mmFont(.body, 13, lineHeight: 1.4)
                .foregroundStyle(MMColor.textTertiary)
                .multilineTextAlignment(.center)
            MMButton("Got it", size: .lg, fullWidth: true, action: onDone)
                .padding(.top, 4)
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)").mmFont(.body, 11, .bold)
                .foregroundStyle(MMColor.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(MMColor.ink900))
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(text).mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number). \(text)")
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
