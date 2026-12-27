//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldHandler+Block.swift
//
//  Option-drag rectangular block selection in a vertical `TextField`
//  (`axis: .vertical`): the same columns across every spanned row, sharing
//  `TextEditorBlock`'s corner and Shift-swap geometry.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension TextFieldHandler {
    /// Starts a rectangular block at `point` (in the vertical field's wrapped
    /// row/column grid), clearing any existing selection.
    func beginBlock(at point: CellPoint, shift: Bool) {
        clearSelection()
        block = TextEditorBlock(anchor: point, head: point, shiftHeld: shift)
    }

    /// Extends the active block's moving corner to `point`, swapping which
    /// corner moves whenever Shift goes down or comes up during the drag.
    func extendBlock(to point: CellPoint, shift: Bool) {
        guard var current = block else { return }
        if shift != current.shiftHeld {
            current.shiftHeld = shift
            swap(&current.anchor, &current.head)
            current.pointerOffset = CellPoint(x: current.head.x - point.x, y: current.head.y - point.y)
        }
        let lastRow = max(0, (softWrapLayout()?.rows.count ?? 1) - 1)
        current.head = CellPoint(
            x: max(0, point.x + current.pointerOffset.x),
            y: min(max(0, point.y + current.pointerOffset.y), lastRow))
        block = current
    }

    /// Finishes an Option-drag: a zero-width block selects nothing.
    func finishBlock() {
        if block?.columns.isEmpty == true { block = nil }
    }

    /// The character range on each spanned row whose starting display column
    /// falls inside `block.columns`.
    func blockSpans(_ block: TextEditorBlock) -> [Range<Int>] {
        let columns = block.columns
        guard !columns.isEmpty, let layout = softWrapLayout() else { return [] }
        return block.rows.compactMap { row in
            guard row >= 0, row < layout.rows.count else { return nil }
            let span = layout.rows[row]
            let inside = (span.start..<span.end).filter {
                columns.contains(layout.cells(inRow: row, before: $0))
            }
            return (inside.first ?? span.start)..<((inside.last ?? span.start - 1) + 1)
        }
    }

    /// Each spanned row's characters inside `block.columns`, joined by `"\n"`.
    func blockText(_ block: TextEditorBlock) -> String {
        let characters = TextCharacters(text.wrappedValue)
        return blockSpans(block)
            .map { characters.string(in: $0) }
            .joined(separator: "\n")
    }

    /// Removes `block`'s characters from every spanned row under one undo step,
    /// placing the caret where the block's top-left corner sat.
    @MainActor
    func deleteBlock(_ block: TextEditorBlock) {
        pushUndoState()
        deleteBlockWithoutUndo(block)
    }

    /// Removes `block`'s characters without recording an undo step (when the
    /// caller has already pushed undo state, such as `cutSelection`,
    /// `insertCharacter` or `insertText`).
    func deleteBlockWithoutUndo(_ block: TextEditorBlock) {
        let (current, caret) = textRemoving(block)
        if write(current) {
            self.block = nil
            selectionAnchor = nil
            cursorPosition = min(max(0, caret), text.wrappedValue.count)
        }
    }

    /// The text without `block`'s characters, and where its top-left corner
    /// is in it.
    private func textRemoving(_ block: TextEditorBlock) -> (text: String, caret: Int) {
        let spans = blockSpans(block)
        let caret = spans.first?.lowerBound ?? cursorPosition
        var current = text.wrappedValue
        let offsets = WalkedCharacterOffsets()
        for span in spans.reversed() where !span.isEmpty {
            let start = offsets.index(atOffset: span.lowerBound, in: current)
            let end = offsets.index(atOffset: span.upperBound, in: current)
            current.removeSubrange(start..<end)
        }
        return (current, caret)
    }

    /// Puts `inserted` in place of what is selected, or at the caret where
    /// nothing is, and the caret after it.
    ///
    /// One write, never the selection's removal and then the insertion: a
    /// binding that refuses empty text, or a number too short, refused the
    /// text between the two, and the insertion went in beside the text it was
    /// to replace. A binding that refuses the edit leaves the caret and the
    /// selection as they were.
    ///
    /// - Returns: The text written, whether or not the binding took it.
    @discardableResult
    func replaceSelection(with inserted: String) -> String {
        var (updated, caret) = (text.wrappedValue, cursorPosition)
        if let block, !block.columns.isEmpty {
            (updated, caret) = textRemoving(block)
        } else if let range = selectionRange {
            let lower = updated.index(updated.startIndex, offsetBy: min(range.lowerBound, updated.count))
            let upper = updated.index(updated.startIndex, offsetBy: min(range.upperBound, updated.count))
            updated.removeSubrange(lower..<upper)
            caret = range.lowerBound
        }
        let index = updated.index(updated.startIndex, offsetBy: min(max(0, caret), updated.count))
        // Counted, not the caret and as many again: a combining mark, a vowel
        // sign or a skin-tone modifier merges into the character before it.
        let caretAfter = (updated[..<index] + inserted).count
        updated.insert(contentsOf: inserted, at: index)
        if write(updated) {
            clearSelection()
            cursorPosition = caretAfter
        }
        return updated
    }
}
