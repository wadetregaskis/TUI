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
        let spans = blockSpans(block)
        let caret = spans.first?.lowerBound ?? cursorPosition
        var current = text.wrappedValue
        let offsets = WalkedCharacterOffsets()
        for span in spans.reversed() where !span.isEmpty {
            let start = offsets.index(atOffset: span.lowerBound, in: current)
            let end = offsets.index(atOffset: span.upperBound, in: current)
            current.removeSubrange(start..<end)
        }
        self.block = nil
        selectionAnchor = nil
        if write(current) {
            cursorPosition = min(max(0, caret), text.wrappedValue.count)
        }
    }
}
