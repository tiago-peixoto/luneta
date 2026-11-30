import Foundation
import Testing
@testable import LunetaCore

final class ImageFolderTests {
    private let parent = FileManager.default.temporaryDirectory
        .appendingPathComponent("luneta-folder-tests-\(UUID().uuidString)", isDirectory: true)
    private var chosen: URL { parent.appendingPathComponent("Chosen", isDirectory: true) }

    init() throws {
        try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: parent)
    }

    @Test func bookmarkResolvesToTheChosenFolder() throws {
        let (folder, refreshed) = try ImageFolder.resolve(ImageFolder.bookmark(for: chosen))
        #expect(folder.resolvingSymlinksInPath().path == chosen.resolvingSymlinksInPath().path)
        #expect(refreshed == nil)
    }

    /// A moved folder makes the bookmark stale: it still resolves, and the new bookmark finds the new place.
    @Test func staleBookmarkFollowsTheMovedFolderAndIsRenewed() throws {
        let bookmark = try ImageFolder.bookmark(for: chosen)
        let moved = parent.appendingPathComponent("Moved", isDirectory: true)
        try FileManager.default.moveItem(at: chosen, to: moved)

        let (folder, refreshed) = try ImageFolder.resolve(bookmark)
        #expect(folder.resolvingSymlinksInPath().path == moved.resolvingSymlinksInPath().path)
        let renewed = try #require(refreshed)
        #expect(try ImageFolder.resolve(renewed).refreshed == nil)
    }

    @Test func bookmarkToADeletedFolderThrows() throws {
        let bookmark = try ImageFolder.bookmark(for: chosen)
        try FileManager.default.removeItem(at: chosen)
        #expect(throws: (any Error).self) { try ImageFolder.resolve(bookmark) }
    }

    private var home: URL { parent.appendingPathComponent("home/Luneta", isDirectory: true) }

    @Test func withoutABookmarkLaunchUsesTheDefaultFolder() throws {
        let launch = try ImageFolder.openAtLaunch(bookmark: nil, defaultFolder: home)
        #expect(launch == ImageFolder.Launch(folder: home, refreshedBookmark: nil, bookmarkFailed: false))
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: home.path, isDirectory: &isDirectory) && isDirectory.boolValue)
    }

    @Test func aWorkingBookmarkWinsOverTheDefault() throws {
        let launch = try ImageFolder.openAtLaunch(bookmark: ImageFolder.bookmark(for: chosen), defaultFolder: home)
        #expect(launch.folder.resolvingSymlinksInPath().path == chosen.resolvingSymlinksInPath().path)
        #expect(!launch.bookmarkFailed)
        #expect(!FileManager.default.fileExists(atPath: home.path))
    }

    @Test func aBookmarkToADeletedFolderFallsBackToTheDefault() throws {
        let bookmark = try ImageFolder.bookmark(for: chosen)
        try FileManager.default.removeItem(at: chosen)
        let launch = try ImageFolder.openAtLaunch(bookmark: bookmark, defaultFolder: home)
        #expect(launch == ImageFolder.Launch(folder: home, refreshedBookmark: nil, bookmarkFailed: true))
    }

    @Test func aBookmarkToAFolderInTheTrashFallsBackToTheDefault() throws {
        let bookmark = try ImageFolder.bookmark(for: chosen)
        let trash = parent.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: chosen, to: trash.appendingPathComponent("Chosen"))
        #expect(try ImageFolder.resolve(bookmark).folder.pathComponents.contains(".Trash"))
        let launch = try ImageFolder.openAtLaunch(bookmark: bookmark, defaultFolder: home)
        #expect(launch == ImageFolder.Launch(folder: home, refreshedBookmark: nil, bookmarkFailed: true))
    }

    @Test func launchThrowsWhenAFileSitsWhereTheDefaultFolderGoes() throws {
        try FileManager.default.createDirectory(at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: home)
        #expect(throws: (any Error).self) { try ImageFolder.openAtLaunch(bookmark: nil, defaultFolder: home) }
    }
}
