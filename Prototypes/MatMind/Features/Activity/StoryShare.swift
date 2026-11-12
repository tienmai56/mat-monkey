import AVFoundation
import Photos
import SwiftUI
import UIKit

// MARK: - Monkey moves

/// One short loop the Silverback plays over a shared memory. The mark only
/// moves as a whole (offset, even scale, opacity), never rotated, stretched,
/// recolored or given props, so the artwork stays the official file.
enum StoryMove: String, CaseIterable, Identifiable {
    case ossBow, crashZoom, duoBump, tapTap, roundSix, shrimp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ossBow: "Oss bow"
        case .crashZoom: "Crash zoom"
        case .duoBump: "Duo bump"
        case .tapTap: "Tap tap"
        case .roundSix: "Round six"
        case .shrimp: "Shrimp"
        }
    }

    /// Seconds per loop.
    var duration: Double {
        switch self {
        case .ossBow: 2.6
        case .crashZoom: 3.4
        case .duoBump, .tapTap: 3.6
        case .roundSix, .shrimp: 4
        }
    }

    /// The settled pose, shown when Reduce Motion is on.
    var restPhase: Double {
        switch self {
        case .ossBow, .crashZoom, .duoBump: 0.6
        case .tapTap, .roundSix, .shrimp: 0.7
        }
    }

    /// Duo bump needs someone to bump into.
    static func available(hasPartner: Bool) -> [StoryMove] {
        allCases.filter { hasPartner || $0 != .duoBump }
    }
}

/// Keyframes over a loop's 0…1 phase, smoothstepped between keys.
/// Overshoot comes from the keys themselves, so preview and export match frame for frame.
struct StoryTrack {
    let keys: [(t: Double, v: Double)]

    init(_ keys: (Double, Double)...) {
        self.keys = keys.map { (t: $0.0, v: $0.1) }
    }

    func callAsFunction(_ p: Double) -> Double {
        guard let first = keys.first, let last = keys.last else { return 0 }
        if p <= first.t { return first.v }
        if p >= last.t { return last.v }
        for i in 1..<keys.count where p <= keys[i].t {
            let a = keys[i - 1], b = keys[i]
            let span = b.t - a.t
            guard span > 0 else { return b.v }
            let x = (p - a.t) / span
            return a.v + (b.v - a.v) * (x * x * (3 - 2 * x))
        }
        return last.v
    }
}

// MARK: - Story content

/// Everything the story shows, resolved once from the post.
struct StoryContent {
    var title: String
    var people: String
    var gym: String
    var caption: String
    var photo: UIImage?
    var partnerName: String?
    var partnerHue: FriendHue?

    @MainActor
    init(post: Post, mm: AppModel, photo: UIImage?) {
        title = post.title
        gym = post.gym
        caption = post.caption
        self.photo = photo
        let ordered = post.participants.filter { $0 == "me" } + post.participants.filter { $0 != "me" }
        people = Self.list(ordered.map { $0 == "me" ? "You" : mm.person($0).firstName })
        if let partner = post.participants.first(where: { $0 != "me" }) {
            let person = mm.person(partner)
            partnerName = person.firstName
            partnerHue = person.hue
        }
    }

    /// "You", "You & Sam", "You, Sam & Kenji".
    static func list(_ names: [String]) -> String {
        guard let last = names.last else { return "" }
        guard names.count > 1 else { return last }
        return names.dropLast().joined(separator: ", ") + " & " + last
    }

    /// First photo, or a video's first frame.
    @MainActor
    static func loadPhoto(for post: Post, allowsSamplePhotos: Bool) async -> UIImage? {
        guard let source = post.gallery.first else { return nil }
        guard SessionMedia.isVideo(source) else {
            return await MMImageLoader.shared.image(source: source, allowsSamplePhotos: allowsSamplePhotos)
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: source)))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1400, height: 1400)
        guard let frame = try? await generator.image(at: .zero) else { return nil }
        return UIImage(cgImage: frame.image)
    }
}

// MARK: - Story card

/// A 9:16 story frame laid out at 360×640 pt (1080×1920 at 3×).
/// A pure function of `phase`, so the live preview and the exported video are identical.
/// Top 84 pt and bottom ~90 pt stay clear of Instagram's own overlays.
struct StoryCard: View {
    static let size = CGSize(width: 360, height: 640)
    private static let markRatio: CGFloat = 256 / 228

    let move: StoryMove
    let content: StoryContent
    var showNames: Bool
    /// 0..<1 through the loop.
    var phase: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            MMColor.paper
            if move == .shrimp {
                MMColor.paper3.frame(width: 360, height: 4).offset(y: 436)
            }
            polaroid
                .offset(x: 38 + shake.width, y: 84 + shake.height)
            moveLayer
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Photo

    private var polaroid: some View {
        VStack(spacing: 0) {
            Group {
                if let photo = content.photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else {
                    MMColor.paper2.overlay(alignment: .topLeading) {
                        Text(content.caption)
                            .mmFont(.body, 17, .medium, lineHeight: 1.4)
                            .foregroundStyle(MMColor.ink900)
                            .lineLimit(8)
                            .padding(18)
                    }
                }
            }
            .frame(width: 244, height: 240)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            Color.clear.frame(height: 40)
        }
        .padding([.top, .horizontal], 10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(MMColor.white))
        .overlay(alignment: .top) {
            if showNames && !content.gym.isEmpty {
                Text(content.gym)
                    .mmFont(.body, 13, .bold, lineHeight: 1)
                    .foregroundStyle(MMColor.ink900)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(MMColor.paper)
                    .shadow(color: MMColor.ink900.opacity(0.16), radius: 3, y: 2)
                    .rotationEffect(.degrees(4))
                    .offset(y: -12)
            }
        }
        .shadow(color: MMColor.ink900.opacity(0.16), radius: 16, y: 12)
        .rotationEffect(.degrees(move == .duoBump ? 2 : -3))
    }

    private var shake: CGSize {
        guard move == .crashZoom else { return .zero }
        let x = StoryTrack((0, 0), (0.27, 0), (0.29, -6), (0.32, 5), (0.35, -3), (0.4, 0))
        let y = StoryTrack((0, 0), (0.27, 0), (0.29, 3), (0.32, -3), (0.35, 2), (0.4, 0))
        return CGSize(width: x(phase), height: y(phase))
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(content.title)
                .mmFont(.display, 26, tracking: -0.03, lineHeight: 1.02)
                .foregroundStyle(MMColor.ink900)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if showNames {
                Text(content.people)
                    .mmFont(.body, 14, .medium, lineHeight: 1.3)
                    .foregroundStyle(MMColor.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            MMWordmark(size: 20)
        }
        .frame(width: 300, height: 106, alignment: .topLeading)
        .offset(x: 30, y: 450)
    }

    // MARK: Moves

    private func mark(_ width: CGFloat) -> some View {
        Image("SilverbackMark")
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: width, height: width * Self.markRatio)
    }

    /// A big display word, coral by default, with an ink period. `maxWidth` shrinks long names to fit.
    @ViewBuilder
    private func word(_ text: String, size: CGFloat, color: Color = MMColor.accent, period: Bool = true,
                      maxWidth: CGFloat? = nil) -> some View {
        let styled = (Text(text).foregroundStyle(color) + Text(period ? "." : "").foregroundStyle(MMColor.ink900))
            .mmFont(.display, size, tracking: -0.04, lineHeight: 0.95)
        if let maxWidth {
            styled.lineLimit(1).minimumScaleFactor(0.5).frame(width: maxWidth, alignment: .leading)
        } else {
            styled.fixedSize()
        }
    }

    @ViewBuilder
    private var moveLayer: some View {
        let p = phase
        switch move {
        case .ossBow:
            let dy = StoryTrack((0, 0), (0.14, 0), (0.36, 18), (0.58, 18), (0.68, -8), (0.82, 0))
            let s = StoryTrack((0, 1), (0.14, 1), (0.36, 0.9), (0.58, 0.9), (0.68, 1.04), (0.82, 1))
            let o = StoryTrack((0, 0), (0.38, 0), (0.5, 1), (0.88, 1), (1, 0))
            let ws = StoryTrack((0, 0.3), (0.38, 0.3), (0.5, 1.08), (0.56, 1), (1, 1.05))
            word("Oss", size: 64)
                .scaleEffect(ws(p))
                .opacity(o(p))
                .offset(x: 30, y: 330)
            mark(128)
                .scaleEffect(s(p), anchor: .bottom)
                .offset(x: 204, y: 292 + dy(p))

        case .crashZoom:
            let s = StoryTrack((0, 3.4), (0.08, 3.4), (0.28, 0.9), (0.34, 1.05), (0.4, 1), (0.88, 1), (1, 0.8))
            let o = StoryTrack((0, 0), (0.08, 0), (0.1, 1), (0.88, 1), (1, 0))
            let co = StoryTrack((0, 0), (0.36, 0), (0.46, 1), (0.88, 1), (1, 0))
            let cx = StoryTrack((0, -24), (0.36, -24), (0.46, 0))
            VStack(alignment: .leading, spacing: 0) {
                word("Game", size: 40, color: MMColor.ink900, period: false)
                word("face on", size: 40, color: MMColor.ink900)
            }
            .opacity(co(p))
            .offset(x: 30 + cx(p), y: 330)
            mark(128)
                .scaleEffect(s(p))
                .opacity(o(p))
                .offset(x: 200, y: 292)

        case .duoBump:
            let x = StoryTrack((0, -240), (0.06, -240), (0.3, 6), (0.38, -10), (0.46, 0), (0.9, 0), (1, -240))
            let s = StoryTrack((0, 1), (0.28, 1), (0.3, 0.94), (0.38, 1.04), (0.46, 1))
            let k = StoryTrack((0, 0), (0.3, 0), (0.38, 1.5), (0.46, 1), (0.9, 1), (1, 0))
            let co = StoryTrack((0, 0), (0.4, 0), (0.5, 1), (0.88, 1), (1, 0))
            VStack(alignment: .leading, spacing: 0) {
                word("You &", size: 34, color: MMColor.ink900, period: false)
                word(content.partnerName ?? "crew", size: 34, maxWidth: 112)
            }
            .opacity(co(p))
            .offset(x: 30, y: 330)
            // Two marks meet at the friendship's hue knot, right of the words.
            mark(84)
                .scaleEffect(s(p), anchor: .bottom)
                .offset(x: 150 + x(p), y: 342)
            mark(84)
                .scaleEffect(s(p), anchor: .bottom)
                .offset(x: 264 - x(p), y: 342)
            Capsule()
                .fill((content.partnerHue ?? .sun).base)
                .frame(width: 22, height: 12)
                .scaleEffect(k(p))
                .offset(x: 238, y: 382)

        case .tapTap:
            let hits = [0.10, 0.22, 0.34]
            let dy = StoryTrack((0, -22), (0.04, -22), (0.10, 6), (0.12, 0), (0.16, -22), (0.22, 6), (0.24, 0),
                                (0.28, -22), (0.34, 6), (0.36, 0), (0.40, -22), (0.46, 0), (0.9, 0), (1, -22))
            ForEach(hits.indices, id: \.self) { i in
                let q = (p - hits[i]) / 0.12
                Ellipse()
                    .stroke(MMColor.accent, lineWidth: 4)
                    .frame(width: 160, height: 32)
                    .scaleEffect(0.5 + 0.9 * min(max(q, 0), 1))
                    .opacity(q >= 0 && q <= 1 ? 1 - q : 0)
                    .offset(x: 178, y: 414)
            }
            ForEach(hits.indices, id: \.self) { i in
                let o = StoryTrack((0, 0), (hits[i] - 0.01, 0), (hits[i] + 0.04, 1), (0.6, 1), (0.7, 0))
                word("tap", size: 30, period: i == hits.count - 1)
                    .opacity(o(p))
                    .offset(x: 30 + CGFloat(i) * 22, y: 330 + CGFloat(i) * 29)
            }
            mark(116)
                .offset(x: 200, y: 300 + dy(p))

        case .roundSix:
            let dy = StoryTrack((0, 0), (0.08, 0), (0.30, 16), (0.38, 10), (0.46, 22), (0.54, 16), (0.62, 26),
                                (0.84, 26), (0.92, -10), (1, 0))
            let s = StoryTrack((0, 1), (0.08, 1), (0.30, 0.96), (0.38, 0.97), (0.46, 0.95), (0.54, 0.96),
                               (0.62, 0.94), (0.84, 0.94), (0.92, 1.04), (1, 1))
            let round = p < 0.94 ? min(6, 1 + Int(p / 0.4 * 5)) : 1
            VStack(alignment: .leading, spacing: 2) {
                Text("Round").mmFont(.body, 13, .semibold, lineHeight: 1.2).foregroundStyle(MMColor.textTertiary)
                Text("\(round)")
                    .mmFont(.display, 44, tracking: -0.04, lineHeight: 1)
                    .foregroundStyle(round == 6 ? MMColor.accent : MMColor.ink900)
            }
            .offset(x: 30, y: 330)
            let t = p * move.duration
            let drops: [(x: CGFloat, y: CGFloat, dir: CGFloat, delay: Double)] = [
                (206, 334, -1, 0), (300, 330, 1, 0.35), (214, 316, -1, 0.7), (292, 312, 1, 1.0),
            ]
            ForEach(drops.indices, id: \.self) { i in
                let d = drops[i]
                let q = ((t - d.delay).truncatingRemainder(dividingBy: 1.3) + 1.3).truncatingRemainder(dividingBy: 1.3) / 1.3
                StoryDrop()
                    .fill(MMColor.ink400)
                    .frame(width: 8, height: 12)
                    .opacity(q < 0.15 ? q / 0.15 : 1 - (q - 0.15) / 0.85)
                    .offset(x: d.x + d.dir * 46 * CGFloat(q), y: d.y + 40 * CGFloat(q))
            }
            mark(116)
                .scaleEffect(s(p), anchor: .bottom)
                .offset(x: 200, y: 290 + dy(p))

        case .shrimp:
            let dx = StoryTrack((0, 0), (0.06, 0), (0.12, -30), (0.16, -56), (0.24, -86), (0.28, -112),
                                (0.36, -142), (0.40, -168), (0.48, -198), (0.52, -216))
            let dy = StoryTrack((0, 0), (0.06, 0), (0.12, -14), (0.16, 0), (0.24, -14), (0.28, 0),
                                (0.36, -14), (0.40, 0), (0.48, -14), (0.52, 0))
            let s = StoryTrack((0, 1), (0.06, 1), (0.12, 0.94), (0.16, 1), (0.24, 0.94), (0.28, 1),
                               (0.36, 0.94), (0.40, 1), (0.48, 0.94), (0.52, 1.08), (0.58, 1))
            let o = StoryTrack((0, 0), (0.04, 0), (0.06, 1), (0.9, 1), (1, 0))
            let co = StoryTrack((0, 0), (0.52, 0), (0.6, 1), (0.9, 1), (1, 0))
            ForEach(0..<3, id: \.self) { i in
                let start = 0.16 + 0.12 * Double(i)
                let a = StoryTrack((0, 0), (start, 0), (start + 0.03, 1), (0.86, 1), (0.96, 0))
                Capsule()
                    .fill(MMColor.accent)
                    .frame(width: 40, height: 6)
                    .scaleEffect(x: min(1, a(p) * 1.5), y: 1, anchor: .trailing)
                    .opacity(a(p))
                    .offset(x: 256 - CGFloat(i) * 56, y: 428)
            }
            VStack(alignment: .leading, spacing: 0) {
                word("Shrimped", size: 34, color: MMColor.ink900, period: false)
                word("home", size: 34)
            }
            .opacity(co(p))
            .offset(x: 150, y: 330)
            mark(96)
                .scaleEffect(s(p), anchor: .bottom)
                .opacity(o(p))
                .offset(x: 236 + dx(p), y: 326 + dy(p))
        }
    }
}

/// A sweat drop for Round six.
private struct StoryDrop: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.maxX + rect.width * 0.4, y: rect.maxY * 0.85))
        p.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.minX - rect.width * 0.4, y: rect.maxY * 0.85))
        p.closeSubpath()
        return p
    }
}

// MARK: - Video export

enum StoryVideoError: Error { case writer }

@MainActor
enum StoryVideoExporter {
    static let fps: Int32 = 30

    /// Renders the loop (two passes, three for the short bow) to an H.264 1080×1920 MP4 in tmp.
    static func export(move: StoryMove, content: StoryContent, showNames: Bool) async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mat-monkey-story-\(UUID().uuidString)")
            .appendingPathExtension("mp4")
        let width = Int(StoryCard.size.width * 3), height = Int(StoryCard.size.height * 3)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 10_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        guard writer.canAdd(input) else { throw StoryVideoError.writer }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? StoryVideoError.writer }
        writer.startSession(atSourceTime: .zero)

        do {
            let loops: Double = move.duration < 3 ? 3 : 2
            let frames = Int((move.duration * loops * Double(fps)).rounded())
            for frame in 0..<frames {
                try Task.checkCancellation()
                let seconds = Double(frame) / Double(fps)
                let phase = (seconds / move.duration).truncatingRemainder(dividingBy: 1)
                let renderer = ImageRenderer(content: StoryCard(move: move, content: content, showNames: showNames, phase: phase))
                renderer.scale = 3
                renderer.proposedSize = ProposedViewSize(StoryCard.size)
                guard let image = renderer.cgImage, let pool = adaptor.pixelBufferPool,
                      let buffer = pixelBuffer(from: image, pool: pool) else { throw StoryVideoError.writer }
                while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 4_000_000) }
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps)) else {
                    throw writer.error ?? StoryVideoError.writer
                }
                if frame % 4 == 0 { await Task.yield() }
            }
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? StoryVideoError.writer }
        return url
    }

    private static func pixelBuffer(from image: CGImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let buffer = out else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return buffer
    }

    /// Adds the video to Photos (add-only access).
    static func saveToPhotos(_ url: URL) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Instagram Stories

/// Instagram's documented Stories handoff: the video goes on the pasteboard and
/// `instagram-stories://share` opens the composer. Needs `FacebookAppID` in Info.plist
/// and `instagram-stories` in LSApplicationQueriesSchemes; without either, or without
/// Instagram installed, callers fall back to the system share sheet.
enum InstagramStories {
    static let videoKey = "com.instagram.sharedSticker.backgroundVideo"

    static var appID: String? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "FacebookAppID") as? String,
              !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return id
    }

    @MainActor
    static func share(video: URL) async -> Bool {
        guard let appID, let url = URL(string: "instagram-stories://share?source_application=\(appID)"),
              UIApplication.shared.canOpenURL(url),
              let data = try? Data(contentsOf: video) else { return false }
        UIPasteboard.general.setItems([[videoKey: data]], options: [.expirationDate: Date().addingTimeInterval(5 * 60)])
        return await UIApplication.shared.open(url)
    }
}

// MARK: - Share sheet

private struct StoryFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct StoryActivityView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Live preview of the story at half size. Reduce Motion holds the settled pose.
private struct StoryPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let move: StoryMove
    let content: StoryContent
    let showNames: Bool
    @State private var start = Date()

    var body: some View {
        Group {
            if reduceMotion {
                card(phase: move.restPhase)
            } else {
                TimelineView(.animation) { context in
                    let elapsed = max(0, context.date.timeIntervalSince(start))
                    card(phase: (elapsed / move.duration).truncatingRemainder(dividingBy: 1))
                }
            }
        }
        .frame(width: StoryCard.size.width / 2, height: StoryCard.size.height / 2)
        .clipShape(RoundedRectangle(cornerRadius: MMRadius.lg, style: .continuous))
        .mmShadowCard()
        .onChange(of: move) { _, _ in start = Date() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Story preview, \(move.title)")
    }

    private func card(phase: Double) -> some View {
        StoryCard(move: move, content: content, showNames: showNames, phase: phase)
            .scaleEffect(0.5, anchor: .topLeading)
            .frame(width: StoryCard.size.width / 2, height: StoryCard.size.height / 2, alignment: .topLeading)
    }
}

/// "Share to your story" for participants of a published memory.
struct StoryShareModifier: ViewModifier {
    @Environment(AppModel.self) private var mm
    @Environment(\.allowsSamplePhotos) private var allowsSamplePhotos
    let post: Post
    @Binding var isPresented: Bool

    private enum Action { case instagram, save }

    @State private var move: StoryMove = .ossBow
    @State private var showNames = true
    @State private var photo: UIImage?
    @State private var working: Action?
    @State private var shareFile: StoryFile?

    func body(content: Content) -> some View {
        let story = StoryContent(post: post, mm: mm, photo: photo)
        let moves = StoryMove.available(hasPartner: story.partnerName != nil)
        return content.mmSheet(isPresented: $isPresented,
                               title: "Share to your story",
                               description: "The Silverback hops on your photo. Pick its move.") {
            VStack(alignment: .leading, spacing: MMSpace.s6) {
                StoryPreview(move: move, content: story, showNames: showNames)
                    .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: MMSpace.s4) {
                    Text("Monkey move").mmText(.overline, .semibold).foregroundStyle(MMColor.textTertiary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: MMSpace.s4), count: 3), spacing: MMSpace.s4) {
                        ForEach(moves) { option in
                            MMTag(option.title, selected: move == option) {
                                withAnimation(MMMotion.easeOut(MMMotion.fast)) { move = option }
                            }
                            .frame(maxWidth: .infinity, minHeight: MMLayout.tapTarget)
                            .accessibilityAddTraits(move == option ? .isSelected : [])
                            .accessibilityIdentifier("story-move-\(option.rawValue)")
                        }
                    }
                }

                MMSwitch(isOn: $showNames, label: "Show who trained", description: "First names and gym only")
            }
            .disabled(working != nil)
            .task(id: post.gallery.first) {
                photo = await StoryContent.loadPhoto(for: post, allowsSamplePhotos: allowsSamplePhotos)
            }
            .onChange(of: isPresented) { _, open in
                if open, !moves.contains(move) { move = .ossBow }
            }
            .sheet(item: $shareFile) { file in
                StoryActivityView(url: file.url)
                    .presentationDetents([.medium, .large])
            }
        } actions: {
            VStack(spacing: MMSpace.s3) {
                MMButton(working == .instagram ? "Making your story…" : "Share to Instagram story",
                         iconLeft: "share-2", fullWidth: true) { run(.instagram, story: story) }
                    .accessibilityIdentifier("story-share-instagram")
                MMButton(working == .save ? "Saving…" : "Save video", variant: .ghost, fullWidth: true) {
                    run(.save, story: story)
                }
                .accessibilityIdentifier("story-save-video")
            }
            .disabled(working != nil)
        }
    }

    private func run(_ action: Action, story: StoryContent) {
        guard working == nil else { return }
        let move = move, showNames = showNames
        working = action
        Task { @MainActor in
            defer { working = nil }
            do {
                let url = try await StoryVideoExporter.export(move: move, content: story, showNames: showNames)
                switch action {
                case .instagram:
                    if await InstagramStories.share(video: url) {
                        isPresented = false
                    } else {
                        shareFile = StoryFile(url: url)
                    }
                case .save:
                    if await StoryVideoExporter.saveToPhotos(url) {
                        isPresented = false
                        mm.showToast("Saved to Photos. Go post it.", .success)
                    } else {
                        mm.showToast("Allow Photos access in Settings to save your story.", .danger)
                    }
                }
            } catch {
                mm.showToast("Couldn't make your story. Try again.", .danger)
            }
        }
    }
}
