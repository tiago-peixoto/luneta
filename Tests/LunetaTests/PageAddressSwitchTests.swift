import AppKit
import LunetaCore
import Testing
@testable import Luneta

/// A browser with one window, "Docs". It answers `windows()` only once `gate` opens.
private final class FakeBrowser: BrowserReader, @unchecked Sendable {
    let gate = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private let answer: BrowserConsent
    private var asked: [Bool] = []

    init(_ answer: BrowserConsent, open: Bool = true) {
        self.answer = answer
        if open { gate.signal() }
    }

    var consentCalls: [Bool] { lock.withLock { asked } }

    func consent(asking: Bool) -> BrowserConsent {
        lock.withLock { asked.append(asking) }
        return answer
    }

    func windows() -> [BrowserWindow]? {
        gate.wait()
        gate.signal()
        return [BrowserWindow(id: "1", title: "Docs", bounds: nil, isPrivate: false)]
    }

    func address(of window: BrowserWindow) -> String? { "https://example.com/docs" }
}

@MainActor
struct PageAddressSwitchTests {
    private let marked = WindowAttribution.Window(id: 42, pid: 7, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), layer: 0, app: "Dia", title: "Docs")

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func isOffUntilConfirmedAndIsRemembered() throws {
        let suite = "luneta-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var lookups = 0
        let model = AppModel(defaults: defaults) { _ in lookups += 1; return nil }
        #expect(!model.includesPageAddress)
        #expect(model.pageAddresses(of: [marked]) == nil)
        model.togglePageAddress { false }
        #expect(!model.includesPageAddress)
        #expect(lookups == 0)

        model.togglePageAddress { true }
        #expect(model.pageAddresses(of: [marked]) != nil)
        #expect(lookups == 1)
        #expect(AppModel(defaults: defaults).includesPageAddress)

        model.togglePageAddress { Issue.record("Turning it off must not ask"); return true }
        #expect(!AppModel(defaults: defaults).includesPageAddress)
    }

    @Test func anAddressArrivesWithoutAPrompt() async throws {
        let browser = FakeBrowser(.given)
        let addresses = PageAddresses(of: [marked], among: [marked]) { _ in browser }
        try await until { addresses.found == [42: "https://example.com/docs"] }
        #expect(browser.consentCalls == [false])
    }

    @Test func aSlowBrowserDoesNotHoldTheCapture() async throws {
        let browser = FakeBrowser(.given, open: false)
        let addresses = PageAddresses(of: [marked], among: [marked]) { _ in browser }
        #expect(addresses.found.isEmpty)
        browser.gate.signal()
        try await until { !addresses.found.isEmpty }
    }

    @Test func macOSAsksOnlyAfterTheAnnotation() async throws {
        let browser = FakeBrowser(.undecided)
        let addresses = PageAddresses(of: [marked], among: [marked]) { _ in browser }
        try await until { !browser.consentCalls.isEmpty }
        #expect(browser.consentCalls == [false])
        // Repeated, because the first answer reaches the main thread a moment after the fake recorded the call.
        try await until { addresses.askForConsent(); return browser.consentCalls.contains(true) }
        #expect(addresses.found.isEmpty)
    }

    @Test func aRefusedBrowserIsNeitherReadNorAskedAgain() async throws {
        let refused = FakeBrowser(.unavailable)
        let open = FakeBrowser(.undecided)
        let other = WindowAttribution.Window(id: 43, pid: 8, bounds: marked.bounds, layer: 0, app: "Safari", title: "Docs")
        let addresses = PageAddresses(of: [marked, other], among: [marked, other]) { $0 == 7 ? refused : open }
        try await until { !refused.consentCalls.isEmpty }
        try await until { addresses.askForConsent(); return open.consentCalls.contains(true) }
        #expect(!refused.consentCalls.contains(true))
        #expect(addresses.found.isEmpty)
    }

    @Test func theSwitchTextStatesItsLimits() {
        #expect(AppModel.pageAddressAdvice.contains("Safari and Dia do not say which windows are private"))
        #expect(AppModel.pageAddressAdvice.contains("In a split view"))
    }

    @Test func onlySupportedBrowsersAreInTheEntitlement() throws {
        func resource(_ name: String) throws -> [String: Any] {
            let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/\(name)")
            return try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any])
        }
        #expect(try resource("Luneta.entitlements")["com.apple.security.temporary-exception.apple-events"] as? [String]
                == BrowserEvents.Browser.allCases.map(\.rawValue))
        #expect(try resource("Info.plist")["NSAppleEventsUsageDescription"] as? String != nil)
        #expect(BrowserEvents(pid: getpid()) == nil)
    }

    @Test func readsAQuickDrawRectangle() throws {
        let sides: [Int16] = [-900, 60, -100, 1260] // top, left, bottom, right, on a display above the main one
        let data = sides.withUnsafeBytes { Data($0) }
        let descriptor = try #require(NSAppleEventDescriptor(descriptorType: typeQDRectangle, data: data))
        #expect(BrowserEvents.rect(descriptor) == CGRect(x: 60, y: -900, width: 1200, height: 800))
        #expect(BrowserEvents.rect(NSAppleEventDescriptor(string: "0, 0, 1, 1")) == nil)
    }
}
