import Foundation

// A month in review: a look back at last month's training, shown at the top of Activity
// for the first two days of a month. Everything is worked out on this device from data
// the app already has. The Silverback's commentary comes from the fixed library below;
// the only model call names the new topic (see `MonthReviewTopicAnswer`).

// MARK: - Period

/// The calendar month a review covers, and the two days it stays on Activity.
struct MonthReviewPeriod: Identifiable, Hashable {
    /// The review opens on the 1st and stays through the 2nd.
    static let visibleDays = 2

    /// First instant of the reviewed month.
    let start: Date
    /// First instant of the month after: the review is ready from here.
    let end: Date
    /// When the entry leaves Activity.
    let closes: Date
    /// "2026-10". Quick logs carry the same prefix in `loggedOn`.
    let key: String
    /// "October".
    let monthName: String
    /// Days in the reviewed month.
    let dayCount: Int
    /// Empty cells before the 1st in a Monday-first grid.
    let leadingBlanks: Int
    /// Year × 12 + month: rotates commentary so a line never repeats two months running.
    let ordinal: Int
    /// The last full day the entry is on Activity, e.g. "Monday".
    let lastDayName: String

    var id: String { key }

    /// The review on show at `now`: last month's, during the first two days of a month.
    static func current(at now: Date = Date(), calendar: Calendar = TrainingCalendar.calendar) -> MonthReviewPeriod? {
        guard let thisMonth = calendar.dateInterval(of: .month, for: now)?.start,
              let previous = calendar.date(byAdding: .month, value: -1, to: thisMonth) else { return nil }
        let period = month(containing: previous, calendar: calendar)
        return now >= period.end && now < period.closes ? period : nil
    }

    /// The review of whichever month holds `date`, whether or not it is on show.
    static func month(containing date: Date, calendar: Calendar = TrainingCalendar.calendar) -> MonthReviewPeriod {
        let interval = calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 0)
        let closes = calendar.date(byAdding: .day, value: visibleDays, to: interval.end) ?? interval.end
        let parts = calendar.dateComponents([.year, .month, .weekday], from: interval.start)
        let year = parts.year ?? 0, month = parts.month ?? 1
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "LLLL"
        let monthName = formatter.string(from: interval.start)
        formatter.dateFormat = "EEEE"
        let lastDay = calendar.date(byAdding: .day, value: -1, to: closes) ?? closes
        return MonthReviewPeriod(
            start: interval.start, end: interval.end, closes: closes,
            key: String(format: "%04d-%02d", year, month), monthName: monthName,
            dayCount: calendar.range(of: .day, in: .month, for: interval.start)?.count ?? 30,
            // Calendar weekdays run Sunday = 1; the grid starts on Monday.
            leadingBlanks: ((parts.weekday ?? 2) + 5) % 7,
            ordinal: year * 12 + month,
            lastDayName: formatter.string(from: lastDay))
    }

    func contains(_ date: Date) -> Bool { date >= start && date < end }
}

// MARK: - Topic

/// What the topic service said about the month's notes and goals.
enum MonthReviewTopicAnswer: Equatable {
    case topic(String)
    /// It read the entries and found no single new topic.
    case none
    /// Not reachable (offline, older backend, prototype): use the on-device guess.
    case unavailable
}

/// One line the member wrote, sent for topic naming. `earlier` marks what they were
/// already working on before the month, so the service can tell new from ongoing.
struct MonthReviewTopicEntry: Equatable {
    enum Kind: String { case goal, note, sessionGoal = "session_goal" }
    static let maxLength = 400
    static let maxEntries = 40
    private static let maxEarlier = 12

    var kind: Kind
    var text: String
    var earlier = false

    var payload: [String: Any] { ["kind": kind.rawValue, "text": text, "earlier": earlier] }

    init?(_ kind: Kind, _ text: String, earlier: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        self.kind = kind
        // The service only needs the gist of a long note to name its topic.
        self.text = String(trimmed.prefix(Self.maxLength))
        self.earlier = earlier
    }

    /// This month's lines first, then a few earlier ones for contrast, within the service's limit.
    static func limited(_ entries: [MonthReviewTopicEntry]) -> [MonthReviewTopicEntry] {
        let recent = entries.filter { !$0.earlier }.prefix(maxEntries - maxEarlier)
        let earlier = entries.filter(\.earlier).prefix(maxEarlier)
        return Array(recent) + Array(earlier)
    }
}

// MARK: - Review

/// Everything the eight cards show, resolved once for a period.
struct MonthReview: Equatable {
    struct Partner: Equatable {
        var id: String
        var name: String
        var sessions: Int
    }

    struct Technique: Equatable {
        var name: String
        var count: Int
    }

    struct Snippet: Equatable {
        var kind: MonthReviewTopicEntry.Kind
        var text: String
    }

    var period: MonthReviewPeriod
    var firstName: String

    /// Sessions you created or joined that month.
    var sessions: [Session] = []
    var hostedCount = 0
    /// Day numbers with a quick log.
    var loggedDays: Set<Int> = []
    /// Day numbers with a session you created or joined.
    var plannedDays: Set<Int> = []
    var partner: Partner?
    /// Summed hits, most landed first.
    var techniques: [Technique] = []
    /// Photos saved to that month's sessions, newest session first.
    var photos: [String] = []
    var photoSessionCount = 0
    /// The new topic: the service's answer when there is one, else the on-device guess.
    var topic: String?
    var topicSnippets: [Snippet] = []
    /// What the topic service would read. Empty when nothing was written that month.
    var topicEntries: [MonthReviewTopicEntry] = []

    var sessionCount: Int { sessions.count }
    var joinedCount: Int { sessionCount - hostedCount }
    var dayCount: Int { loggedDays.count }
    var restDays: Int { max(0, period.dayCount - dayCount) }
    var topTechnique: Technique? { techniques.first }
    /// Sessions that month with no saved photo.
    var sessionsWithoutPhoto: Int { max(0, sessionCount - photoSessionCount) }

    /// - Parameters:
    ///   - sessions: every loaded session; the month's own are picked out here.
    ///   - start: when a session starts (preview sessions only carry display text).
    ///   - person: looks up a training partner by id.
    ///   - topicAnswer: the topic service's answer for this period, when it has one.
    static func make(
        period: MonthReviewPeriod,
        me: Person,
        sessions all: [Session],
        start: (Session) -> Date,
        quickLogs: [QuickLog],
        hitsByID: [String: [QuickLogHit]],
        goals: [MatGoal],
        person: (String) -> Person,
        topicAnswer: MonthReviewTopicAnswer = .unavailable,
        calendar: Calendar = TrainingCalendar.calendar
    ) -> MonthReview {
        var review = MonthReview(period: period, firstName: me.firstName)

        // 1. Sessions you created or joined.
        let mine = all.filter { $0.organizer == "me" || $0.status(of: "me") == .going }
        let dated = mine.map { (session: $0, at: start($0)) }
        let month = dated.filter { period.contains($0.at) }.sorted { $0.at < $1.at }
        review.sessions = month.map(\.session)
        review.hostedCount = month.filter { $0.session.organizer == "me" }.count
        review.plannedDays = Set(month.map { calendar.component(.day, from: $0.at) })

        // 2. Days trained: one per day with a quick log.
        let monthLogs = quickLogs.filter { $0.loggedOn.hasPrefix(period.key + "-") }
        review.loggedDays = Set(monthLogs.compactMap { Int($0.loggedOn.suffix(2)) })

        // 3. Who you shared the most sessions with. Ties go to the most recent partner.
        var together: [String: (count: Int, last: Date)] = [:]
        for entry in month {
            let others = Set(entry.session.going + [entry.session.organizer]).subtracting(["me"])
            for id in others {
                let seen = together[id]
                together[id] = (count: (seen?.count ?? 0) + 1, last: max(seen?.last ?? entry.at, entry.at))
            }
        }
        if let best = together.max(by: { a, b in
            a.value.count != b.value.count ? a.value.count < b.value.count
                : a.value.last != b.value.last ? a.value.last < b.value.last : a.key > b.key
        }) {
            review.partner = Partner(id: best.key, name: person(best.key).firstName, sessions: best.value.count)
        }

        // 4. Technique hits from that month's quick logs, matched by name like Stats.
        var totals: [String: Technique] = [:]
        var seenLogs: Set<String> = []
        for log in monthLogs.sorted(by: { $0.loggedAt > $1.loggedAt }) where seenLogs.insert(log.id).inserted {
            for hit in hitsByID[QuickLog.canonicalID(log.id)] ?? [] where hit.count > 0 {
                let name = hit.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                // Logs run newest first, so the first spelling seen is the latest one.
                totals[name.lowercased(), default: Technique(name: name, count: 0)].count += hit.count
            }
        }
        review.techniques = totals.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }

        // 5. Photos saved to that month's sessions.
        for entry in month.reversed() {
            let photos = entry.session.sessionPhotos.compactMap(\.source).filter { !SessionMedia.isVideo($0) }
            if !photos.isEmpty { review.photoSessionCount += 1 }
            review.photos += photos.filter { !review.photos.contains($0) }
        }

        // 6. New topic, from goals started that month and session goals set that month.
        var entries: [MonthReviewTopicEntry] = []
        var guesses: [String] = []
        let newGoals = goals.filter { $0.createdAt.map(period.contains) == true }
            .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        for goal in newGoals {
            entries += [MonthReviewTopicEntry(.goal, goal.title)].compactMap { $0 }
            if !goal.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { guesses.append(goal.title) }
            let notes = [goal.notes] + goal.parts.flatMap { part in
                [part.title] + part.resolvedNotes.map(\.text)
            }
            entries += notes.compactMap { MonthReviewTopicEntry(.note, $0) }
        }
        let earlierFocus = Set(dated.filter { $0.at < period.start }
            .flatMap { $0.session.focusItems.map { Self.normalized($0.title) } })
        var focusCounts: [String: (title: String, count: Int)] = [:]
        for entry in month {
            for item in entry.session.focusItems {
                let detail = item.detailDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                let known = earlierFocus.contains(Self.normalized(item.title))
                entries += [MonthReviewTopicEntry(.sessionGoal, detail.isEmpty ? item.title : "\(item.title): \(detail)", earlier: known)]
                    .compactMap { $0 }
                let key = Self.normalized(item.title)
                if !known, !key.isEmpty {
                    focusCounts[key, default: (title: item.title, count: 0)].count += 1
                }
            }
        }
        guesses += focusCounts.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.title < $1.title }.map(\.title)
        let earlierGoals = goals.filter { ($0.createdAt ?? .distantPast) < period.start }
            .compactMap { MonthReviewTopicEntry(.goal, $0.title, earlier: true) }
        let written = entries.contains { !$0.earlier }
        review.topicEntries = written ? MonthReviewTopicEntry.limited(entries + earlierGoals) : []
        switch topicAnswer {
        case .topic(let topic): review.topic = topic
        case .none: review.topic = nil
        case .unavailable: review.topic = guesses.first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        if review.topic != nil {
            let recent = entries.filter { !$0.earlier }
            let note = recent.first { $0.kind == .note }
            let goal = recent.first { $0.kind == .sessionGoal }
            review.topicSnippets = [note, goal].compactMap { $0 }.map { Snippet(kind: $0.kind, text: $0.text) }
        }
        return review
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

extension MatGoal {
    /// Goals made on this device are named "g" + their creation time in milliseconds.
    /// Imported or older goals have no readable date and never count as new.
    var createdAt: Date? {
        guard id.hasPrefix("g"), id.count >= 13, let milliseconds = Double(id.dropFirst()) else { return nil }
        return Date(timeIntervalSince1970: milliseconds / 1000)
    }
}

// MARK: - Commentary

/// The cards, in story order.
enum MonthReviewCard: String, CaseIterable, Identifiable {
    case cover, sessions, days, partner, technique, photos, topic, share
    var id: String { rawValue }
}

/// Where a card with nothing to show sends you.
enum MonthReviewAction: Equatable {
    case planTraining, logToday, logTechniques, addPhoto, addGoal

    var title: String {
        switch self {
        case .planTraining: "Plan a training"
        case .logToday: "Log today's training"
        case .logTechniques: "Log techniques"
        case .addPhoto: "Add a photo to a session"
        case .addGoal: "Start a goal"
        }
    }

    var icon: String? {
        switch self {
        case .logTechniques, .addGoal: return "plus"
        case .addPhoto: return "camera"
        case .planTraining, .logToday: return nil
        }
    }

    var note: String {
        switch self {
        case .planTraining: "Rolls are better with friends."
        case .logToday: "One tap on Activity. Private to you."
        case .logTechniques: "Subs, sweeps, passes. It saves as you tap."
        case .addPhoto: "Past sessions still take photos."
        case .addGoal: "Goals and their notes stay on this device."
        }
    }
}

/// The Silverback's lines. A fixed, reviewed library: nothing here is generated.
/// Voice: your favorite training partner. A little sassy, never guilt, never "we",
/// no emoji. Slots in braces are filled from the review.
enum MonthReviewQuotes {
    static let cover = [
        "Oss, {name}. I kept notes all month. Some of them are even flattering.",
        "{month} is in the books, {name}. I read the whole thing so you don't have to.",
        "Sit down, {name}. Nothing bad. I just have a few opinions about your {month}.",
        "{name}. I watched your whole {month}. Mostly impressed. Details inside.",
    ]

    static let sessionsNone = [
        "No sessions on the calendar in {month}. The mat didn't go anywhere. Pick a day and invite someone.",
        "A quiet {month} on the calendar. One plan with one friend fixes that faster than you'd think.",
        "Nothing planned in {month}. That's fine. The next open mat doesn't check your attendance record.",
    ]
    static let sessionsFew = [
        "{sessions} on the calendar. Small month, real mat time. Showing up counts every time.",
        "{sessions}. Not a lot, not nothing. The hard part is walking in, and you did that.",
        "{sessions} in {month}. Every one of them beat staying on the couch.",
    ]
    static let sessionsSome = [
        "{n} times you said \"I'll be there\" and then actually were. Rarer than a clean berimbolo.",
        "{sessions}. Your training partners are starting to plan around you. That's a compliment.",
        "{sessions} in {month}. That's a habit now. Sorry, I don't make the rules.",
        "{sessions} on the calendar and you made them. Somebody's guard got passed because of that.",
    ]
    static let sessionsMany = [
        "{sessions}. At this point the gym should charge you rent.",
        "{sessions} in one month. Your gi has asked me to request a day off.",
        "{n} times on the calendar, {n} times on the mat. Your laundry pile says thanks for nothing.",
        "{sessions}. I'd tell you to rest, but you clearly won't listen.",
    ]

    static let daysNoneWithSessions = [
        "I know you trained. I saw the tickets. But nobody tapped the day, so officially I've got nothing. One tap after class and I stop guessing.",
        "{sessions} on the calendar and zero days logged. I believe you. My paperwork doesn't. Tap the day next time.",
        "Your calendar says you trained. Your log pleads the fifth. One tap a day clears your name.",
    ]
    static let daysNone = [
        "No days logged in {month}. Next time you train, tap the day. It takes one second and I keep count.",
        "A blank month in the log. Clean slate. Tap the next day you train and it starts filling in.",
        "Nothing logged yet. The first tap is the hardest one, and it's still just a tap.",
    ]
    static let daysFew = [
        "{days} on the mat. A slow month still counts. Ask anyone who took a whole one off.",
        "{days} logged. Short list, all of it earned.",
        "{days} in {month}. The mat remembers you. Go say hi again soon.",
    ]
    static let daysSome = [
        "{n} days out of {total}. The other {rest} are called recovery. Very advanced technique.",
        "{days} logged. That's a rhythm. Protect it like your neck.",
        "{days} on the mat in {month}. Consistency is a sweep nobody sees coming.",
        "{n} days trained, {rest} days thinking about training. I count both.",
    ]
    static let daysMany = [
        "{days} out of {total}. Do you live here? Blink twice if you need a rest day.",
        "{days} logged. Your couch filed a missing person report.",
        "{n} days. More than half the month on the mat. Hydrate, and maybe call your family.",
        "{days} in {month}. I'm impressed, and slightly concerned for your joints.",
    ]

    static let partnerNone = [
        "A solo month. Respect. But rolls are better with friends, and you have people who'd say yes.",
        "No shared sessions in {month}. Invite one person to the next one. Worst case, you get a free drilling partner.",
        "Nobody on your tickets this month. Your training partners miss you. They'd never say it, so I will.",
    ]
    static let partnerOnce = [
        "One session with {partner}. That's how every good training partnership starts.",
        "You and {partner}, once this month. Make it twice in the next one.",
        "{partner} showed up for you this month. Return the favor soon.",
    ]
    static let partnerRegular = [
        "{times} with {partner}. At this point {partner} knows your guard better than you do. Keep them close.",
        "{times} together. {partner} has seen all your tricks and keeps coming back. That's loyalty.",
        "You and {partner}, {times} in {month}. Somewhere between training partners and a tag team.",
        "{times} with {partner}. Iron sharpens iron. Also, {partner} probably owes you a coffee.",
    ]

    static let techniqueNone = [
        "Either you hit nothing all month, or you hit plenty and told no one. My money's on the second. Count them next time.",
        "No techniques logged. I refuse to believe you landed nothing. Tap them in after your next log.",
        "Your hit list is empty. Not because you missed, because nobody wrote it down. Easy fix.",
    ]
    static let techniqueOnce = [
        "One {move} on the record. Everybody's highlight reel starts with one clip.",
        "{move}, landed once and logged. I saw it. It counts.",
        "A single {move}. Next month it brings friends.",
    ]
    static let techniqueSome = [
        "{n} of them. Your training partners would like a word.",
        "{move}, {times}. People are going to start seeing it coming. Do it anyway.",
        "{times} with the {move}. That's not luck anymore. That's a game.",
        "{n} landed. Somewhere a training partner is drilling the defense with your name on it.",
    ]

    static let photosNoneWithSessions = [
        "You were there. I believe you. Your camera roll doesn't. One sweaty group photo before everyone runs for the showers.",
        "{sessions} and zero evidence. Next time, one photo before the bow. Crooked is fine.",
        "No photos from {month}. The memories are real, the proof is missing. Fix it at the next one.",
    ]
    static let photosNone = [
        "No photos yet. Plan a session, take one after. Sweaty, smiling, slightly crooked. That's the one.",
        "An empty wall for now. The next session gets the first frame.",
    ]
    static let photosWithGaps = [
        "Sweaty, smiling, slightly crooked. {missed} got away without a photo, though. One snap before the bow next time.",
        "{photos} from the mat. Good ones. {missed} went undocumented, and I'll always wonder.",
        "{photos}. Proof you were there. The other {missed}, I'll have to take your word.",
    ]
    static let photosAll = [
        "A photo from every session. Sweaty, smiling, slightly crooked. That's the one.",
        "{photos}, and not one session left out. Your future self says thanks.",
        "Every session on camera. Somebody's the designated photographer, and I think it's you.",
    ]

    static let topicNone = [
        "Nothing new written down in {month}. Whatever keeps getting you caught, start a goal for it. That's the whole trick.",
        "No new notes or goals this month. Pick the position that annoys you most and write one line about it.",
        "A blank page for {month}. The thing you kept thinking about on the drive home? Write that down.",
    ]
    static let topicSome = [
        "New obsession detected. A month ago this page was blank. Keep writing it down, it's working.",
        "{topic}. You wrote it down, which already puts you ahead of most of the room.",
        "So it's {topic} now. Good choice. Stay curious, stay annoying about it.",
        "{topic} showed up in your notes and didn't leave. That's how it starts.",
    ]

    static let share = [
        "Showed up. Tapped some, got tapped some. Same time next month.",
        "A month on the mat, in one sentence. Go make the next one longer.",
        "That was {month}. The next one's already started.",
    ]

    /// The line for a card. The same member sees the same line all month, and never
    /// the same one two months in a row (wherever a bucket has more than one).
    static func line(for card: MonthReviewCard, review: MonthReview, seed: String) -> String {
        let options = lines(for: card, review: review)
        guard !options.isEmpty else { return "" }
        let index = (Int(hash(seed + card.rawValue) % UInt64(options.count)) + review.period.ordinal) % options.count
        return fill(options[index], review: review)
    }

    static func lines(for card: MonthReviewCard, review r: MonthReview) -> [String] {
        switch card {
        case .cover:
            return cover
        case .sessions:
            if r.sessionCount == 0 { return sessionsNone }
            if r.sessionCount <= 3 { return sessionsFew }
            return r.sessionCount <= 8 ? sessionsSome : sessionsMany
        case .days:
            if r.dayCount == 0 { return r.sessionCount > 0 ? daysNoneWithSessions : daysNone }
            if r.dayCount <= 5 { return daysFew }
            return r.dayCount <= 14 ? daysSome : daysMany
        case .partner:
            guard let partner = r.partner else { return partnerNone }
            return partner.sessions == 1 ? partnerOnce : partnerRegular
        case .technique:
            guard let top = r.topTechnique else { return techniqueNone }
            return top.count == 1 ? techniqueOnce : techniqueSome
        case .photos:
            if r.photos.isEmpty { return r.sessionCount > 0 ? photosNoneWithSessions : photosNone }
            return r.sessionsWithoutPhoto > 0 ? photosWithGaps : photosAll
        case .topic:
            return r.topic == nil ? topicNone : topicSome
        case .share:
            return share
        }
    }

    /// What a card with nothing to show offers instead. Nil when the card has its data.
    static func action(for card: MonthReviewCard, review r: MonthReview) -> MonthReviewAction? {
        switch card {
        case .sessions: return r.sessionCount == 0 ? .planTraining : nil
        case .days: return r.dayCount == 0 ? .logToday : nil
        case .partner: return r.partner == nil ? .planTraining : nil
        case .technique: return r.topTechnique == nil ? .logTechniques : nil
        case .photos:
            guard r.photos.isEmpty else { return nil }
            return r.sessionCount > 0 ? .addPhoto : .planTraining
        case .topic: return r.topic == nil ? .addGoal : nil
        case .cover, .share: return nil
        }
    }

    static func fill(_ template: String, review r: MonthReview) -> String {
        let move = r.topTechnique
        let slots: [String: String] = [
            "name": r.firstName.isEmpty ? "friend" : r.firstName,
            "month": r.period.monthName,
            "n": String(number(template, r)),
            "total": String(r.period.dayCount),
            "rest": String(r.restDays),
            "sessions": count(r.sessionCount, "session"),
            "days": count(r.dayCount, "day"),
            "partner": r.partner?.name ?? "",
            "times": count(template.contains("{move}") ? move?.count ?? 0 : r.partner?.sessions ?? 0, "time"),
            "move": move?.name ?? "",
            "photos": count(r.photos.count, "photo"),
            "missed": count(r.sessionsWithoutPhoto, "session"),
            "topic": r.topic ?? "",
        ]
        return slots.reduce(template) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
    }

    /// "{n}" means the number the line's own card is about.
    private static func number(_ template: String, _ r: MonthReview) -> Int {
        if cover.contains(template) || sessionsNone.contains(template) || sessionsFew.contains(template)
            || sessionsSome.contains(template) || sessionsMany.contains(template) { return r.sessionCount }
        if techniqueSome.contains(template) || techniqueOnce.contains(template) { return r.topTechnique?.count ?? 0 }
        return r.dayCount
    }

    static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    /// FNV-1a: stable across launches, unlike `Hasher`.
    static func hash(_ text: String) -> UInt64 {
        var value: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 { value = (value ^ UInt64(byte)) &* 1_099_511_628_211 }
        return value
    }
}

// MARK: - App state

extension AppModel {
    private static func monthReviewTopicKey(_ account: String, _ period: String) -> String {
        "matmonkeys.monthReview.topic.\(account).\(period)"
    }

    /// The review on Activity right now, if any. The prototype tools can show it any day.
    func monthReviewPeriod(at now: Date = Date()) -> MonthReviewPeriod? {
        guard isSignedIn, !me.name.isEmpty else { return nil }
        if let period = MonthReviewPeriod.current(at: now) { return period }
        return monthReviewPreview && !isLive ? MonthReviewPeriod.month(containing: now) : nil
    }

    func monthReview(for period: MonthReviewPeriod) -> MonthReview {
        MonthReview.make(
            period: period, me: me, sessions: calendarSessions, start: { self.startDate(of: $0) },
            quickLogs: quickLogs, hitsByID: quickLogHitsByID, goals: goals, person: { self.person($0) },
            topicAnswer: monthReviewTopicAnswer(period))
    }

    /// The saved answer for this account and month. "" records "nothing new".
    private func monthReviewTopicAnswer(_ period: MonthReviewPeriod) -> MonthReviewTopicAnswer {
        guard let saved = monthReviewTopics[period.key] else { return .unavailable }
        return saved.isEmpty ? .none : .topic(saved)
    }

    /// Opens the story from the Activity card or the push.
    func openMonthReview(at now: Date = Date()) {
        guard let period = monthReviewPeriod(at: now) else {
            if isSignedIn { showToast("That review has rolled off. The next one lands on the 1st.") }
            return
        }
        path = []
        setTab(.activity)
        monthReviewOpen = period
        Task { await loadMonthReviewTopic(period) }
    }

    /// Asks the topic service once per account and month, then keeps its answer on this
    /// device. Until it answers (or if it can't), the card shows the on-device guess.
    func loadMonthReviewTopic(_ period: MonthReviewPeriod) async {
        guard isLive, let runtime, let account = quickLogAccount else { return }
        let key = Self.monthReviewTopicKey(account, period.key)
        if monthReviewTopics[period.key] == nil, let saved = UserDefaults.standard.string(forKey: key) {
            monthReviewTopics[period.key] = saved
        }
        guard monthReviewTopics[period.key] == nil, !monthReviewTopicRequests.contains(period.key) else { return }
        let entries = monthReview(for: period).topicEntries
        guard !entries.isEmpty else { return }
        monthReviewTopicRequests.insert(period.key)
        defer { monthReviewTopicRequests.remove(period.key) }
        let answer = await runtime.monthReviewTopic(entries)
        // A sign-out or account switch while waiting must not save into the new account.
        guard quickLogAccount == account else { return }
        switch answer {
        case .topic(let topic): monthReviewTopics[period.key] = topic
        case .none: monthReviewTopics[period.key] = ""
        case .unavailable: return
        }
        UserDefaults.standard.set(monthReviewTopics[period.key], forKey: key)
    }

    /// A card's nudge: close the story and land where that data gets captured.
    func runMonthReviewAction(_ action: MonthReviewAction) {
        monthReviewOpen = nil
        path = []
        switch action {
        case .planTraining:
            go(.create())
        case .logToday:
            setTab(.activity)
            showToast("Tap today on This week. That's the whole log.")
        case .logTechniques:
            setTab(.activity)
            showToast("Log a day, then tap Log techniques.")
        case .addPhoto:
            setTab(.training)
            showToast("Open a past session to add its photo.")
        case .addGoal:
            setTab(.goals)
        }
    }
}
