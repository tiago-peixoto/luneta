import AppKit
import LunetaCore
import ScreenCaptureKit

@MainActor
enum ScreenCapture {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// The window server's list, front to back. Titles need Screen Recording, which a capture already has.
    static func windows(_ option: CGWindowListOption) -> [WindowAttribution.Window] {
        let list = CGWindowListCopyWindowInfo(option, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap { info in
            guard let id = info[kCGWindowNumber] as? CGWindowID, let pid = info[kCGWindowOwnerPID] as? pid_t,
                  let bounds = (info[kCGWindowBounds] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0 as CFDictionary) })
            else { return nil }
            return WindowAttribution.Window(
                id: id, pid: pid, bounds: bounds, layer: info[kCGWindowLayer] as? Int ?? 0,
                app: info[kCGWindowOwnerName] as? String ?? "", title: info[kCGWindowName] as? String
            )
        }
    }

    /// The windows that `rect` (AppKit global coordinates) shows, leaving out `hidden` as the image does.
    static func windows(under rect: CGRect, hiding hidden: [CGWindowID]) -> [WindowAttribution.Window] {
        guard let main = NSScreen.screens.first else { return [] }
        // The window list's origin is the top-left corner of the main display, which is the first screen.
        let flipped = CGRect(x: rect.minX, y: main.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        return WindowAttribution.marked(by: flipped, in: windows(.optionOnScreenOnly).filter { !hidden.contains($0.id) })
    }

    /// Captures `rect` (AppKit global coordinates, inside `screen`) as PNG data with its size in pixels.
    /// The windows in `hidden` are left out of the image. Every other window is captured, Luneta's panel included.
    static func png(of rect: CGRect, on screen: NSScreen, hiding hidden: [CGWindowID]) async throws -> (png: Data, size: Annotation.ImageSize) {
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
        return (png, Annotation.ImageSize(width: image.width, height: image.height, pixelsPerPoint: Double(scale)))
    }
}
