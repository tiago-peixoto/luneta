import Foundation

/// The folder that holds the session folders: one the person chose, or in the direct download ~/Luneta by default, kept across launches by a security-scoped bookmark.
public enum ImageFolder {
    public struct Launch: Equatable {
        public let folder: URL
        /// A new bookmark to store, because the saved one was stale.
        public let refreshedBookmark: Data?
        /// The saved folder no longer works, so this run uses the default.
        public let bookmarkFailed: Bool
    }

    /// The folder for this run: the saved choice while it still resolves outside the Trash, otherwise `defaultFolder`, created when missing.
    /// Throws when `defaultFolder` cannot be created.
    public static func openAtLaunch(bookmark: Data?, defaultFolder: URL) throws -> Launch {
        if let saved = openSaved(bookmark) {
            return Launch(folder: saved.folder, refreshedBookmark: saved.refreshed, bookmarkFailed: false)
        }
        try FileManager.default.createDirectory(at: defaultFolder, withIntermediateDirectories: true)
        return Launch(folder: defaultFolder, refreshedBookmark: nil, bookmarkFailed: bookmark != nil)
    }

    /// The saved choice, or nil when there is none, it no longer resolves, or it is in the Trash.
    public static func openSaved(_ bookmark: Data?) -> (folder: URL, refreshed: Data?)? {
        // A bookmark follows its folder into the Trash, where emptying the Trash would delete the sessions.
        guard let bookmark, let saved = try? resolve(bookmark),
              !saved.folder.pathComponents.contains(where: [".Trash", ".Trashes"].contains) else { return nil }
        return saved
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
}
