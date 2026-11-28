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
    /// Set once the user has agreed to lose the session, so quitting does not ask twice.
    @ObservationIgnored var quitConfirmed = false
    @ObservationIgnored private lazy var overlay = SelectionOverlay(
        onSelect: { [weak self] rect, screen in self?.capture(rect, on: screen) },
        onCommit: { [weak self] comment in self?.commit(comment) },
        onCancel: { [weak self] in self?.stopAnnotating() }
    )
    /// The capture of the current selection, saved only when its comment is committed.
    @ObservationIgnored private var pendingCapture: Task<(png: Data, size: Annotation.ImageSize, sources: [Annotation.Source]), Error>?
    @ObservationIgnored private var feedbackReset: Task<Void, Never>?
    /// Folders the person chose, the current one last. Access to a replaced folder is held until Clear,
    /// which deletes the session's images there.
    @ObservationIgnored private var chosenFolders: [URL] = []
    /// The open panel is up, so the shortcut or the menu must not open a second one.
    @ObservationIgnored private var isChoosingFolder = false

    func toggleAnnotating() {
        if isAnnotating {
            overlay.hide()
            pendingCapture?.cancel()
            pendingCapture = nil
            isAnnotating = false
        } else if session.folder == nil && !chooseImageFolder() {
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
        if isAnnotating { toggleAnnotating() }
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

    /// Asks for another folder while saving fails, so a capture is lost only when the person discards it.
    private func save(_ image: (png: Data, size: Annotation.ImageSize, sources: [Annotation.Source]), comment: String) {
        while true {
            do {
                let annotation = try session.addAnnotation(png: image.png, comment: comment, sources: image.sources, imageSize: image.size)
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

    /// Opens the folder chosen with Change folder, or Pictures, and asks for a folder only when Luneta can write in neither.
    func openImageFolder() {
        let pictures = Self.homeFolder.appendingPathComponent("Pictures", isDirectory: true)
        do {
            // The bookmark stays saved when it fails, so a folder on a disk that is not connected works again once it is.
            let launch = try ImageFolder.openAtLaunch(
                bookmark: UserDefaults.standard.data(forKey: Self.folderBookmarkKey), defaultFolder: pictures
            )
            try use(launch.folder, bookmark: launch.refreshedBookmark)
            if launch.bookmarkFailed { status = "Chosen folder not found. Saving to Pictures/\(ImageFolder.subfolderName)." }
        } catch {
            let problem = "Luneta cannot save captures in \(pictures.path): \(error.localizedDescription)"
            if !chooseImageFolder(problem: problem) { status = Self.noFolderStatus }
        }
        // At launch, before this run saved anything, so every session folder there is left from a crash.
        if let images = session.folder?.deletingLastPathComponent() {
            do { try Session.removeLeftovers(in: images) } catch {
                status = "Could not delete images left from an earlier session: \(error.localizedDescription)"
            }
        }
    }

    /// Shows the open panel until the person picks a folder Luneta can write in, or cancels.
    @discardableResult
    func chooseImageFolder(problem: String? = nil) -> Bool {
        guard !isChoosingFolder else { return false }
        isChoosingFolder = true
        defer { isChoosingFolder = false }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        panel.directoryURL = Self.homeFolder
        var problem = problem
        while true {
            panel.message = [problem, Self.folderAdvice].compactMap(\.self).joined(separator: "\n")
            NSApp.activate()
            guard panel.runModal() == .OK, let chosen = panel.url else { return false }
            do {
                try use(chosen, bookmark: ImageFolder.bookmark(for: chosen))
                if status == Self.noFolderStatus { status = nil }
                return true
            } catch {
                chosen.stopAccessingSecurityScopedResource()
                problem = "Luneta cannot save captures in \(chosen.path): \(error.localizedDescription)"
            }
        }
    }

    /// Sends later captures to Luneta's subfolder in `folder`, and stores `bookmark` when there is a new one.
    private func use(_ folder: URL, bookmark: Data?) throws {
        let images = try ImageFolder.imagesFolder(in: folder)
        if let bookmark { UserDefaults.standard.set(bookmark, forKey: Self.folderBookmarkKey) }
        chosenFolders.append(folder)
        session.setRoot(images)
    }

    static let noFolderStatus = "Choose a folder for captures to annotate."

    static let folderAdvice = """
        Luneta saves captures in a folder named \(ImageFolder.subfolderName) inside the folder you choose. \
        Coding agents and other apps can read them there until Luneta deletes them on Clear, quit or the next launch.
        Choose a folder outside Desktop and Documents that iCloud Drive, Dropbox or a backup tool does not sync, \
        or that tool uploads your captures.
        """

    /// Inside the sandbox, `homeDirectoryForCurrentUser` is the app's container, not the person's home folder.
    static var homeFolder: URL {
        URL(fileURLWithPath: String(cString: getpwuid(getuid())!.pointee.pw_dir), isDirectory: true)
    }

    func remove(_ id: UUID) {
        do { try session.remove(id) } catch { status = "Could not delete the image: \(error.localizedDescription)" }
    }

    func clear() {
        do {
            try session.clear()
            chosenFolders.dropLast().forEach { $0.stopAccessingSecurityScopedResource() }
            chosenFolders = Array(chosenFolders.suffix(1))
            status = nil
            feedbackReset?.cancel()
            copyFeedback = nil
        } catch {
            status = "Could not delete the session's images: \(error.localizedDescription)"
        }
    }

    func requestClear() {
        if confirmDeletingSession(title: "Clear this session?", verb: "Clearing", button: "Clear Session") { clear() }
    }

    /// Explains what quitting deletes and asks to go ahead; true when there is nothing to lose.
    func confirmQuit(reopening: Bool = false) -> Bool {
        quitConfirmed = quitConfirmed || confirmDeletingSession(
            title: reopening ? "Quit and reopen Luneta?" : "Quit Luneta?",
            verb: "Quitting", button: reopening ? "Quit and Reopen" : "Quit"
        )
        return quitConfirmed
    }

    private func confirmDeletingSession(title: String, verb: String, button: String) -> Bool {
        guard let summary = session.contentSummary else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = "\(verb) deletes \(summary)."
        if !session.annotations.isEmpty {
            alert.informativeText += " A prompt you already pasted will point at images that no longer exist."
        }
        alert.addButton(withTitle: button).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    var canCopyPrompt: Bool { !session.prompt.isEmpty }

    func copyPrompt(to pasteboard: NSPasteboard = .general) {
        guard canCopyPrompt else { return }
        Clipboard.write(text: session.prompt, to: pasteboard)
        showFeedback(.prompt)
    }

    func copyImages(_ annotations: [Annotation], to pasteboard: NSPasteboard = .general) {
        guard !annotations.isEmpty else { return }
        do {
            try Clipboard.write(images: annotations.map(\.imageURL), to: pasteboard)
            showFeedback(.images(annotations.count))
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

    /// A new Screen Recording grant reaches only a new process.
    func quitAndReopen() {
        // Asked before the reopen helper starts, so declining leaves no helper waiting to relaunch later.
        guard confirmQuit(reopening: true) else { return }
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
            quitConfirmed = false
            status = "Could not reopen Luneta: \(error.localizedDescription). Quit it and open it again."
            return
        }
        NSApp.terminate(nil)
    }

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
