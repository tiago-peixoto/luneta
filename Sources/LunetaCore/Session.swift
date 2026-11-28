import Foundation
import Observation

public struct Annotation: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let imageURL: URL
    public var comment: String
    /// The windows under the marquee when it was captured. The user can remove them before copying.
    public var sources: [Source] = []
    public var imageSize: ImageSize?

    /// One window under the marquee, as recorded from the screen.
    public struct Source: Equatable, Sendable {
        public let app: String
        public let window: String?

        /// Nil when the app name is empty: a source line must never print an empty value.
        public init?(app: String, window: String?) {
            guard let app = Self.clean(app) else { return nil }
            self.app = app
            self.window = window.flatMap(Self.clean)
        }

        // A web page chooses its own title, so a line break in it must not start a new prompt line.
        private static func clean(_ value: String) -> String? {
            let flat = value.unicodeScalars.map { CharacterSet.newlines.contains($0) || CharacterSet.controlCharacters.contains($0) ? " " : String($0) }.joined()
            let trimmed = String(flat.trimmingCharacters(in: .whitespaces).prefix(200))
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    public struct ImageSize: Equatable, Sendable {
        public let width: Int
        public let height: Int
        public let pixelsPerPoint: Double

        public init(width: Int, height: Int, pixelsPerPoint: Double) {
            self.width = width
            self.height = height
            self.pixelsPerPoint = pixelsPerPoint
        }
    }

    public init(id: UUID, imageURL: URL, comment: String, sources: [Source] = [], imageSize: ImageSize? = nil) {
        self.id = id
        self.imageURL = imageURL
        self.comment = comment
        self.sources = sources
        self.imageSize = imageSize
    }

    /// The panel's line under the comment: exactly the app and window values the prompt sends.
    public var caption: String? {
        sources.isEmpty ? nil : sources.map { [$0.app, $0.window].compactMap { $0 }.joined(separator: " · ") }.joined(separator: " + ")
    }
}

/// One prompt being composed: the overall note plus ordered screen annotations.
/// Images live only in session folders this session named, which `clear()` deletes.
@MainActor
@Observable
public final class Session {
    public struct NoFolder: LocalizedError {
        public var errorDescription: String? { "No folder is chosen for images." }
    }

    public var note = ""
    public var annotations: [Annotation] = []
    /// Where the next capture goes; nil until a root is set.
    public private(set) var folder: URL?

    private var root: URL?
    /// Folders of earlier roots, which may still hold this session's images.
    private var earlierFolders: [URL] = []
    private var captureCount = 0

    public init(root: URL? = nil) {
        if let root { setRoot(root) }
    }

    /// Later captures go to a new session folder in `root`; images already saved stay where they are until `clear()`.
    public func setRoot(_ root: URL) {
        if let folder { earlierFolders.append(folder) }
        self.root = root
        folder = Self.newFolder(in: root)
    }

    @discardableResult
    public func addAnnotation(
        png: Data, comment: String = "", sources: [Annotation.Source] = [], imageSize: Annotation.ImageSize? = nil
    ) throws -> Annotation {
        guard let folder else { throw NoFolder() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Never reuse a number, so a removed capture's file name cannot point at a newer image.
        captureCount += 1
        let url = folder.appendingPathComponent("capture-\(captureCount).png")
        try png.write(to: url, options: .atomic)
        let annotation = Annotation(id: UUID(), imageURL: url, comment: comment, sources: sources, imageSize: imageSize)
        annotations.append(annotation)
        return annotation
    }

    public func remove(_ id: UUID) throws {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        let removed = annotations.remove(at: index)
        try FileManager.default.removeItem(at: removed.imageURL)
    }

    /// Does nothing when the annotation is gone, so a field that outlives its row cannot write to another one.
    public func setComment(_ comment: String, of id: UUID) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[index].comment = comment
    }

    /// Drops the app and window lines of one annotation, so its prompt carries no screen text.
    public func removeSources(of id: UUID) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[index].sources = []
    }

    /// Deletes every file of this session and starts an empty one.
    /// The state is reset only after the folder is gone, so a failed delete stays visible.
    public func clear() throws {
        // Luneta moved on from an earlier root because it could not write there, so it may not be able to delete there either,
        // and a failure must not leave the session impossible to clear.
        for folder in earlierFolders { try? FileManager.default.removeItem(at: folder) }
        if let folder, FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        note = ""
        annotations = []
        captureCount = 0
        earlierFolders = []
        folder = root.map(Self.newFolder)
    }

    /// Deletes session folders a run that ended in a crash left in `root`, and nothing else there:
    /// `root` is inside a folder the person chose, which may hold their own files.
    public static func removeLeftovers(in root: URL) throws {
        let entries = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for entry in entries where isSessionFolderName(entry.lastPathComponent) {
            try FileManager.default.removeItem(at: entry)
        }
    }

    static func isSessionFolderName(_ name: String) -> Bool {
        name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil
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

    private static let prefix = "session-"

    private static func newFolder(in root: URL) -> URL {
        root.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
    }
}
