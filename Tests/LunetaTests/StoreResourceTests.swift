import Foundation
import Testing

/// The files `scripts/build-app.sh store` puts in the Mac App Store build. `scripts/check-store-app.sh` checks the built app.
struct StoreResourceTests {
    private func resource(_ name: String) throws -> [String: Any] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources")
        let data = try Data(contentsOf: root.appending(path: name))
        return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test func storeInfoHasTheStoreValuesAndNoUpdaterKey() throws {
        let info = try resource("Store-Info.plist")
        #expect(info.keys.filter { $0.hasPrefix("SU") } == [])
        #expect(info["CFBundleShortVersionString"] as? String == "1.0.0")
        #expect(info["LSApplicationCategoryType"] as? String == "public.app-category.developer-tools")
        #expect(info["ITSAppUsesNonExemptEncryption"] as? Bool == false)
    }

    /// Two files, so a name, identifier or permission text changed in one could be forgotten in the other.
    @Test func bothBuildsShareEveryOtherInfoValue() throws {
        func shared(_ name: String) throws -> NSDictionary {
            let own = ["CFBundleShortVersionString", "CFBundleVersion", "LSApplicationCategoryType", "ITSAppUsesNonExemptEncryption"]
            return try resource(name).filter { !$0.key.hasPrefix("SU") && !own.contains($0.key) } as NSDictionary
        }
        let direct = try shared("Info.plist")
        #expect(direct["CFBundleIdentifier"] as? String == "dev.luneta.Luneta")
        #expect(try shared("Store-Info.plist") == direct)
    }

    @Test func storeSandboxOpensOnlyWhatThePersonPicks() throws {
        #expect(try resource("Store.entitlements") as NSDictionary == [
            "com.apple.security.app-sandbox": true,
            "com.apple.security.files.user-selected.read-write": true,
        ])
    }
}
