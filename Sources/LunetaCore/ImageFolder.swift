import Foundation

/// The folder the person chose for images, kept across launches by a security-scoped bookmark.
/// Luneta writes only inside a subfolder of its own there, because the chosen folder may hold the person's files.
public enum ImageFolder {
    public static let subfolderName = "Luneta"

    public static func bookmark(for chosen: URL) throws -> Data {
        try chosen.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// The chosen folder with access started, plus a new bookmark to store when the saved one is stale.
    /// Throws when the folder is gone or the bookmark no longer resolves.
    public static func resolve(_ bookmark: Data) throws -> (folder: URL, refreshed: Data?) {
        var isStale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
        // False outside the sandbox, where no access needs starting; a real refusal shows up as a failed write.
        _ = folder.startAccessingSecurityScopedResource()
        return (folder, isStale ? try Self.bookmark(for: folder) : nil)
    }

    /// Luneta's subfolder inside `chosen`, created when missing.
    public static func imagesFolder(in chosen: URL) throws -> URL {
        let images = chosen.appendingPathComponent(subfolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        return images
    }
}
