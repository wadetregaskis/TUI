//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSession+Saving.swift
//
//  A document's saves: one written at a time, in the order they were asked
//  for, each to the file the document has when its turn comes.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFilePanels
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

extension DocumentSession {
    /// A save asked for, until its turn comes.
    struct SaveRequest {
        /// Where to: the file the save panel chose, or `nil` for the
        /// document's own, whichever that is when the save's turn comes. A
        /// Save pressed while a Save As is written so follows it to the new
        /// file, and to the old one only if the Save As failed.
        var url: URL?
        /// What goes on once it is written.
        var next: PendingWork?
        /// The document it is of (``DocumentSession/documentNumber``).
        let document: Int
    }

    // MARK: The commands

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

    /// Saves, and goes on to `next` once that worked.
    func save(then next: PendingWork?) {
        guard store.hasDocument, !isViewer else {
            next?.abandoned()
            return
        }
        requestSave(SaveRequest(url: nil, next: next, document: documentNumber))
    }

    /// The save panel chose `url`.
    func savePanelChose(_ url: URL) {
        let next = waitingOnSavePanel
        waitingOnSavePanel = nil
        requestSave(SaveRequest(url: url, next: next, document: documentNumber))
    }

    /// The save panel went without a choice.
    func savePanelCancelled() {
        let next = waitingOnSavePanel
        waitingOnSavePanel = nil
        next?.abandoned()
    }

    // MARK: One save at a time

    /// Puts `request` in the line, and begins it if nothing is before it.
    ///
    /// Saves of the document's own file that wait together are one: each
    /// would write what the one before it wrote. Two that each have work
    /// waiting on them stay two, so that neither's work runs for the other's.
    private func requestSave(_ request: SaveRequest) {
        if request.url == nil, let last = savesWaiting.indices.last, savesWaiting[last].url == nil,
            savesWaiting[last].document == request.document,
            savesWaiting[last].next == nil || request.next == nil
        {
            savesWaiting[last].next = savesWaiting[last].next ?? request.next
        } else {
            savesWaiting.append(request)
        }
        startNextSave()
    }

    /// Begins the next save in the line, unless one is being written.
    ///
    /// One at a time: each save is written off the main actor, to a temporary
    /// file moved into place, so two at once could finish in either order,
    /// and the older of two to one file be the one it keeps. A save of a
    /// document since replaced is given up, as what waited on it is, and one
    /// with no file to go to goes by the panel.
    func startNextSave() {
        while !isWriting, !savesWaiting.isEmpty {
            let request = savesWaiting.removeFirst()
            guard request.document == documentNumber else {
                request.next?.abandoned()
                continue
            }
            guard let url = request.url ?? fileToSaveOver else {
                // As in `saveAs()`: what waited on the panel before is given up.
                waitingOnSavePanel?.abandoned()
                waitingOnSavePanel = request.next
                isSavePanelShown = true
                continue
            }
            write(to: url, then: request.next)
        }
    }

    /// The document's file, where Save can write over it: it has one, and the
    /// file can be written.
    private var fileToSaveOver: URL? {
        guard let fileURL, isFileWritable else { return nil }
        return fileURL
    }

    /// Writes the document, keeping it edited if it changed meanwhile, and goes
    /// on to `next` if that worked, and then to the next save waiting.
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
        isWriting = true
        let performSave = store.prepareSave(to: url, as: type, existing: existing)
        Task {
            let result = await performSave()
            isWriting = false
            switch result {
            case .success:
                if documentNumber == saved {
                    noteSaved(to: url, as: type, with: editsSaved)
                    goOn(to: next)
                } else {
                    noteSavedFolder(of: url)
                    next?.abandoned()
                }
            case .failure(let error):
                // Told even when another document has come since: the file
                // named was not written, and nothing else says so. Kept
                // quiet, a Save followed by New and Don't Save lost the edits
                // without a word.
                failure = DocumentFailure(
                    title: Self.failureTitle(LocalizationKey.Document.saveFailed, url.lastPathComponent),
                    message: error.localizedDescription)
                next?.abandoned()
            }
            startNextSave()
        }
    }

    /// Goes on to `next`, which waited on a save now written, unless the
    /// document changed while it was: the editor has the keys meanwhile, and
    /// what was typed then is in no file. It waits on the save after this
    /// one where one waits, which will write it, and is asked about where
    /// none does, before New, Open or quitting loses it.
    private func goOn(to next: PendingWork?) {
        guard let next else { return }
        guard isEdited else {
            next.run()
            return
        }
        if let last = savesWaiting.indices.last, savesWaiting[last].document == documentNumber,
            savesWaiting[last].next == nil
        {
            savesWaiting[last].next = next
        } else {
            pastChanges(next)
        }
    }
}
