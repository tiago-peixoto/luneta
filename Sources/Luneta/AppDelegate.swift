import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var panel: NSPanel!
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var escapeMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Files from a session that ended in a crash would otherwise stay on disk.
        try? FileManager.default.removeItem(at: AppModel.sessionsRoot)

        panel = makePanel()
        statusItem = makeStatusItem()
        hotKey = HotKey { [weak self] in self?.toggleAnnotating() }
        if hotKey == nil {
            model.status = "\(HotKey.display) is taken by another app. Use the Annotate screen button."
        }
        model.onAnnotatingChange = { [weak self] annotating in self?.annotatingChanged(annotating) }
        showPanel()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.clear()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 340, height: 480),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered, defer: false
        )
        panel.title = "Luneta"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: PanelView(model: model))
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(CGPoint(x: screen.maxX - panel.frame.width - 20, y: screen.maxY - 20))
        }
        return panel
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "scope", accessibilityDescription: "Luneta")
        let menu = NSMenu()
        menu.addItem(withTitle: "Show Panel", action: #selector(showPanel), keyEquivalent: "")
        menu.addItem(withTitle: "Annotate Screen (\(HotKey.display))", action: #selector(toggleAnnotating), keyEquivalent: "")
        menu.addItem(withTitle: "Copy Prompt", action: #selector(copyPrompt), keyEquivalent: "")
        menu.addItem(withTitle: "Copy Images", action: #selector(copyImages), keyEquivalent: "")
        menu.addItem(withTitle: "Clear Session", action: #selector(clearSession), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Luneta", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { if $0.action != #selector(NSApplication.terminate(_:)) { $0.target = self } }
        item.menu = menu
        return item
    }

    @objc private func showPanel() {
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleAnnotating() { model.toggleAnnotating() }
    @objc private func copyPrompt() { model.copyPrompt() }
    @objc private func copyImages() { model.copyImages(model.session.annotations) }
    @objc private func clearSession() { model.clear() }

    private func annotatingChanged(_ annotating: Bool) {
        // The panel stays above the overlay so comments can be typed while selecting.
        panel.level = annotating ? NSWindow.Level(SelectionOverlay.level.rawValue + 1) : .floating
        if annotating {
            showPanel()
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53 else { return event } // Escape
                self?.model.stopAnnotating()
                return nil
            }
        } else if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
    }
}
