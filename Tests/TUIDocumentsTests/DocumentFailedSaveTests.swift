//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentFailedSaveTests.swift
//
//  A save that fails offers Save As…: the changes are in no file, and what
//  waited on the save (quitting, New, Open) waits on the answer instead of
//  being given up with the failure.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIDocuments
@testable import TUIFilePanels
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
import TUIView

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

// MARK: - In an app

/// In the scenes' suite, which is serialized: the apps' views reach what a
/// test sets through ``DocumentProbe``.
extension DocumentSceneTests {
    /// Quits, answers Save to the question about unsaved changes, and waits
    /// for the alert that says the save failed.
    private func quitSaveAndFail(_ app: TestApp) async {
        app.command("q")
        await app.see("Do you want to save")
        app.press(.enter)
        await app.see("could not be saved")
    }

    /// Clears the save panel's name field, types `name` and chooses it.
    private func choose(_ name: String, inThePanelOf app: TestApp) {
        app.press(.character("a"), modifiers: .control)
        app.press(.character("k"), modifiers: .control)
        app.type(name)
        app.press(.enter)
    }

    /// The alert had only OK, and the quit was given up with the failure: the
    /// person was left with an edited document and no way on offered.
    ///
    /// Skipped where permissions don't bind, as for root, which CI's Linux
    /// containers are.
    @Test("Quitting, then Save, of a file made read-only since it was opened offers Save As…, and quits once the panel's file is written")
    func failedSaveOfLockedFileOffersSaveAs() async throws {
        let folder = try DocumentFolder()
        let inner = folder.url("inner")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: false)
        let url = inner.appendingPathComponent("a.txt")
        try Data("hello".utf8).write(to: url)
        let app = await launched(opening: url)
        app.tap("change")
        await app.seeEdited()

        // The file, and its folder with it: a save replaces the file, which
        // the folder alone could still allow.
        let files = FileManager.default
        try files.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: inner.path)
        defer {
            try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: inner.path)
            try? files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        }
        guard !files.isWritableFile(atPath: inner.path) else { return }

        await quitSaveAndFail(app)
        #expect(!app.hasRequestedQuit)
        try #require(app.text.contains("Save As…"), "the failed save offers no Save As…:\n\(app.text)")
        #expect(app.text.contains("Cancel"), "\(app.text)")

        // Cancel, which Escape is: the app stays, with the document edited.
        app.press(.escape)
        try await app.wait(until: { !app.text.contains("could not be saved") })
        #expect(!app.hasRequestedQuit)
        #expect(app.saysEdited)
        #expect(!app.text.contains("Save As:"), "no panel")

        // It opens on Save As…: Return brings the panel, and the quit waits on it.
        await quitSaveAndFail(app)
        app.press(.enter)
        await app.see("Save As:")
        #expect(!app.hasRequestedQuit)
        // The panel opens on the file's folder, made writable again here so
        // that the test need not walk the panel to another.
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: inner.path)
        choose("copy.txt", inThePanelOf: app)
        try await app.wait(until: { app.hasRequestedQuit })
        #expect(folder.read("inner/copy.txt") == "hello!")
        #expect(folder.read("inner/a.txt") == "hello", "the file that could not be written, as it was")
    }

    @Test("A document whose write throws is offered Save As…, again when the panel's file fails too, and a cancelled panel stays")
    func failedWriteOffersSaveAsAgain() async throws {
        let folder = try DocumentFolder()
        let file = try folder.write("hello", "a.txt")
        let app = TestApp(BrittleNotesApp(), width: 90, height: 28)
        app.advance(by: .zero)
        await app.see("text=new")
        DocumentProbe.shared.url = file
        app.tap("load")
        await app.see("file=a.txt")
        app.tap("change")
        await app.seeEdited()

        await quitSaveAndFail(app)
        #expect(!app.hasRequestedQuit)
        try #require(app.text.contains("Save As…"), "the failed save offers no Save As…:\n\(app.text)")

        // A file the panel chose fails as the first did: Save As… again.
        app.press(.enter)
        await app.see("Save As:")
        choose("copy.txt", inThePanelOf: app)
        try await app.wait(until: { app.text.contains("could not be saved") && !app.text.contains("Save As:") })
        #expect(app.text.contains("copy.txt"), "the alert names the file the panel chose:\n\(app.text)")
        #expect(app.text.contains("Save As…"), "\(app.text)")
        #expect(!app.hasRequestedQuit)
        #expect(folder.read("copy.txt") == nil)

        // The panel cancelled gives up the quit, and nothing was written.
        app.press(.enter)
        await app.see("Save As:")
        app.press(.escape)
        try await app.wait(until: { !app.text.contains("Save As:") })
        #expect(!app.hasRequestedQuit)
        #expect(app.saysEdited)
        #expect(folder.read("a.txt") == "hello")

        // Mended, the document is saved over its own file, and the app quits.
        app.tap("mend")
        await app.see("text=hello.")
        app.command("q")
        await app.see("Do you want to save")
        app.press(.enter)
        try await app.wait(until: { app.hasRequestedQuit })
        #expect(folder.read("a.txt") == "hello.")
    }
}

// MARK: - In the line of saves

@MainActor
@Suite("Document session: a save that fails keeps what waited on it")
struct DocumentFailedSaveTests {

    /// A document whose saves to the files a test names fail.
    private final class Store: DocumentStore {
        var readableContentTypes: [UTType] { [.plainText] }
        var writableContentTypes: [UTType] { [.plainText] }
        var hasDocument: Bool { true }
        var canMakeNew: Bool { true }
        func makeNew() {}
        func read(from url: URL, as type: UTType) async throws -> @MainActor () -> Void { {} }
        func watchForEdits(contentType: UTType, _ edited: @escaping @MainActor @Sendable () -> Void) {}
        func configuration(in session: DocumentSession) -> Any? { nil }

        struct Unwritable: Error {}

        /// The files that cannot be written.
        var unwritable: Set<URL> = []
        /// How many saves have answered.
        var answered = 0

        func save(to url: URL, as type: UTType, existing: URL?) async -> Result<URL, any Error> {
            // Then straight back into the session's own task, with no
            // suspension between: what a test sees here, it has done too.
            answered += 1
            return unwritable.contains(url) ? .failure(Unwritable()) : .success(url)
        }
    }

    /// What became of work that waited on a save.
    private final class Outcome {
        var said = "waiting"
        var work: DocumentSession.PendingWork {
            .init(run: { self.said = "ran" }, abandoned: { self.said = "abandoned" })
        }
    }

    /// An edited document over `a.txt`, which cannot be written.
    private func unwritable(in folder: DocumentFolder) async throws -> (DocumentSession, Store) {
        let file = try folder.write("a", "a.txt")
        let store = Store()
        store.unwritable = [file]
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(file)
        session.noteEdit()
        return (session, store)
    }

    /// Saves, with `outcome` waiting on it, and waits for the save to fail.
    private func saveAndFail(_ session: DocumentSession, _ store: Store, then outcome: Outcome) async {
        let before = store.answered
        session.save(then: outcome.work)
        await settle(until: { store.answered > before && !session.isWriting }, timeout: .seconds(20))
    }

    /// The failure abandoned it at once, so a quit that waited on the save
    /// was given up before the person had read why.
    @Test("What waits on a save that fails is not given up while the alert is up")
    func workWaitsOnTheAlert() async throws {
        let folder = try DocumentFolder()
        let (session, store) = try await unwritable(in: folder)
        let quit = Outcome()

        await saveAndFail(session, store, then: quit)
        #expect(session.failure?.title.contains("a.txt") == true)
        #expect(quit.said == "waiting")
        #expect(session.isEdited)
        #expect(!session.isSavePanelShown, "the panel comes only when Save As… is chosen")
    }

    @Test("A second save that fails takes the alert: what waited on the first is abandoned, and the second's waits")
    func secondFailureTakesTheAlert() async throws {
        let folder = try DocumentFolder()
        let (session, store) = try await unwritable(in: folder)
        let first = Outcome()
        let second = Outcome()

        await saveAndFail(session, store, then: first)
        await saveAndFail(session, store, then: second)
        #expect(first.said == "abandoned")
        #expect(second.said == "waiting")
    }

    /// The alert then says what failed, and no longer waits on anything: its
    /// Save As… would save the new document.
    @Test("A document that replaces the one whose save failed abandons what waited on that save")
    func replacementAbandonsTheWaitingWork() async throws {
        let folder = try DocumentFolder()
        let (session, store) = try await unwritable(in: folder)
        let quit = Outcome()

        await saveAndFail(session, store, then: quit)
        #expect(quit.said == "waiting")
        session.new()
        #expect(session.isAskingToSave)
        session.answerDontSave()
        #expect(session.fileURL == nil)
        #expect(quit.said == "abandoned")
        #expect(session.failure?.title.contains("a.txt") == true, "the failure is still told")
    }
}
