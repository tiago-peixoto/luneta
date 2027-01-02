import AppKit
import LunetaCore

/// Reads one running browser with Apple Events.
struct BrowserEvents: BrowserReader {
    /// The supported browsers by bundle id. Luneta.entitlements must list the same ones.
    enum Browser: String, CaseIterable {
        case safari = "com.apple.Safari"
        case chrome = "com.google.Chrome"
        case dia = "company.thebrowser.dia"
    }

    private let browser: Browser
    private let pid: pid_t

    /// Nil when `pid` is not a supported browser.
    init?(pid: pid_t) {
        guard let browser = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.flatMap(Browser.init) else { return nil }
        self.init(browser: browser, pid: pid)
    }

    init(browser: Browser, pid: pid_t) {
        self.browser = browser
        self.pid = pid
    }

    func consent(asking: Bool) -> BrowserConsent {
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        return switch AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, asking) {
        case noErr: .given
        case OSStatus(errAEEventWouldRequireUserConsent): .undecided
        default: .unavailable
        }
    }

    func windows() -> [BrowserWindow]? {
        guard let ids = list("ID  "), let titles = list("pnam"), ids.count == titles.count else { return nil }
        // Dia's dictionary has no bounds, and only Chrome's says whether a window is private.
        let bounds = browser == .dia ? nil : list("pbnd")
        let modes = browser == .chrome ? list("mode") : nil
        guard browser == .dia || bounds?.count == ids.count, browser != .chrome || modes?.count == ids.count else { return nil }
        var windows: [BrowserWindow] = []
        for index in ids.indices {
            guard let id = ids[index].stringValue else { return nil }
            var rect: CGRect?
            if let bounds {
                rect = Self.rect(bounds[index])
                if rect == nil { return nil }
            }
            windows.append(BrowserWindow(
                id: id, title: titles[index].stringValue ?? "", bounds: rect,
                isPrivate: modes.map { $0[index].stringValue != "normal" } ?? false
            ))
        }
        return windows
    }

    func address(of window: BrowserWindow) -> String? {
        // Safari numbers its windows. Chrome and Dia name theirs with text.
        let id = browser == .safari ? Int32(window.id).map(NSAppleEventDescriptor.init(int32:)) : NSAppleEventDescriptor(string: window.id)
        guard let id else { return nil }
        let object = Self.specifier("cwin", form: "ID  ", key: id, in: .null())
        guard browser != .safari else { return get("pURL", of: Self.property("cTab", of: object))?.stringValue }
        let tab = Self.property("acTa", of: object)
        // While a page loads, Chrome gives the new address under the old title. Safari has no such property.
        guard let address = get("URL ", of: tab)?.stringValue, let loading = get("ldng", of: tab), !loading.booleanValue else { return nil }
        return address
    }

    /// `code` of every window, in the browser's order.
    private func list(_ code: String) -> [NSAppleEventDescriptor]? {
        var all = Self.code("all ")
        let every = NSAppleEventDescriptor(descriptorType: typeAbsoluteOrdinal, bytes: &all, length: 4)!
        guard let reply = get(code, of: Self.specifier("cwin", form: "indx", key: every, in: .null())),
              reply.descriptorType == typeAEList else { return nil }
        return (0..<reply.numberOfItems).compactMap { reply.atIndex($0 + 1) }
    }

    private func get(_ code: String, of object: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(Self.property(code, of: object), forKeyword: keyDirectObject)
        let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1)
        return reply?.paramDescriptor(forKeyword: keyDirectObject)
    }

    private static func property(_ code: String, of object: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier("prop", form: "prop", key: NSAppleEventDescriptor(typeCode: Self.code(code)), in: object)
    }

    private static func specifier(
        _ kind: String, form: String, key: NSAppleEventDescriptor, in container: NSAppleEventDescriptor
    ) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(kind)), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(key, forKeyword: AEKeyword(keyAEKeyData))
        return record.coerce(toDescriptorType: typeObjectSpecifier)!
    }

    /// A QuickDraw rectangle is four 16-bit numbers: top, left, bottom, right.
    static func rect(_ descriptor: NSAppleEventDescriptor) -> CGRect? {
        guard descriptor.descriptorType == typeQDRectangle, descriptor.data.count == 8 else { return nil }
        let sides = descriptor.data.withUnsafeBytes { bytes in (0..<4).map { CGFloat(bytes.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) } }
        return CGRect(x: sides[1], y: sides[0], width: sides[3] - sides[1], height: sides[2] - sides[0])
    }

    private static func code(_ text: String) -> OSType { text.utf8.reduce(0) { $0 << 8 | OSType($1) } }
}

/// The page addresses of one capture, which arrive while the user types the comment.
/// Saving takes the ones that have arrived and never waits for a browser.
@MainActor
final class PageAddresses {
    private(set) var found: [CGWindowID: String] = [:]
    private var undecided: [any BrowserReader] = []

    init(of marked: [WindowAttribution.Window], among all: [WindowAttribution.Window], reader: (pid_t) -> (any BrowserReader)?) {
        for window in marked {
            guard let reader = reader(window.pid) else { continue }
            DispatchQueue.global(qos: .userInitiated).async {
                let consent = reader.consent(asking: false)
                let address = consent == .given ? PageAddress.read(for: window, among: all, from: reader) : nil
                Task { @MainActor in
                    self.found[window.id] = address
                    if consent == .undecided { self.undecided.append(reader) }
                }
            }
        }
    }

    /// Shows the macOS prompt of each marked browser the user has not answered for. The answer counts from the next capture:
    /// by now the marked window may show another page. Call it only once the overlay is gone, which would cover the prompt.
    func askForConsent() {
        let readers = undecided
        DispatchQueue.global(qos: .userInitiated).async { for reader in readers { _ = reader.consent(asking: true) } }
    }
}
