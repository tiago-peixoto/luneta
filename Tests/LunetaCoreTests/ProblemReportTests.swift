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

    /// GitHub drops a prefill key that names no text field of the form, without any error.
    @Test func everyPrefilledKeyIsAnInputFieldOfTheBugForm() throws {
        let form = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().appendingPathComponent("../../.github/ISSUE_TEMPLATE/bug_report.yml"), encoding: .utf8)
        let items = try #require(URLComponents(url: report.issueURL, resolvingAgainstBaseURL: false)?.queryItems)
        let keys = items.map(\.name).filter { $0 != "template" }
        let types = fieldTypesByID(form)
        for key in keys { #expect(types[key] == "input", "\(key)") }
    }

    /// Reads each `- type:` block in the form's `body` and pairs the block's `id` with its type.
    private func fieldTypesByID(_ form: String) -> [String: String] {
        var types: [String: String] = [:]
        var type: String?
        for line in form.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("- type: ") {
                type = String(line.dropFirst("- type: ".count))
            } else if line.hasPrefix("id: "), let type {
                types[String(line.dropFirst("id: ".count))] = type
            }
        }
        return types
    }
}
