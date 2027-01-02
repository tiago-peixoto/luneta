import AppKit
import LunetaCore
import Observation

@MainActor
@Observable
final class AppModel {
    static let folderBookmarkKey = "imageFolderBookmark"

    enum CopyFeedback: Equatable {
        case prompt
        case images(Int)
    }

    let session = Session()
    private(set) var isAnnotating = false
    /// A problem the user should know about, shown until the next action replaces it.
    var status: String?
    /// The newest annotation, which the panel scrolls into view.
    var lastAdded: UUID?
    var needsScreenPermission = false
    var hotKeyAvailable = true
    /// What the last copy put on the clipboard, shown in place of the copy button's label for a moment.
    private(set) var copyFeedback: CopyFeedback?

    @ObservationIgnored var onAnnotatingChange: (Bool) -> Void = { _ in }
    private(set) var recorder: BoxRecorder?
    private(set) var review: RecordingReview?
    var isRecording: Bool { recorder != nil && review == nil }
    var cardAfterRecording: NSWindow? { review ?? overlay.reopenedCard }

    @ObservationIgnored private(set) lazy var overlay = SelectionOverlay(
        onSelect: { [weak self] rect, screen in self?.capture(rect, on: screen) },
        onRecord: { [weak self] comment, box, screen in self?.record(comment, box: box, screen: screen) },
        onCommit: { [weak self] comment in self?.commit(comment) },
        onCancel: { [weak self] in self?.stopAnnotating() }
    )
    /// The capture of the current selection, saved only when its comment is committed.
    @ObservationIgnored private var pendingCapture: Task<(png: Data, size: Annotation.ImageSize, sources: [Annotation.Source]), Error>?
    @ObservationIgnored private var feedbackReset: Task<Void, Never>?
    /// The folder whose security-scoped access is held, released when another folder replaces it.
    @ObservationIgnored private var accessedFolder: URL?
    /// The open panel is up, so the shortcut or the menu must not open a second one.
    @ObservationIgnored private var isChoosingFolder = false

    func toggleAnnotating() {
        if isRecording {
            recorder?.stop()
            return
        }
        if let card = cardAfterRecording {
            onAnnotatingChange(true)
            card.makeKeyAndOrderFront(nil)
            return
        }
        if isAnnotating {
            stopAnnotating()
            return
        }
        if session.folder == nil && !chooseImageFolder() {
            status = Self.noFolderStatus
        } else if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() {
            needsScreenPermission = false
            status = nil
            overlay.show(number: session.annotations.count + 1)
            isAnnotating = true
        } else {
            // Preflight stays false after a grant until Luneta restarts, so false can also mean "granted".
            needsScreenPermission = true
        }
        // Also when permission is missing: the owner shows the panel, which explains the recovery.
        onAnnotatingChange(isAnnotating)
    }

    func stopAnnotating() {
        guard isAnnotating, !isRecording else { return }
        review?.orderOut(nil)
        review = nil
        recorder?.cleanUp()
        recorder = nil
        overlay.hide()
        pendingCapture?.cancel()
        pendingCapture = nil
        isAnnotating = false
        onAnnotatingChange(false)
    }

    // Captured as soon as the marquee is drawn, so the image shows the screen as it was selected.
    private func capture(_ rect: CGRect, on screen: NSScreen) {
        pendingCapture?.cancel()
        let overlayWindows = overlay.windowIDs
        // Read now, not in the task, so the windows match the instant the marquee was drawn.
        let sources = ScreenCapture.sources(of: rect, hiding: overlayWindows)
        pendingCapture = Task {
            let image = try await ScreenCapture.png(of: rect, on: screen, hiding: overlayWindows)
            return (image.png, image.size, sources)
        }
    }

    private func record(_ comment: String, box: CGRect, screen: NSScreen) {
        guard recorder == nil else { return }
        let recorder = BoxRecorder()
        let controls = RecordingOverlay(
            box: box, display: screen.frame, bounds: screen.visibleFrame,
            otherScreens: NSScreen.screens.filter { $0 != screen }.map(\.visibleFrame),
            shortcut: hotKeyAvailable, stop: recorder.stop, discard: recorder.discard
        )
        controls.show()
        beginRecording(recorder)
        Task {
            let hidden = [controls.outline, controls.controls].map { CGWindowID($0.windowNumber) }
            let sources = ScreenCapture.sources(of: box, hiding: hidden)
            var failure: Error?
            do {
                let preview = try await recorder.record(box: box, screen: screen,
                                                        started: controls.startClock, ended: controls.hide)
                if let preview, !recorder.discarded {
                    let display = NSScreen.screens.contains(screen) ? screen : NSScreen.main
                    showPreview(preview, comment: comment, sources: sources, bounds: display?.visibleFrame ?? screen.visibleFrame)
                    review?.makeKeyAndOrderFront(nil)
                    return
                }
            } catch {
                failure = error
            }
            controls.hide()
            endRecording(failure: failure)
        }
    }

    func beginRecording(_ recorder: BoxRecorder) {
        status = nil
        overlay.suspend()
        isAnnotating = true
        self.recorder = recorder
        onAnnotatingChange(true)
    }

    func endRecording(failure: Error? = nil) {
        guard let recorder else { return }
        recorder.cleanUp()
        self.recorder = nil
        guard !recorder.discarded else {
            stopAnnotating()
            return
        }
        if let failure { status = "Recording failed: \(failure.localizedDescription)" }
        onAnnotatingChange(true)
        overlay.resume(notice: "Nothing was recorded")
    }

    func showPreview(_ preview: RecordingPreview, comment: String, sources: [Annotation.Source], bounds: CGRect) {
        review = RecordingReview(
            number: session.annotations.count + 1, preview: preview, comment: comment, bounds: bounds,
            save: { [weak self] text in self?.saveRecording(preview, comment: text, sources: sources) },
            cancel: { [weak self] in self?.stopAnnotating() }
        )
        onAnnotatingChange(true)
    }

    private func saveRecording(_ preview: RecordingPreview, comment: String, sources: [Annotation.Source]) {
        guard let recorder, review != nil else { return }
        self.recorder = nil
        stopAnnotating()
        defer { recorder.cleanUp() }
        saveCapture { try session.addAnnotation(recording: preview.draft, comment: comment, sources: sources) }
    }

    private func commit(_ comment: String) {
        guard let capture = pendingCapture else { return }
        pendingCapture = nil
        stopAnnotating()
        Task {
            do {
                save(try await capture.value, comment: comment)
            } catch {
                status = "Capture failed: \(error.localizedDescription)"
            }
        }
    }

    private func save(_ image: (png: Data, size: Annotation.ImageSize, sources: [Annotation.Source]), comment: String) {
        saveCapture { try session.addAnnotation(png: image.png, comment: comment, sources: image.sources, imageSize: image.size) }
    }

    /// Keep the original files available across folder changes until Save succeeds or the user discards them.
    private func saveCapture(_ add: () throws -> Annotation) {
        while true {
            do {
                let annotation = try add()
                status = nil
                lastAdded = annotation.id
                return
            } catch {
                let alert = NSAlert()
                alert.messageText = "Luneta could not save this capture"
                alert.informativeText = "\(error.localizedDescription) Choose a folder to save it in, or discard it."
                alert.addButton(withTitle: "Choose Folder…")
                alert.addButton(withTitle: "Discard Capture").hasDestructiveAction = true
                NSApp.activate()
                guard alert.runModal() == .alertFirstButtonReturn else {
                    status = "The capture was discarded."
                    return
                }
                chooseImageFolder()
            }
        }
    }

    #if DirectDownload
    /// Opens the folder chosen with Change folder, or the default folder, and asks for a folder only when Luneta can write in neither.
    func openImageFolder() {
        // ~/Luneta is the one folder the sandbox exception in Luneta.entitlements opens.
        let defaultFolder = Self.homeFolder.appendingPathComponent("Luneta", isDirectory: true)
        let defaultImages = "~/Luneta"
        do {
            // The bookmark stays saved when it fails, so a folder on a disk that is not connected works again once it is.
            let launch = try ImageFolder.openAtLaunch(
                bookmark: UserDefaults.standard.data(forKey: Self.folderBookmarkKey), defaultFolder: defaultFolder
            )
            use(launch.folder, bookmark: launch.refreshedBookmark)
            if launch.bookmarkFailed {
                status = "Chosen folder not found. Saving to \(defaultImages)."
            }
        } catch {
            let problem = "Luneta cannot save captures in \(defaultImages): \(error.localizedDescription)"
            if !chooseImageFolder(message: problem) { status = Self.noFolderStatus }
        }
    }
    #else
    /// Opens the folder the person chose before, or asks for one with `choose`, which returns false when they cancel.
    func openImageFolder(
        bookmark: Data? = UserDefaults.standard.data(forKey: AppModel.folderBookmarkKey),
        choose: ((String) -> Bool)? = nil
    ) {
        // The sandbox opens no folder until the person picks it, and ~/Luneta can exist from the direct download,
        // so falling back to it here would look fine until the first capture failed to save.
        let choose = choose ?? { self.chooseImageFolder(message: $0) }
        if let saved = ImageFolder.openSaved(bookmark) {
            use(saved.folder, bookmark: saved.refreshed)
        } else if !choose(bookmark == nil ? Self.firstFolderMessage : Self.lostFolderMessage) {
            status = Self.noFolderStatus
        }
    }

    static let firstFolderMessage = """
        Where should Luneta save your captures? \
        Pick a folder, or click New Folder to make one, such as Luneta in your home folder.
        """
    static let lostFolderMessage = """
        Luneta can't open the folder you chose before. It may have been moved or deleted, or its disk may be disconnected. \
        Pick it again, or pick another folder.
        """
    #endif

    /// Shows the open panel until the person picks a folder Luneta can write in, or cancels.
    @discardableResult
    func chooseImageFolder(message: String? = nil) -> Bool {
        guard !isChoosingFolder else { return false }
        isChoosingFolder = true
        defer { isChoosingFolder = false }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        panel.directoryURL = Self.homeFolder
        var message = message
        while true {
            panel.message = [message, Self.folderAdvice].compactMap(\.self).joined(separator: "\n")
            NSApp.activate()
            guard panel.runModal() == .OK, let chosen = panel.url else { return false }
            do {
                use(chosen, bookmark: try ImageFolder.bookmark(for: chosen))
                if status == Self.noFolderStatus { status = nil }
                return true
            } catch {
                chosen.stopAccessingSecurityScopedResource()
                message = "Luneta cannot save captures in \(chosen.path): \(error.localizedDescription)"
            }
        }
    }

    /// Sets `folder` as the session root, and stores `bookmark` when there is a new one.
    private func use(_ folder: URL, bookmark: Data?) {
        if let bookmark { UserDefaults.standard.set(bookmark, forKey: Self.folderBookmarkKey) }
        session.setRoot(folder)
        accessedFolder?.stopAccessingSecurityScopedResource()
        accessedFolder = folder
    }

    static let noFolderStatus = "Choose a folder for captures to annotate."

    static let folderAdvice = """
        Luneta saves each session in a folder of its own inside the folder you choose, \
        keeps every session there, and coding agents and other apps can read them.
        Choose a folder outside Desktop and Documents that iCloud Drive, Dropbox or a backup tool does not sync, \
        or that tool uploads your captures.
        """

    /// Inside the sandbox, `homeDirectoryForCurrentUser` is the app's container, not the person's home folder.
    static var homeFolder: URL {
        URL(fileURLWithPath: String(cString: getpwuid(getuid())!.pointee.pw_dir), isDirectory: true)
    }

    func remove(_ id: UUID) {
        do { try session.remove(id) } catch { status = "Could not delete the capture: \(error.localizedDescription)" }
    }

    func newSession() {
        session.startNew()
        status = nil
        feedbackReset?.cancel()
        copyFeedback = nil
    }

    var canCopyPrompt: Bool { !session.prompt.isEmpty }

    func copyPrompt(to pasteboard: NSPasteboard = .general) {
        guard canCopyPrompt else { return }
        let prompt = session.prompt
        Clipboard.write(text: prompt, to: pasteboard)
        showFeedback(.prompt)
        do { try session.savePrompt(prompt) } catch { status = "Could not save the prompt: \(error.localizedDescription)" }
    }

    func copyImages(_ annotations: [Annotation], to pasteboard: NSPasteboard = .general) {
        guard !annotations.isEmpty else { return }
        do {
            let images = annotations.flatMap(\.imageURLs)
            try Clipboard.write(images: images, to: pasteboard)
            showFeedback(.images(images.count))
        } catch {
            status = error.localizedDescription
        }
    }

    private func showFeedback(_ feedback: CopyFeedback) {
        status = nil
        copyFeedback = feedback
        feedbackReset?.cancel()
        feedbackReset = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copyFeedback = nil }
        }
    }

    // A new Screen Recording grant reaches only a new process.
    #if DirectDownload
    static let quitStep = "2 Return here, then quit and reopen."
    static let quitTitle = "Quit and reopen"

    func quitForScreenPermission() {
        let reopen = Process()
        reopen.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Waits until this process is gone, so the new one can register the hot key.
        reopen.arguments = [
            "-c", "while /bin/kill -0 \(getpid()) 2>/dev/null; do /bin/sleep 0.1; done; /usr/bin/open \"$0\"",
            Bundle.main.bundlePath,
        ]
        do {
            try reopen.run()
        } catch {
            status = "Could not reopen Luneta: \(error.localizedDescription). Quit it and open it again."
            return
        }
        NSApp.terminate(nil)
    }
    #else
    static let quitStep = "2 Quit Luneta, then open it again."
    static let quitTitle = "Quit Luneta"

    // App Review Guideline 2.4.5(iii) forbids processes that keep running without consent after the person quits.
    // Clicking a reopen button may count as consent, but this build takes the cautious reading and starts no process.
    func quitForScreenPermission() { NSApp.terminate(nil) }
    #endif

    func openScreenRecordingSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }
}

/// What Luneta puts on the clipboard. Each write replaces everything that was there.
enum Clipboard {
    struct ReadFailure: LocalizedError {
        let file: String
        var errorDescription: String? { "Could not read \(file)." }
    }

    /// Text alone: with images beside it, rich text views paste only the images and drop the text.
    static func write(text: String, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// One item per image, each as PNG data and as its file, so it pastes into inputs that accept either.
    static func write(images urls: [URL], to pasteboard: NSPasteboard) throws {
        let items = try urls.map { url in
            guard let png = try? Data(contentsOf: url) else { throw ReadFailure(file: url.lastPathComponent) }
            let item = NSPasteboardItem()
            item.setData(png, forType: .png)
            item.setString(url.absoluteString, forType: .fileURL)
            return item
        }
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
    }
}
