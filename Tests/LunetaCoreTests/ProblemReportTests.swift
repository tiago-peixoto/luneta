import Foundation
import Testing
import LunetaCore

struct ProblemReportTests {
    private let report = ProblemReport(lunetaVersion: "0.1.0 (1)", macOSVersion: "26.1", chip: "Apple silicon")

    @Test func textHoldsOnlyTheVersionsAndTheChip() {
        #expect(report.text == """
            Luneta version: 0.1.0 (1)
            macOS version: 26.1
            Mac chip: Apple silicon
            """)
    }

    @Test func issueLinkOpensTheBugFormWithTheVersionsFilledIn() {
        #expect(report.issueURL.absoluteString == "https://github.com/tiago-peixoto/luneta/issues/new"
            + "?template=bug_report.yml&luneta-version=0.1.0%20(1)&macos-version=26.1")
    }

    @Test func issueLinkKeepsSeparatorsInsideAValue() throws {
        let odd = ProblemReport(lunetaVersion: "1.0+beta&x=y", macOSVersion: "26.1", chip: "Intel")
        let items = try #require(URLComponents(url: odd.issueURL, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "luneta-version" }?.value == "1.0+beta&x=y")
        #expect(odd.issueURL.query?.contains("+") == false)
    }

    /// The prefill keys and the chip must name the form's real fields and options, or GitHub drops them silently.
    @Test func matchesTheBugReportForm() throws {
        let form = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().appendingPathComponent("../../.github/ISSUE_TEMPLATE/bug_report.yml"), encoding: .utf8)
        #expect(form.contains("id: luneta-version"))
        #expect(form.contains("id: macos-version"))
        #expect(form.contains("- Apple silicon"))
        #expect(form.contains("- Intel"))
    }
}
