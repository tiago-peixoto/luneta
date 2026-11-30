import AppKit
import Testing
@testable import Luneta

/// As a regular app Luneta needs these shortcuts: an accessory app got by without a main menu.
@MainActor
struct MainMenuTests {
    @Test func carriesQuitCloseAndTextEditingShortcuts() {
        let items = AppDelegate.makeMainMenu().items.flatMap { $0.submenu?.items ?? [] }
        let shortcuts = Dictionary(uniqueKeysWithValues: items.map {
            ($0.action.map(NSStringFromSelector) ?? "", $0.keyEquivalentModifierMask == .command ? $0.keyEquivalent : "")
        })
        #expect(shortcuts["terminate:"] == "q")
        #expect(shortcuts["performClose:"] == "w")
        #expect(shortcuts["performMiniaturize:"] == "m")
        #expect(shortcuts["hide:"] == "h")
        #expect(shortcuts["cut:"] == "x")
        #expect(shortcuts["copy:"] == "c")
        #expect(shortcuts["paste:"] == "v")
        #expect(shortcuts["selectAll:"] == "a")
        #expect(shortcuts["undo:"] == "z")
    }

    /// The item has no target, so the app delegate must answer its action through the responder chain.
    @Test func helpMenuReachesReportAProblem() throws {
        let help = try #require(AppDelegate.makeMainMenu().item(withTitle: "Help")?.submenu)
        let item = try #require(help.item(withTitle: "Report a Problem…"))
        #expect(item.target == nil)
        #expect(AppDelegate().responds(to: item.action))
    }
}
