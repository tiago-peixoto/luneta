#if !DirectDownload
import AppKit
import Testing
@testable import Luneta

/// What the person sees in the Mac App Store build. Run with `swift test --disable-default-traits`.
@MainActor
struct StoreBuildTests {
    @Test func noMenuOffersUpdates() throws {
        let app = AppDelegate()
        let menus = AppDelegate.makeMainMenu().items.compactMap(\.submenu) + [app.makeStatusMenu()]
        #expect(menus.flatMap(\.items).filter { $0.title.localizedCaseInsensitiveContains("update") } == [])
        #expect(!app.responds(to: Selector(("checkForUpdates"))))
        let appMenu = try #require(menus.first)
        #expect(appMenu.items.map(\.title) == ["About Luneta", "", "Hide Luneta", "Quit Luneta"])
        #expect(appMenu.items[1].isSeparatorItem)
    }

    @Test func aboutMakesNoUpdateClaimAndLinksToThePrivacyPolicy() throws {
        for claim in ["update", "Sparkle", "download", "~/Luneta", "main process"] {
            #expect(!About.privacy.localizedCaseInsensitiveContains(claim))
        }
        let credits = About.credits
        let range = (credits.string as NSString).range(of: "https://luneta.dev/privacy")
        try #require(range.location != NSNotFound)
        var linked = NSRange()
        #expect(credits.attribute(.link, at: range.location, effectiveRange: &linked) as? String == "https://luneta.dev/privacy")
        #expect(linked == range)
    }

    @Test func cancellingTheFirstFolderChoiceLeavesNoFolder() {
        let model = AppModel()
        var asked: [String] = []
        model.openImageFolder(bookmark: nil) { message in
            asked.append(message)
            return false
        }
        #expect(asked == [AppModel.firstFolderMessage])
        #expect(model.session.folder == nil)
        #expect(model.status == AppModel.noFolderStatus)
    }

    /// The delegate refuses to quit, so the test process survives.
    @Test func screenAccessQuitsWithoutReopening() {
        final class RefuseToQuit: NSObject, NSApplicationDelegate {
            var requests = 0
            func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
                requests += 1
                return .terminateCancel
            }
        }
        func children() -> Set<pid_t> {
            var pids = [pid_t](repeating: 0, count: 1024)
            let count = proc_listchildpids(getpid(), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
            return Set(pids.prefix(Int(max(count, 0))))
        }
        let app = NSApplication.shared
        let previous = app.delegate
        let delegate = RefuseToQuit()
        app.delegate = delegate
        defer { app.delegate = previous }

        for text in [AppModel.quitTitle, AppModel.quitStep] {
            #expect(!text.localizedCaseInsensitiveContains("reopen"))
        }
        let before = children()
        AppModel().quitForScreenPermission()
        let started = children().subtracting(before)
        started.forEach { kill($0, SIGKILL) }
        #expect(delegate.requests == 1)
        #expect(started == [])
    }
}
#endif
