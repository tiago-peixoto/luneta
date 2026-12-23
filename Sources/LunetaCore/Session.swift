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
    public struct Source: Equatable, Sendable, Encodable {
        public let app: String
        public let window: String?
        /// The address of the web page in the window, without the parts that can carry a secret.
        public let url: String?

        /// Nil when the app name is empty: a source line must never print an empty value.
        public init?(app: String, window: String?, url: String? = nil) {
            guard let app = Self.clean(app) else { return nil }
            self.app = app
            self.window = window.flatMap(Self.clean)
            self.url = url.flatMap(Self.cleanAddress)
        }

        // Other schemes can carry page content (data:) or a document path (file:).
        private static func cleanAddress(_ value: String) -> String? {
            guard var parts = URLComponents(string: value), ["http", "https"].contains(parts.scheme?.lowercased()),
                  parts.host?.isEmpty == false else { return nil }
            parts.user = nil
            parts.password = nil
            parts.query = nil
            parts.fragment = nil
            // Left out when too long, because a cut address is a wrong one.
            return parts.string.flatMap { $0.count <= 200 ? $0 : nil }
        }

        // A web page chooses its own title, so a line break in it must not start a new prompt line.
        private static func clean(_ value: String) -> String? {
            let flat = value.unicodeScalars.map { CharacterSet.newlines.contains($0) || CharacterSet.controlCharacters.contains($0) ? " " : String($0) }.joined()
            let trimmed = String(flat.trimmingCharacters(in: .whitespaces).prefix(200))
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    public struct ImageSize: Equatable, Sendable, Encodable {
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

    /// The panel's line under the comment: exactly the app, window and page address values the prompt sends.
    public var caption: String? {
        sources.isEmpty ? nil : sources.map { [$0.app, $0.window, $0.url].compactMap { $0 }.joined(separator: " · ") }.joined(separator: " + ")
    }
}

/// One prompt being composed: the overall note plus ordered screen annotations.
/// Each session keeps its images, `session.json` and the last copied prompt in its own folder, and Luneta never deletes the folder.
@MainActor
@Observable
public final class Session {
    public struct NoFolder: LocalizedError {
        public var errorDescription: String? { "No folder is chosen for images." }
    }

    public var note = "" {
        didSet { save() }
    }
    public private(set) var annotations: [Annotation] = []
    /// Where this session's files go; nil until a root is set. Created at the first write.
    public private(set) var folder: URL?
    /// Why the last write of `session.json` failed; nil once a write succeeds.
    public private(set) var saveError: String?

    private var root: URL?
    private var captureCount = 0

    public init(root: URL? = nil) {
        if let root { setRoot(root) }
    }

    /// Starts a new session in `root`. The current session's folder stays as it is.
    /// A session that has no folder or whose last write failed moves into a new folder in `root` instead, so its unsaved text survives.
    public func setRoot(_ root: URL) {
        self.root = root
        guard folder == nil || saveError != nil else { return startNew() }
        let folder = Self.newFolder(in: root, at: Date())
        self.folder = folder
        saveError = nil
        if !annotations.isEmpty { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        // An image that cannot be copied, such as one on a disk that is gone, keeps its old path.
        annotations = annotations.map { old in
            let copy = folder.appendingPathComponent(old.imageURL.lastPathComponent)
            guard (try? FileManager.default.copyItem(at: old.imageURL, to: copy)) != nil else { return old }
            return Annotation(id: old.id, imageURL: copy, comment: old.comment, sources: old.sources, imageSize: old.imageSize)
        }
        save()
    }

    /// Starts an empty session in a new folder. The current session's folder stays as it is.
    public func startNew() {
        // Reset before the note, so its didSet writes nothing into the old folder.
        folder = nil
        annotations = []
        captureCount = 0
        note = ""
        saveError = nil
        folder = root.map { Self.newFolder(in: $0, at: Date()) }
    }

    @discardableResult
    public func addAnnotation(
        png: Data, comment: String = "", sources: [Annotation.Source] = [], imageSize: Annotation.ImageSize? = nil
    ) throws -> Annotation {
        guard let folder else { throw NoFolder() }
        // Never reuse a number, so a removed capture's file name cannot point at a newer image.
        captureCount += 1
        let url = folder.appendingPathComponent("capture-\(captureCount).png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: url, options: .atomic)
        } catch {
            saveError = "Could not save the capture: \(error.localizedDescription)"
            throw error
        }
        let annotation = Annotation(id: UUID(), imageURL: url, comment: comment, sources: sources, imageSize: imageSize)
        annotations.append(annotation)
        save()
        return annotation
    }

    public func remove(_ id: UUID) throws {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        let removed = annotations.remove(at: index)
        save()
        try FileManager.default.removeItem(at: removed.imageURL)
    }

    /// Does nothing when the annotation is gone, so a field that outlives its row cannot write to another one.
    public func setComment(_ comment: String, of id: UUID) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[index].comment = comment
        save()
    }

    /// Drops the app, window and page address lines of one annotation, so its prompt carries no screen text.
    public func removeSources(of id: UUID) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[index].sources = []
        save()
    }

    public var prompt: String {
        PromptBuilder.build(note: note, annotations: annotations)
    }

    public var isEmpty: Bool {
        annotations.isEmpty && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Keeps `text`, the prompt just copied, as `prompt.txt` beside the images it points at.
    public func savePrompt(_ text: String) throws {
        guard let folder else { throw NoFolder() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appendingPathComponent(Self.promptFile), options: .atomic)
    }

    public static let recordFile = "session.json"
    public static let promptFile = "prompt.txt"

    /// Writes `session.json`, so the session can be read back after Luneta quits or crashes.
    /// A session that has never held anything gets no folder.
    private func save() {
        guard let folder, !(isEmpty && !FileManager.default.fileExists(atPath: folder.path)) else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(Record(self)).write(to: folder.appendingPathComponent(Self.recordFile), options: .atomic)
            saveError = nil
        } catch {
            saveError = "Could not save the session: \(error.localizedDescription)"
        }
    }

    /// `image` is the file name inside the session folder, so the record still matches after the folder moves.
    /// An image left outside the folder, because it could not be copied there, keeps its full path.
    private struct Record: Encodable {
        struct Capture: Encodable {
            let image: String
            let comment: String
            let sources: [Annotation.Source]
            let imageSize: Annotation.ImageSize?
        }

        let note: String
        let annotations: [Capture]

        @MainActor init(_ session: Session) {
            note = session.note
            annotations = session.annotations.map {
                Capture(
                    image: $0.imageURL.deletingLastPathComponent().path == session.folder?.path ? $0.imageURL.lastPathComponent : $0.imageURL.path,
                    comment: $0.comment, sources: $0.sources, imageSize: $0.imageSize)
            }
        }
    }

    /// `session-` plus the local time, so folders sort by when they started; a suffix only when that name is taken.
    static func newFolder(in root: URL, at date: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let name = "session-" + formatter.string(from: date)
        var folder = root.appendingPathComponent(name, isDirectory: true)
        var suffix = 1
        while FileManager.default.fileExists(atPath: folder.path) {
            suffix += 1
            folder = root.appendingPathComponent("\(name)-\(suffix)", isDirectory: true)
        }
        return folder
    }
}
