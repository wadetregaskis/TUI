//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSession+Saving.swift
//
//  A document's saves: one written at a time, in the order they were asked
//  for, each to the file the document has when its turn comes, and none that
//  changes a file's format unasked. One that fails offers Save As….
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFilePanels
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// What tells a file from what it was: when it was last changed, how long it
/// is, and which file it is.
struct DocumentFileState: Equatable {
    let modified: Date?
    let size: UInt64?
    let number: UInt64?

    /// The state of the file at `url`; `nil` where there is none.
    init?(of url: URL) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        modified = attributes[.modificationDate] as? Date
        size = (attributes[.size] as? NSNumber)?.uint64Value
        number = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
    }
}

/// What the question about a file's format is about.
struct FormatQuestion: Equatable {
    /// The type the file is in: the one it was read as, which the app does
    /// not write, or the one the app has since converted the document from.
    let present: UTType
    /// The type a save over the file would write instead; `nil` where the app
    /// writes nothing of the kind, and the save can only go to another file.
    let inPlace: UTType?
    /// Whether the app itself changed the document's format
    /// (``DocumentSession/setContentType(_:)``), where ``inPlace`` is the
    /// one it chose: the file could be written as it is, and the question
    /// says so.
    var isConversion = false
    /// Where a conversion's Save writes: beside the file, under its name
    /// with the new type's extension (`settings.plist` as `settings.json`).
    /// `nil` where that is the file's own name, and for a question that is
    /// not a conversion's: the save is then over the file or elsewhere.
    var beside: URL?
}

/// What the question about the file a converted document left behind is
/// about.
struct OldFileQuestion: Equatable {
    /// The file the document was read from, in the format it had.
    let old: URL
    /// The file the document was saved as, beside it.
    let new: URL
}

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
        /// Whether the person has said to write over a file another program
        /// changed.
        var overwrites = false
        /// The type to write, where the person's answer chose it with the
        /// file (a conversion's Save); `nil` for the file's own.
        var type: UTType?
        /// The file this save leaves behind, to ask about once it is
        /// written: a converted document's original.
        var leaves: URL?
    }

    // MARK: The commands

    /// File ▸ Save: over its file if it has one that can be written, in the
    /// format it was read as, and by way of the panel or a question if not.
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

    /// Whether a save has the turn: one is being written, or asked about.
    private var isSaving: Bool {
        isWriting || (waitingOnChangedFile != nil && isAskingAboutChangedFile)
            || (waitingOnFormat != nil && isAskingAboutFormat)
            || (waitingOnExistingFile != nil && isAskingAboutExistingFile)
    }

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

    /// Begins the next save in the line, unless one has the turn.
    ///
    /// One at a time: each save is written off the main actor, to a temporary
    /// file moved into place, so two at once could finish in either order,
    /// and the older of two to one file be the one it keeps. A save of a
    /// document since replaced is given up, as what waited on it is; one with
    /// no file to go to goes by the panel; one that cannot keep its file's
    /// format asks first (``formatQuestion(for:)``); and so does one over a
    /// file another program has changed since the document was read or
    /// written.
    func startNextSave() {
        if let asked = waitingOnChangedFile, !isAskingAboutChangedFile {
            // The question went without an answer: the file is kept.
            waitingOnChangedFile = nil
            asked.next?.abandoned()
        }
        if let asked = waitingOnFormat, !isAskingAboutFormat {
            // And so here: nothing is written.
            waitingOnFormat = nil
            asked.next?.abandoned()
        }
        if let asked = waitingOnExistingFile, !isAskingAboutExistingFile {
            // Nor here: the file at that name is kept.
            waitingOnExistingFile = nil
            asked.next?.abandoned()
        }
        if let waited = waitingOnOldFile, !isAskingAboutOldFile {
            // The old file stays, as with Keep, but what waited is not run
            // on a question nobody answered.
            waitingOnOldFile = nil
            waited.abandoned()
        }
        while !isSaving, !savesWaiting.isEmpty {
            var request = savesWaiting.removeFirst()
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
            if url == fileURL, let question = formatQuestion(for: request) {
                waitingOnFormat = request
                formatAsked = question
                isAskingAboutFormat = true
                return
            }
            if url == fileURL, !request.overwrites, let known = fileState, let found = DocumentFileState(of: url),
                found != known
            {
                request.url = url
                waitingOnChangedFile = request
                isAskingAboutChangedFile = true
                return
            }
            write(request, to: url)
        }
    }

    /// The document's file, where Save can write over it: it has one, and
    /// the file can be written.
    private var fileToSaveOver: URL? {
        guard let fileURL, isFileWritable else { return nil }
        return fileURL
    }

    /// The type a save over a file writes, and whether that is another format
    /// than the file's.
    private struct TypeInPlace {
        let type: UTType
        let changesFormat: Bool
        /// Whether the app chose the type (``setContentType(_:)``).
        var isConversion = false
    }

    /// The type a save over the document's own file writes, or `nil` where
    /// the app writes nothing the file could hold: the document's, where the
    /// app writes that; else the one the file's name says. Either is the
    /// file's own format. Failing both, the first the app writes that the
    /// document's type is a kind of, or that is a kind of the document's: a
    /// file read as plain data could be written as text, and a property list
    /// of either kind as the kind the app writes. That is another format,
    /// which is the person's to allow. A file of a type the app only reads
    /// has no such type: written in place, `data.csv` held JSON under its
    /// old name.
    private var typeSavedInPlace: TypeInPlace? {
        guard let fileURL else { return nil }
        let writable = store.writableContentTypes
        guard !writable.isEmpty else { return TypeInPlace(type: .data, changesFormat: false) }
        if let diskContentType, contentType != diskContentType, writable.contains(contentType) {
            return TypeInPlace(type: contentType, changesFormat: true, isConversion: true)
        }
        if writable.contains(contentType) { return TypeInPlace(type: contentType, changesFormat: false) }
        if let named = SaveName.namedType(for: fileURL.lastPathComponent, among: writable) {
            return TypeInPlace(type: named, changesFormat: false)
        }
        let related = writable.first { contentType.conforms(to: $0) } ?? writable.first { $0.conforms(to: contentType) }
        return related.map { TypeInPlace(type: $0, changesFormat: true) }
    }

    // SAVE-LOOSE (owner, 2026-12-22): a file's format is never changed
    // without the person's say. Deviation W19.
    // TUI-FORMAT-ALERT (owner, 2026-12-27): for a document the app converted,
    // the extension changes with the format, and the old file is asked about.
    /// What to ask before `request` writes over the document's own file, or
    /// `nil` where the save keeps the file's format, or the person has
    /// already allowed this document another.
    ///
    /// A document read as a type the app does not write cannot go back as it
    /// came. Where the app writes a related type the person chooses: over the
    /// file in that format, a separate file, or nothing. Where it writes
    /// none, a plain Save can only go to a separate file, and says why before
    /// the panel comes; a file the panel itself chose is the person's answer
    /// already.
    ///
    /// A document the app itself converted (``setContentType(_:)``) is
    /// another matter: the app can write the file as it is, and the person
    /// asked for the other format. Its Save goes beside the file, under its
    /// name with the new type's extension, so that no file holds a format
    /// its name does not say (``FormatQuestion/beside``); the question says
    /// so, and still offers Save As… and Cancel. Where the new type's
    /// extension is the file's own there is no such name, and the choice is
    /// over the file or elsewhere, as above.
    private func formatQuestion(for request: SaveRequest) -> FormatQuestion? {
        let onDisk = diskContentType ?? contentType
        guard let inPlace = typeSavedInPlace else {
            return request.url == nil ? FormatQuestion(present: onDisk, inPlace: nil) : nil
        }
        guard inPlace.changesFormat, !permitsFormatChange else { return nil }
        guard inPlace.isConversion, let fileURL else {
            return FormatQuestion(present: onDisk, inPlace: inPlace.type)
        }
        let renamed = nameToSaveAs
        let beside =
            renamed == fileURL.lastPathComponent
            ? nil : fileURL.deletingLastPathComponent().appendingPathComponent(renamed)
        return FormatQuestion(present: onDisk, inPlace: inPlace.type, isConversion: true, beside: beside)
    }

    /// Writes the document, keeping it edited if it changed meanwhile, and goes
    /// on to `next` if that worked, and then to the next save waiting.
    ///
    /// A document that New or Open put in its place before the write answered
    /// keeps its own file, or none: given this one's, its next Save would
    /// write over that file with no panel and no question. And `next` is then
    /// abandoned, as it waited to replace a document already replaced. A
    /// write that fails says so whatever came since (``saveFailed(to:_:ofDocument:then:)``).
    ///
    /// A save that leaves a file behind (``SaveRequest/leaves``) asks about
    /// it once it is written, and `next` waits on that answer.
    private func write(_ request: SaveRequest, to url: URL) {
        let next = request.next
        let existing = url == fileURL ? url : nil
        let type =
            request.type ?? existing.flatMap { _ in typeSavedInPlace?.type }
            ?? FileDocumentRead.contentType(of: url, among: store.writableContentTypes)
        // Before the snapshot the save takes: a change after it is not in the
        // file, so the watch must tell of it — using `type`, the type being
        // written, rather than a stale pre-Save-As `contentType`.
        watch(contentType: type)
        let editsSaved = editCount
        let typeBegan = contentType
        let saved = documentNumber
        isWriting = true
        let performSave = store.prepareSave(to: url, as: type, existing: existing)
        Task {
            let result = await performSave()
            isWriting = false
            switch result {
            case .success:
                if documentNumber == saved {
                    noteSaved(to: url, as: type, with: editsSaved, began: typeBegan)
                    if let old = request.leaves, old != url {
                        askAboutOldFile(OldFileQuestion(old: old, new: url), then: next)
                    } else {
                        goOn(to: next)
                    }
                } else {
                    noteSavedFolder(of: url)
                    next?.abandoned()
                }
            case .failure(let error):
                saveFailed(to: url, error, ofDocument: saved, then: next)
            }
            startNextSave()
        }
    }

    /// Goes on to `next`, which waited on a save now written, unless the
    /// document changed while it was: the editor has the keys meanwhile, and
    /// what was typed then is in no file. It waits on the save after this
    /// one where one waits, which will write it, and is asked about where
    /// none does, before New, Open or quitting loses it.
    func goOn(to next: PendingWork?) {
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

    // MARK: A save that failed

    // The owner's principle (2026-12-22): a save that goes wrong suggests or
    // offers Save As…, or some other way on.
    /// Says that the save of document `number` to `url` failed, in an alert.
    ///
    /// Told even when another document has come since: the file named was not
    /// written, and nothing else says so. Kept quiet, a Save followed by New
    /// and Don't Save lost the edits without a word. `next` is then abandoned,
    /// as it waited to replace a document already replaced.
    ///
    /// Where the document is still the one shown, the alert offers Save As…
    /// beside Cancel, and `next` (quitting, New, Open) waits on the answer:
    /// the edits are in no file, and another file may take what this one
    /// could not. A save the panel itself asked for is offered the panel
    /// again. The save does not keep its turn meanwhile: the saves behind it
    /// in the line go on, a Save As to another file among them. What waited
    /// on an earlier failure whose alert is still up is abandoned, as one
    /// alert says one thing.
    private func saveFailed(to url: URL, _ error: any Error, ofDocument number: Int, then next: PendingWork?) {
        let isShown = number == documentNumber
        let earlier = waitingOnFailedSave
        waitingOnFailedSave = isShown ? next : nil
        var message = error.localizedDescription
        if isShown {
            let suggestion = LocalizationService.shared.string(for: LocalizationKey.Document.saveFailedSuggestion)
            message += "\n\(suggestion)"
        }
        failure = DocumentFailure(
            title: Self.failureTitle(LocalizationKey.Document.saveFailed, url.lastPathComponent),
            message: message, offersSaveAs: isShown)
        earlier?.abandoned()
        if !isShown { next?.abandoned() }
    }

    /// The failed save's Save As…: the panel, for another file, and what
    /// waited on the save waits on that.
    func answerSaveAsAfterFailure() {
        let next = waitingOnFailedSave
        waitingOnFailedSave = nil
        failure = nil
        guard store.hasDocument else {
            next?.abandoned()
            return
        }
        // As in `saveAs()`: what waited on the panel before is given up.
        waitingOnSavePanel?.abandoned()
        waitingOnSavePanel = next
        isSavePanelShown = true
    }

    /// The failure's alert went, by its Cancel or its OK, or with no answer:
    /// nothing more is written, the document stays as edited as it was, and
    /// what waited on a failed save is abandoned.
    func dismissFailure() {
        let next = waitingOnFailedSave
        waitingOnFailedSave = nil
        failure = nil
        next?.abandoned()
    }

    // MARK: A file changed by another program

    /// The changed file's question's Save Anyway: the save has its turn again,
    /// and writes.
    func answerSaveAnyway() {
        guard var request = waitingOnChangedFile else { return }
        waitingOnChangedFile = nil
        isAskingAboutChangedFile = false
        request.overwrites = true
        savesWaiting.insert(request, at: 0)
        startNextSave()
    }

    /// The changed file's question's Cancel: the file is left, the document
    /// stays edited, and what waited on the save is abandoned; so are the
    /// saves of the same file that waited behind it, which would ask again.
    func answerKeepFile() {
        guard let request = waitingOnChangedFile else { return }
        waitingOnChangedFile = nil
        isAskingAboutChangedFile = false
        request.next?.abandoned()
        giveUpPlainSaves(of: request.document)
        startNextSave()
    }

    /// Gives up the saves of document `number`'s own file that wait in the
    /// line, and what waits on them: each would only ask what was just
    /// answered.
    func giveUpPlainSaves(of number: Int) {
        let given = savesWaiting.filter { $0.url == nil && $0.document == number }
        savesWaiting.removeAll { $0.url == nil && $0.document == number }
        for save in given { save.next?.abandoned() }
    }

    // MARK: A file whose format cannot be kept

    /// The format question's Replace File: the save has its turn again, and
    /// writes over the file in the other format. Later saves of this document
    /// do not ask: its type is then the one written.
    func answerReplaceFile() {
        guard let request = waitingOnFormat else { return }
        waitingOnFormat = nil
        isAskingAboutFormat = false
        permitsFormatChange = true
        savesWaiting.insert(request, at: 0)
        startNextSave()
    }

    /// The format question's Save As…: the panel, for a separate file, and
    /// what waited on the save waits on that.
    func answerSaveAsInstead() {
        guard let request = waitingOnFormat else { return }
        waitingOnFormat = nil
        isAskingAboutFormat = false
        giveUpPlainSaves(of: request.document)
        waitingOnSavePanel?.abandoned()
        waitingOnSavePanel = request.next
        isSavePanelShown = true
        startNextSave()
    }

    /// The format question's Cancel: nothing is written, the document stays
    /// edited, and what waited on the save is abandoned.
    func answerKeepFormat() {
        guard let request = waitingOnFormat else { return }
        waitingOnFormat = nil
        isAskingAboutFormat = false
        request.next?.abandoned()
        giveUpPlainSaves(of: request.document)
        startNextSave()
    }

    /// A format's name, for the question: the type's description where it
    /// has one, else its extension in capitals, else its identifier.
    static func formatName(of type: UTType) -> String {
        if !type.isDynamic, let description = type.localizedDescription { return description }
        return type.preferredFilenameExtension?.uppercased() ?? type.identifier
    }
}
