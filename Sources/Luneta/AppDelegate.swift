import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let model = AppModel()
    private var panel: NSPanel!
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var escapeMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A second copy would delete the first one's images below, and both would answer the shortcut,
        // opening two overlays where Return reaches only one. Seen with the first version still open.
        if let other = Self.otherCopy(of: Bundle.main.bundleIdentifier ?? "") {
            let alert = NSAlert()
            alert.messageText = "Luneta is already open"
            alert.informativeText = "Another copy is running"
                + (other.bundleURL.map { " from \($0.path)" } ?? "")
                + ". Quit that copy, then open this one again."
            alert.addButton(withTitle: "Quit This Copy")
            NSApp.activate()
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        // Files from a session that ended in a crash would otherwise stay on disk.
        try? FileManager.default.removeItem(at: AppModel.sessionsRoot)

        NSApp.mainMenu = Self.makeMainMenu()
        panel = makePanel()
        hotKey = HotKey { [weak self] in self?.toggleAnnotating() }
        if hotKey == nil {
            model.hotKeyAvailable = false
            model.status = "\(HotKey.display) could not be registered. Use Annotate screen."
        }
        statusItem = makeStatusItem()
        model.onAnnotatingChange = { [weak self] annotating in self?.annotatingChanged(annotating) }
        showPanel()
    }

    /// Another running app with `bundleID`, never this process.
    static func otherCopy(of bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { $0.processIdentifier != getpid() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // The confirmation would open behind the overlay, which sits above alerts.
        if model.isAnnotating { model.stopAnnotating() }
        return model.confirmQuit() ? .terminateNow : .terminateCancel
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
            contentRect: .zero,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        panel.title = "Luneta"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.backgroundColor = Palette.canvas
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let content = NSHostingView(rootView: PanelView(model: model))
        // Its minimum would be applied to the area below the title bar, making the window 24 points taller.
        content.sizingOptions = []
        panel.contentView = content
        let overflow = NSTitlebarAccessoryViewController()
        overflow.layoutAttribute = .trailing
        // The title bar sizes an accessory from its view's frame, which a hosting view leaves empty.
        overflow.view = NSHostingView(rootView: OverflowMenu(model: model).frame(width: 40, height: 28))
        overflow.view.frame.size = CGSize(width: 40, height: 28)
        panel.addTitlebarAccessoryViewController(overflow)
        // The design's 360 by 456 points is the whole window, title bar included.
        panel.minSize = CGSize(width: 360, height: 456)
        panel.setFrame(CGRect(x: 0, y: 0, width: 360, height: 456), display: false)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(CGPoint(x: screen.maxX - panel.frame.width - 20, y: screen.maxY - 20))
        }
        return panel
    }

    /// The standard app, Edit and Window menus, which also carry Command-Q and the text editing shortcuts.
    static func makeMainMenu() -> NSMenu {
        func submenu(_ title: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags)]) -> NSMenuItem {
            let menu = NSMenu(title: title)
            for (name, action, key, modifiers) in items {
                menu.addItem(withTitle: name, action: action, keyEquivalent: key).keyEquivalentModifierMask = modifiers
            }
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            return item
        }
        let main = NSMenu()
        main.addItem(submenu("Luneta", [
            ("Hide Luneta", #selector(NSApplication.hide(_:)), "h", .command),
            ("Quit Luneta", #selector(NSApplication.terminate(_:)), "q", .command),
        ]))
        main.addItem(submenu("Edit", [
            ("Undo", Selector(("undo:")), "z", .command),
            ("Redo", Selector(("redo:")), "z", [.command, .shift]),
            ("Cut", #selector(NSText.cut(_:)), "x", .command),
            ("Copy", #selector(NSText.copy(_:)), "c", .command),
            ("Paste", #selector(NSText.paste(_:)), "v", .command),
            ("Select All", #selector(NSText.selectAll(_:)), "a", .command),
        ]))
        let window = submenu("Window", [
            ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", .command),
            ("Close", #selector(NSWindow.performClose(_:)), "w", .command),
        ])
        NSApp.windowsMenu = window.submenu
        main.addItem(window)
        return main
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.statusImage(annotating: false)
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(NSMenuItem(title: "Luneta", action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Show panel", action: #selector(showPanel), keyEquivalent: "")
        let annotate = menu.addItem(withTitle: "Annotate screen", action: #selector(toggleAnnotating), keyEquivalent: "")
        if model.hotKeyAvailable {
            annotate.keyEquivalent = "a"
            annotate.keyEquivalentModifierMask = [.control, .option]
        }
        menu.addItem(withTitle: "Copy prompt", action: #selector(copyPrompt), keyEquivalent: "c")
            .keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(withTitle: "Copy images", action: #selector(copyImages), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Clear session…", action: #selector(clearSession), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Luneta", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { if $0.action != #selector(NSApplication.terminate(_:)) && $0.action != nil { $0.target = self } }
        item.menu = menu
        return item
    }

    /// The menu bar mark: the app icon's Spyglass as one silhouette with the lens cut out,
    /// and a dot in the empty top-left corner while annotation mode is on.
    static func statusImage(annotating: Bool) -> NSImage {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // Shapes in the app icon's 1024-point layer space (Resources/Luneta.icon), along the tube's axis.
            let shapes = CGMutablePath()
            shapes.addRoundedRect(in: CGRect(x: 0, y: -72, width: 50, height: 144), cornerWidth: 18, cornerHeight: 18)
            shapes.addLines(between: [CGPoint(x: 40, y: -62), CGPoint(x: 220, y: -86), CGPoint(x: 220, y: 86), CGPoint(x: 40, y: 62)])
            shapes.closeSubpath()
            shapes.addRoundedRect(in: CGRect(x: 212, y: -104, width: 52, height: 208), cornerWidth: 16, cornerHeight: 16)
            shapes.addLines(between: [CGPoint(x: 255, y: -96), CGPoint(x: 520, y: -136), CGPoint(x: 520, y: 136), CGPoint(x: 255, y: 96)])
            shapes.closeSubpath()
            shapes.addEllipse(in: CGRect(x: 418, y: -152, width: 304, height: 304))
            // A narrower lens than the icon's 122 keeps the ring at least a point wide at 18 points.
            let lens = CGPath(ellipseIn: CGRect(x: 475, y: -95, width: 190, height: 190), transform: nil)
            var axis = CGAffineTransform(rotationAngle: -42 * .pi / 180)
            let bounds = shapes.copy(using: &axis)!.boundingBoxOfPath
            let scale = (rect.width - 1) / max(bounds.width, bounds.height)
            context.saveGState()
            context.translateBy(x: rect.midX, y: rect.midY)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.midX, y: -bounds.midY)
            context.concatenate(axis)
            context.addPath(shapes)
            // Even-odd would cut holes where the rings overlap the tube.
            context.fillPath(using: .winding)
            context.setBlendMode(.clear)
            context.addPath(lens)
            // Gaps about a point wide at 18 points, so the eyepiece and the middle ring read as separate parts.
            for x in [50.0, 192, 264] { context.addRect(CGRect(x: x, y: -110, width: 22, height: 220)) }
            context.fillPath()
            context.restoreGState()
            if annotating {
                context.setBlendMode(.clear)
                let dot = CGRect(x: 0, y: 0, width: 5, height: 5)
                context.fillEllipse(in: dot.insetBy(dx: -1.25, dy: -1.25))
                context.setBlendMode(.normal)
                context.fillEllipse(in: dot)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = annotating ? "Luneta, annotating" : "Luneta"
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let header = menu.items.first else { return }
        header.attributedTitle = NSAttributedString(string: "Luneta", attributes: [
            .font: NSFont.menuFont(ofSize: 0).withWeight(.semibold), .foregroundColor: NSColor.labelColor,
        ])
        let count = model.session.annotations.count
        header.subtitle = "\(count == 0 ? "No" : "\(count)") annotation\(count == 1 ? "" : "s") · Current session"
        menu.item(withTitle: "Annotate screen")?.state = model.isAnnotating ? .on : .off
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copyPrompt): model.canCopyPrompt
        case #selector(copyImages): !model.session.annotations.isEmpty
        case #selector(clearSession): model.session.contentSummary != nil
        default: true
        }
    }

    @objc private func showPanel() {
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleAnnotating() { model.toggleAnnotating() }
    @objc private func copyPrompt() { model.copyPrompt() }
    @objc private func copyImages() { model.copyImages(model.session.annotations) }
    @objc private func clearSession() { model.requestClear() }

    private func annotatingChanged(_ annotating: Bool) {
        statusItem.button?.image = Self.statusImage(annotating: annotating)
        if annotating {
            // Key input must reach Luneta for the comment field and Escape.
            NSApp.activate()
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53 else { return event } // Escape
                self?.model.stopAnnotating()
                return nil
            }
        } else {
            if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
            escapeMonitor = nil
            showPanel()
        }
    }
}

/// The title bar's overflow menu.
private struct OverflowMenu: View {
    let model: AppModel

    var body: some View {
        Menu {
            Button("Copy images") { model.copyImages(model.session.annotations) }
                .disabled(model.session.annotations.isEmpty)
            Divider()
            Button("Quit Luneta") { NSApp.terminate(nil) }
        } label: {
            OverflowDots()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("More actions")
    }
}

private extension NSFont {
    func withWeight(_ weight: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: pointSize, weight: weight)
    }
}
