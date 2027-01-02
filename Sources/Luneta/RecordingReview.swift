import AppKit
import LunetaCore

final class RecordingReview: NSWindow {
    let composer: CommentComposer

    init(number: Int, preview: RecordingPreview, comment: String, bounds: CGRect,
         save: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        composer = CommentComposer(number: number, preview: preview, onSave: save, onCancel: cancel)
        composer.field.stringValue = comment
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = SelectionOverlay.level
        backgroundColor = .clear
        isOpaque = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        composer.onHeightChange = { [weak self] in
            guard let self else { return }
            let width: CGFloat = 436
            let height = composer.height(forWidth: width)
            setFrame(CGRect(x: floor(bounds.midX - width / 2), y: floor(bounds.midY - height / 2),
                            width: width, height: height), display: true)
        }
        contentView = composer
        composer.onHeightChange()
        makeFirstResponder(composer.field)
    }

    override var canBecomeKey: Bool { true }
}

final class RecordingGrid: NSView {
    override var isFlipped: Bool { true }

    static func scrollView(for recording: Recording) -> NSScrollView {
        let rows = (recording.frames.count + 2) / 3
        let height = CGFloat(rows) * 108
        let scroll = NSScrollView(frame: CGRect(x: 16, y: 40, width: 404, height: min(240, height)))
        scroll.hasVerticalScroller = rows > 2
        scroll.drawsBackground = false
        let grid = RecordingGrid(frame: CGRect(x: 0, y: 0, width: 388, height: height))
        scroll.documentView = grid
        for (index, frame) in recording.frames.enumerated() {
            let x = (index % 3) * 132
            let y = (index / 3) * 108
            let image = NSImageView(frame: CGRect(x: x, y: y, width: 124, height: 78))
            image.imageScaling = .scaleProportionallyUpOrDown
            image.setAccessibilityLabel("Frame \(index + 1) at \(frame.time)")
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                           kCGImageSourceThumbnailMaxPixelSize: 248]
            if let source = CGImageSourceCreateWithURL(frame.url as CFURL, nil),
               let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                image.image = NSImage(cgImage: thumbnail, size: .zero)
            }
            let label = NSTextField(labelWithString: frame.time)
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            label.textColor = Palette.muted
            label.alignment = .center
            label.frame = CGRect(x: x, y: y + 82, width: 124, height: 16)
            grid.addSubview(image)
            grid.addSubview(label)
        }
        return scroll
    }
}
