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

    /// A document whose saves wait until a test lets them answer.
    private final class Store: DocumentStore {
        var readableContentTypes: [UTType] { [.plainText] }
        var writableContentTypes: [UTType] { [.plainText] }
        var hasDocument: Bool { true }
        var canMakeNew: Bool { true }
        func makeNew() {}
        func load(from url: URL, as type: UTType) async throws {}
        func watchForEdits(contentType: UTType, _ edited: @escaping @MainActor @Sendable () -> Void) {}
        func configuration(in session: DocumentSession) -> Any? { nil }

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
            #expect(store.saved == [old, other])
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
}
