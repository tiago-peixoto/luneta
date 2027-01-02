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
    }

    /// The approved wording distinguishes session content from other software that syncs the chosen folder.
    @Test func privacyTextUsesTheChosenWording() {
        #expect(About.privacy.contains("Luneta does not upload screenshots, recordings, notes or comments."))
        #expect(About.privacy.contains("Luneta does not upload your screenshots or recordings."))
        #expect(About.privacy.contains("that tool uploads your images and recordings"))
        #expect(About.privacy.contains("Report a Problem shows you the whole report and sends nothing"))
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
