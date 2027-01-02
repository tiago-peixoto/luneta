import CoreGraphics

/// A window as its browser describes it.
public struct BrowserWindow: Equatable, Sendable {
    public let id: String
    public let title: String
    /// Nil when the browser does not report bounds.
    public let bounds: CGRect?
    /// False also when the browser cannot say.
    public let isPrivate: Bool

    public init(id: String, title: String, bounds: CGRect?, isPrivate: Bool) {
        self.id = id
        self.title = title
        self.bounds = bounds
        self.isPrivate = isPrivate
    }
}

public enum BrowserConsent: Sendable {
    case given, undecided, unavailable
}

/// One running browser. Every call can block, so none may run on the main thread.
public protocol BrowserReader: Sendable {
    /// With `asking` false, macOS shows no prompt.
    func consent(asking: Bool) -> BrowserConsent
    func windows() -> [BrowserWindow]?
    /// The address of the page `window` shows, nil while that page is still loading.
    func address(of window: BrowserWindow) -> String?
}

public enum PageAddress {
    /// The address of the page in `marked`, or nil unless exactly one browser window can be the marked one.
    /// `all` holds every window of the window server, also those on other Spaces.
    public static func read(for marked: WindowAttribution.Window, among all: [WindowAttribution.Window], from reader: any BrowserReader) -> String? {
        // Matched again after the read: a tab switched meanwhile would give the address of another page.
        guard let window = match(marked, among: all, in: reader.windows()),
              let address = reader.address(of: window),
              match(marked, among: all, in: reader.windows()) == window
        else { return nil }
        return address
    }

    static func match(
        _ marked: WindowAttribution.Window, among all: [WindowAttribution.Window], in windows: [BrowserWindow]?
    ) -> BrowserWindow? {
        func fits(_ window: BrowserWindow, _ listed: WindowAttribution.Window) -> Bool {
            !window.title.isEmpty && window.title == listed.title && (window.bounds == nil || window.bounds == listed.bounds)
        }
        let matches = (windows ?? []).filter { fits($0, marked) }
        // Counted on both sides, because a browser may leave a private window out of its own list.
        guard matches.count == 1, let match = matches.first, !match.isPrivate,
              all.filter({ $0.pid == marked.pid && fits(match, $0) }).count == 1
        else { return nil }
        return match
    }
}
