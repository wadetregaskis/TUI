//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+ChosenScroll.swift
//
//  An editor's scroll across a resize (`Documentation/Layout and
//  scrolling/Scroll anchoring.md` §6): where the person left the text is kept
//  apart from where following the caret through a smaller size forced it, and
//  comes back when there is room for it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// What an editor's frame starts its scroll from, and what tells that the
/// person moved it: the top row, as its line, the character the row starts at
/// and its blank rows below — a character, not a row of the line, so a width
/// that wraps the line differently still puts the same text at the top — the
/// sideways column, and the caret and selection, which a key or a click moves.
struct EditorScrollChoice: Equatable {
    var line: Int
    var rowInLine: Int
    var startOfRow: Int
    var blank: Int
    var column: Int
    var cursor: TextEditorPosition
    var anchor: TextEditorPosition?
    var isWheelScrolled: Bool
}

extension TextEditorHandler {
    /// The scroll as it stands: the character the top row starts at is the one
    /// the last frame read (``topRowStart``), at the width that drew the row.
    var scrollChoice: EditorScrollChoice {
        EditorScrollChoice(
            line: scrollLine, rowInLine: scrollRowInLine, startOfRow: topRowStart, blank: scrollBlankRows,
            column: scrollColumn, cursor: cursor, anchor: selectionAnchor, isWheelScrolled: isWheelScrolled)
    }

    /// Starts a frame `width` by `height` from the scroll the person chose,
    /// where a size forced another on an earlier frame and this one is at a
    /// new size (``ChosenPosition``): the chosen top character's row in
    /// `rows`, the rows of this width, or its line where the editor scrolls
    /// sideways.
    func resumeChosenScroll(width: Int, height: Int, in rows: WrappedRows?) {
        let current = scrollChoice
        let start = chosenScroll.position(at: CellSize(width: width, height: height), from: current)
        guard start != current else { return }
        (scrollLine, scrollBlankRows, scrollColumn) = (start.line, start.blank, start.column)
        guard let rows, start.line >= 0, start.line < rows.lines.count else {
            scrollRowInLine = start.rowInLine
            return
        }
        scrollRowInLine = rows.lines[start.line].row(of: start.startOfRow, affinity: .downstream)
    }

    /// Records where following the caret left this frame's scroll, and the
    /// character its top row starts at in `rows`.
    func settleChosenScroll(in rows: WrappedRows?) {
        if let rows, scrollLine >= 0, scrollLine < rows.lines.count {
            let layout = rows.lines[scrollLine]
            topRowStart = layout.firstCaretOffset(
                inRow: min(max(0, scrollRowInLine), layout.rowCount - 1), affinity: .downstream)
        } else {
            topRowStart = 0
        }
        chosenScroll.settle(scrollChoice)
    }
}
