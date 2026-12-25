import Foundation

struct Person: Identifiable, Hashable {
    let id: String
    var name: String
    var belt: BeltRank
    var stripes: Int
    var gym: String
    var hue: FriendHue
    var photo: String?
    var email: String?
    var username: String = ""
    /// Shown right after their name. nil until they build one.
    var monkey: MMMonkeyLook? = nil

    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
    var avatar: MMAvatarPerson { MMAvatarPerson(name: name, photo: photo) }
}

/// Someone who trains with at least one of your training partners but isn't one yet.
/// `mutual` lists those shared partners, most connected first.
struct CirclePerson: Identifiable, Hashable {
    let id: String
    var mutual: [String]
}

/// A friendship's weekly streak. `weeks` holds the last completed calendar
/// weeks, oldest to newest; `thisWeek` is the current Mon–Sun week.
struct Friendship: Identifiable, Hashable {
    let id: String
    var weeks: [Bool]
    var thisWeek: MMWeekState
    var best: Int
    var together: Int
    var brokeAgo: String?
    var currentStreak: Int? = nil

    /// Consecutive completed weeks ending now (this week counts once it's done).
    var streak: Int {
        if let currentStreak { return currentStreak }
        var n = 0
        for done in weeks.reversed() {
            if done { n += 1 } else { break }
        }
        return n + (thisWeek == .done ? 1 : 0)
    }
}

struct CommentSubmission {
    let id: UUID
    let save: Task<Bool, Never>
}

struct Comment: Identifiable, Hashable {
    var id = UUID()
    var who: String
    var text: String
    var fresh = false
    /// The cloud comment's ID (live only), used for reporting.
    var cloudID: String?
    /// The recorded posting time; nil for older comments without a timestamp.
    var createdAt: Date? = nil
    var sending = false
}

struct Post: Identifiable, Hashable {
    let id: String
    var organizer: String
    var title: String
    var gym: String
    var date: String
    var ago: String
    var photo: String?
    var participants: [String]
    var caption: String
    var likes: [String]
    var extraComments: Int = 0
    var extraLikes: Int
    var comments: [Comment]
    var focusItems: [TrainingFocus] = []
    /// When the session happened, when known (live posts). Preview posts only have `date` text.
    var occurredAt: Date? = nil
    /// Start time text (e.g. "6:00 PM"). Live posts derive it from `occurredAt`.
    var time: String? = nil

    /// Ordered photos and videos. Older posts keep using `photo`.
    var media: [String] = []
    /// Reserves the gallery's height before any private downloads have finished.
    var previewKeys: [String] = []
    var expectedMediaCount: Int = 0
    var sessionID: String? = nil
    var audience: PostAudience = .friends
    var photoContributions: [SessionPhoto] = []
    var gallery: [String] { media.isEmpty ? photo.map { [$0] } ?? [] : media }

    var timeText: String? {
        if let time { return time }
        guard let occurredAt else { return nil }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "h:mm a"
        return formatter.string(from: occurredAt)
    }
}

enum RSVP: String {
    case going, invited, declined

    var badge: (variant: MMBadgeVariant, label: String) {
        switch self {
        case .going: (.success, "Going")
        case .invited: (.warning, "Invited")
        case .declined: (.neutral, "Declined")
        }
    }
}

enum Privacy: String {
    case friends, link
}

/// The host's shared post audience, independent of who can join the session.
enum PostAudience: String, CaseIterable {
    case friends, everyone
    var label: String { self == .everyone ? "Everyone" : "Friends" }
    var detail: String {
        self == .everyone ? "Everyone on Mat Monkey can see the photos and comments."
            : "Session participants and their friends can see the published photos and comments."
    }
}

struct Attendee: Hashable {
    var id: String
    var status: RSVP
    var attended: Bool = false
    /// The optional note left when declining. Only the organizer (and its author) has it.
    var declineNote: String? = nil
}

enum TrainingCompletionStatus: String {
    case completed = "Completed"
}

struct SessionPhoto: Identifiable, Hashable {
    let id: String
    let author: String
    /// Nil while the private image is downloading; keep the author and slot visible.
    var source: String?
    var comment: String = ""
    var comments: [Comment] = []
}

/// Present the sheet and its expected photo version as one immutable value.
/// Separate presentation/selection state can open a replacement as a new post.
struct ParticipantPhotoDraft: Identifiable {
    let id = UUID()
    let sessionID: String
    let replacingPhotoID: String?
}

struct Session: Identifiable, Hashable {
    let id: String
    var title: String
    var day: String
    var date: Int
    var month: String
    var time: String
    var gym: String
    var organizer: String
    var privacy: Privacy = .friends
    var people: [Attendee]
    var note: String?
    var focusItems: [TrainingFocus] = []
    /// The exact start, when known (live sessions). Preview sessions only have day/month/time text.
    var startsAt: Date? = nil
    /// Saved session photos, including photos taken before publishing to Activity.
    var photos: [String] = []
    /// Nil for older servers/caches and legacy demo fixtures.
    var photoContributions: [SessionPhoto]? = nil
    var mediaLoading = false
    var usesMediaGallery = false
    var postAudience: PostAudience = .friends
    /// Shared by occurrences of a recurring training; absent on one-off sessions.
    var seriesID: String? = nil

    var sessionPhotos: [SessionPhoto] {
        photoContributions ?? photos.map { SessionPhoto(id: $0, author: organizer, source: $0) }
    }

    func status(of id: String) -> RSVP? { people.first { $0.id == id }?.status }

    /// A decline can carry a note for the organizer; any other answer clears it.
    mutating func set(_ id: String, _ status: RSVP, declineNote: String? = nil) {
        let note = status == .declined ? declineNote : nil
        if let i = people.firstIndex(where: { $0.id == id }) {
            people[i].status = status
            people[i].declineNote = note
        } else {
            people.append(Attendee(id: id, status: status, declineNote: note))
        }
    }

    var going: [String] { people.filter { $0.status == .going }.map(\.id) }
}

/// A pending invitation with read-only details, separate from accepted plans.
/// Older backends may deliver only the host, title and gym.
struct TrainingInvitation: Identifiable, Hashable {
    let id: String
    let organizer: String
    var title: String? = nil
    var gym: String? = nil
    /// Shared by every occurrence represented by this one recurring invitation.
    var seriesID: String? = nil
    var details: Session? = nil
}

struct AppNotification: Identifiable, Hashable {
    enum Kind: String {
        case invite, joined, comment, published, like, friend, mention
        /// A guest can't make your session; `session` holds its id and `quote` their optional note.
        case declined
        /// A participant posted a photo; `session` holds the session's id.
        case sessionPhoto = "session_photo"
        /// Someone shared a goal with you; `session` holds the shared goal's id.
        case goalShare = "goal_share"
        /// The owner updated a goal you've accepted; `session` holds its shared id.
        case goalUpdate = "goal_update"
        /// Push-only, at 12:01 AM on the day of a session you're going to; `session` holds its id.
        /// The server keeps these out of the in-app list.
        case sessionToday = "session_today"
        case sessionCancelled = "session_cancelled"
        /// From the Mat Monkey team (no actor). `session` holds the open mat's id;
        /// `text` is the headline and `quote` the admin's note.
        case openMatLive = "open_mat_live"
        case openMatSentBack = "open_mat_sent_back"
        /// To admins: a submission is waiting. `session` holds the open mat's id.
        case openMatReview = "open_mat_review"
        /// The organizer unpublished an open mat you were going to. `session` holds its id.
        case openMatCancelled = "open_mat_cancelled"
        /// From the Mat Monkey team: an open mat was approved in your city. `session` holds its id.
        case openMatNearby = "open_mat_nearby"

        var isOpenMat: Bool { [.openMatLive, .openMatSentBack, .openMatReview, .openMatNearby].contains(self) }
    }

    let id: String
    var kind: Kind
    var who: String
    var session: String?
    var text: String = ""
    var quote: String?
    var photo: String?
    var time: String
    var unread = false

    /// `session` stores the entity id: a session, post, or shared goal depending on kind.
    var destination: Route? {
        Self.destination(kind: kind, entityID: kind == .friend ? who : session, actorID: who)
    }

    /// Shared by in-app rows, their thumbnails, and push notifications.
    static func destination(kind: Kind, entityID: String?, actorID: String? = nil) -> Route? {
        guard let id = entityID, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        switch kind {
        case .declined:
            let focus = actorID.flatMap { $0.isEmpty ? nil : SessionDetailFocus.attendee($0) } ?? .guestList
            return .session(id: id, focus: focus)
        case .invite, .joined, .sessionPhoto, .sessionToday, .sessionCancelled: return .session(id: id)
        case .comment, .published, .like, .mention: return .post(id: id)
        case .friend: return .friend(id: id)
        case .goalShare, .goalUpdate: return .sharedGoal(id: id)
        case .openMatLive, .openMatNearby: return .openMatDetail(id: id)
        case .openMatCancelled: return .openMats
        case .openMatSentBack: return .openMatFeedback(id: id)
        case .openMatReview: return .openMatReview
        }
    }
}

enum AppTab: String, CaseIterable {
    case activity, training, goals, profile
}

/// The two lists in Goals: your own, and the ones training partners shared with you.
enum GoalsSection: String {
    case mine, shared
}

/// A private post-training pattern the member wants to notice. Habits and their
/// check-ins never become part of a public session post.
struct BadHabit: Identifiable, Hashable {
    var id: String
    var title: String
    var createdAt: Date
}

enum BadHabitOutcome: String, CaseIterable, Codable, Hashable {
    case didAgain = "did_again"
    case caughtMyself = "caught_myself"
    // Older check-ins used this wire value. New check-ins only record an observed habit.
    case untracked = "didnt_come_up"

    static let checkInChoices: [Self] = [.didAgain, .caughtMyself]

    var title: String {
        switch self {
        case .didAgain: "Repeated it"
        case .caughtMyself: "Corrected it"
        case .untracked: "Not tracked"
        }
    }
}

struct HabitSessionEntry: Identifiable {
    let id: String   // Session ID
    let title: String
    let date: Date
    let outcome: BadHabitOutcome
}

struct BadHabitCheckIn: Identifiable, Hashable {
    var id: String
    var habitID: String
    var sessionID: String
    var outcome: BadHabitOutcome
    var createdAt: Date
}

struct PrivateReflection: Identifiable, Hashable {
    var id: String
    var sessionID: String
    var note: String
    var updatedAt: Date
    var checkIns: [BadHabitCheckIn]
}

enum SessionDetailFocus: Hashable {
    case guestList
    case attendee(String)
}

/// Pushed screens. The tab bar only shows on the tab roots.
enum Route: Hashable {
    case post(id: String, menu: Bool = false, focus: Bool = false)
    case session(id: String, focus: SessionDetailFocus? = nil)
    case create(past: Bool = false, friend: String? = nil, focus: [TrainingFocus] = [])
    case complete(id: String)
    /// After recording attendance, finish on the saved session.
    case reflection(id: String, afterCompletion: Bool)
    /// A training partner's profile (the same screen as `.person`; kept for links and notifications).
    case friend(id: String)
    /// Friends now open from Profile instead of a tab.
    case friends
    case goal(id: String)
    case badHabit(id: String)
    /// A goal someone shared with you (an invitation, or one you accepted).
    case sharedGoal(id: String)
    case qr(scan: Bool = false)
    /// `invites` opens the Invites tab instead of All.
    case notifications(invites: Bool = false)
    /// Search & discover people, opened from the Activity header.
    case people
    /// Someone who isn't your training partner (partners open `.friend`).
    case person(id: String)
    /// Someone's full training partner list, opened from their profile.
    case partners(of: String)
    /// Free open mats: live ones near you and your own submissions.
    case openMats
    /// Add an open mat, or fix one that was sent back (`id`).
    case openMat(id: String? = nil)
    /// Admins: submitted open mats waiting for a decision.
    case openMatReview
    /// Creator feedback before editing a sent-back submission.
    case openMatFeedback(id: String)
    /// One open mat, laid out like a training session's details.
    case openMatDetail(id: String)
}

struct SessionRecurrence: Equatable {
    enum Frequency: Int, CaseIterable {
        case weekly = 1, fortnightly = 2

        var title: String { self == .weekly ? "Every week" : "Every 2 weeks" }
    }

    var frequency: Frequency = .weekly
    /// Inclusive local calendar date. Nil keeps the schedule running.
    var endsOn: Date? = nil

    func endDateKey(calendar: Calendar) -> String? {
        guard let endsOn else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: endsOn)
    }

    /// Preview the same rolling four-week window the server maintains. Calendar
    /// arithmetic preserves the chosen local time across daylight saving changes.
    func dates(starting start: Date, calendar: Calendar) -> [Date] {
        let firstDay = calendar.startOfDay(for: start)
        let last = calendar.date(byAdding: .day, value: 28, to: firstDay) ?? firstDay
        let clock = calendar.dateComponents([.hour, .minute, .second], from: start)
        var dates: [Date] = []
        var day = firstDay
        while day <= last {
            if let endsOn, day > calendar.startOfDay(for: endsOn) { break }
            // Resolve each date from the original clock, so a missing spring hour
            // shifts only that occurrence. Standard time wins on a repeated hour,
            // matching PostgreSQL's timezone conversion for later occurrences.
            let next = day == firstDay ? start : calendar.nextDate(
                after: day.addingTimeInterval(-1), matching: clock,
                matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .last)
            if let next { dates.append(next) }
            guard let following = calendar.date(byAdding: .day, value: frequency.rawValue * 7, to: day) else { break }
            day = following
        }
        return dates
    }
}

struct SessionDraft: Equatable {
    static let defaultTitle = "Jiu-Jitsu training"

    var title: String
    var day: String
    var date: Int
    var month: String
    var time: String
    var gym: String
    var note: String
    var invited: [String]
    var privacy: Privacy
    var past: Bool
    var focusItems: [TrainingFocus] = []
    var startsAt: Date? = nil
    var timezone: String = TimeZone.current.identifier
    var recurrence: SessionRecurrence? = nil

    static func suggestedTitle(weekday: String, time: String) -> String {
        if weekday == "Sat" { return "Saturday open mat" }
        if weekday == "Sun" { return "Sunday open mat" }
        if time.contains("AM") { return "Morning rolls" }
        if time.hasPrefix("12") { return "Lunch rolls" }
        return "Evening rolls"
    }

    /// The suggested name for a session starting at `date`, in the device's time zone.
    static func suggestedTitle(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE"
        let weekday = formatter.string(from: date)
        formatter.dateFormat = "h:mm a"
        return suggestedTitle(weekday: weekday, time: formatter.string(from: date))
    }

    /// True when `title` is one of the names we suggest, i.e. the host never renamed it,
    /// so it should follow the session's day and time when those change.
    static func isSuggestedTitle(_ title: String) -> Bool {
        ["Saturday open mat", "Sunday open mat", "Morning rolls", "Lunch rolls", "Evening rolls"]
            .contains(title.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Additional occurrences of an edited session. Exact local times remain independently editable.
    func scheduled(at starts: [Date], calendar: Calendar = .current) -> [SessionDraft] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        let minutes = Set(starts.compactMap { calendar.dateInterval(of: .minute, for: $0)?.start }).sorted()
        return minutes.map { start in
            var draft = self
            formatter.dateFormat = "EEE"; draft.day = formatter.string(from: start)
            formatter.dateFormat = "MMM"; draft.month = formatter.string(from: start)
            formatter.dateFormat = "h:mm a"; draft.time = formatter.string(from: start)
            draft.date = calendar.component(.day, from: start)
            draft.startsAt = start
            draft.timezone = calendar.timeZone.identifier
            if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                draft.title = Self.defaultTitle
            } else if Self.isSuggestedTitle(draft.title) {
                draft.title = Self.suggestedTitle(weekday: draft.day, time: draft.time)
            }
            return draft
        }
    }

    /// One independent session per local calendar day, all at the chosen wall-clock time.
    func scheduled(on dates: [Date], calendar: Calendar = .current) -> [SessionDraft] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "h:mm a"
        formatter.isLenient = false
        guard let clock = formatter.date(from: time) else { return [] }
        let components = calendar.dateComponents([.hour, .minute], from: clock)
        let days = Set(dates.map { calendar.startOfDay(for: $0) }).sorted()
        return days.compactMap { day in
            guard let start = calendar.date(bySettingHour: components.hour ?? 0, minute: components.minute ?? 0, second: 0, of: day) else { return nil }
            var draft = self
            formatter.dateFormat = "EEE"; draft.day = formatter.string(from: day)
            formatter.dateFormat = "MMM"; draft.month = formatter.string(from: day)
            draft.date = calendar.component(.day, from: day)
            if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.title = Self.defaultTitle }
            draft.startsAt = start
            draft.timezone = calendar.timeZone.identifier
            return draft
        }
    }
}

/// Kept by the form across retries so a lost response cannot create the same day twice.
struct SessionCreationRequest: Identifiable {
    let id: UUID
    let draft: SessionDraft

    init(draft: SessionDraft, id: UUID = UUID()) {
        self.id = id
        self.draft = draft
    }
}

struct StreakTick: Identifiable {
    var id: String
    var from: Int
    var to: Int
    var friendship: Friendship
}

struct PublishResult {
    var post: Post
    var streaks: [StreakTick]
}

/// Something you're working on for your own game, e.g. "Single leg from standing".
/// Goals are personal: they live on this device and are attached to sessions
/// only in your own schedule. There is no scoring or completion tracking.
struct MatGoal: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    /// Where it happens on the mat. No longer shown or edited; kept so goals saved
    /// by earlier builds still decode.
    var position: String = ""
    /// Free-form notes; a line starting with "-" reads as a bullet.
    var notes: String = ""
    /// Reference links (instructionals, videos).
    var links: [String] = []
    /// Reference photos: asset names in the preview, or paths relative to `photoRoot`.
    var photos: [String] = []
    /// The goal broken down into parts (grip, head position, …). Not steps: there is
    /// no order to follow and nothing to tick off. Each note owns its references.
    var parts: [GoalPart] = []

    enum CodingKeys: String, CodingKey {
        case id, title, position, notes, links, photos, parts
    }

    /// Private folder for goal photos (relative paths survive app updates moving the container).
    static var photoRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MatMonkeysGoalPhotos", isDirectory: true)
    }

    static func new() -> MatGoal {
        MatGoal(id: "g\(Int(Date().timeIntervalSince1970 * 1000))", title: "")
    }

    /// A stored photo reference as something `MMPhoto` can show: imported files live under `photoRoot`.
    static func photoSource(_ photo: String) -> String {
        let file = photoRoot.appendingPathComponent(photo)
        return FileManager.default.fileExists(atPath: file.path) ? file.path : photo
    }

    /// Notes collapsed to one line for card previews.
    var notesPreview: String {
        notes.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.hasPrefix("-") ? String($0.dropFirst()).trimmingCharacters(in: .whitespaces) : $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// One line for goal cards: the notes, or else the names of the parts.
    var cardPreview: String {
        if !notesPreview.isEmpty { return notesPreview }
        return parts.map(\.title).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Every photo file the goal owns, its own and its parts'.
    var allPhotos: [String] { photos + parts.flatMap { $0.resolvedNotes.flatMap(\.photos) } }
    var allMedia: [String] { allPhotos + parts.flatMap { $0.resolvedNotes.flatMap(\.videos) } }

    var hasReferenceContent: Bool {
        !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !links.isEmpty || !photos.isEmpty || parts.contains { !$0.isBlank }
    }
}

extension MatGoal {
    /// Goals saved before a field existed still decode: anything missing gets its default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        position = try c.decodeIfPresent(String.self, forKey: .position) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        links = try c.decodeIfPresent([String].self, forKey: .links) ?? []
        photos = try c.decodeIfPresent([String].self, forKey: .photos) ?? []
        parts = try c.decodeIfPresent([GoalPart].self, forKey: .parts) ?? []
    }
}

/// A goal a training partner shared with you. It's read-only and follows the
/// owner's saved edits. `pending` until you accept or decline it; declined goals
/// leave the list. Photos are displayable sources (sample asset names or local files).
struct SharedGoal: Identifiable, Hashable {
    enum Status: String { case pending, accepted }

    /// The shared copy's id (the same on every device).
    let id: String
    /// Who shared it (a person id).
    var owner: String
    var title: String
    var notes: String = ""
    var links: [String] = []
    var photos: [String] = []
    var parts: [GoalPart] = []
    var status: Status = .pending
    /// When it was shared with you, when known.
    var sharedAt: Date? = nil

    /// The same content as a goal, for the read-only views and card previews.
    var content: MatGoal {
        MatGoal(id: id, title: title, notes: notes, links: links, photos: photos, parts: parts)
    }

    /// "3 parts · 1 video · 4 photos · 2 links": what's inside, for invitations.
    var contentsSummary: String {
        let entries = parts.flatMap(\.resolvedNotes)
        let videos = entries.flatMap(\.videos).count
        let photoCount = photos.count + entries.flatMap(\.photos).count
        let linkCount = links.count + entries.flatMap(\.links).count
        var bits: [String] = []
        if !parts.isEmpty { bits.append(parts.count == 1 ? "1 part" : "\(parts.count) parts") }
        if videos > 0 { bits.append(videos == 1 ? "1 video" : "\(videos) videos") }
        if photoCount > 0 { bits.append(photoCount == 1 ? "1 photo" : "\(photoCount) photos") }
        if linkCount > 0 { bits.append(linkCount == 1 ? "1 link" : "\(linkCount) links") }
        return bits.joined(separator: " · ")
    }
}

/// One detail and the references that explain it. Media paths are relative to photoRoot.
struct GoalNote: Identifiable, Hashable, Codable {
    var id: String = UUID().uuidString.lowercased()
    var text: String = ""
    var links: [String] = []
    var photos: [String] = []
    var videos: [String] = []

    var isBlank: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && links.isEmpty && photos.isEmpty && videos.isEmpty
    }
}

/// One part of a goal, e.g. "Grip on the near leg" under "Single leg from standing".
struct GoalPart: Identifiable, Hashable, Codable {
    var id: String
    var title: String = ""
    /// Legacy part-level content. New edits use noteItems; older saves still decode.
    var notes: String = ""
    /// One reference video (usually YouTube). Empty when there isn't one.
    var link: String = ""
    /// Paths relative to `MatGoal.photoRoot` (asset names in the preview).
    var photos: [String] = []
    var noteItems: [GoalNote] = []

    init(id: String = GoalPart.newID(), title: String = "", notes: String = "", link: String = "", photos: [String] = [], noteItems: [GoalNote] = []) {
        self.id = id
        self.title = title
        self.notes = notes
        self.link = link
        self.photos = photos
        self.noteItems = noteItems
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? GoalPart.newID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        link = try c.decodeIfPresent(String.self, forKey: .link) ?? ""
        photos = try c.decodeIfPresent([String].self, forKey: .photos) ?? []
        noteItems = try c.decodeIfPresent([GoalNote].self, forKey: .noteItems) ?? []
    }

    static func newID() -> String { "p" + UUID().uuidString.lowercased() }

    /// Nothing typed or added at all; such parts are dropped on save.
    var isBlank: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && resolvedNotes.allSatisfy(\.isBlank)
    }

    /// Preserve the old note and reference pile together, without guessing associations.
    /// The deterministic ID keeps a legacy note stable across reads and edits.
    var resolvedNotes: [GoalNote] {
        if !noteItems.isEmpty { return noteItems }
        let legacy = GoalNote(id: id + "-note", text: notes,
                              links: link.isEmpty ? [] : [link], photos: photos)
        return legacy.isBlank ? [] : [legacy]
    }

    var contentsSummary: String {
        Self.summary(noteCount: resolvedNotes.filter { !$0.isBlank }.count,
                     linkCount: resolvedNotes.flatMap(\.links).count,
                     photoCount: resolvedNotes.flatMap(\.photos).count,
                     videoCount: resolvedNotes.flatMap(\.videos).count)
    }

    static func summary(noteCount: Int, linkCount: Int, photoCount: Int, videoCount: Int) -> String {
        let counts = [(noteCount, "note"), (linkCount, "link"), (photoCount, "photo"), (videoCount, "video")]
        let bits = counts.compactMap { count, name in count > 0 ? "\(count) \(name)\(count == 1 ? "" : "s")" : nil }
        return bits.isEmpty ? "Nothing added yet" : bits.joined(separator: " · ")
    }

    /// Legacy summary helper for callers that still hold part-level content.
    static func summary(notes: String, hasLink: Bool, photoCount: Int) -> String {
        var bits: [String] = []
        let lines = notes.split(whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        if lines > 0 { bits.append(lines == 1 ? "1 note" : "\(lines) notes") }
        if hasLink { bits.append("1 link") }
        if photoCount > 0 { bits.append(photoCount == 1 ? "1 photo" : "\(photoCount) photos") }
        return bits.isEmpty ? "Nothing added yet" : bits.joined(separator: " · ")
    }

    /// "YouTube video", or the site's name for other links.
    static func linkTitle(_ link: String) -> String {
        guard let host = URL(string: link)?.host?.lowercased() else { return link }
        if host.hasSuffix("youtube.com") || host == "youtu.be" { return "YouTube video" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Shared grammar with emit_mentions in Postgres. Ranges use UTF-16 because
/// NSRegularExpression and text replacement must also work after emoji.
enum UsernameMention {
    static func pendingRange(in text: String) -> NSRange? {
        let regex = try! NSRegularExpression(pattern: #"(?<![a-z0-9_@.+-])@[a-z0-9_]{0,40}$"#, options: [.caseInsensitive])
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.range
    }

    static func query(in text: String) -> String? {
        guard let range = pendingRange(in: text), let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange].dropFirst()).lowercased()
    }

    static func inserting(_ username: String, in text: String) -> String {
        guard let range = pendingRange(in: text), let swiftRange = Range(range, in: text) else { return text }
        return text.replacingCharacters(in: swiftRange, with: "@" + username + " ")
    }

    static func ranges(in text: String) -> [NSRange] {
        let regex = try! NSRegularExpression(pattern: #"(?<![a-z0-9_@.+-])@([a-z0-9_]{3,40})(?![a-z0-9_@])"#, options: [.caseInsensitive])
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range)
    }
}

struct QuickLogTechnique: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var name: String

    static let defaults = [
        QuickLogTechnique(id: "heel-hook", name: "Heel hook"),
        QuickLogTechnique(id: "back-take", name: "Back take"),
        QuickLogTechnique(id: "armbar", name: "Armbar")
    ]
}

/// A name snapshot keeps saved reps intact when the usual list changes later.
struct QuickLogHit: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var count: Int
}

/// Private training marker, deliberately unrelated to sessions and posts.
struct QuickLog: Identifiable, Codable, Hashable {
    var id: String
    var loggedOn: String
    var loggedAt: Date
    var timezone: String
    /// Server-backed private details. Older snapshots decode as an empty list.
    var hits: [QuickLogHit] = []
    var habitOutcomes: [String: BadHabitOutcome] = [:]

    /// Postgres serializes UUIDs in lowercase; local details use the same key.
    /// Keep non-UUID preview identifiers unchanged.
    static func canonicalID(_ id: String) -> String {
        UUID(uuidString: id)?.uuidString.lowercased() ?? id
    }
}

enum TrainingCalendar {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4
        return c
    }
    static func dayFormatter(calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
    static func key(_ date: Date, timezone: TimeZone = .current) -> String {
        dayKeyFormatter(timezone: timezone).string(from: date)
    }
    static func dayKeyFormatter(timezone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = timezone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
    static func week(_ date: Date) -> [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)!.start
        return (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
    }
    static func matches(_ log: QuickLog, session: Session) -> Bool {
        guard let start = session.startsAt else { return false }
        return log.loggedOn == key(start, timezone: TimeZone(identifier: log.timezone) ?? .current) && abs(log.loggedAt.timeIntervalSince(start)) <= 3 * 3600
    }
}

/// Planned days log like any other day; their calendar badge is a reminder, not a second entry type.
enum TrainingTap: Equatable { case disabled, entries, quickLog }

/// Read-only session metadata for the private Profile calendar. This is not a new log type.
struct RhythmSession: Codable, Equatable, Identifiable {
    struct Participation: Codable, Equatable {
        var user_id: String
        var rsvp: String
        var attended: Bool
    }
    var id: String
    var starts_at: String
    var status: String
    var organizer: String
    var session_participants: [Participation]

    var start: Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: starts_at) ?? ISO8601DateFormatter().date(from: starts_at)
    }
    func loggedDate(for owner: String, now: Date) -> Date? {
        guard ["planned", "completed"].contains(status), let start, start <= now,
              let mine = session_participants.first(where: { $0.user_id == owner }), mine.rsvp == "going",
              status != "completed" || mine.attended else { return nil }
        return start
    }
}

/// Monday–Sunday calendar days, independent of posts and their optional photos.
struct ProfileRhythmHistory {
    let calendar: Calendar
    let now: Date
    let weeks: [[Date]]
    let trained: Set<Date>

    init(dates: [Date], now: Date = Date(), calendar: Calendar = .current, loggedDays: Set<String> = []) {
        var c = calendar; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4
        self.calendar = c; self.now = now
        let currentMonday = c.dateInterval(of: .weekOfYear, for: now)!.start
        weeks = (-16...0).map { offset in
            let monday = c.date(byAdding: .weekOfYear, value: offset, to: currentMonday)!
            return (0..<7).map { c.date(byAdding: .day, value: $0, to: monday)! }
        }
        var trainedDays = Set(dates.filter { $0 <= now }.map { c.startOfDay(for: $0) })
        if !loggedDays.isEmpty {
            // Quick logs store the selected local day, regardless of where the log was saved.
            let formatter = TrainingCalendar.dayKeyFormatter(timezone: c.timeZone)
            for day in weeks.joined() where day <= now && loggedDays.contains(formatter.string(from: day)) {
                trainedDays.insert(c.startOfDay(for: day))
            }
        }
        trained = trainedDays
    }
    func isTrained(_ date: Date) -> Bool { trained.contains(calendar.startOfDay(for: date)) }
    func isFuture(_ date: Date) -> Bool { calendar.startOfDay(for: date) > calendar.startOfDay(for: now) }
    var visibleCount: Int { weeks.flatMap { $0 }.filter(isTrained).count }
}

/// The composer and server share one combined limit, regardless of media type.
enum SessionMedia {
    static let limit = 5
    static let maxVideoBytes = 50 * 1024 * 1024
    static func isVideo(_ source: String) -> Bool {
        ["mp4", "mov", "m4v"].contains(URL(fileURLWithPath: source).pathExtension.lowercased())
    }
    static func contentType(_ source: String) -> String {
        switch URL(fileURLWithPath: source).pathExtension.lowercased() {
        case "mp4": "video/mp4"
        case "mov": "video/quicktime"
        case "m4v": "video/x-m4v"
        default: "image/jpeg"
        }
    }
    static func valid(_ sources: [String]) -> Bool {
        sources.count <= limit && Set(sources).count == sources.count
    }
}

