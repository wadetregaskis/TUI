//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+TallRow.swift
//
//  The keys in a row taller than the list. The arrows and the page keys move
//  the cursor a row at a time, and the reveal that follows shows a row from
//  its first line, or lands the next one against the bottom edge: of a row of
//  thirty lines in a list of ten, the keys showed the first ten and the last
//  few, and the lines between at no press. So while part of the cursor's row
//  is out of sight in the direction of a key, the key scrolls the list
//  within the row, by a line or a page as a scroll view's keys scroll its
//  content, and moves the cursor on only from the row's end.
//
//  Under whole-row steps (`.viewAligned`) a step is a row and cannot stop
//  inside one, so these do nothing there.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension ItemListHandler {
    /// Whether the cursor's row is taller than the lines the rows get, so
    /// that no position of the viewport shows it whole.
    var cursorRowIsTallerThanTheRows: Bool {
        guard let rowHeight, contentHeight != nil, focusedIndex >= 0, focusedIndex < itemCount else { return false }
        return rowHeight(focusedIndex) > rowLineBudget
    }

    /// How many lines of the cursor's row are out of sight above the rows'
    /// lines and below them, for a row taller than those lines that the
    /// viewport is in; `nil` for any other row, with no cursor placed, with
    /// a row in hand, and under whole-row steps.
    func tallCursorRowHiddenLines() -> (above: Int, below: Int)? {
        guard scrollStepUnit == .line, isScrollEnabled, reorder == nil, !cursorIsUnplaced,
            let rowHeight, cursorRowIsTallerThanTheRows, focusedIndex >= scrollOffset
        else { return nil }
        let budget = rowLineBudget
        // Where the cursor's row starts, in lines from the first one drawn.
        var top = -scrollTopClipLines
        var row = scrollOffset
        while row < focusedIndex {
            top += max(1, rowHeight(row))
            row += 1
            // Wholly below the rows drawn: the reveal's to bring into sight.
            if top >= budget { return nil }
        }
        let height = rowHeight(focusedIndex)
        let end: Int = top + height
        return (max(0, -top), max(0, end - budget))
    }

    /// Scrolls the list by `lines` (down when positive) within the cursor's
    /// row, where that row is taller than the list and has lines out of sight
    /// that way: no further than its last line, or its first. Reports whether
    /// it scrolled, which is whether the key is spent.
    func scrollWithinTallCursorRow(by lines: Int) -> Bool {
        guard lines != 0, let hidden = tallCursorRowHiddenLines() else { return false }
        let step = lines > 0 ? min(lines, hidden.below) : -min(-lines, hidden.above)
        guard step != 0 else { return false }
        interruptGlide()
        clearOverscroll()
        guard scrollFine(by: step) else { return false }
        releaseAnchorOnUserScroll()
        return true
    }

    /// An arrow key's step: a row, and wrapping, or accelerated (Shift) the
    /// multiplier's rows, clamped at the ends. A plain one is a line of the
    /// cursor's row first, where that row is taller than the list and has
    /// lines out of sight that way.
    func stepCursor(down: Bool, accelerated: Bool) {
        let direction = down ? 1 : -1
        if !accelerated, scrollWithinTallCursorRow(by: direction) { return }
        let cursor = focusedIndex
        if accelerated {
            moveFocus(by: direction * max(1, shiftStepMultiplier), wrap: false)
        } else {
            moveFocus(by: direction, wrap: true)
        }
        revealTallCursorRow(enteredFrom: cursor, movingDown: down)
    }

    /// Shows the end the cursor came in by of a row taller than the list: its
    /// first lines when a key moved the cursor down onto it, its last when up,
    /// so that the keys that follow (``scrollWithinTallCursorRow(by:)``) read
    /// on through it the way the cursor was going. The reveal alone shows
    /// such a row from its first line, or leaves the viewport where it stood
    /// in it.
    func revealTallCursorRow(enteredFrom cursor: Int, movingDown: Bool) {
        guard focusedIndex != cursor, scrollStepUnit == .line, isScrollEnabled, let rowHeight,
            cursorRowIsTallerThanTheRows
        else { return }
        let height = rowHeight(focusedIndex)
        scrollOffset = focusedIndex
        scrollTopClipLines = movingDown ? 0 : max(0, height - rowLineBudget)
    }

    /// A page key's move of the cursor, by `rows` (down when positive): to
    /// the first row on the way that is taller than the list, where there is
    /// one, so that a page does not pass over lines no page has shown.
    func pageCursor(by rows: Int) {
        let cursor = focusedIndex
        moveFocus(by: pageRows(rows), wrap: false)
        revealTallCursorRow(enteredFrom: cursor, movingDown: rows > 0)
    }

    /// `rows`, cut short at the first row past the cursor that is taller
    /// than the rows' lines. Reads the height of each row on the way, which
    /// are the rows the page is about to draw.
    private func pageRows(_ rows: Int) -> Int {
        guard scrollStepUnit == .line, isScrollEnabled, let rowHeight, contentHeight != nil, rows != 0
        else { return rows }
        let budget = rowLineBudget
        let step = rows > 0 ? 1 : -1
        var passed = 0
        var row = focusedIndex + step
        while passed < abs(rows), row >= 0, row < itemCount {
            passed += 1
            if rowHeight(row) > budget { return passed * step }
            row += step
        }
        return rows
    }
}
