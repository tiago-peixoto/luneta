import AVFoundation
import LunetaCore
import ScreenCaptureKit
import VideoToolbox

struct RecordingPreview: Sendable {
    let draft: RecordingDraft
    let repeats: Int
}

extension Recording {
    var summary: String {
        let duration = "\(durationTenths / 10).\(durationTenths % 10) s"
        return "\(duration) · \(frames.count) \(frames.count == 1 ? "frame" : "frames")"
    }
}

/// Both outputs and finalization run on the same serial queue. Only the finished draft crosses back to the main actor.
final class RecordingSamples: @unchecked Sendable {
    let videoURL: URL
    let queue = DispatchQueue(label: "dev.luneta.recording", qos: .userInitiated)
    private let frames: RecordingFrames
    private let scale: Double
    private var firstTime: Double?
    private var visible: Sample?
    private var clean: Sample?
    private var candidate: (tick: Int, visible: Sample, clean: Sample)?
    private var lastTick = -1
    private var failure: Error?
    private var finished = false

    private struct Sample {
        let time: Double
        let image: CGImage
    }

    init(folder: URL, size: Annotation.ImageSize) {
        scale = size.pixelsPerPoint
        frames = RecordingFrames(folder: folder, size: size)
        videoURL = frames.videoURL
    }

    final class Output: NSObject, SCStreamOutput {
        let samples: RecordingSamples
        let cursor: Bool

        init(_ samples: RecordingSamples, cursor: Bool) {
            self.samples = samples
            self.cursor = cursor
        }

        func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen,
                  let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
                              as? [[SCStreamFrameInfo: Any]])?.first,
                  let raw = info[.status] as? Int, let status = SCFrameStatus(rawValue: raw),
                  let time = info[.displayTime] as? UInt64 else { return }
            let seconds = CMClockMakeHostTimeFromSystemUnits(time).seconds
            if status == .idle {
                samples.receive(nil, cursor: cursor, time: seconds)
            } else if status == .complete || status == .started, let pixels = buffer.imageBuffer {
                var image: CGImage?
                guard VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &image) == noErr,
                      let image else { return }
                samples.receive(image, cursor: cursor, time: seconds)
            }
        }
    }

    // Idle means the previous pixels still apply. The two streams can deliver the same refresh in either order.
    func receive(_ image: CGImage?, cursor: Bool, time: Double) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !finished, failure == nil, time.isFinite,
              let image = image ?? (cursor ? visible : clean)?.image else { return }
        let sample = Sample(time: time, image: image)
        if cursor {
            visible = sample
            if firstTime == nil { firstTime = time }
        } else {
            clean = sample
        }
        guard let firstTime, let visible, let clean else { return }
        let elapsed = visible.time - firstTime
        guard elapsed >= 0, elapsed < Double(BoxRecorder.limit) else { return }
        let tick = min(Int(elapsed * 10 + 0.000001), BoxRecorder.limit * 10 - 1)
        guard tick > lastTick else { return }
        if let candidate, tick != candidate.tick { appendCandidate() }

        // A pointer-only refresh may have no clean counterpart. Keep the last clean pixels
        // unless a closer match arrives, and never pair with a future change more than a frame away.
        let distance = abs(visible.time - clean.time)
        if clean.time - visible.time > 1.0 / 30 + 0.001 { return }
        if let candidate, abs(candidate.visible.time - candidate.clean.time) <= distance { return }
        candidate = (tick, visible, clean)
        if distance == 0 { appendCandidate() }
    }

    private func appendCandidate() {
        guard let candidate else { return }
        self.candidate = nil
        do {
            try frames.append(at: candidate.tick, withoutCursor: candidate.clean.image, withCursor: candidate.visible.image)
            lastTick = candidate.tick
        } catch {
            failure = error
        }
    }

    func finish(durationTenths: Int) async throws -> RecordingPreview {
        let result: RecordingPreview? = try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                finished = true
                appendCandidate()
                continuation.resume(with: Result {
                    if let failure { throw failure }
                    guard lastTick >= 0 else { return nil }
                    let draft = try frames.finish(durationTenths: max(lastTick, durationTenths))
                    return RecordingPreview(draft: draft, repeats: frames.repeats)
                })
            }
        }
        if let result { return result }

        // macOS can stop capture after the encoder writes a frame but before both streams deliver it.
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: videoURL))
        let first = try await generator.image(at: .zero).image
        let size = Annotation.ImageSize(width: first.width, height: first.height, pixelsPerPoint: scale)
        let fallback = RecordingFrames(folder: videoURL.deletingLastPathComponent(), size: size)
        try fallback.append(at: 0, withoutCursor: first, withCursor: first)
        return RecordingPreview(draft: try fallback.finish(durationTenths: durationTenths), repeats: 0)
    }
}
