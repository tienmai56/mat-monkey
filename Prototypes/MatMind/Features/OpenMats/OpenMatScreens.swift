import SwiftUI

// MARK: - Add or fix an open mat

/// Add your gym's weekly open mat, or fix one that was sent back. Built from the same
/// pieces as Plan a training: the big title field, labelled form fields, time chips,
/// gym search, segmented tabs, tags and a sticky primary button.
struct OpenMatFormScreen: View {
    @Environment(AppModel.self) private var mm
    let id: String?

    @State private var draft = OpenMatDraft()
    @State private var loaded = false
    /// The city Apple Maps filled in, so a city the member typed is never overwritten.
    @State private var autoCity: String?
    @State private var findingCity = false

    init(id: String? = nil) {
        self.id = id
    }

    private var existing: OpenMat? { id.flatMap { mm.openMat($0) } }
    /// Live open mats aren't edited from here; only new and sent-back ones are.
    private var locked: Bool { existing.map { $0.status == .live || $0.status == .archived } ?? false }

    var body: some View {
        MMScreen {
            MMHeader(title: id == nil ? "Add an open mat" : "Fix your open mat", leading: {
                MMIconButton("x", label: "Close") { mm.back() }
                    .disabled(mm.savingOpenMat)
            })
        } content: {
            Group {
                if let mat = existing, mat.status == .sentBack, !mat.reviewNote.isEmpty {
                    OpenMatTeamNote(note: mat.reviewNote)
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                }

                SessionTitleField(title: $draft.title)
                    .padding(.horizontal, 16)
                    .padding(.top, 18)

                SessionFormField("Every", hint: "Weekly") {
                    MMFlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(1...7, id: \.self) { day in
                            MMTag(String(OpenMat.weekdayNames[day - 1].prefix(3)), selected: draft.weekday == day, size: .sm) {
                                pick(day)
                            }
                            .accessibilityLabel(OpenMat.weekdayNames[day - 1])
                        }
                    }
                }

                SessionFormField("Starts") {
                    SessionTimeChoices(time: $draft.starts, calendar: .current)
                }

                SessionFormField("Ends") {
                    SessionTimeChoices(time: $draft.ends, calendar: .current)
                }

                SessionFormField("Location") {
                    MMPlaceSearchField(text: $draft.venue)
                }

                SessionFormField("City", hint: findingCity ? "Finding…" : nil) {
                    MMTextField(placeholder: "San Francisco", text: $draft.city, iconLeft: "globe")
                        .textInputAutocapitalization(.words)
                    Text("Once it's live, members whose home gym is in this city can see it and join.")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                        .padding(.top, 8)
                }

                SessionFormField("Style") {
                    MMTabs(items: OpenMatStyle.allCases.map { MMTabItem($0.rawValue, $0.tabLabel) }, selection: Binding(
                        get: { draft.style.rawValue },
                        set: { draft.style = OpenMatStyle(rawValue: $0) ?? .both }
                    ))
                }

                SessionFormField("What's available", hint: draft.amenities.isEmpty ? "Optional" : "\(draft.amenities.count) picked") {
                    MMFlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(OpenMatAmenity.allCases) { amenity in
                            MMTag(amenity.label, selected: draft.amenities.contains(amenity), size: .sm) {
                                if draft.amenities.contains(amenity) { draft.amenities.remove(amenity) } else { draft.amenities.insert(amenity) }
                            }
                            .accessibilityAddTraits(draft.amenities.contains(amenity) ? .isSelected : [])
                        }
                    }
                }

                SessionFormField("Description", hint: "Optional") {
                    MMTextField(placeholder: "Mat fee, parking, where to sign in", text: $draft.note, multiline: true, rows: 3)
                        .accessibilityLabel("Open mat description")
                }
                Color.clear.frame(height: 24)
            }
            .disabled(mm.savingOpenMat || locked)
        } footer: {
            VStack(spacing: 10) {
                Text(footerNote)
                    .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MMButton(buttonTitle, size: .lg, iconLeft: "send", fullWidth: true) { submit() }
                    .disabled(draft.problem != nil || mm.savingOpenMat || locked)
            }
        }
        .onAppear { load() }
        .onChange(of: mm.openMatBoard) { _, _ in load() }
        // Opened from a notification before the board arrived.
        .task { if id != nil && existing == nil { await mm.loadOpenMats() } }
        .task(id: draft.venue) { await fillCity() }
    }

    private var buttonTitle: String {
        if mm.savingOpenMat { return "Sending…" }
        return id == nil ? "Send for review" : "Resend for review"
    }

    private var footerNote: String {
        if locked { return "This open mat is already on the map." }
        return draft.problem ?? "We check every open mat before it goes on the map."
    }

    private func load() {
        guard !loaded else { return }
        if let id {
            guard let mat = mm.openMat(id) else { return }
            draft = OpenMatDraft(mat)
            autoCity = mat.city
        } else {
            draft.title = OpenMatDraft.suggestedTitle(weekday: draft.weekday)
            draft.venue = mm.me.gym
            if let city = mm.openMatCity, mm.openMatCityGym == mm.me.gym.trimmingCharacters(in: .whitespacesAndNewlines) {
                draft.city = city
                autoCity = city
            }
        }
        loaded = true
    }

    /// Picking another day renames "Saturday open mat", but never a title the member wrote.
    private func pick(_ day: Int) {
        let suggested = OpenMatDraft.suggestedTitle(weekday: draft.weekday)
        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.title == suggested {
            draft.title = OpenMatDraft.suggestedTitle(weekday: day)
        }
        draft.weekday = day
    }

    /// Fills the city from the gym once typing settles, unless the member typed their own.
    private func fillCity() async {
        let venue = draft.venue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard loaded, !locked, venue.count >= 2, draft.city.isEmpty || draft.city == autoCity else { return }
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        findingCity = true
        defer { findingCity = false }
        let city: String?
        if mm.isLive { city = await PlaceCity.lookup(venue) } else { city = "San Francisco" }
        guard !Task.isCancelled, let city, draft.city.isEmpty || draft.city == autoCity else { return }
        draft.city = city
        autoCity = city
    }

    private func submit() {
        guard !mm.savingOpenMat, draft.problem == nil else { return }
        let resending = id != nil
        Task {
            guard await mm.submitOpenMat(draft) else { return }
            mm.back()
            mm.showToast(resending ? "Sent again. We'll let you know." : "Sent for review. We'll let you know.", .success)
        }
    }
}

/// The admin's note on a sent-back open mat, from the Mat Monkey team.
private struct OpenMatTeamNote: View {
    let note: String

    var body: some View {
        HStack(alignment: .top, spacing: MMSpace.s5) {
            InviteMonkeyTile(person: Person(id: "mat-monkey", name: "Mat Monkey", belt: .white, stripes: 0, gym: "", hue: .coral), size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text("Note from Mat Monkey").mmFont(.body, 13, .bold, lineHeight: 1.2).foregroundStyle(MMColor.textSecondary)
                Text(note).mmFont(.body, 15, lineHeight: 1.4).foregroundStyle(MMColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .mmCardSurface(radius: MMRadius.lg)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Free open mats

/// Live open mats near you (tap one to join) and your own submissions with their status.
struct OpenMatsScreen: View {
    @Environment(AppModel.self) private var mm
    @State private var selectedID: String?

    var body: some View {
        MMScreen {
            MMHeader(title: "Free open mats", leading: {
                MMIconButton("chevron-left", label: "Back") { mm.back() }
            })
        } content: {
            MMEyebrow(title: "Near you", topPadding: MMSpace.s4) {
                if let city = mm.openMatCity { MMMeta(city) }
            }
            if mm.openMatsNearby.isEmpty {
                Text(emptyNearby)
                    .mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
                    .padding(.horizontal, 20)
            } else {
                VStack(spacing: MMSpace.s5) {
                    ForEach(mm.openMatsNearby) { mat in
                        // Your own avatar joins the stack once you're going.
                        SessionTicket(session: mat.ticket()) { selectedID = mat.id }
                    }
                }
                .padding(.horizontal, MMSpace.s6)
            }
            if !mm.myOpenMats.isEmpty {
                MMEyebrow("Yours")
                VStack(spacing: MMSpace.s5) {
                    ForEach(mm.myOpenMats) { mat in OpenMatSubmissionCard(mat: mat) }
                }
                .padding(.horizontal, MMSpace.s6)
            }
            Color.clear.frame(height: 24)
        } footer: {
            MMButton("Add an open mat", size: .lg, iconLeft: "plus", fullWidth: true) { mm.go(.openMat()) }
        }
        .task { await mm.loadOpenMats() }
        .mmSheet(isPresented: Binding(get: { selectedID != nil }, set: { if !$0 { selectedID = nil } }),
                 title: selected?.title) {
            if let mat = selected { OpenMatDetails(mat: mat) }
        } actions: {
            if let mat = selected {
                MMButton(mat.meGoing ? "Not going" : "Join \(mat.title)", variant: mat.meGoing ? .secondary : .primary,
                         iconLeft: mat.meGoing ? nil : "check", fullWidth: true) {
                    Task { await mm.setOpenMatGoing(mat.id, !mat.meGoing) }
                }
                .disabled(mm.savingOpenMat)
            }
        }
    }

    private var selected: OpenMat? { selectedID.flatMap { id in mm.openMatsNearby.first { $0.id == id } } }

    private var emptyNearby: String {
        if mm.me.gym.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Add your home gym in Account to see open mats near you."
        }
        if let city = mm.openMatCity { return "No open mats in \(city) yet. Does your gym run one? Add it." }
        return "We couldn't find your home gym's city yet. Open mats show up here once we do."
    }
}

/// Everything about one live open mat, above Join.
private struct OpenMatDetails: View {
    @Environment(AppModel.self) private var mm
    let mat: OpenMat

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s6) {
            MMTapeLabel(text: mat.venue)
                .padding(.leading, 2)
            VStack(alignment: .leading, spacing: 6) {
                detail("calendar", mat.schedule)
                detail("map-pin", "\(mat.venue) · \(mat.city)")
                detail("users", mat.style.label)
            }
            if !mat.amenities.isEmpty {
                MMFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(mat.amenities) { amenity in MMBadge(amenity.label) }
                }
            }
            if !mat.note.isEmpty {
                Text(mat.note).mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: MMSpace.s4) {
                if !mat.goingIDs.isEmpty {
                    MMAvatarStack(people: mat.goingIDs.map { mm.person($0).avatar }, size: 28, ring: .white)
                }
                Text(goingLine).mmFont(.body, 13, .semibold).foregroundStyle(MMColor.textTertiary)
            }
            Text("Added by \(mat.createdBy == "me" ? "you" : mm.person(mat.createdBy).firstName). Checked by Mat Monkey.")
                .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
        }
    }

    /// Friends by name; everyone else only as a count.
    private var goingLine: String {
        let names = mat.goingIDs.map { $0 == "me" ? "You" : mm.person($0).firstName }
        let others = mat.othersGoing
        switch (names.count, others) {
        case (0, 0): return "Be the first to join"
        case (0, _): return others == 1 ? "1 person going" : "\(others) people going"
        case (_, 0): return names.count == 1 ? "\(names[0]) going" : names.dropLast().joined(separator: ", ") + " and \(names[names.count - 1]) going"
        default: return names.joined(separator: ", ") + " and \(others) \(others == 1 ? "other" : "others") going"
        }
    }

    private func detail(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            MMIcon(icon, size: 16, color: MMColor.textTertiary)
            Text(text).mmFont(.body, 15, .medium, lineHeight: 1.3).foregroundStyle(MMColor.textSecondary)
        }
    }
}

/// One of your submissions: what it is, where it stands, and Fix and resend when sent back.
private struct OpenMatSubmissionCard: View {
    @Environment(AppModel.self) private var mm
    let mat: OpenMat

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s3) {
            HStack(alignment: .top, spacing: MMSpace.s4) {
                Text(mat.title).mmFont(.display, 17, tracking: -0.015, lineHeight: 1.15).foregroundStyle(MMColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                OpenMatStatusBadge(status: mat.status)
            }
            Text("\(mat.schedule) · \(mat.venue)")
                .mmFont(.body, 13, lineHeight: 1.3).foregroundStyle(MMColor.textTertiary)
            if !mat.reviewNote.isEmpty {
                Text("“\(mat.reviewNote)”").mmFont(.body, 14).foregroundStyle(MMColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            if mat.status == .sentBack {
                MMButton("Fix and resend", variant: .secondary, size: .sm, iconLeft: "pencil", fullWidth: true) {
                    mm.go(.openMat(id: mat.id))
                }
                .padding(.top, 6)
            }
        }
        .padding(14)
        .mmCardSurface(radius: MMRadius.lg)
    }
}

struct OpenMatStatusBadge: View {
    let status: OpenMatStatus

    var body: some View {
        switch status {
        case .inReview: MMBadge("In review", variant: .warning, dot: true)
        case .sentBack: MMBadge("Needs a tweak", variant: .soft, dot: true)
        case .live: MMBadge("Live", variant: .success, dot: true)
        case .archived: MMBadge("Archived")
        }
    }
}

// MARK: - Admin review

/// Profile › Account › Open mat review, for Mat Monkey admins: approve submissions,
/// or send them back with a note the creator receives.
struct OpenMatReviewScreen: View {
    @Environment(AppModel.self) private var mm
    @State private var tab = "waiting"

    var body: some View {
        MMScreen {
            MMHeader(title: "Open mat review", leading: {
                MMIconButton("chevron-left", label: "Back") { mm.back() }
            })
        } content: {
            if mm.openMatBoard.admin {
                MMTabs(items: [
                    MMTabItem("waiting", "Waiting", count: mm.openMatsWaitingForReview),
                    MMTabItem("sent_back", "Sent back"),
                    MMTabItem("live", "Live")
                ], selection: $tab)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                let list = entries
                if list.isEmpty {
                    Text(emptyText)
                        .mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                        .padding(.top, 40)
                } else {
                    VStack(spacing: MMSpace.s5) {
                        ForEach(list) { mat in OpenMatReviewCard(mat: mat) }
                    }
                    .padding(.horizontal, MMSpace.s6)
                    .padding(.top, MMSpace.s7)
                }
            } else {
                Text("Only Mat Monkey admins can review open mats.")
                    .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
            }
            Color.clear.frame(height: 30)
        }
        .task { await mm.loadOpenMats() }
    }

    private var entries: [OpenMat] {
        let status: OpenMatStatus = tab == "live" ? .live : tab == "sent_back" ? .sentBack : .inReview
        return mm.openMatBoard.review.filter { $0.status == status }
    }

    private var emptyText: String {
        switch tab {
        case "live": "Nothing on the map yet."
        case "sent_back": "Nothing waiting on a fix."
        default: "All caught up. New open mats land here."
        }
    }
}

/// One submission with everything needed to decide, a note field and the two decisions.
private struct OpenMatReviewCard: View {
    @Environment(AppModel.self) private var mm
    let mat: OpenMat
    @State private var note = ""

    var body: some View {
        let creator = mat.createdBy == "me" ? mm.me : mm.person(mat.createdBy)
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            HStack(spacing: MMSpace.s4) {
                MMAvatar(name: creator.name, photo: creator.photo, size: 32)
                mmRich(byline(creator))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                OpenMatStatusBadge(status: mat.status)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(mat.title).mmFont(.display, 18, tracking: -0.015, lineHeight: 1.15).foregroundStyle(MMColor.textPrimary)
                Text("\(mat.schedule) · \(mat.style.label)")
                    .mmFont(.body, 13, lineHeight: 1.3).foregroundStyle(MMColor.textSecondary)
                Text("\(mat.venue) · \(mat.city)")
                    .mmFont(.body, 13, lineHeight: 1.3).foregroundStyle(MMColor.textSecondary)
            }
            if !mat.amenities.isEmpty {
                MMFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(mat.amenities) { amenity in MMBadge(amenity.label) }
                }
            }
            if !mat.note.isEmpty {
                Text("“\(mat.note)”").mmFont(.body, 14).foregroundStyle(MMColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !mat.reviewNote.isEmpty {
                Text("Last note: \(mat.reviewNote)").mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            MMTextField(label: "Note to \(creator.firstName)", placeholder: mat.status == .live ? "Why it's coming off the map" : "Optional to approve, needed to send back",
                        text: $note, multiline: true, rows: 2)
            HStack(spacing: 10) {
                MMButton("Send back", variant: .secondary, fullWidth: true) { decide(approve: false) }
                    .disabled(mm.savingOpenMat || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if mat.status != .live {
                    MMButton("Approve", iconLeft: "check", fullWidth: true) { decide(approve: true) }
                        .disabled(mm.savingOpenMat)
                }
            }
        }
        .padding(14)
        .mmCardSurface(radius: MMRadius.lg)
    }

    private func byline(_ creator: Person) -> [MMRun] {
        var runs = [MMRun.body(creator.firstName, 13, .bold)]
        if !mat.creatorUsername.isEmpty {
            runs.append(MMRun.body(" @\(mat.creatorUsername)", 13, color: MMColor.textTertiary))
        }
        return runs
    }

    private func decide(approve: Bool) {
        let name = mat.createdBy == "me" ? "you" : mm.person(mat.createdBy).firstName
        Task {
            guard await mm.reviewOpenMat(mat.id, approve: approve, note: note) else { return }
            note = ""
            mm.showToast(approve ? "Approved. It's on the map for \(mat.city)." : "Sent back to \(name).", .success)
        }
    }
}
