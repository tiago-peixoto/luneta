import AppKit

/// Covers every screen while annotation mode is on. Dragging a marquee reports the region
/// through `onSelect`, then a comment field opens beside it; Enter reports the comment
/// through `onCommit`. Escape is handled by the owner, which hides the overlay.
@MainActor
final class SelectionOverlay {
    static let level = NSWindow.Level.statusBar

    private var windows: [NSWindow] = []
    private let onSelect: (CGRect, NSScreen) -> Void
    private let onCommit: (String) -> Void

    init(onSelect: @escaping (CGRect, NSScreen) -> Void, onCommit: @escaping (String) -> Void) {
        self.onSelect = onSelect
        self.onCommit = onCommit
    }

    func show() {
        windows = NSScreen.screens.map { screen in
            let window = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = Self.level
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let view = MarqueeView(onCommit: { [weak self] in self?.onCommit($0) })
            view.onSelect = { [weak self, weak window, weak view] localRect in
                guard let self, let window, let view else { return }
                // Only one selection at a time, even across screens.
                self.windows.compactMap { $0.contentView as? MarqueeView }.filter { $0 !== view }.forEach { $0.reset() }
                window.makeKey()
                self.onSelect(localRect.offsetBy(dx: window.frame.minX, dy: window.frame.minY), screen)
            }
            window.contentView = view
            window.orderFrontRegardless()
            return window
        }
    }

    func hide() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }
}

private final class OverlayWindow: NSWindow {
    // Borderless windows refuse key status by default, and the comment field needs it.
    override var canBecomeKey: Bool { true }
}

final class MarqueeView: NSView, NSTextFieldDelegate {
    var onSelect: (CGRect) -> Void = { _ in }
    private let onCommit: (String) -> Void
    private var start: CGPoint?
    private var current: CGPoint?
    private(set) var selection: CGRect?
    private(set) var commentField: NSTextField?

    init(onCommit: @escaping (String) -> Void) {
        self.onCommit = onCommit
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var dragRect: CGRect? {
        guard let start, let current else { return selection }
        return CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                      width: abs(start.x - current.x), height: abs(start.y - current.y))
    }

    func reset() {
        commentField?.removeFromSuperview()
        commentField = nil
        selection = nil
        needsDisplay = true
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
        // A new drag replaces a selection whose comment was not saved.
        reset()
        start = convert(event.locationInWindow, from: nil)
        current = start
    }

    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let rect = dragRect?.intersection(bounds).integral
        start = nil
        current = nil
        needsDisplay = true
        // Ignore plain clicks, which would capture a sliver nobody meant to select.
        guard let rect, rect.width >= 4, rect.height >= 4 else { return }
        showCommentField(for: rect)
        onSelect(rect)
    }

    func showCommentField(for rect: CGRect) {
        selection = rect
        let field = NSTextField()
        field.placeholderString = "Comment, then Enter to save, Esc to cancel"
        field.font = .systemFont(ofSize: 13)
        field.bezelStyle = .roundedBezel
        field.delegate = self
        field.frame = Self.commentFrame(beside: rect, in: bounds, height: field.intrinsicContentSize.height)
        addSubview(field)
        commentField = field
        window?.makeFirstResponder(field)
        needsDisplay = true
    }

    /// Below the selection, or above it when there is no room below, kept inside the screen.
    static func commentFrame(beside rect: CGRect, in bounds: CGRect, height: CGFloat) -> CGRect {
        let gap: CGFloat = 8
        let width = min(max(rect.width, 280), bounds.width - 2 * gap)
        var y = rect.minY - gap - height
        if y < bounds.minY + gap { y = rect.maxY + gap }
        if y + height > bounds.maxY - gap { y = rect.minY + gap }
        let x = min(max(rect.minX, bounds.minX + gap), bounds.maxX - gap - width)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(insertNewline(_:)), let commentField else { return false }
        onCommit(commentField.stringValue)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill()
        bounds.fill()

        if selection == nil {
            let hint = "Drag to capture a region  ·  Esc to cancel" as NSString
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
        }

        guard let rect = dragRect else { return }
        NSColor.clear.setFill()
        rect.fill(using: .copy)
        NSColor.controlAccentColor.setStroke()
        let border = NSBezierPath(rect: rect.insetBy(dx: -1, dy: -1))
        border.lineWidth = 2
        border.stroke()
    }
}
