import Foundation

/// The folder for images: the home folder by default, or one the person chose, kept across launches by a security-scoped bookmark.
/// Luneta writes only inside a subfolder of its own there, because the folder may hold the person's files.
public enum ImageFolder {
    public static let subfolderName = "Luneta"

    public struct Launch: Equatable {
        public let folder: URL
        /// A new bookmark to store, because the saved one was stale.
        public let refreshedBookmark: Data?
        /// The saved folder no longer works, so this run uses the default.
        public let bookmarkFailed: Bool
    }

    /// The folder for this run: the saved choice while Luneta can still write there, otherwise `defaultFolder`.
    /// Throws when Luneta cannot write in `defaultFolder` either.
    public static func openAtLaunch(bookmark: Data?, defaultFolder: URL) throws -> Launch {
        if let bookmark, let (folder, refreshed) = try? resolve(bookmark), (try? imagesFolder(in: folder)) != nil {
            return Launch(folder: folder, refreshedBookmark: refreshed, bookmarkFailed: false)
        }
        _ = try imagesFolder(in: defaultFolder)
        return Launch(folder: defaultFolder, refreshedBookmark: nil, bookmarkFailed: bookmark != nil)
    }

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
