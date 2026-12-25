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
import TUITestSupport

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

@MainActor
@Suite("In-place document format conversion")
struct DocumentFormatConversionTests {
    @Test("Changing contentType asks before replacing on Save and proposes the new extension on Save As")
    func formatChangePromptsOnSaveAndRenamesSaveAs() async throws {
        let dir = TestFiles.folder.appendingPathComponent("tui-format-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: url)

        let store = FileDocumentStore(make: { ConvertibleDoc() })
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(url)

        #expect(session.contentType == .plainText)
        #expect(session.diskContentType == .plainText)
        #expect(session.nameToSaveAs == "notes.txt")
        #expect(!session.isEdited)

        // Convert the open document to JSON via FileDocumentConfiguration.contentType.
        let config = try #require(store.configuration(in: session) as? FileDocumentConfiguration<ConvertibleDoc>)
        config.contentType = .json

        #expect(session.contentType == .json)
        #expect(session.isEdited)
        #expect(session.nameToSaveAs == "notes.json", "Save As… should propose .json extension")

        // Save asks before overwriting the .txt file with JSON.
        session.save()
        #expect(session.isAskingAboutFormat)
        #expect(session.formatAsked?.present == .plainText)
        #expect(session.formatAsked?.inPlace == .json)

        // Choosing Replace File writes JSON over the file and updates diskContentType.
        session.answerReplaceFile()
        for _ in 0..<50 where session.isWriting {
            try await Task.sleep(for: .milliseconds(10))
        }
        let saved = try String(contentsOf: url, encoding: .utf8)
        #expect(saved == "{\"text\":\"hello\"}")
        #expect(session.diskContentType == .json)
        #expect(!session.isEdited)
    }
}
