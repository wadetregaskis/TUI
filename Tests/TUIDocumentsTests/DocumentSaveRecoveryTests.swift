//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSaveRecoveryTests.swift
//
//  A save whose error says how to recover (Foundation's `RecoverableError`)
//  is offered the error's own options in place of Save As…, and is tried
//  again, once, where the error says it has recovered.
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

/// What ``ChoosyNote``'s error reaches: the live document, by a closure its
/// page keeps here, since the error is thrown from a copy of the value.
final class RecoveryProbe: @unchecked Sendable {
    static let shared = RecoveryProbe()

    /// Takes what cannot be written out of the document shown.
    var mend: (@MainActor () -> Void)?
    /// The options chosen, in order.
    var chosen: [Int] = []

    func reset() {
        mend = nil
        chosen = []
    }
}

/// Why a ``ChoosyNote`` was not written, and three ways on: one that puts the
/// document right, one that says it has and has not, and one that says it
/// has not.
struct ChoosyRefusal: RecoverableError, LocalizedError {
    var errorDescription: String? { "A note has no place for a “!”." }
    var recoverySuggestion: String? { "Take it out, or leave the note as it is." }
    var recoveryOptions: [String] { ["Remove and Save", "Save Anyway", "Give Up"] }

    func attemptRecovery(optionIndex recoveryOptionIndex: Int) -> Bool {
        RecoveryProbe.shared.chosen.append(recoveryOptionIndex)
        switch recoveryOptionIndex {
        case 0:
            // On the main actor, as the session asks there.
            MainActor.assumeIsolated { RecoveryProbe.shared.mend?() }
            return true
        case 1: return true
        default: return false
        }
    }
}

/// A plain-text document that cannot hold a "!", and says how to go on.
struct ChoosyNote: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }

    var text = "new"

    init() {}

    init(configuration: ReadConfiguration) throws {
        text = String(bytes: configuration.file.regularFileContents ?? Data(), encoding: .utf8) ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        guard !text.contains("!") else { throw ChoosyRefusal() }
        return FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct ChoosyNotesApp: App {
    init() {}
    var body: some Scene {
        DocumentGroup(newDocument: ChoosyNote()) { file in
            ChoosyNotePage(file: file)
        }
    }
}

struct ChoosyNotePage: View {
    let file: FileDocumentConfiguration<ChoosyNote>

    @Environment(\.openDocument) private var openDocument

    var body: some View {
        let file = file
        RecoveryProbe.shared.mend = {
            file.document.text = file.document.text.replacingOccurrences(of: "!", with: ".")
        }
        return VStack {
            Text(verbatim: "text=\(file.document.text)")
            Text(verbatim: "file=\(file.fileURL?.lastPathComponent ?? "none")")
            Button("change") { file.document.text += "!" }
            Button("load") {
                Task {
                    if let url = DocumentProbe.shared.url { try? await openDocument(at: url) }
                }
            }
        }
    }
}

extension DocumentSceneTests {
    /// The app with `a.txt` ("hello") open and a "!" added to it.
    private func choosy(in folder: DocumentFolder) async throws -> TestApp {
        RecoveryProbe.shared.reset()
        let file = try folder.write("hello", "a.txt")
        let app = TestApp(ChoosyNotesApp(), width: 90, height: 28)
        app.advance(by: .zero)
        await app.see("text=new")
        DocumentProbe.shared.url = file
        app.tap("load")
        await app.see("file=a.txt")
        app.tap("change")
        await app.seeEdited()
        return app
    }

    @Test("A save whose error says how to recover offers its options and Cancel, not Save As…; Return takes the first, which saves")
    func recoverableSaveOffersItsOptions() async throws {
        let folder = try DocumentFolder()
        let app = try await choosy(in: folder)

        app.command("s")
        await app.see("no place for")
        #expect(app.text.contains("could not be saved"), "\(app.text)")
        #expect(app.text.contains("Take it out, or leave the note as it is."), "the error's own suggestion:\n\(app.text)")
        for option in ["Remove and Save", "Save Anyway", "Give Up", "Cancel"] {
            #expect(app.text.contains(option), "no \(option):\n\(app.text)")
        }
        #expect(!app.text.contains("Save As…"), "\(app.text)")
        #expect(!app.text.contains("as another file"), "TUI's own suggestion is Save As…'s:\n\(app.text)")

        // Cancel, which Escape is: nothing asked of the error, nothing written.
        app.press(.escape)
        try await app.wait(until: { !app.text.contains("could not be saved") })
        #expect(RecoveryProbe.shared.chosen.isEmpty)
        #expect(app.saysEdited)
        #expect(folder.read("a.txt") == "hello")

        // It opens on the first option: Return recovers, and the save is tried again.
        app.command("s")
        await app.see("no place for")
        app.press(.enter)
        try await app.wait(until: { !app.saysEdited })
        #expect(RecoveryProbe.shared.chosen == [0])
        #expect(folder.read("a.txt") == "hello.")
        #expect(!app.text.contains("could not be saved"), "\(app.text)")
    }

    @Test("By the keyboard: after an option that recovers nothing, or one that gives up, the alert offers Save As… and no option; a quit waits")
    func recoveryThatFailsDoesNotLoop() async throws {
        let folder = try DocumentFolder()
        let app = try await choosy(in: folder)

        // Quit, Save: the quit waits on the alert.
        app.command("q")
        await app.see("Do you want to save")
        app.press(.enter)
        await app.see("no place for")
        #expect(!app.hasRequestedQuit)

        // Save Anyway says it recovered, and did not: the save fails again.
        app.press(.tab)
        app.press(.enter)
        try await app.wait(until: { RecoveryProbe.shared.chosen == [1] && app.text.contains("Save As…") })
        #expect(app.text.contains("no place for"), "the second failure's own words:\n\(app.text)")
        #expect(!app.text.contains("Give Up"), "the second failure offers no recovery:\n\(app.text)")
        #expect(!app.hasRequestedQuit)
        #expect(folder.read("a.txt") == "hello")
        app.press(.escape)
        try await app.wait(until: { !app.text.contains("could not be saved") })
        #expect(!app.hasRequestedQuit, "Cancel gives the quit up")
        #expect(app.saysEdited)

        // Give Up says it did not recover: no second try, and the same end.
        app.command("s")
        await app.see("Give Up")
        app.press(.tab)
        app.press(.tab)
        app.press(.enter)
        try await app.wait(until: { RecoveryProbe.shared.chosen == [1, 2] && app.text.contains("Save As…") })
        #expect(!app.text.contains("Give Up"), "\(app.text)")
        #expect(folder.read("a.txt") == "hello")
        app.press(.escape)
        try await app.wait(until: { !app.text.contains("could not be saved") })
        #expect(app.saysEdited)

        // The person's next save is a first try again, and the quit goes on.
        app.command("q")
        await app.see("Do you want to save")
        app.press(.enter)
        await app.see("Remove and Save")
        app.press(.enter)
        try await app.wait(until: { app.hasRequestedQuit })
        #expect(RecoveryProbe.shared.chosen == [1, 2, 0])
        #expect(folder.read("a.txt") == "hello.")
    }
}

// MARK: - In the line of saves

@MainActor
@Suite("Document session: a save whose error says how to recover")
struct DocumentSaveRecoveryTests {

    /// What a test's error does when asked, and what it was asked.
    private final class Recovery: @unchecked Sendable {
        var options = ["Convert", "Remove"]
        /// The options asked for, in order.
        var chosen: [Int] = []
        /// What the error answers, and does first.
        var recover: @MainActor () -> Bool = { true }
        /// Where set, the handler form keeps its handler here and answers
        /// nothing, for the test to answer when and where it likes.
        var holdsAnswer = false
        var handler: (@Sendable (Bool) -> Void)?
    }

    /// A save's error with its own ways on.
    private struct Refusal: RecoverableError, LocalizedError {
        let recovery: Recovery
        var said = "The encoding cannot hold “→”."
        var errorDescription: String? { said }
        var recoverySuggestion: String? { "Convert the file, or remove the character." }
        var recoveryOptions: [String] { recovery.options }

        func attemptRecovery(optionIndex recoveryOptionIndex: Int) -> Bool {
            recovery.chosen.append(recoveryOptionIndex)
            return MainActor.assumeIsolated { recovery.recover() }
        }

        func attemptRecovery(optionIndex recoveryOptionIndex: Int, resultHandler handler: @escaping (Bool) -> Void) {
            guard recovery.holdsAnswer else {
                handler(attemptRecovery(optionIndex: recoveryOptionIndex))
                return
            }
            recovery.chosen.append(recoveryOptionIndex)
            nonisolated(unsafe) let handler = handler
            recovery.handler = { unsafe handler($0) }
        }
    }

    /// A document whose saves throw what a test says, while it says so.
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

        /// What a save throws; `nil` once the document can be written.
        var refusal: (any Error)?
        /// How many saves have answered, and how many of those wrote.
        var answered = 0
        var written = 0

        func save(to url: URL, as type: UTType, existing: URL?) async -> Result<URL, any Error> {
            answered += 1
            if let refusal { return .failure(refusal) }
            written += 1
            return .success(url)
        }
    }

    /// What became of work that waited on a save.
    private final class Outcome {
        var said = "waiting"
        var work: DocumentSession.PendingWork {
            .init(run: { self.said = "ran" }, abandoned: { self.said = "abandoned" })
        }
    }

    private struct Fixture {
        let session: DocumentSession
        let store: Store
        let recovery: Recovery
        let quit = Outcome()
    }

    /// An edited document over `a.txt`, whose save throws a ``Refusal``, with
    /// a quit waiting on a save that has just failed.
    private func refused(in folder: DocumentFolder, options: [String] = ["Convert", "Remove"]) async throws -> Fixture {
        let file = try folder.write("a", "a.txt")
        let store = Store()
        let recovery = Recovery()
        recovery.options = options
        store.refusal = Refusal(recovery: recovery)
        let session = DocumentSession(store: store, isViewer: false)
        try await session.open(file)
        session.noteEdit()
        let fixture = Fixture(session: session, store: store, recovery: recovery)
        session.save(then: fixture.quit.work)
        await settle(until: { store.answered == 1 && !session.isWriting })
        return fixture
    }

    @Test("The alert has the error's description, its suggestion and its options, and no Save As…; what waited goes on waiting")
    func optionsShown() async throws {
        let folder = try DocumentFolder()
        let made = try await refused(in: folder)
        let failure = try #require(made.session.failure)

        #expect(failure.title.contains("a.txt"))
        #expect(failure.message == "The encoding cannot hold “→”.\nConvert the file, or remove the character.")
        #expect(failure.recoveryOptions == ["Convert", "Remove"])
        #expect(!failure.offersSaveAs)
        #expect(made.quit.said == "waiting")
        #expect(made.recovery.chosen.isEmpty, "nothing is asked of the error until an option is chosen")
    }

    @Test("Choosing an option asks the error for it, and a recovery that works is followed by one more save, which what waited then follows")
    func recoveryThenRetrySucceeds() async throws {
        let folder = try DocumentFolder()
        let made = try await refused(in: folder)
        made.recovery.recover = { [store = made.store] in
            store.refusal = nil
            return true
        }

        made.session.answerRecovery(1)
        #expect(made.session.failure == nil, "the alert goes while the error is asked")
        await settle(until: { made.store.written == 1 && !made.session.isWriting })
        #expect(made.recovery.chosen == [1])
        #expect(made.store.answered == 2, "one more save, and no other")
        #expect(made.session.failure == nil)
        #expect(!made.session.isEdited)
        #expect(made.quit.said == "ran")
    }

    @Test("A second try that fails is told with its own error, Save As… and no option, and is not tried a third time")
    func retryFailsOnce() async throws {
        let folder = try DocumentFolder()
        let made = try await refused(in: folder)
        made.recovery.recover = { [store = made.store, recovery = made.recovery] in
            store.refusal = Refusal(recovery: recovery, said: "Still no place for it.")
            return true
        }

        made.session.answerRecovery(0)
        await settle(until: { made.store.answered == 2 && !made.session.isWriting && made.session.failure != nil })
        let failure = try #require(made.session.failure)
        #expect(failure.message.hasPrefix("Still no place for it.\n"), "\(failure.message)")
        #expect(failure.message.contains("another file"), "TUI's suggestion, with Save As…: \(failure.message)")
        #expect(failure.recoveryOptions.isEmpty)
        #expect(failure.offersSaveAs)
        #expect(made.recovery.chosen == [0], "the second error is not asked to recover")
        #expect(made.quit.said == "waiting")
        #expect(made.session.isEdited)

        // The person's next save is a first try: its error is offered again.
        made.session.dismissFailure()
        #expect(made.quit.said == "abandoned")
        made.session.save()
        await settle(until: { made.store.answered == 3 && !made.session.isWriting })
        #expect(made.session.failure?.recoveryOptions == ["Convert", "Remove"])
    }

    @Test("An error that says it did not recover is not saved again: the failure is told with Save As… and no option")
    func recoveryFails() async throws {
        let folder = try DocumentFolder()
        let made = try await refused(in: folder)
        made.recovery.recover = { false }

        made.session.answerRecovery(0)
        await settle(until: { made.session.failure != nil })
        let failure = try #require(made.session.failure)
        #expect(made.store.answered == 1, "no second save")
        #expect(failure.message.hasPrefix("The encoding cannot hold “→”.\n"))
        #expect(failure.recoveryOptions.isEmpty)
        #expect(failure.offersSaveAs)
        #expect(made.quit.said == "waiting")
        #expect(made.session.isEdited)
    }

    @Test("Cancel asks nothing of the error, writes nothing, and leaves the document edited and what waited abandoned")
    func cancelLeavesTheDocument() async throws {
        let folder = try DocumentFolder()
        let made = try await refused(in: folder)

        made.session.dismissFailure()
        await settle(until: { !made.session.isWriting })
        #expect(made.recovery.chosen.isEmpty)
        #expect(made.store.answered == 1)
        #expect(made.store.written == 0)
        #expect(made.session.isEdited)
        #expect(made.session.failure == nil)
        #expect(made.quit.said == "abandoned")
    }

    @Test("An error with no recovery options, recoverable or not, has the alert it always had: Save As… under TUI's own suggestion")
    func noOptionsIsTheOldAlert() async throws {
        let folder = try DocumentFolder()
        let made = try await refused(in: folder, options: [])
        let failure = try #require(made.session.failure)
        #expect(failure.recoveryOptions.isEmpty)
        #expect(failure.offersSaveAs)
        #expect(failure.message.hasPrefix("The encoding cannot hold “→”.\n"))
        #expect(failure.message.contains("another file"), "\(failure.message)")
        #expect(!failure.message.contains("Convert the file"), "the error's suggestion goes with its options")

        made.session.dismissFailure()
        made.store.refusal = Store.Unwritable()
        made.session.save()
        await settle(until: { made.store.answered == 2 && !made.session.isWriting })
        let plain = try #require(made.session.failure)
        #expect(plain.recoveryOptions.isEmpty)
        #expect(plain.offersSaveAs)
        #expect(plain.message.contains("another file"))
    }

    @Test("An error may answer later, and from another thread; a second answer is not a second save")
    func answerComesLater() async throws {
        let folder = try DocumentFolder()
        let made = try await refused(in: folder)
        made.recovery.holdsAnswer = true

        made.session.answerRecovery(0)
        let handler = try #require(made.recovery.handler)
        await yieldToSpawnedWork()
        #expect(made.store.answered == 1, "nothing is saved until the error answers")
        #expect(made.session.failure == nil)
        #expect(made.quit.said == "waiting")

        made.store.refusal = nil
        await Task.detached {
            handler(true)
            handler(true)
        }.value
        await settle(until: { made.quit.said == "ran" })
        #expect(made.store.answered == 2)
        #expect(made.store.written == 1)
    }

    @Test("A document that replaces the one whose save failed takes the options off the alert, and gives up a recovery not yet answered")
    func replacementDropsTheRecovery() async throws {
        let folder = try DocumentFolder()
        let made = try await refused(in: folder)

        made.session.new()
        made.session.answerDontSave()
        #expect(made.session.failure?.title.contains("a.txt") == true, "the failure is still told")
        #expect(made.session.failure?.recoveryOptions.isEmpty == true)
        #expect(made.quit.said == "abandoned")

        // And one asked for, whose answer comes after the document went.
        let other = try await refused(in: DocumentFolder())
        other.recovery.holdsAnswer = true
        other.session.answerRecovery(0)
        let handler = try #require(other.recovery.handler)
        other.session.new()
        other.session.answerDontSave()
        #expect(other.quit.said == "abandoned")
        other.store.refusal = nil
        handler(true)
        await yieldToSpawnedWork()
        #expect(other.store.answered == 1, "the replaced document is not saved")
    }
}
