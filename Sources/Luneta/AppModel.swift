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
    /// The newest annotation, which the panel scrolls into view.
    var lastAdded: UUID?
    var needsScreenPermission = false

    @ObservationIgnored var onAnnotatingChange: (Bool) -> Void = { _ in }
    @ObservationIgnored private lazy var overlay = SelectionOverlay(
        onSelect: { [weak self] rect, screen in self?.capture(rect, on: screen) },
        onCommit: { [weak self] comment in self?.commit(comment) }
    )
    /// The capture of the current selection, saved only when its comment is committed.
    @ObservationIgnored private var pendingCapture: Task<Data, Error>?

    func toggleAnnotating() {
        if isAnnotating {
            overlay.hide()
            pendingCapture?.cancel()
            pendingCapture = nil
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

    // Captured as soon as the marquee is drawn, so the image shows the screen as it was selected.
    private func capture(_ rect: CGRect, on screen: NSScreen) {
        pendingCapture?.cancel()
        pendingCapture = Task { try await ScreenCapture.png(of: rect, on: screen) }
    }

    private func commit(_ comment: String) {
        guard let capture = pendingCapture else { return }
        pendingCapture = nil
        stopAnnotating()
        Task {
            do {
                let annotation = try session.addAnnotation(png: try await capture.value, comment: comment)
                status = nil
                lastAdded = annotation.id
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
