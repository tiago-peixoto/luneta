import AppKit
import LunetaCore
import SwiftUI
import Testing
@testable import Luneta

/// The owner's build crashed with "Index out of range" when the annotation of a comment being edited went away.
@MainActor
struct AnnotationRowTests {
    @Test(arguments: [false, true]) func emptyingTheSessionWhileEditingACommentDoesNotCrash(clearing: Bool) throws {
        let model = AppModel()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        model.session.setRoot(root)
        let annotation = try model.session.addAnnotation(png: Data([0x89]), comment: "First")
        defer { try? model.session.clear() }
        let view = NSHostingView(rootView: PanelView(model: model))
        let window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 360, height: 560), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func settle() {
            for _ in 0..<10 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.03))
                view.layoutSubtreeIfNeeded()
            }
        }
        func textFields(in view: NSView) -> [NSTextField] {
            ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap { textFields(in: $0) }
        }
        settle()
        let field = try #require(textFields(in: view).first { $0.stringValue == "First" })
        window.makeFirstResponder(field)
        settle()
        try #require(window.firstResponder as? NSTextView).insertText(" edited", replacementRange: NSRange(location: 5, length: 0))
        #expect(model.session.annotations.first?.comment == "First edited")

        if clearing { model.clear() } else { model.remove(annotation.id) }
        settle()
        window.makeFirstResponder(nil)
        settle()
        #expect(model.session.annotations.isEmpty)
    }
}
