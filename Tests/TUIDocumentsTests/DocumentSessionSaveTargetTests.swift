//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSessionSaveTargetTests.swift
//
//  What a Save leaves of the file that was there: never written over what
//  another program wrote since the document was read without asking.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIDocuments
@testable import TUIFilePanels
@testable import TUITestSupport

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

@MainActor
@Suite("Document session: where a save goes, and what it keeps of the file")
struct DocumentSessionSaveTargetTests {

    // MARK: - A file changed by another program

    /// A document over a real file, opened.
    private func opened(_ file: URL) async throws -> (DocumentSession, FileDocumentStore<Note>) {
        let store = FileDocumentStore<Note>(make: { Note() })
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(file)
        return (session, store)
    }

    /// Edits the document to `text`, and saves.
    private func save(_ text: String, _ session: DocumentSession, _ store: FileDocumentStore<Note>) async {
        store.replaceDocument(with: Note(text: text))
        session.noteEdit()
        session.save()
        await settle(until: { session.isAskingAboutChangedFile || !session.isEdited }, timeout: .seconds(20))
    }

    /// Nothing remembered what the file was when it was read, so a save
    /// replaced whatever another program had put there since.
    @Test("Save over a file another program changed since it was read asks first, and Cancel leaves the file")
    func changedFileIsAskedAbout() async throws {
        let folder = try DocumentFolder()
        let file = try folder.write("hello", "a.txt")
        let (session, store) = try await opened(file)
        // Another program's, in place: another length, whatever the clock says.
        try folder.write("theirs, and longer", "a.txt")

        await save("mine", session, store)
        #expect(session.isAskingAboutChangedFile)
        #expect(folder.read("a.txt") == "theirs, and longer")

        // As the alert does as it goes.
        session.isAskingAboutChangedFile = false
        session.answerKeepFile()
        for _ in 0..<200 { await Task.yield() }
        #expect(session.isEdited)
        #expect(folder.read("a.txt") == "theirs, and longer")

        // Asked again by the next Save, and Save Anyway writes.
        await save("mine", session, store)
        #expect(session.isAskingAboutChangedFile)
        session.isAskingAboutChangedFile = false
        session.answerSaveAnyway()
        await settle(until: { !session.isEdited }, timeout: .seconds(20))
        #expect(folder.read("a.txt") == "mine")

        // The file is now as this document left it: the next save asks nothing.
        await save("mine too", session, store)
        #expect(!session.isAskingAboutChangedFile)
        #expect(folder.read("a.txt") == "mine too")
    }

    @Test("What waited on a save is abandoned when the changed file is kept, and goes on when it is written over")
    func workWaitingOnTheChangedFile() async throws {
        let folder = try DocumentFolder()
        let file = try folder.write("hello", "a.txt")
        let (session, store) = try await opened(file)
        try folder.write("theirs, and longer", "a.txt")
        store.replaceDocument(with: Note(text: "mine"))
        session.noteEdit()

        var outcome = "waiting"
        session.pastChanges(.init(run: { outcome = "ran" }, abandoned: { outcome = "abandoned" }))
        session.isAskingToSave = false
        session.answerSave()
        await settle(until: { session.isAskingAboutChangedFile || !session.isEdited }, timeout: .seconds(20))
        #expect(session.isAskingAboutChangedFile)
        session.isAskingAboutChangedFile = false
        session.answerKeepFile()
        #expect(outcome == "abandoned")

        session.pastChanges(.init(run: { outcome = "ran" }, abandoned: { outcome = "abandoned" }))
        session.isAskingToSave = false
        session.answerSave()
        await settle(until: { session.isAskingAboutChangedFile || !session.isEdited }, timeout: .seconds(20))
        session.isAskingAboutChangedFile = false
        session.answerSaveAnyway()
        await settle(until: { outcome == "ran" }, timeout: .seconds(20))
        #expect(folder.read("a.txt") == "mine")
    }

    @Test("Save As to another file asks nothing about the one the document was read from")
    func saveAsElsewhereAsksNothing() async throws {
        let folder = try DocumentFolder()
        let file = try folder.write("hello", "a.txt")
        let (session, store) = try await opened(file)
        try folder.write("theirs, and longer", "a.txt")
        store.replaceDocument(with: Note(text: "mine"))
        session.noteEdit()

        session.saveAs()
        session.savePanelChose(folder.url("b.txt"))
        await settle(until: { session.isAskingAboutChangedFile || !session.isEdited }, timeout: .seconds(20))
        #expect(!session.isAskingAboutChangedFile)
        #expect(folder.read("b.txt") == "mine")
        #expect(folder.read("a.txt") == "theirs, and longer")
    }
}
