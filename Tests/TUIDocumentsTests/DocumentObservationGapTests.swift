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

@Observable
private final class ObservedRefDoc: ReferenceFileDocument, ObservableObject, @unchecked Sendable {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String

    init(text: String = "") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        self.text = configuration.file.regularFileContents.flatMap { String(bytes: $0, encoding: .utf8) } ?? ""
    }

    func snapshot(contentType: UTType) throws -> String {
        text
    }

    func fileWrapper(snapshot: String, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(snapshot.utf8))
    }
}

@MainActor
@Suite("ReferenceDocumentStore edit observation stays armed and notifies synchronously on MainActor")
struct DocumentObservationGapTests {

    @Test("Observable ReferenceFileDocument marks edited synchronously and tracks subsequent edits")
    func tracksMultipleMainActorEditsSynchronously() async {
        let doc = ObservedRefDoc(text: "initial")
        let store = ReferenceDocumentStore<ObservedRefDoc>(make: { doc })
        let session = DocumentSession(store: store, isViewer: false)

        #expect(!session.isEdited)
        doc.text = "first"
        #expect(session.isEdited, "first MainActor mutation should mark session edited synchronously")

        // Allow observation re-arming on the MainActor, then verify a second mutation
        // still increments editCount (needed by DocumentSession.open(_:) during async read).
        await Task.yield()
        let countAfterFirst = session.editCount
        doc.text = "second"
        #expect(session.editCount > countAfterFirst, "second Observable mutation was missed because observation was one-shot")
    }
}
