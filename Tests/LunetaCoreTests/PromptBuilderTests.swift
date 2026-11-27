import Foundation
import Testing
@testable import LunetaCore

struct PromptBuilderTests {
    private func annotation(_ path: String, _ comment: String) -> Annotation {
        Annotation(id: UUID(), imageURL: URL(fileURLWithPath: path), comment: comment)
    }

    @Test func noteThenNumberedAnnotations() {
        let prompt = PromptBuilder.build(
            note: "  Fix the signup page.\n",
            annotations: [
                annotation("/tmp/s/capture-1.png", "Button is cut off"),
                annotation("/tmp/s/capture-3.png", "Wrong color\n\nshould be blue"),
            ]
        )
        #expect(prompt == """
            Fix the signup page.

            Annotations (each refers to a screenshot saved as a PNG file):

            1. Button is cut off
               Image: `/tmp/s/capture-1.png`

            2. Wrong color

               should be blue
               Image: `/tmp/s/capture-3.png`
            """)
    }

    @Test func emptyCommentIsMarked() {
        let prompt = PromptBuilder.build(note: "", annotations: [annotation("/tmp/a.png", "  ")])
        #expect(prompt == """
            Annotations (each refers to a screenshot saved as a PNG file):

            1. (no comment)
               Image: `/tmp/a.png`
            """)
    }

    @Test func noteOnly() {
        #expect(PromptBuilder.build(note: "Just text", annotations: []) == "Just text")
    }

    @Test func emptySessionBuildsEmptyPrompt() {
        #expect(PromptBuilder.build(note: " \n", annotations: []) == "")
    }

    @Test func numbersAlignPastNine() {
        let many = (1...10).map { annotation("/tmp/\($0).png", "c\($0)") }
        let lines = PromptBuilder.build(note: "", annotations: many).components(separatedBy: "\n")
        #expect(lines.suffix(2) == ["10. c10", "    Image: `/tmp/10.png`"])
    }
}
