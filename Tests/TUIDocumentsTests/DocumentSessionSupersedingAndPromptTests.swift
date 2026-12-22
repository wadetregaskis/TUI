//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSessionSupersedingAndPromptTests.swift
//
//  Covers concurrent `open` superseding, overlapping `save` completion order,
//  Save-As edit watching against the new contentType, and clean prompt reset
//  when `show(fileURL:contentType:)` installs a replacement document.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIDocuments
import TUIFilePanels
@testable import TUITestSupport

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

@MainActor
@Suite("Document session superseding, save ordering, and prompt cleanup")
struct DocumentSessionSupersedingAndPromptTests {

    private final class Store: DocumentStore {
        var readableContentTypes: [UTType] { [.plainText, .json] }
        var writableContentTypes: [UTType] { [.plainText, .json] }
        var hasDocument = true
        var canMakeNew = true
        var newCalls = 0

        func makeNew() { newCalls += 1 }
        func configuration(in session: DocumentSession) -> Any? { nil }

        var watchedTypes: [UTType] = []
        func watchForEdits(contentType: UTType, _ edited: @escaping @MainActor @Sendable () -> Void) {
            watchedTypes.append(contentType)
        }

        struct PendingRead {
            let url: URL
            let continuation: CheckedContinuation<Void, Never>
        }

        var suspendedURLs: Set<URL> = []
        var pendingReads: [PendingRead] = []
        var completedReads = 0
        var appliedReads: [URL] = []

        func read(from url: URL, as type: UTType) async throws -> @MainActor () -> Void {
            if suspendedURLs.contains(url) {
                await withCheckedContinuation { continuation in
                    pendingReads.append(PendingRead(url: url, continuation: continuation))
                }
            }
            completedReads += 1
            return { self.appliedReads.append(url) }
        }

        func resumeRead(for url: URL) async {
            guard let index = pendingReads.firstIndex(where: { $0.url == url }) else { return }
            let count = completedReads
            let entry = pendingReads.remove(at: index)
            entry.continuation.resume()
            await settle(until: { self.completedReads > count })
        }

        struct PendingSave {
            let url: URL
            let continuation: CheckedContinuation<Void, Never>
        }

        var pendingSaves: [PendingSave] = []
        var completedSaves: [URL] = []
        var saveResults: [URL: Result<URL, any Error>] = [:]

        /// The saves begun and not yet answered, and the most there have been.
        var savesInFlight = 0
        var mostSavesAtOnce = 0

        func save(to url: URL, as type: UTType, existing: URL?) async -> Result<URL, any Error> {
            savesInFlight += 1
            mostSavesAtOnce = max(mostSavesAtOnce, savesInFlight)
            await withCheckedContinuation { continuation in
                pendingSaves.append(PendingSave(url: url, continuation: continuation))
            }
            savesInFlight -= 1
            completedSaves.append(url)
            return saveResults[url] ?? .success(url)
        }

        func finishSave(for url: URL) async {
            guard let index = pendingSaves.firstIndex(where: { $0.url == url }) else { return }
            let count = completedSaves.count
            let entry = pendingSaves.remove(at: index)
            entry.continuation.resume()
            await settle(until: { self.completedSaves.count > count })
        }
    }

    @Test("New supersedes an unedited in-flight open without overwriting the new document")
    func newSupersedesInFlightOpen() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("alpha", "alpha.txt")
        let store = Store()
        store.suspendedURLs = [fileA]
        let session = DocumentSession(store: store, isViewer: false)

        let openingA = Task { try await session.open(fileA) }
        await settle(until: { !store.pendingReads.isEmpty })

        session.new()
        await settle(until: { session.documentNumber == 1 })
        let newDocNumber = session.documentNumber

        await store.resumeRead(for: fileA)
        await #expect(throws: CancellationError.self) { try await openingA.value }
        #expect(store.appliedReads.isEmpty)
        #expect(session.fileURL == nil)
        #expect(session.documentNumber == newDocNumber)
    }

    @Test("An invalid path open fails without cancelling a live slow open")
    func invalidPathDoesNotCancelInFlightOpen() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("alpha", "alpha.txt")
        let store = Store()
        store.suspendedURLs = [fileA]
        let session = DocumentSession(store: store, isViewer: false)

        let openingA = Task { try await session.open(fileA) }
        await settle(until: { !store.pendingReads.isEmpty })

        // An early throw in file-type/folder validation must not invalidate `openingA`.
        await #expect(throws: (any Error).self) { try await session.open(folder.root) }

        await store.resumeRead(for: fileA)
        try await openingA.value
        #expect(session.fileURL == fileA)
        #expect(store.appliedReads == [fileA] as [URL])
    }

    @Test("A later open supersedes an earlier slow open")
    func laterOpenSupersedesSlowOpen() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("alpha", "alpha.txt")
        let fileB = try folder.write("beta", "beta.txt")
        let store = Store()
        store.suspendedURLs = [fileA]
        let session = DocumentSession(store: store, isViewer: false)

        let openingA = Task { try await session.open(fileA) }
        await settle(until: { !store.pendingReads.isEmpty })

        try await session.open(fileB)
        #expect(session.fileURL == fileB)
        #expect(store.appliedReads == [fileB] as [URL])

        await store.resumeRead(for: fileA)
        await #expect(throws: CancellationError.self) { try await openingA.value }
        #expect(session.fileURL == fileB)
        #expect(store.appliedReads == [fileB] as [URL])
    }

    @Test("A Save As chosen while a save is written waits for it, and its file is the document's after")
    func saveAsDuringSave() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("a", "a.txt")
        let fileB = try folder.write("b", "b.json")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(fileA)

        // A slow save to fileA.
        session.save()
        await settle(until: { store.pendingSaves.count == 1 })

        // While it is written, a Save As to fileB: it waits.
        session.saveAs()
        session.savePanelChose(fileB)
        for _ in 0..<200 { await Task.yield() }
        #expect(store.pendingSaves.map(\.url) == [fileA] as [URL])

        await store.finishSave(for: fileA)
        await settle(until: { store.pendingSaves.count == 1 })
        #expect(store.pendingSaves.map(\.url) == [fileB] as [URL])
        await store.finishSave(for: fileB)
        #expect(store.mostSavesAtOnce == 1)
        #expect(session.fileURL == fileB)
        #expect(session.contentType == .json)
        #expect(!session.isEdited)
    }

    /// The save's failure is told, since its file was not written, and the
    /// Save As behind it is written all the same.
    @Test("A save that fails is reported, and the Save As waiting behind it is still written")
    func failedSaveBeforeSaveAs() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("a", "a.txt")
        let fileB = try folder.write("b", "b.json")
        let store = Store()
        struct Boom: Error {}
        store.saveResults[fileA] = .failure(Boom())
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(fileA)

        session.save()
        await settle(until: { store.pendingSaves.count == 1 })

        session.saveAs()
        session.savePanelChose(fileB)
        await store.finishSave(for: fileA)
        #expect(session.failure?.title.contains("a.txt") == true)

        await settle(until: { store.pendingSaves.count == 1 })
        await store.finishSave(for: fileB)
        #expect(session.failure?.title.contains("a.txt") == true)
        #expect(session.fileURL == fileB)
    }

    /// Save, then New with Don't Save before the save answered: the document
    /// saved is gone from the window, so its failure was dropped, and the
    /// edits with it, without a word.
    @Test("A save that fails after New replaced its document is still reported")
    func failedSaveOfReplacedDocumentIsReported() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("a", "a.txt")
        let store = Store()
        struct Boom: Error {}
        store.saveResults[fileA] = .failure(Boom())
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(fileA)
        session.noteEdit()

        session.save()
        await settle(until: { store.pendingSaves.count == 1 })
        session.new()
        await settle(until: { session.isAskingToSave })
        session.answerDontSave()
        #expect(session.fileURL == nil)

        await store.finishSave(for: fileA)
        #expect(session.failure?.title.contains("a.txt") == true)
    }

    /// Each save ran at once, in a task of its own, off the main actor: the
    /// older of two to one file could be the last to replace it, and the
    /// title then said saved over a file without the later changes.
    @Test("A save begun while another is written waits its turn, and those waiting for the same file are one")
    func savesTakeTurns() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("a", "a.txt")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(fileA)
        session.noteEdit()

        session.save()
        await settle(until: { store.pendingSaves.count == 1 })
        session.noteEdit()
        session.save()
        session.save()
        // Turns in which a save that did not wait would begin.
        for _ in 0..<200 { await Task.yield() }
        #expect(store.mostSavesAtOnce == 1, "a second save was written beside the first")

        await store.finishSave(for: fileA)
        #expect(session.isEdited, "the first save had not the edit made since")
        await settle(until: { store.pendingSaves.count == 1 }, timeout: .seconds(20))
        await store.finishSave(for: fileA)
        for _ in 0..<200 { await Task.yield() }
        #expect(store.completedSaves == [fileA, fileA] as [URL])
        #expect(store.pendingSaves.isEmpty)
        #expect(!session.isEdited)
    }

    /// The document's file changed only when the Save As had been written,
    /// so a Save meanwhile went to the old file, which the Save As was to
    /// leave alone, and the window stayed on it.
    @Test("A Save pressed while a Save As is written follows it to the new file")
    func saveDuringSaveAs() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("a", "a.txt")
        let fileB = folder.url("b.txt")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(fileA)

        session.saveAs()
        session.savePanelChose(fileB)
        await settle(until: { store.pendingSaves.count == 1 })
        session.noteEdit()
        session.save()
        for _ in 0..<200 { await Task.yield() }
        await store.finishSave(for: fileB)
        await settle(until: { store.pendingSaves.count == 1 }, timeout: .seconds(20))
        #expect(store.pendingSaves.map(\.url) == [fileB] as [URL])
        await store.finishSave(for: fileB)
        for _ in 0..<200 { await Task.yield() }
        #expect(store.completedSaves == [fileB, fileB] as [URL])
        #expect(session.fileURL == fileB)
        #expect(!session.isEdited)
    }

    @Test("A Save pressed while a Save As that fails is written falls back to the file the document had")
    func saveDuringFailedSaveAs() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("a", "a.txt")
        let fileB = folder.url("b.txt")
        let store = Store()
        struct Boom: Error {}
        store.saveResults[fileB] = .failure(Boom())
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(fileA)

        session.saveAs()
        session.savePanelChose(fileB)
        await settle(until: { store.pendingSaves.count == 1 })
        session.noteEdit()
        session.save()
        // Not to the old file while the Save As may yet replace it.
        for _ in 0..<200 { await Task.yield() }
        #expect(store.pendingSaves.map(\.url) == [fileB] as [URL])
        await store.finishSave(for: fileB)
        await settle(until: { store.pendingSaves.count == 1 }, timeout: .seconds(20))
        #expect(session.failure?.title.contains("b.txt") == true)
        #expect(store.pendingSaves.map(\.url) == [fileA] as [URL])
        await store.finishSave(for: fileA)
        #expect(session.fileURL == fileA)
    }

    @Test("A Save pressed while an untitled document's first save is written waits for it, and opens no second panel")
    func saveDuringFirstSave() async throws {
        let folder = try DocumentFolder()
        let fileB = folder.url("b.txt")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        session.noteEdit()

        session.save()
        #expect(session.isSavePanelShown)
        // As the panel does as it goes.
        session.isSavePanelShown = false
        session.savePanelChose(fileB)
        await settle(until: { store.pendingSaves.count == 1 })
        session.noteEdit()
        session.save()
        #expect(!session.isSavePanelShown)
        await store.finishSave(for: fileB)
        await settle(until: { store.pendingSaves.count == 1 }, timeout: .seconds(20))
        #expect(store.pendingSaves.map(\.url) == [fileB] as [URL])
        await store.finishSave(for: fileB)
        #expect(session.fileURL == fileB)
    }

    @Test("Save-As watches subsequent edits using the newly saved contentType")
    func saveAsWatchesNewContentType() async throws {
        let folder = try DocumentFolder()
        let textFile = try folder.write("hi", "doc.txt")
        let jsonFile = try folder.write("{}", "doc.json")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(textFile)

        session.saveAs()
        session.savePanelChose(jsonFile)
        await settle(until: { !store.pendingSaves.isEmpty })
        #expect(store.watchedTypes.last == .json)
        await store.finishSave(for: jsonFile)
    }

    @Test("Showing a new document resets isAskingToSave even when the dialog caller left it true")
    func showResetsSavePromptState() async throws {
        let folder = try DocumentFolder()
        let fileA = try folder.write("a", "a.txt")
        let store = Store()
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(fileA)
        session.noteEdit()

        session.new()
        await settle(until: { session.isAskingToSave })
        session.answerDontSave()

        #expect(session.fileURL == nil)
        #expect(!session.isEdited)
        #expect(!session.isAskingToSave)
    }
}
