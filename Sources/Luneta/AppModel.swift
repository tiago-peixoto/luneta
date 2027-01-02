import AppKit
import LunetaCore
import Observation

@MainActor
@Observable
final class AppModel {
    static let folderBookmarkKey = "imageFolderBookmark"
    static let pageAddressKey = "includesPageAddress"

    private struct Capture {
        let image: Task<(png: Data, size: Annotation.ImageSize), Error>
        let windows: [WindowAttribution.Window]
        let addresses: PageAddresses?

        @MainActor var sources: [Annotation.Source] {
            windows.compactMap { Annotation.Source(app: $0.app, window: $0.title, url: addresses?.found[$0.id]) }
        }
    }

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

    /// Off until the user turns it on. While it is off, Luneta contacts no browser.
    private(set) var includesPageAddress: Bool {
        didSet { defaults.set(includesPageAddress, forKey: Self.pageAddressKey) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    /// The reader for the browser with a process id, nil for any other app.
    @ObservationIgnored private let browserReader: (pid_t) -> (any BrowserReader)?
    @ObservationIgnored var onAnnotatingChange: (Bool) -> Void = { _ in }
    @ObservationIgnored private lazy var overlay = SelectionOverlay(
        onSelect: { [weak self] rect, screen in self?.capture(rect, on: screen) },
        onCommit: { [weak self] comment in self?.commit(comment) },
        onCancel: { [weak self] in self?.stopAnnotating() }
    )
    /// The capture of the current selection, saved only when its comment is committed.
    @ObservationIgnored private var pendingCapture: Capture?
    @ObservationIgnored private var feedbackReset: Task<Void, Never>?
    /// The folder whose security-scoped access is held, released when another folder replaces it.
    @ObservationIgnored private var accessedFolder: URL?
    /// The open panel is up, so the shortcut or the menu must not open a second one.
    @ObservationIgnored private var isChoosingFolder = false

    /// Reads no browser unless given a reader, so a test cannot contact one by accident.
    init(defaults: UserDefaults = .standard, browserReader: @escaping (pid_t) -> (any BrowserReader)? = { _ in nil }) {
        self.defaults = defaults
        self.browserReader = browserReader
        includesPageAddress = defaults.bool(forKey: Self.pageAddressKey)
    }

    func toggleAnnotating() {
        if isAnnotating {
            overlay.hide()
            pendingCapture?.image.cancel()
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
        pendingCapture?.image.cancel()
        let overlayWindows = overlay.windowIDs
        // Read now, not in the task, so the windows match the instant the marquee was drawn.
        let windows = ScreenCapture.windows(under: rect, hiding: overlayWindows)
        pendingCapture = Capture(
            image: Task { try await ScreenCapture.png(of: rect, on: screen, hiding: overlayWindows) },
            windows: windows, addresses: pageAddresses(of: windows)
        )
    }

    func pageAddresses(of windows: [WindowAttribution.Window]) -> PageAddresses? {
        guard includesPageAddress else { return nil }
        return PageAddresses(of: windows, among: ScreenCapture.windows(.optionAll), reader: browserReader)
    }

    /// Turning it on first says what is read and which private windows are not skipped.
    func togglePageAddress(confirm: @MainActor () -> Bool = AppModel.confirmPageAddress) {
        includesPageAddress = !includesPageAddress && confirm()
    }

    static func confirmPageAddress() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Include the page address?"
        alert.informativeText = pageAddressAdvice
        alert.addButton(withTitle: "Include Page Address")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    static let pageAddressAdvice = """
        When you mark a web page in Safari, Google Chrome or Dia, Luneta adds its address to the prompt. \
        It removes the query, the fragment, and any user name or password.

        The first time you mark each browser, macOS asks whether Luneta may control it. \
        Luneta reads its window titles and positions to find the page, then the address. It appears from the next annotation on.

        Luneta skips Chrome’s Incognito windows. Safari and Dia do not say which windows are private, so Luneta includes those addresses too.

        In a split view, the address is that of the active page, even if you mark the other one.

        Click × on an annotation’s caption to leave its address out.
        """

    private func commit(_ comment: String) {
        guard let capture = pendingCapture else { return }
        pendingCapture = nil
        stopAnnotating()
        capture.addresses?.askForConsent()
        Task {
            do {
                let image = try await capture.image.value
                save(image, sources: capture.sources, comment: comment)
            } catch {
                status = "Capture failed: \(error.localizedDescription)"
            }
        }
    }

    /// Asks for another folder while saving fails, so a capture is lost only when the person discards it.
    private func save(_ image: (png: Data, size: Annotation.ImageSize), sources: [Annotation.Source], comment: String) {
        while true {
            do {
                let annotation = try session.addAnnotation(png: image.png, comment: comment, sources: sources, imageSize: image.size)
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
                bookmark: defaults.data(forKey: Self.folderBookmarkKey), defaultFolder: defaultFolder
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
        if let bookmark { defaults.set(bookmark, forKey: Self.folderBookmarkKey) }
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
        do { try session.remove(id) } catch { status = "Could not delete the image: \(error.localizedDescription)" }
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
