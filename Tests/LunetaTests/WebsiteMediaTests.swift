import AppKit
import LunetaCore
import SwiftUI
import Testing
@testable import Luneta

@MainActor
struct WebsiteMediaTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LUNETA_MEDIA_OUTPUT"] != nil))
    func renderWebsiteMedia() throws {
        let output = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["LUNETA_MEDIA_OUTPUT"]))
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let model = AppModel()
        let sessionRoot = output.appendingPathComponent("session", isDirectory: true)
        model.session.setRoot(sessionRoot)
        model.session.note = "Make this page feel a little less cramped."
        let pasteboard = NSPasteboard(name: .init("luneta-website-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }

        let panel = Panel(contentRect: .zero,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = Palette.canvas
        let content = NSHostingView(rootView: PanelView(model: model).environment(\.colorScheme, .dark))
        content.sizingOptions = []
        panel.contentView = content
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .trailing
        accessory.view = NSHostingView(rootView: OverflowDots().environment(\.colorScheme, .dark)
            .offset(y: Panel.controlCentre - 14).frame(width: 42, height: 28))
        accessory.view.frame.size = CGSize(width: 42, height: 28)
        panel.addTitlebarAccessoryViewController(accessory)
        panel.setFrame(CGRect(x: -5000, y: -5000, width: 360, height: 480), display: false)
        defer { panel.close() }

        let stage = WebsiteStage(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let window = NSWindow(contentRect: stage.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = stage
        window.appearance = NSAppearance(named: .darkAqua)
        defer { window.close() }
        let marquee = MarqueeView(number: 1, visibleBounds: stage.bounds, onCommit: { _ in }, onCancel: {})
        marquee.frame = stage.bounds
        let overlayWindow = NSWindow(contentRect: stage.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        overlayWindow.isReleasedWhenClosed = false
        overlayWindow.contentView = marquee
        overlayWindow.appearance = NSAppearance(named: .darkAqua)
        defer { overlayWindow.close() }

        func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.06))
            content.layoutSubtreeIfNeeded()
            panel.layoutIfNeeded()
            stage.layoutSubtreeIfNeeded()
            marquee.layoutSubtreeIfNeeded()
        }
        settle()
        let panelView = try #require(content.superview)
        let background = try bitmap(stage)
        let selection = CGRect(x: 50, y: 254, width: 330, height: 57)
        let scale = CGFloat(background.pixelsWide) / stage.bounds.width
        let cropRect = CGRect(x: selection.minX * scale, y: (600 - selection.maxY) * scale,
                              width: selection.width * scale, height: selection.height * scale)
        let crop = try #require(background.cgImage?.cropping(to: cropRect))
        let thumbnail = try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
        let comment = "Give this button some breathing room."

        func event(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                           windowNumber: overlayWindow.windowNumber, context: nil, eventNumber: 0,
                                           clickCount: 1, pressure: 1))
        }
        var copiedFrame: NSBitmapImageRep?
        for frame in 0..<90 {
            let frameURL = output.appendingPathComponent(String(format: "frame-%03d.png", frame))
            if let copiedFrame {
                try png(copiedFrame, to: frameURL)
                continue
            }
            if frame == 5 {
                marquee.mouseDown(with: try event(.leftMouseDown, at: CGPoint(x: selection.minX, y: selection.maxY)))
            }
            if (5..<15).contains(frame) {
                let progress = CGFloat(frame - 4) / 10
                marquee.mouseDragged(with: try event(.leftMouseDragged,
                    at: CGPoint(x: selection.minX + selection.width * progress, y: selection.maxY - selection.height * progress)))
            }
            if frame == 15 {
                marquee.mouseUp(with: try event(.leftMouseUp, at: CGPoint(x: selection.maxX, y: selection.minY)))
                overlayWindow.makeFirstResponder(nil)
            }
            if (20..<50).contains(frame) {
                let composer = try #require(marquee.composer)
                composer.field.stringValue = String(comment.prefix((frame - 19) * comment.count / 30))
                composer.needsLayout = true
                composer.needsDisplay = true
            }
            if frame == 60 {
                try model.session.addAnnotation(png: thumbnail, comment: comment,
                    sources: [try #require(Annotation.Source(app: "Browser", window: "Field Notes"))],
                    imageSize: .init(width: crop.width, height: crop.height, pixelsPerPoint: Double(scale)))
            }
            if frame == 72 {
                model.copyPrompt(to: pasteboard)
                #expect(model.copyFeedback == .prompt)
                // Hold the confirmation after its text transition, independent of encoding speed.
                for _ in 0..<4 { settle() }
            }
            settle()
            let image = try composite(stage: stage, panel: panelView, overlay: frame < 60 ? marquee : nil)
            try png(image, to: frameURL)
            if frame == 72 { copiedFrame = image }
            if frame == 55 { try png(image, to: output.appendingPathComponent("clip-poster.png")) }
        }
        #expect(pasteboard.string(forType: .string) == model.session.prompt)
        #expect(model.session.saveError == nil)

        model.newSession()
        model.session.note = "Make this page feel a little less cramped."
        try model.session.addAnnotation(png: thumbnail, comment: comment,
            sources: [try #require(Annotation.Source(app: "Browser", window: "Field Notes"))])
        let cardCrop = try #require(background.cgImage?.cropping(to:
            CGRect(x: 60 * scale, y: 410 * scale, width: 312 * scale, height: 90 * scale)))
        try model.session.addAnnotation(
            png: try #require(NSBitmapImageRep(cgImage: cardCrop).representation(using: .png, properties: [:])),
            comment: "Keep this card aligned with the heading.",
            sources: [try #require(Annotation.Source(app: "Browser", window: "Field Notes"))])
        window.setContentSize(CGSize(width: 960, height: 600))
        for _ in 0..<6 { settle() }
        let hero = try composite(stage: stage, panel: panelView)
        #expect(hero.pixelsWide == 1440 && hero.pixelsHigh == 900)
        try png(hero, to: output.appendingPathComponent("still.png"))
    }

    private func bitmap(_ view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    private func png(_ bitmap: NSBitmapImageRep, to url: URL) throws {
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }

    private func composite(stage: NSView, panel: NSView, overlay: NSView? = nil) throws -> NSBitmapImageRep {
        let background = try bitmap(stage)
        let panelBitmap = try bitmap(panel)
        let overlayBitmap = try overlay.map { try bitmap($0) }
        let result = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(stage.bounds.width * 1.5),
            pixelsHigh: 900, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: result))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: 1.5, y: 1.5)
        func draw(_ bitmap: NSBitmapImageRep, in rect: CGRect) throws {
            NSImage(cgImage: try #require(bitmap.cgImage), size: rect.size)
                .draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        }
        try draw(background, in: stage.bounds)
        if let overlayBitmap { try draw(overlayBitmap, in: stage.bounds) }
        let rect = CGRect(x: stage.bounds.width - 392, y: 60, width: 360, height: 480)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
        shadow.shadowOffset = CGSize(width: 0, height: -10)
        shadow.shadowBlurRadius = 22
        shadow.set()
        try draw(panelBitmap, in: rect)
        return result
    }
}

@MainActor
private final class WebsiteStage: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 0.84, green: 0.86, blue: 0.87, alpha: 1).setFill()
        bounds.fill()
        NSColor(srgbRed: 0.97, green: 0.97, blue: 0.95, alpha: 1).setFill()
        NSBezierPath(roundedRect: CGRect(x: 32, y: 64, width: bounds.width - 432, height: 472), xRadius: 12, yRadius: 12).fill()
        text("FIELD NOTES", x: 60, y: 490, size: 10)
        text("A little space", x: 60, y: 411, size: 34, serif: true)
        text("to think.", x: 60, y: 370, size: 34, serif: true)
        text("Good ideas need room to grow.", x: 60, y: 331, size: 14)
        NSColor(srgbRed: 0.22, green: 0.31, blue: 0.29, alpha: 1).setFill()
        NSBezierPath(roundedRect: CGRect(x: 60, y: 265, width: 156, height: 36), xRadius: 6, yRadius: 6).fill()
        text("Explore the collection", x: 70, y: 277, size: 12, light: true)
        text("Take your time. Make something good.", x: 60, y: 226, size: 12)
        NSColor(srgbRed: 0.89, green: 0.90, blue: 0.87, alpha: 1).setFill()
        NSBezierPath(roundedRect: CGRect(x: 60, y: 100, width: 312, height: 90), xRadius: 8, yRadius: 8).fill()
        text("Less noise. More room.", x: 78, y: 153, size: 18, serif: true)
        text("Notes for whatever comes next.", x: 78, y: 126, size: 12)
    }

    private func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat, serif: Bool = false, light: Bool = false) {
        let font = serif ? NSFont(name: "Georgia", size: size)! : NSFont.systemFont(ofSize: size)
        NSAttributedString(string: value, attributes: [
            .font: font,
            .foregroundColor: light ? NSColor.white : NSColor(srgbRed: 0.22, green: 0.27, blue: 0.25, alpha: 1),
        ]).draw(at: CGPoint(x: x, y: y))
    }
}
