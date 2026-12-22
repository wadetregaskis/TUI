//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSessionSaveTargetTests.swift
//
//  Where a Save goes and what it leaves of the file that was there: never
//  another format into a file without asking, never over what another
//  program wrote since the document was read without asking, and never with
//  the file's permissions reset.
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

    /// A document of the types a test gives it, whose saves answer at once
    /// and say where they went and as what.
    private final class Store: DocumentStore {
        let readableContentTypes: [UTType]
        let writableContentTypes: [UTType]

        init(reads: [UTType], writes: [UTType]) {
            readableContentTypes = reads
            writableContentTypes = writes
        }

        var hasDocument: Bool { true }
        var canMakeNew: Bool { true }
        func makeNew() {}
        func read(from url: URL, as type: UTType) async throws -> @MainActor () -> Void { {} }
        func watchForEdits(contentType: UTType, _ edited: @escaping @MainActor @Sendable () -> Void) {}
        func configuration(in session: DocumentSession) -> Any? { nil }

        /// Where the saves wrote, and as what.
        var saved: [URL] = []
        var savedTypes: [UTType] = []

        func save(to url: URL, as type: UTType, existing: URL?) async -> Result<URL, any Error> {
            saved.append(url)
            savedTypes.append(type)
            return .success(url)
        }
    }

    private static let markdown = UTType(filenameExtension: "md") ?? .plainText

    // MARK: - The type saved in place

    /// The type was looked for by the file's name among the types written,
    /// and where the name said none of them the first was taken: JSON, into
    /// `data.csv`.
    @Test("Save of a file of a type the app only reads says so, then goes by the panel, and leaves the file")
    func importOnlyTypeAsksWhere() async throws {
        let folder = try DocumentFolder()
        let csv = try folder.write("a,b", "data.csv")
        let store = Store(reads: [.json, .commaSeparatedText], writes: [.json])
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(csv)
        session.noteEdit()

        session.save()
        await settle(
            until: { session.isAskingAboutFormat || session.isSavePanelShown || !store.saved.isEmpty }, timeout: .seconds(20))
        // Nothing to write over the file as: the question has no Replace File.
        #expect(session.isAskingAboutFormat)
        #expect(session.formatAsked == FormatQuestion(present: .commaSeparatedText, inPlace: nil))
        #expect(!session.isSavePanelShown, "the panel came unexplained")
        session.answerSaveAsInstead()
        #expect(session.isSavePanelShown)
        #expect(store.saved.isEmpty, "written over as \(store.savedTypes)")
    }

    /// Saves, and waits for the question, the panel or a write.
    private func saveAndWait(_ session: DocumentSession, _ store: Store) async {
        session.noteEdit()
        session.save()
        await settle(
            until: { session.isAskingAboutFormat || session.isSavePanelShown || !store.saved.isEmpty }, timeout: .seconds(20))
    }

    @Test("Save of a file read as a looser type than the app writes asks before it writes the first type of that kind")
    func looserTypeAsksFirst() async throws {
        let folder = try DocumentFolder()
        let notes = try folder.write("a = b", "notes.conf")
        let store = Store(reads: [.data], writes: [.plainText])
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(notes)
        await saveAndWait(session, store)
        #expect(session.formatAsked == FormatQuestion(present: .data, inPlace: .plainText))
        #expect(store.saved.isEmpty, "written unasked as \(store.savedTypes)")
        session.answerReplaceFile()
        await settle(until: { !store.saved.isEmpty }, timeout: .seconds(20))
        #expect(store.saved == [notes] as [URL])
        #expect(store.savedTypes == [.plainText])

        // A property list, which would be written as the kind of property
        // list the app writes and not as its first type of all.
        let plist = try folder.write("<plist/>", "Info.plist")
        let lists = Store(reads: [.propertyList], writes: [.json, .xmlPropertyList])
        let listSession = DocumentSession(store: lists, isViewer: false)
        try await listSession.open(plist)
        await saveAndWait(listSession, lists)
        #expect(listSession.formatAsked == FormatQuestion(present: .propertyList, inPlace: .xmlPropertyList))
        #expect(lists.saved.isEmpty, "written unasked as \(lists.savedTypes)")
        listSession.answerReplaceFile()
        await settle(until: { !lists.saved.isEmpty }, timeout: .seconds(20))
        #expect(lists.saved == [plist] as [URL])
        #expect(lists.savedTypes == [.xmlPropertyList])
    }

    /// A file whose name says a type the app writes is of that format,
    /// whatever looser type it was read as: nothing to ask.
    @Test("A file whose name says a type the app writes is saved in place as that, unasked")
    func namedTypeIsTheFilesOwn() async throws {
        let folder = try DocumentFolder()
        let notes = try folder.write("hello", "notes.txt")
        let store = Store(reads: [.data], writes: [.plainText])
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(notes)
        await saveAndWait(session, store)
        #expect(!session.isAskingAboutFormat)
        #expect(store.savedTypes == [.plainText])
    }

    // MARK: - A new document's type

    @Test("A new document of a type other than the first is offered a name of that type, and saves as it")
    func newDocumentKeepsItsType() async throws {
        let folder = try DocumentFolder()
        let store = Store(reads: [.plainText], writes: [.plainText, Self.markdown])
        let session = DocumentSession(store: store, isViewer: false)
        // The first type's needs no extension: the panel gives a bare name it.
        #expect(session.nameToSaveAs == session.name)

        session.new(contentType: Self.markdown)
        #expect(session.nameToSaveAs == session.name + ".md")
        session.noteEdit()
        session.save()
        #expect(session.isSavePanelShown)
        session.savePanelChose(folder.url(session.nameToSaveAs))
        await settle(until: { !store.saved.isEmpty }, timeout: .seconds(20))
        #expect(store.savedTypes == [Self.markdown])
    }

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

    // MARK: - The file's permissions

    // Windows keeps no such permissions: what Foundation answers there is made
    // from the file's read-only flag.
    #if !os(Windows)
        /// The mode of the file at `url`.
        private func mode(of url: URL) throws -> Int? {
            (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
        }

        /// A document's wrapper is made from bytes and states no permissions,
        /// and the file written in the old one's place took the default: a
        /// script was no longer executable, and a private file was readable
        /// by everyone.
        @Test("A save over a file keeps the file's permissions", arguments: [0o600, 0o755, 0o640])
        func saveKeepsPermissions(mode: Int) async throws {
            let folder = try DocumentFolder()
            let file = try folder.write("old", "deploy.sh")
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)

            let result = await FileDocumentWrite.write(Note(text: "new"), as: .plainText, to: file, existing: file)
            #expect(throws: Never.self) { try result.get() }
            #expect(folder.read("deploy.sh") == "new")
            #expect(try self.mode(of: file) == mode)

            // A reference document's, and a file chosen in the panel to be replaced.
            let sketch = Sketch()
            let again = await FileDocumentWrite.write(snapshot: "newer", of: sketch, as: .plainText, to: file, existing: nil)
            #expect(throws: Never.self) { try again.get() }
            #expect(folder.read("deploy.sh") == "newer")
            #expect(try self.mode(of: file) == mode)
        }

        /// A document that states its file's permissions.
        private struct Stated: FileDocument {
            static var readableContentTypes: [UTType] { [.plainText] }
            init() {}
            init(configuration: ReadConfiguration) throws {}
            func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
                let wrapper = FileWrapper(regularFileWithContents: Data("stated".utf8))
                var attributes = wrapper.fileAttributes
                attributes[FileAttributeKey.posixPermissions.rawValue] = NSNumber(value: 0o640)
                wrapper.fileAttributes = attributes
                return wrapper
            }
        }

        @Test("A wrapper that states its permissions has them, whatever the file had, and a new file the default")
        func statedPermissionsWin() async throws {
            let folder = try DocumentFolder()
            let file = try folder.write("old", "a.txt")
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            let result = await FileDocumentWrite.write(Stated(), as: .plainText, to: file, existing: file)
            #expect(throws: Never.self) { try result.get() }
            #expect(try mode(of: file) == 0o640)

            let fresh = folder.url("fresh.txt")
            let made = await FileDocumentWrite.write(Note(text: "new"), as: .plainText, to: fresh)
            #expect(throws: Never.self) { try made.get() }
            // Whatever the umask leaves: readable and writable by its owner.
            #expect(try #require(try mode(of: fresh)) & 0o600 == 0o600)
        }
    #endif
}
