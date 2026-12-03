import AppKit
import Foundation
import Testing
@testable import Luneta

@MainActor
struct AboutTests {
    @Test func appMenuOpensAbout() throws {
        let appMenu = try #require(AppDelegate.makeMainMenu().items.first?.submenu)
        let about = try #require(appMenu.items.first)
        #expect(about.title == "About Luneta")
        #expect(about.target == nil)
        #expect(AppDelegate().responds(to: about.action))
        #expect(appMenu.items[2].isSeparatorItem)
    }

    /// The approved updater wording distinguishes session content from update traffic and other software that syncs the chosen folder.
    @Test func privacyTextUsesTheChosenWording() {
        #expect(About.privacy.contains("Luneta does not upload screenshots, notes or comments."))
        #expect(About.privacy.contains("Luneta does not upload your screenshots."))
        #expect(About.privacy.contains("~/Luneta or directly in a folder you choose"))
        #expect(About.privacy.contains("that tool uploads your images"))
        #expect(About.privacy.contains("Report a Problem shows you the whole report and sends nothing"))
        #expect(About.privacy.contains("When you choose Check for Updates…, Luneta contacts GitHub."))
        #expect(About.privacy.contains("If you choose to install an update, Luneta downloads it from GitHub."))
        #expect(About.privacy.contains("Update requests disclose your IP address, software versions and language preferences to GitHub and its download providers."))
        for claim in ["this Mac", "never leave", "deletes", "never sends anything", "no network calls"] {
            #expect(!About.privacy.contains(claim))
        }
    }

    @Test func licenceMatchesTheLicenceFile() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../LICENSE").standardized
        func words(_ text: String) -> [Substring] { text.split(whereSeparator: \.isWhitespace) }
        #expect(words(About.licence) == words(try String(contentsOf: file, encoding: .utf8)))
    }

    @Test func creditsHoldThePrivacyTextAndTheLicence() {
        let credits = About.credits.string
        #expect(credits.contains(About.privacy))
        #expect(credits.contains(About.licence))
    }
}
