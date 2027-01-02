import AppKit
import LunetaCore

@MainActor
final class RecordingOverlay {
    let outline: NSWindow
    let controls: NSPanel
    let bar: RecordingBar
    private var clock: Task<Void, Never>?

    init(box: CGRect, display: CGRect, bounds: CGRect, otherScreens: [CGRect], shortcut: Bool, stop: @escaping () -> Void,
         discard: @escaping () -> Void) {
        // On a display edge the stroke has to move inside the selection to remain visible.
        let border = box.insetBy(dx: -3, dy: -3).intersection(display)
        outline = NSWindow(contentRect: border, styleMask: .borderless, backing: .buffered, defer: false)
        outline.ignoresMouseEvents = true
        outline.contentView = RecordingOutline(frame: CGRect(origin: .zero, size: outline.frame.size))
        let frame = Self.barFrame(box: box, bounds: bounds, otherScreens: otherScreens)
        controls = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        controls.becomesKeyOnlyIfNeeded = true
        controls.hidesOnDeactivate = false
        bar = RecordingBar(shortcut: shortcut, stop: stop, discard: discard)
        controls.contentView = bar
        for window in [outline, controls] {
            window.canHide = false
            window.isReleasedWhenClosed = false
            window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        }
    }

    static func barFrame(box: CGRect, bounds: CGRect, otherScreens: [CGRect]) -> CGRect {
        let size = RecordingBar.size
        let x = min(max(bounds.minX, box.minX), bounds.maxX - size.width)
        let y = min(max(bounds.minY, box.maxY - size.height), bounds.maxY - size.height)
        let candidates = [
            CGPoint(x: x, y: box.minY - size.height - 12),
            CGPoint(x: x, y: box.maxY + 12),
            CGPoint(x: box.maxX + 12, y: y),
            CGPoint(x: box.minX - size.width - 12, y: y),
        ]
        for point in candidates {
            let frame = CGRect(x: max(bounds.minX, min(point.x, bounds.maxX - size.width)),
                               y: max(bounds.minY, min(point.y, bounds.maxY - size.height)),
                               width: size.width, height: size.height)
            if bounds.contains(frame), !frame.intersects(box) { return frame }
        }
        // A full-screen box may leave no outside edge. The capture filter excludes the bar even then.
        let screen = otherScreens.first ?? bounds
        return CGRect(x: floor(screen.midX - size.width / 2), y: screen.maxY - size.height - 12,
                      width: size.width, height: size.height)
    }

    func show() {
        outline.orderFrontRegardless()
        controls.orderFrontRegardless()
    }

    func startClock() {
        let start = ContinuousClock.now
        clock = Task { [weak bar] in
            for second in 0...BoxRecorder.limit {
                do { try await Task.sleep(until: start + .seconds(second), clock: .continuous) }
                catch { return }
                bar?.showTime(second)
            }
        }
    }

    func hide() {
        clock?.cancel()
        controls.orderOut(nil)
        outline.orderOut(nil)
    }
}

private final class RecordingOutline: NSView {
    override func draw(_ dirtyRect: NSRect) {
        Palette.recording.setStroke()
        let frame = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
        frame.lineWidth = 3
        frame.stroke()
    }
}

final class RecordingBar: NSView {
    static let size = CGSize(width: 306, height: 44)
    private let timer = NSTextField(labelWithString: "Starting…")

    init(shortcut: Bool, stop: @escaping () -> Void, discard: @escaping () -> Void) {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        timer.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        timer.textColor = Palette.ink
        timer.frame = CGRect(x: 30, y: 14, width: 94, height: 16)
        let end = PillButton(title: "Stop", shortcut: shortcut ? HotKey.display : "", fill: Palette.brass, ink: Palette.canvas)
        end.onPress = stop
        end.frame = CGRect(x: 126, y: 6, width: 92, height: 32)
        let cancel = PillButton(title: "Discard", shortcut: "", fill: Palette.surface, ink: Palette.muted)
        cancel.onPress = discard
        cancel.frame = CGRect(x: 222, y: 6, width: 78, height: 32)
        [timer, end, cancel].forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func showTime(_ seconds: Int) {
        timer.stringValue = String(format: "0:%02d of 0:%02d", seconds, BoxRecorder.limit)
    }

    override func draw(_ dirtyRect: NSRect) {
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        Palette.surface.setFill()
        card.fill()
        Palette.border.setStroke()
        card.stroke()
        Palette.recording.setFill()
        NSBezierPath(ovalIn: CGRect(x: 14, y: 18, width: 8, height: 8)).fill()
    }
}
