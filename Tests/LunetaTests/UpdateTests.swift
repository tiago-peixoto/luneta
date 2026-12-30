#if DirectDownload
import AppKit
import Foundation
import Testing
@testable import Luneta

@MainActor
struct UpdateTests {
    private func resource(_ name: String) throws -> [String: Any] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources")
        let data = try Data(contentsOf: root.appending(path: name))
        return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test func shippedUpdateKeyDecodesTo32Bytes() throws {
        let info = try resource("Info.plist")
        let key = try #require(info["SUPublicEDKey"] as? String)
        #expect(!key.isEmpty)
        let decoded = try #require(Data(base64Encoded: key))
        #expect(decoded.count == 32)
    }

    @Test func updateConfigurationRequiresSignaturesAndManualChecks() throws {
        let info = try resource("Info.plist")
        #expect(info["SUFeedURL"] as? String == "https://github.com/tiago-peixoto/luneta/releases/latest/download/appcast.xml")
        for setting in ["SUEnableInstallerLauncherService", "SUEnableDownloaderService",
                        "SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed"] {
            #expect(info[setting] as? Bool == true)
        }
        for setting in ["SUEnableAutomaticChecks", "SUAutomaticallyUpdate", "SUAllowsAutomaticUpdates",
                        "SUEnableSystemProfiling", "SUShowReleaseNotes"] {
            #expect(info[setting] as? Bool == false)
        }
        #expect(info["SUSignedFeedFailureExpirationInterval"] as? Int == 0)
        #expect(info["SURequireFeedBundleIdentifier"] == nil)

        let entitlements = try resource("Luneta.entitlements")
        #expect(entitlements["com.apple.security.app-sandbox"] as? Bool == true)
        #expect(entitlements["com.apple.security.network.client"] == nil)
        #expect(entitlements["com.apple.security.temporary-exception.mach-lookup.global-name"] as? [String]
                == ["dev.luneta.Luneta-spks", "dev.luneta.Luneta-spki"])
    }

    @Test func aboutDescribesUpdateTrafficAndTheDefaultFolder() {
        #expect(About.privacy.contains("~/Luneta or directly in a folder you choose"))
        #expect(About.privacy.contains("When you choose Check for Updates…, Luneta contacts GitHub."))
        #expect(About.privacy.contains("If you choose to install an update, Luneta downloads it from GitHub."))
        #expect(About.privacy.contains("Update requests disclose your IP address, software versions and language preferences to GitHub and its download providers."))
    }

    @Test func missingKeyCannotCreateStartOrCheckAnUpdater() throws {
        for info: [String: Any] in [[:], ["SUPublicEDKey": ""], ["SUPublicEDKey": " \n\t"], ["SUPublicEDKey": 1]] {
            let app = AppDelegate()
            var creations = 0
            let controller = RecordingUpdater()
            app.startUpdater(info: info) {
                creations += 1
                return controller
            }
            let main = try #require(AppDelegate.makeMainMenu().items.first?.submenu?.item(withTitle: "Check for Updates…"))
            let status = try #require(app.makeStatusMenu().item(withTitle: "Check for Updates…"))
            #expect(!app.validateMenuItem(main))
            #expect(!app.validateMenuItem(status))
            app.checkForUpdates()
            #expect(creations == 0)
            #expect(controller.starts == 0)
            #expect(controller.checks == 0)
        }
    }

    @Test func bothMenusShareTheRetainedControllerAndReflectItsAvailability() throws {
        let app = AppDelegate()
        let controller = RecordingUpdater()
        var creations = 0
        for _ in 0..<2 {
            // This non-key sentinel reaches only the recording controller, never Sparkle.
            app.startUpdater(info: ["SUPublicEDKey": "not-a-signing-key"]) {
                creations += 1
                return controller
            }
        }
        #expect(creations == 1)
        #expect(controller.starts == 1)
        #expect(controller.checks == 0)
        let menu = try #require(AppDelegate.makeMainMenu().items.first?.submenu)
        let main = try #require(menu.item(withTitle: "Check for Updates…"))
        #expect(menu.items[1] === main)
        #expect(menu.items[2].isSeparatorItem)
        #expect(main.target == nil)
        let status = try #require(app.makeStatusMenu().item(withTitle: "Check for Updates…"))
        #expect(status.target === app)
        #expect(main.action == status.action)
        for item in [main, status] {
            #expect(app.validateMenuItem(item))
            app.perform(item.action)
        }
        #expect(controller.checks == 2)
        controller.canCheckForUpdates = false
        #expect(!app.validateMenuItem(main))
        #expect(!app.validateMenuItem(status))
        app.checkForUpdates()
        #expect(controller.checks == 2)
        controller.canCheckForUpdates = true
        #expect(app.validateMenuItem(main))
    }
}

@MainActor
private final class RecordingUpdater: UpdateController {
    var canCheckForUpdates = true
    private(set) var starts = 0
    private(set) var checks = 0

    func startUpdater() { starts += 1 }
    func checkForUpdates(_ sender: Any?) { checks += 1 }
}
#endif
