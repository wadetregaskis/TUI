//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentSession+FailedSave.swift
//
//  A document's save that failed: the alert that says so, and its answers,
//  the error's own among them where it says how to recover.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

/// A failed save whose error says how to recover.
struct RecoverableSave {
    /// The error, to ask.
    let error: any RecoverableError
    /// The save to try again once it has recovered.
    var request: DocumentSession.SaveRequest
    /// The file the save was to, for the alert that names it.
    let url: URL
}

extension DocumentSession {
    // MARK: A save that failed

    // The owner's principle (2026-12-22): a save that goes wrong suggests or
    // offers Save As…, or some other way on. And (2026-12-27, the report
    // "a document cannot answer its own refused save", option a) the error
    // may say what way, by Foundation's `RecoverableError`.
    /// Says that the save `request`, of its document to `url`, failed, in an
    /// alert.
    ///
    /// Told even when another document has come since: the file named was not
    /// written, and nothing else says so. Kept quiet, a Save followed by New
    /// and Don't Save lost the edits without a word. What waited on the save
    /// is then abandoned, as it waited to replace a document already replaced.
    ///
    /// Where the document is still the one shown, the alert offers Save As…
    /// beside Cancel, and what waited (quitting, New, Open) waits on the
    /// answer: the edits are in no file, and another file may take what this
    /// one could not. A save the panel itself asked for is offered the panel
    /// again. The save does not keep its turn meanwhile: the saves behind it
    /// in the line go on, a Save As to another file among them. What waited
    /// on an earlier failure whose alert is still up is abandoned, as one
    /// alert says one thing.
    ///
    /// An error that says how to recover (`RecoverableError`, with at least
    /// one option) is offered its own options instead of Save As…, under its
    /// own recovery suggestion (``answerRecovery(_:)``): another file would
    /// not help where the document itself is what cannot be written. Not for
    /// a save already tried again after a recovery, which is told as any
    /// other failure, so that an error which recovers and fails for ever
    /// comes to an end; nor for a document since replaced, which a recovery
    /// would not reach.
    /// Presents a failure alert, abandoning any work waiting on a superseded one.
    func showFailure(
        _ detail: DocumentFailure, waiting: PendingWork? = nil, recoverable: RecoverableSave? = nil
    ) {
        let earlier = activeFailure?.waiting
        activeFailure = ActiveFailure(detail: detail, waiting: waiting, recoverable: recoverable)
        earlier?.abandoned()
    }

    func saveFailed(_ request: SaveRequest, to url: URL, _ error: any Error) {
        let isShown = request.document == documentNumber
        let recoverable = isShown && !request.isRetry ? error as? any RecoverableError : nil
        let options = recoverable?.recoveryOptions ?? []
        let recoverySave =
            options.isEmpty ? nil : recoverable.map { RecoverableSave(error: $0, request: request, url: url) }
        var message = error.localizedDescription
        if !options.isEmpty {
            if let suggestion = (error as? any LocalizedError)?.recoverySuggestion { message += "\n\(suggestion)" }
        } else if isShown {
            let suggestion = LocalizationService.shared.string(for: LocalizationKey.Document.saveFailedSuggestion)
            message += "\n\(suggestion)"
        }
        showFailure(
            DocumentFailure(
                title: Self.failureTitle(LocalizationKey.Document.saveFailed, url.lastPathComponent),
                message: message, offersSaveAs: isShown && options.isEmpty, recoveryOptions: options),
            waiting: isShown ? request.next : nil,
            recoverable: recoverySave)
        if !isShown { request.next?.abandoned() }
    }

    /// The failed save's alert's button for its error's recovery option at
    /// `index`: the error is asked to recover, and where it says it has, the
    /// save is tried again, once, with what waited on it still waiting.
    ///
    /// The error is asked on the main actor, by the form of
    /// `attemptRecovery` that answers through a handler, which the other
    /// form is the default of; its answer may come later, and from any
    /// thread. Until it does nothing is shown, and the document can be
    /// edited: a recovery usually is an edit. An error that says it has not
    /// recovered is told again as a failure with no recovery to offer, and so
    /// is a second try that fails, with its own error
    /// (``saveFailed(_:to:_:)``): Save As… and Cancel. The person's next
    /// Save is a first try again.
    func answerRecovery(_ index: Int) {
        guard let current = activeFailure, var save = current.recoverable else {
            assertionFailure("a recovery option with no failed save to recover")
            return
        }
        activeFailure = nil
        save.request.next = current.waiting
        save.request.isRetry = true
        // Whatever an earlier recovery not yet answered waited with is given
        // up: its answer, if it comes, is no longer awaited.
        awaitedRecovery?.request.next?.abandoned()
        awaitedRecovery = save
        recoveryCount &+= 1
        let attempt = recoveryCount
        // `@Sendable`, and so not the main actor's: Foundation promises no
        // thread for the handler, and a closure of the main actor's called
        // from another stops the program.
        let answered: @Sendable (Bool) -> Void = { recovered in
            Task { @MainActor in self.recoveryAnswered(attempt, recovered) }
        }
        save.error.attemptRecovery(optionIndex: index, resultHandler: answered)
    }

    /// The error asked to recover in attempt `attempt` has answered.
    private func recoveryAnswered(_ attempt: Int, _ recovered: Bool) {
        // An answer given twice, or to a recovery given up since (another
        // document came, or a later recovery was asked for).
        guard attempt == recoveryCount, let save = awaitedRecovery else { return }
        awaitedRecovery = nil
        if recovered {
            savesWaiting.insert(save.request, at: 0)
            startNextSave()
        } else {
            saveFailed(save.request, to: save.url, save.error)
        }
    }

    /// The failed save's Save As…: the panel, for another file, and what
    /// waited on the save waits on that.
    func answerSaveAsAfterFailure() {
        let next = activeFailure?.waiting
        activeFailure = nil
        guard store.hasDocument else {
            next?.abandoned()
            return
        }
        presentPrompt(.savePanel(next: next))
    }

    /// The failure's alert went, by its Cancel or its OK, or with no answer:
    /// nothing more is written, the document stays as edited as it was, and
    /// what waited on a failed save is abandoned. Its error is not asked to
    /// recover.
    func dismissFailure() {
        let next = activeFailure?.waiting
        activeFailure = nil
        next?.abandoned()
    }
}
