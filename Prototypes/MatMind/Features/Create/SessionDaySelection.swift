import Foundation

/// The visible part of a planning or logging calendar: two Monday-to-Sunday
/// weeks when collapsed, or a whole month when expanded, paged within a range
/// of pickable days. Upcoming opens on the first weeks of its range; past opens
/// on the last two weeks, ending with today's week.
struct CalendarWindow: Equatable {
    static let collapsedWeekCount = 2

    private(set) var firstDay: Date
    private(set) var lastDay: Date
    let opensAtEnd: Bool
    private(set) var visibleWeekStart: Date
    private(set) var visibleMonth: Date
    private(set) var isExpanded = false

    init(firstDay: Date, lastDay: Date, opensAtEnd: Bool, calendar: Calendar) {
        self.firstDay = firstDay
        self.lastDay = lastDay
        self.opensAtEnd = opensAtEnd
        visibleWeekStart = firstDay
        visibleMonth = firstDay
        resetToHome(calendar: calendar)
    }

    // MARK: Range

    func contains(_ day: Date) -> Bool { day >= firstDay && day <= lastDay }

    func minWeekStart(_ calendar: Calendar) -> Date { Self.weekStart(of: firstDay, in: calendar) }
    func maxWeekStart(_ calendar: Calendar) -> Date {
        let last = Self.weekStart(of: lastDay, in: calendar)
        guard opensAtEnd else { return last }
        return max(Self.add(days: -7 * (Self.collapsedWeekCount - 1), to: last, calendar), minWeekStart(calendar))
    }
    func minMonth(_ calendar: Calendar) -> Date { Self.monthStart(of: firstDay, in: calendar) }
    func maxMonth(_ calendar: Calendar) -> Date { Self.monthStart(of: lastDay, in: calendar) }

    /// The weeks and month the calendar opens on.
    func homeWeekStart(_ calendar: Calendar) -> Date { opensAtEnd ? maxWeekStart(calendar) : minWeekStart(calendar) }
    func homeMonth(_ calendar: Calendar) -> Date { opensAtEnd ? maxMonth(calendar) : minMonth(calendar) }
    func isHome(_ calendar: Calendar) -> Bool { !isExpanded && visibleWeekStart == homeWeekStart(calendar) }

    func canPageBack(_ calendar: Calendar) -> Bool {
        isExpanded ? visibleMonth > minMonth(calendar) : visibleWeekStart > minWeekStart(calendar)
    }
    func canPageForward(_ calendar: Calendar) -> Bool {
        isExpanded ? visibleMonth < maxMonth(calendar) : visibleWeekStart < maxWeekStart(calendar)
    }

    // MARK: Moving

    mutating func resetToHome(calendar: Calendar) {
        visibleWeekStart = homeWeekStart(calendar)
        visibleMonth = homeMonth(calendar)
    }

    /// Moves the collapsed view by whole weeks, within the range.
    mutating func showWeeks(offset: Int, calendar: Calendar) {
        let start = Self.weekStart(of: Self.add(days: offset * 7, to: visibleWeekStart, calendar), in: calendar)
        visibleWeekStart = min(max(start, minWeekStart(calendar)), maxWeekStart(calendar))
    }

    /// Moves the expanded view by whole months, within the range.
    mutating func showMonth(offset: Int, calendar: Calendar) {
        guard let month = calendar.date(byAdding: .month, value: offset, to: visibleMonth) else { return }
        visibleMonth = min(max(Self.monthStart(of: month, in: calendar), minMonth(calendar)), maxMonth(calendar))
    }

    /// The arrows: two weeks at a time when collapsed, a month when expanded.
    mutating func page(forward: Bool, calendar: Calendar) {
        if isExpanded { showMonth(offset: forward ? 1 : -1, calendar: calendar) }
        else { showWeeks(offset: forward ? Self.collapsedWeekCount : -Self.collapsedWeekCount, calendar: calendar) }
    }

    /// Expanding opens the month of the visible weeks. Collapsing the home month
    /// returns to the home weeks; any other month shows its first two weeks
    /// (upcoming) or its last two (past).
    mutating func setExpanded(_ expanded: Bool, calendar: Calendar) {
        guard expanded != isExpanded else { return }
        if expanded {
            let middle = Self.add(days: opensAtEnd ? 10 : 3, to: visibleWeekStart, calendar)
            visibleMonth = min(max(Self.monthStart(of: middle, in: calendar), minMonth(calendar)), maxMonth(calendar))
        } else if visibleMonth == homeMonth(calendar) {
            visibleWeekStart = homeWeekStart(calendar)
        } else {
            let start: Date
            if opensAtEnd {
                let monthEnd = Self.add(days: -1, to: calendar.date(byAdding: .month, value: 1, to: visibleMonth) ?? visibleMonth, calendar)
                start = Self.add(days: -7 * (Self.collapsedWeekCount - 1), to: Self.weekStart(of: monthEnd, in: calendar), calendar)
            } else {
                start = Self.weekStart(of: visibleMonth, in: calendar)
            }
            visibleWeekStart = min(max(start, minWeekStart(calendar)), maxWeekStart(calendar))
        }
        isExpanded = expanded
    }

    /// Moves the view so `day` shows, e.g. after a refresh.
    mutating func reveal(_ day: Date, calendar: Calendar) {
        guard !isVisible(day, calendar: calendar) else { return }
        if isExpanded {
            visibleMonth = min(max(Self.monthStart(of: day, in: calendar), minMonth(calendar)), maxMonth(calendar))
        } else {
            let start = Self.weekStart(of: day, in: calendar)
            visibleWeekStart = min(max(opensAtEnd ? Self.add(days: -7, to: start, calendar) : start, minWeekStart(calendar)), maxWeekStart(calendar))
        }
    }

    /// Rebuilds the window for a new range and calendar, keeping the same civil weeks and month in view.
    mutating func rebase(firstDay newFirst: Date, lastDay newLast: Date, from old: Calendar, to new: Calendar) {
        func civil(_ date: Date) -> Date? {
            new.date(from: old.dateComponents([.era, .year, .month, .day], from: date))
        }
        let week = civil(visibleWeekStart), month = civil(visibleMonth)
        firstDay = newFirst
        lastDay = newLast
        visibleWeekStart = min(max(week.map { Self.weekStart(of: $0, in: new) } ?? homeWeekStart(new), minWeekStart(new)), maxWeekStart(new))
        visibleMonth = min(max(month.map { Self.monthStart(of: $0, in: new) } ?? homeMonth(new), minMonth(new)), maxMonth(new))
    }

    // MARK: Grid

    /// Two collapsed weeks, every cell a real date.
    func collapsedGrid(_ calendar: Calendar) -> [Date] {
        (0..<(Self.collapsedWeekCount * 7)).map { Self.add(days: $0, to: visibleWeekStart, calendar) }
    }

    /// The visible month, Monday first. `nil` pads the first and last weeks.
    func monthGrid(_ calendar: Calendar) -> [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: visibleMonth) else { return [] }
        let leading = (calendar.component(.weekday, from: visibleMonth) + 5) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<range.count { cells.append(Self.add(days: offset, to: visibleMonth, calendar)) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    func visibleGrid(_ calendar: Calendar) -> [Date?] {
        isExpanded ? monthGrid(calendar) : collapsedGrid(calendar).map { Optional($0) }
    }

    func isVisible(_ day: Date, calendar: Calendar) -> Bool {
        if isExpanded { return calendar.isDate(day, equalTo: visibleMonth, toGranularity: .month) }
        let end = Self.add(days: Self.collapsedWeekCount * 7, to: visibleWeekStart, calendar)
        return day >= visibleWeekStart && day < end
    }

    // MARK: Helpers

    static func weekStart(of date: Date, in calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        // Gregorian weekday: 1 = Sunday … 7 = Saturday. Monday-first offset.
        let back = (calendar.component(.weekday, from: day) + 5) % 7
        return add(days: -back, to: day, calendar)
    }

    static func monthStart(of date: Date, in calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    static func add(days: Int, to date: Date, _ calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }
}

/// Local calendar dates for the session form. Upcoming plans pick any number of
/// days up to a year ahead; past sessions pick one day up to a year back, today
/// included (the time must already have passed). Both
/// use the same compact calendar. Refreshing keeps picks on the same civil dates.
struct SessionDaySelection {
    enum Mode { case upcoming, past }

    /// How far ahead you can plan, and how far back you can log.
    static let rangeMonths = 12

    private(set) var calendar: Calendar
    private(set) var today: Date
    /// Upcoming days picked on the calendar, each the start of a local day.
    private(set) var selectedDates: Set<Date> = []
    /// The one day a past session happened on. Defaults to yesterday.
    private(set) var pastDate: Date
    private(set) var upcoming: CalendarWindow
    private(set) var past: CalendarWindow
    /// Editing replaces one selected day; it must never toggle off the saved date.
    private(set) var isEditing = false
    private(set) var repeats = false

    init(now: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        let today = calendar.startOfDay(for: now)
        self.today = today
        let ranges = Self.ranges(today: today, calendar: calendar)
        pastDate = Self.dayBefore(today, calendar: calendar)
        upcoming = CalendarWindow(firstDay: ranges.upcoming.first, lastDay: ranges.upcoming.last, opensAtEnd: false, calendar: calendar)
        past = CalendarWindow(firstDay: ranges.past.first, lastDay: ranges.past.last, opensAtEnd: true, calendar: calendar)
    }

    init(editing date: Date, now: Date = Date(), calendar: Calendar = .current) {
        self.init(now: now, calendar: calendar)
        isEditing = true
        let day = calendar.startOfDay(for: date)
        selectedDates = [day]
        upcoming = CalendarWindow(firstDay: min(past.firstDay, day), lastDay: max(upcoming.lastDay, day),
                                  opensAtEnd: false, calendar: calendar)
        upcoming.reveal(day, calendar: calendar)
    }

    /// One upcoming day (a one-off open mat): tapping moves the pick instead of adding days,
    /// and only today onward can be picked.
    init(single date: Date, now: Date = Date(), calendar: Calendar = .current) {
        self.init(now: now, calendar: calendar)
        isEditing = true
        let day = calendar.startOfDay(for: date)
        if upcoming.contains(day) {
            selectedDates = [day]
            upcoming.reveal(day, calendar: calendar)
        }
    }

    // MARK: Picking

    var lastPlannableDay: Date { upcoming.lastDay }
    var firstLoggableDay: Date { past.firstDay }
    var yesterday: Date { Self.dayBefore(today, calendar: calendar) }
    /// True when the past pick is today, so only times before now can be logged.
    var pastDateIsToday: Bool { pastDate == today }
    var sortedSelectedDates: [Date] { selectedDates.sorted() }

    /// A repeating training has one starting date. One-off plans retain multi-select.
    mutating func setRepeating(_ value: Bool) {
        repeats = value
        if value { selectedDates = Set(sortedSelectedDates.prefix(1)) }
    }

    func window(_ mode: Mode) -> CalendarWindow { mode == .upcoming ? upcoming : past }

    func isPickable(_ day: Date, mode: Mode) -> Bool { window(mode).contains(calendar.startOfDay(for: day)) }
    func isPlannable(_ day: Date) -> Bool { isPickable(day, mode: .upcoming) }

    func isSelected(_ day: Date, mode: Mode) -> Bool {
        let day = calendar.startOfDay(for: day)
        return mode == .upcoming ? selectedDates.contains(day) : day == pastDate
    }

    /// Upcoming toggles the day; past moves the single pick to it.
    mutating func pick(_ day: Date, mode: Mode) {
        let day = calendar.startOfDay(for: day)
        guard isPickable(day, mode: mode) else { return }
        switch mode {
        case .upcoming:
            if isEditing || repeats { selectedDates = [day] }
            else if selectedDates.contains(day) { selectedDates.remove(day) } else { selectedDates.insert(day) }
        case .past:
            pastDate = day
        }
    }

    mutating func toggle(_ day: Date) { pick(day, mode: .upcoming) }

    /// Back to yesterday and the last two weeks, e.g. when switching to Already happened.
    mutating func resetPast() {
        pastDate = yesterday
        past.setExpanded(false, calendar: calendar)
        past.resetToHome(calendar: calendar)
    }

    // MARK: Moving the calendar

    mutating func page(_ mode: Mode, forward: Bool) {
        switch mode {
        case .upcoming: upcoming.page(forward: forward, calendar: calendar)
        case .past: past.page(forward: forward, calendar: calendar)
        }
    }

    mutating func setExpanded(_ expanded: Bool, mode: Mode) {
        switch mode {
        case .upcoming: upcoming.setExpanded(expanded, calendar: calendar)
        case .past: past.setExpanded(expanded, calendar: calendar)
        }
    }

    mutating func showWeeks(offset: Int, mode: Mode = .upcoming) {
        switch mode {
        case .upcoming: upcoming.showWeeks(offset: offset, calendar: calendar)
        case .past: past.showWeeks(offset: offset, calendar: calendar)
        }
    }

    mutating func showMonth(offset: Int, mode: Mode = .upcoming) {
        switch mode {
        case .upcoming: upcoming.showMonth(offset: offset, calendar: calendar)
        case .past: past.showMonth(offset: offset, calendar: calendar)
        }
    }

    func canPageBack(_ mode: Mode) -> Bool { window(mode).canPageBack(calendar) }
    func canPageForward(_ mode: Mode) -> Bool { window(mode).canPageForward(calendar) }
    func visibleGrid(_ mode: Mode) -> [Date?] { window(mode).visibleGrid(calendar) }

    // MARK: Text

    /// Monday-first single-letter weekday headings.
    var weekdaySymbols: [String] {
        let symbols = Self.formatter(for: calendar).veryShortStandaloneWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
        return Array(symbols[1...] + symbols[..<1])
    }

    func monthTitle(_ month: Date) -> String {
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = calendar.isDate(month, equalTo: today, toGranularity: .year) ? "MMMM" : "MMMM yyyy"
        return formatter.string(from: month)
    }

    /// Header title: the visible date range when collapsed, or the expanded month.
    func title(_ mode: Mode) -> String {
        collapsedRange(mode) ?? monthTitle(window(mode).visibleMonth)
    }

    /// Collapsed title range, e.g. "Nov 2–15" or "Nov 30 – Dec 13".
    func collapsedRange(_ mode: Mode) -> String? {
        let win = window(mode)
        guard !win.isExpanded, let last = win.collapsedGrid(calendar).last else { return nil }
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = "MMM d"
        let first = formatter.string(from: win.visibleWeekStart)
        if calendar.isDate(win.visibleWeekStart, equalTo: last, toGranularity: .month) {
            return "\(first)–\(calendar.component(.day, from: last))"
        }
        return "\(first) – \(formatter.string(from: last))"
    }

    /// Short month label for a collapsed cell that starts a new month (not the first cell).
    func monthMarker(for day: Date, mode: Mode) -> String? {
        let win = window(mode)
        guard !win.isExpanded, calendar.component(.day, from: day) == 1, day != win.visibleWeekStart else { return nil }
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = "MMM"
        return formatter.string(from: day)
    }

    /// Picks the calendar isn't showing: "Also 2 in Dec, 1 in Jan" or "Picked Sun, Oct 12".
    func elsewhereSummary(_ mode: Mode) -> String? {
        let win = window(mode)
        let formatter = Self.formatter(for: calendar)
        if mode == .past {
            guard !win.isVisible(pastDate, calendar: calendar) else { return nil }
            formatter.dateFormat = calendar.isDate(pastDate, equalTo: today, toGranularity: .year) ? "EEE, MMM d" : "EEE, MMM d, yyyy"
            return "Picked \(formatter.string(from: pastDate))"
        }
        formatter.dateFormat = "MMM"
        var counts: [(month: Date, count: Int)] = []
        for day in sortedSelectedDates where !win.isVisible(day, calendar: calendar) {
            let month = CalendarWindow.monthStart(of: day, in: calendar)
            if counts.last?.month == month { counts[counts.count - 1].count += 1 } else { counts.append((month, 1)) }
        }
        guard !counts.isEmpty else { return nil }
        return "Also " + counts.map { "\($0.count) in \(formatter.string(from: $0.month))" }.joined(separator: ", ")
    }

    /// "Yesterday" or "Sun, Oct 12": the past pick, shown beside When.
    var pastDateHint: String {
        if pastDate == today { return "Today" }
        if pastDate == yesterday { return "Yesterday" }
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = calendar.isDate(pastDate, equalTo: today, toGranularity: .year) ? "EEE, MMM d" : "MMM d, yyyy"
        return formatter.string(from: pastDate)
    }

    func accessibilityLabel(for day: Date) -> String {
        let formatter = Self.formatter(for: calendar)
        formatter.dateFormat = "EEEE, MMMM d"
        let text = formatter.string(from: day)
        if calendar.isDate(day, inSameDayAs: today) { return "Today, \(text)" }
        if calendar.isDate(day, inSameDayAs: yesterday) { return "Yesterday, \(text)" }
        return text
    }

    // MARK: Refresh

    /// Returns true when the calendar changed. Upcoming picks that left the range
    /// are dropped; a past pick that left its range falls back to yesterday.
    @discardableResult
    mutating func refresh(now: Date = Date(), calendar newCalendar: Calendar = .current) -> Bool {
        let newToday = newCalendar.startOfDay(for: now)
        guard newToday != today || newCalendar != calendar else { return false }
        let old = calendar
        func civil(_ date: Date) -> Date? {
            newCalendar.date(from: old.dateComponents([.era, .year, .month, .day], from: date)).map { newCalendar.startOfDay(for: $0) }
        }
        let ranges = Self.ranges(today: newToday, calendar: newCalendar)
        let kept = selectedDates.compactMap(civil).filter { isEditing || ($0 >= ranges.upcoming.first && $0 <= ranges.upcoming.last) }
        let newPast = civil(pastDate).flatMap { $0 >= ranges.past.first && $0 <= ranges.past.last ? $0 : nil }
        let first = isEditing ? min(ranges.past.first, kept.min() ?? ranges.past.first) : ranges.upcoming.first
        let last = isEditing ? max(ranges.upcoming.last, kept.max() ?? ranges.upcoming.last) : ranges.upcoming.last
        upcoming.rebase(firstDay: first, lastDay: last, from: old, to: newCalendar)
        past.rebase(firstDay: ranges.past.first, lastDay: ranges.past.last, from: old, to: newCalendar)
        calendar = newCalendar
        today = newToday
        selectedDates = Set(kept)
        pastDate = newPast ?? Self.dayBefore(newToday, calendar: newCalendar)
        past.reveal(pastDate, calendar: newCalendar)
        return true
    }

    // MARK: Helpers

    private static func ranges(today: Date, calendar: Calendar) -> (upcoming: (first: Date, last: Date), past: (first: Date, last: Date)) {
        let ahead = calendar.date(byAdding: .month, value: rangeMonths, to: today) ?? today
        let back = calendar.date(byAdding: .month, value: -rangeMonths, to: today) ?? today
        return ((today, calendar.startOfDay(for: ahead)), (calendar.startOfDay(for: back), today))
    }

    private static func dayBefore(_ day: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: -1, to: day) ?? day)
    }

    private static func formatter(for calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        return formatter
    }
}
