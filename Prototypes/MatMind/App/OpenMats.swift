import Foundation
import MapKit

// MARK: - Free open mats

/// Where a submitted open mat is: waiting for a Mat Monkey admin, sent back with a note,
/// or live for everyone whose home gym is in the same city.
enum OpenMatStatus: String {
    case inReview = "in_review"
    case sentBack = "sent_back"
    case live
    case archived
}

enum OpenMatStyle: String, CaseIterable, Identifiable {
    case gi, nogi, both
    var id: String { rawValue }
    /// Segmented control label in the form.
    var tabLabel: String {
        switch self {
        case .gi: "Gi"
        case .nogi: "No-gi"
        case .both: "Both"
        }
    }
    /// Running text on tickets and details.
    var label: String { self == .both ? "Gi and no-gi" : tabLabel }
}

/// What a visitor can use on site. The raw values are the server's.
enum OpenMatAmenity: String, CaseIterable, Identifiable {
    case showers
    case giLoan = "gi_loan"
    case nogiLoan = "nogi_loan"
    case sandals
    case nailClippers = "nail_clippers"
    case towels
    case parking
    var id: String { rawValue }
    var label: String {
        switch self {
        case .showers: "Showers"
        case .giLoan: "Gi loan"
        case .nogiLoan: "No-gi loan"
        case .sandals: "In-house sandals"
        case .nailClippers: "Nail clippers"
        case .towels: "Towels"
        case .parking: "Parking"
        }
    }
    /// Lucide icons from assets/icons. Gi and no-gi loans share the shirt; their labels tell them apart.
    var icon: String {
        switch self {
        case .showers: "shower-head"
        case .giLoan, .nogiLoan: "shirt"
        case .sandals: "footprints"
        case .nailClippers: "scissors"
        case .towels: "towel-rack"
        case .parking: "square-parking"
        }
    }
}

/// One weekly open mat. `createdBy` is a local person ID ("me" for your own).
struct OpenMat: Identifiable, Hashable {
    let id: String
    var createdBy: String
    var creatorName: String
    var creatorUsername: String = ""
    var title: String
    var venue: String
    var city: String
    /// ISO weekday: 1 is Monday, 7 is Sunday.
    var weekday: Int
    /// A one-off's date as "yyyy-MM-dd"; nil for a weekly open mat.
    var occursOn: String? = nil
    /// Minutes after local midnight.
    var startsMinute: Int
    var endsMinute: Int
    var timezone: String = TimeZone.current.identifier
    var style: OpenMatStyle
    var amenities: [OpenMatAmenity]
    var note: String = ""
    var status: OpenMatStatus
    /// The admin's note. Only the creator and admins receive it.
    var reviewNote: String = ""
    /// The next date it happens, as "yyyy-MM-dd". Computed locally when the server didn't send one.
    var nextOn: String? = nil
    var goingCount: Int = 0
    /// Attendees for the next occurrence, excluding blocked people.
    var goingIDs: [String] = []
    var goingPeople: [Person] = []
    var meGoing = false

    static let weekdayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    /// The gym names every open mat, including listings with older custom titles.
    var displayTitle: String { venue.trimmingCharacters(in: .whitespacesAndNewlines) }

    var weekdayName: String { Self.weekdayNames[max(0, min(6, weekday - 1))] }
    /// Open mats show their start, like training sessions.
    var startTime: String { Self.clock(startsMinute) }
    var isOneOff: Bool { occursOn != nil }
    /// "Every Saturday · 11:00 AM", or "Sat, Nov 14 · 11:00 AM" for a one-off.
    var schedule: String {
        guard let occursOn, let date = Self.day(occursOn) else { return "Every \(weekdayName) · \(startTime)" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MMM d"
        return "\(formatter.string(from: date)) · \(startTime)"
    }

    /// "yyyy-MM-dd" as the start of that day in `calendar`.
    static func day(_ text: String, calendar: Calendar = .current) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.calendar = calendar
        parser.timeZone = calendar.timeZone
        parser.dateFormat = "yyyy-MM-dd"
        return parser.date(from: text)
    }

    static func dayText(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// ISO weekday (Monday 1 … Sunday 7) of a date.
    static func isoWeekday(_ date: Date, calendar: Calendar = .current) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }
    /// Friends going are named; the rest are a count, never a face.
    var othersGoing: Int { max(0, goingCount - goingIDs.count) }

    static func clock(_ minute: Int) -> String {
        let hour24 = (minute / 60) % 24, minutes = minute % 60
        let hour = hour24 % 12 == 0 ? 12 : hour24 % 12
        return String(format: "%d:%02d %@", hour, minutes, hour24 < 12 ? "AM" : "PM")
    }

    /// The next date, from the server or worked out from the weekday on this device.
    func nextDate(calendar: Calendar = .current, now: Date = Date()) -> Date {
        if let text = nextOn ?? occursOn, let date = Self.day(text, calendar: calendar) { return date }
        let today = calendar.startOfDay(for: now)
        let todayISO = Self.isoWeekday(today, calendar: calendar)
        var days = (weekday - todayISO + 7) % 7
        let minuteNow = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        if days == 0 && minuteNow >= endsMinute { days = 7 }
        return calendar.date(byAdding: .day, value: days, to: today) ?? today
    }

    /// The same ticket every other session uses: stub with the next date, gym and start time.
    func ticket(calendar: Calendar = .current) -> Session {
        let date = nextDate(calendar: calendar)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE"
        let day = formatter.string(from: date)
        formatter.dateFormat = "MMM"
        return Session(id: id, title: displayTitle, day: day, date: calendar.component(.day, from: date),
                       month: formatter.string(from: date), time: startTime, gym: venue, organizer: createdBy,
                       people: goingIDs.map { Attendee(id: $0, status: .going) })
    }
}

struct OpenMatBoard: Equatable {
    /// Whether this account reviews submissions (Profile › Account › Open mat review).
    var admin = false
    /// Your own open mats, newest first.
    var mine: [OpenMat] = []
    /// Live open mats in your city, soonest first.
    var live: [OpenMat] = []
    /// Every submission an admin can act on.
    var review: [OpenMat] = []
    /// Unpublished open mats for which you received a cancellation notification.
    var cancelled: [OpenMat] = []
    /// Your home gym's city as the server last saved it, for "New open mat near you".
    var homeCity: String? = nil
    /// City alerts are enabled by default; there is no account-level switch.
    var alerts = true
}

/// The open mat form, shared by Add and Fix and resend.
struct OpenMatDraft: Equatable {
    var id: String?
    var venue = ""
    var city = ""
    var weekday = 6
    /// Weekly on `weekday`, or once on `date`.
    var repeats = true
    var date: Date = Calendar.current.startOfDay(for: Date())
    var starts = "11:00 AM"
    var style: OpenMatStyle = .both
    var amenities: Set<OpenMatAmenity> = []
    var note = ""
    var timezone = TimeZone.current.identifier

    init() {}

    init(_ mat: OpenMat) {
        id = mat.id
        venue = mat.venue
        city = mat.city
        weekday = mat.weekday
        repeats = !mat.isOneOff
        if let occursOn = mat.occursOn, let day = OpenMat.day(occursOn) { date = day }
        starts = OpenMat.clock(mat.startsMinute)
        style = mat.style
        amenities = Set(mat.amenities)
        note = mat.note
        timezone = mat.timezone
    }

    /// Open mats have no end time in the form: they're kept for two hours after the start
    /// (until midnight at most), so one happening today stays joinable while it's on.
    static func endMinute(after start: Int) -> Int { min(start + 120, 24 * 60) }

    /// Minutes after midnight for "h:mm a".
    static func minutes(_ clock: String) -> Int? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "h:mm a"
        guard let date = formatter.date(from: clock) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What still needs fixing before it can be sent, in the order the form shows it.
    var problem: String? {
        if trimmed(venue).isEmpty { return "Add the gym." }
        if trimmed(city).isEmpty { return "Pick your gym from the suggestions so we can put it on the map." }
        guard let start = Self.minutes(starts) else { return "Pick a start time." }
        if !repeats {
            let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
            if date < today { return "Pick a date that hasn't happened yet." }
            let now = Date()
            let minuteNow = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
            if date == today && start <= minuteNow { return "That time has already passed today." }
        }
        return nil
    }

    var payload: [String: Any] {
        var body: [String: Any] = [
            "title": trimmed(venue),
            "venue": trimmed(venue), "city": trimmed(city), "weekday": dayOfWeek,
            "starts_minute": Self.minutes(starts) ?? 0, "ends_minute": Self.endMinute(after: Self.minutes(starts) ?? 0),
            "timezone": timezone, "style": style.rawValue,
            "amenities": OpenMatAmenity.allCases.filter { amenities.contains($0) }.map(\.rawValue),
            "note": trimmed(note)
        ]
        if let id { body["id"] = id }
        if !repeats { body["occurs_on"] = OpenMat.dayText(date) }
        return body
    }

    /// The weekday it falls on: the picked day, or the one-off's date.
    var dayOfWeek: Int { repeats ? weekday : OpenMat.isoWeekday(date) }
}

/// Apple Maps' city for a gym or address. Optional: the form's City field stays editable.
enum PlaceCity {
    @MainActor
    static func lookup(_ query: String) async -> String? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return nil }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        guard let response = try? await MKLocalSearch(request: request).start() else { return nil }
        return response.mapItems.lazy.compactMap { $0.placemark.locality }.first
    }
}

extension AppModel {
    /// Use the same invitation URL and sign-in continuation as a training link.
    /// Copying or opening it never answers the recipient's attendance choice.
    func copyOpenMatLink(_ id: String) async {
        guard !savingOpenMat, openMat(id)?.status == .live else { return }
        savingOpenMat = true
        defer { savingOpenMat = false }
        if isLive {
            guard let runtime, await runtime.copyOpenMatLink(id) else { return }
        }
        showToast("Invite link copied", .success)
    }

    var openMatsNearby: [OpenMat] { openMatBoard.live }
    var myOpenMats: [OpenMat] { openMatBoard.mine }
    /// Your newest submission that isn't live yet: shown on the Activity card.
    var pendingOpenMat: OpenMat? {
        openMatBoard.mine.first { $0.status == .inReview || $0.status == .sentBack }
    }
    var openMatsWaitingForReview: Int { openMatBoard.review.filter { $0.status == .inReview }.count }

    func openMat(_ id: String) -> OpenMat? {
        openMatBoard.mine.first { $0.id == id } ?? openMatBoard.live.first { $0.id == id }
            ?? openMatBoard.review.first { $0.id == id }
    }

    /// Finds your city from your home gym, then loads the board. Live, from open_mat_board;
    /// the preview keeps a local board.
    func loadOpenMats() async {
        let account = quickLogAccount
        let gym = me.gym.trimmingCharacters(in: .whitespacesAndNewlines)
        if gym != openMatCityGym || (!gym.isEmpty && openMatCity == nil) {
            openMatCityGym = gym
            openMatCity = nil
            if !gym.isEmpty && isLive {
                let city = await PlaceCity.lookup(gym)
                // The home gym may have changed while Maps answered.
                guard !Task.isCancelled, quickLogAccount == account, openMatCityGym == gym else { return }
                openMatCity = city
            } else if !gym.isEmpty {
                openMatCity = "San Francisco"
            }
        }
        if isLive {
            guard let runtime, let board = await runtime.openMatBoard(city: openMatCity ?? ""),
                  !Task.isCancelled, quickLogAccount == account, openMatCityGym == gym else { return }
            remember(board)
            openMatBoard = board
            await saveHomeCity(gym: gym, saved: board.homeCity)
        } else if !openMatPreviewSeeded {
            openMatPreviewSeeded = true
            openMatBoard = Self.previewOpenMats()
        }
    }

    /// Keeps the server's private copy of your city in step, so "New open mat near you"
    /// reaches you. A failed Maps lookup never clears a city that was saved before.
    private func saveHomeCity(gym: String, saved: String?) async {
        let city: String
        if gym.isEmpty { city = "" } else if let found = openMatCity { city = found } else { return }
        func key(_ text: String?) -> String {
            (text ?? "").lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        guard key(city) != key(saved), let runtime else { return }
        if await runtime.perform("set_home_city", ["city": city]) { openMatBoard.homeCity = city.isEmpty ? nil : city }
    }

    /// Creators outside your circle still get a name on their tickets.
    private func remember(_ board: OpenMatBoard) {
        for mat in board.mine + board.live + board.review + board.cancelled where mat.createdBy != "me" && people[mat.createdBy] == nil {
            listedPeople[mat.createdBy] = Person(id: mat.createdBy, name: mat.creatorName, belt: .white, stripes: 0,
                                                 gym: "", hue: .coral, username: mat.creatorUsername)
        }
    }

    /// Send a new open mat, or a fixed one, for review.
    func submitOpenMat(_ draft: OpenMatDraft) async -> Bool {
        guard !savingOpenMat, draft.problem == nil else { return false }
        savingOpenMat = true
        defer { savingOpenMat = false }
        if isLive {
            guard let runtime, await runtime.perform("submit_open_mat", draft.payload) else { return false }
            await loadOpenMats()
        } else {
            submitPreviewOpenMat(draft)
        }
        return true
    }

    /// Admins only: approve (note optional) or send back (note required).
    func reviewOpenMat(_ id: String, approve: Bool, note: String) async -> Bool {
        let remark = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !savingOpenMat, approve || !remark.isEmpty else { return false }
        savingOpenMat = true
        defer { savingOpenMat = false }
        if isLive {
            let payload: [String: Any] = ["id": id, "decision": approve ? "approve" : "send_back", "note": remark]
            guard let runtime, await runtime.perform("review_open_mat", payload) else { return false }
            await loadOpenMats()
        } else {
            reviewPreviewOpenMat(id, approve: approve, note: remark)
        }
        return true
    }

    /// Going (or not) to the next date of a live open mat.
    func setOpenMatGoing(_ id: String, _ going: Bool) async {
        guard !savingOpenMat, let mat = openMatBoard.live.first(where: { $0.id == id }), mat.meGoing != going else { return }
        savingOpenMat = true
        defer { savingOpenMat = false }
        if isLive {
            var payload: [String: Any] = ["id": id, "going": going]
            if let day = mat.nextOn { payload["occurs_on"] = day }
            guard let runtime, await runtime.perform("set_open_mat_attendance", payload) else { return }
            await loadOpenMats()
        } else {
            updatePreviewOpenMat(id) { mat in
                mat.meGoing = going
                mat.goingCount += going ? 1 : -1
                if going { mat.goingIDs.insert("me", at: 0) } else { mat.goingIDs.removeAll { $0 == "me" } }
            }
        }
        if going { showToast("You're going. See you on the mat.", .success) }
    }

    /// Organizer only: take the open mat off the map. Everyone going hears about it.
    func unpublishOpenMat(_ id: String) async -> Bool {
        guard !savingOpenMat else { return false }
        savingOpenMat = true
        defer { savingOpenMat = false }
        if isLive {
            guard let runtime, await runtime.perform("unpublish_open_mat", ["id": id]) else { return false }
            await loadOpenMats()
        } else {
            openMatBoard.mine.removeAll { $0.id == id }
            openMatBoard.live.removeAll { $0.id == id }
            openMatBoard.review.removeAll { $0.id == id }
        }
        return true
    }

    // MARK: Preview

    private func updatePreviewOpenMat(_ id: String, _ change: (inout OpenMat) -> Void) {
        for i in openMatBoard.mine.indices where openMatBoard.mine[i].id == id { change(&openMatBoard.mine[i]) }
        for i in openMatBoard.live.indices where openMatBoard.live[i].id == id { change(&openMatBoard.live[i]) }
        for i in openMatBoard.review.indices where openMatBoard.review[i].id == id { change(&openMatBoard.review[i]) }
    }

    private func submitPreviewOpenMat(_ draft: OpenMatDraft) {
        let body = draft.payload
        var mat = OpenMat(id: draft.id ?? UUID().uuidString, createdBy: "me", creatorName: me.name, creatorUsername: me.username,
                          title: body["title"] as? String ?? "", venue: body["venue"] as? String ?? "",
                          city: body["city"] as? String ?? "", weekday: draft.dayOfWeek,
                          occursOn: body["occurs_on"] as? String,
                          startsMinute: body["starts_minute"] as? Int ?? 0, endsMinute: body["ends_minute"] as? Int ?? 0,
                          timezone: draft.timezone, style: draft.style,
                          amenities: OpenMatAmenity.allCases.filter { draft.amenities.contains($0) },
                          note: body["note"] as? String ?? "", status: .inReview)
        if let previous = draft.id.flatMap({ openMat($0) }) { mat.reviewNote = previous.reviewNote }
        openMatBoard.mine.removeAll { $0.id == mat.id }
        openMatBoard.mine.insert(mat, at: 0)
        openMatBoard.review.removeAll { $0.id == mat.id }
        openMatBoard.review.append(mat)
    }

    private func reviewPreviewOpenMat(_ id: String, approve: Bool, note: String) {
        updatePreviewOpenMat(id) { mat in
            mat.status = approve ? .live : .sentBack
            mat.reviewNote = note
        }
        guard let mat = openMat(id) else { return }
        openMatBoard.live.removeAll { $0.id == id }
        if approve, mat.city.caseInsensitiveCompare(openMatCity ?? "") == .orderedSame { openMatBoard.live.append(mat) }
        // The preview's own submissions get the creator's notification, so the whole journey can be tried.
        if mat.createdBy == "me" {
            notifications.insert(AppNotification(
                id: UUID().uuidString, kind: approve ? .openMatLive : .openMatSentBack, who: "", session: id,
                text: approve ? "Your \(mat.displayTitle) is live" : "Your \(mat.displayTitle) needs a tweak",
                quote: note.isEmpty ? (approve ? "Anyone in \(mat.city) can join it now." : nil) : note,
                time: "now", unread: true), at: 0)
        }
    }

    static func previewOpenMats() -> OpenMatBoard {
        let harbor = OpenMat(id: "open-mat-harbor", createdBy: "marco", creatorName: "Marco Silva", creatorUsername: "marco",
                             title: "Saturday open mat", venue: "Harbor Jiu-Jitsu", city: "San Francisco", weekday: 6,
                             startsMinute: 660, endsMinute: 780, style: .both,
                             amenities: [.showers, .giLoan, .nailClippers], note: "Free for visitors. Sign in at the front desk.",
                             status: .live, goingCount: 5, goingIDs: ["sarah", "kenji", "alex", "priya", "lena"])
        let tidewater = OpenMat(id: "open-mat-tidewater", createdBy: "sarah", creatorName: "Sarah Lee", creatorUsername: "sarah",
                                title: "Sunday no-gi", venue: "Tidewater BJJ", city: "San Francisco", weekday: 7,
                                startsMinute: 600, endsMinute: 720, style: .nogi,
                                amenities: [.showers, .nogiLoan, .towels], status: .live, goingCount: 2, goingIDs: ["lena", "sarah"])
        let northShore = OpenMat(id: "open-mat-north-shore", createdBy: "jamie", creatorName: "Jamie Cole", creatorUsername: "jamie",
                                 title: "Friday open mat", venue: "North Shore Grappling", city: "San Francisco", weekday: 5,
                                 startsMinute: 1110, endsMinute: 1230, style: .gi,
                                 amenities: [.showers, .sandals], note: "Bring a clean gi.", status: .inReview)
        return OpenMatBoard(admin: true, mine: [], live: [harbor, tidewater], review: [northShore, harbor, tidewater])
    }
}
