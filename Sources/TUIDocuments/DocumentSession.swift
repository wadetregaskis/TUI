//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSession.swift
//
//  One document open in a `DocumentGroup`'s window: where its file is, whether
//  it has unsaved changes, and what New, Open, Save and quitting do about them.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import TUIFilePanels
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// The state of a ``DocumentGroup``'s window, and every way it changes.
///
/// A reference, kept by the window across frames, and published to the menu bar
/// as a focused value: the commands are drawn outside the window's content.
@MainActor
@Observable
final class DocumentSession {
    /// What holds the document.
    @ObservationIgnored let store: any DocumentStore

    /// Whether the document can be changed and saved here at all.
    @ObservationIgnored let isViewer: Bool

    /// The document's file; `nil` for one never saved.
    private(set) var fileURL: URL?

    /// The type it was read as or last saved as, or a new one's, or the
    /// writable format the app converted the open document to in place.
    private(set) var contentType: UTType

    /// The format currently stored in ``fileURL`` on disk (`nil` for an
    /// untitled document). Differs from ``contentType`` when the app converts
    /// the document's format in place, so Save asks before replacing the file
    /// and Save As… proposes the new format's extension.
    private(set) var diskContentType: UTType?

    /// The folder of the last file opened or saved, which a new document's save
    /// panel opens on too.
    private(set) var lastFolder: URL?

    /// Whether it has changes not in its file.
    private(set) var isEdited = false

    /// Whether its file can be written; so `true` with no file.
    private(set) var isFileWritable = true

    /// Counts the documents the window has shown, so that what the app drew of
    /// one, its `@State` above all, is not kept for the next.
    var documentNumber = 0

    /// Whether the open panel is up.
    var isOpenPanelShown = false

    /// Whether the save panel is up.
    var isSavePanelShown = false

    /// Whether the question about unsaved changes is up.
    var isAskingToSave = false

    /// Whether the question about a file another program has changed since
    /// the document was read or written is up.
    var isAskingAboutChangedFile = false

    /// Whether the question about a save that cannot keep the file's format
    /// is up.
    var isAskingAboutFormat = false

    /// What that question is about, kept after its answer for the alert to
    /// go with its words.
    var formatAsked: FormatQuestion?

    /// Whether the question about a file already at the name a converted
    /// document is to be saved under is up.
    var isAskingAboutExistingFile = false

    /// Whether the question about the file a converted document left behind
    /// is up.
    var isAskingAboutOldFile = false

    /// What that question is about, kept after its answer for the alert to
    /// go with its words.
    var oldFileAsked: OldFileQuestion?

    /// What went wrong, while an alert says so. A failed save of the document
    /// shown offers Save As… there (``DocumentFailure/offersSaveAs``), or its
    /// error's own ways on (``DocumentFailure/recoveryOptions``).
    var failure: DocumentFailure?

    /// What waits on the answer to the question about unsaved changes.
    @ObservationIgnored private var waitingOnAnswer: PendingWork?

    /// What waits on the save panel, and then on its save.
    @ObservationIgnored var waitingOnSavePanel: PendingWork?

    /// The saves asked for whose turn has not come, in order: one is written
    /// at a time (``startNextSave()``).
    @ObservationIgnored var savesWaiting: [SaveRequest] = []

    /// Whether a save is being written.
    @ObservationIgnored var isWriting = false

    /// The save that waits on the question about a changed file.
    @ObservationIgnored var waitingOnChangedFile: SaveRequest?

    /// The save that waits on the question about the file's format.
    @ObservationIgnored var waitingOnFormat: SaveRequest?

    /// The save that waits on the question about a file already at a
    /// converted document's new name.
    @ObservationIgnored var waitingOnExistingFile: SaveRequest?

    /// What waited on the save of a converted document, while the question
    /// about the file it left behind is up: it goes on once that is answered.
    @ObservationIgnored var waitingOnOldFile: PendingWork?

    /// Moves a file to the Trash: the system's, unless a test hands in its
    /// own, whose files must not land in the Trash of whoever runs the tests.
    @ObservationIgnored var moveToTrash: (URL) throws -> Void = DocumentTrash.move

    /// Whether the person has said that this document's file may be written
    /// in another format than it was read as: asked once a document.
    @ObservationIgnored var permitsFormatChange = false

    /// What waited on a save that failed, while the alert that says so offers
    /// Save As…: it goes on from the panel, or is abandoned with the alert.
    @ObservationIgnored var waitingOnFailedSave: PendingWork?

    /// The failed save whose error's own ways on the alert offers, while it
    /// does (``DocumentFailure/recoveryOptions``).
    @ObservationIgnored var recoverableSave: RecoverableSave?

    /// The failed save whose error has been asked to recover, until it
    /// answers; what waited on the save is in its request.
    @ObservationIgnored var awaitedRecovery: RecoverableSave?

    /// Counts the recoveries asked for, so that an answer given twice, or to
    /// one since given up, is told from the one awaited.
    @ObservationIgnored var recoveryCount = 0

    /// What the document's file was when the document was read from it or
    /// last written to it: what tells that another program has changed it.
    @ObservationIgnored private(set) var fileState: DocumentFileState?

    /// Counts the edits, so a save knows whether any came during it.
    @ObservationIgnored var editCount = 0

    /// Counts the opens that have reached `read`, so a newer open or `New`
    /// supersedes an earlier slow read instead of letting it overwrite the
    /// newer document.
    @ObservationIgnored private var openGeneration = 0

    /// Counts the watches begun, so a change told of late, by a watch since
    /// replaced, is known for one a snapshot since has already seen.
    @ObservationIgnored var watchNumber = 0

    /// The app's undo manager, as the window last read it from
    /// `\.undoManager`: what a replacement of the document empties.
    @ObservationIgnored weak var undoManager: UndoManager?

    /// Something to do once unsaved changes are dealt with, and what to do if
    /// they are not.
    struct PendingWork {
        let run: () -> Void
        var abandoned: () -> Void = {}
    }

    /// A viewer opens with the open panel up, having nothing to show, unless
    /// an initial document URL was supplied for launch.
    init(
        store: any DocumentStore, isViewer: Bool,
        initialDocumentURL: URL? = nil, createIfMissing: Bool = false
    ) {
        self.store = store
        self.isViewer = isViewer
        self.contentType = Self.firstType(of: store)
        if let initialDocumentURL {
            self.isOpenPanelShown = false
            openInitial(initialDocumentURL, createIfMissing: createIfMissing)
        } else {
            self.isOpenPanelShown = !store.hasDocument
            watch()
        }
    }

    private func openInitial(_ rawURL: URL, createIfMissing: Bool) {
        do {
            let url = try FileDocumentRead.fileToRead(at: rawURL, among: store.readableContentTypes)
            let type = FileDocumentRead.contentType(of: url, among: store.readableContentTypes)
            let state = DocumentFileState(of: url)
            try store.readInitial(from: url, as: type)
            show(fileURL: url, contentType: type, state: state)
        } catch where store.canMakeNew && createIfMissing && Self.isMissingFileError(error) {
            let type = FileDocumentRead.contentType(of: rawURL, among: store.readableContentTypes)
            let boundType = store.writableContentTypes.contains(type) ? type : Self.firstType(of: store)
            if !store.hasDocument { store.makeNew() }
            fileURL = rawURL
            lastFolder = rawURL.deletingLastPathComponent()
            contentType = boundType
            diskContentType = nil
            isEdited = false
            isFileWritable = true
            watch()
        } catch {
            watch()
            failure = DocumentFailure(
                title: Self.failureTitle(LocalizationKey.Document.openFailed, rawURL.lastPathComponent),
                message: error.localizedDescription)
        }
    }

    private static func isMissingFileError(_ error: any Error) -> Bool {
        if let cocoa = error as? CocoaError,
            cocoa.code == .fileReadNoSuchFile || cocoa.code == .fileNoSuchFile
        {
            return true
        }
        #if !os(Windows)
            if let posix = error as? POSIXError, posix.code == .ENOENT { return true }
        #endif
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
            nsError.code == NSFileReadNoSuchFileError || nsError.code == NSFileNoSuchFileError
        {
            return true
        }
        return nsError.domain == NSPOSIXErrorDomain && nsError.code == 2
    }

    private static func firstType(of store: any DocumentStore) -> UTType {
        store.writableContentTypes.first ?? store.readableContentTypes.first ?? .data
    }

    // MARK: What the window draws

    /// Whether the document can be changed: not in a viewer, nor for a file
    /// that cannot be written.
    var isEditable: Bool { !isViewer && isFileWritable }

    /// The document's name: its file's, or the word for one with none.
    var name: String {
        fileURL?.lastPathComponent ?? LocalizationService.shared.string(for: LocalizationKey.FilePanel.untitled)
    }

    /// The window's title: nothing with no document, and *name* — Edited
    /// while it has unsaved changes, as a macOS document window's reads.
    var title: String {
        guard store.hasDocument else { return "" }
        guard isEdited else { return name }
        return "\(name) — \(LocalizationService.shared.string(for: LocalizationKey.Document.edited))"
    }

    /// What ``EnvironmentValues/documentConfiguration`` says.
    var configuration: DocumentConfiguration? {
        store.hasDocument ? DocumentConfiguration(isEditable: isEditable, fileURL: fileURL, contentType: contentType) : nil
    }

    /// The name the save panel offers: the file's, or the word for a
    /// document with none, with its type's extension where that is not the
    /// first type the app writes — or when the open document's format has been
    /// changed in place from ``diskContentType``.
    var nameToSaveAs: String {
        let writable = store.writableContentTypes
        if let fileURL {
            let base = fileURL.lastPathComponent
            if let diskContentType, contentType != diskContentType, writable.contains(contentType) {
                return SaveName.renamed(base, as: contentType, among: writable)
            }
            return base
        }
        guard contentType != writable.first, writable.contains(contentType) else { return name }
        return SaveName.renamed(name, as: contentType, among: writable)
    }

    /// Changes the open document's target format in place (for example when
    /// converting a property list to JSON in the window).
    func setContentType(_ newType: UTType) {
        guard isEditable, newType != contentType else { return }
        let writable = store.writableContentTypes
        guard writable.isEmpty || writable.contains(newType) else { return }
        contentType = newType
        permitsFormatChange = false
        noteEdit()
        watch(contentType: newType)
    }

    // MARK: Edits

    /// The document changed.
    func noteEdit() {
        guard !isViewer else { return }
        editCount &+= 1
        if !isEdited { isEdited = true }
    }

    /// Watches the document for changes that do not come through a binding.
    func watch(contentType type: UTType? = nil) {
        guard !isViewer else { return }
        watchNumber &+= 1
        let number = watchNumber
        store.watchForEdits(contentType: type ?? contentType) { [weak self] in
            guard let self, self.watchNumber == number else { return }
            self.noteEdit()
        }
    }

    // MARK: The commands

    /// File ▸ New: a new document from the group's `newDocument`.
    func new() {
        guard store.canMakeNew else { return }
        new { self.store.makeNew() }
    }

    /// `newDocument(contentType:)`: as ``new()``, saving as `type`.
    func new(contentType type: UTType) {
        guard store.canMakeNew else { return }
        new(contentType: type) { self.store.makeNew() }
    }

    /// Replaces the document with what `make` puts in the store, once its
    /// unsaved changes are dealt with.
    func new(contentType type: UTType? = nil, make: @escaping @MainActor () -> Void) {
        let type = type ?? Self.firstType(of: store)
        pastChanges(
            PendingWork(run: { [self] in
                make()
                show(fileURL: nil, contentType: type)
            }))
    }

    /// File ▸ Open…: the panel, and the question after it, if one is chosen.
    func open() {
        isOpenPanelShown = true
    }

    /// Replaces the document with the one the open panel chose, saying so with
    /// an alert if it cannot be read.
    func open(chosen url: URL) {
        Task {
            do {
                try await open(url)
            } catch is CancellationError {
                // The person kept the document: the answer to their own question.
            } catch {
                failure = DocumentFailure(
                    title: Self.failureTitle(LocalizationKey.Document.openFailed, url.lastPathComponent),
                    message: error.localizedDescription)
            }
        }
    }

    /// Replaces the document with the one at `url`, once its unsaved changes
    /// are dealt with, or throws and keeps it.
    ///
    /// A symbolic link opens its target, which becomes the document's file, so
    /// a save replaces the target and leaves the link; a folder is refused,
    /// before the question, unless the document reads one
    /// (`FileDocumentRead.fileToRead(at:among:)`).
    ///
    /// The editor takes keys while the file is read, so edits made meanwhile
    /// are asked about again, by the same question, before the document read
    /// replaces them.
    func open(_ url: URL) async throws {
        let url = try FileDocumentRead.fileToRead(at: url, among: store.readableContentTypes)
        let type = FileDocumentRead.contentType(of: url, among: store.readableContentTypes)
        _ = try await pastChanges()
        // Re-arm observation before the async read so edits made while the
        // replacement file is being read still increment `editCount`.
        watch()
        let edits = editCount
        openGeneration &+= 1
        let thisOpen = openGeneration
        // Before the read: a change made during it is one made since.
        let state = DocumentFileState(of: url)
        let replace = try await store.read(from: url, as: type)
        guard openGeneration == thisOpen else { throw CancellationError() }
        if editCount != edits {
            _ = try await pastChanges()
            guard openGeneration == thisOpen else { throw CancellationError() }
        }
        replace()
        show(fileURL: url, contentType: type, state: state)
    }

    /// Returns once the unsaved changes are dealt with, with the edit count
    /// then; throws `CancellationError` where they are kept instead.
    private func pastChanges() async throws -> Int {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Int, any Error>) in
            pastChanges(
                PendingWork(
                    run: { [self] in done.resume(returning: editCount) },
                    abandoned: { done.resume(throwing: CancellationError()) }))
        }
    }

    // Save, Save As… and the save panel's answers are in
    // DocumentSession+Saving.swift, with the order the saves are written in.

    /// The document, as it was `edits` edits in, is in the file at `url` as
    /// `type`: that is its file now, and it is edited only by what came since.
    ///
    /// `began` is the document's type when the save began. Where the app has
    /// set another since (``setContentType(_:)``, while the file was being
    /// written), that one is kept: the file holds `type`, and the document is
    /// still converted, and edited, as that call left it.
    func noteSaved(to url: URL, as type: UTType, with edits: Int, began: UTType) {
        noteSavedFolder(of: url)
        fileURL = url
        if contentType == began { contentType = type }
        diskContentType = type
        isFileWritable = true
        isEdited = editCount != edits
        if !isEdited { watch() }
        fileState = DocumentFileState(of: url)
    }

    /// A file was written at `url`, of this document or of the one before it:
    /// the next panel opens on its folder.
    func noteSavedFolder(of url: URL) {
        lastFolder = url.deletingLastPathComponent()
    }

    /// Shows the document the store now holds, as `fileURL`'s, unedited:
    /// `state` is what its file was when it was read.
    private func show(fileURL url: URL?, contentType type: UTType, state: DocumentFileState? = nil) {
        openGeneration &+= 1
        waitingOnAnswer?.abandoned()
        waitingOnAnswer = nil
        isAskingToSave = false
        // The questions about the last document's file go with it, and so
        // does what was answered about its format.
        let asked = [waitingOnChangedFile, waitingOnFormat, waitingOnExistingFile]
        waitingOnChangedFile = nil
        isAskingAboutChangedFile = false
        waitingOnFormat = nil
        isAskingAboutFormat = false
        waitingOnExistingFile = nil
        isAskingAboutExistingFile = false
        permitsFormatChange = false
        for save in asked { save?.next?.abandoned() }
        // And the one about the file the last document left behind: that
        // file stays, and what waited on the answer waited to replace a
        // document already replaced.
        let leftBehind = waitingOnOldFile
        waitingOnOldFile = nil
        isAskingAboutOldFile = false
        leftBehind?.abandoned()
        // An alert about a failed save is about the last document too: what
        // waited on that save is given up, and Save As… there would save this
        // one, so the alert goes on saying what failed and offers no more.
        let waited = waitingOnFailedSave
        waitingOnFailedSave = nil
        waited?.abandoned()
        if failure?.offersSaveAs == true { failure?.offersSaveAs = false }
        // Nor its error's own ways on, which would change this document; and
        // a recovery already asked for has no save left to try again.
        recoverableSave = nil
        failure?.recoveryOptions = []
        let recovering = awaitedRecovery
        awaitedRecovery = nil
        recovering?.request.next?.abandoned()
        fileState = state
        fileURL = url
        if let url { lastFolder = url.deletingLastPathComponent() }
        contentType = type
        diskContentType = url != nil ? type : nil
        isEdited = false
        isFileWritable = url.map { FileManager.default.isWritableFile(atPath: $0.path) } ?? true
        documentNumber &+= 1
        // Nothing of the last document's to undo or redo, as in SwiftUI, where
        // each document's window has an undo manager of its own. Here the
        // window, and so the manager, stays: a step the app registered against
        // the last document's binding, undone, wrote into this one.
        undoManager?.removeAllActions()
        watch()
        // The last document's saves still waiting are given up, as what
        // waited on them is; one being written goes on, and says if it fails.
        startNextSave()
    }

    static func failureTitle(_ key: LocalizationKey.Document, _ name: String) -> String {
        LocalizedStringKey.substituting([name], into: LocalizationService.shared.string(for: key))
    }

    // MARK: Unsaved changes

    /// Does `work` now, or once the question about unsaved changes is answered.
    ///
    /// A question already up gives way: what it waited on is abandoned.
    func pastChanges(_ work: PendingWork) {
        guard isEdited else {
            work.run()
            return
        }
        waitingOnAnswer?.abandoned()
        waitingOnAnswer = work
        isAskingToSave = true
    }

    /// The question's Save.
    func answerSave() {
        let work = waitingOnAnswer
        waitingOnAnswer = nil
        save(then: work)
    }

    /// The question's Don't Save.
    func answerDontSave() {
        let work = waitingOnAnswer
        waitingOnAnswer = nil
        work?.run()
    }

    /// The question's Cancel.
    func answerCancel() {
        let work = waitingOnAnswer
        waitingOnAnswer = nil
        work?.abandoned()
    }
}

/// An alert's worth of what went wrong.
struct DocumentFailure: Equatable {
    let title: String
    let message: String
    /// Whether the alert offers Save As… beside Cancel: a save of the document
    /// shown failed, and another file may take what this one could not.
    var offersSaveAs = false
    /// The ways on that the save's own error offers, as the alert's buttons
    /// before Cancel, in place of Save As…; empty where it offers none.
    var recoveryOptions: [String] = []
}
