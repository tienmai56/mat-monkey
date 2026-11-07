import Foundation

/// Local calendar dates for the planning form. Upcoming plans are picked on a
/// calendar that shows two weeks and expands to a month, reaching a year ahead;
/// past sessions pick one recent day. Refreshing keeps selections on the same
/// civil dates.
struct SessionDaySelection {
    struct Day: Hashable {
        var label: String
        var weekday: String
        var date: Int
        var month: String
        var value: Date
    }

    /// How far ahead the calendar lets you plan.
    static let planningHorizonMonths = 12
    private static let pastDayCount = 5

    private(set) var calendar: Calendar
    private(set) var today: Date
    var pastDayIndex = 0
    /// Upcoming days picked on the calendar, each the start of a local day.
    private(set) var selectedDates: Set<Date> = []
    /// First day of the month the expanded calendar shows.
    private(set) var visibleMonth: Date
    /// Monday that starts the two weeks the collapsed calendar shows.
    private(set) var visibleWeekStart: Date
    /// Collapsed shows two weeks; expanded shows the whole month.
    private(set) var isExpanded = false

    static let collapsedWeekCount = 2

    init(now: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
        visibleMonth = Self.monthStart(of: today, in: calendar)
        visibleWeekStart = Self.weekStart(of: today, in: calendar)
    }

    // MARK: Past days

    func pastDays() -> [Day] {
        let formatter = Self.formatter(for: calendar)
        return (0..<Self.pastDayCount).map { index in
            let value = calendar.date(byAdding: .day, value: -index - 1, to: today)!
            formatter.dateFormat = "EEE"; let weekday = formatter.string(from: value)
            formatter.dateFormat = "MMM"; let month = formatter.string(from: value)
            return Day(label: index == 0 ? "Yesterday" : weekday,
                       weekday: weekday, date: calendar.component(.day, from: value), month: month, value: value)
        }
    }

    // MARK: Upcoming calendar

    /// The last day that can be planned.
    var lastPlannableDay: Date {
        calendar.date(byAdding: .month, value: Self.planningHorizonMonths, to: today)!
    }

    var firstMonth: Date { Self.monthStart(of: today, in: calendar) }
    var lastMonth: Date { Self.monthStart(of: lastPlannableDay, in: calendar) }
    var canShowPreviousMonth: Bool { visibleMonth > firstMonth }
    var canShowNextMonth: Bool { visibleMonth < lastMonth }
    var firstWeekStart: Date { Self.weekStart(of: today, in: calendar) }
    var lastWeekStart: Date { Self.weekStart(of: lastPlannableDay, in: calendar) }
    var canPageBack: Bool { isExpanded ? canShowPreviousMonth : visibleWeekStart > firstWeekStart }
    var canPageForward: Bool { isExpanded ? canShowNextMonth : visibleWeekStart < lastWeekStart }

    var sortedSelectedDates: [Date] { selectedDates.sorted() }

    func isPlannable(_ day: Date) -> Bool {
        let day = calendar.startOfDay(for: day)
        return day >= today && day <= lastPlannableDay
    }

    func isSelected(_ day: Date) -> Bool { selectedDates.contains(calendar.startOfDay(for: day)) }

    mutating func toggle(_ day: Date) {
        let day = calendar.startOfDay(for: day)
        guard isPlannable(day) else { return }
        if selectedDates.contains(day) { selectedDates.remove(day) } else { selectedDates.insert(day) }
    }

    mutating func clearSelection() { selectedDates = [] }

    /// Moves the calendar by whole months, staying within the planning horizon.
    mutating func showMonth(offset: Int) {
        guard let month = calendar.date(byAdding: .month, value: offset, to: visibleMonth) else { return }
        visibleMonth = min(max(Self.monthStart(of: month, in: calendar), firstMonth), lastMonth)
    }

    /// Moves the collapsed calendar by whole weeks, staying within the planning horizon.
    mutating func showWeeks(offset: Int) {
        guard let start = calendar.date(byAdding: .day, value: offset * 7, to: visibleWeekStart) else { return }
        visibleWeekStart = min(max(Self.weekStart(of: start, in: calendar), firstWeekStart), lastWeekStart)
    }

    /// The arrows: two weeks at a time when collapsed, a month when expanded.
    mutating func page(forward: Bool) {
        if isExpanded { showMonth(offset: forward ? 1 : -1) }
        else { showWeeks(offset: forward ? Self.collapsedWeekCount : -Self.collapsedWeekCount) }
    }

    /// Expanding opens the month of the visible weeks. Collapsing returns to
    /// the first weeks when on the current month, else that month's first week.
    mutating func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded else { return }
        if expanded {
            let middle = calendar.date(byAdding: .day, value: 3, to: visibleWeekStart) ?? visibleWeekStart
            visibleMonth = min(max(Self.monthStart(of: middle, in: calendar), firstMonth), lastMonth)
        } else {
            let start = visibleMonth == firstMonth ? firstWeekStart : Self.weekStart(of: visibleMonth, in: calendar)
            visibleWeekStart = min(max(start, firstWeekStart), lastWeekStart)
        }
        isExpanded = expanded
    }

    /// Two collapsed weeks, every cell a real date.
    func collapsedGrid() -> [Date] {
        (0..<(Self.collapsedWeekCount * 7)).compactMap { calendar.date(byAdding: .day, value: $0, to: visibleWeekStart) }
    }

    /// What the calendar shows now: two weeks, or the month padded with `nil`.
    func visibleGrid() -> [Date?] { isExpanded ? monthGrid() : collapsedGrid().map { Optional($0) } }

    func isVisible(_ day: Date) -> Bool {
        if isExpanded { return calendar.isDate(day, equalTo: visibleMonth, toGranularity: .month) }
        let end = calendar.date(byAdding: .day, value: Self.collapsedWeekCount * 7, to: visibleWeekStart) ?? visibleWeekStart
        return day >= visibleWeekStart && day < end
    }

    /// Header title: "Next 2 weeks" on the first page, else the month the weeks start in.
    var title: String {
        if isExpanded { return monthTitle() }
        return visibleWeekStart == firstWeekStart ? "Next 2 weeks" : monthTitle(Self.monthStart(of: visibleWeekStart, in: calendar))
    }

    /// Collapsed range under the title, e.g. "Nov 2–15" or "Nov 30 – Dec 13".
    var collapsedRange: String? {
        guard !isExpanded, let last = collapsedGrid().last else { return nil }
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = "MMM d"
        let first = formatter.string(from: visibleWeekStart)
        if calendar.isDate(visibleWeekStart, equalTo: last, toGranularity: .month) {
            return "\(first)–\(calendar.component(.day, from: last))"
        }
        return "\(first) – \(formatter.string(from: last))"
    }

    /// Short month label for a collapsed cell that starts a new month (not the first cell).
    func monthMarker(for day: Date) -> String? {
        guard !isExpanded, calendar.component(.day, from: day) == 1, day != visibleWeekStart else { return nil }
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = "MMM"
        return formatter.string(from: day)
    }

    /// Weeks run Monday to Sunday, matching streak weeks. `nil` pads the first
    /// week up to the month's first day; the last week is padded to seven.
    func monthGrid() -> [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: visibleMonth) else { return [] }
        // Gregorian weekday: 1 = Sunday … 7 = Saturday. Monday-first offset.
        let leading = (calendar.component(.weekday, from: visibleMonth) + 5) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<range.count {
            cells.append(calendar.date(byAdding: .day, value: offset, to: visibleMonth))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    /// Monday-first single-letter weekday headings.
    var weekdaySymbols: [String] {
        let symbols = Self.formatter(for: calendar).veryShortStandaloneWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
        return Array(symbols[1...] + symbols[..<1])
    }

    func monthTitle(_ month: Date? = nil) -> String {
        let month = month ?? visibleMonth
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = calendar.isDate(month, equalTo: today, toGranularity: .year) ? "MMMM" : "MMMM yyyy"
        return formatter.string(from: month)
    }

    /// Selected days the calendar isn't showing, e.g. "Also 2 in Dec, 1 in Jan".
    var selectionElsewhereSummary: String? {
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = "MMM"
        var counts: [(month: Date, count: Int)] = []
        for day in sortedSelectedDates where !isVisible(day) {
            let month = Self.monthStart(of: day, in: calendar)
            if counts.last?.month == month { counts[counts.count - 1].count += 1 } else { counts.append((month, 1)) }
        }
        guard !counts.isEmpty else { return nil }
        return "Also " + counts.map { "\($0.count) in \(formatter.string(from: $0.month))" }.joined(separator: ", ")
    }

    func accessibilityLabel(for day: Date) -> String {
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = "EEEE, MMMM d"
        let text = formatter.string(from: day)
        return calendar.isDate(day, inSameDayAs: today) ? "Today, \(text)" : text
    }

    // MARK: Refresh

    /// Returns true when the calendar changed. Dates that left the plannable
    /// range are deselected; the past picker falls back to yesterday.
    @discardableResult
    mutating func refresh(now: Date = Date(), calendar newCalendar: Calendar = .current) -> Bool {
        let newToday = newCalendar.startOfDay(for: now)
        guard newToday != today || newCalendar != calendar else { return false }
        func civilDate(_ date: Date, in calendar: Calendar) -> DateComponents {
            calendar.dateComponents([.era, .year, .month, .day], from: date)
        }
        let selected = selectedDates.map { civilDate($0, in: calendar) }
        let month = civilDate(visibleMonth, in: calendar)
        let week = civilDate(visibleWeekStart, in: calendar)
        let oldPast = pastDays()
        let past = civilDate(oldPast[min(pastDayIndex, oldPast.count - 1)].value, in: calendar)
        calendar = newCalendar
        today = newToday
        let lastDay = lastPlannableDay
        let kept = selected.compactMap { newCalendar.date(from: $0) }
            .map { newCalendar.startOfDay(for: $0) }
            .filter { $0 >= newToday && $0 <= lastDay }
        selectedDates = Set(kept)
        let restoredMonth = newCalendar.date(from: month).map { Self.monthStart(of: $0, in: newCalendar) } ?? firstMonth
        visibleMonth = min(max(restoredMonth, firstMonth), lastMonth)
        let restoredWeek = newCalendar.date(from: week).map { Self.weekStart(of: $0, in: newCalendar) } ?? firstWeekStart
        visibleWeekStart = min(max(restoredWeek, firstWeekStart), lastWeekStart)
        pastDayIndex = pastDays().firstIndex { civilDate($0.value, in: newCalendar) == past } ?? 0
        return true
    }

    // MARK: Helpers

    private static func monthStart(of date: Date, in calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// Monday on or before `date`. Gregorian weekday: 1 = Sunday … 7 = Saturday.
    private static func weekStart(of date: Date, in calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let back = (calendar.component(.weekday, from: day) + 5) % 7
        return calendar.date(byAdding: .day, value: -back, to: day) ?? day
    }

    private static func formatter(for calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        return formatter
    }
}
