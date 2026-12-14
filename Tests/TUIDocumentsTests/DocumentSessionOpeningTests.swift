//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSessionOpeningTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIDocuments
@testable import TUIFilePanels

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// What `openDocument(at:)` hands the document's `init(configuration:)`: a
/// symbolic link's target, never the link, and a folder only to a document
/// that reads one. Handed the link or the folder, `Note`'s init, which reads
/// `regularFileContents` as most do, ended the process on macOS (an
/// Objective-C exception) and threw "corrupt" for a good file elsewhere.
@MainActor
@Suite("Document session: what an open reads")
struct DocumentSessionOpeningTests {

    /// A document that is a folder, as a package document is.
    private struct Binder: FileDocument {
        static var readableContentTypes: [UTType] { [.folder] }

        var names: [String] = []

        init() {}

        init(configuration: ReadConfiguration) throws {
            names = (configuration.file.fileWrappers ?? [:]).keys.sorted()
        }

        func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
            FileWrapper(directoryWithFileWrappers: [:])
        }
    }

    @Test("A symbolic link to a file opens the file, which is then the document's", arguments: [false, true])
    func linkOpensItsTarget(relative: Bool) async throws {
        let folder = try DocumentFolder()
        let target = try folder.write("linked", "target.txt")
        if relative {
            try FileManager.default.createSymbolicLink(atPath: folder.url("link.txt").path, withDestinationPath: "target.txt")
        } else {
            try FileManager.default.createSymbolicLink(at: folder.url("link.txt"), withDestinationURL: target)
        }
        let store = FileDocumentStore<Note>(make: { Note() })
        let session = DocumentSession(store: store, isViewer: false)

        try await session.open(folder.url("link.txt"))

        #expect(store.document?.text == "linked")
        // The target, so that a save replaces it and leaves the link.
        #expect(session.fileURL?.path == target.path)
        #expect(session.name == "target.txt")
    }

    @Test("A folder is refused, before the question, leaving the document")
    func folderIsRefused() async throws {
        let folder = try DocumentFolder()
        try FileManager.default.createDirectory(at: folder.url("notes"), withIntermediateDirectories: false)
        try folder.write("inside", "notes/a.txt")
        try FileManager.default.createSymbolicLink(at: folder.url("linked"), withDestinationURL: folder.url("notes"))
        let store = FileDocumentStore<Note>(make: { Note(text: "kept") })
        let session = DocumentSession(store: store, isViewer: false)
        session.noteEdit()

        for name in ["notes", "linked"] {
            await #expect {
                try await session.open(folder.url(name))
            } throws: { error in
                (error as? CocoaError)?.code == .fileReadCorruptFile
            }
        }
        #expect(!session.isAskingToSave)
        #expect(store.document?.text == "kept")
        #expect(session.fileURL == nil)
    }

    @Test("A document whose type is a folder's opens a folder")
    func folderDocumentOpensAFolder() async throws {
        let folder = try DocumentFolder()
        try FileManager.default.createDirectory(at: folder.url("bundle"), withIntermediateDirectories: false)
        try folder.write("one", "bundle/a.txt")
        let store = FileDocumentStore<Binder>(make: { Binder() })
        let session = DocumentSession(store: store, isViewer: false)

        try await session.open(folder.url("bundle"))

        #expect(store.document?.names == ["a.txt"] as [String]?)
        #expect(session.fileURL?.lastPathComponent == "bundle")
    }

    @Test("A link that leads nowhere, or round a loop, throws, leaving the document")
    func danglingLinkIsRefused() async throws {
        let folder = try DocumentFolder()
        try FileManager.default.createSymbolicLink(
            atPath: folder.url("loop-a").path, withDestinationPath: folder.url("loop-b").path)
        try FileManager.default.createSymbolicLink(
            atPath: folder.url("loop-b").path, withDestinationPath: folder.url("loop-a").path)
        try FileManager.default.createSymbolicLink(
            atPath: folder.url("dangling").path, withDestinationPath: folder.url("missing.txt").path)
        let store = FileDocumentStore<Note>(make: { Note(text: "kept") })
        let session = DocumentSession(store: store, isViewer: false)

        for name in ["loop-a", "dangling"] {
            await #expect(throws: (any Error).self) {
                try await session.open(folder.url(name))
            }
        }
        #expect(store.document?.text == "kept")
        #expect(session.fileURL == nil)
    }
}
