import AppKit
import LunetaCore
import Testing
@testable import Luneta

@MainActor
struct CopyPromptTests {
    @Test func copyingThePromptAlsoKeepsItInTheSessionFolder() throws {
        let model = AppModel()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("luneta-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("luneta-tests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        model.session.setRoot(root)
        model.session.note = "Fix the layout"
        model.copyPrompt(to: pasteboard)
        let folder = try #require(model.session.folder)
        #expect(pasteboard.string(forType: .string) == "Fix the layout")
        #expect(try String(contentsOf: folder.appendingPathComponent(Session.promptFile), encoding: .utf8) == "Fix the layout")
        #expect(model.status == nil)
    }
}
