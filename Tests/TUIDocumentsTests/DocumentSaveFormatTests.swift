//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSaveFormatTests.swift
//
//  A save never changes a file's format unasked: a document read as a type the
//  app does not write is written over its file only once the person says so,
//  and an app that writes what it read is never asked.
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

/// The types a ``Stamped`` document reads and writes.
private protocol StampKind {
    static var reads: [UTType] { get }
    static var writes: [UTType] { get }
}

/// Reads anything, and writes plain text: galley's shape.
private enum AnythingToText: StampKind {
    static var reads: [UTType] { [.data] }
    static var writes: [UTType] { [.plainText] }
}

/// Reads anything, and writes it back as what it was.
private enum AnythingAsItWas: StampKind {
    static var reads: [UTType] { [.plainText, .data] }
    static var writes: [UTType] { [.plainText, .data] }
}

/// Reads a property list of either kind, and writes it back as one: bonsai's
/// shape, once it says so.
private enum PropertyListAsItWas: StampKind {
    static var reads: [UTType] { [.propertyList] }
    static var writes: [UTType] { [.json, .xmlPropertyList, .propertyList] }
}

/// Reads a property list of either kind, and writes only XML ones: the app
/// the ruling was given for.
private enum PropertyListToXML: StampKind {
    static var reads: [UTType] { [.propertyList] }
    static var writes: [UTType] { [.xmlPropertyList] }
}

/// A text document that writes the type it was told to write before its
/// text, so the file says what it was saved as.
private struct Stamped<Kind: StampKind>: FileDocument {
    static var readableContentTypes: [UTType] { Kind.reads }
    static var writableContentTypes: [UTType] { Kind.writes }

    var text = "new"

    init(text: String = "new") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        text = String(bytes: configuration.file.regularFileContents ?? Data(), encoding: .utf8) ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data("\(configuration.contentType.identifier)|\(text)".utf8))
    }
}

@MainActor
@Suite("Document session: a save never changes a file's format unasked")
struct DocumentSaveFormatTests {
    private typealias Conf = Stamped<AnythingToText>

    /// A document over `notes.conf`, read as plain data by an app that
    /// writes plain text.
    private func opened(in folder: DocumentFolder) async throws -> (DocumentSession, FileDocumentStore<Conf>) {
        let file = try folder.write("a = b", "notes.conf")
        let store = FileDocumentStore<Conf>(make: { Conf() })
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(file)
        return (session, store)
    }

    /// Edits the document to `text`, saves, and waits for the question or the
    /// write.
    private func save<Kind>(_ text: String, _ session: DocumentSession, _ store: FileDocumentStore<Stamped<Kind>>) async {
        store.replaceDocument(with: Stamped<Kind>(text: text))
        session.noteEdit()
        session.save()
        await settle(
            until: { session.isAskingAboutFormat || session.isSavePanelShown || !session.isEdited }, timeout: .seconds(20))
    }

    /// The file was written in place as the first related type the app
    /// writes, without a word: plain data as text, a binary property list as
    /// an XML one.
    @Test("A file read as a type the app does not write is written only once Replace File is chosen, and asked about once")
    func replaceFileWritesTheOtherFormat() async throws {
        let folder = try DocumentFolder()
        let (session, store) = try await opened(in: folder)

        await save("mine", session, store)
        #expect(session.isAskingAboutFormat)
        #expect(session.formatAsked == FormatQuestion(present: .data, inPlace: .plainText))
        #expect(folder.read("notes.conf") == "a = b")

        session.answerReplaceFile()
        await settle(until: { !session.isEdited }, timeout: .seconds(20))
        #expect(folder.read("notes.conf") == "public.plain-text|mine")
        #expect(session.fileURL?.lastPathComponent == "notes.conf")

        // The document's type is now the one written: the next save asks nothing.
        await save("mine too", session, store)
        #expect(!session.isAskingAboutFormat)
        #expect(folder.read("notes.conf") == "public.plain-text|mine too")
    }

    @Test("Save As… from the question goes by the panel, and leaves the file as it was")
    func saveAsLeavesTheFile() async throws {
        let folder = try DocumentFolder()
        let (session, store) = try await opened(in: folder)

        await save("mine", session, store)
        #expect(session.isAskingAboutFormat)
        session.answerSaveAsInstead()
        #expect(session.isSavePanelShown)
        #expect(folder.read("notes.conf") == "a = b")

        session.isSavePanelShown = false
        session.savePanelChose(folder.url("notes.txt"))
        await settle(until: { !session.isEdited }, timeout: .seconds(20))
        #expect(!session.isAskingAboutFormat, "a file chosen in the panel is asked about")
        #expect(folder.read("notes.conf") == "a = b")
        #expect(folder.read("notes.txt") == "public.plain-text|mine")
        #expect(session.fileURL?.lastPathComponent == "notes.txt")
    }

    @Test("Cancel writes nothing and keeps the document edited, and the next Save asks again")
    func cancelLeavesTheFile() async throws {
        let folder = try DocumentFolder()
        let (session, store) = try await opened(in: folder)

        await save("mine", session, store)
        #expect(session.isAskingAboutFormat)
        session.answerKeepFormat()
        for _ in 0..<200 { await Task.yield() }
        #expect(session.isEdited)
        #expect(!session.isSavePanelShown)
        #expect(folder.read("notes.conf") == "a = b")

        await save("mine", session, store)
        #expect(session.isAskingAboutFormat)
        #expect(folder.read("notes.conf") == "a = b")
    }

    @Test("An app that writes the type it read is never asked, and is told to write that type")
    func writtenTypeIsNeverAsked() async throws {
        let folder = try DocumentFolder()
        let file = try folder.write("a = b", "notes.conf")
        let store = FileDocumentStore<Stamped<AnythingAsItWas>>(make: { Stamped() })
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(file)
        #expect(session.contentType == .data)
        await save("mine", session, store)
        #expect(!session.isAskingAboutFormat)
        #expect(!session.isSavePanelShown)
        #expect(folder.read("notes.conf") == "public.data|mine")

        // A property list, by an app that says it writes one as it was read.
        let plist = try folder.write("<plist/>", "Info.plist")
        let lists = FileDocumentStore<Stamped<PropertyListAsItWas>>(make: { Stamped() })
        let listSession = DocumentSession(store: lists, isViewer: false)
        try await listSession.open(plist)
        await save("mine", listSession, lists)
        #expect(!listSession.isAskingAboutFormat)
        #expect(folder.read("Info.plist") == "\(UTType.propertyList.identifier)|mine")
    }

    // The owner's own example of the ruling (SAVE-LOOSE, 2026-12-22).
    /// An XML property list is a property list, so the app could write one
    /// over the file, which may have been a binary one: that is another
    /// format, and the person's to allow.
    @Test("An app that reads property lists and writes only XML ones is asked before one it read is saved, and writes nothing until then")
    func propertyListIsAskedBeforeXMLIsWritten() async throws {
        let folder = try DocumentFolder()
        let file = try folder.write("bplist00", "Info.plist")
        let store = FileDocumentStore<Stamped<PropertyListToXML>>(make: { Stamped() })
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(file)
        #expect(session.contentType == .propertyList)

        await save("mine", session, store)
        #expect(session.isAskingAboutFormat)
        #expect(session.formatAsked == FormatQuestion(present: .propertyList, inPlace: .xmlPropertyList))
        // Turns in which a save that did not wait for the answer would write.
        for _ in 0..<200 { await Task.yield() }
        #expect(folder.read("Info.plist") == "bplist00")
        #expect(session.isEdited)
        #expect(!session.isSavePanelShown)

        session.answerReplaceFile()
        await settle(until: { !session.isEdited }, timeout: .seconds(20))
        #expect(folder.read("Info.plist") == "\(UTType.xmlPropertyList.identifier)|mine")
        #expect(session.fileURL?.lastPathComponent == "Info.plist")
    }

    /// What quitting, New and Open do: wait on the save the question about
    /// unsaved changes was answered with.
    @Test("Work that waits on a save waits on the format question: Cancel abandons it, Replace File lets it go on")
    func workWaitingOnTheQuestion() async throws {
        let folder = try DocumentFolder()
        let (session, store) = try await opened(in: folder)
        store.replaceDocument(with: Conf(text: "mine"))
        session.noteEdit()

        var outcome = "waiting"
        /// Quits, say, and answers Save to the question about unsaved changes.
        func quitAndSave() async {
            outcome = "waiting"
            session.pastChanges(.init(run: { outcome = "ran" }, abandoned: { outcome = "abandoned" }))
            session.isAskingToSave = false
            session.answerSave()
            await settle(until: { session.isAskingAboutFormat || !session.isEdited }, timeout: .seconds(20))
        }

        await quitAndSave()
        #expect(session.isAskingAboutFormat)
        #expect(outcome == "waiting")
        session.answerKeepFormat()
        #expect(outcome == "abandoned")
        #expect(folder.read("notes.conf") == "a = b")

        // The alert gone with no answer is a Cancel too.
        await quitAndSave()
        session.isAskingAboutFormat = false
        session.save()
        #expect(outcome == "abandoned")
        session.answerKeepFormat()

        // Save As…: it waits on the panel, and a panel cancelled abandons it.
        await quitAndSave()
        session.answerSaveAsInstead()
        #expect(outcome == "waiting")
        session.isSavePanelShown = false
        session.savePanelCancelled()
        #expect(outcome == "abandoned")

        await quitAndSave()
        session.answerReplaceFile()
        await settle(until: { outcome == "ran" }, timeout: .seconds(20))
        #expect(outcome == "ran")
        #expect(folder.read("notes.conf") == "public.plain-text|mine")
    }

    @Test("The question names the formats by their descriptions")
    func formatNames() {
        #expect(DocumentSession.formatName(of: .propertyList) == UTType.propertyList.localizedDescription)
        #expect(DocumentSession.formatName(of: .json) == UTType.json.localizedDescription)
        // A type nothing describes is named by its extension.
        let conf = UTType(filenameExtension: "conf") ?? .data
        #expect(DocumentSession.formatName(of: conf) == "CONF")
    }
}
