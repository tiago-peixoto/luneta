import AppKit
import Testing
@testable import Luneta

/// AppKit moves the window buttons back to its own inset whenever it lays out the title bar.
@MainActor
struct PanelTests {
    @Test func windowButtonsStayOnTheContentInset() {
        let panel = Panel(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.setFrame(CGRect(x: -5000, y: -5000, width: 360, height: 456), display: false)
        panel.orderFrontRegardless()
        defer { panel.close() }
        func x(_ type: NSWindow.ButtonType) -> CGFloat? {
            panel.standardWindowButton(type).map { $0.convert($0.bounds, to: nil).minX }
        }
        panel.displayIfNeeded()
        let spacing = (x(.miniaturizeButton) ?? 0) - (x(.closeButton) ?? 0)
        #expect(x(.closeButton) == Panel.buttonInset)
        #expect(spacing > 14)
        for change in [{ panel.title = "Changed" }, { panel.setFrame(CGRect(x: -5000, y: -5000, width: 480, height: 600), display: false) }] {
            change()
            panel.displayIfNeeded()
            #expect(x(.closeButton) == Panel.buttonInset)
            #expect((x(.miniaturizeButton) ?? 0) - (x(.closeButton) ?? 0) == spacing)
        }
    }
}
