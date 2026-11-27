import AppKit
import LunetaCore
import Observation

@MainActor
@Observable
final class AppModel {
    static let sessionsRoot = FileManager.default.temporaryDirectory.appendingPathComponent("Luneta", isDirectory: true)

    let session = Session(root: AppModel.sessionsRoot)
    private(set) var isAnnotating = false
    var status: String?
    /// The annotation whose comment field should take keyboard focus next.
    var focusRequest: UUID?
    var needsScreenPermission = false

    @ObservationIgnored var onAnnotatingChange: (Bool) -> Void = { _ in }
    @ObservationIgnored private lazy var overlay = SelectionOverlay { [weak self] rect, screen in
        self?.capture(rect, on: screen)
    }

    func toggleAnnotating() {
        if isAnnotating {
            overlay.hide()
            isAnnotating = false
        } else {
            guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
                needsScreenPermission = true
                status = "Luneta needs the Screen Recording permission to capture regions."
                return
            }
            needsScreenPermission = false
            status = nil
            overlay.show()
            isAnnotating = true
        }
        onAnnotatingChange(isAnnotating)
    }

    func stopAnnotating() {
        if isAnnotating { toggleAnnotating() }
    }

    private func capture(_ rect: CGRect, on screen: NSScreen) {
        Task {
            do {
                let png = try await ScreenCapture.png(of: rect, on: screen)
                let annotation = try session.addAnnotation(png: png)
                status = nil
                focusRequest = annotation.id
            } catch {
                status = "Capture failed: \(error.localizedDescription)"
            }
        }
    }

    func remove(_ id: UUID) {
        do { try session.remove(id) } catch { status = "Could not delete the image: \(error.localizedDescription)" }
    }

    func clear() {
        do {
            try session.clear()
            status = "Session cleared and its files deleted."
        } catch {
            status = "Could not delete \(session.folder.path): \(error.localizedDescription)"
        }
    }

    var canCopyPrompt: Bool { !session.prompt.isEmpty }

    func copyPrompt() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(session.prompt, forType: .string)
        status = "Prompt copied."
    }

    /// Each image goes on the clipboard as PNG data and as its file, so it pastes into
    /// inputs that accept either. Many inputs take only the first image of several.
    func copyImages(_ annotations: [Annotation]) {
        var items: [NSPasteboardItem] = []
        for annotation in annotations {
            guard let png = try? Data(contentsOf: annotation.imageURL) else {
                status = "Could not read \(annotation.imageURL.lastPathComponent)."
                return
            }
            let item = NSPasteboardItem()
            item.setData(png, forType: .png)
            item.setString(annotation.imageURL.absoluteString, forType: .fileURL)
            items.append(item)
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        status = items.count == 1 ? "Image copied." : "\(items.count) images copied."
    }

    func openScreenRecordingSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }
}
