import AppKit
import Foundation
import Testing
@testable import Luneta

/// Checks what each copy leaves on the clipboard, so the button labels can say exactly that.
/// Uses a private pasteboard: the general one is the owner's clipboard.
@MainActor
struct ClipboardTests {
    private let pasteboard = NSPasteboard(name: NSPasteboard.Name("luneta-tests-\(UUID().uuidString)"))
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("luneta-clipboard-\(UUID().uuidString)")

    private func cleanUp() {
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: folder)
    }

    private func png(_ name: String, _ bytes: [UInt8]) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }

    @Test func promptIsOneTextItem() {
        defer { cleanUp() }
        Clipboard.write(text: "Fix it", to: pasteboard)
        // NSStringPboardType in `types` is AppKit's legacy alias for the same text, not a second item.
        #expect(pasteboard.pasteboardItems?.map(\.types) == [[.string]])
        #expect(pasteboard.string(forType: .string) == "Fix it")
    }

    /// The owner's report: with images on the clipboard too, a rich text field pasted only the image.
    @Test func promptPastesAsTextInPlainAndRichTextViews() {
        defer { cleanUp() }
        Clipboard.write(text: "Fix it", to: pasteboard)
        for rich in [false, true] {
            let view = NSTextView()
            view.isRichText = rich
            view.importsGraphics = rich
            #expect(view.readSelection(from: pasteboard))
            #expect(view.string == "Fix it")
            #expect(view.textStorage?.containsAttachments == false)
        }
    }

    @Test func imagesReplaceTheTextWithOneItemPerImage() throws {
        defer { cleanUp() }
        let first = try png("capture-1.png", [1])
        let second = try png("capture-2.png", [2])
        Clipboard.write(text: "Fix it", to: pasteboard)
        try Clipboard.write(images: [first, second], to: pasteboard)
        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.map(\.types) == [[.png, .fileURL], [.png, .fileURL]])
        #expect(items.map { $0.data(forType: .png) } == [Data([1]), Data([2])])
        #expect(items.map { $0.string(forType: .fileURL) } == [first.absoluteString, second.absoluteString])
        #expect(pasteboard.string(forType: .string) == nil)
    }

    @Test func unreadableImageLeavesTheClipboardAlone() throws {
        defer { cleanUp() }
        let missing = folder.appendingPathComponent("capture-9.png")
        Clipboard.write(text: "Fix it", to: pasteboard)
        #expect(throws: Clipboard.ReadFailure.self) { try Clipboard.write(images: [missing], to: pasteboard) }
        #expect(pasteboard.string(forType: .string) == "Fix it")
    }
}
