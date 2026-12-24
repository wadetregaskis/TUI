//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+Clipboard.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Command-Key Stand-Ins

extension TextEditorHandler {
    /// The Command-key stand-in `event` is: copy, cut, paste, undo, redo and
    /// Ctrl-U's kill to the start of the line. Read before anything else, and
    /// in particular before a selection is dropped, because copy, cut and
    /// paste act on it.
    ///
    /// Ctrl-V pastes here as it does in a field, the stand-in for ⌘V. It was
    /// the Emacs page down, the one Emacs chord an editor kept over a field's
    /// meaning, so the editor was the one text control in which Ctrl-V did
    /// not paste; Page Down still pages, and no other chord was a convention
    /// to move page down to. Ctrl-U kills to the start of the caret's line,
    /// as it does at a shell prompt: it once erased a whole field and was not
    /// bound here, since one chord erasing a whole document is a different
    /// thing, but the line is the terminal's meaning in both.
    func standInCommand(for event: KeyEvent) -> StandInEditingCommand? {
        guard event.ctrl, case .character(let character) = event.key else { return nil }
        return StandInEditingCommand(control: character, shift: event.shift)
    }

    /// Whether ``insert(_:)`` keeps `character`: a line break of any kind, a
    /// tab, or a character with no control scalar (category Cc) in it.
    nonisolated static func isInsertable(_ character: Character) -> Bool {
        if character == "\r\n" || character == "\r" || character == "\n" || character == "\t" { return true }
        return !character.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }

    /// Whether ``insert(_:)`` would insert anything of `string`: a paste of
    /// nothing else, all control characters or empty, must not take the
    /// selection it lands on. Stops at the first character it keeps.
    nonisolated static func hasInsertableText(_ string: String) -> Bool {
        string.contains(where: isInsertable)
    }

    /// Carries out copy, cut, paste or Ctrl-U's kill, and returns whether the
    /// editor took the key.
    ///
    /// Copy and cut act on the selection, and with nothing selected they decline, as a
    /// field's do, so the chord goes on to the app: to its ⌘C or ⌘X, which
    /// arrive as these chords, or to `QuitShortcut.ctrlC`. Undo never gets
    /// here: it is not an edit to record, so the key handling takes it first,
    /// and it always takes the key, since an unclaimed Ctrl-Z reaches layer 4,
    /// which suspends the app.
    func perform(_ command: StandInEditingCommand) -> Bool {
        switch command {
        case .copy, .cut:
            // Hidden text is neither copied nor cut (``isSecure``): the key is
            // taken, as a secure field takes it, and nothing happens.
            if isSecure { return block != nil || selectionRange != nil }
            if let block {
                clipboard.write(blockText(block), representations: blockRepresentations(block))
                if command == .cut { deleteBlock(block) }
                return true
            }
            guard let span = selectionRange else { return false }
            clipboard.write(selectedText(span), representations: selectedRepresentations(span))
            if command == .cut {
                deleteSelection(span)
            }
            return true
        case .paste:
            // Over the selection, as a typed key goes; the clipboard's line
            // breaks kept, as the terminal's own paste keeps them. What the
            // content type turns away is dropped first, and a paste with
            // nothing left, or nothing but control characters, leaves the
            // selection be.
            guard let pasted = clipboard.read(), Self.hasInsertableText(pasted), let kept = admitted(pasted),
                Self.hasInsertableText(kept)
            else { return true }
            insert(kept, over: selectionRange.map { removal(of: $0) } ?? block.map { removal(of: $0) })
            return true
        case .killToStartOfLine:
            // At the caret, as Ctrl-K kills: the selection goes first.
            killToStartOfLine()
            return true
        case .killWordBackward:
            killWordBackward()
            return true
        case .undo, .redo:
            return false
        }
    }

    /// Ctrl-U: kills from the start of the line to the cursor into the kill
    /// ring, as Ctrl-K kills the rest of it. The line is the logical one, its
    /// wrapped rows and all; at its start there is nothing to kill, and Ctrl-U
    /// never takes the line break before it, as readline's never reaches past
    /// the line it is on.
    func killToStartOfLine() {
        // Nothing to kill leaves the selection too.
        guard cursorColumn > 0 else { return }
        clearSelection()
        if !isSecure { killRing = readLines()[cursorLine].string(in: 0..<cursorColumn) }
        let end = cursorColumn
        cursorColumn = 0
        writeReplacing([TextEditorReplacement(line: cursorLine, columns: 0..<end)])
        syncDesiredColumn()
    }

    /// Ctrl-W: kills the word before the cursor into the kill ring
    /// (``StandInEditingCommand/wordRuboutStart(in:before:lineStart:)``),
    /// staying on the cursor's line as Ctrl-U does.
    func killWordBackward() {
        let lines = readLines()
        // Hidden text's "word" is one character, and none of it is kept.
        let start =
            isSecure
            ? max(0, cursorColumn - 1)
            : StandInEditingCommand.wordRuboutStart(in: lines[cursorLine], before: cursorColumn)
        guard start < cursorColumn else { return }
        clearSelection()
        if !isSecure { killRing = lines[cursorLine].string(in: start..<cursorColumn) }
        let end = cursorColumn
        cursorColumn = start
        writeReplacing([TextEditorReplacement(line: cursorLine, columns: start..<end)])
        syncDesiredColumn()
    }

    /// Ctrl-Z, the stand-in for ⌘Z: undoes the app's newest step where there
    /// is an app — the editor's last edit, unless the app registered something
    /// since — and otherwise puts the text back as it was before the newest
    /// edit, with the cursor where it was, and drops the selection. With
    /// nothing to undo it does nothing, and the key is still the editor's.
    @MainActor
    func undo() {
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
        if let undoManager {
            _ = UndoCommand.redo.perform(on: undoManager)
        } else {
            _ = redoOwnStep(mark: nil)
        }
    }

    /// Follows the write the app has made to the text since the editor last
    /// wrote it, if it has (``TextUndoHistory/followAppWrite(to:drawnInPass:preserving:in:caret:)``:
    /// folded into the typing, a barrier, a step of the app's own, or moved
    /// around), and takes out of the app's undo manager the steps the history
    /// let go of.
    ///
    /// The editor's render calls this every frame, after carrying the caret
    /// through the edit, as a field's does (see
    /// `TextFieldHandler.followAppWriteInHistory(drawnInPass:under:)`). A
    /// document loaded into the same editor is a barrier, and takes the
    /// editor's steps out of the manager before the next key.
    @MainActor
    func followAppWriteInHistory(drawnInPass pass: UInt32? = nil, under transaction: Transaction? = nil) {
        guard !isWriting else { return }
        undoHistory.followAppWrite(
            to: undoText, drawnInPass: pass, preserving: transaction?.preservesTextUndo == true,
            in: undoManager, caret: self.caretByte)
        forgetDroppedSteps()
    }

    /// The caret as a byte of the text, as the undo history keeps it. Off the
    /// screen, where the editor has let go of its layout and draws no caret,
    /// the start: an undo there sets none (``restore(_:)``).
    var caretByte: Int {
        isOffScreen ? 0 : layout().utf8Offset(of: cursor)
    }

    /// Takes the steps of the states the history let go of out of the app's
    /// undo manager, so it never offers an undo that does nothing.
    @MainActor
    func forgetDroppedSteps() {
        let dropped = undoHistory.takeDroppedMarks()
        if let undoManager { TextUndoBridge.forget(dropped, on: undoManager) }
    }

    /// Runs `edit`, and if it changed the text, records the text and caret as
    /// they were before it as one step to take back. Compared after the fact
    /// rather than pushed by each edit, because an edit can write more than
    /// once (typing over a selection deletes, then inserts) and is still one
    /// step to take back.
    ///
    /// - Parameters:
    ///   - typing: Whether the edit is typing (``isTyping(_:)``): what it
    ///     leaves may be continued by the next typed key's.
    ///   - continuingTyping: Whether it is typing with no selection, which
    ///     continues the undo step of the typing before it when made where
    ///     that left the caret
    ///     (``TextUndoHistory/record(text:caret:continuingTyping:canReuseLastStep:)``).
    /// - Returns: What `edit` returns.
    @MainActor
    func recordingUndoStep(typing: Bool = false, continuingTyping: Bool = false, _ edit: () -> Bool) -> Bool {
        followAppWriteInHistory()
        let textBefore = text.storage
        let undoBefore = attributedSource.map { EditorUndoText.attributed($0.value) } ?? EditorUndoText(textBefore)
        let caretBefore = caretByte
        let handled = edit()
        if !refusedWrite { followAppEdit() }
        if !text.storage.hasSameBytes(as: textBefore) {
            if continuingTyping { undoHistory.endTypingRun(unlessNewestIn: undoManager) }
            let canReuse = undoHistory.lastStepIsNewest(in: undoManager)
            if let mark = undoHistory.record(
                text: undoBefore, caret: caretBefore, continuingTyping: continuingTyping, canReuseLastStep: canReuse),
                let undoManager
            {
                TextUndoBridge.registerEdit(of: self, mark: mark, on: undoManager)
            }
            if typing { undoHistory.noteTyped(text: undoText, caret: caretByte) }
        }
        forgetDroppedSteps()
        return handled
    }

    // Spliced since H-87; before, every undo was written whole.
    /// Restores `state`, as an undo or a redo does: the text alone, off the
    /// screen, where no caret is drawn.
    ///
    /// A `String`'s text is the step's edit spliced into the layout, as a
    /// key's edit is (``writeStep(_:leaving:)``), so it costs the lines the
    /// step changed: written whole, the next frame would lay the whole
    /// document out and wrap it again. Written whole
    /// still where it cannot be spliced — no layout kept of the text, or line
    /// breaks of more than one kind — and an `AttributedString`'s, whose step
    /// keeps the value whole.
    private func restore(_ state: (text: EditorUndoText, caret: Int, edit: EditorUndoEdit)) {
        switch state.text {
        case .plain(let text):
            let spliced = if case .plain(let step) = state.edit { writeStep(step, leaving: .string(text)) } else { false }
            if !spliced { write(.string(text)) }
        case .buffer(let text):
            let spliced = if case .plain(let step) = state.edit { writeStep(step, leaving: .buffer(text)) } else { false }
            if !spliced { write(.buffer(text)) }
        // The value the step kept, its attributes with it.
        case .attributed(let value):
            attributedSource?.stageWhole(value)
            write(.string(AttributedTextSource.characters(of: value)))
        }
        guard !isOffScreen else { return }
        // An undo from the status bar or a button of the app's is no key of
        // the editor's: the view follows the caret to what it restored.
        isWheelScrolled = false
        clearSelection()
        cursor = layout().positions(ofUTF8: [state.caret])[0]
        clampCursor()
        syncDesiredColumn()
    }
}

// MARK: - AppUndoableText

extension TextEditorHandler: AppUndoableText {
    /// An editor's steps keep it, so they outlive it on the screen
    /// (``storageDidDrop()``).
    var stepsKeepControl: Bool { true }

    func undoOwnStep(mark: TextUndoMark?) -> Bool {
        // Runs inside the undo manager's own undo, so the history is carried
        // through an app's edit here without touching the manager (see
        // `TextFieldHandler.undoOwnStep`); the steps it drops leave the
        // manager at the next frame.
        undoHistory.followAppWrite(to: undoText)
        guard let previous = undoHistory.undo(from: (undoText, caretByte), mark: mark) else { return false }
        restore(previous)
        return true
    }

    func redoOwnStep(mark: TextUndoMark?) -> Bool {
        undoHistory.followAppWrite(to: undoText)
        guard let next = undoHistory.redo(from: (undoText, caretByte), mark: mark) else { return false }
        restore(next)
        return true
    }
}

// MARK: - Off the screen

extension TextEditorHandler: OffScreenUndoKeeping {
    /// Carries the history through the app's edit of the text, and takes the
    /// steps it reached out of the app's undo manager, where the newest of them
    /// — the next undo or redo — would find the text edited since the editor
    /// last wrote it: the app loaded another text into the binding. Not
    /// otherwise: an older step's text may come back, the steps registered
    /// since undone. So the manager offers no step that does nothing, as it
    /// does not for an editor on the screen (``followAppWriteInHistory(drawnInPass:under:)``).
    ///
    /// - Returns: Whether it has steps to keep: none once it has forgotten them,
    ///   or is drawn again.
    func keepsStepsOffScreen() -> Bool {
        guard isOffScreen, let undoManager else { return false }
        let (undo, redo) = undoHistory.newestMarks
        let isNext =
            undo.map { TextUndoBridge.isNewestStep($0, on: undoManager) } == true
            || redo.map { TextUndoBridge.isNewestRedo($0, on: undoManager) } == true
        if isNext, undoHistory.followAppWrite(to: undoText) { forgetDroppedSteps() }
        return !undoHistory.allMarks.isEmpty
    }
}

extension TextEditorHandler {

    /// The text `span` covers, its lines joined by line breaks.
    func selectedText(_ span: SelectionSpan) -> String {
        let lines = readLines()
        let (start, end) = clamped(span, in: lines)
        if start.line == end.line {
            let line = lines[start.line]
            return line.string(in: min(start.column, end.column)..<max(start.column, end.column))
        }
        var parts = [lines[start.line].string(in: start.column..<lines[start.line].count)]
        parts += lines[(start.line + 1)..<end.line].map(\.string)
        parts.append(lines[end.line].string(in: 0..<end.column))
        return parts.joined(separator: "\n")
    }
}

// MARK: - The context menu

extension TextEditorHandler: TextEditingMenuHandler {
    var menuCanCopy: Bool { !isSecure && (selectionRange != nil || block?.columns.isEmpty == false) }

    var menuCanYank: Bool { !killRing.isEmpty }

    /// Carries out a context-menu command as its key does: an edit is one
    /// step to take back (``recordingUndoStep(_:)``), and the selection is
    /// published after. Yank drops the selection first and inserts at the
    /// caret, as Ctrl-Y does here.
    func performMenuCommand(_ command: TextEditingMenuCommand) {
        defer { publishSelection() }
        defer { forgetMovedRowEdgeHead() }
        // LIFO `defer` order restores cursor/selection before publishing.
        let saved = watchForRefusedWrite()
        defer { restoreCaretIfRefused(saved) }
        normalizeStaleState()
        followAppWriteInHistory()
        // A command that moves the caret shows where it went, as its key does.
        if command != .copy { isWheelScrolled = false }
        _ = recordingUndoStep {
            switch command {
            case .cut: return perform(StandInEditingCommand.cut) && !refusedWrite
            case .copy: return perform(StandInEditingCommand.copy)
            case .paste: return perform(StandInEditingCommand.paste) && !refusedWrite
            case .yank:
                clearSelection()
                yank()
                return !refusedWrite
            case .selectAll:
                selectAll()
                return true
            }
        }
    }
}
