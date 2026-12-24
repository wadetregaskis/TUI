//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+Selection.swift
//
//  A text editor's selection: the cursor as a position, the selected span,
//  and selecting, clearing and deleting it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Selection

/// A normalized selection span: `start` is at or before `end`.
typealias SelectionSpan = (start: TextEditorPosition, end: TextEditorPosition)

extension TextEditorHandler {
    /// The cursor as a position value.
    var cursor: TextEditorPosition {
        get { TextEditorPosition(line: cursorLine, column: cursorColumn) }
        set {
            cursorLine = newValue.line
            cursorColumn = newValue.column
        }
    }

    /// The normalized selection span (start ≤ end), or nil when empty.
    var selectionRange: SelectionSpan? {
        guard let anchor = selectionAnchor, anchor != cursor else { return nil }
        return anchor < cursor ? (anchor, cursor) : (cursor, anchor)
    }

    /// Selects the whole document — Option-Ctrl-A.
    ///
    /// The empty guard mirrors `TextFieldHandler.selectAll()`, and it is
    /// load-bearing rather than tidy: `normalizeStaleState()` drops any anchor
    /// that sits on the cursor, so selecting "all" of an empty document would
    /// leave a phantom anchor behind for the next keystroke to trip over.
    func selectAll() {
        let lines = readLines()
        guard !(lines.count == 1 && lines[0].isEmpty) else { return }
        block = nil
        selectionAnchor = TextEditorPosition(line: 0, column: 0)
        cursorLine = lines.count - 1
        cursorColumn = lines[cursorLine].count
        syncDesiredColumn(EditedLines(lines))
    }

    /// Drops the selection, and a block, without moving the cursor.
    func clearSelection() {
        selectionAnchor = nil
        block = nil
    }

    /// Carries out `act`, which handles `event` at the caret, with the
    /// selection and any block dropped, and puts them back where the key did
    /// nothing with them: one the editor passes on — F10, which opens the menu
    /// bar, Escape, Tab, a chord bound to nothing — or an editing command with
    /// nothing to do, as Ctrl-Y with nothing killed. An `NSTextView`'s
    /// selection stays through those too: only a command that moves or edits
    /// touches it. A motion drops it even where the caret has nowhere to go.
    ///
    /// - Returns: What `act` returns: whether the key was the editor's.
    func droppingSelection(for event: KeyEvent, _ act: () -> Bool) -> Bool {
        guard selectionAnchor != nil || block != nil else { return act() }
        let kept = (anchor: selectionAnchor, block: block)
        let before = (text: text.storage, caret: cursor)
        clearSelection()
        let handled = act()
        let editsNothing =
            editingCommand(for: event)?.editsAtCaret == true && cursor == before.caret
            && text.storage.hasSameBytes(as: before.text)
        if !handled || editsNothing { (selectionAnchor, block) = kept }
        return handled
    }

    /// Anchors a selection at `start` — a drag's press (``pressAnchor``) — or
    /// at the cursor if none exists (drag / Shift-click), leaving an existing
    /// anchor in place.
    func startOrExtendSelection(from start: TextEditorPosition? = nil) {
        guard selectionAnchor == nil else { return }
        guard let start else {
            selectionAnchor = cursor
            return
        }
        let lines = readLines()
        let line = min(max(0, start.line), lines.count - 1)
        selectionAnchor = TextEditorPosition(line: line, column: min(max(0, start.column), lines[line].count))
    }

    /// Positions the cursor at a clicked point, clamped into the text. Used by
    /// the mouse handler; leaves any selection anchor untouched (so a drag
    /// extends from it).
    func moveCursor(toLine line: Int, column: Int) {
        let lines = readLines()
        cursorLine = min(max(0, line), lines.count - 1)
        cursorColumn = min(max(0, column), lines[cursorLine].count)
        // Vertical motion after a click should keep the clicked column, so sync
        // the preferred column like the keyboard motion methods do.
        syncDesiredColumn()
    }

    /// The selected column range within `lineIndex` (whose length is
    /// `lineLength`), or nil if the line carries no selection. Interior lines of
    /// a multi-line selection return their whole width.
    func selectedColumns(inLine lineIndex: Int, lineLength: Int) -> Range<Int>? {
        guard let span = textDrag?.span ?? selectionRange, lineIndex >= span.start.line, lineIndex <= span.end.line
        else { return nil }
        let lo = lineIndex == span.start.line ? span.start.column : 0
        let hi = lineIndex == span.end.line ? span.end.column : lineLength
        let clampedLo = max(0, min(lo, lineLength))
        let clampedHi = max(0, min(hi, lineLength))
        return clampedLo < clampedHi ? clampedLo..<clampedHi : nil
    }

    /// `span` clamped into `lines`: each end on a real line, at a real column.
    /// A corrupt span's clamped columns can come out inverted on one line;
    /// the callers order them.
    func clamped(_ span: SelectionSpan, in lines: EditorLines) -> SelectionSpan {
        let startLine = min(max(0, span.start.line), lines.count - 1)
        let endLine = min(max(0, span.end.line), lines.count - 1)
        return (
            TextEditorPosition(
                line: startLine, column: min(max(0, span.start.column), lines[startLine].count)),
            TextEditorPosition(
                line: endLine, column: min(max(0, span.end.column), lines[endLine].count))
        )
    }

    /// Removes the selected text, placing the cursor at the span's start and
    /// clearing the selection.
    func deleteSelection(_ span: SelectionSpan) { remove(removal(of: span)) }

    /// The removal of `span`'s text.
    func removal(of span: SelectionSpan) -> TextEditorRemoval {
        let (start, end) = clamped(span, in: readLines())
        // The per-line clamps can invert a corrupt span's columns once its
        // lines collapse together; an inverted range must not trap.
        let removed =
            start.line == end.line
            ? TextEditorReplacement(
                line: start.line, columns: min(start.column, end.column)..<max(start.column, end.column))
            : TextEditorReplacement(from: start, to: end)
        return TextEditorRemoval(replacements: [removed], caret: start)
    }

    /// Makes `removal`, puts the caret where it says, and drops the selection.
    func remove(_ removal: TextEditorRemoval) {
        writeReplacing(removal.replacements) { lines in
            cursor = removal.caret
            // NOT `desiredColumn = cursorColumn`: that is a character index, and
            // the field is DISPLAY space. On a prefix holding a tab or a wide
            // character the two differ, so Backspace over a drag selection and
            // then Down / Page Down read the index as a screen column — "\tabc"
            // minus "ab" left the caret on screen column 4 and sent Down to
            // column 1. `lines` is already the text without what was removed.
            clearSelection()
            syncDesiredColumn(lines)
        }
    }

    /// If `event` is a text edit (including Option-Tab, Option-Return, and
    /// Control-Return), replaces the selection, whose removal is `removal`,
    /// with it and returns true; returns nil for any other key so the caller
    /// clears the selection and handles the key normally.
    func replace(_ removal: TextEditorRemoval, with event: KeyEvent) -> Bool? {
        if event.alt, !event.ctrl {
            switch event.key {
            case .tab: insert("\t", over: removal)
            case .enter: insertNewline(over: removal)
            default: return nil
            }
            return true
        }
        if event.ctrl, !event.alt, case .enter = event.key {
            insertNewline(over: removal)
            return true
        }
        guard !event.ctrl, !event.alt else { return nil }
        return replace(removal, with: event.key)
    }

    /// If `key` is a text edit, replaces the selection, whose removal is
    /// `removal`, with it and returns true; returns nil for any other key so
    /// the caller clears the selection and handles the key normally.
    func replace(_ removal: TextEditorRemoval, with key: Key) -> Bool? {
        switch key {
        case .backspace, .delete:
            remove(removal)
        case .character(let character) where character.isTypedText:
            insert(String(character), over: removal)
        case .space:
            insert(" ", over: removal)
        case .enter:
            insertNewline(over: removal)
        case .paste(let string):
            guard Self.hasInsertableText(string) else { return true }
            insert(string, over: removal)
        default:
            return nil
        }
        return true
    }
}
