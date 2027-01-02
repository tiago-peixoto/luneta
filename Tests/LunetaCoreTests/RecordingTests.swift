import Foundation
import ImageIO
import Testing
@testable import LunetaCore

final class RecordingTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private let size = Annotation.ImageSize(width: 200, height: 100, pixelsPerPoint: 2)

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func picture(_ color: Int = 0, size: Annotation.ImageSize? = nil,
                         draw: (CGContext) -> Void = { _ in }) throws -> CGImage {
        let size = size ?? self.size
        let context = try bitmap(width: size.width, height: size.height)
        context.setFillColor(red: CGFloat(color) / 255, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        draw(context)
        return try #require(context.makeImage())
    }

    private func read(_ url: URL) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func red(_ image: CGImage, x: Int, y: Int) throws -> Int {
        let context = try bitmap(width: 1, height: 1)
        context.draw(image, in: CGRect(x: -x, y: -y, width: image.width, height: image.height))
        let data = try #require(context.data)
        return Int(data.load(as: UInt8.self))
    }

    @Test func pointerMovesAndRingsAreIgnoredButSaved() throws {
        let samples = RecordingFrames(folder: folder, size: size)
        let background = try picture()
        for i in 0..<150 {
            let pointer = try picture { $0.fillEllipse(in: CGRect(x: i, y: 20, width: 20, height: 20)) }
            try samples.append(at: i, withoutCursor: background, withCursor: pointer)
        }
        #expect(samples.repeats == 149)
        #expect(samples.frames.map(\.tenths) == [0])
        let first = try read(#require(samples.frames.first).url)
        #expect(try red(first, x: 10, y: 30) == 255)
        #expect(try red(first, x: 140, y: 30) == 0)
    }

    @Test func tintBorderIconFadeAndReturnUnderPointer() throws {
        let samples = RecordingFrames(folder: folder, size: size)
        let pointer = try picture { $0.fill(CGRect(x: 10, y: 10, width: 30, height: 30)) }
        for i in 0..<150 {
            let state = min(i / 10, 12)
            let image = try picture { context in
                let icon = CGRect(x: 10, y: 10, width: 24, height: 24)
                switch state {
                case 0, 12: break
                case 1:
                    context.setAlpha(0.03)
                    context.fill(icon)
                case 2: context.fill(CGRect(x: 10, y: 10, width: 24, height: 1))
                case 3: context.fillEllipse(in: icon)
                case 4: context.fill([CGRect(x: 10, y: 10, width: 8, height: 4),
                                      CGRect(x: 18, y: 10, width: 4, height: 12)])
                default:
                    context.setAlpha(CGFloat(state) / 12)
                    context.fill(icon)
                }
            }
            try samples.append(at: i, withoutCursor: image, withCursor: pointer)
        }
        #expect(samples.frames.map(\.tenths) == Array(stride(from: 0, through: 120, by: 10)))
    }

    @Test func typingBesideBlinkingCaret() throws {
        let samples = RecordingFrames(folder: folder, size: size)
        for i in 0..<150 {
            let letters = i / 20
            let image = try picture { context in
                for n in 0..<letters {
                    context.fill(CGRect(x: n * 16, y: 10, width: 10, height: 16))
                }
                if i % 10 < 5 { context.fill(CGRect(x: letters * 16, y: 10, width: 6, height: 16)) }
            }
            try samples.append(at: i, withoutCursor: image, withCursor: image)
        }
        #expect(samples.frames.map(\.tenths) == Array(stride(from: 0, through: 140, by: 20)))
    }

    @Test(arguments: [true, false])
    func scrollingKeepsEndpointsAndSlowerChanges(mixed: Bool) throws {
        let samples = RecordingFrames(folder: folder, size: size)
        for i in 0..<150 {
            let state = mixed && (50..<100).contains(i) ? 50 + (i - 50) / 5 : i
            let image = try picture(state)
            try samples.append(at: i, withoutCursor: image, withCursor: image)
            #expect(samples.frames.count <= 24)
        }
        let times = samples.frames.map(\.tenths)
        #expect(times.count == 24)
        #expect(times.first == 0)
        #expect(times.last == 149)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 24)
        if mixed {
            #expect(times.filter { (50..<100).contains($0) } == Array(stride(from: 50, to: 100, by: 5)))
        } else {
            #expect(zip(times, times.dropFirst()).allSatisfy { (4...8).contains($1 - $0) })
        }
    }

    @Test(arguments: [(5, nil), (2, nil), (2, 4)] as [(Int, Int?)])
    func thinningABlinkingDotLeavesNoRepeatedNeighbours(period: Int, caretPeriod: Int?) throws {
        let samples = RecordingFrames(folder: folder, size: size)
        for i in 0..<150 {
            let image = try picture { context in
                if (i / period) % 2 == 1 { context.fillEllipse(in: CGRect(x: 20, y: 20, width: 20, height: 20)) }
                if let caretPeriod, (i / caretPeriod) % 2 == 1 { context.fill(CGRect(x: 100, y: 20, width: 6, height: 32)) }
            }
            try samples.append(at: i, withoutCursor: image, withCursor: image)
            #expect(samples.frames.count <= 24)
        }
        let dots = try samples.frames.map { try red(read($0.url), x: 30, y: 30) }
        #expect(zip(dots, dots.dropFirst()).allSatisfy { $0 != $1 })
        #expect(dots.first == 0)
        #expect(dots.count >= 12)
        let times = samples.frames.map(\.tenths)
        #expect(times.first == 0)
        #expect(times.last == (149 / period) * period)
        #expect(times[1] <= 20)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == times.count)
    }

    private func draft(count: Int, size: Annotation.ImageSize) throws -> RecordingDraft {
        let samples = RecordingFrames(folder: folder, size: size)
        for i in 0..<count {
            let image = try picture(10 + i * 10, size: size)
            try samples.append(at: i * 3, withoutCursor: image, withCursor: image)
        }
        try Data([1, 2, 3]).write(to: samples.videoURL)
        return try samples.finish(durationTenths: 73)
    }

    @Test(arguments: [true, false])
    func sheetsRunLeftToRightThenDownWithTimeBelow(tall: Bool) throws {
        let size = Annotation.ImageSize(width: tall ? 300 : 1800, height: tall ? 1800 : 300, pixelsPerPoint: 2)
        let recording = try draft(count: 7, size: size).recording
        #expect(recording.sheets.count == 2)
        let sheet = try read(recording.sheets[0])
        #expect(max(sheet.width, sheet.height) <= 2576)
        let row = (sheet.height - 12) / 3
        for i in 0..<6 {
            let x = (i % 2 == 0 ? 1 : 3) * sheet.width / 4
            let y = (2 - i / 2) * row + row / 2
            #expect(try red(sheet, x: x, y: y) == 10 + i * 10)
        }
        let label = try #require(sheet.cropping(to: CGRect(x: 12, y: sheet.height - 52, width: 100, height: 40)))
        let ink = try (0..<100).contains { try red(label, x: $0, y: 15) < 100 }
        #expect(ink)
        let last = try read(recording.sheets[1])
        #expect(try red(last, x: last.width / 2, y: last.height / 2) == 70)
    }

    @MainActor @Test func savingRecoveringAndDeletingAllFiles() throws {
        let session = Session(root: folder.appendingPathComponent("first"))
        let still = try session.addAnnotation(png: Data([5]))
        let original = session.prompt
        let draft = try draft(count: 24, size: size)
        let recording = draft.recording
        let annotation = try session.addAnnotation(recording: draft, comment: "Menu",
                                                   sources: [Annotation.Source(app: "Browser", window: "Page")!])
        let first = try #require(session.folder)
        let base = first.appendingPathComponent("capture-2").path
        #expect(annotation.imageURL.path == base + ".png")
        #expect(recording.files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        let sheets = ["capture-2.png"] + (2...4).map { "capture-2-sheet-\($0).png" }
        let frames = (1...24).map { "capture-2-frame-\($0).png" }
        let names = sheets + frames + ["capture-2.mp4"]
        #expect(annotation.files.map(\.lastPathComponent) == names)
        #expect(session.prompt.contains("An annotation with <frame> lines is a recording."))
        #expect(session.prompt.contains("Repeated frames are left out. At most 24 frames are kept, so a long recording can have gaps. The video shows everything between them."))
        #expect(session.prompt.contains("""
            <annotation n="2">
            <comment>Menu</comment>
            <image>\(base).png</image>
            <image>\(base)-sheet-2.png</image>
            <image>\(base)-sheet-3.png</image>
            <image>\(base)-sheet-4.png</image>
            <frame at="0.0 s">\(base)-frame-1.png</frame>
            <frame at="0.3 s">\(base)-frame-2.png</frame>
            """))
        #expect(session.prompt.contains("""
            <frame at="6.9 s">\(base)-frame-24.png</frame>
            <video>\(base).mp4</video>
            <observed>
            > app: Browser
            > window: Page
            > recording: 7.3 s, 24 frames on 4 sheets, each frame file 200x100 px, 2 px per point
            </observed>
            """))
        let record = first.appendingPathComponent(Session.recordFile)
        try FileManager.default.removeItem(at: record)
        try FileManager.default.createDirectory(at: record, withIntermediateDirectories: false)
        session.setComment("Edited", of: annotation.id)
        #expect(session.saveError != nil)
        session.setRoot(folder.appendingPathComponent("second"))
        let second = try #require(session.folder)
        let moved = try #require(session.annotations.last)
        #expect(moved.files == names.map { second.appendingPathComponent($0) })
        for (old, new) in zip(annotation.files, moved.files) {
            #expect(try Data(contentsOf: old) == Data(contentsOf: new))
        }
        let data = try Data(contentsOf: second.appendingPathComponent(Session.recordFile))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let captures = try #require(json["annotations"] as? [[String: Any]])
        #expect(captures[0]["frames"] == nil)
        #expect(captures[1]["sheets"] as? [String] == sheets)
        #expect(captures[1]["durationTenths"] as? Int == 73)
        #expect(captures[1]["video"] as? String == "capture-2.mp4")
        let saved = try #require(captures[1]["frames"] as? [[String: Any]])
        #expect(saved.compactMap { $0["image"] as? String } == frames)
        #expect(saved.compactMap { $0["tenths"] as? Int } == (0..<24).map { $0 * 3 })
        try session.remove(annotation.id)
        #expect(moved.files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        #expect(session.annotations.map(\.id) == [still.id])
        #expect(session.prompt == original.replacingOccurrences(of: first.path, with: second.path))
    }

    @MainActor @Test func failedSaveLeavesDraftAndNoPartialCapture() throws {
        let session = Session(root: folder)
        let draft = try draft(count: 2, size: size)
        let recording = draft.recording
        try FileManager.default.removeItem(at: recording.video)
        #expect(throws: (any Error).self) { try session.addAnnotation(recording: draft) }
        #expect(session.annotations.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: #require(session.folder).path).isEmpty)
        #expect(recording.frames.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
    }

    @MainActor @Test func savingTheSameDraftTwicePreservesTheFirstRecording() throws {
        let session = Session(root: folder)
        let draft = try draft(count: 2, size: size)
        let first = try session.addAnnotation(recording: draft)
        #expect(throws: (any Error).self) { try session.addAnnotation(recording: draft) }
        #expect(first.files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    @MainActor @Test func removalContinuesAfterAMissingSheet() throws {
        let session = Session(root: folder)
        let first = try session.addAnnotation(recording: draft(count: 7, size: size))
        try FileManager.default.removeItem(at: first.imageURL)
        #expect(throws: (any Error).self) { try session.remove(first.id) }
        #expect(first.files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func comparesAgainstLastKeptFrameAtTheThreePointBoundary() throws {
        let samples = RecordingFrames(folder: folder, size: size)
        for (time, width) in [0, 6, 7, 0].enumerated() {
            let image = try picture { $0.fill(CGRect(x: 20, y: 10, width: width, height: 20)) }
            try samples.append(at: time, withoutCursor: image, withCursor: image)
        }
        #expect(samples.frames.map(\.tenths) == [0, 2, 3])
    }

    @Test(arguments: [(80, [0]), (81, [0, 1]), (600, [0, 1])])
    func narrowBarTallerThanACaretIsKept(height: Int, kept: [Int]) throws {
        let size = Annotation.ImageSize(width: 200, height: 600, pixelsPerPoint: 2)
        let samples = RecordingFrames(folder: folder, size: size)
        for (time, height) in [0, height].enumerated() {
            let image = try picture(size: size) { $0.fill(CGRect(x: 0, y: 0, width: 4, height: height)) }
            try samples.append(at: time, withoutCursor: image, withCursor: image)
        }
        #expect(samples.frames.map(\.tenths) == kept)
    }

    @MainActor @Test func singleFrameAndSheetUseSingularNames() throws {
        let session = Session(root: folder)
        let annotation = try session.addAnnotation(recording: draft(count: 1, size: size))
        #expect(annotation.imageURLs == [annotation.imageURL])
        #expect(session.prompt.contains("> recording: 7.3 s, 1 frame on 1 sheet, each frame file 200x100 px, 2 px per point"))
    }
}
