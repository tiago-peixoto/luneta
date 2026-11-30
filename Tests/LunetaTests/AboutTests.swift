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
        #expect(appMenu.items[1].isSeparatorItem)
    }

    /// The release plan chose this wording on 2026-11-30, and a chosen folder may be synced, so nothing may promise the images stay on this Mac.
    @Test func privacyTextUsesTheChosenWording() {
        #expect(About.privacy.contains("Luneta never sends anything."))
        #expect(About.privacy.contains("Luneta never uploads them."))
        #expect(About.privacy.contains("~/Luneta or directly in a folder you choose"))
        #expect(About.privacy.contains("that tool uploads your images"))
        #expect(About.privacy.contains("Report a Problem shows you the whole report and sends nothing"))
        for claim in ["this Mac", "never leave", "deletes"] {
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
