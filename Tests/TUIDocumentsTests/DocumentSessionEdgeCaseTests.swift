//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSessionEdgeCaseTests.swift
//
//  Created by Testing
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
import TUIFilePanels

@Observable
private final class CountingReferenceDoc: ReferenceFileDocument, @unchecked Sendable {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text = "hello"
    @ObservationIgnored var snapshotCount = 0

    init() {}

    init(configuration: ReadConfiguration) throws {
        self.text = "loaded"
    }

    func snapshot(contentType: UTType) throws -> String {
        snapshotCount += 1
        return text
    }

    func fileWrapper(snapshot: String, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(snapshot.utf8))
    }
}

@MainActor
@Suite("DocumentSession viewer guard and edit observation re-arming", .serialized)
struct DocumentSessionEdgeCaseTests {

    @Test("Read-only viewer DocumentSession never marks isEdited on noteEdit")
    func viewerDocumentSessionNeverMarksIsEdited() {
        let doc = CountingReferenceDoc()
        let store = ReferenceDocumentStore<CountingReferenceDoc>(make: { doc })
        store.makeNew()
        let session = DocumentSession(store: store, isViewer: true)

        session.noteEdit()
        #expect(!session.isEdited, "viewer DocumentSession must never become edited")
    }

    @Test("Save captures snapshot synchronously on MainActor before async write runs")
    func saveCapturesSnapshotSynchronouslyBeforeMutation() async throws {
        let doc = CountingReferenceDoc()
        doc.text = "before save"
        let store = ReferenceDocumentStore<CountingReferenceDoc>(make: { doc })
        let session = DocumentSession(store: store, isViewer: false)

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tui-doc-sync-save-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("note.txt")

        session.savePanelChose(fileURL)
        // Mutate synchronously on MainActor immediately after starting save,
        // before the async write task has had a turn to run.
        doc.text = "after save"
        session.noteEdit()

        for _ in 0..<200 {
            if session.fileURL == fileURL { break }
            try await Task.sleep(for: .milliseconds(5))
        }

        let written = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(written == "before save", "save must write the synchronous pre-mutation snapshot, got \(written)")
        #expect(session.isEdited, "edits made after starting save must keep session.isEdited true")
    }
}
