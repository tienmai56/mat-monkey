import SwiftUI

/// Tab 1: open upcoming plans and completed memories from your crew.
struct ActivityScreen: View {
    @Environment(AppModel.self) private var mm
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            feed(at: context.date)
        }
    }

    private func feed(at now: Date) -> some View {
        // Quick logging uses the weekly calendar and Coming up tickets. A retained
        // session prompt would reintroduce the old upcoming card after its start.
        let prompt = mm.quickTrainingLogEnabled ? nil : mm.activityPrompt(at: now)
        let openSessions = mm.openCrewSessions(at: now)
        let plans = mm.activityPlans(at: now)
        return MMScreen(tabPadding: true, lazyContent: true, onRefresh: {
            await mm.runtime?.refreshActivity()
        }) {
            MMHeader(title: "Activity", large: true, leading: {
                MMHeaderMark()
                    .onLongPressGesture { if !mm.isLive { mm.showDemoPanel = true } }
                    .accessibilityHint(mm.isLive ? "" : "Long press for prototype tools")
            }, trailing: {
                MMHeaderActions()
            })
        } content: {
            // Last month's review: here on the 1st and 2nd, then it leaves on its own.
            if let period = mm.monthReviewPeriod(at: now) {
                MonthReviewEntryCard(period: period)
                    .padding(.horizontal, MMSpace.s6)
                    .padding(.top, MMSpace.s2)
                    .padding(.bottom, MMSpace.s6)
            }
            if mm.quickTrainingLogEnabled {
                TrainingWeekCard(anchor: now, isActivity: true)
                    .accessibilityIdentifier("activity-training-calendar")
                    .padding(.horizontal, MMSpace.s6)
                    .padding(.top, MMSpace.s2)
                    .padding(.bottom, MMSpace.s6)
            }
            if !mm.pendingTrainingInvitations.isEmpty {
                MMEyebrow("Invites", topPadding: mm.quickTrainingLogEnabled ? MMSpace.s0 : MMSpace.s4)
                ActivityInvitesCard(invitations: mm.pendingTrainingInvitations)
                    .padding(.horizontal, MMSpace.s6)
                    .padding(.bottom, MMSpace.s6)
            }
            if let session = prompt, mm.startDate(of: session) <= now,
               !plans.contains(where: { $0.id == session.id }) {
                ReadyToShare(session: session, now: now)
                    .padding(.top, MMSpace.s5)
                    .padding(.bottom, MMSpace.s5)
            }
            FollowSuggestionsSection()
            FreeOpenMatsSection()
            if mm.feedPosts.isEmpty && plans.isEmpty && openSessions.isEmpty {
                EmptyActivity(prompt: prompt, now: now)
            } else {
                if !plans.isEmpty {
                    MMEyebrow("Coming up", topPadding: MMSpace.s4, icon: "calendar")
                    if plans.count > 1 {
                        SessionCarousel(plans: plans) { ActivityPlanCard(session: $0) }
                            .padding(.bottom, MMSpace.s6)
                    } else if let session = plans.first {
                        ActivityPlanCard(session: session)
                            .padding(.horizontal, MMSpace.s6)
                            .padding(.bottom, MMSpace.s6)
                    }
                }
                if !openSessions.isEmpty {
                    OpenFromCrewSection(sessions: openSessions)
                }
                if !mm.feedPosts.isEmpty {
                    MMEyebrow("Activity", topPadding: MMSpace.s4, icon: "house")
                }
                ForEach(mm.feedPosts) { post in
                    PostCard(post: post, highlight: post.id == mm.highlight)
                }
                if mm.isLive && !mm.feedPosts.isEmpty {
                    MMButton("Load older memories", variant: .ghost) {
                        Task { _ = await mm.runtime?.perform("load_more_feed", [:]) }
                    }.padding(.horizontal, 16)
                }
                Text("You're all caught up with your crew.\nGo make a new memory.")
                    .mmFont(.body, 13, .medium, lineHeight: 1.45)
                    .foregroundStyle(MMColor.textTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 40)
                    .padding(.top, 10)
                    .padding(.bottom, 20)
            }
        }
        .task(id: mm.quickLogAccount) { await mm.syncContactSuggestions() }
        .task(id: mm.me.gym) { await mm.loadFollowSuggestions() }
        .task(id: mm.me.gym) { await mm.loadOpenMats() }
    }
}

/// "Train with people you know": people at your gym, matched from your contacts and
/// who train with your training partners. It shows whenever someone qualifies. The x hides it
/// at once, with Undo for five seconds; it comes back only when someone new qualifies.
private struct FollowSuggestionsSection: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// People just followed from the card: their tile says Following, then leaves.
    @State private var kept: Set<String> = []
    @State private var undo: Undo?

    private struct Undo: Equatable {
        let id = UUID()
        let previous: Set<String>?
    }

    var body: some View {
        Group {
            if let undo {
                undoRow(undo)
                    .transition(.opacity)
            } else if mm.showsFollowSuggestions(keeping: kept) {
                card(mm.followSuggestions(keeping: kept))
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .padding(.horizontal, MMSpace.s6)
        .animation(MMMotion.easeOut(), value: undo)
    }

    private func card(_ suggestions: [FollowSuggestion]) -> some View {
        let shown = Array(suggestions.prefix(AppModel.followSuggestionLimit))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: MMSpace.s4) {
                VStack(alignment: .leading, spacing: MMSpace.s2) {
                    Text("Train with people you know")
                        .mmFont(.display, 18, tracking: -0.015, lineHeight: 1.2)
                        .foregroundStyle(MMColor.textPrimary)
                    Text(subtitle(suggestions))
                        .mmFont(.body, 13, lineHeight: 1.4)
                        .foregroundStyle(MMColor.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                MMIconButton("x", label: "Dismiss suggestions") { dismiss() }
                    .padding(.top, -10)
            }
            .padding(.leading, MMSpace.s6)
            .padding(.trailing, MMSpace.s3)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(shown) { tile($0) }
                    if suggestions.count > shown.count { seeAll }
                }
                .padding(.horizontal, MMSpace.s6)
                .padding(.vertical, 2)
            }
        }
        .padding(.vertical, MMSpace.s6)
        .mmCardSurface(radius: MMRadius.lg)
        .padding(.bottom, MMSpace.s6)
    }

    private func tile(_ s: FollowSuggestion) -> some View {
        let p = s.person
        let following = mm.isFollowing(p.id)
        return VStack(spacing: MMSpace.s4) {
            Button { mm.openPerson(p.id) } label: {
                VStack(spacing: MMSpace.s4) {
                    MMAvatar(name: p.name, photo: p.photo, size: 60, belt: p.belt)
                        .padding(.top, MMSpace.s2)
                    Text(p.name)
                        .mmFont(.display, 16, tracking: -0.015, lineHeight: 1.25)
                        .foregroundStyle(MMColor.textPrimary)
                        .lineLimit(1)
                    reasonChip(s.reason)
                    Text("\(p.belt.title) belt")
                        .mmFont(.body, 12, .medium)
                        .foregroundStyle(MMColor.textTertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(MMPressStyle(scale: 0.98))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(p.name), \(reasonText(s.reason)), \(p.belt.title) belt")
            .accessibilityHint("Opens \(p.firstName)'s profile")
            Group {
                if following {
                    MMButton("Following", variant: .secondary, size: .sm, iconLeft: "check", fullWidth: true) { mm.setFollowing(p.id, false) }
                        .accessibilityLabel("Following \(p.name)")
                        .accessibilityHint("Unfollows")
                } else {
                    MMButton("Follow", variant: .inverse, size: .sm, iconLeft: "user-plus", fullWidth: true) { follow(p.id) }
                        .accessibilityLabel("Follow \(p.name)")
                }
            }
            .disabled(mm.pendingFollows.contains(p.id))
        }
        .padding(.horizontal, MMSpace.s5)
        .padding(.top, MMSpace.s6)
        .padding(.bottom, MMSpace.s5)
        .frame(width: 148)
        .background(RoundedRectangle(cornerRadius: MMRadius.lg, style: .continuous).fill(MMColor.bgApp))
        .animation(MMMotion.bounce(MMMotion.base), value: following)
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    private func reasonChip(_ reason: FollowSuggestion.Reason) -> some View {
        let (icon, fill, ink): (String, Color, Color) = switch reason {
        case .contact: ("user-check", MMColor.plum100, MMColor.plum700)
        case .partners: ("users", MMColor.mint100, MMColor.mint700)
        case .gym: ("map-pin", MMColor.sky100, MMColor.sky700)
        }
        return HStack(spacing: MMSpace.s2) {
            MMIcon(icon, size: 13, weight: .bold, color: ink)
            Text(reasonText(reason))
                .mmFont(.body, 12, .semibold, lineHeight: 1)
                .foregroundStyle(ink)
                .lineLimit(1)
        }
        .padding(.horizontal, MMSpace.s4)
        .frame(height: 24)
        .background(Capsule().fill(fill))
    }

    private func reasonText(_ reason: FollowSuggestion.Reason) -> String {
        switch reason {
        case .contact: "In your contacts"
        case .partners(let ids):
            ids.count == 1 ? "Trains with \(mm.person(ids[0]).firstName)" : "\(ids.count) shared partners"
        case .gym(let gym): "At \(gym)"
        }
    }

    /// Names the one source when there's only one, so the card says why it's here.
    private func subtitle(_ suggestions: [FollowSuggestion]) -> String {
        var contacts = false, partners = false, gym: String?
        for s in suggestions {
            switch s.reason {
            case .contact: contacts = true
            case .partners: partners = true
            case .gym(let name): gym = name
            }
        }
        switch (contacts, partners, gym) {
        case (true, false, nil): return "Teammates from your contacts you don't follow yet."
        case (false, true, nil): return "People who train with your training partners."
        case (false, false, let gym?): return "Teammates at \(gym) you don't follow yet."
        default: return "From your gym, your contacts and your partners' partners."
        }
    }

    private var seeAll: some View {
        Button { mm.go(.people) } label: {
            VStack(spacing: MMSpace.s4) {
                MMIcon("search", size: 20, color: MMColor.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(MMColor.white))
                Text("See all")
                    .mmFont(.display, 14, tracking: -0.01, lineHeight: 1)
                    .foregroundStyle(MMColor.textPrimary)
            }
            .frame(width: 112)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: MMRadius.lg, style: .continuous).fill(MMColor.surfaceSunken))
            .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle(scale: 0.97))
        .accessibilityLabel("See all suggestions")
        .accessibilityHint("Opens people search")
    }

    private func undoRow(_ undo: Undo) -> some View {
        HStack(spacing: 10) {
            Text("Hidden. New faces will bring it back, or find people in Search.")
                .mmFont(.body, 13, lineHeight: 1.4)
                .foregroundStyle(MMColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            MMButton("Undo", variant: .secondary, size: .sm) {
                mm.undoDismissFollowSuggestions(undo.previous)
                self.undo = nil
            }
        }
        .padding(.leading, MMSpace.s6)
        .padding(.trailing, MMSpace.s3)
        .padding(.vertical, MMSpace.s3)
        .background(RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous).fill(MMColor.surfaceSunken))
        .padding(.bottom, MMSpace.s6)
        .accessibilityElement(children: .contain)
        .task(id: undo.id) {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, self.undo == undo else { return }
            self.undo = nil
        }
    }

    private func dismiss() {
        let previous = mm.dismissFollowSuggestions()
        kept = []
        undo = Undo(previous: previous)
        AccessibilityNotification.Announcement("Suggestions hidden").post()
    }

    /// Follow flips to Following right away; a moment later the tile slides out.
    private func follow(_ id: String) {
        kept.insert(id)
        mm.setFollowing(id, true)
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(reduceMotion ? nil : MMMotion.easeOut()) { _ = kept.remove(id) }
        }
    }
}

/// Pending invitations, right below This week. Opens Notifications on the Invites tab.
private struct ActivityInvitesCard: View {
    @Environment(AppModel.self) private var mm
    let invitations: [TrainingInvitation]

    private var hosts: [Person] {
        var seen = Set<String>()
        return invitations.map(\.organizer).filter { seen.insert($0).inserted }.map(mm.person)
    }

    private var headline: String {
        let names = hosts.map(\.firstName)
        switch names.count {
        case 0, 1: return "\(names.first ?? "A partner") invited you to train"
        case 2: return "\(names[0]) and \(names[1]) invited you"
        default: return "\(names[0]), \(names[1]) and \(names.count - 2) more invited you"
        }
    }

    private var detail: String {
        if invitations.count == 1 { return invitations[0].title ?? "Tap to see the invite" }
        return "\(invitations.count) sessions waiting on you"
    }

    var body: some View {
        Button { mm.go(.notifications(invites: true)) } label: {
            HStack(spacing: 14) {
                PeekingInviteTile()
                VStack(alignment: .leading, spacing: 6) {
                    Text(headline)
                        .mmFont(.display, 16, tracking: -0.015, lineHeight: 1.2)
                        .foregroundStyle(MMColor.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: MMSpace.s4) {
                        MMAvatarStack(people: hosts.map(\.avatar), size: 22, max: 3, ring: MMColor.white)
                        Text(detail)
                            .mmFont(.body, 13, lineHeight: 1.3)
                            .foregroundStyle(MMColor.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(invitations.count)")
                    .mmFont(.body, 13, .bold, lineHeight: 1)
                    .foregroundStyle(MMColor.textOnAccent)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 24, minHeight: 24)
                    .background(Capsule().fill(MMColor.accent))
                MMIcon("chevron-right", size: 18, color: MMColor.ink400)
            }
            .padding(.vertical, 12)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .mmCardSurface(radius: MMRadius.lg)
            .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Invites, \(invitations.count) waiting. \(headline). \(detail)")
        .accessibilityHint("Opens your invites")
        .accessibilityAddTraits(.isButton)
    }
}

/// The Silverback peeks out of an envelope, nods, then ducks back: about a 5s loop.
/// Reduce Motion holds the peeking pose.
private struct PeekingInviteTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Peek {
        var drop: CGFloat = 19
        var tilt: Double = 0
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            monkey
                .frame(width: 22)
                .offset(x: 17, y: 5)
            ZStack {
                RoundedRectangle(cornerRadius: 3.3, style: .continuous)
                    .fill(MMColor.white)
                    .frame(width: 33.3, height: 26.7)
                MMIcon("mail", size: 40, color: MMColor.coral700)
            }
            .frame(width: 40, height: 40)
            .offset(x: 8, y: 16)
        }
        .frame(width: 56, height: 56, alignment: .topLeading)
        .background(MMColor.accentTint)
        .clipShape(RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var monkey: some View {
        let mark = Image("SilverbackMark").resizable().scaledToFit()
        if reduceMotion {
            mark
        } else {
            mark.keyframeAnimator(initialValue: Peek(), repeating: true) { content, peek in
                content
                    .rotationEffect(.degrees(peek.tilt), anchor: .bottom)
                    .offset(y: peek.drop)
            } keyframes: { _ in
                KeyframeTrack(\.drop) {
                    LinearKeyframe(19, duration: 0.4)
                    SpringKeyframe(-2, duration: 0.4, spring: .bouncy)
                    CubicKeyframe(0, duration: 0.2)
                    LinearKeyframe(0, duration: 2.3)
                    CubicKeyframe(19, duration: 0.5)
                    LinearKeyframe(19, duration: 1.2)
                }
                KeyframeTrack(\.tilt) {
                    LinearKeyframe(0, duration: 1.4)
                    CubicKeyframe(7, duration: 0.2)
                    CubicKeyframe(0, duration: 0.2)
                    CubicKeyframe(-7, duration: 0.2)
                    CubicKeyframe(0, duration: 0.2)
                    LinearKeyframe(0, duration: 2.8)
                }
            }
        }
    }
}

/// Free open mats above Coming up: the soonest approved open mats near you as one compact
/// list (date tile, title, time · gym · style, how often it runs). Rows open the open mat's
/// details; joining happens there. With none yet, the Silverback's map shows instead.
/// Your own submissions' review status lives off Activity.
private struct FreeOpenMatsSection: View {
    @Environment(AppModel.self) private var mm

    /// How many open mats the Activity list shows before See all.
    static let listLimit = 3

    var body: some View {
        let nearby = mm.openMatsNearby.sorted { $0.nextDate() < $1.nextDate() }
        let shown = Array(nearby.prefix(Self.listLimit))
        VStack(alignment: .leading, spacing: 0) {
            MMEyebrow(title: "Open mats in town", topPadding: MMSpace.s4, icon: "map-pin") {
                if nearby.count > Self.listLimit {
                    Button { mm.go(.openMats) } label: {
                        Text("See all \(nearby.count)")
                            .mmFont(.display, 14, .bold, lineHeight: 1).foregroundStyle(MMColor.textLink)
                            .frame(minHeight: MMLayout.tapTarget)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("See all \(nearby.count) open mats in town")
                }
            }
            if nearby.isEmpty {
                FreeOpenMatsCard()
                    .padding(.horizontal, MMSpace.s6)
                    .padding(.bottom, MMSpace.s6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, mat in
                        if index > 0 {
                            Rectangle().fill(MMColor.borderSubtle).frame(height: 1)
                        }
                        OpenMatListRow(mat: mat)
                    }
                }
                .padding(.vertical, MMSpace.s2)
                .mmCardSurface(radius: MMRadius.lg)
                .padding(.horizontal, MMSpace.s6)
                // The link's 44pt tap target already leaves ~13pt above its text;
                // pull it up so the line sits about 8pt under the card.
                FreeOpenMatsAddLink()
                    .padding(.horizontal, MMSpace.s6 + MMSpace.s2)
                    .padding(.top, -MMSpace.s3)
                    .padding(.bottom, MMSpace.s6)
            }
        }
        .accessibilityIdentifier("activity-free-open-mats")
    }
}

/// One open mat in Activity's list. The whole row opens its details; there is no CTA on the row.
private struct OpenMatListRow: View {
    @Environment(AppModel.self) private var mm
    let mat: OpenMat

    var body: some View {
        let ticket = mat.ticket()
        let mine = mat.createdBy == "me"
        Button {
            mm.go(mine && mat.status == .sentBack ? .openMatFeedback(id: mat.id) : .openMatDetail(id: mat.id))
        } label: {
            HStack(spacing: MMSpace.s5) {
                VStack(spacing: 0) {
                    Text(ticket.day.uppercased())
                        .mmFont(.body, 11, .bold, tracking: 0.1, lineHeight: 1.2)
                    Text("\(ticket.date)")
                        .mmFont(.display, 24, tracking: -0.03, lineHeight: 1)
                }
                .foregroundStyle(MMColor.coral700)
                .frame(width: 52, height: 60)
                .background(MMColor.accentTint, in: RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous))

                VStack(alignment: .leading, spacing: MMSpace.s1) {
                    Text(mat.displayTitle)
                        .mmFont(.display, 16, tracking: -0.015, lineHeight: 1.25)
                        .foregroundStyle(MMColor.textPrimary)
                        .lineLimit(1)
                    Text("\(mat.startTime) · \(mat.style.label)")
                        .mmFont(.body, 13, lineHeight: 1.3)
                        .foregroundStyle(MMColor.textSecondary)
                        .lineLimit(1)
                    HStack(spacing: MMSpace.s2) {
                        MMIcon(mat.isOneOff ? "calendar" : "repeat-2", size: 12, color: MMColor.textTertiary)
                        Text(kind(mine: mine))
                            .mmFont(.body, 12, lineHeight: 1.3)
                            .foregroundStyle(MMColor.textTertiary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !mine && mat.meGoing {
                    MMBadge("Going", variant: .success)
                }
            }
            .padding(.horizontal, MMSpace.s6 - 2)
            .padding(.vertical, MMSpace.s5 - 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the open mat's details")
        .accessibilityIdentifier("activity-open-mat-\(mat.id)")
    }

    private func kind(mine: Bool) -> String {
        let schedule = mat.isOneOff ? "One-off" : "Every \(mat.weekdayName)"
        return mine ? "\(schedule) · You host" : schedule
    }
}

/// "Your gym runs one? Add an open mat" under the list.
private struct FreeOpenMatsAddLink: View {
    @Environment(AppModel.self) private var mm

    var body: some View {
        HStack(spacing: MMSpace.s2) {
            Text("Your gym runs one?")
                .mmFont(.body, 13, lineHeight: 1.3).foregroundStyle(MMColor.textTertiary)
            Button { mm.go(.openMat()) } label: {
                Text("Add an open mat")
                    .mmFont(.body, 13, .bold, lineHeight: 1.3).foregroundStyle(MMColor.textLink)
                    .frame(minHeight: MMLayout.tapTarget)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add your gym's open mat")
        }
    }
}

/// No open mats near you yet: the Silverback's map, with Add under it.
private struct FreeOpenMatsCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s4) {
            OpenMatsMap(sign: "Add the first one near you")
                .allowsHitTesting(false)
            FreeOpenMatsFooter()
                .padding(.horizontal, MMSpace.s3)
                .padding(.bottom, MMSpace.s2)
        }
        .padding(MMSpace.s4)
        .mmCardSurface(radius: MMRadius.lg)
    }
}

/// "Your gym runs one?" with Add, under the empty map.
private struct FreeOpenMatsFooter: View {
    @Environment(AppModel.self) private var mm

    var body: some View {
        HStack(spacing: MMSpace.s4) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your gym runs one?").mmFont(.display, 15, tracking: -0.015, lineHeight: 1.2).foregroundStyle(MMColor.textPrimary)
                Text("Add it. We'll check it and put it on the map.")
                    .mmFont(.body, 13, lineHeight: 1.3).foregroundStyle(MMColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MMButton("Add", size: .sm, iconLeft: "plus") { mm.go(.openMat()) }
                .accessibilityLabel("Add your gym's open mat")
        }
    }
}

/// The Silverback tilts behind a sign on the open mats map.
/// Reduce Motion keeps the same illustration without movement.
private struct OpenMatsMap: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var sign = "Add the first one near you"

    /// Pin positions as fractions of the map; the crew bubbles sit by the second and fourth.
    private static let pins: [CGPoint] = [
        CGPoint(x: 0.13, y: 0.22), CGPoint(x: 0.85, y: 0.2),
        CGPoint(x: 0.21, y: 0.76), CGPoint(x: 0.88, y: 0.78)
    ]
    private static let crew: [Int] = [1, 3]

    private struct Tilt {
        var angle: Double = 0
        var lift: CGFloat = 0
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                streets(size)
                ForEach(Self.pins.indices, id: \.self) { index in
                    pin(index)
                        .position(x: Self.pins[index].x * size.width, y: Self.pins[index].y * size.height)
                }
                ForEach(Self.crew, id: \.self) { index in
                    crewBubble
                        .position(x: Self.pins[index].x * size.width - 22, y: Self.pins[index].y * size.height - 10)
                }
                silverback
                    .position(x: size.width / 2, y: size.height / 2 + 4)
            }
        }
        .frame(height: 116)
        .background(MMColor.surfaceSunken)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityHidden(true)
    }

    private func streets(_ size: CGSize) -> some View {
        Canvas { context, canvas in
            let w = canvas.width, h = canvas.height
            func road(_ points: [(CGFloat, CGFloat)], width: CGFloat) {
                var path = Path()
                path.move(to: CGPoint(x: points[0].0 * w, y: points[0].1 * h))
                path.addQuadCurve(to: CGPoint(x: points[2].0 * w, y: points[2].1 * h),
                                  control: CGPoint(x: points[1].0 * w, y: points[1].1 * h))
                context.stroke(path, with: .color(MMColor.white), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            road([(-0.05, 0.34), (0.5, 0.2), (1.05, 0.26)], width: 8)
            road([(-0.05, 0.8), (0.5, 0.9), (1.05, 0.72)], width: 7)
            road([(0.27, -0.1), (0.22, 0.5), (0.31, 1.1)], width: 7)
            road([(0.76, -0.1), (0.8, 0.5), (0.74, 1.1)], width: 8)
            for block in [CGRect(x: 0.05, y: 0.42, width: 0.15, height: 0.26), CGRect(x: 0.83, y: 0.42, width: 0.13, height: 0.24)] {
                let rect = CGRect(x: block.minX * w, y: block.minY * h, width: block.width * w, height: block.height * h)
                context.fill(Path(roundedRect: rect, cornerRadius: 8, style: .continuous), with: .color(MMColor.paper3))
            }
        }
    }

    /// Ink pins drop in one after another when the map appears.
    private func pin(_ index: Int) -> some View {
        MMIcon("map-pin", size: 22, weight: .bold, color: MMColor.ink900)
            .modifier(DropIn(active: !reduceMotion, delay: 0.25 + Double(index) * 0.16))
    }

    /// A placeholder monkey (not anyone real yet) in a white bubble: "who's going" to come.
    private var crewBubble: some View {
        ZStack {
            Circle().fill(MMColor.white).mmShadowCard()
            MMMonkey(look: MMMonkeyLook(), size: 20, placeholder: true)
        }
        .frame(width: 28, height: 28)
    }

    private var silverback: some View {
        VStack(spacing: -12) {
            mark
                .frame(width: 46, height: 52)
            Text(sign)
                .mmFont(.display, 14, tracking: -0.02, lineHeight: 1.15)
                .foregroundStyle(MMColor.textSecondary)
                .lineLimit(1)
                .padding(.horizontal, MMSpace.s5)
                .padding(.vertical, MMSpace.s3)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(MMColor.white))
                .rotationEffect(.degrees(-2))
        }
    }

    /// The Silverback as drawn, tilting now and then: about a 6s loop.
    @ViewBuilder
    private var mark: some View {
        let image = Image("SilverbackMark").resizable().scaledToFit()
        if reduceMotion {
            image
        } else {
            image.keyframeAnimator(initialValue: Tilt(), repeating: true) { content, tilt in
                content
                    .rotationEffect(.degrees(tilt.angle), anchor: .bottom)
                    .offset(y: tilt.lift)
            } keyframes: { _ in
                KeyframeTrack(\.angle) {
                    LinearKeyframe(0, duration: 4.2)
                    CubicKeyframe(-6, duration: 0.35)
                    CubicKeyframe(5, duration: 0.4)
                    CubicKeyframe(0, duration: 0.4)
                    LinearKeyframe(0, duration: 0.65)
                }
                KeyframeTrack(\.lift) {
                    LinearKeyframe(0, duration: 4.2)
                    CubicKeyframe(-3, duration: 0.35)
                    LinearKeyframe(-3, duration: 0.4)
                    CubicKeyframe(0, duration: 0.4)
                    LinearKeyframe(0, duration: 0.65)
                }
            }
        }
    }
}

/// Drops a pin in from above with a bounce, after `delay`, whenever `active` turns on.
private struct DropIn: ViewModifier {
    let active: Bool
    let delay: Double
    @State private var landed = false

    func body(content: Content) -> some View {
        content
            .offset(y: active && !landed ? -18 : 0)
            .opacity(active && !landed ? 0 : 1)
            .onChange(of: active, initial: true) { _, on in
                guard on else { landed = false; return }
                landed = false
                withAnimation(MMMotion.bounce(MMMotion.slow).delay(delay)) { landed = true }
            }
    }
}

/// An invitation to train, using the same ticket as Training and session details.
private struct ActivityPlanCard: View {
    @Environment(AppModel.self) private var mm
    let session: Session

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s4) {
            HStack(spacing: MMSpace.s3) {
                MMIcon(session.privacy == .link ? "link" : "lock", size: 14, color: MMColor.textTertiary)
                Text(session.privacy == .link ? "Anyone with the link" : "Friends only")
                    .mmFont(.body, 13, .medium).foregroundStyle(MMColor.textSecondary)
                Spacer()
                if session.status(of: "me") == .going {
                    MMBadge(session.organizer == "me" ? "You host" : "Going", variant: .success)
                }
            }
            SessionTicket(session: session) { mm.go(.session(id: session.id)) }
            if session.organizer != "me" && session.status(of: "me") != .going {
                MMButton("Join session", size: .sm, iconLeft: "check", fullWidth: true) {
                    mm.rsvp(session.id, .going)
                }
                .disabled(mm.busy)
            }
        }
    }
}

/// Activity › Open from your crew: open plans with joining in session details.
/// Joined sessions stay visible; all RSVP actions live in session details.
private struct OpenFromCrewSection: View {
    let sessions: [Session]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MMEyebrow(title: "Open from your crew", topPadding: MMSpace.s4) {
                if sessions.count > 1 { MMMeta("\(sessions.count) sessions") }
            }
            if sessions.count > 1 {
                SessionCarousel(plans: sessions) { OpenCrewSessionCard(session: $0) }
                    .padding(.bottom, MMSpace.s6)
            } else if let session = sessions.first {
                OpenCrewSessionCard(session: session)
                    .padding(.horizontal, MMSpace.s6)
                    .padding(.bottom, MMSpace.s6)
            }
        }
        .accessibilityIdentifier("activity-open-from-crew")
    }
}

/// Use the same ticket and avatar layout as the other upcoming session cards.
private struct OpenCrewSessionCard: View {
    @Environment(AppModel.self) private var mm
    let session: Session

    var body: some View {
        SessionTicket(session: session, showsHostNameOnly: true) {
            mm.go(.session(id: session.id))
        }
    }
}

/// Two or more sessions: a horizontal carousel of tickets at 90% width, so the
/// next one peeks in from the right. Cards snap into place; dots show the position.
private struct SessionCarousel<Card: View>: View {
    let plans: [Session]
    @ViewBuilder let card: (Session) -> Card

    @State private var visibleID: Session.ID?

    private var index: Int { plans.firstIndex { $0.id == visibleID } ?? 0 }

    var body: some View {
        VStack(spacing: MMSpace.s5) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: MMSpace.s5) {
                    ForEach(plans) { session in
                        card(session)
                            .containerRelativeFrame(.horizontal) { width, _ in width * 0.9 }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, MMLayout.gutter, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $visibleID)
            // Keep card shadows and ticket notches from being clipped at the edges.
            .scrollClipDisabled()

            ComingUpDots(count: plans.count, index: index)
        }
        .sensoryFeedback(.selection, trigger: visibleID)
    }
}

/// Page dots under a session carousel: the current card's dot stretches into a pill.
private struct ComingUpDots: View {
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: MMSpace.s3) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == index ? MMColor.ink900 : MMColor.ink200)
                    .frame(width: i == index ? 18 : 6, height: 6)
            }
        }
        .animation(MMMotion.easeOut(), value: index)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Session \(index + 1) of \(count)")
    }
}

/// The nearest session: share a past roll, or open an upcoming plan.
private struct ReadyToShare: View {
    @Environment(AppModel.self) private var mm
    let session: Session
    let now: Date
    var keepsUpcomingStyle = false
    @State private var confirmingSkip = false

    private var hasStarted: Bool { mm.startDate(of: session) <= now }
    private var showsPastPrompt: Bool { hasStarted && !keepsUpcomingStyle }
    private var canShare: Bool { showsPastPrompt && session.organizer == "me" }

    /// Solo sessions share with the crew; never "the 1 of you".
    private var shareLine: String {
        if !showsPastPrompt { return "\(session.day) \(session.month) \(session.date) · \(session.time) · \(session.gym)" }
        if !canShare { return "Your crew's post-roll memory starts here." }
        switch session.people.count {
        case ...1: return "Wrap up your training."
        case 2: return "Wrap up training for the two of you."
        case let n: return "Wrap up training for the \(n) of you."
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            MMIcon(showsPastPrompt ? "camera" : "calendar", size: 28, color: MMColor.ink500)
                .frame(width: 64, height: 64)
                .background(keepsUpcomingStyle ? MMColor.white : MMColor.paper2)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .background(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(.white).padding(-3))
                .rotationEffect(.degrees(-4))
            VStack(alignment: .leading, spacing: 0) {
                Text(showsPastPrompt ? "How was \(session.title)?" : session.title)
                    .mmFont(.display, 17, lineHeight: 1.2)
                    .foregroundStyle(keepsUpcomingStyle ? MMColor.ink900 : MMColor.paper)
                Text(shareLine)
                    .mmFont(.body, 13, .medium, lineHeight: 1.35)
                    .foregroundStyle(keepsUpcomingStyle ? MMColor.ink700 : MMColor.ink200)
                    .padding(.top, 4)
                HStack(spacing: 14) {
                    MMButton(canShare ? "Complete session" : "View session", variant: keepsUpcomingStyle ? .secondary : .primary,
                             size: .sm, iconLeft: canShare ? "check" : "calendar") {
                        if canShare {
                            Task { await mm.completeTrainingAndContinue(session) }
                        } else {
                            mm.go(.session(id: session.id))
                        }
                    }
                    if canShare {
                        Button("Didn't train") { confirmingSkip = true }
                            .mmFont(.body, 13, .semibold, lineHeight: 1.2)
                            .foregroundStyle(MMColor.ink200)
                            .frame(minHeight: 36)
                    }
                }
                .padding(.top, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(keepsUpcomingStyle ? MMColor.paper2 : MMColor.ink900))
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .confirmationDialog("Didn't train at \(session.title)?", isPresented: $confirmingSkip, titleVisibility: .visible) {
            Button("Delete session", role: .destructive) { mm.deleteSession(session.id) }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text(session.people.count > 1 ? "It comes off everyone's schedule and won't be shared." : "It comes off your schedule and won't be shared.")
        }
    }
}

/// No open Activity plans or completed memories yet.
private struct EmptyActivity: View {
    @Environment(AppModel.self) private var mm
    let prompt: Session?
    let now: Date

    var body: some View {
        if let prompt {
            // The session card above already holds the primary action.
            let hasStarted = mm.startDate(of: prompt) <= now
            MMEmptyState(artwork: .memory, title: hasStarted ? "Proof you showed up." : "Your first photo\nis on its way.",
                         message: hasStarted ? "Share a post-roll photo\nand your crew sees it here." : "Train together, then share the post-roll photo.")
        } else if let session = mm.plannedSessions.first(where: { $0.status(of: "me") == .going }) ?? mm.plannedSessions.first {
            MMEmptyState(artwork: .memory, title: "Your first photo\nis on its way.",
                         message: "Train together, then share the post-roll photo.",
                         actionTitle: session.status(of: "me") == .invited ? "View invitation" : "View your plan",
                         actionIcon: "calendar") {
                mm.go(.session(id: session.id))
            }
        } else {
            MMEmptyState(artwork: .memory, title: "Good memories\nstart on the mat.",
                         message: "Plan a training with your people.\nShare the photo after the rolls.",
                         actionTitle: "Plan a training session", actionIcon: "plus",
                         secondaryTitle: mm.friends.isEmpty ? "Add your mat people" : "Already trained? Log it",
                         secondaryIcon: mm.friends.isEmpty ? "qr-code" : "history",
                         secondaryAction: { mm.go(mm.friends.isEmpty ? .qr() : .create(past: true)) }) {
                mm.go(.create())
            }
        }
    }
}

struct PostCard: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let post: Post
    var highlight = false

    @State private var showMenu = false
    @State private var showStoryShare = false
    @State private var burst = false
    @State private var commentsExpanded = false
    @State private var commentPreviewVisible = true
    @State private var commentText = ""
    @State private var sendingComment = false

    var body: some View {
        let org = mm.person(post.organizer)
        let liked = post.likes.contains("me")
        let others = post.participants.filter { $0 != post.organizer }.map { mm.person($0) }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                PersonProfileButton(person: org) {
                    MMAvatar(name: org.name, photo: org.photo, size: 42, belt: org.belt, ring: MMColor.white)
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 2) {
                    PersonText([
                        .person(org, 15, .bold, color: MMColor.ink900),
                        .body(others.isEmpty ? " trained" : " trained with ", 14, color: MMColor.textSecondary),
                    ] + PersonText.names(others, size: 14, color: MMColor.textSecondary))
                    .lineSpacing(1)
                    Text("\(post.date)\(post.timeText.map { " · \($0)" } ?? "") · \(post.ago) · On \(post.participants.count) profiles").mmFont(.body, 13, .medium, lineHeight: 1).foregroundStyle(MMColor.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                MMIconButton("ellipsis", size: 36, label: "Post options") { showMenu = true }
                    .accessibilityIdentifier("post-options-\(post.id)")
            }
            .padding(.horizontal, 2)
            .padding(.top, 2)
            .padding(.bottom, 12)

            ZStack(alignment: .top) {
                // Give the empty gallery a real layout slot before files arrive.
                if post.expectedMediaCount > 0 && post.gallery.isEmpty {
                    MMColor.paper3
                        .frame(height: 300 + (post.expectedMediaCount > 1 ? 52 : 0))
                        .clipShape(RoundedRectangle(cornerRadius: MMRadius.md))
                }
                MMSessionGallery(sources: post.gallery, gym: post.gym,
                                 onPhotoTap: { mm.go(.post(id: post.id)) }, onPhotoDoubleTap: { doubleTap() })
                    .frame(minHeight: post.expectedMediaCount > 0 ? 300 + (post.expectedMediaCount > 1 ? 52 : 0) : 0, alignment: .top)
            }
                .overlay {
                    MMIcon("heart", size: 88, filled: true, color: .white)
                        .shadow(color: .black.opacity(0.2), radius: 8)
                        .scaleEffect(burst ? 1 : 0.2).opacity(burst ? 1 : 0).allowsHitTesting(false)
                }

            VStack(alignment: .leading, spacing: 6) {
                Text(post.title).mmFont(.display, 21, tracking: -0.025, lineHeight: 1.15).foregroundStyle(MMColor.ink900)
                if !post.caption.isEmpty {
                    PostCaption(text: post.caption, postID: post.id)
                }
                if !TrainingFocusTree.optionalOutline(post.focusItems).isEmpty {
                    TrainingFocusNames(items: post.focusItems)
                        .padding(.top, MMSpace.s5)
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 14)

            HStack(spacing: 2) {
                MMIconButton("heart", size: 40, active: liked, filledWhenActive: true, label: liked ? "Unlike" : "Like") {
                    withAnimation(MMMotion.bounce()) { mm.like(post.id) }
                }
                .scaleEffect(liked ? 1 : 0.98)
                .animation(MMMotion.bounce(), value: liked)
                Text("\(post.likes.count + post.extraLikes)").mmFont(.body, 14, .bold, lineHeight: 1).foregroundStyle(MMColor.textPrimary)
                    .contentTransition(.numericText())
                    .padding(.trailing, 10)
                MMIconButton("message-circle", size: 44, active: commentsExpanded, label: commentsExpanded ? "Hide comments" : "Show comments") {
                    toggleComments()
                }
                .accessibilityValue(commentsExpanded ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("comments-toggle-\(post.id)")
                Text("\(post.comments.count)").mmFont(.body, 14, .bold, lineHeight: 1).foregroundStyle(MMColor.textPrimary)
                    .padding(.trailing, MMSpace.s4)
                // Only people who trained can put the memory on their story.
                if post.participants.contains("me") {
                    MMIconButton("share-2", size: 44, label: "Share to your story") { showStoryShare = true }
                        .accessibilityIdentifier("story-share-\(post.id)")
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .padding(.leading, -4)

            ZStack(alignment: .topLeading) {
                commentPreview
                    .opacity(commentPreviewVisible ? 1 : 0)
                    .animation(nil, value: commentPreviewVisible)
                    .allowsHitTesting(!commentsExpanded && commentPreviewVisible)
                    .accessibilityHidden(commentsExpanded || !commentPreviewVisible)

                // Keep rows at their natural height and reveal them from the top.
                // Animating the viewport avoids reflowing/fading two comment layouts.
                inlineComments
                    .padding(.horizontal, 4)
                    .padding(.top, 12)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: commentsExpanded ? nil : 0, alignment: .top)
                    .clipped()
                    .allowsHitTesting(commentsExpanded)
                    .disabled(!commentsExpanded)
                    .accessibilityHidden(!commentsExpanded)
                    .accessibilityIdentifier("inline-comments-\(post.id)")
            }
        }
        .padding(12)
        .mmCardSurface(radius: 28)
        .overlay {
            RoundedRectangle(cornerRadius: 29.5, style: .continuous)
                .stroke(MMColor.coral300, lineWidth: 3)
                .padding(-1.5)
                .opacity(highlight ? 1 : 0)
        }
        .scaleEffect(highlight ? 1.01 : 1)
        .animation(MMMotion.bounce(MMMotion.slow), value: highlight)
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .modifier(PostOptionsModifier(postID: post.id, isPresented: $showMenu))
        .modifier(StoryShareModifier(post: post, isPresented: $showStoryShare))
    }

    @ViewBuilder
    private var commentPreview: some View {
        if let first = post.comments.first {
            let person = mm.person(first.who)
            let expandURL = URL(string: "matmonkeys-comment://expand")
            VStack(alignment: .leading, spacing: 4) {
                // One text flow lets continuation lines start at the row's leading edge.
                (mmRich([.body(first.who == "me" ? "You" : person.firstName, 14, .bold,
                               link: PersonProfileLink.url(for: person.id))])
                    + mmMonkeyText(person.monkey, size: 16)
                    + mmRich([.body(" \(first.text)", 14, link: expandURL)]))
                    .mmFont(.body, 14)
                    .frame(maxWidth: .infinity, minHeight: MMLayout.tapTarget, alignment: .leading)
                    .environment(\.openURL, OpenURLAction { url in
                        if let id = PersonProfileLink.personID(from: url) {
                            mm.openPerson(id)
                            return .handled
                        }
                        if url == expandURL {
                            toggleComments()
                            return .handled
                        }
                        return .systemAction
                    })
                    .accessibilityHint("Tap the name to view the profile or the comment to expand comments")
                if post.comments.count > 1 {
                    Button { toggleComments() } label: {
                        Text("View all \(post.comments.count) comments").mmFont(.body, 13, .medium, lineHeight: 1).foregroundStyle(MMColor.textTertiary)
                            .frame(minHeight: MMLayout.tapTarget)
                    }
                    .buttonStyle(.plain)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .padding(.bottom, 4)
        }
    }

    private var inlineComments: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(post.comments) { comment in
                CommentRow(comment: comment, postID: post.id)
            }
            if post.comments.isEmpty {
                Text("No comments yet. Be the first.")
                    .mmFont(.body, 14)
                    .foregroundStyle(MMColor.textTertiary)
            }
            CommentComposer(post: post, text: $commentText, sending: sendingComment, onSend: sendComment)
                .onAppear {
                    if commentText.isEmpty { commentText = mm.failedCommentDrafts[post.id] ?? "" }
                }
            Button("Hide comments") { toggleComments() }
                .mmFont(.body, 13, .medium, lineHeight: 1)
                .foregroundStyle(MMColor.textTertiary)
                .frame(minHeight: MMLayout.tapTarget)
                .buttonStyle(.plain)
        }
    }

    private func toggleComments() {
        commentPreviewVisible = false
        if commentsExpanded {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        withAnimation(reduceMotion ? nil : MMMotion.easeOut(MMMotion.base)) {
            commentsExpanded.toggle()
        } completion: {
            // Wait until the rows have retracted before restoring the compact preview.
            // Checking the current state also handles a second tap mid-animation.
            if !commentsExpanded { commentPreviewVisible = true }
        }
    }

    private func sendComment() {
        let trimmed = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !sendingComment else { return }
        guard let submission = mm.submitComment(post.id, trimmed) else { return }
        commentText = ""
        sendingComment = true
        Task { @MainActor in
            defer { sendingComment = false }
            if !(await submission.save.value), commentText.isEmpty {
                commentText = trimmed
            }
        }
    }

    private func doubleTap() {
        if !post.likes.contains("me") { mm.like(post.id) }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { burst = true }
        Task {
            try? await Task.sleep(for: .seconds(0.55))
            withAnimation(.easeOut(duration: 0.25)) { burst = false }
        }
    }
}

/// Measure both layouts at the card's actual width, including mention styling.
/// Keeping the measurements independent of expansion keeps the toggle visible.
private struct PostCaption: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String
    let postID: String
    private let previewLineLimit = 3
    @State private var expanded = false
    @State private var heights: [Int: CGFloat] = [:]

    private var isTruncated: Bool {
        guard let full = heights[0], let collapsed = heights[previewLineLimit] else { return false }
        return full > collapsed + 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            caption(lineLimit: expanded ? nil : previewLineLimit)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        measuredCaption(lineLimit: previewLineLimit)
                        measuredCaption(lineLimit: nil)
                    }
                    .hidden()
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                }

            if isTruncated {
                Button {
                    withAnimation(reduceMotion ? nil : MMMotion.easeOut()) {
                        expanded.toggle()
                    }
                } label: {
                    Text(expanded ? "See less" : "See more")
                        .mmFont(.body, 13, .semibold)
                        .foregroundStyle(MMColor.textSecondary)
                        .frame(minWidth: MMLayout.tapTarget, minHeight: MMLayout.tapTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("caption-toggle-\(postID)")
            }
        }
        .onPreferenceChange(PostCaptionHeightKey.self) { heights = $0 }
        .onChange(of: text) { _, _ in expanded = false }
    }

    private func caption(lineLimit: Int?) -> some View {
        MentionText(text: text)
            .mmFont(.body, 15, lineHeight: 1.45)
            .foregroundStyle(MMColor.ink800)
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func measuredCaption(lineLimit: Int?) -> some View {
        caption(lineLimit: lineLimit)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: PostCaptionHeightKey.self,
                                           value: [lineLimit ?? 0: geometry.size.height])
                }
            }
    }
}

private struct PostCaptionHeightKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]

    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

// MARK: - Post detail

struct PostDetailScreen: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: String
    var openMenu = false
    var focusComment = false

    @State private var text = ""
    @State private var showMenu = false
    @State private var checkedAccess = false
    @State private var sending = false
    @State private var postedCommentID: UUID?

    var body: some View {
        if let post = mm.post(id) {
            content(post)
                .task(id: id) { await refreshAccess() }
                .onAppear {
                    if openMenu { showMenu = true }
                }
        } else {
            MMScreen {
                MMHeader(title: "Memory", leading: { MMIconButton("chevron-left", label: "Back") { mm.back() } })
            } content: {
                Text(checkedAccess ? "This memory is no longer available." : "Loading memory…").mmFont(.body, 15).padding(24)
            }
            .task { if !checkedAccess { await refreshAccess() } }
        }
    }

    private func refreshAccess() async {
        if mm.isLive { _ = await mm.runtime?.perform("hydrate_post", ["post_id": id]) }
        checkedAccess = true
    }

    private func content(_ post: Post) -> some View {
        let isOrganizer = post.organizer == "me"
        let organizer = mm.person(post.organizer)
        return ScrollViewReader { proxy in
            MMScreen {
                MMHeader(title: post.title, leading: {
                    MMIconButton("chevron-left", label: "Back") { mm.back() }
                }, trailing: {
                    // Always available: anyone who can see a post can report it.
                    MMIconButton("ellipsis", label: "Options") { showMenu = true }
                })
            } content: {
                VStack(alignment: .leading, spacing: 0) {
                    MMSessionGallery(sources: post.gallery, height: 340, gym: post.gym)
                    VStack(alignment: .leading, spacing: 0) {
                        PersonText([
                            .body("\(post.date)\(post.timeText.map { " · \($0)" } ?? "") · organized by ", 13, .semibold, color: MMColor.textTertiary),
                            .body(isOrganizer ? "you" : organizer.name, 13, .semibold, color: MMColor.textTertiary,
                                  link: PersonProfileLink.url(for: post.organizer)),
                        ])
                        .mmFont(.body, 13, .semibold, lineHeight: 1.4)
                        MentionText(text: post.caption).mmFont(.body, 16, lineHeight: 1.5).foregroundStyle(MMColor.ink800)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                        if !TrainingFocusTree.optionalOutline(post.focusItems).isEmpty {
                            Text("What we worked on").mmFont(.display, 16).padding(.top, MMSpace.s8)
                            TrainingFocusNames(items: post.focusItems, wraps: true).padding(.top, MMSpace.s5)
                        }
                        if !post.photoContributions.isEmpty && (mm.photoCommentsAvailable || !mm.isLive) {
                            Text("Photos from the session").mmFont(.display, 18).padding(.top, MMLayout.sectionGap)
                            Text(post.audience.detail).mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                                .padding(.top, MMSpace.s3)
                        }
                        ForEach(post.photoContributions) { contribution in
                            VStack(alignment: .leading, spacing: MMSpace.s4) {
                                PersonProfileButton(person: mm.person(contribution.author)) {
                                    Text(mm.person(contribution.author).name).mmFont(.body, 15, .bold)
                                }
                                if mm.photoCommentsAvailable || !mm.isLive {
                                    SessionPhotoComments(photo: contribution, host: post.organizer)
                                } else if !contribution.comment.isEmpty {
                                    Text(contribution.comment).mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                MMPhotoTile(photo: contribution.source, height: 240, radius: MMRadius.md)
                            }
                            .padding(.top, MMLayout.sectionGap)
                        }
                        Text("On the mat").mmFont(.display, 16).padding(.top, 18)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(post.participants, id: \.self) { pid in
                                    let p = mm.person(pid)
                                    PersonProfileButton(person: p) {
                                        VStack(spacing: 6) {
                                            MMAvatar(name: p.name, photo: p.photo, size: 52, belt: p.belt)
                                            Text(pid == "me" ? "You" : p.firstName).mmFont(.body, 12, .semibold, lineHeight: 1).foregroundStyle(MMColor.textPrimary)
                                            if pid == post.organizer {
                                                MMBadge("Host", variant: .soft, height: 18, fontSize: 10, paddingX: 6)
                                            }
                                        }
                                        .frame(width: 60)
                                    }
                                }
                            }
                            .padding(.top, 12)
                            .padding(.bottom, 4)
                        }
                        HStack(spacing: 4) {
                            MMIconButton("heart", active: post.likes.contains("me"), filledWhenActive: true, label: "Like") { mm.like(post.id) }
                            if post.likes.isEmpty && post.extraLikes == 0 {
                                Text("Be the first to like this").mmFont(.body, 14).foregroundStyle(MMColor.textSecondary)
                            } else {
                            PersonText([
                                .body("Liked by ", 14, .semibold, color: MMColor.textSecondary),
                            ] + PersonText.names(post.likes.map { mm.person($0) }, size: 14, weight: .bold, color: MMColor.ink900) + [
                                .body(post.extraLikes > 0 ? " and \(post.extraLikes) others" : "", 14, .semibold, color: MMColor.textSecondary),
                            ])
                            }
                        }
                        .padding(.top, 14)
                        .padding(.leading, -6)
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(post.comments) { c in
                                CommentRow(comment: c, postID: post.id)
                                    .id(c.id)
                            }
                            if mm.isLive && !post.comments.isEmpty {
                                MMButton("Load older comments", variant: .ghost, size: .sm) {
                                    Task { _ = await mm.runtime?.perform("load_more_comments", ["post_id": post.id]) }
                                }
                            }
                            if post.comments.isEmpty {
                                Text("No comments yet. Be the first.").mmFont(.body, 14).foregroundStyle(MMColor.textTertiary)
                            }
                        }
                        .padding(.top, 8)
                        .padding(.bottom, 16)
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 16)
                }
                .padding(.horizontal, 12)
            } footer: {
                CommentComposer(post: post, text: $text, autoFocus: focusComment, sending: sending) { send(post) }
                    .onAppear {
                        if text.isEmpty { text = mm.failedCommentDrafts[post.id] ?? "" }
                    }
            }
            .modifier(PostOptionsModifier(postID: post.id, isPresented: $showMenu))
            .onChange(of: postedCommentID) { _, commentID in
                guard let commentID else { return }
                withAnimation(reduceMotion ? nil : MMMotion.easeOut()) {
                    proxy.scrollTo(commentID, anchor: .bottom)
                }
            }
        }
    }

    private func send(_ post: Post) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !sending else { return }
        guard let submission = mm.submitComment(post.id, trimmed) else { return }
        text = ""
        postedCommentID = submission.id
        sending = true
        Task { @MainActor in
            defer { sending = false }
            if !(await submission.save.value), text.isEmpty {
                text = trimmed
            }
        }
    }
}

/// Shared by feed cards and post details so options never require a navigation push.
private struct PostOptionsModifier: ViewModifier {
    @Environment(AppModel.self) private var mm
    let postID: String
    @Binding var isPresented: Bool

    private enum Panel { case options, edit, delete, report }
    @State private var panel: Panel = .options
    @State private var caption = ""
    @State private var saving = false

    func body(content: Content) -> some View {
        content.mmSheet(isPresented: $isPresented,
                        title: title,
                        description: description) {
            if let post = mm.post(postID) {
                VStack(spacing: 8) {
                    if panel == .report {
                        ReportReasonList { reason in
                            isPresented = false
                            Task { await mm.report(postID: postID, reason: reason) }
                        }
                    } else if post.organizer == "me" {
                        switch panel {
                        case .options:
                            if let sessionID = post.sessionID, mm.photoCommentsAvailable || !mm.isLive {
                                SessionPostAudienceControl(sessionID: sessionID, audience: post.audience, isHost: true)
                            }
                            MMButton("Edit caption", variant: .secondary, iconLeft: "pencil", fullWidth: true) {
                                caption = post.caption
                                panel = .edit
                            }
                            MMButton("Delete post", variant: .danger, iconLeft: "trash-2", fullWidth: true) {
                                panel = .delete
                            }
                        case .edit:
                            MMTextField(placeholder: "Caption · @tag a partner", text: $caption, multiline: true, rows: 8)
                                .disabled(saving)
                            MentionSuggestions(text: $caption, people: mm.mentionCandidates(for: post))
                                .disabled(saving)
                            MMButton("Save", fullWidth: true) { saveCaption() }
                                .disabled(saving)
                            MMButton("Cancel", variant: .ghost, fullWidth: true) { isPresented = false }
                                .disabled(saving)
                        case .delete:
                            MMButton("Keep it", variant: .secondary, fullWidth: true) { isPresented = false }
                            MMButton("Delete", variant: .danger, fullWidth: true) {
                                isPresented = false
                                mm.deletePost(postID)
                            }
                        case .report:
                            EmptyView()
                        }
                    } else if post.participants.contains("me") {
                        MMButton("Remove me from this post", variant: .danger, iconLeft: "user-minus", fullWidth: true) {
                            isPresented = false
                            mm.removeMe(from: postID)
                        }
                        reportButton
                    } else {
                        Text("You weren't in this session.").mmFont(.body, 14).foregroundStyle(MMColor.textTertiary)
                        reportButton
                    }
                }
            }
        }
        .onChange(of: isPresented) { _, presented in
            if presented { panel = .options }
        }
    }

    private var reportButton: some View {
        MMButton("Report post", variant: .ghost, iconLeft: "triangle-alert", fullWidth: true) { panel = .report }
    }

    private var title: String {
        switch panel {
        case .options: mm.post(postID)?.organizer == "me" ? "Your post" : "Post options"
        case .edit: "Edit caption"
        case .delete: "Delete this post?"
        case .report: "Report this post?"
        }
    }

    private var description: String? {
        guard let post = mm.post(postID) else { return nil }
        switch panel {
        case .options:
            return post.organizer == "me"
                ? "Only you, the organizer, can edit or delete this post."
                : "\(mm.person(post.organizer).name) organized this session."
        case .edit:
            return nil
        case .delete:
            return "It disappears from all \(post.participants.count) profiles and your friends' feeds."
        case .report:
            return ReportReasonList.note
        }
    }

    private func saveCaption() {
        guard !saving else { return }
        if let runtime = mm.runtime {
            saving = true
            Task {
                let saved = await runtime.perform("edit_post", ["post_id": postID, "caption": caption])
                saving = false
                if saved {
                    isPresented = false
                    mm.showToast("Caption updated", .success)
                }
            }
        } else {
            mm.editCaption(postID, caption)
            isPresented = false
        }
    }
}

/// Reasons for a report, one tap each. Shared by post options and comments.
private struct ReportReasonList: View {
    static let note = "Only the Mat Monkey team sees reports. They won't know it was you."
    let pick: (String) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ForEach(AppModel.reportReasons, id: \.self) { reason in
                MMButton(reason, variant: .secondary, fullWidth: true) { pick(reason) }
            }
        }
    }
}

/// Compact shared composer for feed comments and post detail.
private struct CommentComposer: View {
    @Environment(AppModel.self) private var mm
    let post: Post
    @Binding var text: String
    var autoFocus = false
    var sending = false
    var onSend: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s4) {
            MentionSuggestions(text: $text, people: mm.mentionCandidates(for: post))
            HStack(spacing: MMSpace.s4) {
                MMAvatar(name: mm.me.name, photo: mm.me.photo, size: 34)
                MMTextField(placeholder: "Say something nice…", text: $text,
                            multiline: true, rows: 4, growsWithContent: true,
                            autoFocus: autoFocus, onSubmit: onSend)
                    .submitLabel(.send)
                    .accessibilityLabel("Add a comment")
                    .accessibilityHint("Use @ to tag a partner.")
                MMIconButton("send", variant: .accent, label: "Send comment", action: onSend)
                    .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CommentRow: View {
    @Environment(AppModel.self) private var mm
    let comment: Comment
    var postID: String?
    @State private var shown = false
    @State private var reporting = false
    @State private var confirmingDelete = false

    /// Live comments need their cloud ID before they can be reported or deleted.
    private var actionable: Bool { !comment.sending && postID != nil && (!mm.isLive || comment.cloudID != nil) }

    /// Someone else's comment that can be reported.
    private var reportable: Bool { actionable && comment.who != "me" }

    /// Your own comment, or any comment on a post you organized.
    private var deletable: Bool {
        guard actionable, let postID else { return false }
        return mm.canDelete(comment, on: postID)
    }

    private func authorLine(for person: Person) -> [MMRun] {
        var name = MMRun.person(person, 13, .bold)
        name.monkeySize = 16
        var runs = [name]
        if comment.sending {
            runs.append(.body(" · Sending…", 12, color: MMColor.textTertiary))
        } else if let createdAt = comment.createdAt {
            let time = createdAt.formatted(.relative(presentation: .numeric, unitsStyle: .narrow))
            runs.append(.body(" · \(time)", 12, color: MMColor.textTertiary))
        }
        return runs
    }

    var body: some View {
        let p = mm.person(comment.who)
        HStack(alignment: .top, spacing: MMSpace.s4) {
            PersonProfileButton(person: p) {
                MMAvatar(name: p.name, photo: p.photo, size: 34)
                    .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
            }
            // Inline profile links keep the author at text height. The avatar
            // retains a separate 44pt target without stretching the header.
            VStack(alignment: .leading, spacing: MMSpace.s1) {
                PersonText(authorLine(for: p))
                    .mmFont(.body, 13, .bold, lineHeight: 1.3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityValue(comment.createdAt?.formatted(date: .abbreviated, time: .shortened) ?? "")
                MentionText(text: comment.text).mmFont(.body, 15, lineHeight: 1.4).foregroundStyle(MMColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, MMSpace.s2)
            if reportable || deletable {
                Menu {
                    if deletable {
                        Button(role: .destructive) { confirmingDelete = true } label: { Label("Delete comment", image: "trash-2") }
                    }
                    if reportable {
                        Button(role: .destructive) { reporting = true } label: { Label("Report comment", image: "triangle-alert") }
                    }
                } label: {
                    MMIcon("ellipsis", size: 18, color: MMColor.ink500)
                        .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Comment options")
            }
        }
        .opacity(comment.fresh && !shown ? 0 : 1)
        .offset(y: comment.fresh && !shown ? 10 : 0)
        .onAppear {
            withAnimation(MMMotion.easeOut(0.35)) { shown = true }
        }
        .contextMenu {
            if deletable { Button("Delete comment", role: .destructive) { confirmingDelete = true } }
            if reportable { Button("Report comment", role: .destructive) { reporting = true } }
        }
        .accessibilityActions {
            if deletable { Button("Delete comment") { confirmingDelete = true } }
            if reportable { Button("Report comment") { reporting = true } }
        }
        .mmSheet(isPresented: $confirmingDelete, title: "Delete this comment?",
                 description: comment.who == "me" ? "It's gone for everyone on this post." : "It's your post, so you can clear it. \(mm.person(comment.who).name) won't be told.") {
            VStack(spacing: 8) {
                MMButton("Keep it", variant: .secondary, fullWidth: true) { confirmingDelete = false }
                MMButton("Delete", variant: .danger, iconLeft: "trash-2", fullWidth: true) {
                    confirmingDelete = false
                    guard let postID else { return }
                    withAnimation(MMMotion.easeOut(MMMotion.base)) { mm.deleteComment(comment, on: postID) }
                }
            }
        }
        .mmSheet(isPresented: $reporting, title: "Report this comment?", description: ReportReasonList.note) {
            ReportReasonList { reason in
                reporting = false
                guard let postID else { return }
                Task { await mm.report(postID: postID, commentID: comment.cloudID, reason: reason) }
            }
        }
    }
}

/// Inline suggestions keep the composer in place and use the existing partner
/// avatars, typography and tap-target tokens.
struct MentionSuggestions: View {
    @Binding var text: String
    var people: [Person]

    var body: some View {
        if let query = UsernameMention.query(in: text) {
            let matches = people.filter {
                query.isEmpty || $0.username.lowercased().hasPrefix(query) || $0.name.lowercased().contains(query)
            }
            VStack(alignment: .leading, spacing: 4) {
                if matches.isEmpty {
                    Text("No matching partners. Check their username.")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                }
                ForEach(Array(matches.prefix(5))) { person in
                    Button {
                        text = UsernameMention.inserting(person.username, in: text)
                    } label: {
                        HStack(spacing: 8) {
                            MMAvatar(name: person.name, photo: person.photo, size: 28)
                            Text(person.name).mmFont(.body, 13, .semibold).foregroundStyle(MMColor.textPrimary)
                                .mmMonkey(person.monkey, size: 16)
                            Text("@" + person.username).mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: MMLayout.tapTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mention \(person.name), @\(person.username)")
                }
            }
            .accessibilityElement(children: .contain)
        }
    }
}

/// Highlight known handles without interpreting arbitrary user text as Markdown.
struct MentionText: View {
    @Environment(AppModel.self) private var mm
    let text: String

    private var styled: AttributedString {
        var result = AttributedString(text)
        let people = Array(mm.people.values) + [mm.me]
        for match in UsernameMention.ranges(in: text) {
            guard let range = Range(match, in: text),
                  let person = people.first(where: { $0.username.lowercased() == text[range].dropFirst().lowercased() }),
                  let attributedRange = Range(range, in: result) else { continue }
            result[attributedRange].foregroundColor = MMColor.textAccent
            result[attributedRange].link = URL(string: "matmonkeys-mention://profile/" + person.id)
        }
        return result
    }

    var body: some View {
        Text(styled)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "matmonkeys-mention", let id = url.pathComponents.last else { return .systemAction }
                mm.openPerson(id)
                return .handled
            })
    }
}

// MARK: - Private training calendar
/// The quick log a tap just made on Activity, offered for an optional private habit check-in.
private struct QuickLogFollowUp: Equatable {
    var logID: String
    var date: Date
}

/// Activity's week strip and the older-week history card. A tap on any past or current
/// day logs it straight away; planned days keep their calendar badge as a reminder only.
struct TrainingWeekCard: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let anchor: Date
    var isActivity = false
    @State private var selected: Date?
    @State private var removing: QuickLog?
    @State private var trainingSaveFailed = false
    @State private var followUp: QuickLogFollowUp?
    @State private var loggedTaps = 0
    @State private var weekOffset = 0
    @State private var pagingBackward = false
    private var shownAnchor: Date {
        TrainingCalendar.calendar.date(byAdding: .weekOfYear, value: weekOffset, to: anchor) ?? anchor
    }
    private var days: [Date] { TrainingCalendar.week(shownAnchor) }
    private var browsingHistory: Bool { isActivity && weekOffset < 0 }
    private var weekTitle: String {
        switch weekOffset {
        case 0: return "This week"
        case -1: return "Last week"
        default: return "Earlier week"
        }
    }
    /// Compact range for older weeks ("Nov 2 – 8", "Oct 26 – Nov 1"); the year only appears outside this year.
    private var weekRange: String {
        let calendar = TrainingCalendar.calendar
        let start = days[0], end = days[6]
        let showYear = calendar.component(.year, from: start) != calendar.component(.year, from: end)
            || calendar.component(.year, from: end) != calendar.component(.year, from: Date())
        let sameMonth = calendar.component(.month, from: start) == calendar.component(.month, from: end) && !showYear
        let startText = start.formatted(showYear ? .dateTime.month(.abbreviated).day().year() : .dateTime.month(.abbreviated).day())
        let endText = sameMonth
            ? end.formatted(.dateTime.day())
            : end.formatted(showYear ? .dateTime.month(.abbreviated).day().year() : .dateTime.month(.abbreviated).day())
        return "\(startText) – \(endText)"
    }

    private func pageWeek(by step: Int) {
        guard weekOffset + step <= 0 else { return }
        pagingBackward = step < 0
        withAnimation(reduceMotion ? nil : MMMotion.easeOut()) {
            weekOffset += step
            followUp = nil
        }
    }

    private func weekButton(_ icon: String, label: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MMIcon(icon, size: 18, color: enabled ? MMColor.paper : MMColor.ink400)
                .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The 44pt hit area bleeds into the card padding so the title row keeps its original height.
        .padding(.vertical, -10)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
    var body: some View {
        let planDays = mm.rhythmPlanDays()
        VStack(alignment: .leading, spacing: 12) {
            header(planDays: planDays)
            if isActivity {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                    ForEach(days, id: \.self) { day in activityTile(day) }
                }
                .id(weekOffset)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .offset(x: pagingBackward ? -32 : 32).combined(with: .opacity),
                    removal: .offset(x: pagingBackward ? 32 : -32).combined(with: .opacity)))
                .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                    pageWeek(by: value.translation.width > 0 ? -1 : 1)
                })
                if days.contains(where: { !mm.openPlans($0).isEmpty }) {
                    HStack(spacing: MMSpace.s2) {
                        MMIcon("calendar", size: 12, color: MMColor.ink300)
                        Text("=")
                        Text("You have a planned session")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .mmFont(.body, 12)
                    .foregroundStyle(MMColor.ink300)
                    .padding(.horizontal, MMSpace.s2)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("The calendar icon means you have a planned session")
                }
                if let followUp, mm.quickLogHabitsAvailable, let log = mm.quickLogs.first(where: { $0.id == followUp.logID }) {
                    QuickLogFollowUpRow(log: log, date: followUp.date) {
                        withAnimation(reduceMotion ? nil : MMMotion.easeOut()) { self.followUp = nil }
                    }
                    .id(followUp.logID)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            } else {
                HStack(spacing: 4) { ForEach(days, id: \.self) { day in historyTile(day, planDays: planDays) } }
                HStack(spacing: MMSpace.s2) {
                    MMIcon("calendar", size: 12, color: MMColor.textTertiary)
                    Text("Planned session").mmFont(.body, 12).foregroundStyle(MMColor.textTertiary)
                }
            }
        }
        .padding(EdgeInsets(top: isActivity ? 16 : 12, leading: isActivity ? 14 : 12, bottom: 12, trailing: isActivity ? 14 : 12))
        .mmCardSurface(radius: isActivity ? 24 : MMRadius.lg, fill: isActivity ? MMColor.ink900 : MMColor.surfaceCard, shadow: !isActivity)
        .animation(reduceMotion ? nil : .timingCurve(0.34, 1.56, 0.64, 1, duration: MMMotion.slow), value: days.map { mm.entryCount($0) })
        .animation(reduceMotion ? nil : MMMotion.easeOut(), value: followUp)
        .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let date = selected { daySheet(date) }
        }
        .overlay(alignment: .top) {
            // A system sheet covers the shell toast; older-week logging needs its own presentation.
            if !isActivity, let toast = mm.toast, mm.canUndoTrainingToast(toast.id) {
                MMToast(message: toast.message, actionLabel: "Undo") {
                    mm.undoTrainingToastNow(toast.id)
                }.offset(y: -12)
            }
        }
        .onChange(of: selected) { _, _ in trainingSaveFailed = false }
        // Felt at the same moment the day fills, and again if a save fails and the log comes back off.
        .sensoryFeedback(.impact(weight: .light), trigger: loggedTaps)
        .sensoryFeedback(trigger: mm.toast?.id) { _, _ in
            isActivity && mm.toast?.inline == true && mm.toast?.variant == .danger ? SensoryFeedback.error : nil
        }
        .onAppear { openWidgetQuickLog() }
        .onChange(of: mm.widgetQuickLogRequest) { _, _ in openWidgetQuickLog() }
    }

    /// The widget's Log training button takes the same path as tapping today here.
    private func openWidgetQuickLog() {
        guard isActivity, mm.widgetQuickLogRequest != nil else { return }
        mm.widgetQuickLogRequest = nil
        weekOffset = 0
        followUp = nil
        let today = Date()
        guard days.contains(where: { TrainingCalendar.calendar.isDate($0, inSameDayAs: today) }) else { return }
        Task { @MainActor in
            // Let the tab switch settle before logging and showing the follow-up.
            try? await Task.sleep(nanoseconds: 350_000_000)
            if selected == nil { log(today) }
        }
    }

    @ViewBuilder
    private func header(planDays: Set<Date>) -> some View {
        if isActivity {
            let toast = mm.toast.flatMap { $0.inline ? $0 : nil }
            // The count confirms a successful log; keep removal and failure feedback visible.
            let confirmation = toast.flatMap { $0.message == "Training logged" ? nil : $0 }
            VStack(alignment: .leading, spacing: MMSpace.s2) {
                // Original single title row: Undo, or Today on older weeks, sits beside the chevrons.
                HStack(spacing: MMSpace.s2) {
                    Text(weekTitle)
                        .mmFont(.display, 18)
                        .foregroundStyle(MMColor.paper)
                    Spacer(minLength: MMSpace.s2)
                    // Undo wins the slot while it is available; otherwise older weeks offer Today.
                    if browsingHistory && !mm.canUndoActivityTraining {
                        todayButton
                    } else {
                        // Keep space reserved so Undo never moves the date grid.
                        inlineUndo
                    }
                    HStack(spacing: 0) {
                        weekButton("chevron-left", label: "Previous week") { pageWeek(by: -1) }
                        weekButton("chevron-right", label: "Next week", enabled: browsingHistory) { pageWeek(by: 1) }
                    }
                }
                ZStack(alignment: .leading) {
                    instruction
                        .mmFont(.body, 13)
                        .foregroundStyle(MMColor.ink200)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(confirmation == nil ? 1 : 0)
                        .accessibilityHidden(confirmation != nil)
                    if let confirmation {
                        inlineConfirmation(confirmation)
                            .transition(.opacity)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, MMSpace.s2)
            .animation(reduceMotion ? nil : MMMotion.easeOut(), value: mm.toast?.id)
        } else {
            headerContent(planDays: planDays)
        }
    }

    /// Older weeks carry their date range in the instruction line instead of a separate row.
    private var instruction: Text {
        guard browsingHistory else { return Text("Tap a day you trained. It counts right away.") }
        return Text(weekRange).fontWeight(.semibold).foregroundColor(MMColor.paper)
            + Text(" · Tap a day you trained.")
    }

    private var todayButton: some View {
        Button { pageWeek(by: -weekOffset) } label: {
            Text("Today")
                .mmFont(.display, 13, .bold, lineHeight: 1)
                .foregroundStyle(MMColor.paper)
                .padding(.horizontal, MMSpace.s5)
                .frame(height: 28)
                .background(MMColor.paper.opacity(0.14), in: Capsule())
                .frame(minHeight: MMLayout.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle())
        .padding(.vertical, -8)
        .accessibilityLabel("Return to this week")
        .accessibilityValue(weekRange)
    }

    private var inlineUndo: some View {
        Button {
            mm.undoActivityTrainingNow()
        } label: {
            HStack(spacing: MMSpace.s2) {
                Image(systemName: "arrow.uturn.backward")
                    .accessibilityHidden(true)
                Text("Undo")
            }
            .mmFont(.display, 13, .bold, lineHeight: 1)
            .foregroundStyle(MMColor.paper)
            .padding(.horizontal, MMSpace.s5)
            .frame(height: 28)
            .background(MMColor.paper.opacity(0.14), in: Capsule())
            .frame(minHeight: MMLayout.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle())
        .padding(.vertical, -8)
        .opacity(mm.canUndoActivityTraining ? 1 : 0)
        .disabled(!mm.canUndoActivityTraining)
        .accessibilityHidden(!mm.canUndoActivityTraining)
        .accessibilityLabel("Undo training log")
        .accessibilityHint("Removes the most recently added training session")
    }

    private func inlineConfirmation(_ toast: MMToastData) -> some View {
        let failed = toast.variant == .danger
        return HStack(spacing: MMSpace.s3) {
            MMIcon(failed ? "circle-alert" : "circle-check", size: 15, color: MMColor.coral300)
            Text(toast.message)
                .mmFont(.body, 13, .semibold)
                .foregroundStyle(MMColor.paper)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
    }

    private func headerContent(planDays: Set<Date>) -> some View {
        let trained = mm.trainedDays(days, planDays: planDays)
        return VStack(alignment: .leading, spacing: MMSpace.s2) {
            HStack(spacing: MMSpace.s4) {
                Text(days[0].formatted(.dateTime.month(.abbreviated).day()))
                    .mmFont(.display, 16)
                    .foregroundStyle(MMColor.textPrimary)
                Spacer(minLength: MMSpace.s2)
                Text("\(trained) \(trained == 1 ? "day" : "days") this week")
                    .mmFont(.body, 12, .semibold)
                    .foregroundStyle(MMColor.textPrimary)
                    .padding(.horizontal, MMSpace.s5)
                    .padding(.vertical, MMSpace.s3)
                    .background(MMColor.paper2, in: Capsule()).contentTransition(.numericText())
                    .modifier(TrainingPop(trigger: trained))
            }
            Text("Tap a day to quickly log your training.")
                .mmFont(.body, 13)
                .foregroundStyle(MMColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Older weeks match the rhythm heatmap: quick logs, confirmed sessions and started plans fill a day.
    private func historyTile(_ date: Date, planDays: Set<Date>) -> some View {
        let count = mm.entryCount(date), planTitles = mm.openPlans(date).map(\.title)
        let planned = !planTitles.isEmpty
        let trained = mm.isTrainedDay(date, planDays: planDays)
        let today = TrainingCalendar.calendar.isDateInToday(date)
        let future = TrainingCalendar.calendar.startOfDay(for: date) > TrainingCalendar.calendar.startOfDay(for: Date())
        return Button { historyTap(date) } label: {
            VStack(spacing: MMSpace.s2) {
                Text(date.formatted(.dateTime.weekday(.narrow)))
                    .mmFont(.body, 11, .semibold)
                    .fixedSize(horizontal: false, vertical: true)
                Text(date.formatted(.dateTime.day()))
                    .mmFont(.display, 16)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if count > 1 { Text("×\(count)").mmFont(.body, 10, .bold).padding(.horizontal, 4).background(.white, in: Capsule()).foregroundStyle(MMColor.accent) }
                    else if trained { MMIcon("check", size: 12, color: .white) }
                    else if planned { MMIcon("calendar", size: 12, color: MMColor.textTertiary) }
                    else { Circle().fill(today ? MMColor.accent : .clear).frame(width: 4, height: 4) }
                }.frame(minHeight: 14)
            }
                .padding(.vertical, MMSpace.s4)
                .frame(maxWidth: .infinity, minHeight: MMSpace.s11 + MMSpace.s6)
                .foregroundStyle(trained ? .white : future ? MMColor.textDisabled : MMColor.textPrimary)
                .background(trained ? MMColor.accent : future ? .clear : MMColor.paper2, in: RoundedRectangle(cornerRadius: MMRadius.md))
                .overlay {
                    RoundedRectangle(cornerRadius: MMRadius.md).strokeBorder(today && !trained ? MMColor.accent : future ? MMColor.borderDefault : .clear,
                        style: StrokeStyle(lineWidth: today ? 2 : 1, dash: future && planned ? [3, 3] : []))
                }.modifier(TrainingPop(trigger: count))
        }.buttonStyle(.plain).disabled(future || mm.busy)
        .accessibilityLabel("\(date.formatted(.dateTime.weekday(.wide).month(.wide).day())), \(trained ? "trained, \(count) entries" : "no entry")\(planned ? ", " + planTitles.joined(separator: ", ") + " planned" : ""), \(future ? "future day" : "tap to log training")")
    }

    private func activityTile(_ date: Date) -> some View {
        let today = TrainingCalendar.calendar.isDateInToday(date)
        let future = TrainingCalendar.calendar.startOfDay(for: date) > TrainingCalendar.calendar.startOfDay(for: Date())
        let planned = !mm.openPlans(date).isEmpty
        // Count the same confirmed entries as Stats; open plans remain reminders only.
        let count = mm.entryCount(date)
        let removable = mm.canRemoveQuickLog(on: date)
        let weekday = Text(date.formatted(.dateTime.weekday(.narrow)))
            .mmFont(.body, 11, .semibold, lineHeight: 1)
            .foregroundStyle(today ? MMColor.coral300 : future ? MMColor.ink400 : MMColor.ink300)
        return ZStack {
            Button { log(date) } label: {
                VStack(spacing: 7) {
                    weekday
                    activityDayMarker(date, logged: count > 0, today: today, future: future, planned: planned)
                }
                .frame(maxWidth: .infinity, minHeight: 66)
                .contentShape(Rectangle())
            }
            .buttonStyle(DayPressStyle())
            .accessibilityLabel("\(date.formatted(.dateTime.weekday(.wide).month(.wide).day())), \(count) training \(count == 1 ? "session" : "sessions")\(planned ? ", planned session" : "")")
            .accessibilityHint(future ? "Future day" : "Logs training now")
            .accessibilityActions {
                if removable {
                    Button("Remove one quick log") { Task { await mm.removeLatestQuickLog(on: date, inline: true) } }
                }
            }
            // Sibling controls keep badge taps from also triggering the date button.
            // The hidden weekday keeps their circle aligned at larger text sizes.
            VStack(spacing: 7) {
                weekday.hidden().accessibilityHidden(true).allowsHitTesting(false)
                Color.clear.frame(width: 40, height: 40).allowsHitTesting(false)
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Button { Task { await mm.removeLatestQuickLog(on: date, inline: true) } } label: {
                                TrainingCountBadge(count: count)
                                    .frame(width: 44, height: 44).contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!removable)
                            .accessibilityLabel(removable
                                ? "Remove one quick log from \(date.formatted(.dateTime.month(.wide).day()))"
                                : "Training on \(date.formatted(.dateTime.month(.wide).day()))")
                            .accessibilityValue("\(count) training \(count == 1 ? "session" : "sessions")")
                            .offset(x: 16, y: -16)
                        }
                    }
                    .overlay(alignment: count > 0 ? .bottomTrailing : .topTrailing) {
                        if planned {
                            // A reminder only: taps fall through to the day, which logs like any other.
                            MMIcon("calendar", size: 11, color: MMColor.paper)
                                .frame(width: 18, height: 18)
                                .background(MMColor.ink700, in: Circle())
                                .background { Circle().fill(MMColor.ink900).padding(-2) }
                                .offset(x: 6, y: count > 0 ? 6 : -6)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .frame(maxWidth: .infinity, minHeight: 66)
        }
        .disabled(mm.busy || mm.trainingTap(date, isActivity: true) == .disabled)
        .modifier(TrainingPop(trigger: count))
    }

    private func activityDayMarker(_ date: Date, logged: Bool, today: Bool, future: Bool, planned: Bool) -> some View {
        let number = Text(date.formatted(.dateTime.day()))
        return ZStack {
            Circle().fill(logged ? MMColor.sun100 : future ? .clear : MMColor.paper.opacity(0.10))
            if logged {
                TrainingMonkeyStamp(monkey: mm.me.monkey, day: TrainingCalendar.calendar.component(.day, from: date))
            } else {
                number
                    .mmFont(.display, 16, lineHeight: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(future ? MMColor.ink400 : MMColor.paper)
            }
        }
        .frame(width: 40, height: 40)
        .overlay {
            Circle().strokeBorder(today ? MMColor.coral500 : future ? MMColor.paper.opacity(planned ? 0.50 : 0.14) : .clear,
                                  style: StrokeStyle(lineWidth: today ? 2 : 1.5, dash: future && planned ? [3, 3] : []))
        }
        .overlay(alignment: .bottomLeading) {
            if logged {
                // The count and planned-session badges use the two trailing corners.
                number
                    .mmFont(.body, 10, .bold, lineHeight: 1)
                    .foregroundStyle(MMColor.paper)
                    .padding(.horizontal, 2)
                    .background(MMColor.ink900, in: Capsule())
                    .offset(y: 2)
            }
        }
    }

    /// The log, its Undo and the follow-up land in the same frame as the tap; the save runs behind them.
    private func log(_ date: Date) {
        guard let log = mm.logTrainingNow(date) else { return }
        loggedTaps += 1
        withAnimation(reduceMotion ? nil : MMMotion.easeOut()) {
            followUp = QuickLogFollowUp(logID: log.id, date: date)
        }
    }

    private func historyTap(_ date: Date) {
        switch mm.trainingTap(date) {
        case .disabled: break
        case .entries: selected = date
        case .quickLog: Task { await mm.addQuickLog(date) }
        }
    }

    private func daySheet(_ date: Date) -> some View {
        ScrollView {
            MMDialogBody(title: date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()),
                         onClose: { selected = nil }) {
                dayEntries(date)
            } actions: { EmptyView() }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(MMColor.surfaceCard)
        .presentationBackground(MMColor.surfaceCard)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .confirmationDialog("Remove this quick log?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            if let log = removing {
                Button("Remove quick log", role: .destructive) {
                    Task {
                        if await mm.deleteQuickLog(log.id) { removing = nil }
                        else { trainingSaveFailed = true }
                    }
                }
            }
            Button("Keep it", role: .cancel) { removing = nil }
        }
    }

    private func dayEntries(_ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(mm.dayLogs(date)) { log in
                HStack {
                    VStack(alignment: .leading, spacing: MMSpace.s2) {
                        Text("Quick log · Logged \(clock(log.loggedAt))").mmFont(.body, 15)
                        if let hits = mm.quickLogHitsByID[log.id], !hits.isEmpty {
                            Text(hits.map { "\($0.name) ×\($0.count)" }.joined(separator: " · "))
                                .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(); MMIconButton("trash-2", label: "Remove quick log") { removing = log }
                }
            }
            ForEach(mm.daySessions(date)) { session in
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).mmFont(.display, 18)
                    Text("With \(names(session)) · \(mm.sharedSessionIDs.contains(session.id) ? "shared" : "not shared yet")")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                }
            }
            if trainingSaveFailed {
                Text("Couldn't save. Nothing changed. Try again.")
                    .mmFont(.body, 13).foregroundStyle(MMColor.danger500)
            }
            if mm.dayLogs(date).isEmpty && mm.daySessions(date).isEmpty {
                Text("No training recorded for this day.")
                    .mmFont(.body, 14).foregroundStyle(MMColor.textTertiary)
            }
            MMButton(mm.dayLogs(date).isEmpty && mm.daySessions(date).isEmpty ? "Add training" : "Log another session", variant: .secondary, fullWidth: true) {
                trainingSaveFailed = false
                Task { if !(await mm.addQuickLog(date)) { trainingSaveFailed = true } }
            }
            .disabled(mm.busy)
        }
    }
    private func clock(_ date: Date) -> String { date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()) }
    private func names(_ s: Session) -> String { s.going.filter { $0 != "me" }.map { mm.person($0).firstName }.joined(separator: " and ") }
}

struct TrainingCountBadge: View {
    let count: Int

    var body: some View {
        Text("×\(count)")
            .mmFont(.body, 9, .bold, lineHeight: 1)
            .foregroundStyle(MMColor.ink900)
            .lineLimit(1).minimumScaleFactor(0.5)
            .contentTransition(.numericText())
            .frame(width: 18, height: 18)
            .background(MMColor.paper, in: Circle())
            .background { Circle().fill(MMColor.ink900).padding(-2) }
    }
}

/// Touch-down feedback for a day: it dips as soon as a finger lands, before any data changes.
private struct DayPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(MMMotion.easeOut(MMMotion.fast), value: configuration.isPressed)
    }
}

private struct QuickLogFollowUpRow: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let log: QuickLog
    let date: Date
    var onDismiss: () -> Void
    @State private var tracking = false
    @State private var nudged = false

    var body: some View {
        VStack(spacing: MMSpace.s3) {
            Rectangle().fill(MMColor.paper.opacity(0.14)).frame(height: 1)
            if log.habitOutcomes.isEmpty { options } else { summary }
        }
        .sheet(isPresented: $tracking) {
            QuickLogHabitSheet(log: log, date: date) { tracking = false }
        }
    }

    private var options: some View {
        HStack(spacing: MMSpace.s4) {
            Button(action: onDismiss) {
                Text("Not now")
                    .mmFont(.display, 14, .bold, lineHeight: 1)
                    .foregroundStyle(MMColor.ink300)
                    .frame(minWidth: 96, minHeight: MMLayout.tapTarget)
                    .contentShape(Capsule())
            }
            .buttonStyle(MMPressStyle())
            Button { tracking = true } label: {
                HStack(spacing: MMSpace.s3) {
                    MMIcon("plus", size: 15, weight: .bold, color: MMColor.paper)
                    Text("Track a bad habit").mmFont(.display, 14, .bold, lineHeight: 1)
                }
                .foregroundStyle(MMColor.paper)
                .frame(maxWidth: .infinity, minHeight: MMLayout.tapTarget)
                .overlay { Capsule().strokeBorder(MMColor.paper.opacity(0.35), lineWidth: 1.5) }
                .overlay {
                    // Two soft coral pulses say "you can add more" without opening anything.
                    if !reduceMotion {
                        Capsule().stroke(MMColor.coral500, lineWidth: 2)
                            .scaleEffect(nudged ? 1.12 : 1)
                            .opacity(nudged ? 0 : 0.55)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Capsule())
            }
            .buttonStyle(MMPressStyle())
            .accessibilityHint("Optional private check-in for this log.")
            .accessibilityIdentifier("quick-log-track-habit")
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.6).repeatCount(2, autoreverses: false).delay(0.35)) { nudged = true }
        }
    }

    private var summary: some View {
        HStack(spacing: MMSpace.s3) {
            MMIcon("check", size: 15, color: MMColor.coral300)
            Text(mm.badHabits.compactMap { habit in
                log.habitOutcomes[habit.id].map { "\(habit.title) · \($0.title)" }
            }.joined(separator: "\n"))
                .mmFont(.body, 13, .semibold)
                .foregroundStyle(MMColor.ink200)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { tracking = true } label: {
                HStack(spacing: MMSpace.s2) {
                    MMIcon("pencil", size: 14, color: MMColor.paper)
                    Text("Edit").mmFont(.display, 13, .bold, lineHeight: 1)
                }
                .foregroundStyle(MMColor.paper)
                .padding(.horizontal, MMSpace.s5)
                .frame(height: 32)
                .overlay { Capsule().strokeBorder(MMColor.paper.opacity(0.35), lineWidth: 1.5) }
                .frame(minHeight: MMLayout.tapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(MMPressStyle())
            .accessibilityLabel("Edit check-in")
            MMIconButton("x", active: true, activeColor: MMColor.ink300, label: "Hide", action: onDismiss)
        }
        .padding(.leading, MMSpace.s2)
    }
}

struct TrainingRhythm: View {
    @Environment(AppModel.self) private var mm
    private var weeks: [[Date]] {
        let c = TrainingCalendar.calendar
        return (-16...0).map { TrainingCalendar.week(c.date(byAdding: .weekOfYear, value: $0, to: Date())!) }
    }
    var body: some View {
        // Quick logs and planned sessions (once started) both make a trained day.
        let planDays = mm.rhythmPlanDays()
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your rhythm").mmFont(.display, 18); Spacer()
                Text("Since \(weeks[0][0].formatted(.dateTime.month(.abbreviated).day()))").mmFont(.body, 12).foregroundStyle(MMColor.textTertiary)
            }
            Text("Quick taps and planned sessions both fill a day. Rest is part of training.").mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
            HStack(alignment: .top, spacing: 4) {
                VStack(spacing: 4) {
                    Color.clear.frame(width: 12, height: 16)
                    ForEach(0..<7) { i in Text(["M", "", "W", "", "F", "", "S"][i]).mmFont(.body, 10).frame(width: 12, height: 14) }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 4) {
                        ForEach(0..<17) { i in weekColumn(i, planDays: planDays) }
                    }
                }
            }
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4).fill(MMColor.accent).frame(width: 14, height: 14)
                Text("Trained").mmFont(.body, 12)
                RoundedRectangle(cornerRadius: 4).fill(MMColor.paper3).frame(width: 14, height: 14)
                Text("No entry").mmFont(.body, 12)
            }
        }.padding(16).mmCardSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("Your rhythm, last 17 weeks, \(weeks.reduce(0) { $0 + mm.trainedDays($1, planDays: planDays) }) trained days. Monday to Sunday, oldest week first. Coral means trained; paper means no entry; outlines are future days.")
    }
    private func weekColumn(_ i: Int, planDays: Set<Date>) -> some View {
        let week = weeks[i]
        let month = i == 0 || TrainingCalendar.calendar.component(.month, from: week[0]) != TrainingCalendar.calendar.component(.month, from: weeks[i-1][0])
        return VStack(alignment: .leading, spacing: 4) {
            Text(month ? week[0].formatted(.dateTime.month(.abbreviated)) : "").mmFont(.body, 10)
                .fixedSize().frame(width: 14, height: 16, alignment: .leading)
            VStack(spacing: 4) {
                ForEach(week, id: \.self) { date in
                    let future = TrainingCalendar.calendar.startOfDay(for: date) > TrainingCalendar.calendar.startOfDay(for: Date())
                    RoundedRectangle(cornerRadius: 4).fill(future ? .clear : mm.isTrainedDay(date, planDays: planDays) ? MMColor.accent : MMColor.paper3)
                        .frame(width: 14, height: 14).overlay { if future { RoundedRectangle(cornerRadius: 4).stroke(MMColor.borderDefault, lineWidth: 1) } }
                }
            }
        }
    }
}

private struct TrainingPop: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let trigger: Int
    func body(content: Content) -> some View {
        content.phaseAnimator([false, true, false], trigger: trigger) { view, expanded in
            view.scaleEffect(reduceMotion ? 1 : expanded ? 1.08 : 1)
        } animation: { _ in
            reduceMotion ? nil : .timingCurve(0.34, 1.56, 0.64, 1, duration: MMMotion.slow / 2)
        }
    }
}

