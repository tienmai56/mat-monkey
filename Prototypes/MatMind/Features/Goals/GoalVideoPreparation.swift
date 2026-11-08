import AVFoundation

/// Prepares a private copy for goal notes. The original in Photos is never changed.
@MainActor
enum GoalVideoPreparation {
    enum Failure: LocalizedError {
        case unreadable, tooLarge

        var errorDescription: String? {
            switch self {
            case .unreadable: "That video couldn't be prepared. Try another video."
            case .tooLarge: "This video is still too large. Trim it in Photos and try again."
            }
        }
    }

    static func prepare(
        _ source: GoalVideoFile,
        maximumBytes: Int? = nil,
        targetBytes: Int = 45 * 1024 * 1024,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> GoalVideoFile {
        try Task.checkCancellation()
        let maximumBytes = maximumBytes ?? AppModel.goalVideoSizeLimit
        let originalBytes = try size(of: source.url)
        guard originalBytes > 0 else { throw Failure.unreadable }
        // Avoid quality loss and unnecessary processing for files that already fit.
        if originalBytes <= maximumBytes { return source }

        let asset = AVURLAsset(url: source.url)
        let duration = try await asset.load(.duration)
        guard duration.seconds.isFinite, duration.seconds > 0,
              let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw Failure.unreadable
        }
        let naturalSize = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let frameRate = try await track.load(.nominalFrameRate)
        let bounds = CGRect(origin: .zero, size: naturalSize).applying(transform)
        guard bounds.width > 0, bounds.height > 0 else { throw Failure.unreadable }

        let attempts: [(String, CGFloat)] = [(AVAssetExportPreset1920x1080, 1080), (AVAssetExportPreset1280x720, 720)]
        for (index, attempt) in attempts.enumerated() {
            try Task.checkCancellation()
            guard let session = AVAssetExportSession(asset: asset, presetName: attempt.0),
                  session.supportedFileTypes.contains(.mp4) else { continue }
            let output = GoalVideoFile(url: FileManager.default.temporaryDirectory
                .appendingPathComponent("goal-prepared-\(UUID().uuidString).mp4"))
            session.outputURL = output.url
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = true
            session.fileLengthLimit = Int64(min(targetBytes, maximumBytes))
            session.metadata = []

            // Normalize rotation, preserve aspect ratio, and never upscale a small source.
            let scale = min(1, attempt.1 / min(bounds.width, bounds.height),
                            attempt.1 * 16 / 9 / max(bounds.width, bounds.height))
            let composition = AVMutableVideoComposition()
            composition.renderSize = CGSize(width: max(2, floor(bounds.width * scale / 2) * 2),
                                            height: max(2, floor(bounds.height * scale / 2) * 2))
            composition.frameDuration = CMTime(seconds: 1 / Double(min(frameRate > 0 ? frameRate : 30, 30)),
                                               preferredTimescale: 60000)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
            layer.setTransform(transform.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
                .concatenating(CGAffineTransform(scaleX: scale, y: scale)), at: .zero)
            instruction.layerInstructions = [layer]
            composition.instructions = [instruction]
            // Use SDR for reliable playback of iPhone HDR recordings on shared goals.
            composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
            composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
            session.videoComposition = composition

            let export = Export(session)
            let monitor = Task { @MainActor in
                while !Task.isCancelled {
                    progress((Double(index) + Double(session.progress)) / Double(attempts.count))
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { break }
                }
            }
            defer { monitor.cancel() }
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                await session.export()
            } onCancel: {
                export.cancel()
            }
            monitor.cancel()
            try Task.checkCancellation()
            guard session.status == .completed,
                  let bytes = try? size(of: output.url), bytes > 0, bytes <= maximumBytes else { continue }
            // A size-limited export must contain the whole clip, never a truncated success.
            let exportedDuration = try await AVURLAsset(url: output.url).load(.duration)
            try Task.checkCancellation()
            guard abs(exportedDuration.seconds - duration.seconds) < 0.1 else { continue }
            progress(1)
            return output
        }
        throw Failure.tooLarge
    }

    private static func size(of url: URL) throws -> Int {
        try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    }

    /// AVFoundation supports cancelling an export from another queue.
    private final class Export: @unchecked Sendable {
        let session: AVAssetExportSession
        init(_ session: AVAssetExportSession) { self.session = session }
        func cancel() { session.cancelExport() }
    }
}
