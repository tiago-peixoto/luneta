import AppKit
import SwiftUI
#if DirectDownload
import Sparkle
#endif

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let model = AppModel()
    private var panel: NSPanel!
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var escapeMonitor: Any?
    #if DirectDownload
    private var updaterController: (any UpdateController)?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Check before removing abandoned drafts. A second copy would delete an active recording
        // and both would answer the shortcut, opening two overlays where Return reaches only one.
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
        try? FileManager.default.removeItem(at: BoxRecorder.drafts)
        #if DirectDownload
        startUpdater()
        #endif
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
        model.openImageFolder()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.recorder?.discard()
        model.recorder?.cleanUp()
    }

    #if DirectDownload
    func startUpdater(
        info: [String: Any] = Bundle.main.infoDictionary ?? [:],
        makeController: () -> any UpdateController = {
            SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        }
    ) {
        // Until the owner configures update trust, even Sparkle's startup must stay unreachable.
        guard updaterController == nil,
              let key = info["SUPublicEDKey"] as? String,
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let controller = makeController()
        updaterController = controller
        controller.startUpdater()
    }
    #endif

    /// Another running app with `bundleID`, never this process.
    static func otherCopy(of bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { $0.processIdentifier != getpid() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    private func makePanel() -> NSPanel {
        let panel = Panel(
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
        // Its minimum would be applied to the area below the title bar, making the window 28 points taller.
        content.sizingOptions = []
        panel.contentView = content
        let overflow = NSTitlebarAccessoryViewController()
        overflow.layoutAttribute = .trailing
        // The title bar sizes an accessory from its view's frame, which a hosting view leaves empty.
        overflow.view = NSHostingView(rootView: OverflowMenu(model: model).offset(y: Panel.controlCentre - 14).frame(width: 42, height: 28))
        // The dots are 10 points wide in a 28-point target, so 42 points puts their right edge on the 16-point inset.
        // The title bar stays 28 points tall, so the dots move down to the window buttons' centre by offset.
        overflow.view.frame.size = CGSize(width: 42, height: 28)
        panel.addTitlebarAccessoryViewController(overflow)
        // The minimum 360 by 454 points is the whole window, title bar included.
        panel.minSize = CGSize(width: 360, height: 454)
        panel.setFrame(CGRect(x: 0, y: 0, width: 360, height: 454), display: false)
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
            ("About Luneta", #selector(showAbout), "", []),
            ("Hide Luneta", #selector(NSApplication.hide(_:)), "h", .command),
            ("Quit Luneta", #selector(NSApplication.terminate(_:)), "q", .command),
        ]))
        main.items[0].submenu?.insertItem(.separator(), at: 1)
        #if DirectDownload
        main.items[0].submenu?.insertItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "", at: 1)
        #endif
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
        NSApplication.shared.windowsMenu = window.submenu
        main.addItem(window)
        main.addItem(submenu("Help", [("Report a Problem…", #selector(reportProblem), "", [])]))
        return main
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.statusImage(annotating: false)
        item.menu = makeStatusMenu()
        return item
    }

    func makeStatusMenu() -> NSMenu {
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
        menu.addItem(withTitle: "New session", action: #selector(newSession), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Change folder…", action: #selector(changeFolder), keyEquivalent: "")
        menu.addItem(.separator())
        #if DirectDownload
        menu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        #endif
        menu.addItem(withTitle: "Quit Luneta", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { if $0.action != #selector(NSApplication.terminate(_:)) && $0.action != nil { $0.target = self } }
        return menu
    }

    /// The menu bar mark: the app icon's Jupiter and its four moons, on whole points so each stays a clear pixel apart at 1x,
    /// with a dot in the empty top-left corner while annotation mode is on.
    static func statusImage(annotating: Bool) -> NSImage {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            func body(_ x: CGFloat, _ radius: CGFloat) {
                context.fillEllipse(in: CGRect(x: x - radius, y: 9 - radius, width: 2 * radius, height: 2 * radius))
            }
            body(9, 3)
            for x in [1.0, 4, 14, 17] { body(x, 1) }
            if annotating {
                let dot = CGRect(x: 0, y: 0, width: 5, height: 5)
                context.setBlendMode(.clear)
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
        let annotate = menu.items.first { $0.action == #selector(toggleAnnotating) }
        annotate?.title = model.isRecording ? "Stop recording" : "Annotate screen"
        annotate?.state = model.isAnnotating ? .on : .off
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copyPrompt): model.canCopyPrompt
        case #selector(copyImages): !model.session.annotations.isEmpty
        case #selector(newSession): !model.session.isEmpty
        #if DirectDownload
        case #selector(checkForUpdates): !model.isRecording && model.cardAfterRecording == nil && updaterController?.canCheckForUpdates ?? false
        #endif
        case #selector(reportProblem), #selector(showAbout): !model.isRecording && model.cardAfterRecording == nil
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
    @objc private func newSession() { model.newSession() }
    @objc private func changeFolder() { model.chooseImageFolder() }
    #if DirectDownload
    @objc func checkForUpdates() {
        guard let updaterController, updaterController.canCheckForUpdates else { return }
        if model.isAnnotating { model.stopAnnotating() }
        updaterController.checkForUpdates(nil)
    }
    #endif
    @objc func reportProblem() {
        // The alert would open behind the overlay, which sits above alerts.
        if model.isAnnotating { model.stopAnnotating() }
        ReportProblem.present()
    }
    @objc func showAbout() {
        // The panel would open behind the overlay, which sits above other windows.
        if model.isAnnotating { model.stopAnnotating() }
        NSApp.orderFrontStandardAboutPanel(options: [.credits: About.credits])
    }

    private func annotatingChanged(_ annotating: Bool) {
        statusItem.button?.image = Self.statusImage(annotating: annotating)
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        if model.isRecording {
            // Hiding hands the keyboard back to the next app without installing a global key monitor.
            panel.orderOut(nil)
            NSApp.hide(nil)
            return
        }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if annotating {
            // Key input must reach Luneta for the comment field and Escape.
            NSApp.activate()
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53 else { return event } // Escape
                self?.model.stopAnnotating()
                return nil
            }
        } else {
            showPanel()
        }
    }
}

/// Keeps the close circle 16 points from the window's top and left edges, the content's inset, with minimize at its native spacing.
/// AppKit puts the buttons back each time it lays out the title bar, after a resize or a title change for example,
/// so they are moved again after every layout pass, not only after a resize.
final class Panel: NSPanel {
    /// The inset plus the radius of the 12-point circle, which macOS 26 centres in each button.
    static let controlCentre: CGFloat = 16 + 6
    private var buttonSpacing: CGFloat?

    override func layoutIfNeeded() {
        super.layoutIfNeeded()
        guard let close = standardWindowButton(.closeButton), let minimize = standardWindowButton(.miniaturizeButton),
              let titleBar = close.superview else { return }
        let centre = titleBar.convert(CGPoint(x: Self.controlCentre, y: frame.height - Self.controlCentre), from: nil)
        // Away from the centre, the buttons sit where AppKit just laid them out.
        if close.frame.midX != centre.x { buttonSpacing = minimize.frame.midX - close.frame.midX }
        guard let buttonSpacing else { return }
        for (button, x) in [(close, centre.x), (minimize, centre.x + buttonSpacing)] {
            let origin = CGPoint(x: x - button.frame.width / 2, y: centre.y - button.frame.height / 2)
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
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
            Button("Change folder…") { model.chooseImageFolder() }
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
