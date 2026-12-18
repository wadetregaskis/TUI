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

    /// The type it was read as or last saved as, or a new one's.
    private(set) var contentType: UTType

    /// The folder of the last file opened or saved, which a new document's save
    /// panel opens on too.
    private(set) var lastFolder: URL?

    /// Whether it has changes not in its file.
    private(set) var isEdited = false

    /// Whether its file can be written; so `true` with no file.
    private var isFileWritable = true

    /// Counts the documents the window has shown, so that what the app drew of
    /// one, its `@State` above all, is not kept for the next.
    var documentNumber = 0

    /// Whether the open panel is up.
    var isOpenPanelShown = false

    /// Whether the save panel is up.
    var isSavePanelShown = false

    /// Whether the question about unsaved changes is up.
    var isAskingToSave = false

    /// What went wrong, while an alert says so.
    var failure: DocumentFailure?

    /// What waits on the answer to the question about unsaved changes.
    @ObservationIgnored private var waitingOnAnswer: PendingWork?

    /// What waits on the save panel, and then on its save.
    @ObservationIgnored private var waitingOnSavePanel: PendingWork?

    /// Counts the edits, so a save knows whether any came during it.
    @ObservationIgnored var editCount = 0

    /// Counts the opens that have reached `read`, so a newer open or `New`
    /// supersedes an earlier slow read instead of letting it overwrite the
    /// newer document.
    @ObservationIgnored private var openGeneration = 0

    /// Counts the saves started, so an older slow save cannot revert
    /// `fileURL`, `contentType`, or `isEdited` after a newer save completes.
    @ObservationIgnored private var saveGeneration = 0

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

    /// A viewer opens with the open panel up, having nothing to show.
    init(store: any DocumentStore, isViewer: Bool) {
        self.store = store
        self.isViewer = isViewer
        self.contentType = Self.firstType(of: store)
        self.isOpenPanelShown = !store.hasDocument
        watch()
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
        store.hasDocument ? DocumentConfiguration(isEditable: isEditable, fileURL: fileURL) : nil
    }

    /// The name the save panel offers.
    var nameToSaveAs: String {
        guard let fileURL else { return name }
        return fileURL.lastPathComponent
    }

    // MARK: Edits

    /// The document changed.
    func noteEdit() {
        guard !isViewer else { return }
        editCount &+= 1
        if !isEdited { isEdited = true }
    }

    /// Watches the document for changes that do not come through a binding.
    private func watch(contentType type: UTType? = nil) {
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
        let edits = try await pastChanges()
        openGeneration &+= 1
        let thisOpen = openGeneration
        let replace = try await store.read(from: url, as: type)
        guard openGeneration == thisOpen else { throw CancellationError() }
        if editCount != edits {
            _ = try await pastChanges()
            guard openGeneration == thisOpen else { throw CancellationError() }
        }
        replace()
        show(fileURL: url, contentType: type)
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

    /// File ▸ Save: over its file if it has one that can be written, and by way
    /// of the panel if not.
    func save() {
        save(then: nil)
    }

    /// File ▸ Save As…: by way of the panel.
    func saveAs() {
        guard store.hasDocument else { return }
        // What waited on the panel no longer will: tell it, as every other
        // replacement does, or an `openDocument(at:)` behind it never returns.
        waitingOnSavePanel?.abandoned()
        waitingOnSavePanel = nil
        isSavePanelShown = true
    }

    private func save(then next: PendingWork?) {
        guard store.hasDocument, !isViewer else {
            next?.abandoned()
            return
        }
        if let fileURL, isFileWritable {
            write(to: fileURL, then: next)
        } else {
            // As in `saveAs()`: what waited on the panel before is given up.
            waitingOnSavePanel?.abandoned()
            waitingOnSavePanel = next
            isSavePanelShown = true
        }
    }

    /// The save panel chose `url`.
    func savePanelChose(_ url: URL) {
        let next = waitingOnSavePanel
        waitingOnSavePanel = nil
        write(to: url, then: next)
    }

    /// The save panel went without a choice.
    func savePanelCancelled() {
        let next = waitingOnSavePanel
        waitingOnSavePanel = nil
        next?.abandoned()
    }

    /// Writes the document, keeping it edited if it changed meanwhile, and goes
    /// on to `next` if that worked.
    ///
    /// A document that New or Open put in its place before the write answered
    /// keeps its own file, or none: given this one's, its next Save would
    /// write over that file with no panel and no question. And `next` is then
    /// abandoned, as it waited to replace a document already replaced. A
    /// write that fails says so whatever came since.
    private func write(to url: URL, then next: PendingWork?) {
        let writable = store.writableContentTypes
        let existing = url == fileURL ? url : nil
        let type =
            existing != nil && writable.contains(contentType)
            ? contentType : FileDocumentRead.contentType(of: url, among: writable)
        // Before the snapshot the save takes: a change after it is not in the
        // file, so the watch must tell of it — using `type`, the type being
        // written, rather than a stale pre-Save-As `contentType`.
        watch(contentType: type)
        let editsSaved = editCount
        let saved = documentNumber
        saveGeneration &+= 1
        let thisSave = saveGeneration
        let performSave = store.prepareSave(to: url, as: type, existing: existing)
        Task {
            switch await performSave() {
            case .success:
                lastFolder = url.deletingLastPathComponent()
                guard documentNumber == saved, saveGeneration == thisSave else {
                    next?.abandoned()
                    return
                }
                fileURL = url
                contentType = type
                isFileWritable = true
                isEdited = editCount != editsSaved
                next?.run()
            case .failure(let error):
                // Told even when another document or save has come since: the
                // file named was not written, and nothing else says so. Kept
                // quiet, a Save followed by New and Don't Save lost the edits
                // without a word.
                failure = DocumentFailure(
                    title: Self.failureTitle(LocalizationKey.Document.saveFailed, url.lastPathComponent),
                    message: error.localizedDescription)
                next?.abandoned()
            }
        }
    }

    /// Shows the document the store now holds, as `fileURL`'s, unedited.
    private func show(fileURL url: URL?, contentType type: UTType) {
        openGeneration &+= 1
        waitingOnAnswer?.abandoned()
        waitingOnAnswer = nil
        isAskingToSave = false
        fileURL = url
        if let url { lastFolder = url.deletingLastPathComponent() }
        contentType = type
        isEdited = false
        isFileWritable = url.map { FileManager.default.isWritableFile(atPath: $0.path) } ?? true
        documentNumber &+= 1
        // Nothing of the last document's to undo or redo, as in SwiftUI, where
        // each document's window has an undo manager of its own. Here the
        // window, and so the manager, stays: a step the app registered against
        // the last document's binding, undone, wrote into this one.
        undoManager?.removeAllActions()
        watch()
    }

    private static func failureTitle(_ key: LocalizationKey.Document, _ name: String) -> String {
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
}
