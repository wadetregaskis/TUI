//  🖥️ TUI — A Terminal UI framework for Swift
//  Table+DividerEdge.swift
//
//  What a table draws along its edge that a split view's divider beside it can
//  be: its border, or its column header.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// The owner's request C1 (2026-12-08), HEADER-EDGE: a split's divider above a
// table costs no row.
extension FrameBuffer {
    /// Marks this buffer, a table as drawn in `context`, with what a split
    /// view's divider beside it can be (``FrameBuffer/markDividerEdge(_:)``).
    ///
    /// A bordered table draws a box round its header and rows, so a divider
    /// beside it is the box's edge. An inset or surface table's first row is
    /// its column header, so a divider above it is that row: dragged up or
    /// down, it moves the divider, and clicked, or dragged along, it is the
    /// header still. A table whose headers are hidden, or drawn in a style of
    /// the app's own, is neither: the divider is a rule of its own. Nor is a
    /// table in a scroll view's content, whose first line on screen is
    /// wherever the scroll view has got to.
    @MainActor mutating func markDividerEdge(ofTableIn context: RenderContext) {
        guard !context.isMeasuring, context.scrollContentOriginDepth == 0 else { return }
        let environment = context.environment
        switch environment.tableStyle.builtInChrome {
        case .bordered: markDividerEdge(.box)
        case .inset, .surface:
            if environment.tableColumnHeadersVisibility != .hidden { markDividerEdge(.headerRow) }
        case nil: break
        }
    }
}
