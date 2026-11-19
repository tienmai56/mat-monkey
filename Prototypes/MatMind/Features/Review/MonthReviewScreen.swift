import SwiftUI
import UIKit

// A month in review: the Activity entry card and the eight-card story it opens.
// Numbers, layout and the Silverback's lines all come from `MonthReview` and
// `MonthReviewQuotes`; this file only draws them.

// MARK: - Activity entry

/// Sits at the top of Activity for the first two days of a month, then leaves on its own.
struct MonthReviewEntryCard: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let period: MonthReviewPeriod
    @State private var monkeyAppeared = false

    var body: some View {
        let photo = mm.monthReview(for: period).photos.first
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("A month in review")
                    .mmFont(.body, 13, .bold)
                    .foregroundStyle(MMColor.ink800)
                Text("Your \(period.monthName), rolled up.")
                    .mmFont(.display, 30, tracking: -0.035, lineHeight: 1)
                    .foregroundStyle(MMColor.ink900)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.trailing, photo == nil ? 0 : 104)
            HStack(alignment: .bottom, spacing: 12) {
                MMButton("See it before it's gone", variant: .inverse) { mm.openMonthReview() }
                Spacer(minLength: 0)
                MMMonkey(look: mm.me.monkey ?? MMMonkeyLook(mood: .grin), size: 68, label: "Your monkey")
                    .scaleEffect(monkeyAppeared || reduceMotion ? 1 : 0.55)
                    .rotationEffect(.degrees(monkeyAppeared || reduceMotion ? 7 : -12), anchor: .bottom)
                    .offset(y: monkeyAppeared || reduceMotion ? 4 : 20)
                    .opacity(monkeyAppeared || reduceMotion ? 1 : 0)
                    .animation(reduceMotion ? nil : MMMotion.bounce(MMMotion.slow).delay(0.12), value: monkeyAppeared)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if let photo {
                MonthReviewPolaroid(side: 84, rotation: 6) { MMPhoto(source: photo, maxPixelSize: 400).scaledToFill() }
                    .padding(.top, 14)
                    .padding(.trailing, 14)
                    .accessibilityHidden(true)
            }
        }
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(MMColor.sun400))
        .accessibilityIdentifier("activity-month-review")
        .onAppear { monkeyAppeared = true }
        // Ask for the topic while the card is on screen, so it's ready when the story opens.
        .task(id: period.key) { await mm.loadMonthReviewTopic(period) }
    }
}

/// A square photo in a tilted white frame.
private struct MonthReviewPolaroid<Photo: View>: View {
    let side: CGFloat
    let rotation: Double
    let photo: Photo

    init(side: CGFloat, rotation: Double, @ViewBuilder photo: () -> Photo) {
        self.side = side
        self.rotation = rotation
        self.photo = photo()
    }

    var body: some View {
        Color.clear
            .frame(width: side, height: side)
            .overlay { photo }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .padding(.horizontal, side * 0.07)
            .padding(.top, side * 0.07)
            .padding(.bottom, side * 0.2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(MMColor.white).mmShadowCard())
            .rotationEffect(.degrees(rotation))
    }
}

// MARK: - Story

/// The full-screen story. Tap the right side to go on, the left edge to go back.
struct MonthReviewStory: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.allowsSamplePhotos) private var allowsSamplePhotos
    let period: MonthReviewPeriod

    @State private var index = 0
    @State private var images: [String: UIImage] = [:]
    @State private var shared: MonthReviewShareImage?
    private let cards = MonthReviewCard.allCases

    var body: some View {
        let review = mm.monthReview(for: period)
        let card = cards[min(index, cards.count - 1)]
        let seed = mm.quickLogAccount ?? mm.me.id
        GeometryReader { proxy in
            MonthReviewCardView(
                card: card, review: review,
                quote: MonthReviewQuotes.line(for: card, review: review, seed: seed),
                images: images,
                onAction: { mm.runMonthReviewAction($0) },
                onShare: { share(review, seed: seed) })
                .contentShape(Rectangle())
                .onTapGesture { location in
                    if location.x < proxy.size.width * 0.28 { step(-1) } else { step(1) }
                }
        }
        .overlay(alignment: .top) { chrome(card) }
        .background(MonthReviewCardStyle(card).ground.ignoresSafeArea())
        .accessibilityAction(named: "Next card") { step(1) }
        .accessibilityAction(named: "Previous card") { step(-1) }
        .task(id: period.key) {
            for source in review.photos.prefix(6) where images[source] == nil {
                if let image = await MMImageLoader.shared.image(source: source, maxPixelSize: 900, allowsSamplePhotos: allowsSamplePhotos) {
                    images[source] = image
                }
            }
        }
        .sheet(item: $shared) { item in
            MonthReviewActivityView(image: item.image)
                .presentationDetents([.medium, .large])
        }
    }

    private func step(_ change: Int) {
        let next = index + change
        guard cards.indices.contains(next) else { return }
        index = next
    }

    private func chrome(_ card: MonthReviewCard) -> some View {
        let style = MonthReviewCardStyle(card)
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(cards.indices, id: \.self) { i in
                    Capsule()
                        .fill(style.text.opacity(i <= index ? 1 : 0.2))
                        .frame(height: 3)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Card \(index + 1) of \(cards.count)")
            HStack {
                Text(card == .share ? "Your card to share" : "\(period.monthName) \(String(period.key.prefix(4)))")
                    .mmFont(.body, 13, .bold)
                    .foregroundStyle(style.secondary)
                Spacer()
                if card != .share {
                    chromeButton("share-2", label: "Share your month", color: style.text) { index = cards.count - 1 }
                }
                chromeButton("x", label: "Close", color: style.text) { mm.monthReviewOpen = nil }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private func chromeButton(_ icon: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MMIcon(icon, size: 22, color: color)
                .frame(width: MMLayout.tapTarget, height: MMLayout.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(MMPressStyle(scale: 0.86, bounce: true))
        .accessibilityLabel(label)
    }

    /// Renders the share card as a 9:16 image (1080×1920) and hands it to the share sheet.
    private func share(_ review: MonthReview, seed: String) {
        let size = CGSize(width: 360, height: 640)
        let renderer = ImageRenderer(content:
            MonthReviewSentenceCard(review: review, images: images, radius: 0)
                .frame(width: size.width, height: size.height))
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.uiImage else {
            mm.showToast("Couldn't make the image. Try again.")
            return
        }
        shared = MonthReviewShareImage(image: image)
    }
}

private struct MonthReviewShareImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct MonthReviewActivityView: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Card styles

/// Flat grounds only. The days card echoes Activity's ink quick-log strip.
private struct MonthReviewCardStyle {
    var ground: Color
    var text: Color = MMColor.ink900
    var secondary: Color = MMColor.ink700

    init(_ card: MonthReviewCard) {
        switch card {
        case .cover: ground = MMColor.sun400; secondary = MMColor.ink800
        case .sessions, .share: ground = MMColor.paper
        case .days: ground = MMColor.ink900; text = MMColor.paper; secondary = MMColor.ink200
        case .partner: ground = MMColor.mint100; secondary = MMColor.ink800
        case .technique: ground = MMColor.coral100; secondary = MMColor.ink800
        case .photos: ground = MMColor.paper2
        case .topic: ground = MMColor.sun100; secondary = MMColor.ink800
        }
    }
}

// MARK: - Cards

private struct MonthReviewCardView: View {
    @Environment(AppModel.self) private var mm
    let card: MonthReviewCard
    let review: MonthReview
    let quote: String
    let images: [String: UIImage]
    let onAction: (MonthReviewAction) -> Void
    let onShare: () -> Void

    private var style: MonthReviewCardStyle { MonthReviewCardStyle(card) }
    private var action: MonthReviewAction? { MonthReviewQuotes.action(for: card, review: review) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            content
            Spacer(minLength: 16)
            footer
        }
        .padding(.horizontal, 16)
        .padding(.top, 72)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder private var content: some View {
        switch card {
        case .cover: cover
        case .sessions: sessions
        case .days: days
        case .partner: partner
        case .technique: technique
        case .photos: photos
        case .topic: topic
        case .share: MonthReviewSentenceCard(review: review, images: images, radius: 28).rotationEffect(.degrees(-1))
        }
    }

    @ViewBuilder private var footer: some View {
        if card == .share {
            MMButton("Share my \(review.period.monthName)", size: .lg, iconLeft: "share-2", fullWidth: true, action: onShare)
        } else {
            silverback
            if let action {
                MMButton(action.title, size: .lg, iconLeft: action.icon, fullWidth: true) { onAction(action) }
                    .padding(.top, 16)
                Text(action.note)
                    .mmFont(.body, 13)
                    .foregroundStyle(style.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            } else if card == .cover {
                Text("Tap to roll through")
                    .mmFont(.body, 13, .semibold)
                    .foregroundStyle(style.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
        }
    }

    /// The Silverback's line. The mark is the official artwork, never redrawn or given moods.
    private var silverback: some View {
        HStack(alignment: .center, spacing: 14) {
            if card != .cover {
                Image("SilverbackMark")
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 60, height: 68)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("The Silverback")
                    .mmFont(.body, 12, .bold)
                    .foregroundStyle(MMColor.textTertiary)
                Text(quote)
                    .mmFont(.display, card == .cover ? 20 : 17, tracking: -0.015, lineHeight: 1.2)
                    .foregroundStyle(MMColor.ink900)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mmCardSurface(radius: 24, shadow: card != .days)
        .accessibilityElement(children: .combine)
    }

    private func eyebrow(_ text: String) -> some View {
        Text(text).mmFont(.body, 15, .bold).foregroundStyle(style.secondary)
    }

    private func headline(_ text: String, size: CGFloat = 56) -> some View {
        Text(text)
            .mmFont(.display, size, tracking: -0.04, lineHeight: 1)
            .foregroundStyle(style.text)
            .minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A poster-size number beside a short caption.
    private func numeral(_ value: String, caption: String, color: Color? = nil) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 14) {
            Text(value)
                .mmFont(.display, 128, tracking: -0.05, lineHeight: 1)
                .foregroundStyle(color ?? style.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(caption)
                .mmFont(.display, 22, tracking: -0.015)
                .foregroundStyle(style.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Cover

    private var cover: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                eyebrow("A month in review")
                headline("Your \(review.period.monthName), rolled up.", size: 64)
            }
            Image("SilverbackMark")
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }

    // MARK: Sessions

    @ViewBuilder private var sessions: some View {
        if review.sessionCount == 0 {
            VStack(alignment: .leading, spacing: 8) {
                eyebrow("Sessions you planned or joined")
                headline("Nothing on the calendar.")
            }
        } else {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 6) {
                    eyebrow("Sessions you planned or joined")
                    numeral(String(review.sessionCount),
                            caption: review.sessionCount == 1 ? "time on the calendar, and on the mat." : "times on the calendar, and on the mat.")
                    Text(hostLine).mmFont(.body, 15).foregroundStyle(style.secondary).padding(.top, 6)
                }
                VStack(alignment: .leading, spacing: 10) {
                    let shown = Array(review.sessions.prefix(3))
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, session in
                        ticket(session)
                            .rotationEffect(.degrees(Self.ticketTilts[i % Self.ticketTilts.count]))
                            .padding(.leading, i == 1 ? 14 : 0)
                    }
                    if review.sessionCount > shown.count {
                        Text("and \(review.sessionCount - shown.count) more, all punched.")
                            .mmFont(.body, 13)
                            .foregroundStyle(MMColor.textTertiary)
                            .padding(.leading, 4)
                    }
                }
            }
        }
    }

    private static let ticketTilts: [Double] = [-2, 1.5, -1]

    private var hostLine: String {
        let hosted = review.hostedCount, joined = review.joinedCount
        if joined == 0 { return hosted == 1 ? "You hosted it." : "You hosted all \(hosted)." }
        if hosted == 0 { return joined == 1 ? "You joined it." : "You joined all \(joined)." }
        return "You hosted \(hosted) and joined \(joined)."
    }

    /// The ticket-stub motif at story size: a tinted date stub, a dashed tear, then the session.
    private func ticket(_ session: Session) -> some View {
        let mine = session.organizer == "me"
        let hue: FriendHue = mine ? .coral : mm.person(session.organizer).hue
        let host = mine ? "You host" : "with \(mm.person(session.organizer).firstName)"
        return HStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(session.day.uppercased()).mmFont(.body, 11, .bold, tracking: 0.1, lineHeight: 1)
                Text(String(session.date)).mmFont(.display, 28, tracking: -0.03, lineHeight: 1)
            }
            .foregroundStyle(hue.ink)
            .frame(width: 68)
            .frame(maxHeight: .infinity)
            .background(hue.tint)
            Rectangle()
                .stroke(MMColor.paper, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                .frame(width: 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title).mmFont(.display, 16, tracking: -0.015).foregroundStyle(MMColor.ink900).lineLimit(1)
                Text("\(session.gym) · \(host)").mmFont(.body, 13).foregroundStyle(MMColor.textTertiary).lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(MMColor.white)
        .clipShape(RoundedRectangle(cornerRadius: MMRadius.lg, style: .continuous))
        .mmShadowCard()
        .accessibilityElement(children: .combine)
    }

    // MARK: Days

    private var days: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                eyebrow("Days you trained")
                if review.dayCount == 0 {
                    headline("Nothing logged. Yet.")
                } else {
                    numeral(String(review.dayCount),
                            caption: review.dayCount == 1 ? "day on the mat, one tap." : "days on the mat, one tap each.",
                            color: MMColor.coral500)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, day in
                        Text(day).mmFont(.body, 11, .semibold).foregroundStyle(MMColor.ink300)
                    }
                    ForEach(0..<review.period.leadingBlanks, id: \.self) { _ in Color.clear.frame(height: 36) }
                    ForEach(1...review.period.dayCount, id: \.self) { day in dayCell(day) }
                }
                .accessibilityElement()
                .accessibilityLabel("\(review.period.monthName): \(MonthReviewQuotes.count(review.dayCount, "day")) logged")
                Text(review.dayCount == 0 && !review.plannedDays.isEmpty
                     ? "Dashed days had a planned session. None were tapped as trained."
                     : "Counted from your quick logs.")
                    .mmFont(.body, 13)
                    .foregroundStyle(MMColor.ink300)
                    .padding(.top, 4)
            }
        }
    }

    @ViewBuilder private func dayCell(_ day: Int) -> some View {
        let logged = review.loggedDays.contains(day)
        let planned = review.dayCount == 0 && review.plannedDays.contains(day)
        Text(String(day))
            .mmFont(.body, 13, logged || planned ? .bold : .medium, lineHeight: 1)
            .foregroundStyle(logged ? MMColor.ink900 : planned ? MMColor.paper : MMColor.ink400)
            .frame(width: 36, height: 36)
            .background {
                if logged {
                    Circle().fill(MMColor.coral500)
                } else if planned {
                    Circle().strokeBorder(MMColor.coral300, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
    }

    // MARK: Partner

    @ViewBuilder private var partner: some View {
        if let partner = review.partner {
            let person = mm.person(partner.id)
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 14) {
                    eyebrow("Your most dedicated training partner")
                    MMPairAvatars(a: mm.me.avatar, b: person.avatar, size: 104, hue: person.hue, ring: style.ground)
                    HStack(alignment: .center, spacing: 10) {
                        headline(partner.name, size: 88).lineLimit(1)
                        if let monkey = person.monkey {
                            MMMonkey(look: monkey, size: 48, label: "\(partner.name)'s monkey")
                        }
                    }
                    Text("\(MonthReviewQuotes.count(partner.sessions, "session")) together this month.")
                        .mmFont(.display, 22, tracking: -0.015)
                        .foregroundStyle(style.text)
                }
                if let friendship = mm.friendship(partner.id), friendship.streak >= 2 {
                    VStack(alignment: .leading, spacing: 12) {
                        MMStreakBelt(weeks: friendship.weeks, thisWeek: friendship.thisWeek, hue: person.hue)
                        Text("\(friendship.streak) weeks in a row together")
                            .mmFont(.body, 14, .semibold)
                            .foregroundStyle(MMColor.ink800)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .mmCardSurface()
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                eyebrow("Your most dedicated training partner")
                headline("A solo month.")
            }
        }
    }

    // MARK: Technique

    @ViewBuilder private var technique: some View {
        if let top = review.topTechnique {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    eyebrow("What you landed most")
                    headline(top.name, size: 88).lineLimit(2)
                    numeral("×\(top.count)", caption: "landed in training.", color: MMColor.coral700)
                }
                VStack(alignment: .leading, spacing: 10) {
                    let others = Array(review.techniques.dropFirst().prefix(3))
                    if !others.isEmpty {
                        Text("Also landing").mmFont(.body, 13, .bold).foregroundStyle(style.secondary)
                        MMFlowLayout(spacing: 8, lineSpacing: 8) {
                            ForEach(others, id: \.name) { other in pill("\(other.name) ×\(other.count)") }
                        }
                    }
                    Text("Counted from Log techniques on your quick logs.")
                        .mmFont(.body, 13)
                        .foregroundStyle(style.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    eyebrow("What you landed most")
                    headline("Still a mystery.", size: 72)
                }
                MMFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(mm.quickLogTechniques.prefix(3)) { technique in pill("\(technique.name) ×?") }
                }
            }
        }
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .mmFont(.body, 15, .semibold, lineHeight: 1)
            .foregroundStyle(MMColor.ink900)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Capsule().fill(MMColor.white))
    }

    // MARK: Photos

    private var photos: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                eyebrow("Photos from the mat")
                headline(photosTitle, size: 48)
            }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
            let tilts: [Double] = [-4, 3, -2, 2, -3, 4]
            LazyVGrid(columns: columns, spacing: 14) {
                if review.photos.isEmpty {
                    ForEach(0..<3, id: \.self) { i in
                        MonthReviewPolaroid(side: 92, rotation: tilts[i]) {
                            ZStack {
                                MMColor.paper2
                                MMHatch(color: MMColor.paper3)
                                if i == 0 { MMIcon("camera", size: 26, color: MMColor.textTertiary) }
                            }
                        }
                    }
                } else {
                    let shown = Array(review.photos.prefix(6))
                    ForEach(Array(shown.enumerated()), id: \.element) { i, source in
                        MonthReviewPolaroid(side: 92, rotation: tilts[i % tilts.count]) {
                            ZStack {
                                photo(source)
                                if i == shown.count - 1, review.photos.count > shown.count {
                                    MMColor.surfaceOverlay
                                    Text("+\(review.photos.count - shown.count)")
                                        .mmFont(.display, 28, tracking: -0.03)
                                        .foregroundStyle(MMColor.white)
                                }
                            }
                        }
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var photosTitle: String {
        if review.photos.isEmpty {
            guard review.sessionCount > 0 else { return "No photos yet." }
            return MonthReviewQuotes.count(review.sessionCount, "session") + ", zero evidence."
        }
        return MonthReviewQuotes.count(review.photos.count, "photo") + " from "
            + MonthReviewQuotes.count(review.photoSessionCount, "session") + "."
    }

    @ViewBuilder private func photo(_ source: String) -> some View {
        if let image = images[source] {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            MMColor.paper3
        }
    }

    // MARK: Topic

    @ViewBuilder private var topic: some View {
        if let topic = review.topic {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    eyebrow("New on your mind")
                    headline(topic, size: 64)
                    Text("From the goals and session plans you wrote in \(review.period.monthName).")
                        .mmFont(.body, 15)
                        .foregroundStyle(style.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(review.topicSnippets.enumerated()), id: \.offset) { i, snippet in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                MMIcon(snippet.kind == .sessionGoal ? "calendar" : "notebook-pen", size: 16)
                                Text(snippet.kind == .sessionGoal ? "Session goal" : "Your note")
                            }
                            .mmFont(.body, 12, .bold)
                            .foregroundStyle(MMColor.textTertiary)
                            Text(snippet.text)
                                .mmFont(.body, 15)
                                .foregroundStyle(MMColor.ink900)
                                .lineLimit(3)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .mmCardSurface()
                        .rotationEffect(.degrees(i == 0 ? -1.5 : 1))
                        .padding(.leading, i == 0 ? 0 : 12)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                eyebrow("New on your mind")
                headline("Nothing new written down. Yet.")
            }
        }
    }
}

// MARK: - Share card

/// The month as one sentence, each fact a tilted pill. Drawn the same on screen and in
/// the exported image, so it takes loaded images rather than loading its own.
struct MonthReviewSentenceCard: View {
    let review: MonthReview
    let images: [String: UIImage]
    var radius: CGFloat

    private static let sentenceTilts: [Double] = [-7, 4, -3]

    private struct Piece: Identifiable {
        let id: Int
        var text: String
        var pill: (fill: Color, ink: Color)?
        var trailing = ""
    }

    /// "I showed up for [9 Jiu-jitsu sessions], trained [14 days], mostly with [Lena], landed
    /// [Armbar ×11] and fell for [Half guard sweeps]." Missing facts drop out.
    private var pieces: [Piece] {
        var facts: [(lead: String, value: String, fill: Color, ink: Color)] = []
        if review.sessionCount > 0 {
            facts.append(("showed up for", MonthReviewQuotes.count(review.sessionCount, "Jiu-jitsu session"), MMColor.ink900, MMColor.paper))
        }
        if review.dayCount > 0 {
            facts.append(("trained", MonthReviewQuotes.count(review.dayCount, "day"), MMColor.white, MMColor.ink900))
        }
        if let partner = review.partner {
            facts.append(("mostly with", partner.name, MMColor.mint100, MMColor.mint700))
        }
        if let top = review.topTechnique {
            facts.append(("landed", "\(top.name) ×\(top.count)", MMColor.coral500, MMColor.ink900))
        }
        if let topic = review.topic {
            facts.append(("fell for", topic, MMColor.ink900, MMColor.paper))
        }
        guard !facts.isEmpty else {
            return "I took \(review.period.monthName) off the mat. The next one's wide open.".split(separator: " ")
                .enumerated().map { Piece(id: $0.offset, text: String($0.element)) }
        }
        var result: [Piece] = [Piece(id: 0, text: "I")]
        for (i, fact) in facts.enumerated() {
            let lead = (i > 0 && i == facts.count - 1 ? "and " : "") + fact.lead
            for word in lead.split(separator: " ") { result.append(Piece(id: result.count, text: String(word))) }
            let trailing = i == facts.count - 1 ? "." : (i == facts.count - 2 ? "" : ",")
            result.append(Piece(id: result.count, text: fact.value, pill: (fact.fill, fact.ink), trailing: trailing))
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("\(review.firstName.isEmpty ? "My" : review.firstName + "'s") \(review.period.monthName), in one sentence")
                Spacer()
                Text(String(review.period.key.prefix(4)))
            }
            .mmFont(.body, 13, .bold)
            .foregroundStyle(MMColor.ink800)

            Spacer(minLength: 0)
            MMFlowLayout(spacing: 8, lineSpacing: 10) {
                ForEach(pieces) { piece in word(piece) }
            }
            .accessibilityElement()
            .accessibilityLabel(pieces.map { $0.text + $0.trailing }.joined(separator: " "))
            Spacer(minLength: 0)

            HStack(alignment: .bottom) {
                HStack(spacing: -18) {
                    let shown = Array(review.photos.filter { images[$0] != nil }.prefix(3))
                    ForEach(Array(shown.enumerated()), id: \.element) { i, source in
                        MonthReviewPolaroid(side: 68, rotation: Self.sentenceTilts[i % Self.sentenceTilts.count]) {
                            if let image = images[source] { Image(uiImage: image).resizable().scaledToFill() }
                        }
                    }
                }
                .accessibilityHidden(true)
                Spacer(minLength: 8)
                MMWordmark(size: 20)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(MMColor.sun400))
    }

    @ViewBuilder private func word(_ piece: Piece) -> some View {
        if let pill = piece.pill {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(piece.text)
                    .foregroundStyle(pill.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(pill.fill))
                    .rotationEffect(.degrees(piece.id % 2 == 0 ? -1.5 : 1.5))
                Text(piece.trailing).foregroundStyle(MMColor.ink900)
            }
            .mmFont(.display, 32, tracking: -0.035, lineHeight: 1)
        } else {
            Text(piece.text)
                .mmFont(.display, 32, tracking: -0.035, lineHeight: 1)
                .foregroundStyle(MMColor.ink900)
        }
    }
}
