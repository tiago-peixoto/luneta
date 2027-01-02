import AppKit
import AVFoundation
import LunetaCore
import ScreenCaptureKit
import Testing
@testable import Luneta

@MainActor
struct BoxRecordingTests {
    private let bounds = CGRect(x: -5000, y: -5000, width: 720, height: 600)
    private let fixture = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../docs/media/workflow.mp4").standardized
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func bothStreamsCropTheSameBoxAndOnlyVideoHasThePointerAndClickRings() {
        let box = CGRect(x: -4900, y: -4800, width: 300, height: 150)
        for cursor in [true, false] {
            let config = BoxRecorder.configuration(box: box, display: bounds, scale: 2, cursor: cursor)
            #expect(config.sourceRect == CGRect(x: 100, y: 250, width: 300, height: 150))
            #expect(config.width == 600 && config.height == 300)
            #expect(config.pixelFormat == kCVPixelFormatType_32BGRA)
            #expect(config.showsCursor == cursor)
            #expect(config.showMouseClicks == cursor)
            #expect(!config.capturesAudio && !config.captureMicrophone)
            #expect(config.minimumFrameInterval == CMTime(value: 1, timescale: 30))
        }
    }

    @Test func controlsStayOutsideTheBoxAndLeaveInputWithTheOtherApp() {
        let other = bounds.offsetBy(dx: -720, dy: 0)
        for box in [bounds, CGRect(x: -4900, y: -4800, width: 300, height: 150),
                    CGRect(x: -5000, y: -5000, width: 500, height: 200),
                    CGRect(x: -5000, y: -5000, width: 300, height: 600)] {
            let controls = RecordingOverlay(box: box, display: bounds, bounds: bounds, otherScreens: [other], shortcut: true, stop: {}, discard: {})
            #expect(controls.outline.ignoresMouseEvents)
            #expect(controls.outline.frame == box.insetBy(dx: -3, dy: -3).intersection(bounds))
            #expect(controls.controls.styleMask.contains(.nonactivatingPanel))
            #expect(!controls.controls.canBecomeKey)
            #expect(!controls.controls.hidesOnDeactivate)
            #expect(!controls.controls.canHide && !controls.outline.canHide)
            #expect(!controls.controls.frame.intersects(box))
            #expect((box == bounds ? other : bounds).contains(controls.controls.frame))
        }
    }

    @Test func externalStopBeforeFirstPairStillOffersAPlayableVideoForReview() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let samples = RecordingSamples(folder: root, size: .init(width: 1200, height: 900, pixelsPerPoint: 1))
        try FileManager.default.copyItem(at: fixture, to: samples.videoURL)
        let duration = try await BoxRecorder.videoDuration(at: samples.videoURL)
        let preview = try await samples.finish(durationTenths: duration)
        #expect(preview.draft.recording.frames.map(\.tenths) == [0])
        #expect(preview.repeats == 0)
    }

    @Test func videoEndsAtFifteenSecondsEvenIfTheEncoderRunsLate() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let asset = AVURLAsset(url: fixture)
        let duration = try await asset.load(.duration)
        try #require(duration.seconds > 0)
        let composition = AVMutableComposition()
        var end = CMTime.zero
        while end.seconds <= Double(BoxRecorder.limit) {
            try await composition.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: asset, at: end)
            end = end + duration
        }
        let export = try #require(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        let video = root.appending(path: "late.mp4")
        try await export.export(to: video, as: .mp4)
        let tenths = try await BoxRecorder.videoDuration(at: video)
        #expect(tenths == 150)
        let trimmed = AVURLAsset(url: video)
        let length = try await trimmed.load(.duration)
        #expect(length.seconds == 15)
        #expect(try await trimmed.load(.isPlayable))
    }

    @Test func shortcutAndLimitStopWithoutDiscarding() async {
        let model = AppModel()
        let recorder = BoxRecorder(root: root)
        model.beginRecording(recorder)
        model.toggleAnnotating()
        #expect(recorder.stopped && !recorder.discarded)
        #expect(model.isRecording && model.isAnnotating)
        model.endRecording()
        #expect(!model.isRecording && model.isAnnotating)
        #expect(BoxRecorder.limit == 15)
        let timed = BoxRecorder(root: root)
        await timed.waitForStop(limit: .zero)
        #expect(timed.stopped && !timed.discarded)
    }

    @Test(arguments: ["Discard", "Stop"])
    func controlBarEndsTheRecording(action: String) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = BoxRecorder(root: root)
        let model = AppModel()
        model.beginRecording(recorder)
        let bar = RecordingBar(shortcut: true, stop: recorder.stop, discard: recorder.discard)
        try FileManager.default.createDirectory(at: recorder.folder, withIntermediateDirectories: true)
        try Data([1]).write(to: recorder.folder.appending(path: "recording.mp4"))
        try press(action, in: bar)
        #expect(recorder.stopped)
        #expect(recorder.discarded == (action == "Discard"))
        model.endRecording()
        #expect(!FileManager.default.fileExists(atPath: recorder.folder.path))
        #expect(model.session.annotations.isEmpty)
    }

    @Test func displayTimePairsEitherArrivalOrderAndIdleReusesThePreviousPixels() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let samples = RecordingSamples(folder: root, size: .init(width: 240, height: 140, pixelsPerPoint: 1))
        let first = try example(0)
        let next = try example(1)
        let moved = try example(2)
        samples.queue.sync {
            samples.receive(first, cursor: false, time: 30)
            samples.receive(next, cursor: true, time: 30)
            samples.receive(moved, cursor: true, time: 30.02)
            samples.receive(nil, cursor: false, time: 30.12)
            samples.receive(moved, cursor: true, time: 30.12)
            samples.receive(moved, cursor: true, time: 30.25)
            samples.receive(next, cursor: false, time: 30.25)
            samples.receive(first, cursor: false, time: 30.42)
            samples.receive(first, cursor: true, time: 30.43)
            samples.receive(moved, cursor: true, time: 30.6)
            samples.receive(first, cursor: true, time: 45)
        }
        let preview = try await samples.finish(durationTenths: 150)
        let frames = preview.draft.recording.frames
        #expect(frames.map(\.tenths) == [0, 2, 4])
        #expect(preview.repeats == 2)
        let png = try #require(NSBitmapImageRep(data: try Data(contentsOf: frames[0].url)))
        let saved = try #require(png.colorAt(x: 64, y: 124)?.usingColorSpace(.deviceRGB))
        let clean = try #require(NSBitmapImageRep(cgImage: first).colorAt(x: 64, y: 124)?.usingColorSpace(.deviceRGB))
        #expect(clean.redComponent > 0.8)
        #expect(saved.redComponent < 0.3)
    }

    @Test func cleanChangeArrivingFirstKeepsTheChangedPicture() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let samples = RecordingSamples(folder: root, size: .init(width: 240, height: 140, pixelsPerPoint: 1))
        let before = try example(0), after = try example(1)
        let beforePointer = try example(0, pointer: true), afterPointer = try example(1, pointer: true)
        samples.queue.sync {
            samples.receive(before, cursor: false, time: 30)
            samples.receive(beforePointer, cursor: true, time: 30)
            for time in [30.1, 30.133, 30.167] { samples.receive(beforePointer, cursor: true, time: time) }
            samples.receive(after, cursor: false, time: 30.2)
            samples.receive(afterPointer, cursor: true, time: 30.2)
        }
        let frames = try await samples.finish(durationTenths: 3).draft.recording.frames
        #expect(frames.map(\.tenths) == [0, 2])
        // The bar under the circles reaches x 64 only after the change.
        let bars = try frames.map { frame in
            let png = try #require(NSBitmapImageRep(data: try Data(contentsOf: frame.url)))
            return try #require(png.colorAt(x: 64, y: 124)?.usingColorSpace(.deviceRGB)).redComponent
        }
        try #require(bars.count == 2)
        #expect(bars[0] > 0.8)
        #expect(bars[1] < 0.3)
    }

    @Test(arguments: [1, 2])
    func lateVisibleStreamKeepsEveryChange(lag: Int) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let samples = RecordingSamples(folder: root, size: .init(width: 240, height: 140, pixelsPerPoint: 1))
        let clean = try (0..<3).map { try example($0) }
        let pointer = try (0..<3).map { try example($0, pointer: true) }
        func state(_ refresh: Int) -> Int { min(refresh / 4, 2) }
        func time(_ refresh: Int) -> Double { 30 + Double(refresh) / 30 }
        samples.queue.sync {
            for refresh in 0..<lag { samples.receive(clean[state(refresh)], cursor: false, time: time(refresh)) }
            for refresh in 0...12 {
                samples.receive(clean[state(refresh + lag)], cursor: false, time: time(refresh + lag))
                samples.receive(pointer[state(refresh)], cursor: true, time: time(refresh))
            }
        }
        let frames = try await samples.finish(durationTenths: 4).draft.recording.frames
        // The pictures change at 0.133 and 0.267 seconds, so the next tenths show them first.
        #expect(frames.map(\.tenths) == [0, 2, 3])
        let bars = try frames.map { frame in
            let png = try #require(NSBitmapImageRep(data: try Data(contentsOf: frame.url)))
            return try [64, 90].map { try #require(png.colorAt(x: $0, y: 124)?.usingColorSpace(.deviceRGB)).redComponent < 0.3 }
        }
        #expect(bars == [[false, false], [true, false], [true, true]])
    }

    @Test func movedCardSelectsAndRecordsOnItsNewScreen() throws {
        let old = OffscreenScreen(bounds)
        let frame = CGRect(x: -5900, y: -5000, width: 600, height: 500)
        let new = OffscreenScreen(frame, visible: CGRect(x: -5900, y: -4920, width: 600, height: 390))
        var selected: (box: CGRect, screen: NSScreen)?
        var recorded: (comment: String, box: CGRect, screen: NSScreen)?
        let overlay = SelectionOverlay(onSelect: { selected = ($0, $1) }, onRecord: { recorded = ($0, $1, $2) },
                                       onCommit: { _ in }, onCancel: {})
        overlay.screens = { [old] }
        defer { overlay.hide() }
        overlay.show(number: 1)
        let window = try #require(overlay.windows.first)
        let marquee = try #require(window.contentView as? MarqueeView)
        marquee.showComposer(for: CGRect(x: 420, y: 450, width: 260, height: 120))
        marquee.composer?.field.stringValue = "Keep my choice."
        overlay.suspend()
        overlay.screens = { [new] }
        overlay.resume(notice: "Nothing was recorded")

        let kept = try #require(marquee.composer)
        #expect(new.visibleFrame.contains(window.convertToScreen(kept.frame)))
        try press("Record", in: kept)
        #expect(recorded?.comment == "Keep my choice.")
        #expect(recorded?.screen === new)
        #expect(recorded?.box == CGRect(x: -5560, y: -4620, width: 260, height: 120))

        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        marquee.mouseDown(with: try mouse(.leftMouseDown, 40, 170))
        marquee.mouseDragged(with: try mouse(.leftMouseDragged, 240, 270))
        marquee.mouseUp(with: try mouse(.leftMouseUp, 240, 270))
        let box = CGRect(x: -5860, y: -4830, width: 200, height: 100)
        #expect(selected?.box == box)
        #expect(selected?.screen === new)
        let card = try #require(marquee.composer)
        #expect(new.visibleFrame.contains(window.convertToScreen(card.frame)))
        try press("Record", in: card)
        #expect(recorded?.box == box)
        #expect(recorded?.screen === new)
    }

    @Test(arguments: ["Stop", "Fail", "Unplug", "Discard"])
    func onlyDiscardClosesTheCardWhenNothingWasRecorded(ending: String) throws {
        let model = AppModel()
        let screen = OffscreenScreen(bounds)
        model.overlay.screens = { [screen] }
        defer { model.overlay.hide() }
        model.overlay.show(number: 1)
        let window = try #require(model.overlay.windows.first)
        let marquee = try #require(window.contentView as? MarqueeView)
        let box = CGRect(x: 10, y: 250, width: 260, height: 120)
        marquee.showComposer(for: box)
        let editor = try #require(marquee.composer?.field.currentEditor() as? NSTextView)
        editor.insertText("Keep my choice.", replacementRange: NSRange(location: 0, length: 0))
        let recorder = BoxRecorder(root: root)
        model.beginRecording(recorder)
        #expect(!window.isVisible)

        let other = OffscreenScreen(bounds.offsetBy(dx: -900, dy: 0))
        if ending == "Unplug" { model.overlay.screens = { [other] } }
        if ending == "Discard" { recorder.discard() } else { recorder.stop() }
        model.endRecording(failure: ending == "Stop" ? nil : CocoaError(.fileWriteUnknown))

        #expect(!model.isRecording)
        #expect(model.isAnnotating == (ending != "Discard"))
        #expect(window.isVisible == (ending != "Discard"))
        #expect((model.status != nil) == ["Fail", "Unplug"].contains(ending))
        if ending == "Discard" {
            #expect(model.overlay.windows.isEmpty)
            return
        }
        let card = try #require(marquee.composer)
        #expect(window.frame == (ending == "Unplug" ? other : screen).frame)
        #expect(marquee.selection == box)
        #expect(card.field.accessibilityHelp() == "Nothing was recorded")
        model.toggleAnnotating()
        #expect(model.isAnnotating && window.isVisible)
        #expect(marquee.composer === card)
        var text = ""
        marquee.onRecord = { text = $0 }
        try press("Record", in: card)
        #expect(text == "Keep my choice.")
        if ending == "Stop" {
            try press("Cancel", in: card)
        } else if ending == "Fail" {
            model.stopAnnotating()
        } else {
            marquee.showComposer(for: box)
            model.toggleAnnotating()
        }
        #expect(!model.isAnnotating && !window.isVisible)
    }

    @Test(arguments: [true, false])
    func recordPreservesCommentAndOnlySaveCopiesEverySheet(save: Bool) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let model = AppModel()
        model.session.setRoot(root)
        let recorder = BoxRecorder(root: root)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        let marquee = MarqueeView(number: 1, visibleBounds: CGRect(origin: .zero, size: bounds.size), onCommit: { _ in }, onCancel: {})
        window.contentView = marquee
        var text = ""
        marquee.onRecord = { text = $0; model.beginRecording(recorder) }
        marquee.showComposer(for: CGRect(x: 10, y: 250, width: 260, height: 120))
        let card = try #require(marquee.composer)
        card.layoutSubtreeIfNeeded()
        let buttons = card.subviews.compactMap { $0 as? NSButton }
        #expect(buttons.count == 3)
        for a in buttons {
            #expect(card.bounds.contains(a.frame))
            #expect(!buttons.contains { $0 !== a && $0.frame.intersects(a.frame) })
        }
        let editor = try #require(card.field.currentEditor() as? NSTextView)
        editor.insertText("Keep my choice.", replacementRange: NSRange(location: 0, length: 0))
        try press("Record", in: card)
        #expect(text == "Keep my choice.")
        recorder.stop()
        let preview = try makePreview(recorder)
        model.showPreview(preview, comment: text, sources: [], bounds: bounds)
        let review = try #require(model.review?.composer)
        #expect(review.field.stringValue == text)
        #expect(!model.isRecording && model.isAnnotating)
        #expect(!review.subviews.contains { ($0 as? NSButton)?.title == "Record" })
        let scroll = try #require(review.subviews.compactMap { $0 as? NSScrollView }.first)
        #expect(scroll.hasVerticalScroller)
        #expect(scroll.documentView?.subviews.compactMap { $0 as? NSImageView }.count == 7)
        #expect(model.session.annotations.isEmpty)
        try press(save ? "Save" : "Cancel", in: review)
        #expect(!model.isAnnotating && model.review == nil)
        #expect(!FileManager.default.fileExists(atPath: recorder.folder.path))
        if !save {
            #expect(model.session.annotations.isEmpty)
            return
        }
        let annotation = try #require(model.session.annotations.first)
        #expect(annotation.comment == text)
        #expect(annotation.imageURLs.count == 2)
        #expect(annotation.recording?.summary == "4.2 s · 7 frames")
        let still = try model.session.addAnnotation(png: Data([2]))
        let board = NSPasteboard(name: .init("box-\(UUID())"))
        defer { board.releaseGlobally() }
        model.copyImages(model.session.annotations, to: board)
        #expect(model.copyFeedback == .images(3))
        #expect(board.pasteboardItems?.compactMap { $0.string(forType: .fileURL) } == (annotation.imageURLs + [still.imageURL]).map(\.absoluteString))
    }

    @Test func shortcutDuringReviewKeepsTheRecordingAndEditedComment() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let model = AppModel()
        model.session.setRoot(root)
        let recorder = BoxRecorder(root: root)
        model.beginRecording(recorder)
        recorder.stop()
        model.showPreview(try makePreview(recorder), comment: "Before", sources: [], bounds: bounds)
        let review = try #require(model.review)
        defer { review.orderOut(nil) }
        let editor = try #require(review.composer.field.currentEditor() as? NSTextView)
        editor.string = "After"

        model.toggleAnnotating()
        #expect(model.review === review && review.isVisible)
        #expect(model.isAnnotating)
        #expect(FileManager.default.fileExists(atPath: recorder.folder.path))

        try press("Save", in: review.composer)
        #expect(!model.isAnnotating && !review.isVisible)
        let annotation = try #require(model.session.annotations.first)
        #expect(annotation.comment == "After")
        #expect(annotation.recording?.frames.count == 7)
    }

    private func press(_ title: String, in view: NSView) throws {
        let button = try #require(view.subviews.compactMap { $0 as? NSButton }.first { $0.title == title })
        let action = try #require(button.action)
        #expect(NSApplication.shared.sendAction(action, to: button.target, from: button))
    }

    private func makePreview(_ recorder: BoxRecorder) throws -> RecordingPreview {
        try FileManager.default.createDirectory(at: recorder.folder, withIntermediateDirectories: true)
        let frames = RecordingFrames(folder: recorder.folder, size: .init(width: 240, height: 140, pixelsPerPoint: 1))
        for i in 0..<42 {
            try frames.append(at: i, withoutCursor: example(i / 6), withCursor: example(i / 6, pointer: true))
        }
        try Data([1]).write(to: frames.videoURL)
        return RecordingPreview(draft: try frames.finish(durationTenths: 42), repeats: frames.repeats)
    }

    private func example(_ state: Int, pointer: Bool = false) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 240, height: 140, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(Palette.rgb(0xF8F7EF).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 240, height: 140))
        for n in 0..<3 {
            let rect = CGRect(x: 26 + n * 66, y: 42, width: 56, height: 56)
            context.setFillColor(Palette.rgb([0x1E6153, 0xDE9950, 0x8D80AC][n]).cgColor)
            context.fillEllipse(in: rect)
            if n == state % 3 {
                context.setStrokeColor(Palette.rgb(0x273536).cgColor)
                context.setLineWidth(3)
                context.strokeEllipse(in: rect.insetBy(dx: -4, dy: -4))
            }
        }
        context.setFillColor(Palette.rgb(0x273536).cgColor)
        context.fill(CGRect(x: 26, y: 14, width: 26 * (state + 1), height: 4))
        if pointer {
            context.translateBy(x: CGFloat(60 + (state % 3) * 66), y: 65)
            context.addLines(between: [CGPoint.zero, CGPoint(x: 1, y: -22), CGPoint(x: 6, y: -16),
                                       CGPoint(x: 10, y: -25), CGPoint(x: 15, y: -23), CGPoint(x: 11, y: -14),
                                       CGPoint(x: 19, y: -14)])
            context.closePath()
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(1.5)
            context.drawPath(using: .fillStroke)
        }
        return try #require(context.makeImage())
    }
}

private final class OffscreenScreen: NSScreen {
    private let area: CGRect
    private let visible: CGRect

    init(_ area: CGRect, visible: CGRect? = nil) {
        self.area = area
        self.visible = visible ?? area
        super.init()
    }

    override var frame: NSRect { area }
    override var visibleFrame: NSRect { visible }
}
