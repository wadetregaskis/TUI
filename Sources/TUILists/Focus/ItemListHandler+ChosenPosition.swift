//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+ChosenPosition.swift
//
//  A list's or table's position across a resize (`Documentation/Layout and
//  scrolling/Scroll anchoring.md` §6): the rows the person scrolled to are
//  kept apart from the rows a size forced — the clamp of a taller viewport,
//  the reveal that keeps the focused row on a shorter one — and come back when
//  there is room for them.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// What a list or table lays a frame out from, and what tells that the person
/// moved it: the top row and the lines of it scrolled off, and the cursor's
/// row, which an arrow moves without scrolling. Rows, not lines, so a width
/// that wraps them differently still comes back to the same row.
struct ListScrollChoice: Equatable {
    var offset: Int
    var topClip: Int
    var cursor: Int
}

extension ItemListHandler {
    /// The position as it stands.
    var scrollChoice: ListScrollChoice {
        ListScrollChoice(offset: scrollOffset, topClip: scrollTopClipLines, cursor: focusedIndex)
    }

    /// Starts a frame laid out `width` cells wide from the rows the person
    /// chose, where a size forced others on an earlier frame and this one is
    /// at a new size (``ChosenPosition``).
    ///
    /// Only for a list that keeps its window (``ScrollAnchorMode/window``): a
    /// list following its tail, held at its top or holding a row keeps those
    /// rules, and what they leave is its position.
    ///
    /// - Returns: Whether this frame keeps the focused row in view
    ///   (``settleChosenPosition(revealingFocus:)``): it is laid out at a new
    ///   size, under the window rule.
    func resumeChosenPosition(width: Int) -> Bool {
        let current = scrollChoice
        let start = chosenPosition.position(at: CellSize(width: width, height: contentHeight ?? 0), from: current)
        // Nothing held and no new size, which is every frame of a list nobody
        // resized: the rules below are not asked.
        guard chosenPosition.chosen != nil || chosenPosition.isResized else { return false }
        let declared = ScrollAnchorMode.governing(
            opening: declaredOpeningAnchorMode, standing: declaredAnchorMode, hasOpened: hasOpened)
        let mode = ScrollAnchorMode.effective(boundAnchor: anchorPositionBinding?.wrappedValue, declared: declared)
        guard mode == .window else {
            chosenPosition.forget()
            return false
        }
        if start != current { (scrollOffset, scrollTopClipLines) = (start.offset, start.topClip) }
        return chosenPosition.isResized
    }

    // Owner's ruling RESIZE-FOCUS (a), 2026-12-01: reveal the focused row on a
    // resize; recorded as R17 in `Documentation/SwiftUI parity/Deliberate
    // deviations from SwiftUI.md`.
    /// Keeps the focused row in view on a frame laid out at a new size, and
    /// records where the frame's clamps and reveals left the position.
    ///
    /// The reveal is a deliberate difference from AppKit, whose table does not
    /// scroll to its selected row when its window is resized. Only for a list
    /// that holds the focus, and a forced scroll, which a larger size undoes.
    func settleChosenPosition(revealingFocus: Bool) {
        if revealingFocus, isFocusEngaged, !cursorIsUnplaced, itemCount > 0 { ensureFocusedItemVisible() }
        chosenPosition.settle(scrollChoice)
    }
}
