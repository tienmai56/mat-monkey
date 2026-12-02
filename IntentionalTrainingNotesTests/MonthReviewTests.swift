import XCTest
@testable import IntentionalTrainingNotes

/// A month in review: when the entry shows, what each card counts, and that the
/// Silverback's fixed lines always fill in cleanly.
final class MonthReviewTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4
        return c
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 18, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private var october: MonthReviewPeriod { MonthReviewPeriod.month(containing: date(10, 15), calendar: calendar) }
    private let me = Person(id: "me", name: "Sam Rivera", belt: .blue, stripes: 2, gym: "Ronin BJJ", hue: .coral)

    private func session(_ id: String, _ start: Date, host: String = "me", going: [String] = [], declined: [String] = [],
                         photos: [String] = [], focus: [String] = []) -> Session {
        var people = going.map { Attendee(id: $0, status: .going) } + declined.map { Attendee(id: $0, status: .declined) }
        if host != "me", !going.contains("me"), !declined.contains("me") { people.append(Attendee(id: "me", status: .invited)) }
        return Session(id: id, title: id, day: "Sat", date: 3, month: "Oct", time: "6:30 PM", gym: "Ronin BJJ", organizer: host,
                       people: people, focusItems: focus.map { TrainingFocus(title: $0) }, startsAt: start, photos: photos)
    }

    private func log(_ id: String, _ day: String) -> QuickLog {
        QuickLog(id: id, loggedOn: day, loggedAt: date(10, Int(day.suffix(2)) ?? 1), timezone: calendar.timeZone.identifier)
    }

    private func review(sessions: [Session] = [], logs: [QuickLog] = [], hits: [String: [QuickLogHit]] = [:], goals: [MatGoal] = [],
                        topic: MonthReviewTopicAnswer = .unavailable) -> MonthReview {
        MonthReview.make(period: october, me: me, sessions: sessions, start: { $0.startsAt ?? .distantPast }, quickLogs: logs,
                         hitsByID: hits, goals: goals,
                         person: { Person(id: $0, name: $0.capitalized, belt: .white, stripes: 0, gym: "", hue: .mint) },
                         topicAnswer: topic, calendar: calendar)
    }

    // MARK: Window

    func testEntryShowsOnTheFirstTwoDaysOfTheMonthOnly() throws {
        XCTAssertNil(MonthReviewPeriod.current(at: date(10, 31, 23, minute: 59), calendar: calendar), "not before the month ends")
        let opening = try XCTUnwrap(MonthReviewPeriod.current(at: date(11, 1, 0), calendar: calendar))
        XCTAssertEqual(opening.key, "2026-10")
        XCTAssertEqual(opening.monthName, "October")
        XCTAssertEqual(opening.dayCount, 31)
        XCTAssertEqual(opening.leadingBlanks, 3, "October 1 2026 is a Thursday")
        XCTAssertEqual(opening.lastDayName, "Monday", "the 2nd is its last day")
        XCTAssertEqual(MonthReviewPeriod.current(at: date(11, 2, 23, minute: 59), calendar: calendar)?.key, "2026-10")
        XCTAssertNil(MonthReviewPeriod.current(at: date(11, 3, 0), calendar: calendar), "gone after two days")
    }

    func testJanuaryReviewsDecember() throws {
        let january = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))!
        let period = try XCTUnwrap(MonthReviewPeriod.current(at: january, calendar: calendar))
        XCTAssertEqual(period.key, "2026-12")
        XCTAssertEqual(period.ordinal, 2026 * 12 + 12)
    }

    func testReviewIsUnavailableWhenTheMemberJoinedInTheNewMonth() {
        let period = MonthReviewPeriod.month(containing: date(12, 15), calendar: calendar)
        let boundary = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        XCTAssertTrue(period.isAvailable(toMemberWhoJoined: boundary.addingTimeInterval(-1)))
        XCTAssertFalse(period.isAvailable(toMemberWhoJoined: boundary))
        XCTAssertFalse(period.isAvailable(toMemberWhoJoined: boundary.addingTimeInterval(86_400)))
    }

    @MainActor func testLiveActivityHidesTheReviewForANewMember() {
        let appCalendar = TrainingCalendar.calendar
        let now = appCalendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 9))!
        let boundary = appCalendar.dateInterval(of: .month, for: now)!.start
        let model = AppModel(live: true)
        model.isSignedIn = true
        model.me = me
        model.accountCreatedAt = boundary
        XCTAssertNil(model.monthReviewPeriod(at: now))
        model.accountCreatedAt = boundary.addingTimeInterval(-1)
        XCTAssertEqual(model.monthReviewPeriod(at: now)?.key, "2026-10")
    }

    // MARK: Counts

    func testCountsSessionsYouCreatedOrJoinedInThatMonthOnly() {
        let r = review(sessions: [
            session("hosted", date(10, 3), going: ["lena"]),
            session("joined", date(10, 13), host: "lena", going: ["me", "kenji"]),
            session("declined", date(10, 20), host: "kenji", declined: ["me"]),
            session("invited", date(10, 21), host: "kenji"),
            session("september", date(9, 30), going: ["lena"]),
            session("november", date(11, 1), going: ["lena"]),
        ])
        XCTAssertEqual(r.sessions.map(\.id), ["hosted", "joined"])
        XCTAssertEqual(r.hostedCount, 1)
        XCTAssertEqual(r.joinedCount, 1)
        XCTAssertEqual(r.plannedDays, [3, 13])
    }

    func testDaysTrainedCountEachQuickLogDayOnce() {
        let r = review(logs: [log("a", "2026-10-01"), log("b", "2026-10-01"), log("c", "2026-10-31"),
                              log("old", "2026-09-30"), log("new", "2026-11-01")])
        XCTAssertEqual(r.loggedDays, [1, 31])
        XCTAssertEqual(r.dayCount, 2)
        XCTAssertEqual(r.restDays, 29)
    }

    func testPartnerIsWhoeverSharedTheMostSessions() {
        let r = review(sessions: [
            session("a", date(10, 3), going: ["lena", "kenji"]),
            session("b", date(10, 10), host: "lena", going: ["me"]),
            session("c", date(10, 17), going: ["lena"]),
            session("d", date(10, 24), going: ["kenji"]),
        ])
        XCTAssertEqual(r.partner, MonthReview.Partner(id: "lena", name: "Lena", sessions: 3))
        XCTAssertNil(review(sessions: [session("solo", date(10, 3))]).partner, "a solo month has no partner")
    }

    func testTechniquesSumAcrossLogsByNameAndIgnoreOtherMonths() {
        let hits: [String: [QuickLogHit]] = [
            "a": [QuickLogHit(id: "armbar", name: "Armbar", count: 4), QuickLogHit(id: "hh", name: "Heel hook", count: 6)],
            "b": [QuickLogHit(id: "armbar-2", name: "armbar", count: 7)],
            "old": [QuickLogHit(id: "armbar", name: "Armbar", count: 99)],
        ]
        let r = review(logs: [log("a", "2026-10-05"), log("b", "2026-10-06"), log("old", "2026-09-30")], hits: hits)
        XCTAssertEqual(r.techniques.map(\.count), [11, 6])
        XCTAssertEqual(r.topTechnique?.name.lowercased(), "armbar")
    }

    func testPhotosCountSessionsWithAndWithoutOne() {
        let r = review(sessions: [
            session("a", date(10, 3), photos: ["/a1.jpg", "/a2.jpg"]),
            session("b", date(10, 10), photos: ["/b.mp4"]),
            session("c", date(10, 17)),
        ])
        XCTAssertEqual(r.photos, ["/a1.jpg", "/a2.jpg"], "videos are left out")
        XCTAssertEqual(r.photoSessionCount, 1)
        XCTAssertEqual(r.sessionsWithoutPhoto, 2)
    }

    // MARK: Topic

    func testTopicGuessUsesSessionGoalsThatAreNewThisMonth() {
        let sessions = [
            session("earlier", date(9, 20), focus: ["Knee cut"]),
            session("a", date(10, 6), focus: ["Knee cut", "Half guard sweeps"]),
            session("b", date(10, 13), focus: ["Half guard sweeps"]),
        ]
        let guess = review(sessions: sessions)
        XCTAssertEqual(guess.topic, "Half guard sweeps")
        XCTAssertEqual(guess.topicEntries.filter(\.earlier).map(\.text), ["Knee cut"], "ongoing work is marked as earlier")
        XCTAssertEqual(review(sessions: sessions, topic: .topic("Half guard")).topic, "Half guard", "the service's answer wins")
        XCTAssertNil(review(sessions: sessions, topic: .none).topic, "and so does its 'nothing new'")
    }

    func testNewGoalsCountAsNewAndNothingWrittenMeansNoRequest() {
        let created = Int(date(10, 6).timeIntervalSince1970 * 1000)
        let goal = MatGoal(id: "g\(created)", title: "Leg lock defense", notes: "Hide the heel first.")
        let old = MatGoal(id: "g\(Int(date(9, 1).timeIntervalSince1970 * 1000))", title: "Guard retention")
        let r = review(goals: [goal, old, MatGoal(id: "imported-1", title: "No date")])
        XCTAssertEqual(r.topic, "Leg lock defense")
        XCTAssertEqual(r.topicEntries.map(\.text), ["Leg lock defense", "Hide the heel first.", "Guard retention", "No date"])
        XCTAssertEqual(r.topicEntries.map(\.earlier), [false, false, true, true], "older and undated goals are context, never new")
        XCTAssertTrue(review(goals: [old]).topicEntries.isEmpty, "nothing new written: nothing to send")
    }

    // MARK: Commentary

    func testEveryLineFillsInForFullAndEmptyMonths() {
        let full = review(
            sessions: (1...9).map { session("s\($0)", date(10, $0 * 3), going: ["lena"], photos: $0 < 6 ? ["/p\($0).jpg"] : [], focus: ["Half guard sweeps"]) },
            logs: (1...14).map { log("l\($0)", String(format: "2026-10-%02d", $0 * 2)) },
            hits: ["l1": [QuickLogHit(id: "armbar", name: "Armbar", count: 11)]])
        for r in [full, review()] {
            for card in MonthReviewCard.allCases {
                let options = MonthReviewQuotes.lines(for: card, review: r)
                XCTAssertFalse(options.isEmpty, "\(card) has lines")
                for line in options {
                    let filled = MonthReviewQuotes.fill(line, review: r)
                    XCTAssertFalse(filled.contains("{") || filled.contains("}"), "unfilled slot in: \(line)")
                    XCTAssertFalse(filled.contains("  "), "an empty slot left a gap in: \(filled)")
                }
            }
        }
        XCTAssertEqual(MonthReviewQuotes.fill("{n} days out of {total}. The other {rest}.", review: full), "14 days out of 31. The other 17.")
    }

    func testEmptyCardsOfferTheFeatureThatFillsThem() {
        let empty = review()
        XCTAssertEqual(MonthReviewQuotes.action(for: .days, review: empty), .logToday)
        XCTAssertNil(MonthReviewQuotes.action(for: .technique, review: empty))
        XCTAssertEqual(MonthReviewQuotes.lines(for: .technique, review: empty), [
            "I know you landed something. In Activity, log the day and tap Log techniques. Let me brag."
        ])
        XCTAssertEqual(MonthReviewQuotes.action(for: .photos, review: empty), .planTraining)
        XCTAssertEqual(MonthReviewQuotes.action(for: .topic, review: empty), .addGoal)
        let unphotographed = review(sessions: [session("a", date(10, 3))])
        XCTAssertEqual(MonthReviewQuotes.action(for: .photos, review: unphotographed), .addPhoto)
        XCTAssertNil(MonthReviewQuotes.action(for: .sessions, review: unphotographed))
    }

#if DEBUG
    @MainActor func testMonthReviewPresetSeedsEveryDataDrivenCard() throws {
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 12))!
        let model = AppModel.monthReviewMock(now: now)
        let period = try XCTUnwrap(model.monthReviewPeriod(at: now))
        let seeded = model.monthReview(for: period)

        XCTAssertEqual(model.tab, .activity)
        XCTAssertEqual(seeded.sessionCount, 7)
        XCTAssertEqual(seeded.dayCount, 12)
        XCTAssertEqual(seeded.partner?.name, "Sarah")
        XCTAssertEqual(seeded.topTechnique, MonthReview.Technique(name: "Armbar", count: 9))
        XCTAssertEqual(seeded.photoSessionCount, 4)
        XCTAssertEqual(seeded.topic, "Half guard offense")
        XCTAssertFalse(seeded.topicEntries.isEmpty)
        XCTAssertNil(model.runtime, "the seed must remain a local preview")
    }
#endif

    func testALineHoldsForTheMonthAndChangesTheNext() {
        let r = review()
        let first = MonthReviewQuotes.line(for: .cover, review: r, seed: "account")
        XCTAssertEqual(first, MonthReviewQuotes.line(for: .cover, review: r, seed: "account"))
        let november = MonthReview.make(period: MonthReviewPeriod.month(containing: date(11, 15), calendar: calendar), me: me,
                                        sessions: [], start: { $0.startsAt ?? .distantPast }, quickLogs: [], hitsByID: [:], goals: [],
                                        person: { _ in self.me }, calendar: calendar)
        let next = MonthReviewQuotes.line(for: .cover, review: november, seed: "account")
        XCTAssertNotEqual(first.replacingOccurrences(of: "October", with: ""), next.replacingOccurrences(of: "November", with: ""))
    }
}
