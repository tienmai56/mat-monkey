import AVFoundation
import XCTest
@testable import IntentionalTrainingNotes

@MainActor
final class GoalVideoPreparationTests: XCTestCase {
    func testThumbnailLoadsPickedAndSavedVideoWithPortraitOrientation() async throws {
        let source = try await movie()
        let picked = GoalVideoDraft(file: source)
        let saved = GoalVideoDraft(stored: source.url.path)
        for draft in [picked, saved] {
            let image = try await GoalVideoThumbnail.image(at: XCTUnwrap(draft.url))
            XCTAssertGreaterThan(image.size.width, 0)
            XCTAssertGreaterThan(image.size.height, image.size.width)
            XCTAssertLessThanOrEqual(image.size.height, 240)
        }
    }

    func testThumbnailRejectsMissingVideo() async {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        do {
            _ = try await GoalVideoThumbnail.image(at: missing)
            XCTFail("Missing video must use the play placeholder")
        } catch {
            // The thumbnail view keeps the play affordance when extraction fails.
        }
    }

    func testSmallVideoKeepsOriginalWithoutReencoding() async throws {
        let source = try await movie()
        let prepared = try await GoalVideoPreparation.prepare(source) { _ in }
        XCTAssertTrue(prepared === source)
    }

    func testOversizedVideoIsCompressedInFullWithPortraitAndFrameRatePreserved() async throws {
        let source = try await movie(padded: true)
        let originalSize = try source.url.resourceValues(forKeys: [.fileSizeKey]).fileSize!
        XCTAssertGreaterThan(originalSize, AppModel.goalVideoSizeLimit)
        var progress: [Double] = []
        let prepared = try await GoalVideoPreparation.prepare(source) { progress.append($0) }
        XCTAssertFalse(prepared === source)
        XCTAssertEqual(prepared.url.pathExtension, "mp4")
        let size = try prepared.url.resourceValues(forKeys: [.fileSizeKey]).fileSize!
        XCTAssertGreaterThan(size, 0)
        XCTAssertLessThanOrEqual(size, AppModel.goalVideoSizeLimit)
        let asset = AVURLAsset(url: prepared.url)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, 2, accuracy: 0.1)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let dimensions = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let displayed = CGRect(origin: .zero, size: dimensions).applying(transform)
        XCTAssertGreaterThan(displayed.height, displayed.width)
        XCTAssertLessThanOrEqual(displayed.height, 640)
        let fps = try await track.load(.nominalFrameRate)
        XCTAssertLessThanOrEqual(fps, 30.01)
        XCTAssertEqual(progress.last, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.url.path))
    }

    func testImpossibleSizeFailsAndRemovesPartialExports() async throws {
        let source = try await movie(padded: true)
        let before = try exportedFiles()
        do {
            _ = try await GoalVideoPreparation.prepare(source, maximumBytes: 1024, targetBytes: 512) { _ in }
            XCTFail("An incomplete or oversized export must never be attached")
        } catch let failure as GoalVideoPreparation.Failure {
            guard case .tooLarge = failure else { return XCTFail("Unexpected failure: \(failure)") }
        }
        XCTAssertEqual(try exportedFiles(), before)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.url.path))
    }

    func testCancellationDuringExportDoesNotAttachOrLeaveTemporaryFiles() async throws {
        let source = try await movie(padded: true)
        let before = try exportedFiles()
        var operation: Task<GoalVideoFile, Error>?
        operation = Task { @MainActor in
            try await GoalVideoPreparation.prepare(source) { _ in operation?.cancel() }
        }
        do {
            _ = try await operation!.value
            XCTFail("Cancelled preparation must not return a file")
        } catch is CancellationError {
            // Expected, including when cancellation races with export completion.
        }
        XCTAssertEqual(try exportedFiles(), before)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.url.path))
    }

    private func exportedFiles() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
            .filter { $0.hasPrefix("goal-prepared-") })
    }

    /// A two-second, 60 fps portrait movie. Sparse padding exercises the actual 50 MB gate.
    private func movie(padded: Bool = false) async throws -> GoalVideoFile {
        let source = GoalVideoFile(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("goal-test-\(UUID().uuidString).mov"))
        let writer = try AVAssetWriter(outputURL: source.url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 640, AVVideoHeightKey: 360
        ])
        input.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 640, kCVPixelBufferHeightKey as String: 360
            ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var pixelBuffer: CVPixelBuffer?
        let pool = try XCTUnwrap(adaptor.pixelBufferPool)
        XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer), kCVReturnSuccess)
        let buffer = try XCTUnwrap(pixelBuffer)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer), 100, CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let deadline = Date().addingTimeInterval(30)
        for frame in 0..<120 {
            while !input.isReadyForMoreMediaData {
                if let error = writer.error { throw error }
                guard Date() < deadline else { throw GoalVideoPreparation.Failure.unreadable }
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 60)))
        }
        writer.endSession(atSourceTime: CMTime(value: 2, timescale: 1))
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
        XCTAssertEqual(writer.status, .completed)
        if padded {
            let handle = try FileHandle(forWritingTo: source.url)
            defer { try? handle.close() }
            try handle.truncate(atOffset: UInt64(51 * 1024 * 1024))
        }
        return source
    }
}
