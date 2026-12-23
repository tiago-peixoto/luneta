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
    }

    @Test func commentsAndEditsAppearInPrompt() throws {
        let session = Session(root: root)
        session.note = "Overall ask"
        let annotation = try session.addAnnotation(png: png, comment: "Look here")
        #expect(session.prompt.hasPrefix("Overall ask\n\n"))
        #expect(session.prompt.contains("<comment>Look here</comment>\n<image>\(annotation.imageURL.path)</image>"))
        session.setComment("Edited", of: annotation.id)
        #expect(session.prompt.contains("<comment>Edited</comment>"))
    }

    @Test func removingSourcesKeepsTheRestOfTheAnnotation() throws {
        let session = Session(root: root)
        let size = Annotation.ImageSize(width: 800, height: 400, pixelsPerPoint: 2)
        let annotation = try session.addAnnotation(
            png: png, comment: "Look here", sources: [Annotation.Source(app: "Dia", window: "Private page", url: "https://a.com/x")!], imageSize: size
        )
        #expect(session.prompt.contains("> app: Dia\n> window: Private page\n> url: https://a.com/x\n"))
        session.removeSources(of: annotation.id)
        #expect(session.annotations[0].caption == nil)
        #expect(session.annotations[0].comment == "Look here")
        #expect(!session.prompt.contains("Dia") && !session.prompt.contains("Private page") && !session.prompt.contains("a.com"))
        #expect(session.prompt.contains("<observed>\n> image: 800x400 px, 2 px per point\n</observed>"))
    }

    @Test func settingACommentOfARemovedAnnotationChangesNothing() throws {
        let session = Session(root: root)
        let gone = try session.addAnnotation(png: png, comment: "Gone")
        let kept = try session.addAnnotation(png: png, comment: "Kept")
        try session.remove(gone.id)
        session.setComment("Late edit", of: gone.id)
        session.setComment("Edited", of: kept.id)
        #expect(session.annotations.map(\.comment) == ["Edited"])
    }

    @Test func newSessionKeepsTheOldFolderAndStartsEmpty() throws {
        let session = Session(root: root)
        session.note = "x"
        let annotation = try session.addAnnotation(png: png)
        let oldFolder = try #require(session.folder)
        session.startNew()
        #expect(FileManager.default.fileExists(atPath: annotation.imageURL.path))
        #expect(try record(in: oldFolder)["note"] as? String == "x")
        #expect(session.folder != oldFolder)
        #expect(session.note.isEmpty && session.annotations.isEmpty)
        #expect(try session.addAnnotation(png: png).imageURL.lastPathComponent == "capture-1.png")
    }

    @Test func isEmptyIgnoresABlankNote() throws {
        let session = Session(root: root)
        #expect(session.isEmpty)
        session.note = " \n"
        #expect(session.isEmpty)
        session.note = "Ask"
        #expect(!session.isEmpty)
        session.note = ""
        try session.addAnnotation(png: png)
        #expect(!session.isEmpty)
    }

    @Test func recordKeepsNoteCommentsAndCaptureDetails() throws {
        let session = Session(root: root)
        session.note = "Overall ask"
        let size = Annotation.ImageSize(width: 800, height: 400, pixelsPerPoint: 2)
        let first = try session.addAnnotation(
            png: png, comment: "Look here", sources: [Annotation.Source(app: "Dia", window: "Pricing", url: "https://a.com/x")!], imageSize: size
        )
        let second = try session.addAnnotation(png: png, comment: "Gone", sources: [Annotation.Source(app: "Mail", window: nil)!])
        session.setComment("Look closer", of: first.id)
        let folder = try #require(session.folder)
        var captures = try #require(try record(in: folder)["annotations"] as? [[String: Any]])
        #expect(captures.count == 2)
        #expect(captures[0]["image"] as? String == "capture-1.png")
        #expect(captures[0]["comment"] as? String == "Look closer")
        #expect(captures[0]["sources"] as? [[String: String]] == [["app": "Dia", "window": "Pricing", "url": "https://a.com/x"]])
        #expect(captures[0]["imageSize"] as? [String: Double] == ["width": 800, "height": 400, "pixelsPerPoint": 2])
        #expect(captures[1]["sources"] as? [[String: String]] == [["app": "Mail"]])

        session.removeSources(of: first.id)
        try session.remove(second.id)
        session.note = "Changed ask"
        let saved = try record(in: folder)
        captures = try #require(saved["annotations"] as? [[String: Any]])
        #expect(saved["note"] as? String == "Changed ask")
        #expect(captures.count == 1)
        #expect(captures[0]["sources"] as? [[String: String]] == [])
        #expect(session.saveError == nil)
    }

    @Test func savedPromptSitsBesideTheImages() throws {
        let session = Session(root: root)
        session.note = "Ask"
        try session.savePrompt(session.prompt)
        let folder = try #require(session.folder)
        #expect(try String(contentsOf: folder.appendingPathComponent(Session.promptFile), encoding: .utf8) == "Ask")
    }

    @Test func aFailedWriteIsReportedAndClearsOnTheNextGoodOne() throws {
        let session = Session(root: root)
        session.note = "Ask"
        let folder = try #require(session.folder)
        let record = folder.appendingPathComponent(Session.recordFile)
        try FileManager.default.removeItem(at: record)
        try FileManager.default.createDirectory(at: record, withIntermediateDirectories: true)
        session.note = "Ask again"
        #expect(session.saveError != nil)
        try FileManager.default.removeItem(at: record)
        session.note = "Ask once more"
        #expect(session.saveError == nil)
    }

    @Test func anUntouchedSessionGetsNoFolder() {
        let session = Session(root: root)
        session.note = ""
        session.startNew()
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test func folderNamesSortByLocalStartTimeAndTakeASuffixOnlyWhenTaken() throws {
        var components = DateComponents()
        (components.year, components.month, components.day, components.hour, components.minute, components.second) = (2026, 11, 30, 9, 5, 7)
        let date = try #require(Calendar(identifier: .gregorian).date(from: components))
        let first = Session.newFolder(in: root, at: date)
        #expect(first.lastPathComponent == "session-2026-11-30-090507")
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        #expect(Session.newFolder(in: root, at: date).lastPathComponent == "session-2026-11-30-090507-2")
    }

    @Test func savingWithoutRootThrowsAndSetRootStartsSaving() throws {
        let session = Session()
        #expect(throws: Session.NoFolder.self) { try session.addAnnotation(png: png) }
        session.setRoot(root)
        #expect(try session.addAnnotation(png: png).imageURL.deletingLastPathComponent().deletingLastPathComponent() == root)
    }

    @Test func changingTheRootStartsANewSessionThere() throws {
        let session = Session(root: root.appendingPathComponent("first"))
        let first = try session.addAnnotation(png: png)
        session.setRoot(root.appendingPathComponent("second"))
        #expect(session.annotations.isEmpty)
        let second = try session.addAnnotation(png: png)
        #expect(FileManager.default.fileExists(atPath: first.imageURL.path))
        #expect(second.imageURL.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "second")
    }

    @Test func aRootChosenAfterTheFolderIsGoneKeepsTheSession() throws {
        let session = Session(root: root.appendingPathComponent("ejected"))
        session.note = "Before"
        let first = try session.addAnnotation(png: png, comment: "Look here")
        let oldFolder = try #require(session.folder)
        try FileManager.default.removeItem(at: oldFolder)
        try Data().write(to: oldFolder)
        session.note = "Typed after the disk left"
        #expect(throws: (any Error).self) { try session.addAnnotation(png: png) }
        #expect(session.saveError != nil)

        session.setRoot(root.appendingPathComponent("recovered"))
        let folder = try #require(session.folder)
        #expect(folder.deletingLastPathComponent().lastPathComponent == "recovered")
        #expect(session.note == "Typed after the disk left")
        #expect(session.annotations.map(\.id) == [first.id])
        #expect(session.saveError == nil)
        let saved = try record(in: folder)
        #expect(saved["note"] as? String == "Typed after the disk left")
        let captures = try #require(saved["annotations"] as? [[String: Any]])
        #expect(captures.first?["image"] as? String == first.imageURL.path)
    }

    @Test func aRootChosenAfterAFailedWriteCopiesTheImagesThere() throws {
        let session = Session(root: root.appendingPathComponent("first"))
        let first = try session.addAnnotation(png: png, comment: "Look here")
        let record = try #require(session.folder).appendingPathComponent(Session.recordFile)
        try FileManager.default.removeItem(at: record)
        try FileManager.default.createDirectory(at: record, withIntermediateDirectories: true)
        session.note = "Unsaved"
        #expect(session.saveError != nil)

        session.setRoot(root.appendingPathComponent("second"))
        let folder = try #require(session.folder)
        let moved = try #require(session.annotations.first)
        #expect(moved.imageURL == folder.appendingPathComponent("capture-1.png"))
        #expect(try Data(contentsOf: moved.imageURL) == png)
        #expect(FileManager.default.fileExists(atPath: first.imageURL.path))
        let captures = try #require(try self.record(in: folder)["annotations"] as? [[String: Any]])
        #expect(captures.first?["image"] as? String == "capture-1.png")
        #expect(try session.addAnnotation(png: png).imageURL.lastPathComponent == "capture-2.png")
    }

    @Test func aRootChosenWhenThereWasNoneKeepsTheNote() throws {
        let session = Session()
        session.note = "Typed before any folder"
        session.setRoot(root)
        let folder = try #require(session.folder)
        #expect(session.note == "Typed before any folder")
        #expect(try record(in: folder)["note"] as? String == "Typed before any folder")
    }

    private func record(in folder: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: folder.appendingPathComponent(Session.recordFile))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
