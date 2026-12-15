//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollableOffsetState+DragKeys.swift
//
//  The keys that scroll the view under a drag: the drag session's and a
//  list's reorder share them, so the two can never disagree.
//
//  Created by Wade Tregaskis
//  License: MIT

extension ScrollableOffsetState {
    /// Scrolls this view for a navigation key pressed during a drag: Up and
    /// Down by `step`, Page Up and Page Down by a screenful
    /// (``pageDistance``), Home and End to the ends. Returns `false`, and
    /// scrolls nothing, for any other key.
    ///
    /// Pages are re-based on what this view DREW (``pageDelta(_:)``), not on
    /// where its offset stands: near the top edge a viewport at offset 1 draws
    /// from 0, and mid-drag that duplicate is reachable (Home leaves you on 0,
    /// Page Up on 1), so one Page Down from two identical-looking screens used
    /// to go two rows or three. The steps must NOT be re-based: stepping is
    /// how the offset gets past the duplicate at all.
    package func scrollForDragKey(_ key: Key, step: Int) -> Bool {
        switch key {
        case .up: scrollFine(by: -step)
        case .down: scrollFine(by: step)
        case .pageUp: scrollFine(by: pageDelta(-pageDistance))
        case .pageDown: scrollFine(by: pageDelta(pageDistance))
        case .home: scrollToOffset(0)
        case .end: scrollToOffset(settledMaxOffset)
        default: return false
        }
        releaseAnchorOnUserScroll()
        return true
    }
}
