import AppKit
import ScreenCaptureKit

@MainActor
enum ScreenCapture {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// Captures `rect` (AppKit global coordinates, inside `screen`) as PNG data.
    /// The windows in `hidden` are left out of the image. Every other window is captured, Luneta's panel included.
    static func png(of rect: CGRect, on screen: NSScreen, hiding hidden: [CGWindowID]) async throws -> Data {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw Failure(errorDescription: "The selected screen is no longer available.")
        }
        let filter = SCContentFilter(display: display, excludingWindows: content.windows.filter { hidden.contains($0.windowID) })

        let config = SCStreamConfiguration()
        // sourceRect is in the display's own points, with the origin at its top-left corner.
        config.sourceRect = CGRect(
            x: rect.minX - screen.frame.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int((rect.width * scale).rounded())
        config.height = Int((rect.height * scale).rounded())
        config.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure(errorDescription: "The screenshot could not be encoded as PNG.")
        }
        return png
    }
}
