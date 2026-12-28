//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSession+Conversion.swift
//
//  Saving a document its app has converted to another format: beside its
//  file, under the new type's extension, and then what becomes of the old
//  file.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

extension DocumentSession {
    // MARK: A document the app converted

    /// The conversion question's Save: the document goes beside its file,
    /// under its name with the new type's extension, and that is its file
    /// from then on. A file already at that name is asked about first, and
    /// the file left behind after.
    func answerSaveBeside() {
        guard var request = waitingOnFormat else { return }
        guard let asked = formatAsked, let beside = asked.beside, let old = fileURL else {
            // Not that question: nothing here says where to write.
            answerKeepFormat()
            return
        }
        waitingOnFormat = nil
        isAskingAboutFormat = false
        request.url = beside
        request.type = asked.inPlace
        request.leaves = old
        if FileManager.default.fileExists(atPath: beside.path) {
            waitingOnExistingFile = request
            isAskingAboutExistingFile = true
            return
        }
        savesWaiting.insert(request, at: 0)
        startNextSave()
    }

    /// The existing file's question's Replace: the save has its turn again,
    /// and writes over the file at the new name.
    func answerReplaceExistingFile() {
        guard let request = waitingOnExistingFile else { return }
        waitingOnExistingFile = nil
        isAskingAboutExistingFile = false
        savesWaiting.insert(request, at: 0)
        startNextSave()
    }

    /// The existing file's question's Cancel: nothing is written, the
    /// document stays edited and converted, and what waited on the save is
    /// abandoned.
    func answerKeepExistingFile() {
        guard let request = waitingOnExistingFile else { return }
        waitingOnExistingFile = nil
        isAskingAboutExistingFile = false
        request.next?.abandoned()
        giveUpPlainSaves(of: request.document)
        startNextSave()
    }

    /// Asks what to do with the file a converted document left behind, with
    /// `next` waiting on the answer; or goes straight on where there is no
    /// Trash to offer, or no file left.
    ///
    /// An earlier such question still up gives way: its file stays, and what
    /// waited on it goes on.
    func askAboutOldFile(_ question: OldFileQuestion, then next: PendingWork?) {
        guard DocumentTrash.isAvailable, FileManager.default.fileExists(atPath: question.old.path) else {
            goOn(to: next)
            return
        }
        let earlier = waitingOnOldFile
        oldFileAsked = question
        waitingOnOldFile = next
        isAskingAboutOldFile = true
        goOn(to: earlier)
    }

    /// The old file's question's Keep: the file stays where it is, and what
    /// waited on the save goes on.
    func answerKeepOldFile() {
        let next = waitingOnOldFile
        waitingOnOldFile = nil
        isAskingAboutOldFile = false
        goOn(to: next)
    }

    /// The old file's question's Move to Trash: the file goes to the Trash,
    /// never deleted outright, and what waited on the save goes on. Where it
    /// cannot be moved an alert says so, the file stays, and what waited is
    /// abandoned, so that the alert is read.
    func answerTrashOldFile() {
        let next = waitingOnOldFile
        waitingOnOldFile = nil
        isAskingAboutOldFile = false
        guard let old = oldFileAsked?.old else {
            goOn(to: next)
            return
        }
        do {
            try moveToTrash(old)
            goOn(to: next)
        } catch {
            failure = DocumentFailure(
                title: Self.failureTitle(LocalizationKey.Document.trashFailed, old.lastPathComponent),
                message: error.localizedDescription)
            next?.abandoned()
        }
    }
}
