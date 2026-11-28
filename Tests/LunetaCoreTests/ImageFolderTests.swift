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

    @Test func imagesGoToLunetasOwnSubfolder() throws {
        let images = try ImageFolder.imagesFolder(in: chosen)
        #expect(images == chosen.appendingPathComponent("Luneta", isDirectory: true))
        #expect(try ImageFolder.imagesFolder(in: chosen) == images)
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: images.path, isDirectory: &isDirectory) && isDirectory.boolValue)
    }

    @Test func aFileWhereTheSubfolderGoesThrows() throws {
        try Data().write(to: chosen.appendingPathComponent("Luneta"))
        #expect(throws: (any Error).self) { try ImageFolder.imagesFolder(in: chosen) }
    }
}
