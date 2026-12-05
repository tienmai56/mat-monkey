import SwiftUI

// MARK: - Activity: stamp calendar

/// Shared stamp artwork for the week card and profile calendar.
struct TrainingMonkeyStamp: View {
    let monkey: MMMonkeyLook?
    let day: Int
    var onAccent = false
    private static let tilts: [Double] = [-8, 5, -3, 9, -6, 3, -10, 7]

    var body: some View {
        Group {
            if let monkey {
                MMMonkey(look: monkey, size: 32)
            } else {
                Image(onAccent ? "SilverbackMono" : "SilverbackMark")
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 27, height: 30)
            }
        }
        .rotationEffect(.degrees(Self.tilts[day % Self.tilts.count]))
        .accessibilityHidden(true)
    }
}

/// A profile's Activity tab: one month at a time, every trained day stamped with the
/// owner's monkey (the Silverback when they haven't built one). On your own profile the
/// Silverback adds a cheeky line about the picked day or the month. Below sit the picked
/// day's sessions as ticket stubs. Stamps show a count when a day has multiple sessions.
struct TrainingStampCalendar: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let history: ProfileHistory
    /// Whose profile this is: picks the stamp monkey and the ticket's "with …" line.
    var owner = "me"
    /// The introduction reuses the real calendar with isolated example history.
    var previewOnly = false
    var emptyText = "Your stamps will appear here as you finish sessions."

    /// nil means the current month.
    @State private var month: Date?
    /// The picked day (start of day); nil falls back to the month's latest trained day.
    @State private var picked: Date?
    /// The month whose stamps have landed, so paging re-runs the stamp-in.
    @State private var stampedMonth: Date?
    @State private var editingLog: QuickLog?

    private var calendar: Calendar { history.calendar }

    var body: some View {
        let thisMonth = calendar.dateInterval(of: .month, for: history.now)!.start
        let firstMonth = history.items.last.map { calendar.dateInterval(of: .month, for: $0.day)!.start } ?? thisMonth
        let shown = month ?? thisMonth
        let interval = calendar.dateInterval(of: .month, for: shown)!
        let byDay = Dictionary(grouping: history.sessions(in: interval)) { calendar.startOfDay(for: $0.day) }
        let selected = picked.flatMap { byDay[$0] == nil ? nil : $0 } ?? byDay.keys.max()
        let canGoBack = shown > firstMonth
        let canGoForward = shown < thisMonth

        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 6) {
                header(shown, canGoBack: canGoBack, canGoForward: canGoForward)
                weekdayRow
                grid(interval: interval, byDay: byDay, selected: selected, landed: stampedMonth == shown)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .mmCardSurface(radius: MMRadius.lg)
            .padding(.horizontal, previewOnly ? 0 : 16)
            .padding(.top, previewOnly ? 0 : 18)

            if !previewOnly, history.items.isEmpty {
                Text(emptyText)
                    .mmFont(.body, 15, lineHeight: 1.45)
                    .foregroundStyle(MMColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 32)
                    .padding(.top, 22)
            } else if !previewOnly, owner == "me" {
                TrainingQuipBubble(text: TrainingQuips.line(day: selected, month: interval, history: history,
                                                            isCurrentMonth: shown == thisMonth,
                                                            firstName: { mm.person($0).firstName }))
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
            }

            if !previewOnly, let selected, let items = byDay[selected] {
                MMEyebrow(dayTitle(selected), topPadding: 18)
                LazyVStack(spacing: 12) {
                    ForEach(items) { item in
                        PastSessionTicket(item: item, owner: owner) {
                            if let logID = item.quickLogID {
                                guard mm.quickLogHabitsAvailable else { return }
                                editingLog = mm.quickLogs.first { $0.id == logID }
                            } else if let sessionID = item.unsharedSessionID {
                                mm.go(.session(id: sessionID))
                            } else {
                                mm.go(.post(id: item.post.id))
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            } else if !previewOnly, owner != "me", !history.items.isEmpty {
                // On your own profile the Silverback already says so.
                Text("Nothing logged in \(format(shown, "MMMM")).")
                    .mmFont(.body, 15, lineHeight: 1.45)
                    .foregroundStyle(MMColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 32)
                    .padding(.top, 28)
            }
        }
        .onAppear { land(shown) }
        .onChange(of: shown) { _, newMonth in land(newMonth) }
        .sheet(item: $editingLog) { log in
            QuickLogHabitSheet(log: log, date: history.items.first { $0.quickLogID == log.id }?.day ?? log.loggedAt) { editingLog = nil }
        }
    }

    // MARK: Pieces

    private func header(_ shown: Date, canGoBack: Bool, canGoForward: Bool) -> some View {
        HStack {
            pageButton("chevron-left", label: "Previous month", enabled: canGoBack) { page(shown, by: -1) }
            Spacer(minLength: 8)
            Text(monthTitle(shown))
                .mmFont(.display, 22, tracking: -0.02, lineHeight: 1.15)
                .foregroundStyle(MMColor.textPrimary)
                .contentTransition(.opacity)
            Spacer(minLength: 8)
            pageButton("chevron-right", label: "Next month", enabled: canGoForward) { page(shown, by: 1) }
        }
    }

    private func pageButton(_ icon: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MMIcon(icon, size: 22, color: enabled ? MMColor.textPrimary : MMColor.textDisabled)
                .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, letter in
                Text(letter)
                    .mmFont(.body, 12, .bold)
                    .foregroundStyle(MMColor.textTertiary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private func grid(interval: DateInterval, byDay: [Date: [ProfileHistory.Item]], selected: Date?, landed: Bool) -> some View {
        let start = interval.start
        let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let length = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let today = calendar.startOfDay(for: history.now)
        let monkey = mm.person(owner).monkey
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(0..<(lead + length), id: \.self) { index in
                if index < lead {
                    Color.clear.frame(height: 46)
                } else {
                    let number = index - lead + 1
                    let day = calendar.date(byAdding: .day, value: number - 1, to: start)!
                    Group {
                        if let items = byDay[day] {
                            stampButton(day: day, number: number, count: items.count, monkey: monkey,
                                        isSelected: day == selected, landed: landed)
                        } else if history.items.isEmpty, day == today {
                            emptyStamp(number)
                        } else {
                            plainDay(number, isToday: day == today, isFuture: day > today)
                        }
                    }
                    .frame(height: 46)
                }
            }
        }
    }

    private func stampButton(day: Date, number: Int, count: Int, monkey: MMMonkeyLook?,
                             isSelected: Bool, landed: Bool) -> some View {
        let down = landed || reduceMotion
        return Button {
            withAnimation(MMMotion.easeOut(MMMotion.fast)) { picked = day }
        } label: {
            ZStack {
                Circle()
                    .fill(isSelected ? MMColor.sun400 : MMColor.sun100)
                    .overlay {
                        if isSelected { Circle().strokeBorder(MMColor.ink900, lineWidth: 2) }
                    }
                TrainingMonkeyStamp(monkey: monkey, day: number)
                    .scaleEffect(down ? 1 : 1.6)
                    .opacity(down ? 1 : 0)
            }
            .frame(width: 42, height: 42)
            .overlay(alignment: .topTrailing) {
                if count > 1 {
                    TrainingCountBadge(count: count)
                        .offset(y: -3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                Text("\(number)")
                    .mmFont(.body, 10, .bold, lineHeight: 1)
                    .foregroundStyle(MMColor.textSecondary)
                    .offset(x: 4, y: 3)
            }
            .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle(scale: 0.94))
        .accessibilityLabel("Trained \(format(day, "EEEE, MMMM d")), \(count == 1 ? "1 session" : "\(count) sessions")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// An unfilled, noninteractive placeholder; it never represents a completed session.
    private func emptyStamp(_ number: Int) -> some View {
        Circle()
            .strokeBorder(MMColor.textTertiary, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            .frame(width: 42, height: 42)
            .overlay {
                Text("\(number)")
                    .mmFont(.body, 13, .semibold)
                    .foregroundStyle(MMColor.textPrimary)
            }
            .accessibilityLabel("Today, \(format(history.now, "MMMM d")). Empty stamp, no finished sessions yet.")
    }

    private func plainDay(_ number: Int, isToday: Bool, isFuture: Bool) -> some View {
        Text("\(number)")
            .mmFont(.body, 13, .semibold)
            .foregroundStyle(isToday ? MMColor.textPrimary : isFuture ? MMColor.textDisabled : MMColor.textTertiary)
            .frame(width: 34, height: 34)
            .overlay {
                if isToday { Circle().strokeBorder(MMColor.ink900, lineWidth: 1.5) }
            }
            .accessibilityHidden(true)
    }

    // MARK: Behavior

    private func page(_ shown: Date, by step: Int) {
        guard let next = calendar.date(byAdding: .month, value: step, to: shown) else { return }
        withAnimation(MMMotion.easeOut(MMMotion.base)) {
            month = next
            picked = nil
        }
    }

    private func land(_ shown: Date) {
        guard stampedMonth != shown else { return }
        if reduceMotion {
            stampedMonth = shown
            return
        }
        stampedMonth = nil
        DispatchQueue.main.async {
            withAnimation(MMMotion.bounce(MMMotion.slow)) { stampedMonth = shown }
        }
    }

    private func monthTitle(_ date: Date) -> String {
        calendar.component(.year, from: date) == calendar.component(.year, from: history.now)
            ? format(date, "MMMM") : format(date, "MMMM yyyy")
    }

    private func dayTitle(_ date: Date) -> String {
        calendar.component(.year, from: date) == calendar.component(.year, from: history.now)
            ? format(date, "EEE, MMM d") : format(date, "EEE, MMM d, yyyy")
    }

    private func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

/// The Silverback with a speech bubble. The mark is used as drawn, never re-expressed.
private struct TrainingQuipBubble: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image("SilverbackMark")
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: 36, height: 40)
                .accessibilityHidden(true)
            Text(text)
                .mmFont(.body, 14, lineHeight: 1.4)
                .foregroundStyle(MMColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 18,
                                           bottomTrailingRadius: 18, topTrailingRadius: 18, style: .continuous)
                        .fill(MMColor.surfaceCard)
                        .shadow(color: MMColor.ink900.opacity(0.06), radius: 9, y: 6)
                )
                .id(text)
                .transition(.opacity)
            Spacer(minLength: 0)
        }
        .animation(MMMotion.easeOut(MMMotion.base), value: text)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Commentary

/// The Silverback's line for the calendar: warm with a light wink, never guilt, never comparisons.
/// A picked day gets its own line when something about it stands out; otherwise the month speaks.
enum TrainingQuips {
    static func line(day: Date?, month: DateInterval, history: ProfileHistory, isCurrentMonth: Bool,
                     firstName: (String) -> String) -> String {
        if let day, let special = dayLine(day, month: month, history: history, firstName: firstName) {
            return special
        }
        return monthLine(month, history: history, isCurrentMonth: isCurrentMonth)
    }

    private static func dayLine(_ day: Date, month: DateInterval, history: ProfileHistory,
                                firstName: (String) -> String) -> String? {
        let calendar = history.calendar
        let trainedDays = Set(history.items.map { calendar.startOfDay(for: $0.day) })
        let sessions = history.items.filter { calendar.isDate($0.day, inSameDayAs: day) }

        if sessions.count >= 3 { return "\(word(sessions.count)) sessions in one day. Ice bath earned." }
        if sessions.count == 2 { return "Double session day. Your legs will remember this one." }

        if let previous = trainedDays.filter({ $0 < day }).max(),
           let gap = calendar.dateComponents([.day], from: previous, to: day).day, gap >= 14 {
            return "Back after \(gap) days. Good to see you back on the mat."
        }

        var run = 1
        var cursor = day
        while let before = calendar.date(byAdding: .day, value: -1, to: cursor), trainedDays.contains(before) {
            run += 1
            cursor = before
        }
        if run >= 3 { return "\(word(run)) days in a row. Your rash guard has filed a complaint." }

        // A partner who keeps showing up this month.
        let monthSessions = history.sessions(in: month)
        for item in sessions {
            for id in partners(item.post) {
                let together = monthSessions.filter { partners($0.post).contains(id) }.count
                if together >= 3 { return "\(firstName(id)) again? You two make a good team." }
            }
        }

        switch calendar.component(.weekday, from: day) {
        case 1: return "A Sunday session. Love the commitment."
        case 2: return "Starting the week on the mat. Nice."
        default: return nil
        }
    }

    private static func monthLine(_ month: DateInterval, history: ProfileHistory, isCurrentMonth: Bool) -> String {
        let count = history.sessions(in: month).count
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = history.calendar
        formatter.dateFormat = "MMMM"
        let name = formatter.string(from: month.start)

        switch count {
        case 0:
            return isCurrentMonth ? "Fresh month. The mat's ready when you are." : "Nothing logged in \(name). Rest counts too."
        case 1:
            return "One session in \(name). Every one counts."
        case 2..<6:
            return "\(word(count)) sessions in \(name). Every one counts."
        case 6..<12:
            return "\(word(count)) sessions in \(name). Your washing machine has been busy."
        default:
            return "\(word(count)) sessions in \(name). The mat's basically your second home."
        }
    }

    private static func partners(_ post: Post) -> [String] {
        ([post.organizer] + post.participants).filter { $0 != "me" }
    }

    /// Small numbers read better spelled out at the start of a line.
    private static func word(_ n: Int) -> String {
        let words = ["Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten",
                     "Eleven", "Twelve", "Thirteen", "Fourteen", "Fifteen", "Sixteen", "Seventeen", "Eighteen",
                     "Nineteen", "Twenty"]
        return n < words.count ? words[n] : "\(n)"
    }
}
