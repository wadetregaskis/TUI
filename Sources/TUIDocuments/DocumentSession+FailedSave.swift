//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSession+FailedSave.swift
//
//  A document's save that failed: the alert that says so, and its answers.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

extension DocumentSession {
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
    func saveFailed(to url: URL, _ error: any Error, ofDocument number: Int, then next: PendingWork?) {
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
}
