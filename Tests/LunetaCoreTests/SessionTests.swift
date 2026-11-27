import Foundation
import Testing
@testable import LunetaCore

@MainActor
final class SessionTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("luneta-tests-\(UUID().uuidString)", isDirectory: true)
    private let png = Data([0x89, 0x50, 0x4E, 0x47])

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func addingSavesImageInSessionFolder() throws {
        let session = Session(root: root)
        let annotation = try session.addAnnotation(png: png)
        #expect(annotation.imageURL.deletingLastPathComponent() == session.folder)
        #expect(try Data(contentsOf: annotation.imageURL) == png)
        #expect(session.annotations == [annotation])
        try session.clear()
    }

    @Test func removeDeletesFileAndNeverReusesItsName() throws {
        let session = Session(root: root)
        let first = try session.addAnnotation(png: png)
        try session.addAnnotation(png: png)
        try session.remove(first.id)
        let third = try session.addAnnotation(png: png)
        #expect(!FileManager.default.fileExists(atPath: first.imageURL.path))
        #expect(session.annotations.count == 2)
        #expect(third.imageURL.lastPathComponent == "capture-3.png")
        try session.clear()
    }

    @Test func commentsAndEditsAppearInPrompt() throws {
        let session = Session(root: root)
        session.note = "Overall ask"
        let annotation = try session.addAnnotation(png: png, comment: "Look here")
        #expect(session.prompt.hasPrefix("Overall ask\n\n"))
        #expect(session.prompt.contains("1. Look here\n   Image: `\(annotation.imageURL.path)`"))
        session.annotations[0].comment = "Edited"
        #expect(session.prompt.contains("1. Edited\n"))
        try session.clear()
    }

    @Test func clearDeletesFolderAndResets() throws {
        let session = Session(root: root)
        session.note = "x"
        let annotation = try session.addAnnotation(png: png)
        let oldFolder = session.folder
        try session.clear()
        #expect(!FileManager.default.fileExists(atPath: oldFolder.path))
        #expect(session.folder != oldFolder)
        #expect(session.note.isEmpty && session.annotations.isEmpty)
        #expect(try session.addAnnotation(png: png).imageURL.lastPathComponent == annotation.imageURL.lastPathComponent)
        try session.clear()
    }

    @Test func contentSummaryNamesWhatClearingDeletes() throws {
        let session = Session(root: root)
        #expect(session.contentSummary == nil)
        session.note = " \n"
        #expect(session.contentSummary == nil)
        session.note = "Ask"
        #expect(session.contentSummary == "the note")
        try session.addAnnotation(png: png)
        #expect(session.contentSummary == "the note and 1 annotation with its image")
        try session.addAnnotation(png: png)
        session.note = ""
        #expect(session.contentSummary == "2 annotations with their images")
        try session.clear()
    }

    @Test func clearWithoutCapturesCreatesNothing() throws {
        let session = Session(root: root)
        try session.clear()
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }
}
