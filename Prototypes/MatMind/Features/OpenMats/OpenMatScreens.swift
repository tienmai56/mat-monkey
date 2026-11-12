import SwiftUI

// MARK: - Add or fix an open mat

/// Add your gym's open mat, weekly or one-off, or fix one that was sent back. Built from
/// the same pieces as Plan a training: labelled form fields, the
/// month calendar, gym search, segmented tabs and a sticky primary button.
struct OpenMatFormScreen: View {
    @Environment(AppModel.self) private var mm
    let id: String?

    @State private var draft = OpenMatDraft()
    @State private var dateSelection = SessionDaySelection()
    @State private var loaded = false
    /// The gym the current city was found for, so an unchanged gym isn't looked up again.
    @State private var cityVenue: String?
    /// The suggestion picked in gym search: its address finds the right city.
    @State private var pickedPlace: PlaceSuggestion?
    @State private var findingCity = false
    /// Sent: the form stays put under the confirmation until Done.
    @State private var sent = false
    @State private var confirming = false
    @State private var showingFeedback = false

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
                SessionFormField("Location") {
                    MMPlaceSearchField(text: $draft.venue, onPick: { pickedPlace = $0 })
                    if let cityLine {
                        HStack(alignment: .top, spacing: 6) {
                            MMIcon("globe", size: 14, color: MMColor.textTertiary).padding(.top, 1)
                            Text(cityLine).mmFont(.body, 13, lineHeight: 1.35).foregroundStyle(MMColor.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 8)
                    }
                }

                SessionFormField("When") {
                    MMTabs(items: [MMTabItem("weekly", "Weekly"), MMTabItem("once", "One-off")], selection: Binding(
                        get: { draft.repeats ? "weekly" : "once" },
                        set: { setRepeats($0 == "weekly") }
                    ))
                    Group {
                        if draft.repeats {
                            OpenMatWeekdays(weekday: Binding(get: { draft.weekday }, set: { pick($0) }))
                        } else {
                            SessionMonthCalendar(selection: $dateSelection, mode: .upcoming)
                        }
                    }
                    .padding(.top, 14)
                    // Start times like a session's.
                    SessionTimeChoices(time: $draft.starts, calendar: .current, presets: Self.startTimes)
                        .padding(.top, 12)
                }

                SessionFormField("Style") {
                    MMTabs(items: OpenMatStyle.allCases.map { MMTabItem($0.rawValue, $0.tabLabel) }, selection: Binding(
                        get: { draft.style.rawValue },
                        set: { draft.style = OpenMatStyle(rawValue: $0) ?? .both }
                    ))
                }

                SessionFormField("What's available", hint: draft.amenities.isEmpty ? "Optional" : "\(draft.amenities.count) picked") {
                    OpenMatAmenityGrid(picked: $draft.amenities)
                }

                SessionFormField("Description", hint: "Optional") {
                    MMTextField(placeholder: "Mat fee, where to park, where to sign in", text: $draft.note, multiline: true, rows: 3)
                        .accessibilityLabel("Open mat description")
                }
                Color.clear.frame(height: 24)
            }
            .disabled(mm.savingOpenMat || locked || sent)
        } footer: {
            VStack(spacing: 10) {
                if existing?.status == .sentBack {
                    MMButton("View feedback", variant: .ghost, size: .sm) { showingFeedback = true }
                }
                Text(footerNote)
                    .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MMButton(buttonTitle, size: .lg, iconLeft: "send", fullWidth: true) { submit() }
                    .disabled(draft.problem != nil || mm.savingOpenMat || locked || findingCity || sent)
            }
        }
        .sheet(isPresented: $showingFeedback) {
            if let mat = existing {
                MMScreen {
                    MMHeader(title: "Review feedback", leading: {
                        MMIconButton("x", label: "Close") { showingFeedback = false }
                    })
                } content: {
                    OpenMatTeamNote(note: mat.reviewNote)
                        .padding(MMSpace.s6)
                }
            }
        }
        .onAppear { load() }
        .onChange(of: mm.openMatBoard) { _, _ in load() }
        .onChange(of: dateSelection.selectedDates) { _, picked in
            guard let day = picked.sorted().first, day != draft.date else { return }
            draft.date = day
        }
        // Opened from a notification before the board arrived.
        .task { if id != nil && existing == nil { await mm.loadOpenMats() } }
        .task(id: draft.venue) { await fillCity() }
        .mmModal(isPresented: $confirming,
                 title: id == nil ? "Sent for review" : "Sent again for review",
                 description: "It usually takes less than 2 hours to approve. You'll get a notification once it's published.") {
            MMButton("Done", fullWidth: true) { confirming = false }
        }
        // Done, or a tap outside the pop-up, closes the form.
        .onChange(of: confirming) { _, open in
            if !open && sent { mm.back() }
        }
    }

    static let startTimes = ["10:00 AM", "11:00 AM", "2:00 PM", "5:00 PM"]

    /// Where the city comes from, now that it isn't typed: found from the gym you pick.
    private var cityLine: String? {
        let venue = draft.venue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !venue.isEmpty else { return nil }
        if findingCity { return "Finding the gym on the map…" }
        let city = draft.city.trimmingCharacters(in: .whitespacesAndNewlines)
        if city.isEmpty { return "We couldn't place this gym. Pick it from the suggestions." }
        return "In \(city). Once it's live, members whose home gym is in \(city) can see it and join."
    }

    private var buttonTitle: String {
        if mm.savingOpenMat { return "Sending…" }
        return id == nil ? "Send for review" : "Resend for review"
    }

    private var footerNote: String {
        if locked { return "This open mat is already on the map." }
        if findingCity { return "Finding the gym on the map…" }
        return draft.problem ?? "We check every open mat before it goes on the map."
    }

    private func load() {
        guard !loaded else { return }
        if let id {
            guard let mat = mm.openMat(id) else { return }
            draft = OpenMatDraft(mat)
            cityVenue = mat.venue
        } else {
            draft.date = Self.nextSaturday()
            draft.venue = mm.me.gym
            if let city = mm.openMatCity, mm.openMatCityGym == mm.me.gym.trimmingCharacters(in: .whitespacesAndNewlines) {
                draft.city = city
                cityVenue = draft.venue
            }
        }
        dateSelection = SessionDaySelection(single: draft.date)
        loaded = true
    }

    private static func nextSaturday(calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: Date())
        let days = (6 - OpenMat.isoWeekday(today, calendar: calendar) + 7) % 7
        return calendar.date(byAdding: .day, value: days, to: today) ?? today
    }

    private func pick(_ day: Int) {
        draft.weekday = day
    }

    private func setRepeats(_ repeats: Bool) {
        guard repeats != draft.repeats else { return }
        draft.repeats = repeats
    }

    /// Finds the gym's city once typing settles. A picked suggestion's address is the
    /// most precise; a typed name is looked up on its own.
    private func fillCity() async {
        let venue = draft.venue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard loaded, !locked, venue != cityVenue?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        guard venue.count >= 2 else { draft.city = ""; return }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        findingCity = true
        defer { findingCity = false }
        let query = pickedPlace.map { $0.title == venue && !$0.subtitle.isEmpty ? "\($0.title), \($0.subtitle)" : venue } ?? venue
        let city: String?
        if mm.isLive { city = await PlaceCity.lookup(query) } else { city = "San Francisco" }
        guard !Task.isCancelled else { return }
        draft.city = city ?? ""
        cityVenue = venue
    }

    private func submit() {
        guard !mm.savingOpenMat, !findingCity, !sent, draft.problem == nil else { return }
        Task {
            guard await mm.submitOpenMat(draft) else { return }
            sent = true
            withAnimation(MMMotion.bounce(MMMotion.base)) { confirming = true }
        }
    }
}

/// Mon–Sun in one row, picked like a calendar day: ink fill, paper text.
private struct OpenMatWeekdays: View {
    @Binding var weekday: Int
    private static let letters = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...7, id: \.self) { day in
                let on = weekday == day
                Button {
                    withAnimation(MMMotion.bounce(MMMotion.fast)) { weekday = day }
                } label: {
                    Text(Self.letters[day - 1])
                        .mmFont(.body, 16, on ? .semibold : .regular, lineHeight: 1)
                        .foregroundStyle(on ? MMColor.paper : MMColor.ink900)
                        .frame(width: 40, height: 40)
                        .background {
                            if on {
                                Circle().fill(MMColor.ink900)
                            } else {
                                Circle().strokeBorder(MMColor.borderDefault, lineWidth: 1.5)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: MMLayout.tapTarget)
                }
                .buttonStyle(MMPressStyle(scale: 0.9, bounce: true))
                .accessibilityLabel("Every \(OpenMat.weekdayNames[day - 1])")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: weekday)
    }
}

/// What a visitor can use, as icon tiles in a grid. Picked tiles fill ink like picked tags.
struct OpenMatAmenityGrid: View {
    @Binding var picked: Set<OpenMatAmenity>
    private let columns = Array(repeating: GridItem(.flexible(), spacing: MMSpace.s4), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: MMSpace.s4) {
            ForEach(OpenMatAmenity.allCases) { amenity in
                let on = picked.contains(amenity)
                Button {
                    withAnimation(MMMotion.bounce(MMMotion.fast)) {
                        if on { picked.remove(amenity) } else { picked.insert(amenity) }
                    }
                } label: {
                    VStack(spacing: 8) {
                        MMIcon(amenity.icon, size: 24, color: on ? MMColor.paper : MMColor.ink900)
                        Text(amenity.label)
                            .mmFont(.body, 12, .semibold, lineHeight: 1.15)
                            .foregroundStyle(on ? MMColor.paper : MMColor.textPrimary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous)
                        if on {
                            shape.fill(MMColor.ink900)
                        } else {
                            shape.fill(MMColor.white).overlay(shape.strokeBorder(MMColor.borderDefault, lineWidth: 1.5))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(MMPressStyle(scale: 0.95, bounce: true))
                .accessibilityLabel(amenity.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
    }
}

/// The admin's note on a sent-back open mat, from the Mat Monkey team.
private struct OpenMatTeamNote: View {
    let note: String

    var body: some View {
        HStack(alignment: .top, spacing: MMSpace.s5) {
            Image("SilverbackMark").resizable().scaledToFit()
                .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Mat Monkey team · Reviewer").mmFont(.body, 13, .bold, lineHeight: 1.2).foregroundStyle(MMColor.textSecondary)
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

// MARK: - Creator review feedback

struct OpenMatFeedbackScreen: View {
    @Environment(AppModel.self) private var mm
    let id: String
    @State private var loaded = false

    private var submission: OpenMat? {
        guard let mat = mm.openMat(id), mat.createdBy == "me" else { return nil }
        return mat
    }

    var body: some View {
        MMScreen {
            MMHeader(title: "Review feedback", leading: {
                MMIconButton("chevron-left", label: "Back") { mm.back() }
            })
        } content: {
            if let mat = submission {
                VStack(alignment: .leading, spacing: MMSpace.s8) {
                    VStack(alignment: .leading, spacing: MMSpace.s6) {
                        if mat.status == .sentBack {
                            MMBadge("Changes requested", variant: .warning, icon: "message-circle")
                            Text("A few changes, then back on the mat.")
                                .mmFont(.display, 28, .extraBold, tracking: -0.03, lineHeight: 1.05)
                                .foregroundStyle(MMColor.textPrimary)
                            Text("Take a look at the feedback, update your open mat, and send it back for review.")
                                .mmFont(.body, 15, lineHeight: 1.45)
                                .foregroundStyle(MMColor.textSecondary)
                        } else {
                            OpenMatStatusBadge(status: mat.status)
                            Text("Your open mat has been updated.")
                                .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
                        }
                    }
                    SessionTicket(session: mat.ticket())
                    if mat.status == .sentBack {
                        VStack(alignment: .leading, spacing: MMSpace.s7) {
                            HStack(spacing: MMSpace.s5) {
                                Image("SilverbackMark").resizable().scaledToFit()
                                    .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: MMSpace.s2) {
                                    Text("Mat Monkey team").mmFont(.body, 15, .bold)
                                    Text("Reviewer").mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                                }
                            }
                            VStack(alignment: .leading, spacing: MMSpace.s4) {
                                Text("What needs changing").mmFont(.display, 16)
                                Text(mat.reviewNote.isEmpty ? "Please check your open mat details before sending it back for review." : mat.reviewNote)
                                    .mmFont(.body, 15, lineHeight: 1.45)
                                    .foregroundStyle(MMColor.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(MMSpace.s7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .mmCardSurface(radius: MMRadius.lg)
                    }
                }
                .padding(.horizontal, MMSpace.s6)
                .padding(.top, MMSpace.s8)
            } else {
                Text(loaded ? "This open mat isn't available." : "Loading…")
                    .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
                    .padding(MMSpace.s6)
            }
        } footer: {
            if let mat = submission {
                VStack(spacing: MMSpace.s6) {
                    if mat.status == .sentBack {
                        Text("Your details are saved and ready to edit.")
                            .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                            .multilineTextAlignment(.center)
                        MMButton("Fix open mat", size: .lg, iconLeft: "pencil", fullWidth: true) {
                            mm.go(.openMat(id: mat.id))
                        }
                    } else {
                        MMButton("View open mat", fullWidth: true) { mm.go(.openMatDetail(id: mat.id)) }
                    }
                }
            }
        }
        .task {
            if mm.openMat(id) == nil { await mm.loadOpenMats() }
            loaded = true
        }
        .accessibilityIdentifier("open-mat-review-feedback")
    }
}

// MARK: - Free open mats

/// Live open mats near you and your own, as the same cards as Coming up.
struct OpenMatsScreen: View {
    @Environment(AppModel.self) private var mm

    var body: some View {
        let nearby = mm.openMatsNearby.filter { $0.createdBy != "me" }
            .sorted { $0.nextDate() < $1.nextDate() }
        MMScreen {
            MMHeader(title: "Open mats in town", leading: {
                MMIconButton("chevron-left", label: "Back") { mm.back() }
            })
        } content: {
            if !nearby.isEmpty {
                MMEyebrow(title: "Near you", topPadding: MMSpace.s4) {
                    if let city = mm.openMatCity { MMMeta(city) }
                }
                VStack(spacing: MMLayout.sectionGap) {
                    ForEach(nearby) { mat in OpenMatPlanCard(mat: mat) }
                }
                .padding(.horizontal, MMSpace.s6)
            }
            if !mm.openMatBoard.cancelled.isEmpty {
                MMEyebrow("Cancelled")
                VStack(spacing: MMLayout.sectionGap) {
                    ForEach(mm.openMatBoard.cancelled) { mat in OpenMatPlanCard(mat: mat) }
                }
                .padding(.horizontal, MMSpace.s6)
            }
            if !mm.myOpenMats.isEmpty {
                MMEyebrow("Yours")
                VStack(spacing: MMLayout.sectionGap) {
                    ForEach(mm.myOpenMats) { mat in OpenMatPlanCard(mat: mat) }
                }
                .padding(.horizontal, MMSpace.s6)
            }
            Color.clear.frame(height: 24)
        } footer: {
            MMButton("Add an open mat", size: .lg, iconLeft: "plus", fullWidth: true) { mm.go(.openMat()) }
        }
        .task { await mm.loadOpenMats() }
    }
}

/// An open mat as a Coming up card: what kind it is, its status or Going, the ticket
/// (opens its details), and Join until you're going. Your own show their review status,
/// the admin's note, and Fix and resend when sent back.
struct OpenMatPlanCard: View {
    @Environment(AppModel.self) private var mm
    let mat: OpenMat

    var body: some View {
        let mine = mat.createdBy == "me"
        VStack(alignment: .leading, spacing: MMSpace.s4) {
            HStack(spacing: MMSpace.s3) {
                MMIcon(mat.isOneOff ? "calendar" : "repeat-2", size: 14, color: MMColor.textTertiary)
                Text(mat.isOneOff ? "One-off · \(mat.style.label)" : "Every \(mat.weekdayName) · \(mat.style.label)")
                    .mmFont(.body, 13, .medium).foregroundStyle(MMColor.textSecondary)
                    .lineLimit(1)
                Spacer()
                if mat.status == .archived {
                    OpenMatStatusBadge(status: mat.status)
                } else if mine {
                    OpenMatStatusBadge(status: mat.status)
                } else if mat.meGoing {
                    MMBadge("Going", variant: .success)
                }
            }
            if mat.status == .archived {
                SessionTicket(session: mat.ticket())
            } else {
                SessionTicket(session: mat.ticket()) { mm.go(.openMatDetail(id: mat.id)) }
            }
            if mine && mat.status == .sentBack {
                MMButton("View feedback", variant: .secondary, size: .sm, iconLeft: "message-circle", fullWidth: true) {
                    mm.go(.openMatFeedback(id: mat.id))
                }
            } else if !mine && mat.status == .live && !mat.meGoing {
                MMButton("Join open mat", size: .sm, iconLeft: "check", fullWidth: true) {
                    Task { await mm.setOpenMatGoing(mat.id, true) }
                }
                .disabled(mm.savingOpenMat)
            }
        }
    }
}

// MARK: - Open mat details

/// One open mat, laid out like a training session's details: the big ticket, an info card,
/// the note, what's available and who's coming. The organizer can fix a sent-back one or
/// unpublish it; everyone else joins from the footer.
struct OpenMatDetailScreen: View {
    @Environment(AppModel.self) private var mm
    let id: String
    @State private var loaded = false
    @State private var confirmUnpublish = false

    init(id: String) {
        self.id = id
    }

    var body: some View {
        Group {
            if let mat = mm.openMat(id), mat.status != .archived {
                detail(mat)
            } else {
                MMScreen {
                    MMHeader(title: "Open mat", leading: {
                        MMIconButton("chevron-left", label: "Back") { mm.back() }
                    })
                } content: {
                    Text(loaded ? "This open mat isn't on the map anymore." : "Loading…")
                        .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
                        .padding(.horizontal, 16)
                }
            }
        }
        // Opened from a notification: the board may not have this one yet.
        .task {
            if mm.openMat(id) == nil { await mm.loadOpenMats() }
            loaded = true
        }
    }

    private func detail(_ mat: OpenMat) -> some View {
        let isOrganizer = mat.createdBy == "me"
        return MMScreen {
            MMHeader(title: "", leading: {
                MMIconButton("chevron-left", label: "Back") { mm.back() }
            }, trailing: {
                if isOrganizer || mat.status == .live {
                    Menu {
                        if mat.status == .live {
                            Button { Task { await mm.copyOpenMatLink(mat.id) } } label: { Label("Copy link", image: "link") }
                                .disabled(mm.savingOpenMat)
                        }
                        if mat.status == .sentBack {
                            Button { mm.go(.openMatFeedback(id: mat.id)) } label: { Label("View feedback", image: "message-circle") }
                        }
                        if isOrganizer {
                            Button(role: .destructive) { confirmUnpublish = true } label: { Label("Unpublish open mat", image: "trash-2") }
                        }
                    } label: {
                        MMIcon("ellipsis", size: 20, color: MMColor.ink700)
                            .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Options for \(mat.displayTitle)")
                }
            })
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if isOrganizer && mat.status != .live {
                    HStack(spacing: MMSpace.s4) {
                        OpenMatStatusBadge(status: mat.status)
                        Text(mat.status == .sentBack ? "Fix it and send it again." : "Only you can see it until it's checked.")
                            .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                    }
                    .padding(.bottom, 14)
                    if mat.status == .sentBack && !mat.reviewNote.isEmpty {
                        OpenMatTeamNote(note: mat.reviewNote).padding(.bottom, 14)
                    }
                }
                SessionTicket(session: mat.ticket(), big: true)
                VStack(spacing: 0) {
                    infoRow(icon: "map-pin", text: "\(mat.venue) · \(mat.city)", divider: true)
                    infoRow(icon: "clock", text: mat.schedule, divider: true)
                    infoRow(icon: mat.isOneOff ? "calendar" : "repeat-2", text: mat.isOneOff ? "One-off" : "Every week", divider: true)
                    infoRow(icon: "users", text: mat.style.label, divider: false)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .mmCardSurface(radius: 22)
                .padding(.top, 14)
                if !mat.note.isEmpty {
                    Text("“\(mat.note)”").mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.ink700)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .padding(.top, 14)
                }
                if !mat.amenities.isEmpty {
                    Text("What's available").mmFont(.display, 18)
                        .padding(.horizontal, 4)
                        .padding(.top, 22)
                        .padding(.bottom, 10)
                    MMFlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(mat.amenities) { amenity in
                            MMBadge(amenity.label, icon: amenity.icon, height: 32, fontSize: 13, paddingX: 12)
                        }
                    }
                }
                OpenMatGoingSection(mat: mat)
                    .padding(.top, MMSpace.s8)
                Text(isOrganizer ? "You added it. Checked by Mat Monkey." : "Added by \(mm.person(mat.createdBy).firstName). Checked by Mat Monkey.")
                    .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                    .padding(.horizontal, 4)
                    .padding(.top, 12)
                Color.clear.frame(height: 16)
            }
            .padding(.horizontal, 16)
        } footer: {
            footer(mat, isOrganizer: isOrganizer)
        }
        .confirmationDialog("Unpublish \(mat.displayTitle)?", isPresented: $confirmUnpublish, titleVisibility: .visible) {
            Button("Unpublish", role: .destructive) { unpublish(mat) }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text(unpublishMessage(mat))
        }
    }

    @ViewBuilder
    private func footer(_ mat: OpenMat, isOrganizer: Bool) -> some View {
        if isOrganizer {
            switch mat.status {
            case .live:
                MMButton("Unpublish open mat", variant: .secondary, iconLeft: "circle-x", fullWidth: true) { confirmUnpublish = true }
                    .disabled(mm.savingOpenMat)
            case .sentBack:
                MMButton("View feedback", iconLeft: "message-circle", fullWidth: true) { mm.go(.openMatFeedback(id: mat.id)) }
            case .inReview, .archived:
                Text("We'll let you know once it's checked.")
                    .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        } else if mat.status == .live {
            if mat.meGoing {
                HStack(spacing: 8) {
                    MMBadge("You're going", variant: .success, dot: true, height: 34, fontSize: 14, paddingX: 14)
                    MMButton("Can't make it", variant: .ghost, size: .sm) {
                        Task { await mm.setOpenMatGoing(mat.id, false) }
                    }
                    .disabled(mm.savingOpenMat)
                }
                .frame(maxWidth: .infinity)
            } else {
                MMButton("Join open mat", iconLeft: "check", fullWidth: true) {
                    Task { await mm.setOpenMatGoing(mat.id, true) }
                }
                .disabled(mm.savingOpenMat)
            }
        }
    }

    private func unpublishMessage(_ mat: OpenMat) -> String {
        let others = mat.goingCount - (mat.meGoing ? 1 : 0)
        switch others {
        case ..<1: return "It comes off the map for everyone."
        case 1: return "It comes off the map, and the 1 person going gets a notification."
        default: return "It comes off the map, and the \(others) people going get a notification."
        }
    }

    private func unpublish(_ mat: OpenMat) {
        Task {
            guard await mm.unpublishOpenMat(mat.id) else { return }
            mm.back()
            mm.showToast("Unpublished. It's off the map.", .success)
        }
    }

    /// Partners by name; everyone else only as a count.
    private func infoRow(icon: String, text: String, divider: Bool) -> some View {
        HStack(spacing: 12) {
            MMIcon(icon, size: 18, color: MMColor.textTertiary)
            Text(text).mmFont(.body, 15, .medium).foregroundStyle(MMColor.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            if divider { Rectangle().fill(MMColor.borderSubtle).frame(height: 1) }
        }
    }
}

struct OpenMatStatusBadge: View {
    let status: OpenMatStatus

    var body: some View {
        switch status {
        case .inReview: MMBadge("In review", variant: .warning, dot: true)
        case .sentBack: MMBadge("Needs a tweak", variant: .soft, dot: true)
        case .live: MMBadge("Live", variant: .success, dot: true)
        case .archived: MMBadge("Cancelled")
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
                Text(mat.displayTitle).mmFont(.display, 18, tracking: -0.015, lineHeight: 1.15).foregroundStyle(MMColor.textPrimary)
                Text("\(mat.schedule) · \(mat.style.label)")
                    .mmFont(.body, 13, lineHeight: 1.3).foregroundStyle(MMColor.textSecondary)
                Text("\(mat.venue) · \(mat.city)")
                    .mmFont(.body, 13, lineHeight: 1.3).foregroundStyle(MMColor.textSecondary)
            }
            if !mat.amenities.isEmpty {
                MMFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(mat.amenities) { amenity in MMBadge(amenity.label, icon: amenity.icon) }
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

/// The same avatar-and-name rhythm as Invite friends, with a read-only full list.
private struct OpenMatGoingSection: View {
    @Environment(AppModel.self) private var mm
    let mat: OpenMat
    @State private var showingAll = false

    private var people: [Person] {
        let profiles = Dictionary(mat.goingPeople.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return mat.goingIDs.map { id in id == "me" ? mm.me : profiles[id] ?? mm.person(id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s5) {
            HStack {
                Text("Who's coming").mmFont(.display, 18)
                Spacer()
                if !people.isEmpty {
                    Button { showingAll = true } label: {
                        Text("See all").mmFont(.display, 14, .bold)
                            .foregroundStyle(MMColor.textLink)
                            .frame(minHeight: MMLayout.tapTarget)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("See all people going")
                }
            }
            if people.isEmpty {
                Text(mat.goingCount == 0 ? "Be the first to join." : "\(mat.goingCount) people going")
                    .mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: MMSpace.s4) {
                        ForEach(Array(people.prefix(8))) { person in
                            VStack(spacing: MMSpace.s3) {
                                MMAvatar(name: person.name, photo: person.photo, size: 52)
                                Text(person.id == "me" ? "You" : person.firstName)
                                    .mmFont(.body, 13, .medium, lineHeight: 1)
                                    .foregroundStyle(MMColor.textSecondary).lineLimit(1)
                            }
                            .frame(width: 64)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(person.id == "me" ? "You" : person.name), going")
                        }
                    }
                    .padding(.vertical, MMSpace.s4)
                }
            }
        }
        .sheet(isPresented: $showingAll) {
            MMScreen {
                MMHeader(title: "Who's coming", leading: {
                    MMIconButton("x", label: "Close") { showingAll = false }
                })
            } content: {
                VStack(alignment: .leading, spacing: MMSpace.s6) {
                    Text(mat.displayTitle).mmFont(.display, 18)
                    Text("\(mat.goingCount) \(mat.goingCount == 1 ? "person" : "people") going")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                    LazyVStack(spacing: MMSpace.s6) {
                        ForEach(people) { person in
                            HStack(spacing: MMSpace.s5) {
                                MMAvatar(name: person.name, photo: person.photo, size: 44)
                                Text(person.id == "me" ? "You" : person.name)
                                    .mmFont(.body, 15, .semibold).foregroundStyle(MMColor.textPrimary)
                                Spacer()
                            }
                        }
                    }
                }
                .padding(MMSpace.s6)
            }
        }
    }
}
