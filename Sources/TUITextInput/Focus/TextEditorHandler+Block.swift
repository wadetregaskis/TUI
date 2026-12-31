//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+Block.swift
//
//  A rectangular selection in a TextEditor — an Option-drag's: the same
//  columns of every row it spans, copied as those columns' text, row by row.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// A rectangular selection in a ``TextEditor``: the columns between two
/// corners, on every row between them.
///
/// In the editor's grid of rows: where it wraps, its rows (`WrappedRows`) and
/// the cells across each; where it scrolls sideways, its lines and their
/// display columns, unscrolled. The corners are between cells, as a caret is:
/// a drag from column 2 to column 5 takes columns 2, 3 and 4.
struct TextEditorBlock: Equatable {
    /// The corner that stays where it is.
    var anchor: CellPoint
    /// The corner the pointer moves.
    var head: CellPoint
    /// Whether Shift was held at the drag's last step: the corners swap roles
    /// each time it goes down or comes up, as a screen selection's do.
    var shiftHeld = false
    /// The moving corner's distance from the pointer, since the last swap.
    var pointerOffset = CellPoint.zero

    /// The rows it spans.
    var rows: ClosedRange<Int> { min(anchor.y, head.y)...max(anchor.y, head.y) }

    /// The columns it takes of each row; empty while both corners are in one
    /// column.
    var columns: Range<Int> { min(anchor.x, head.x)..<max(anchor.x, head.x) }

    /// Moves the moving corner to `point`, swapping corners when Shift has
    /// gone down or come up since the last step, and clamps the row using
    /// `clampRow`. The swap itself moves nothing: the corner the pointer takes
    /// over keeps its distance from it.
    mutating func extend(to point: CellPoint, shift: Bool, clampRow: (Int) -> Int) {
        if shift != shiftHeld {
            shiftHeld = shift
            swap(&anchor, &head)
            pointerOffset = CellPoint(x: head.x - point.x, y: head.y - point.y)
        }
        head = CellPoint(
            x: max(0, point.x + pointerOffset.x),
            y: clampRow(point.y + pointerOffset.y))
    }
}

extension TextEditorHandler {
    /// The grid cell (``TextEditorBlock``) under a point of the editor,
    /// `row` and `column` counted from its top-left on screen.
    func gridPoint(atScreenRow row: Int, column: Int) -> CellPoint {
        if let rows = wrappedRows() {
            return CellPoint(x: max(0, column), y: rows.clampedRow(topRow(in: rows) + row))
        }
        let spaced = sidewaysRows()
        return CellPoint(
            x: max(0, scrollColumn + column), y: min(max(0, sidewaysTopRow(in: spaced) + row), spaced.rowCount - 1))
    }

    /// Starts a block at `point`, a grid cell, in place of any selection.
    func beginBlock(at point: CellPoint, shift: Bool) {
        clearSelection()
        block = TextEditorBlock(anchor: point, head: point, shiftHeld: shift)
    }

    /// Moves the block's moving corner to the grid cell under the pointer,
    /// `point` — swapping which corner that is when Shift has gone down or
    /// come up since the last step. The swap itself moves nothing: the corner
    /// the pointer takes over keeps its distance from it.
    func extendBlock(to point: CellPoint, shift: Bool) {
        guard var current = block else { return }
        current.extend(to: point, shift: shift) { row in
            wrappedRows().map { $0.clampedRow(row) } ?? min(max(0, row), sidewaysRows().rowCount - 1)
        }
        block = current
    }

    /// Ends the drag making the block: one that took no column is a click,
    /// and selects nothing.
    func finishBlock() {
        if block?.columns.isEmpty == true { block = nil }
    }

    /// The cells of grid row `row` the block highlights, or `nil` where it
    /// highlights none.
    func blockCells(onRow row: Int) -> Range<Int>? {
        guard let block, block.rows.contains(row), !block.columns.isEmpty else { return nil }
        return block.columns
    }

    /// The characters of each row `block` spans that start inside its
    /// columns: the row's line, and the character offsets in it.
    func blockSpans(_ block: TextEditorBlock) -> [(line: Int, characters: Range<Int>)] {
        let columns = block.columns
        guard !columns.isEmpty else { return [] }
        if let rows = wrappedRows() {
            return block.rows.compactMap { row in
                // A paragraph's blank rows hold no characters.
                let place = rows.placement(ofRow: row)
                guard rows.contains(row: row), place.blank == 0 else { return nil }
                let (line, rowInLine) = (place.line, place.rowInLine)
                let layout = rows.lines[line]
                // In the grid's columns: after the row's alignment.
                let aligned = alignmentCells(line: line, rowInLine: rowInLine, in: rows)
                return (line, layout.characterRange(inRow: rowInLine, alignedBy: aligned, intersecting: columns))
            }
        }
        let layout = displayLayout()
        let lines = readLines()
        let spaced = sidewaysRows()
        return block.rows.compactMap { row in
            // A paragraph's blank rows hold no characters.
            let (line, blank) = spaced.placement(ofRow: row)
            guard row < spaced.rowCount, blank == 0, line < lines.count else { return nil }
            let characters = lines[line]
            let aligned = alignmentCells(ofLine: line, characters: characters)
            let targetEnd = columns.upperBound - aligned
            guard !columns.isEmpty, targetEnd > 0 else { return (line, 0..<0) }
            let cells = layout.cells(ofLine: line, tabWidth: tabWidth)
            var (index, col) = cells.start(atOrBefore: max(0, columns.lowerBound - aligned))
            var first: Int?
            var last = -1
            while index < characters.count, col < targetEnd {
                if columns.contains(aligned + col) {
                    if first == nil { first = index }
                    last = index
                }
                col = TabLayout.advance(from: col, at: index, of: characters, tabWidth: tabWidth)
                index += 1
            }
            return (line, (first ?? 0)..<(last + 1))
        }
    }

    /// The block's text: each row's characters inside its columns, the rows
    /// joined by line breaks.
    func blockText(_ block: TextEditorBlock) -> String {
        let lines = readLines()
        return blockSpans(block)
            .map { lines[$0.line].string(in: $0.characters) }
            .joined(separator: "\n")
    }

    /// Takes the block's characters out of every row it spans, leaves the
    /// caret where its top-left corner was, and drops it.
    func deleteBlock(_ block: TextEditorBlock) { remove(removal(of: block)) }

    /// The removal of `block`'s characters from every row it spans.
    func removal(of block: TextEditorBlock) -> TextEditorRemoval {
        let spans = blockSpans(block)
        // Last first, so each removal leaves the offsets of the ones still to
        // make where they were: a wrapped line's rows come in order.
        let removed = spans.reversed().filter { !$0.characters.isEmpty }.map {
            TextEditorReplacement(line: $0.line, columns: $0.characters)
        }
        // Nothing before the first row's characters goes, so its first
        // column is the caret's in the text left too.
        let caret = spans.first.map { TextEditorPosition(line: $0.line, column: $0.characters.lowerBound) }
        return TextEditorRemoval(replacements: removed, caret: caret ?? cursor)
    }
}
