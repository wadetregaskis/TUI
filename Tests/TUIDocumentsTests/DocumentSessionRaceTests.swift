//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSessionRaceTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIDocuments
@testable import TUITestSupport

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// What a document session does when the document changes under work in
/// flight: a save that answers after the document it saved was replaced, and
/// edits made while an Open reads the file that replaces them.
@MainActor
@Suite("Document session: work in flight when the document changes")
struct DocumentSessionRaceTests {

    /// A document whose saves, and reads where a test says, wait until the
    /// test lets them answer.
    private final class Store: DocumentStore {
        var readableContentTypes: [UTType] { [.plainText] }
        var writableContentTypes: [UTType] { [.plainText] }
        var hasDocument: Bool { true }
        var canMakeNew: Bool { true }
        func makeNew() {}
        func watchForEdits(contentType: UTType, _ edited: @escaping @MainActor @Sendable () -> Void) {}
        func configuration(in session: DocumentSession) -> Any? { nil }

        /// Whether a read waits for ``finishReading()``.
        var readsWait = false
        /// The read waiting to answer.
        var reading: CheckedContinuation<Void, Never>?
        /// How many reads have answered, and how many have replaced the document.
        var read = 0
        var replaced = 0

        func read(from url: URL, as type: UTType) async throws -> @MainActor () -> Void {
            if readsWait { await withCheckedContinuation { reading = $0 } }
            // As with `saved`: back into the session's task with no suspension.
            read += 1
            return { self.replaced += 1 }
        }

        /// Lets the read answer, and waits until it has.
        func finishReading() async {
            let count = read
            reading?.resume()
            reading = nil
            await settle(until: { self.read > count })
        }

        /// The save waiting to answer.
        var saving: CheckedContinuation<Void, Never>?
        /// Where the saves wrote.
        var saved: [URL] = []

        func save(to url: URL, as type: UTType, existing: URL?) async -> Result<URL, any Error> {
            await withCheckedContinuation { saving = $0 }
            // Then straight back into the session's own task, with no
            // suspension between: what a test sees here, it has done too.
            saved.append(url)
            return .success(url)
        }

        /// Lets the save answer, and waits until it has.
        func finishSaving() async {
            let count = saved.count
            saving?.resume()
            saving = nil
            await settle(until: { self.saved.count > count })
        }
    }

    @Test(
        "A save that answers after New or Open took its place leaves the new document its own file, or none",
        arguments: [false, true])
    func saveAnsweringAfterReplacement(byOpening: Bool) async throws {
        let folder = try DocumentFolder()
        let old = try folder.write("old", "old.txt")
        let other = try folder.write("other", "other.txt")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(old)
        session.noteEdit()

        session.save()
        await settle(until: { store.saving != nil })
        if byOpening {
            session.open(chosen: other)
        } else {
            session.new()
        }
        // Open asks from a task of its own.
        await settle(until: { session.isAskingToSave })
        session.answerDontSave()
        await settle(until: { session.fileURL != old })
        let replaced = session.fileURL
        await store.finishSaving()

        // Not the saved document's file: the one now shown keeps its own.
        #expect(session.fileURL == replaced)
        #expect(session.fileURL == (byOpening ? other : nil))
        // The folder of the file last saved, which the save panel opens on.
        #expect(session.lastFolder?.path == folder.root.path)
        // So Save asks where, or writes the document's own file, never the old one's.
        session.save()
        if byOpening {
            await settle(until: { store.saving != nil })
            await store.finishSaving()
            #expect(store.saved == [old, other] as [URL])
        } else {
            #expect(session.isSavePanelShown)
            #expect(store.saving == nil)
        }
    }

    @Test("What waited on a save is abandoned when the document is replaced before the save answers")
    func workWaitingOnAReplacedSave() async throws {
        let folder = try DocumentFolder()
        let old = try folder.write("old", "old.txt")
        let other = try folder.write("other", "other.txt")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(old)
        session.noteEdit()

        // Open, answered Save: the Open waits on the save.
        let opening = Task { try await session.open(other) }
        await settle(until: { session.isAskingToSave })
        session.answerSave()
        await settle(until: { store.saving != nil })
        // New meanwhile, answered Don't Save.
        session.new()
        #expect(session.isAskingToSave)
        session.answerDontSave()
        await store.finishSaving()

        // The Open waited to replace the document the save saved, which New
        // replaced already: run now, it would replace the new one unasked.
        await #expect(throws: CancellationError.self) { try await opening.value }
        #expect(session.fileURL == nil)
    }

    @Test("Edits made while an Open reads its file are asked about before it replaces them", arguments: [false, true])
    func editsDuringTheRead(keep: Bool) async throws {
        let folder = try DocumentFolder()
        let file = try folder.write("read", "read.txt")
        let store = Store()
        store.readsWait = true
        let session = DocumentSession(store: store, isViewer: false)

        // Unedited, so the Open asks nothing before it reads.
        let opening = Task { try await session.open(file) }
        await settle(until: { store.reading != nil })
        session.noteEdit()
        await store.finishReading()

        #expect(session.isAskingToSave)
        #expect(store.replaced == 0)
        if keep {
            session.answerCancel()
            await #expect(throws: CancellationError.self) { try await opening.value }
            #expect(store.replaced == 0)
            #expect(session.fileURL == nil)
            #expect(session.isEdited)
        } else {
            session.answerDontSave()
            try await opening.value
            #expect(store.replaced == 1)
            #expect(session.fileURL == file)
            #expect(!session.isEdited)
        }
    }

    @Test("An Open whose read saw no edits replaces the document without asking again")
    func noEditsDuringTheRead() async throws {
        let folder = try DocumentFolder()
        let file = try folder.write("read", "read.txt")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        session.noteEdit()

        let opening = Task { try await session.open(file) }
        await settle(until: { session.isAskingToSave })
        // As the question's alert does as it goes.
        session.isAskingToSave = false
        session.answerDontSave()
        try await opening.value

        #expect(store.replaced == 1)
        #expect(!session.isAskingToSave)
        #expect(session.fileURL == file)
    }

    /// The question was answered Save, the editor had the keys again while
    /// the save was written, and what was typed then was in no file: New and
    /// Open replaced it, and quitting quit, without a word.
    @Test(
        "Edits made while the question's Save is written are asked about before New, Open or quitting goes on",
        arguments: ["new", "open", "quit"])
    func editsDuringAnAnsweredSave(before work: String) async throws {
        let folder = try DocumentFolder()
        let old = try folder.write("old", "old.txt")
        let other = try folder.write("other", "other.txt")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(old)
        session.noteEdit()
        let shown = session.documentNumber
        var quit = false
        switch work {
        case "new": session.new()
        case "open": session.open(chosen: other)
        default: session.pastChanges(.init(run: { quit = true }))
        }
        // Open asks from a task of its own.
        await settle(until: { session.isAskingToSave })
        // As the question's alert does as it goes.
        session.isAskingToSave = false
        session.answerSave()
        await settle(until: { store.saving != nil })
        session.noteEdit()
        await store.finishSaving()
        await settle(until: { session.isAskingToSave || session.documentNumber != shown || quit }, timeout: .seconds(20))

        // The document typed in is still there, and asked about.
        #expect(session.isAskingToSave)
        #expect(session.documentNumber == shown)
        #expect(session.fileURL == old)
        #expect(session.isEdited)
        #expect(!quit)
        // Answered, the work goes on.
        session.isAskingToSave = false
        session.answerDontSave()
        await settle(until: { session.documentNumber != shown || quit }, timeout: .seconds(20))
        #expect(work == "quit" ? quit : session.documentNumber != shown)
    }

    @Test("Sequence counters wrap cleanly at Int.max without trapping")
    func sequenceCountersWrapCleanly() async {
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        session.editCount = Int.max
        session.watchNumber = Int.max
        session.documentNumber = Int.max

        session.noteEdit()
        #expect(session.editCount == Int.min)

        session.new()
        session.answerDontSave()
        await settle(until: { session.documentNumber == Int.min })
        #expect(session.documentNumber == Int.min)
        #expect(session.watchNumber == Int.min)
    }
}
