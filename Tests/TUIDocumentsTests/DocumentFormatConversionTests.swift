//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentFormatConversionTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUIApp
import TUICore
@testable import TUIDocuments
import TUIFilePanels
import TUIFoundation
import TUITesting
@testable import TUITestSupport

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

private struct ConvertibleDoc: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText, .json] }
    static var writableContentTypes: [UTType] { [.plainText, .json] }

    var text: String

    init(text: String = "hello") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoded = configuration.contentType == .json ? "{\"text\":\"\(text)\"}" : text
        return FileWrapper(regularFileWithContents: Data(encoded.utf8))
    }
}

#if canImport(UniformTypeIdentifiers)
/// A document whose two types share one extension, so a conversion has no
/// other name to save under.
private struct SameNameDoc: FileDocument {
    static let loose = UTType(exportedAs: "com.example.tui-test.loose-text", conformingTo: .plainText)
    static var readableContentTypes: [UTType] { [.plainText, loose] }
    static var writableContentTypes: [UTType] { [.plainText, loose] }

    var text = "hello"

    init() {}

    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
#endif

/// The file a ``ConvertApp``'s Load opens.
@MainActor
private enum ConvertProbe {
    static var url: URL?
}

/// An editor with a Convert to JSON command, as an app's would be.
private struct ConvertApp: App {
    init() {}

    var body: some Scene {
        DocumentGroup(newDocument: ConvertibleDoc()) { file in
            ConvertPage(file: file)
        }
    }
}

private struct ConvertPage: View {
    let file: FileDocumentConfiguration<ConvertibleDoc>

    @Environment(\.openDocument) private var openDocument

    var body: some View {
        VStack {
            Text(verbatim: "file=\(file.fileURL?.lastPathComponent ?? "none")")
            Button("load") {
                Task {
                    if let url = ConvertProbe.url { try? await openDocument(at: url) }
                }
            }
            Button("convert") { file.contentType = .json }
        }
    }
}

/// What a session was told to move to the Trash, moved to a folder of the
/// test's own: never the Trash of whoever runs the tests.
@MainActor
private final class TestTrash {
    private(set) var moved: [URL] = []
    var fails = false
    let folder: URL

    init(in folder: DocumentFolder) throws {
        self.folder = folder.url("trash")
        try FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
    }

    func move(_ url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(url.lastPathComponent))
        moved.append(url)
    }
}

@MainActor
@Suite("In-place document format conversion", .rendersEnglishUI)
struct DocumentFormatConversionTests {
    /// `notes.txt` open in a session, converted to JSON by its editor, and
    /// the session's trash.
    private func converted(in folder: DocumentFolder) async throws -> (DocumentSession, TestTrash) {
        let url = try folder.write("hello", "notes.txt")
        let store = FileDocumentStore(make: { ConvertibleDoc() })
        let session = DocumentSession(store: store, isViewer: false)
        let trash = try TestTrash(in: folder)
        session.moveToTrash = { try trash.move($0) }
        try await session.open(url)
        #expect(session.contentType == .plainText)
        #expect(session.diskContentType == .plainText)
        #expect(session.nameToSaveAs == "notes.txt")
        #expect(!session.isEdited)

        // As an editor's Convert to JSON does, through FileDocumentConfiguration.contentType.
        let config = try #require(store.configuration(in: session) as? FileDocumentConfiguration<ConvertibleDoc>)
        config.contentType = .json
        #expect(session.contentType == .json)
        #expect(session.isEdited)
        #expect(session.nameToSaveAs == "notes.json", "Save As… proposes the new extension")
        return (session, trash)
    }

    // The earlier expectation, Replace File writing JSON into notes.txt, was
    // the fault the owner named (TUI-FORMAT-ALERT, 2026-12-27): the
    // extension changes with the format.
    @Test("Save of a converted document asks, then writes beside the original under the new extension")
    func saveWritesBesideTheOriginal() async throws {
        let folder = try DocumentFolder()
        let (session, trash) = try await converted(in: folder)

        session.save()
        #expect(session.isAskingAboutFormat)
        #expect(
            session.formatAsked
                == FormatQuestion(
                    present: .plainText, inPlace: .json, isConversion: true, beside: folder.url("notes.json")))
        #expect(folder.read("notes.json") == nil, "nothing is written before the answer")
        let message = DocumentConversionWords.formatMessage(session)
        #expect(!message.contains("can’t be saved"), "the app can write the file as it is: \(message)")
        #expect(message.contains("“notes.json”"), "it says where Save writes: \(message)")
        #expect(message.contains("leaves “notes.txt”"), "and what becomes of the file: \(message)")

        session.answerSaveBeside()
        await settle(until: { !session.isWriting && session.isAskingAboutOldFile })
        #expect(folder.read("notes.json") == "{\"text\":\"hello\"}")
        #expect(folder.read("notes.txt") == "hello", "the original is untouched")
        #expect(session.fileURL == folder.url("notes.json"), "the document points at the new file")
        #expect(session.diskContentType == .json)
        #expect(!session.isEdited)

        // Then the old file: asked about, and left where it is by Keep.
        #expect(session.isAskingAboutOldFile)
        #expect(session.oldFileAsked == OldFileQuestion(old: folder.url("notes.txt"), new: folder.url("notes.json")))
        let question = DocumentConversionWords.oldFileMessage(session)
        #expect(question.contains("“notes.txt”") && question.contains("“notes.json”"), "\(question)")
        session.answerKeepOldFile()
        #expect(!session.isAskingAboutOldFile)
        #expect(folder.read("notes.txt") == "hello")
        #expect(trash.moved.isEmpty)

        // The next Save is an ordinary one, over the new file.
        session.noteEdit()
        session.save()
        await settle(until: { !session.isEdited })
        #expect(!session.isAskingAboutFormat)
    }

    /// Through the window: the buttons each alert opens on are the ruling's
    /// defaults, Save and then Keep.
    @Test("In the window, Return saves beside the original, and Return again keeps the old file")
    func theAlertsOpenOnSaveAndThenKeep() async throws {
        let folder = try DocumentFolder()
        let url = try folder.write("hello", "notes.txt")
        let app = TestApp(ConvertApp(), width: 90, height: 28)
        app.advance(by: .zero)
        await app.see("file=none")
        ConvertProbe.url = url
        app.tap("load")
        await app.see("file=notes.txt")
        app.tap("convert")
        app.press(.character("s"), modifiers: .control)
        await app.see("Save in Another Format?")
        #expect(app.text.contains("notes.json"), "\(app.text)")
        #expect(!app.text.contains("Replace File"), "\(app.text)")
        #expect(app.text.contains("Save As…") && app.text.contains("Cancel"), "\(app.text)")
        #expect(folder.read("notes.json") == nil)

        app.press(.enter)
        await app.see("Keep the Original File?")
        #expect(folder.read("notes.json") == "{\"text\":\"hello\"}")
        #expect(app.text.contains("Move to Trash"), "\(app.text)")

        app.press(.enter)
        await app.see("file=notes.json")
        #expect(!app.text.contains("Keep the Original File?"), "\(app.text)")
        #expect(folder.read("notes.txt") == "hello", "Keep is the button it opens on")
    }

    @Test("Move to Trash moves the old file to the Trash, and deletes nothing")
    func theOldFileGoesToTheTrash() async throws {
        let folder = try DocumentFolder()
        let (session, trash) = try await converted(in: folder)
        var wentOn = 0
        session.save(then: DocumentSession.PendingWork(run: { wentOn += 1 }))
        session.answerSaveBeside()
        await settle(until: { !session.isWriting && session.isAskingAboutOldFile })
        #expect(wentOn == 0, "what waited on the save waits on the answer")

        session.answerTrashOldFile()
        #expect(trash.moved == [folder.url("notes.txt")])
        #expect(folder.read("notes.txt") == nil)
        #expect(folder.read("trash/notes.txt") == "hello", "moved, not deleted")
        #expect(folder.read("notes.json") == "{\"text\":\"hello\"}")
        #expect(wentOn == 1)
        #expect(session.failure == nil)
    }

    @Test("An old file that cannot be moved to the Trash stays, and an alert says so")
    func aFailedTrashKeepsTheFile() async throws {
        let folder = try DocumentFolder()
        let (session, trash) = try await converted(in: folder)
        trash.fails = true
        var wentOn = 0
        var abandoned = 0
        session.save(then: DocumentSession.PendingWork(run: { wentOn += 1 }, abandoned: { abandoned += 1 }))
        session.answerSaveBeside()
        await settle(until: { !session.isWriting && session.isAskingAboutOldFile })
        session.answerTrashOldFile()
        #expect(folder.read("notes.txt") == "hello")
        #expect(session.failure?.title.contains("notes.txt") == true)
        #expect(session.failure?.offersSaveAs == false)
        #expect((wentOn, abandoned) == (0, 1), "what waited is abandoned, so that the alert is read")
    }

    @Test("A file already at the new name is asked about before it is replaced")
    func anExistingFileIsAskedAbout() async throws {
        let folder = try DocumentFolder()
        try folder.write("theirs", "notes.json")
        let (session, _) = try await converted(in: folder)

        session.save()
        session.answerSaveBeside()
        #expect(session.isAskingAboutExistingFile)
        #expect(!session.isWriting)
        #expect(folder.read("notes.json") == "theirs")
        #expect(DocumentConversionWords.existingFileTitle(session).contains("“notes.json”"))

        // Cancel: nothing written, the document still edited and converted.
        session.answerKeepExistingFile()
        #expect(!session.isAskingAboutExistingFile)
        #expect(folder.read("notes.json") == "theirs")
        #expect(session.isEdited)
        #expect(session.fileURL == folder.url("notes.txt"))
        #expect(session.contentType == .json)

        // Asked again at the next Save, and Replace writes.
        session.save()
        #expect(session.isAskingAboutFormat)
        session.answerSaveBeside()
        #expect(session.isAskingAboutExistingFile)
        session.answerReplaceExistingFile()
        await settle(until: { !session.isWriting && session.isAskingAboutOldFile })
        #expect(folder.read("notes.json") == "{\"text\":\"hello\"}")
        #expect(folder.read("notes.txt") == "hello")
        #expect(session.fileURL == folder.url("notes.json"))
    }

    @Test("Save As… and Cancel remain, and neither writes beside the original")
    func saveAsAndCancelRemain() async throws {
        let folder = try DocumentFolder()
        let (session, _) = try await converted(in: folder)

        session.save()
        session.answerKeepFormat()
        #expect(!session.isAskingAboutFormat)
        #expect(session.isEdited)
        #expect(folder.read("notes.json") == nil)
        #expect(folder.read("notes.txt") == "hello")

        session.save()
        #expect(session.isAskingAboutFormat)
        session.answerSaveAsInstead()
        #expect(session.isSavePanelShown)
        #expect(folder.read("notes.json") == nil)
        session.savePanelChose(folder.url("other.json"))
        await settle(until: { !session.isEdited })
        #expect(folder.read("other.json") == "{\"text\":\"hello\"}")
        #expect(!session.isAskingAboutOldFile, "a file the panel chose leaves nothing to ask about")
        #expect(folder.read("notes.txt") == "hello")
    }

    /// The save's own type was written over the document's when it finished,
    /// so a conversion made meanwhile was lost while its edit stayed counted.
    @Test("A conversion made while a save is being written survives the save")
    func aConversionDuringASaveSurvives() async throws {
        let folder = try DocumentFolder()
        let url = try folder.write("hello", "notes.txt")
        let store = FileDocumentStore(make: { ConvertibleDoc() })
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(url)
        session.noteEdit()
        session.save()
        try #require(session.isWriting, "the write is under way, and has not answered")
        session.setContentType(.json)
        await settle(until: { !session.isWriting })
        #expect(folder.read("notes.txt") == "hello", "the save wrote what it began with, as plain text")
        #expect(session.diskContentType == .plainText)
        #expect(session.contentType == .json, "the conversion is kept")
        #expect(session.isEdited)
        #expect(session.nameToSaveAs == "notes.json")
    }

    @Test("A new document replacing the converted one drops the question about its old file")
    func aNewDocumentDropsTheOldFileQuestion() async throws {
        let folder = try DocumentFolder()
        let (session, trash) = try await converted(in: folder)
        session.save()
        session.answerSaveBeside()
        await settle(until: { !session.isWriting && session.isAskingAboutOldFile })
        session.new()
        #expect(!session.isAskingAboutOldFile)
        #expect(folder.read("notes.txt") == "hello")
        #expect(trash.moved.isEmpty)
    }

    #if canImport(UniformTypeIdentifiers)
        @Test("A conversion to a type with the file's own extension is over the file or elsewhere, and says so truthfully")
        func aConversionWithNoOtherNameReplacesInPlace() async throws {
            let folder = try DocumentFolder()
            let url = try folder.write("hello", "notes.txt")
            let store = FileDocumentStore(make: { SameNameDoc() })
            let session = DocumentSession(store: store, isViewer: false)
            try await session.open(url)
            session.setContentType(SameNameDoc.loose)
            try #require(session.nameToSaveAs == "notes.txt", "the fixture's types share the name")

            session.save()
            #expect(session.isAskingAboutFormat)
            #expect(
                session.formatAsked
                    == FormatQuestion(present: .plainText, inPlace: SameNameDoc.loose, isConversion: true, beside: nil))
            let message = DocumentConversionWords.formatMessage(session)
            #expect(!message.contains("can’t be saved"), "\(message)")
            #expect(message.contains("Save over the file"), "\(message)")
            session.answerReplaceFile()
            await settle(until: { !session.isEdited })
            #expect(session.diskContentType == SameNameDoc.loose)
            #expect(!session.isAskingAboutOldFile)
        }
    #endif
}

#if !os(Windows) && !canImport(WASILibc)
@Suite("The Trash a converted document's old file goes to")
struct DocumentTrashTests {
    @Test("A file moved to a FreeDesktop trash is under files, with a record of where it was")
    func freeDesktopTrash() throws {
        let folder = try DocumentFolder()
        let file = try folder.write("hello", "my notes.txt")
        let trash = folder.url("Trash")
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try DocumentTrash.move(file, toTrashAt: trash, at: date)
        #expect(folder.read("my notes.txt") == nil)
        #expect(folder.read("Trash/files/my notes.txt") == "hello")
        let record = try #require(folder.read("Trash/info/my notes.txt.trashinfo"))
        let lines = record.split(separator: "\n").map(String.init)
        #expect(lines.first == "[Trash Info]")
        #expect(lines.contains { $0.hasPrefix("Path=/") && $0.hasSuffix("/my%20notes.txt") }, "\(record)")
        #expect(lines.contains("DeletionDate=\(DocumentTrash.stamp(date))"), "\(record)")

        // A second of the name does not replace the first.
        let again = try folder.write("second", "my notes.txt")
        try DocumentTrash.move(again, toTrashAt: trash, at: date)
        #expect(folder.read("Trash/files/my notes.txt") == "hello")
        #expect(folder.read("Trash/files/my notes 2.txt") == "second")
        #expect(folder.read("Trash/info/my notes 2.txt.trashinfo") != nil)
    }

    @Test("A file that cannot be moved leaves no record behind")
    func aFailedMoveLeavesNoRecord() throws {
        let folder = try DocumentFolder()
        let trash = folder.url("Trash")
        #expect(throws: (any Error).self) {
            try DocumentTrash.move(folder.url("absent.txt"), toTrashAt: trash)
        }
        #expect(folder.read("Trash/info/absent.txt.trashinfo") == nil)
    }

    @Test("The record's date is the specification's, whatever the person's calendar")
    func stamp() throws {
        let zone = try #require(TimeZone(secondsFromGMT: 3600))
        #expect(DocumentTrash.stamp(Date(timeIntervalSince1970: 0), in: zone) == "1970-01-01T01:00:00")
        #expect(DocumentTrash.stamp(Date(timeIntervalSince1970: 1_800_000_000), in: zone) == "2027-01-15T09:00:00")
    }
}
#endif
