//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldHandler+Undo.swift
//
//  A text field's undo and redo history, and its registration with the app's
//  `UndoManager`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Undo

extension TextFieldHandler {
    /// Writes `newText` to the bound text. Every edit the field makes goes
    /// through here, so the undo history knows which text the field produced
    /// and can tell it from a replacement by the app (see
    /// ``TextUndoHistory``).
    ///
    /// Answers whether the binding took the change. A binding may refuse an
    /// edit — a digits-only setter that keeps the old text when handed a
    /// letter — and then the caret must stay where it was, as in an AppKit
    /// field whose delegate rejects it: every edit moves the caret only when
    /// this answers `true`. A binding that keeps something else than it was
    /// handed (one that upper-cases) took the change.
    @discardableResult
    func write(_ newText: String) -> Bool {
        let previous = text.wrappedValue
        // Put back, as an editor's is (``TextEditorHandler/write(_:)``).
        let placed = (cursorPosition, selectionAnchor)
        isWriting = true
        text.wrappedValue = newText
        isWriting = false
        (cursorPosition, selectionAnchor) = placed
        let kept = text.wrappedValue
        undoHistory.noteWritten(kept)
        let keptSameBytes = kept.utf8.elementsEqual(previous.utf8)
        let took = !keptSameBytes || newText.utf8.elementsEqual(previous.utf8)
        // The text the caller puts the caret in: a binding that kept something
        // else edited it, from this (``followAppEdit()``).
        if took { selectionText = newText }
        // The app's `TextSelection` holds `String.Index` values from `previous`:
        // invalidate the cached exchange whenever the UTF-8 bytes changed so
        // `publishSelection()` writes fresh indices for `kept`.
        if !keptSameBytes { exchangedSelection = nil }
        return took
    }

    /// Pushes the current state onto the undo stack, after following any
    /// write the app has made to the text since the field last wrote it. Every edit calls this before it writes.
    ///
    /// In a running app the step is registered with the app's undo manager
    /// too (``TextUndoBridge``), so Ctrl-minus and the status bar undo it.
    ///
    /// - Parameter continuingTyping: Whether the edit is typing — a
    ///   character, or Backspace — with no selection, which continues the
    ///   undo step of the typing before it when made where that left the
    ///   caret (``TextUndoHistory/record(text:caret:continuingTyping:)``).
    @MainActor
    func pushUndoState(continuingTyping: Bool = false, caretByte: Int? = nil) {
        followAppWriteInHistory()
        if continuingTyping { undoHistory.endTypingRun(unlessNewestIn: undoManager) }
        if let mark = undoHistory.record(
            text: text.wrappedValue, caret: caretByte ?? self.caretByte, continuingTyping: continuingTyping,
            canReuseLastStep: undoHistory.lastStepIsNewest(in: undoManager)),
            let undoManager
        {
            TextUndoBridge.registerEdit(of: self, mark: mark, on: undoManager)
        }
        forgetDroppedSteps()
    }

    /// Notes the state a typing edit has just left, so the next typed key
    /// made from it continues its undo step.
    func noteTyped() {
        followAppEdit()
        undoHistory.noteTyped(text: text.wrappedValue, caret: caretByte)
    }

    /// Follows the write the app has made to the text since the field last
    /// wrote it, if it has (``TextUndoHistory/followAppWrite(to:drawnInPass:preserving:in:caret:)``:
    /// folded into the typing, a barrier, a step of the app's own, or moved
    /// around), and takes out of the app's undo manager the steps the history
    /// let go of.
    ///
    /// The field's render calls this every frame, after carrying the caret
    /// through the edit, with the pass it draws in and the transaction it
    /// draws under, which may set `Transaction.preservesTextUndo`: an `onChange` that rewrites the typing
    /// is drawn in the pass that first drew the typing. A barrier (a field
    /// cleared on submit) takes the field's steps out of the manager before
    /// the status bar is built and before the next key: the manager does not
    /// go on offering undos that do nothing. Every edit, undo and redo of the
    /// field's own calls it too, for the write made since that frame.
    @MainActor
    func followAppWriteInHistory(drawnInPass pass: UInt32? = nil, under transaction: Transaction? = nil) {
        guard !isWriting else { return }
        undoHistory.followAppWrite(
            to: text.wrappedValue, drawnInPass: pass, preserving: transaction?.preservesTextUndo == true,
            in: undoManager, caret: self.caretByte)
        forgetDroppedSteps()
    }

    /// Takes the steps of the states the history let go of out of the app's
    /// undo manager, so it never offers an undo that does nothing.
    @MainActor
    private func forgetDroppedSteps() {
        let dropped = undoHistory.takeDroppedMarks()
        if let undoManager { TextUndoBridge.forget(dropped, on: undoManager) }
    }

    /// Ctrl-Z, the stand-in for ⌘Z: undoes the app's newest step where there
    /// is an app, as ⌘Z undoes the window's on macOS — the field's own last
    /// edit, unless the app registered something since — and the field's own
    /// last edit where there is not. After the app has replaced the text there
    /// is nothing of the field's to restore: the history described the text
    /// that was replaced.
    @MainActor
    func undo() {
        followAppWriteInHistory()
        if let undoManager {
            _ = UndoCommand.undo.perform(on: undoManager)
        } else {
            _ = undoOwnStep(mark: nil)
        }
    }

    /// Ctrl-Shift-Z, the stand-in for ⇧⌘Z, where the terminal tells it from
    /// Ctrl-Z: redoes, as ``undo()`` undoes.
    @MainActor
    func redo() {
        followAppWriteInHistory()
        if let undoManager {
            _ = UndoCommand.redo.perform(on: undoManager)
        } else {
            _ = redoOwnStep(mark: nil)
        }
    }

    /// Restores `state`, as an undo or a redo does.
    private func restore(_ state: (text: String, caret: Int)) {
        resetSuggestionNavigation()
        // As the editor's: the view follows the caret to what was restored.
        isWheelScrolled = false
        write(state.text)
        cursorPosition = Self.characterOffset(ofUTF8: state.caret, in: state.text)
        clearSelection()
    }
}

// MARK: - AppUndoableText

extension TextFieldHandler: AppUndoableText {
    func undoOwnStep(mark: TextUndoMark?) -> Bool {
        // No forgetting of registered steps here: this runs inside the undo
        // manager's own undo, and `NSUndoManager` left an emptied step
        // behind for good when a handler took others out (measured on macOS
        // 15). A replacement is normally seen at the render before this runs;
        // one made in the same burst of input is seen here, has nothing to
        // undo, and the steps it drops leave the manager at the next frame.
        undoHistory.followAppWrite(to: text.wrappedValue)
        guard let previous = undoHistory.undo(from: (text.wrappedValue, caretByte), mark: mark) else {
            return false
        }
        restore((previous.text, previous.caret))
        return true
    }

    func redoOwnStep(mark: TextUndoMark?) -> Bool {
        undoHistory.followAppWrite(to: text.wrappedValue)
        guard let next = undoHistory.redo(from: (text.wrappedValue, caretByte), mark: mark) else {
            return false
        }
        restore((next.text, next.caret))
        return true
    }
}
