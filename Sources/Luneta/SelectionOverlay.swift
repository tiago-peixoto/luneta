import AppKit

/// Covers every screen while annotation mode is on. Dragging a marquee reports the region
/// through `onSelect`, then a comment composer opens beside it; Enter or Save reports the
/// comment through `onCommit`, Record reports `onRecord`, and Cancel reports `onCancel`. The owner handles Escape.
@MainActor
final class SelectionOverlay {
    static let level = NSWindow.Level.statusBar

    var screens: () -> [NSScreen] = { NSScreen.screens }
    private(set) var windows: [NSWindow] = []
    private let onRecord: (String, CGRect, NSScreen) -> Void
    private let onSelect: (CGRect, NSScreen) -> Void
    private let onCommit: (String) -> Void
    private let onCancel: () -> Void

    init(onSelect: @escaping (CGRect, NSScreen) -> Void, onRecord: @escaping (String, CGRect, NSScreen) -> Void,
         onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.onSelect = onSelect
        self.onRecord = onRecord
        self.onCommit = onCommit
        self.onCancel = onCancel
    }

    /// `number` is the number the new annotation will get, shown on the selection's badge.
    func show(number: Int) {
        windows = screens().map { screen in
            let window = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = Self.level
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let view = MarqueeView(
                number: number,
                visibleBounds: Self.visibleBounds(of: screen),
                onCommit: { [weak self] in self?.onCommit($0) },
                onCancel: { [weak self] in self?.onCancel() }
            )
            view.onRecord = { [weak self, weak window, weak view] comment in
                guard let self, let window, let box = view?.selection else { return }
                self.onRecord(comment, box.offsetBy(dx: window.frame.minX, dy: window.frame.minY), self.screen(of: window) ?? screen)
            }
            view.onSelect = { [weak self, weak window, weak view] localRect in
                guard let self, let window, let view else { return }
                // Only one selection at a time, even across screens.
                self.windows.compactMap { $0.contentView as? MarqueeView }.filter { $0 !== view }.forEach { $0.reset() }
                window.makeKey()
                self.onSelect(localRect.offsetBy(dx: window.frame.minX, dy: window.frame.minY), self.screen(of: window) ?? screen)
            }
            window.contentView = view
            window.orderFrontRegardless()
            return window
        }
    }

    /// The overlay's windows, as the window server numbers them, so captures can leave them out.
    var windowIDs: [CGWindowID] { windows.map { CGWindowID($0.windowNumber) } }

    private func screen(of window: NSWindow) -> NSScreen? {
        screens().first { $0.frame == window.frame }
    }

    private static func visibleBounds(of screen: NSScreen) -> CGRect {
        screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
    }

    var reopenedCard: NSWindow? {
        windows.first { ($0.contentView as? MarqueeView)?.composer?.notice != nil }
    }

    func suspend() {
        windows.forEach { $0.orderOut(nil) }
    }

    func resume(notice: String) {
        windows.forEach { $0.orderFrontRegardless() }
        guard let window = windows.first(where: { ($0.contentView as? MarqueeView)?.composer != nil }),
              let view = window.contentView as? MarqueeView else { return }
        if let screen = screen(of: window) ?? screens().first {
            window.setFrame(screen.frame, display: true)
            view.fit(in: Self.visibleBounds(of: screen))
        }
        window.makeKeyAndOrderFront(nil)
        view.showNotice(notice)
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

final class MarqueeView: NSView {
    static let composerGap: CGFloat = 16
    static let badgeSize = CGSize(width: 24, height: 20)

    var onRecord: (String) -> Void = { _ in }
    var onSelect: (CGRect) -> Void = { _ in }
    private let number: Int
    /// The part of the screen outside the menu bar and the Dock, in this view's coordinates.
    private var visibleBounds: CGRect
    private let onCommit: (String) -> Void
    private let onCancel: () -> Void
    private var start: CGPoint?
    private var current: CGPoint?
    private(set) var selection: CGRect?
    private(set) var composer: CommentComposer?

    init(number: Int, visibleBounds: CGRect, onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.number = number
        self.visibleBounds = visibleBounds
        self.onCommit = onCommit
        self.onCancel = onCancel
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
        composer?.removeFromSuperview()
        composer = nil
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
        showComposer(for: rect)
        onSelect(rect)
    }

    func showComposer(for rect: CGRect) {
        selection = rect
        let composer = CommentComposer(
            number: number,
            onRecord: { [weak self] comment in self?.onRecord(comment) },
            onSave: { [weak self] comment in self?.onCommit(comment) },
            onCancel: { [weak self] in self?.onCancel() }
        )
        composer.onHeightChange = { [weak self] in self?.placeComposer() }
        addSubview(composer)
        self.composer = composer
        placeComposer()
        window?.makeFirstResponder(composer.field)
        needsDisplay = true
    }

    func fit(in visibleBounds: CGRect) {
        self.visibleBounds = visibleBounds
        guard let box = selection else { return }
        let size = CGSize(width: min(box.width, bounds.width), height: min(box.height, bounds.height))
        selection = CGRect(origin: CGPoint(x: min(box.minX, bounds.maxX - size.width),
                                           y: min(box.minY, bounds.maxY - size.height)), size: size)
        needsDisplay = true
    }

    func showNotice(_ notice: String) {
        guard let composer else { return }
        composer.notice = notice
        placeComposer()
        if composer.field.currentEditor() == nil { window?.makeFirstResponder(composer.field) }
    }

    private func placeComposer() {
        guard let composer, let selection else { return }
        let size = CGSize(width: CommentComposer.minimumWidth, height: composer.height(forWidth: max(selection.width, CommentComposer.minimumWidth)))
        composer.frame = Self.composerFrame(beside: selection, in: visibleBounds.intersection(bounds), size: size)
    }

    /// Below the selection, or above it (clear of the number badge) when there is no room below,
    /// or at the bottom of the screen when the selection leaves no room either side.
    /// As wide as the selection, at least `size.width`, and always inside `bounds`.
    static func composerFrame(beside rect: CGRect, in bounds: CGRect, size: CGSize) -> CGRect {
        let gap = composerGap
        let width = min(max(rect.width, size.width), bounds.width - 2 * gap)
        var y = rect.minY - gap - size.height
        if y < bounds.minY + gap { y = rect.maxY + badgeSize.height + gap }
        if y + size.height > bounds.maxY - gap { y = bounds.minY + gap }
        let x = min(max(rect.minX, bounds.minX + gap), bounds.maxX - gap - width)
        return CGRect(x: x, y: y, width: width, height: size.height)
    }

    /// Above the selection's top-left corner, or just inside it when the screen ends there.
    static func badgeFrame(for rect: CGRect, in bounds: CGRect) -> CGRect {
        let y = rect.maxY + badgeSize.height <= bounds.maxY ? rect.maxY : rect.maxY - badgeSize.height
        return CGRect(origin: CGPoint(x: rect.minX, y: y), size: badgeSize)
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.rgb(0x08100D).withAlphaComponent(0.27).setFill()
        bounds.fill()

        if selection == nil && start == nil { drawHint() }

        guard let rect = dragRect else { return }
        NSColor.clear.setFill()
        rect.fill(using: .copy)
        let outline = NSBezierPath(rect: rect)
        outline.lineWidth = 3
        NSColor.white.setStroke()
        outline.stroke()
        outline.lineWidth = 1
        Palette.brass.setStroke()
        outline.stroke()

        let badge = Self.badgeFrame(for: rect, in: bounds)
        Palette.brass.setFill()
        NSBezierPath(roundedRect: badge, xRadius: 4, yRadius: 4).fill()
        let label = NSAttributedString(string: "\(number)", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: Palette.canvas,
        ])
        let size = label.size()
        label.draw(at: CGPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2))
    }

    private func drawHint() {
        let hint = NSAttributedString(string: "Select a detail. Add a clear instruction.", attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: Palette.ink,
        ])
        let size = hint.size()
        let area = visibleBounds.intersection(bounds)
        let pill = CGRect(x: area.midX - size.width / 2 - 36, y: area.maxY - 16 - 32, width: size.width + 72, height: 32)
        let path = NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: 15.5, yRadius: 15.5)
        Palette.canvas.setFill()
        path.fill()
        Palette.border.setStroke()
        path.stroke()
        hint.draw(at: CGPoint(x: pill.midX - size.width / 2, y: pill.midY - size.height / 2))
    }
}
