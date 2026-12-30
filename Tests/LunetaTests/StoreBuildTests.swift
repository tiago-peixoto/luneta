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

    @Test func firstLaunchAsksForAFolderWithoutReportingAnError() {
        #expect(AppModel.firstFolderMessage.hasPrefix("Where should Luneta save your captures?"))
        for word in ["cannot", "can't", "could not", "error", "permission"] {
            #expect(!AppModel.firstFolderMessage.localizedCaseInsensitiveContains(word))
        }
    }

    @Test func screenAccessQuitsWithoutPromisingToReopen() {
        #expect(AppModel.quitTitle == "Quit Luneta")
        #expect(AppModel.quitStep == "2 Quit Luneta, then open it again.")
    }
}
#endif
