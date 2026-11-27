import Foundation

/// Builds the text an agent receives: the overall note, then numbered annotations,
/// each with its comment and the path of its screenshot.
public enum PromptBuilder {
    public static func build(note: String, annotations: [Annotation]) -> String {
        var sections: [String] = []
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { sections.append(note) }

        if !annotations.isEmpty {
            var lines = ["Annotations (each refers to a screenshot saved as a PNG file):"]
            for (index, annotation) in annotations.enumerated() {
                let number = "\(index + 1). "
                let indent = String(repeating: " ", count: number.count)
                let comment = annotation.comment.trimmingCharacters(in: .whitespacesAndNewlines)
                let commentLines = comment.isEmpty ? ["(no comment)"] : comment.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
                lines.append("")
                lines.append(number + commentLines[0])
                lines += commentLines.dropFirst().map { $0.isEmpty ? "" : indent + $0 }
                lines.append(indent + "Image: `\(annotation.imageURL.path)`")
            }
            sections.append(lines.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }
}
