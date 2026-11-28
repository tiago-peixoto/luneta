import AppKit
import Testing
@testable import Luneta

/// AppKit moves the window buttons back to its own place whenever it lays out the title bar.
@MainActor
struct PanelTests {
    @Test func windowButtonsStayOnTheContentInset() {
        let panel = Panel(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.setFrame(CGRect(x: -5000, y: -5000, width: 360, height: 454), display: false)
        panel.orderFrontRegardless()
        defer { panel.close() }
        /// A button's centre, measured from the window's top-left corner.
        func centre(_ type: NSWindow.ButtonType) -> CGPoint {
            let frame = panel.standardWindowButton(type).map { $0.convert($0.bounds, to: nil) } ?? .zero
            return CGPoint(x: frame.midX, y: panel.frame.height - frame.midY)
        }
        panel.displayIfNeeded()
        let spacing = centre(.miniaturizeButton).x - centre(.closeButton).x
        #expect(centre(.closeButton) == CGPoint(x: Panel.controlCentre, y: Panel.controlCentre))
        #expect(spacing > 14)
        for change in [{ panel.title = "Changed" }, { panel.setFrame(CGRect(x: -5000, y: -5000, width: 480, height: 600), display: false) }] {
            change()
            panel.displayIfNeeded()
            #expect(centre(.closeButton) == CGPoint(x: Panel.controlCentre, y: Panel.controlCentre))
            #expect(centre(.miniaturizeButton) == CGPoint(x: Panel.controlCentre + spacing, y: Panel.controlCentre))
        }
    }
}
