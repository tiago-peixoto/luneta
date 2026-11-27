import AppKit

/// Covers every screen while annotation mode is on, and reports each dragged marquee.
@MainActor
final class SelectionOverlay {
    static let level = NSWindow.Level.statusBar

    private var windows: [NSWindow] = []
    private let onSelect: (CGRect, NSScreen) -> Void

    init(onSelect: @escaping (CGRect, NSScreen) -> Void) {
        self.onSelect = onSelect
    }

    func show() {
        windows = NSScreen.screens.map { screen in
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = Self.level
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.contentView = MarqueeView { [weak self, weak window] localRect in
                guard let window else { return }
                self?.onSelect(localRect.offsetBy(dx: window.frame.minX, dy: window.frame.minY), screen)
            }
            window.orderFrontRegardless()
            return window
        }
    }

    func hide() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }
}

private final class MarqueeView: NSView {
    private let onSelect: (CGRect) -> Void
    private var start: CGPoint?
    private var current: CGPoint?

    init(onSelect: @escaping (CGRect) -> Void) {
        self.onSelect = onSelect
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var selection: CGRect? {
        guard let start, let current else { return nil }
        return CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                      width: abs(start.x - current.x), height: abs(start.y - current.y))
    }

    // Luneta is usually not the active app when the hot key turns annotation mode on.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        current = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let rect = selection?.intersection(bounds)
        start = nil
        current = nil
        needsDisplay = true
        // Ignore plain clicks, which would capture a sliver nobody meant to select.
        if let rect, rect.width >= 4, rect.height >= 4 { onSelect(rect.integral) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill()
        bounds.fill()

        let hint = "Drag to capture a region  ·  Esc or \(HotKey.display) to finish" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = hint.size(withAttributes: attributes)
        let pill = CGRect(x: bounds.midX - size.width / 2 - 12, y: bounds.maxY - size.height - 60,
                          width: size.width + 24, height: size.height + 10)
        NSColor.black.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        hint.draw(at: CGPoint(x: pill.minX + 12, y: pill.minY + 5), withAttributes: attributes)

        guard let selection else { return }
        NSColor.clear.setFill()
        selection.fill(using: .copy)
        NSColor.controlAccentColor.setStroke()
        let border = NSBezierPath(rect: selection.insetBy(dx: -1, dy: -1))
        border.lineWidth = 2
        border.stroke()
    }
}
