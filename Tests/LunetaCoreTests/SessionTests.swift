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
        #expect(session.prompt.contains("<comment>Look here</comment>\n<image>\(annotation.imageURL.path)</image>"))
        session.annotations[0].comment = "Edited"
        #expect(session.prompt.contains("<comment>Edited</comment>"))
        try session.clear()
    }

    @Test func removingSourcesKeepsTheRestOfTheAnnotation() throws {
        let session = Session(root: root)
        let size = Annotation.ImageSize(width: 800, height: 400, pixelsPerPoint: 2)
        let annotation = try session.addAnnotation(
            png: png, comment: "Look here", sources: [Annotation.Source(app: "Dia", window: "Private page")!], imageSize: size
        )
        #expect(session.prompt.contains("> app: Dia\n> window: Private page\n"))
        session.removeSources(of: annotation.id)
        #expect(session.annotations[0].caption == nil)
        #expect(session.annotations[0].comment == "Look here")
        #expect(!session.prompt.contains("Dia") && !session.prompt.contains("Private page"))
        #expect(session.prompt.contains("<observed>\n> image: 800x400 px, 2 px per point\n</observed>"))
        try session.clear()
    }

    @Test func settingACommentOfARemovedAnnotationChangesNothing() throws {
        let session = Session(root: root)
        let gone = try session.addAnnotation(png: png, comment: "Gone")
        let kept = try session.addAnnotation(png: png, comment: "Kept")
        try session.remove(gone.id)
        session.setComment("Late edit", of: gone.id)
        session.setComment("Edited", of: kept.id)
        #expect(session.annotations.map(\.comment) == ["Edited"])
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
