import Foundation

/// What "Report a Problem…" shows the person and fills into the issue form.
/// It holds only the versions and the chip, never anything from a session, so it cannot leak a capture or a note.
public struct ProblemReport: Equatable, Sendable {
    public static let newIssue = URL(string: "https://github.com/tiago-peixoto/luneta/issues/new")!

    public var lunetaVersion: String
    public var macOSVersion: String
    /// One of the "Mac chip" options in `.github/ISSUE_TEMPLATE/bug_report.yml`.
    public var chip: String

    public init(lunetaVersion: String, macOSVersion: String, chip: String) {
        self.lunetaVersion = lunetaVersion
        self.macOSVersion = macOSVersion
        self.chip = chip
    }

    /// The labels match the issue form's, so the person can check one against the other.
    public var text: String {
        """
        Luneta version: \(lunetaVersion)
        macOS version: \(macOSVersion)
        Mac chip: \(chip)
        """
    }

    /// The bug report form with its two version fields filled in, keyed by their `id` in `bug_report.yml`.
    /// GitHub documents prefills only for text fields, so the chip dropdown is left for the person to pick.
    public var issueURL: URL {
        // URLComponents leaves "+" and "&" as they are in a query value, where GitHub would read them as a space and a new field.
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        var components = URLComponents(url: Self.newIssue, resolvingAgainstBaseURL: false)!
        components.percentEncodedQueryItems = [
            ("template", "bug_report.yml"), ("luneta-version", lunetaVersion), ("macos-version", macOSVersion),
        ].map { URLQueryItem(name: $0, value: $1.addingPercentEncoding(withAllowedCharacters: allowed)) }
        return components.url!
    }
}
