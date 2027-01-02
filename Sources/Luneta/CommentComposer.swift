import AppKit

/// The same editor handles a single selection and the frames reviewed after recording.
final class CommentComposer: NSView, NSTextFieldDelegate {
    static let minimumWidth: CGFloat = 320
    private static let padding: CGFloat = 16
    private var fieldTop: CGFloat { 40 + (sheet.map { $0.frame.height + 12 } ?? 0) }
    private static let maximumLines = 6

    let field = NSTextField()
    var onHeightChange: () -> Void = {}
    var notice: String? {
        didSet {
            field.setAccessibilityHelp(notice)
            needsDisplay = true
        }
    }
    private let heading: String
    private let sheet: NSScrollView?
    private let recordButton: PillButton?
    private let onSave: (String) -> Void
    private let cancelButton: PillButton
    private let saveButton: PillButton

    init(number: Int, preview: RecordingPreview? = nil, onRecord: @escaping (String) -> Void = { _ in },
         onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        if let preview {
            let repeats = "\(preview.repeats) \(preview.repeats == 1 ? "repeat" : "repeats") left out"
            heading = "RECORDING \(number)   ·   \(preview.draft.recording.summary)   ·   \(repeats)"
            sheet = RecordingGrid.scrollView(for: preview.draft.recording)
            recordButton = nil
        } else {
            heading = "ANNOTATION \(number)"
            sheet = nil
            recordButton = PillButton(title: "Record", shortcut: "", fill: Palette.wash, ink: Palette.ink, dot: true)
        }
        self.onSave = onSave
        cancelButton = PillButton(title: "Cancel", shortcut: "Esc", fill: Palette.surface, ink: Palette.muted)
        saveButton = PillButton(title: "Save", shortcut: "↵", fill: Palette.brass, ink: Palette.canvas)
        super.init(frame: .zero)
        if let sheet { addSubview(sheet) }
        if let recordButton {
            recordButton.onPress = { [weak self] in onRecord(self?.comment ?? "") }
            recordButton.setAccessibilityHelp("Record this box for up to 15 seconds without sound")
            addSubview(recordButton)
        }
        cancelButton.onPress = onCancel
        saveButton.onPress = { [weak self] in self?.save() }

        field.font = .systemFont(ofSize: 12)
        field.textColor = Palette.ink
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = false
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.lineBreakMode = .byWordWrapping
        field.placeholderAttributedString = NSAttributedString(string: preview == nil ? "What should change here?" : "What should change in this interaction?", attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: Palette.muted,
        ])
        field.delegate = self
        field.setAccessibilityLabel("Comment for annotation \(number)")
        cancelButton.setAccessibilityHelp("Escape")
        saveButton.setAccessibilityHelp("Return")
        [field, cancelButton, saveButton].forEach(addSubview)

        wantsLayer = true
        shadow = {
            let shadow = NSShadow()
            shadow.shadowColor = Palette.rgb(0x08130D).withAlphaComponent(0.13)
            shadow.shadowOffset = CGSize(width: 0, height: -8)
            shadow.shadowBlurRadius = 20
            return shadow
        }()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    // Without these, clicks on the card reach the marquee behind it, which starts a new selection.
    override func mouseDown(with event: NSEvent) {
        if field.currentEditor() == nil { window?.makeFirstResponder(field) }
    }
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    private func fieldHeight(forWidth width: CGFloat) -> CGFloat {
        let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: field.font!))
        // While typing, the text lives in the field editor; the cell catches up only when editing ends.
        let cell = field.cell!.copy() as! NSCell
        cell.stringValue = comment
        let measured = cell.cellSize(forBounds: CGRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height
        let height = min(max(measured, 28), lineHeight * CGFloat(Self.maximumLines))
        return ceil(height / 4) * 4
    }

    private func fieldWidth(forWidth width: CGFloat) -> CGFloat { width - 2 * Self.padding + 4 }

    /// The card's height at `width`, which grows with the comment's lines.
    func height(forWidth width: CGFloat) -> CGFloat {
        fieldTop + fieldHeight(forWidth: fieldWidth(forWidth: width)) + 16 + 32 + Self.padding
    }

    override func layout() {
        super.layout()
        let width = fieldWidth(forWidth: bounds.width)
        // The text cell insets its text by 2 points, so the field starts 2 points outside the padding.
        field.frame = CGRect(x: Self.padding - 2, y: fieldTop, width: width, height: fieldHeight(forWidth: width))
        let buttonsTop = field.frame.maxY + 16
        cancelButton.frame = CGRect(x: Self.padding, y: buttonsTop, width: 92, height: 32)
        recordButton?.frame = CGRect(x: cancelButton.frame.maxX + 4, y: buttonsTop, width: 88, height: 32)
        saveButton.frame = CGRect(x: bounds.width - Self.padding - 96, y: buttonsTop, width: 96, height: 32)
    }

    override func draw(_ dirtyRect: NSRect) {
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7.5, yRadius: 7.5)
        Palette.surface.setFill()
        card.fill()
        Palette.border.setStroke()
        card.stroke()
        NSAttributedString(string: [heading, notice].compactMap(\.self).joined(separator: "   ·   "), attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: Palette.muted,
        ]).draw(baselineAt: CGPoint(x: Self.padding, y: 28))
    }

    func controlTextDidChange(_ notification: Notification) { onHeightChange() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(insertNewline(_:)) else { return false }
        save()
        return true
    }

    private var comment: String { (field.currentEditor() as? NSTextView)?.string ?? field.stringValue }

    private func save() { onSave(comment) }
}

/// A 32-point action with the same centred label and shortcut as panel buttons.
final class PillButton: NSButton {
    var onPress: () -> Void = {}
    private let shortcut: String
    private let fill: NSColor
    private let ink: NSColor

    private let dot: Bool

    init(title: String, shortcut: String, fill: NSColor, ink: NSColor, dot: Bool = false) {
        self.dot = dot
        self.shortcut = shortcut
        self.fill = fill
        self.ink = ink
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        focusRingType = .default
        target = self
        self.action = #selector(press)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func press() { onPress() }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        (isHighlighted ? fill.blended(withFraction: 0.15, of: ink) ?? fill : fill).setFill()
        shape.fill()
        let label = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: ink,
        ])
        let key = NSAttributedString(string: shortcut, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: ink])
        let keyWidth = shortcut.isEmpty ? 0 : 8 + key.size().width
        let left = (bounds.width - label.size().width - keyWidth + (dot ? 14 : 0)) / 2
        if dot {
            Palette.recording.setFill()
            NSBezierPath(ovalIn: CGRect(x: left - 14, y: 12, width: 8, height: 8)).fill()
        }
        label.draw(baselineAt: CGPoint(x: left, y: 21))
        key.draw(baselineAt: CGPoint(x: left + label.size().width + 8, y: 21))
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill() }
}

private extension NSAttributedString {
    /// Draws one line with its baseline at `point`: without `.usesLineFragmentOrigin`, the rect's origin is the baseline.
    func draw(baselineAt point: CGPoint) {
        draw(with: CGRect(x: point.x, y: point.y, width: 10_000, height: 0), options: [], context: nil)
    }
}
