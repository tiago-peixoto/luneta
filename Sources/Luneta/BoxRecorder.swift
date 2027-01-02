import AppKit
import AVFoundation
import LunetaCore
import ScreenCaptureKit

@MainActor
final class BoxRecorder: NSObject, SCStreamDelegate, SCRecordingOutputDelegate {
    nonisolated static let limit = 15
    static var drafts: URL { FileManager.default.temporaryDirectory.appending(path: "LunetaRecordings") }

    let folder: URL
    private(set) var stopped = false
    private(set) var discarded = false
    private var captureError: Error?
    private let end = AsyncStream<Void>.makeStream()
    private let fileClosed = AsyncStream<Void>.makeStream()

    init(root: URL = BoxRecorder.drafts) {
        folder = root.appending(path: UUID().uuidString)
    }

    func stop() {
        stopped = true
        end.continuation.finish()
    }

    func discard() {
        discarded = true
        stop()
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            captureError = error
            stop()
        }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in
            fileClosed.continuation.finish()
            stop()
        }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in
            captureError = error
            fileClosed.continuation.finish()
            stop()
        }
    }

    static func configuration(box: CGRect, display: CGRect, scale: CGFloat, cursor: Bool) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: box.minX - display.minX, y: display.maxY - box.maxY,
                                   width: box.width, height: box.height)
        config.width = Int((box.width * scale).rounded())
        config.height = Int((box.height * scale).rounded())
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = cursor
        config.showMouseClicks = cursor
        config.capturesAudio = false
        config.captureMicrophone = false
        // The closest pair and the last three images may all still hold a surface when the next frame arrives.
        config.queueDepth = 7
        return config
    }

    func record(box: CGRect, screen: NSScreen, started: () -> Void, ended: () -> Void) async throws -> RecordingPreview? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard !stopped else { return nil }
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        guard let display = content.displays.first(where: { $0.displayID == displayID }),
              let app = content.applications.first(where: { $0.processID == getpid() }) else {
            throw ScreenCapture.Failure(errorDescription: "The selected screen or Luneta is no longer available.")
        }
        let filter = SCContentFilter(display: display, excludingApplications: [app], exceptingWindows: [])
        let scale = CGFloat(filter.pointPixelScale)
        let video = Self.configuration(box: box, display: screen.frame, scale: scale, cursor: true)
        let comparison = Self.configuration(box: box, display: screen.frame, scale: scale, cursor: false)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let size = Annotation.ImageSize(width: video.width, height: video.height, pixelsPerPoint: Double(scale))
        let samples = RecordingSamples(folder: folder, size: size)
        let visible = RecordingSamples.Output(samples, cursor: true)
        let clean = RecordingSamples.Output(samples, cursor: false)
        defer { withExtendedLifetime((visible, clean)) {} }

        let movie = SCStream(filter: filter, configuration: video, delegate: self)
        let reference = SCStream(filter: filter, configuration: comparison, delegate: self)
        try movie.addStreamOutput(visible, type: .screen, sampleHandlerQueue: samples.queue)
        try reference.addStreamOutput(clean, type: .screen, sampleHandlerQueue: samples.queue)
        let file = SCRecordingOutputConfiguration()
        file.outputURL = samples.videoURL
        file.outputFileType = .mp4
        file.videoCodecType = .h264
        let output = SCRecordingOutput(configuration: file, delegate: self)
        try movie.addRecordingOutput(output)

        try await reference.startCapture()
        guard !stopped else {
            try? await reference.stopCapture()
            return nil
        }
        do {
            try await movie.startCapture()
        } catch {
            try? await reference.stopCapture()
            throw error
        }
        started()
        await waitForStop()
        // An external stop may have already ended either stream. The file can still be playable.
        try? await movie.stopCapture()
        try? await reference.stopCapture()
        ended()
        let timeout = Task {
            try await Task.sleep(for: .seconds(5))
            fileClosed.continuation.finish()
        }
        for await _ in fileClosed.stream {}
        timeout.cancel()
        guard !discarded else { return nil }
        do {
            let duration = try await Self.videoDuration(at: samples.videoURL)
            return try await samples.finish(durationTenths: duration)
        } catch {
            throw captureError ?? error
        }
    }

    func waitForStop(limit: Duration = .seconds(BoxRecorder.limit)) async {
        let timer = Task {
            try await Task.sleep(for: limit)
            stop()
        }
        for await _ in end.stream {}
        timer.cancel()
    }

    static func videoDuration(at url: URL) async throws -> Int {
        let asset = AVURLAsset(url: url)
        let (playable, duration) = try await asset.load(.isPlayable, .duration)
        guard playable, duration.seconds.isFinite, duration.seconds > 0 else {
            throw ScreenCapture.Failure(errorDescription: "The recording could not be played.")
        }
        // The stop request and the encoder's last frame can fall on opposite sides of the deadline.
        if duration.seconds > Double(limit) {
            guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
                throw CocoaError(.fileWriteUnknown)
            }
            export.timeRange = CMTimeRange(start: .zero, duration: CMTime(value: Int64(limit), timescale: 1))
            let trimmed = url.deletingLastPathComponent().appending(path: "trimmed.mp4")
            try await export.export(to: trimmed, as: .mp4)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: trimmed)
            return limit * 10
        }
        return max(1, Int((duration.seconds * 10).rounded()))
    }
}
