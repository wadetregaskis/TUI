//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentObservationGapTests.swift
//
//  Created by LAYERED.work
//  License: MIT

#if canImport(Combine)
import Combine
#endif
import Foundation
import Observation
import Testing
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

@testable import TUIDocuments
@testable import TUIFoundation
@testable import TUITestSupport

@Observable
private final class ObservedRefDoc: ReferenceFileDocument, @unchecked Sendable {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String
    @ObservationIgnored var snapshotCount = 0

    init(text: String = "") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        self.text = configuration.file.regularFileContents.flatMap { String(bytes: $0, encoding: .utf8) } ?? ""
    }

    func snapshot(contentType: UTType) throws -> String {
        snapshotCount += 1
        return text
    }

    func fileWrapper(snapshot: String, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(snapshot.utf8))
    }
}

@Observable
private final class FailingRefDoc: ReferenceFileDocument, @unchecked Sendable {
    struct SnapshotFailure: Error, CustomStringConvertible {
        var description: String { "boom-snapshot" }
    }
    static var readableContentTypes: [UTType] { [.plainText] }
    init() {}
    init(configuration: ReadConfiguration) throws {}
    func snapshot(contentType: UTType) throws -> String { throw SnapshotFailure() }
    func fileWrapper(snapshot: String, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(snapshot.utf8))
    }
}

@MainActor
private final class PausingReferenceStore: DocumentStore {
    let inner: ReferenceDocumentStore<ObservedRefDoc>
    var readStarted = false
    private var resumeContinuation: CheckedContinuation<Void, Never>?

    init(inner: ReferenceDocumentStore<ObservedRefDoc>) {
        self.inner = inner
    }

    var readableContentTypes: [UTType] { inner.readableContentTypes }
    var writableContentTypes: [UTType] { inner.writableContentTypes }
    var hasDocument: Bool { inner.hasDocument }
    var canMakeNew: Bool { inner.canMakeNew }

    func makeNew() { inner.makeNew() }

    func resumeRead() {
        resumeContinuation?.resume()
        resumeContinuation = nil
    }

    func read(from url: URL, as type: UTType) async throws -> @MainActor () -> Void {
        readStarted = true
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.resumeContinuation = continuation
        }
        return try await inner.read(from: url, as: type)
    }

    func save(to url: URL, as type: UTType, existing: URL?) async -> Result<URL, any Error> {
        await inner.save(to: url, as: type, existing: existing)
    }

    func prepareSave(to url: URL, as type: UTType, existing: URL?) -> @MainActor () async -> Result<URL, any Error> {
        inner.prepareSave(to: url, as: type, existing: existing)
    }

    func watchForEdits(contentType: UTType, _ edited: @escaping @MainActor @Sendable () -> Void) {
        inner.watchForEdits(contentType: contentType, edited)
    }

    func configuration(in session: DocumentSession) -> Any? {
        inner.configuration(in: session)
    }
}

@MainActor
@Suite("ReferenceDocumentStore edit observation avoids per-edit snapshots while catching save/open races")
struct DocumentObservationGapTests {

    @Test("Observable ReferenceFileDocument marks edited synchronously without re-snapshotting on every dirty edit")
    func doesNotResnapshotOnEveryDirtyEdit() async {
        let doc = ObservedRefDoc(text: "initial")
        let store = ReferenceDocumentStore<ObservedRefDoc>(make: { doc })
        let session = DocumentSession(store: store, isViewer: false)

        #expect(!session.isEdited)
        #expect(doc.snapshotCount == 1, "initial watch arms observation with one snapshot")

        for step in 1...10 {
            doc.text = "edit \(step)"
            if step == 1 {
                #expect(session.isEdited, "first MainActor mutation should mark session edited synchronously")
            }
            await Task.yield()
        }
        #expect(doc.snapshotCount == 1, "dirty edits must not re-snapshot on every keystroke, got \(doc.snapshotCount)")
    }

    @Test("Observation re-arms when save starts and after a clean save completes")
    func rearmsForSaveAndAfterCleanSave() async throws {
        let fileURL = TestFiles.folder.appendingPathComponent("obs-note-\(UUID().uuidString).txt")

        let doc = ObservedRefDoc(text: "initial")
        let store = ReferenceDocumentStore<ObservedRefDoc>(make: { doc })
        let session = DocumentSession(store: store, isViewer: false)

        doc.text = "first"
        #expect(session.isEdited)
        session.savePanelChose(fileURL)
        await settle(until: { !session.isEdited && !session.isWriting })
        #expect(!session.isEdited)

        // Clean again: the next mutation must mark edited synchronously.
        doc.text = "second"
        #expect(session.isEdited, "observation must be armed after a clean save")

        // Start a save, then mutate synchronously while the write task is in flight:
        // write(to:then:) re-arms observation before capturing editsSaved, so the
        // edit keeps session.isEdited true once the save finishes.
        session.save()
        #expect(session.isWriting)
        doc.text = "during-save"
        await settle(until: { !session.isWriting })
        #expect(session.isEdited, "edit made during an in-flight save must keep session.isEdited true")
    }

    @Test("Observation re-arms before async open read so edits during open re-prompt")
    func rearmsBeforeAsyncOpenRead() async throws {
        let otherURL = TestFiles.folder.appendingPathComponent("obs-other-\(UUID().uuidString).txt")
        try Data("from disk".utf8).write(to: otherURL)

        let doc = ObservedRefDoc(text: "initial")
        let pausingStore = PausingReferenceStore(inner: ReferenceDocumentStore<ObservedRefDoc>(make: { doc }))
        let session = DocumentSession(store: pausingStore, isViewer: false)

        // Make the document dirty so open(_:) asks pastChanges() first.
        doc.text = "dirty-before-open"
        #expect(session.isEdited)

        let openTask = Task { try await session.open(otherURL) }
        await settle(until: { session.isAskingToSave })
        let countBeforeDontSave = session.editCount
        session.isAskingToSave = false
        session.answerDontSave()

        // Wait until open(_:) has passed pastChanges(), re-armed watch(), and entered store.read.
        await settle(until: { pausingStore.readStarted })
        doc.text = "edited-during-open"
        #expect(session.editCount > countBeforeDontSave, "open(_:) must re-arm observation before async read")
        pausingStore.resumeRead()

        // Because editCount increased during read, open(_:) must prompt a second time.
        await settle(until: { session.isAskingToSave })
        #expect(session.isAskingToSave, "edit during async open read must re-prompt before replacing")
        session.isAskingToSave = false
        session.answerCancel()
        _ = try? await openTask.value
    }

    @Test("A throwing snapshot while arming observation emits a diagnostic instead of failing silently")
    func throwingSnapshotEmitsDiagnostic() throws {
        let logFile = TestFiles.folder.appendingPathComponent("doc-obs-diag-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: logFile) }

        let store = ReferenceDocumentStore<FailingRefDoc>(make: { FailingRefDoc() })
        store.snapshotDiagnosticDestination = logFile.path
        store.watchForEdits(contentType: .plainText) {}

        let logged = try #require(String(bytes: Data(contentsOf: logFile), encoding: .utf8))
        #expect(logged.contains("snapshot during observation failed"), "\(logged)")
        #expect(logged.contains("boom-snapshot"), "\(logged)")
    }
}
