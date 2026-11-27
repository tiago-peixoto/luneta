import Foundation
import Observation

public struct Annotation: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let imageURL: URL
    public var comment: String
}

/// One prompt being composed: the overall note plus ordered screen annotations.
/// Images live only in `folder`, which `clear()` deletes.
@MainActor
@Observable
public final class Session {
    public var note = ""
    public var annotations: [Annotation] = []
    public private(set) var folder: URL

    private let root: URL
    private var captureCount = 0

    public init(root: URL) {
        self.root = root
        folder = Self.newFolder(in: root)
    }

    @discardableResult
    public func addAnnotation(png: Data, comment: String = "") throws -> Annotation {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Never reuse a number, so a removed capture's file name cannot point at a newer image.
        captureCount += 1
        let url = folder.appendingPathComponent("capture-\(captureCount).png")
        try png.write(to: url, options: .atomic)
        let annotation = Annotation(id: UUID(), imageURL: url, comment: comment)
        annotations.append(annotation)
        return annotation
    }

    public func remove(_ id: UUID) throws {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        let removed = annotations.remove(at: index)
        try FileManager.default.removeItem(at: removed.imageURL)
    }

    /// Deletes every file of this session and starts an empty one.
    /// The state is reset only after the folder is gone, so a failed delete stays visible.
    public func clear() throws {
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        note = ""
        annotations = []
        captureCount = 0
        folder = Self.newFolder(in: root)
    }

    public var prompt: String {
        PromptBuilder.build(note: note, annotations: annotations)
    }

    /// What clearing this session would delete, for confirmations; nil when there is nothing to lose.
    public var contentSummary: String? {
        let hasNote = !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let images = switch annotations.count {
        case 0: nil as String?
        case 1: "1 annotation with its image"
        case let count: "\(count) annotations with their images"
        }
        return switch (hasNote, images) {
        case (true, let images?): "the note and \(images)"
        case (true, nil): "the note"
        case (false, let images?): images
        case (false, nil): nil
        }
    }

    private static func newFolder(in root: URL) -> URL {
        root.appendingPathComponent("session-\(UUID().uuidString)", isDirectory: true)
    }
}
