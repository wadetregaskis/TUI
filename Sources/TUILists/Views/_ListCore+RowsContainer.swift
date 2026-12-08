//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+RowsContainer.swift
//
//  The rows' `containerRelativeFrame` container, published by every walk of
//  the rows, so a measure's rows sit as deep as the drawing's.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension _ListCore {
    // ANYVIEW-FLIP (2026-12-05): the widest-row walk now publishes too.
    /// `rowContext` with the rows' `containerRelativeFrame` container
    /// published: `width`, the width a row gets, and `listHeight` less the
    /// list's border.
    ///
    /// Asked by every walk of the rows: the drawing's (``renderFrame(context:pulled:redraw:)``),
    /// which notes it, and each measure's — the widest row a hugging list
    /// answers, its re-check, a pulled list's lines — which sets it without
    /// noting it (`noting` false), as a scroll view's measure publishes its
    /// viewport: a pulled list's lines are read on a drawing walk too, at a
    /// height of their own, and only the drawing's size is the one to note. A
    /// publication is an environment application, so it is the rows' depth
    /// (`RenderContext.environmentApplicationDepth`) as much as their
    /// container: the depth the slots and erased views below are noted at,
    /// which is the same on every walk only if every walk publishes. The
    /// widest-row walk did not, and measured the rows one shallower than the
    /// drawing drew them: a tab view sidebar's collapsible section header,
    /// whose label is erased twice (an `AnyView` of an `AnyView` of its
    /// `Text`), noted `Text` there at the place where the drawing's outer
    /// `AnyView` noted `AnyView`, and whichever walk came first in a pass
    /// changed the type the other had left, which cleared the list's kept
    /// widest row.
    static func publishingRowsContainer(
        _ rowContext: RenderContext, width: Int, listHeight: Int, noting: Bool
    ) -> RenderContext {
        let borderOverhead = rowContext.environment.listStyle.showsBorder ? 2 : 0
        return rowContext.publishingContainerSize(
            CellSize(width: width, height: max(0, listHeight - borderOverhead)), noting: noting)
    }
}
