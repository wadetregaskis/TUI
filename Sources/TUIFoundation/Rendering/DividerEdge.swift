//  🖥️ TUI — A Terminal UI framework for Swift
//  DividerEdge.swift
//
//  What a view draws along its edge that a split view's divider beside it can
//  be — a box's edge, or a header row under a divider above it — marked in the
//  buffer it draws, and read back off a pane's.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// What a pane draws along its edge that a split view's divider beside it can
/// be, costing the divider no cell of its own.
package enum DividerEdge: Equatable {
    /// A box round all it shows: any of its edges is the divider beside it.
    case box

    /// A header row as its first row — a plain table's column titles: the
    /// divider above it is that row.
    case headerRow
}

extension FrameBuffer {
    /// Marks this buffer as one whose edge a split view's divider can be: all
    /// of it a box (``DividerEdge/box``), or its first row a header row
    /// (``DividerEdge/headerRow``).
    ///
    /// The mark is a region that names no handler (``HitTestRegion/HandlerID/boxMark``,
    /// ``HitTestRegion/HandlerID/headerRowMark``), so it goes wherever the
    /// buffer is drawn, as a text's frame does: every view that places the
    /// buffer moves it, a clip trims it. A view of the app's own, an
    /// environment modifier, a frame the buffer fills, leave it where it is; a
    /// padding, or a view drawn above in a stack, move it down. A split view
    /// reads it back off each pane's buffer (``dividerEdge(width:)``)
    /// and takes it only where it still covers the pane's edge.
    package mutating func markDividerEdge(_ edge: DividerEdge) {
        guard width > 0, height > 0 else { return }
        switch edge {
        case .box:
            hitTestRegions.append(
                HitTestRegion(offsetX: 0, offsetY: 0, width: width, height: height, handlerID: .boxMark))
        case .headerRow:
            hitTestRegions.append(
                HitTestRegion(offsetX: 0, offsetY: 0, width: width, height: 1, handlerID: .headerRowMark))
        }
    }

    /// What this buffer, a pane given a place `width` cells wide, draws along
    /// its edge that a divider can be (``markDividerEdge(_:)``): a box where a
    /// box's mark covers all of the buffer, so nothing it draws is outside the
    /// box; a header row where a header row's mark spans the place's whole top
    /// row; else `nil`.
    package func dividerEdge(width placeWidth: Int) -> DividerEdge? {
        var edge: DividerEdge?
        for region in hitTestRegions where region.offsetX == 0 && region.offsetY == 0 {
            if region.handlerID == .boxMark, region.width == width, region.height == height { return .box }
            if region.handlerID == .headerRowMark, region.width == placeWidth { edge = .headerRow }
        }
        return edge
    }
}
