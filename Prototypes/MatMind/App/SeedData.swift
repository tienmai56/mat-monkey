#if DEBUG || MAT_MIND_PROTOTYPE
import Foundation

/// Sample data from `ui_kits/app/data.js`. Photos: Unsplash (assets/photos).
enum SeedData {
    static let me = Person(id: "me", name: "Dani Alves", belt: .purple, stripes: 2, gym: "Tidewater BJJ",
                           hue: .coral, photo: "portrait-gi", email: "dani.alves@gmail.com", username: "dani")

    static let people: [String: Person] = [
        "sarah": Person(id: "sarah", name: "Sarah Lee", belt: .blue, stripes: 3, gym: "Tidewater BJJ", hue: .sky, username: "sarah",
                        monkey: MMMonkeyLook(mood: .grin, fur: .ginger, haircut: .topknot, head: .headband, eyes: .shades)),
        "alex": Person(id: "alex", name: "Alex Moreno", belt: .white, stripes: 3, gym: "Tidewater BJJ", hue: .mint, username: "alex",
                        monkey: MMMonkeyLook(mood: .side, fur: .midnight, haircut: .fringe)),
        "priya": Person(id: "priya", name: "Priya Nair", belt: .blue, stripes: 1, gym: "Tidewater BJJ", hue: .sun, username: "priya",
                        monkey: MMMonkeyLook(mood: .happy, fur: .smoke, haircut: .curls)),
        "kenji": Person(id: "kenji", name: "Kenji Ito", belt: .purple, stripes: 0, gym: "Tidewater BJJ", hue: .plum, username: "kenji",
                        monkey: MMMonkeyLook(mood: .focused, fur: .charcoal, haircut: .mohawk, head: .earguards, mouth: .mouthguard)),
        "jamie": Person(id: "jamie", name: "Jamie Cole", belt: .brown, stripes: 1, gym: "North Shore Grappling", hue: .plum, username: "jamie",
                        monkey: MMMonkeyLook(mood: .tired, fur: .midnight, haircut: .tuft)),
        "marco": Person(id: "marco", name: "Marco Silva", belt: .black, stripes: 2, gym: "Harbor Jiu-Jitsu", hue: .coral, username: "marco",
                        monkey: MMMonkeyLook(mood: .happy, fur: .charcoal, haircut: .clean)),
        "lena": Person(id: "lena", name: "Lena Park", belt: .white, stripes: 1, gym: "Tidewater BJJ", hue: .mint, username: "lena"),
        // People your partners train with (not your partners yet).
        "rafa": Person(id: "rafa", name: "Rafa Mendes", belt: .blue, stripes: 2, gym: "Tidewater BJJ", hue: .sun, username: "rafamendes"),
        "nina": Person(id: "nina", name: "Nina Okafor", belt: .purple, stripes: 1, gym: "Harbor Jiu-Jitsu", hue: .sky, username: "nina"),
        "tom": Person(id: "tom", name: "Tom Becker", belt: .white, stripes: 4, gym: "North Shore Grappling", hue: .mint, username: "tombecker"),
        "maya": Person(id: "maya", name: "Maya Chen", belt: .blue, stripes: 0, gym: "Tidewater BJJ", hue: .plum, username: "maya"),
        "mariana": Person(id: "mariana", name: "Mariana Costa", belt: .purple, stripes: 3, gym: "Harbor Jiu-Jitsu", hue: .sun, username: "mariana"),
        "chris": Person(id: "chris", name: "Chris Duarte", belt: .brown, stripes: 0, gym: "Harbor Jiu-Jitsu", hue: .coral, username: "chrisd"),
        // Only reachable through someone's partner list.
        "lucas": Person(id: "lucas", name: "Lucas Ferreira", belt: .brown, stripes: 2, gym: "Tidewater BJJ", hue: .coral, username: "lucasf"),
        "hana": Person(id: "hana", name: "Hana Sato", belt: .white, stripes: 2, gym: "Tidewater BJJ", hue: .sky, username: "hana"),
        "dev": Person(id: "dev", name: "Dev Patel", belt: .purple, stripes: 1, gym: "North Shore Grappling", hue: .mint, username: "devp"),
        "owen": Person(id: "owen", name: "Owen Brooks", belt: .black, stripes: 1, gym: "Tidewater BJJ", hue: .sun, username: "owen"),
    ]

    /// Each circle member's training partners.
    static let partnerLists: [String: [String]] = [
        "rafa": ["sarah", "alex", "kenji", "priya", "maya", "lucas", "hana", "dev", "owen"],
        "nina": ["marco", "jamie", "sarah", "chris", "mariana"],
        "tom": ["jamie", "priya", "dev"],
        "maya": ["sarah", "priya", "rafa", "hana"],
        "mariana": ["marco", "chris", "nina"],
        "chris": ["marco", "nina", "mariana"],
    ]

    static let circle: [CirclePerson] = [
        CirclePerson(id: "rafa", mutual: ["sarah", "alex", "kenji", "priya"]),
        CirclePerson(id: "nina", mutual: ["marco", "jamie", "sarah"]),
        CirclePerson(id: "tom", mutual: ["jamie", "priya"]),
        CirclePerson(id: "maya", mutual: ["sarah", "priya"]),
        CirclePerson(id: "mariana", mutual: ["marco"]),
        CirclePerson(id: "chris", mutual: ["marco"]),
    ]

    static let following: Set<String> = ["nina"]

    /// Activity suggestions: one member matched from your contacts, and teammates who
    /// list your gym but aren't in your circle yet.
    static let contactSuggestions: [Person] = ["dev"].compactMap { people[$0] }

    static func gymMates(for gym: String) -> [Person] {
        ["hana", "lucas", "owen"].compactMap { people[$0] }
            .filter { $0.gym.caseInsensitiveCompare(gym) == .orderedSame }
    }

    private static let T = true, F = false

    static let friends: [Friendship] = [
        Friendship(id: "sarah", weeks: [F, T, T, T, T, T, T, T, T], thisWeek: .pending, best: 8, together: 31),
        Friendship(id: "kenji", weeks: [F, F, T, F, F, F, F, T, T], thisWeek: .pending, best: 3, together: 9),
        Friendship(id: "alex", weeks: [T, F, F, F, F, F, T, T, T], thisWeek: .done, best: 5, together: 22),
        Friendship(id: "priya", weeks: [F, F, F, F, F, F, F, F, F], thisWeek: .done, best: 1, together: 2),
        Friendship(id: "jamie", weeks: [T, T, T, T, T, T, F, F, F], thisWeek: .pending, best: 12, together: 40, brokeAgo: "3 weeks ago"),
        Friendship(id: "marco", weeks: [T, T, T, F, F, F, F, F, F], thisWeek: .pending, best: 4, together: 7, brokeAgo: "6 weeks ago"),
    ]

    static let posts: [Post] = [
        Post(id: "p1", organizer: "sarah", title: "Sunday No-Gi open mat", gym: "Tidewater BJJ", date: "Sun, Nov 1", ago: "18h",
             photo: "roll-gi", participants: ["sarah", "me", "alex", "kenji"],
             caption: "Six rounds, zero ego. Alex finally hit that knee cut on me and will not stop talking about it.",
             likes: ["alex", "kenji", "priya", "jamie", "lena"], extraLikes: 19,
             comments: [Comment(who: "alex", text: "Took me four months. Worth it.", createdAt: ISO8601DateFormatter().date(from: "2026-11-01T18:20:00Z")), Comment(who: "kenji", text: "Rematch Thursday?", createdAt: ISO8601DateFormatter().date(from: "2026-11-01T19:05:00Z"))], time: "10:00 AM"),
        Post(id: "p2", organizer: "jamie", title: "Leg drag drilling", gym: "North Shore Grappling", date: "Sat, Oct 31", ago: "2d",
             photo: "coach-help", participants: ["jamie", "priya", "marco"],
             caption: "Slow reps, then positional rounds from the leg drag. Priya was a menace.",
             likes: ["priya", "marco"], extraLikes: 11,
             comments: [Comment(who: "priya", text: "Hips sore in the best way", createdAt: ISO8601DateFormatter().date(from: "2026-10-31T20:30:00Z"))], time: "12:15 PM"),
        Post(id: "p3", organizer: "me", title: "Friday fundamentals + rolls", gym: "Tidewater BJJ", date: "Fri, Oct 30", ago: "3d",
             photo: "group-class", participants: ["me", "sarah", "priya", "lena"],
             caption: "Brought Lena to her first open roll. She tapped me with a collar choke. Proud and slightly embarrassed.",
             likes: ["sarah", "lena", "alex"], extraLikes: 27,
             comments: [Comment(who: "lena", text: "I will be telling everyone about this", createdAt: ISO8601DateFormatter().date(from: "2026-10-31T02:15:00Z"))], time: "6:00 PM"),
        Post(id: "p4", organizer: "alex", title: "Early bird gi class", gym: "Tidewater BJJ", date: "Wed, Oct 28", ago: "5d",
             photo: "gym-throw", participants: ["alex", "me", "sarah"],
             caption: "6am crew. Takedown day.", likes: ["sarah"], extraLikes: 8, comments: [], time: "6:00 AM"),
        // Sessions Rafa trained in with your partners, so they're visible on Rafa's profile.
        Post(id: "p5", organizer: "kenji", title: "Morning drilling", gym: "Tidewater BJJ", date: "Tue, Oct 27", ago: "1w",
             photo: "floor-drill", participants: ["kenji", "rafa"],
             caption: "Fifty knee cuts each side. Kenji counted out loud the whole time.", likes: ["sarah"], extraLikes: 4, comments: [], time: "7:00 AM"),
        Post(id: "p6", organizer: "sarah", title: "Lunch rolls", gym: "Tidewater BJJ", date: "Mon, Oct 26", ago: "1w",
             photo: "roll-gi-2", participants: ["sarah", "rafa", "priya", "maya"],
             caption: "Five-minute rounds, short breaks. Priya's guard is getting sticky.", likes: ["priya", "alex"], extraLikes: 6, comments: [], time: "12:15 PM"),
        Post(id: "p7", organizer: "alex", title: "Closed guard fundamentals", gym: "Tidewater BJJ", date: "Thu, Oct 22", ago: "2w",
             photo: nil, participants: ["alex", "rafa"],
             caption: "Rafa walked me through hip bumps and the kimura trap. Hit both live.", likes: ["kenji"], extraLikes: 2, comments: [], time: "6:00 PM"),
    ]

    static let upcoming: [Session] = [
        Session(id: "s2", title: "Leg-lock study group", day: "Tue", date: 3, month: "Nov", time: "7:30 PM", gym: "North Shore Grappling",
                organizer: "jamie", privacy: .friends,
                people: [Attendee(id: "jamie", status: .going), Attendee(id: "marco", status: .going),
                         Attendee(id: "priya", status: .going), Attendee(id: "me", status: .invited)],
                note: "Heel hook entries from SLX. Bring a rash guard."),
        Session(id: "s3", title: "Lunch rolls", day: "Thu", date: 5, month: "Nov", time: "12:15 PM", gym: "Tidewater BJJ",
                organizer: "sarah", privacy: .friends,
                people: [Attendee(id: "sarah", status: .going), Attendee(id: "me", status: .going),
                         Attendee(id: "priya", status: .going), Attendee(id: "kenji", status: .invited)],
                note: "45 min, rounds only."),
        Session(id: "s1", title: "Saturday open mat", day: "Sat", date: 7, month: "Nov", time: "10:00 AM", gym: "Tidewater BJJ",
                organizer: "me", privacy: .link,
                people: [Attendee(id: "me", status: .going), Attendee(id: "sarah", status: .going), Attendee(id: "alex", status: .going),
                         Attendee(id: "kenji", status: .invited),
                         Attendee(id: "lena", status: .declined, declineNote: "Nursing an injury. Knee's still cranky, count me in for the next one!")],
                note: "All levels. Bring water, the mats get warm."),
    ]

    static let toComplete = Session(id: "c1", title: "Halloween no-gi open mat", day: "Sat", date: 31, month: "Oct", time: "10:00 AM",
                                    gym: "Tidewater BJJ", organizer: "me",
                                    people: ["me", "sarah", "alex", "priya", "kenji"].map { Attendee(id: $0, status: .going) })

    static let notifications: [AppNotification] = [
        AppNotification(id: "n0", kind: .goalShare, who: "kenji", session: "sg-berimbolo", text: "shared Berimbolo entries with you", time: "20m", unread: true),
        AppNotification(id: "n-goal-update", kind: .goalUpdate, who: "sarah", session: "sg-single-leg", text: "updated Single leg finish", time: "35m", unread: true),
        AppNotification(id: "n1", kind: .invite, who: "jamie", session: "s2", time: "20m", unread: true),
        AppNotification(id: "n-declined", kind: .declined, who: "lena", session: "s1", text: "can't make Saturday open mat",
                        quote: "Nursing an injury. Knee's still cranky, count me in for the next one!", time: "1h", unread: true),
        AppNotification(id: "n2", kind: .joined, who: "alex", session: "s1", text: "joined Saturday open mat", time: "2h", unread: true),
        AppNotification(id: "n3", kind: .comment, who: "kenji", session: "p1", text: "commented on Sunday No-Gi open mat", quote: "Rematch Thursday?",
                        photo: "roll-gi", time: "16h", unread: true),
        AppNotification(id: "n4", kind: .published, who: "sarah", session: "p1", text: "shared Sunday No-Gi open mat. You're in it.", photo: "roll-gi", time: "18h"),
        AppNotification(id: "n5", kind: .joined, who: "sarah", session: "s1", text: "joined Saturday open mat", time: "1d"),
        AppNotification(id: "n6", kind: .like, who: "priya", session: "p3", text: "liked your memory", photo: "group-class", time: "1d"),
        AppNotification(id: "n7", kind: .friend, who: "lena", text: "started following you", time: "2d"),
    ]

    static let goals: [MatGoal] = [
        MatGoal(id: "g1", title: "Single leg from standing", position: "Standup",
                parts: [
                    GoalPart(id: "g1-grip", title: "Grip on the near leg",
                             notes: "- Cup behind the knee, not the ankle\n- Pull the leg tight to my chest",
                             link: "https://www.youtube.com/watch?v=single-leg-finishes&t=102",
                             photos: ["coach-help", "floor-drill"]),
                    GoalPart(id: "g1-head", title: "Head position", notes: "Head inside, ear on the hip"),
                    GoalPart(id: "g1-sprawl", title: "Defending the sprawl", notes: "Run the pipe if they sprawl"),
                ]),
        MatGoal(id: "g2", title: "RNC from back mount", position: "Back",
                notes: "Win the hand fight first. Hide the choking hand behind their head.",
                links: ["https://www.youtube.com/watch?v=rnc-details"]),
        MatGoal(id: "g3", title: "Knee cut vs. half guard", position: "Passing",
                notes: "Crossface before the cut. Keep the knee heavy on their thigh.",
                photos: ["bw-sweep", "floor-drill"]),
        MatGoal(id: "g4", title: "Shrimp to recover guard", position: "Escapes"),
    ]

    /// Goals training partners shared with you: one waiting for an answer, two accepted.
    static let sharedGoals: [SharedGoal] = [
        SharedGoal(id: "sg-berimbolo", owner: "kenji", title: "Berimbolo entries",
                   notes: "Off the De La Riva hook only. Don't force it from closed guard.",
                   links: ["https://www.youtube.com/watch?v=berimbolo-entries"],
                   parts: [
                       GoalPart(id: "sg-b1", title: "Hook and grips", notes: "- Cross collar grip first\n- Hook deep behind the knee"),
                       GoalPart(id: "sg-b2", title: "Invert", link: "https://www.youtube.com/watch?v=berimbolo-invert&t=95"),
                   ],
                   status: .pending, sharedAt: Date().addingTimeInterval(-20 * 60)),
        SharedGoal(id: "sg-single-leg", owner: "sarah", title: "Single leg finish",
                   notes: "Head on the hip, not the chest. Run the pipe before they sprawl.",
                   links: ["https://www.bjjfanatics.com/single-leg", "https://www.youtube.com/watch?v=single-leg-chain"],
                   photos: ["roll-gi", "floor-drill"],
                   parts: [
                       GoalPart(id: "sg-s1", title: "Entry from collar tie", notes: "- Snap the head down first\n- Level change, don't reach", photos: ["coach-help", "team-lineup"]),
                       GoalPart(id: "sg-s2", title: "Run the pipe", notes: "Corner, don't lift.", link: "https://www.youtube.com/watch?v=run-the-pipe&t=102"),
                       GoalPart(id: "sg-s3", title: "Knee tap backup", notes: "If they whizzer, switch to the knee tap."),
                   ],
                   status: .accepted, sharedAt: Date().addingTimeInterval(-2 * 3600)),
        SharedGoal(id: "sg-closed-guard", owner: "kenji", title: "Closed guard breaks",
                   notes: "Posture first. Two hands on the belt line, then stand.",
                   photos: ["bw-sweep"],
                   status: .accepted, sharedAt: Date().addingTimeInterval(-3 * 86400)),
    ]

    /// Session id → goal id, for the sessions you've attached a goal to.
    static let sessionGoals: [String: String] = ["s1": "g1"]

    static let gyms = ["Tidewater BJJ", "North Shore Grappling", "Harbor Jiu-Jitsu", "Eastside MMA"]
    static let cameraRoll = ["roll-gi-2", "team-lineup", "floor-drill", "grapple-match", "bw-sweep", "roll-gi"]
}

// Calendar fixtures are preview-only. Live AppModel starts with no records.
enum QuickLogMockScenario: String, CaseIterable, Identifiable {
    case upcomingPrompt, noQuickLogs, quickLogs, techniqueStats, hostPlan, guestPlan, startsLater
    var id: String { rawValue }
    var title: String {
        switch self {
        case .upcomingPrompt: "Upcoming prompt"
        case .noQuickLogs: "No quick logs"
        case .quickLogs: "Quick logs"
        case .techniqueStats: "Technique stats"
        case .hostPlan: "Host plan"
        case .guestPlan: "Guest plan"
        case .startsLater: "Starts later"
        }
    }
}

extension SeedData {
    /// A full, date-relative month for exercising every Month Review card.
    /// Preview code only: live accounts continue to use their own sessions and private logs.
    static func monthReview(now: Date) -> (
        sessions: [Session], quickLogs: [QuickLog],
        hitsByID: [String: [QuickLogHit]], goals: [MatGoal]
    ) {
        let calendar = TrainingCalendar.calendar
        let period = MonthReviewPeriod.month(containing: now, calendar: calendar)

        func date(_ day: Int, hour: Int = 18) -> Date {
            let start = calendar.date(byAdding: .day, value: day - 1, to: period.start)!
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start)!
        }

        func session(
            _ id: String, day: Int, host: String = "me", partners: [String],
            photos: [String] = [], focus: [TrainingFocus] = []
        ) -> Session {
            let start = date(day)
            var seen: Set<String> = []
            let people = ([host, "me"] + partners)
                .filter { seen.insert($0).inserted }
                .map { Attendee(id: $0, status: .going, attended: true) }
            return Session(
                id: id, title: "Month review training", day: start.formatted(.dateTime.weekday(.abbreviated)),
                date: calendar.component(.day, from: start), month: start.formatted(.dateTime.month(.abbreviated)),
                time: start.formatted(.dateTime.hour().minute()), gym: "Tidewater BJJ", organizer: host,
                people: people, focusItems: focus, startsAt: start, photos: photos)
        }

        let halfGuard = TrainingFocus(
            title: "Half guard offense",
            children: [TrainingFocus(title: "Win the underhook before coming up")])
        let kneeCut = TrainingFocus(
            title: "Knee-cut passing",
            children: [TrainingFocus(title: "Pin the far shoulder before clearing the knee")])
        let sessions = [
            session("month-review-02", day: 2, partners: ["sarah", "alex"], photos: ["roll-gi"], focus: [halfGuard]),
            session("month-review-06", day: 6, host: "sarah", partners: ["kenji"], focus: [halfGuard]),
            session("month-review-10", day: 10, partners: ["sarah"], photos: ["floor-drill"], focus: [halfGuard, kneeCut]),
            session("month-review-14", day: 14, partners: ["sarah", "priya"], focus: [halfGuard]),
            session("month-review-18", day: 18, host: "kenji", partners: ["sarah"], photos: ["coach-help"], focus: [halfGuard]),
            session("month-review-22", day: 22, partners: ["sarah"], focus: [kneeCut]),
            session("month-review-27", day: 27, host: "sarah", partners: ["alex"], photos: ["group-class"], focus: [halfGuard]),
            // Earlier context lets the topic service distinguish ongoing work from this month's new focus.
            session("month-review-earlier", day: 1, partners: ["sarah"], focus: [kneeCut])
        ].enumerated().map { index, value in
            guard index == 7 else { return value }
            var earlier = value
            earlier.startsAt = calendar.date(byAdding: .day, value: -10, to: period.start)
            return earlier
        }

        let logDays = [2, 4, 6, 8, 10, 12, 14, 17, 20, 22, 25, 27]
        let quickLogs = logDays.map { day -> QuickLog in
            let loggedAt = date(day, hour: 7)
            return QuickLog(
                id: String(format: "month-review-log-%02d", day),
                loggedOn: TrainingCalendar.key(loggedAt), loggedAt: loggedAt,
                timezone: calendar.timeZone.identifier)
        }
        let hitsByID: [String: [QuickLogHit]] = [
            "month-review-log-02": [QuickLogHit(id: "armbar", name: "Armbar", count: 2),
                                    QuickLogHit(id: "heel-hook", name: "Heel hook", count: 3)],
            "month-review-log-10": [QuickLogHit(id: "armbar", name: "Armbar", count: 3),
                                    QuickLogHit(id: "back-take", name: "Back take", count: 1)],
            "month-review-log-20": [QuickLogHit(id: "armbar", name: "Armbar", count: 4),
                                    QuickLogHit(id: "heel-hook", name: "Heel hook", count: 3)],
            "month-review-log-27": [QuickLogHit(id: "back-take", name: "Back take", count: 2)]
        ]

        func goalID(_ createdAt: Date) -> String {
            "g\(Int(createdAt.timeIntervalSince1970 * 1000))"
        }
        let newGoalDate = calendar.date(byAdding: .day, value: 8, to: period.start)!
        let earlierGoalDate = calendar.date(byAdding: .day, value: -45, to: period.start)!
        let goals = [
            MatGoal(
                id: goalID(newGoalDate), title: "Half guard offense", position: "Half guard",
                notes: "Win the underhook, get to the knee, and come up on the single leg.",
                parts: [GoalPart(id: "month-review-underhook", title: "Underhook battle", notes: "Keep the elbow tight and bring my head under theirs.")]),
            MatGoal(id: goalID(earlierGoalDate), title: "Single-leg finishes", position: "Standup",
                    notes: "Keep chaining the run-the-pipe finish into the knee tap.")
        ]
        return (sessions, quickLogs, hitsByID, goals)
    }

    static func quickLogMockPlans(_ scenario: QuickLogMockScenario, now: Date) -> [Session] {
        let c = TrainingCalendar.calendar, today = c.startOfDay(for: now)
        let tomorrow = c.date(byAdding: .day, value: 1, to: today)!
        let future = c.date(bySettingHour: 19, minute: 0, second: 0, of: c.date(byAdding: .day, value: 2, to: today)!)!
        var plans = [mockSession("mock-future", title: "Open mat", start: future, host: "me")]
        if ![QuickLogMockScenario.noQuickLogs, .quickLogs, .techniqueStats].contains(scenario) {
            let start = scenario == .startsLater || scenario == .upcomingPrompt
                ? min(now.addingTimeInterval(3600), tomorrow.addingTimeInterval(-0.001))
                : max(today, now.addingTimeInterval(-3600))
            plans.insert(mockSession("mock-today", title: scenario == .guestPlan ? "Rolls with Kenji" : "No-gi training",
                                     start: start, host: scenario == .guestPlan ? "kenji" : "me"), at: 0)
        }
        return plans
    }

    static func quickLogMockLogs(_ scenario: QuickLogMockScenario, now: Date) -> [QuickLog] {
        if scenario == .noQuickLogs { return [] }
        let key = TrainingCalendar.key(now)
        var logs = calendarQuickLogs(now: now).filter { $0.loggedOn != key }
        if scenario == .quickLogs {
            logs += (0..<2).map { i in
                QuickLog(id: "mock-today-log-\(i)", loggedOn: key, loggedAt: now.addingTimeInterval(Double(i - 2) * 60),
                         timezone: TimeZone.current.identifier)
            }
        }
        return logs
    }

    /// The Quick logs fixture includes actual hits, not just date markers.
    static var quickLogMockTodayHits: [String: [QuickLogHit]] {
        [
            "mock-today-log-0": [QuickLogHit(id: "heel-hook", name: "Heel hook", count: 2),
                                 QuickLogHit(id: "armbar", name: "Armbar", count: 1)],
            "mock-today-log-1": [QuickLogHit(id: "heel-hook", name: "Heel hook", count: 1),
                                 QuickLogHit(id: "back-take", name: "Back take", count: 2)]
        ]
    }

    /// Explicit review-only fixture; the installed app never calls this path.
    static func quickLogMockTechniques(now: Date) -> (logs: [QuickLog], hits: [String: [QuickLogHit]]) {
        let calendar = TrainingCalendar.calendar
        let thisMonday = TrainingCalendar.week(now)[0]
        let today = calendar.startOfDay(for: now)
        let samples = [
            ("heel-hook", "Heel hook", [1, 2, 0, 3, 1, 2, 2], [2, 0, 3, 1, 0, 2, 0]),
            ("armbar", "Armbar", [0, 2, 1, 0, 1, 2, 0], [1, 0, 2, 0, 1, 0, 1]),
            ("back-take", "Back take", [1, 0, 1, 2, 0, 1, 1], [0, 1, 0, 2, 0, 1, 0])
        ]
        var logs: [QuickLog] = []
        var hits: [String: [QuickLogHit]] = [:]
        for week in [-1, 0] {
            for day in 0..<7 {
                let date = calendar.date(byAdding: .day, value: week * 7 + day, to: thisMonday)!
                guard date <= today else { continue }
                let id = "mock-technique-\(week)-\(day)"
                let counts = samples.compactMap { sample -> QuickLogHit? in
                    let count = (week == -1 ? sample.2 : sample.3)[day]
                    return count > 0 ? QuickLogHit(id: sample.0, name: sample.1, count: count) : nil
                }
                guard !counts.isEmpty else { continue }
                logs.append(QuickLog(id: id, loggedOn: TrainingCalendar.key(date), loggedAt: date, timezone: calendar.timeZone.identifier))
                hits[id] = counts
            }
        }
        return (logs, hits)
    }

    static func quickLogMockCompleted(now: Date) -> [Session] {
        let c = TrainingCalendar.calendar
        let day = c.date(byAdding: .day, value: -2, to: now)!
        let start = c.date(bySettingHour: 7, minute: 0, second: 0, of: day)!
        var session = mockSession("mock-completed", title: "Morning rolls", start: start, host: "me")
        for i in session.people.indices { session.people[i].attended = true }
        return [session]
    }

    static func quickLogMockShared(now: Date) -> (session: Session, post: Post) {
        let c = TrainingCalendar.calendar
        let day = c.date(byAdding: .day, value: -1, to: now)!
        let start = c.date(bySettingHour: 19, minute: 0, second: 0, of: day)!
        var session = mockSession("mock-shared", title: "Evening rolls", start: start, host: "me")
        for i in session.people.indices { session.people[i].attended = true }
        let post = Post(id: "mock-shared-post", organizer: "me", title: session.title, gym: session.gym,
                        date: start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                        ago: "Yesterday", photo: "group-class", participants: session.going,
                        caption: "Good rounds with Kenji.", likes: [], extraLikes: 0, comments: [],
                        occurredAt: start, time: session.time)
        return (session, post)
    }

    private static func mockSession(_ id: String, title: String, start: Date, host: String) -> Session {
        let c = TrainingCalendar.calendar
        return Session(id: id, title: title, day: start.formatted(.dateTime.weekday(.abbreviated)),
                       date: c.component(.day, from: start), month: start.formatted(.dateTime.month(.abbreviated)),
                       time: start.formatted(.dateTime.hour().minute()), gym: "Tidewater BJJ", organizer: host, privacy: .link,
                       people: [Attendee(id: host, status: .going), Attendee(id: host == "me" ? "kenji" : "me", status: .going)],
                       startsAt: start)
    }

    static var quickLogs: [QuickLog] { calendarQuickLogs(now: Date()) }

    private static func calendarQuickLogs(now: Date) -> [QuickLog] {
        let c = TrainingCalendar.calendar, week = TrainingCalendar.week(now)
        var dates = [week[0]]
        for w in 1...16 {
            let monday = c.date(byAdding: .weekOfYear, value: -w, to: week[0])!
            dates += [monday, c.date(byAdding: .day, value: w % 5 + 1, to: monday)!]
        }
        return dates.enumerated().map { i, date in
            QuickLog(id: "sample-log-\(i)", loggedOn: TrainingCalendar.key(date),
                     loggedAt: c.date(bySettingHour: 7, minute: 10, second: 0, of: date)!, timezone: c.timeZone.identifier)
        }
    }
    /// Friends' open sessions for Activity › Open from your crew. You haven't answered either yet.
    static var openCrewSessions: [Session] {
        let c = TrainingCalendar.calendar, today = c.startOfDay(for: Date())
        func plan(_ id: String, _ title: String, offset: Int, hour: Int, gym: String, host: String, going: [String]) -> Session {
            let start = c.date(bySettingHour: hour, minute: 0, second: 0, of: c.date(byAdding: .day, value: offset, to: today)!)!
            return Session(id: id, title: title, day: start.formatted(.dateTime.weekday(.abbreviated)),
                           date: c.component(.day, from: start), month: start.formatted(.dateTime.month(.abbreviated)),
                           time: start.formatted(.dateTime.hour().minute()), gym: gym, organizer: host, privacy: .link,
                           people: ([host] + going).map { Attendee(id: $0, status: .going) }, startsAt: start)
        }
        return [plan("open-crew-1", "Friday night rounds", offset: 3, hour: 18, gym: "Tidewater BJJ", host: "lena", going: ["kenji", "sarah", "priya"]),
                plan("open-crew-2", "Sunday leg-lock club", offset: 5, hour: 11, gym: "Harbor Jiu-Jitsu", host: "marco", going: [])]
    }

    static var calendarPlans: [Session] {
        let c = TrainingCalendar.calendar, today = c.startOfDay(for: Date())
        func plan(_ id: String, offset: Int, host: String) -> Session {
            let start = c.date(bySettingHour: 19, minute: 0, second: 0, of: c.date(byAdding: .day, value: offset, to: today)!)!
            return Session(id: id, title: "\(start.formatted(.dateTime.weekday(.wide))) no-gi", day: start.formatted(.dateTime.weekday(.abbreviated)),
                           date: c.component(.day, from: start), month: start.formatted(.dateTime.month(.abbreviated)), time: "19:00", gym: "Tidewater BJJ",
                           organizer: host, privacy: .link, people: [Attendee(id: "me", status: .going), Attendee(id: "kenji", status: .going)], startsAt: start)
        }
        return [plan("calendar-today", offset: 0, host: "me"), plan("calendar-future", offset: 2, host: "me"),
                plan("calendar-guest", offset: -1, host: "kenji"), plan("calendar-second-plan", offset: -1, host: "me")]
    }
    static var calendarCompleted: [Session] {
        var s = calendarPlans[0]
        s = Session(id: "calendar-unshared", title: "Morning rolls", day: s.day, date: s.date, month: s.month,
                    time: "07:00", gym: s.gym, organizer: "me", people: s.people,
                    startsAt: TrainingCalendar.calendar.date(byAdding: .day, value: -2, to: Date()))
        for i in s.people.indices { s.people[i].attended = true }
        return [s]
    }
}
#endif
