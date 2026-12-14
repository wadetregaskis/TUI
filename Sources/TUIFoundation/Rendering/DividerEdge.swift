//  🖥️ TUI — A Terminal UI framework for Swift
//  DividerEdge.swift
//
//  What a view draws along its edge that a split view's divider beside it can
//  be — a box's edge, or a header row under a divider above it — marked in the
//  buffer it draws, for the split to read back off a pane's.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// What a view draws that a split view's divider beside it can be, costing
/// the divider no cell of its own.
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
    /// The mark is a region that names no handler, so it goes wherever the
    /// buffer is drawn, as a text's frame does: every view that places the
    /// buffer moves it, a clip trims it. A view of the app's own, an
    /// environment modifier, a frame the buffer fills, leave it where it is; a
    /// padding, or a view drawn above in a stack, move it. A split view reads
    /// it back off each pane's buffer (`SplitPaneEdges`) and takes it only
    /// where it still lies along the pane's edge.
    ///
    /// A box is marked edge by edge, each the line of cells the edge is drawn
    /// in (``HitTestRegion/HandlerID/boxColumnMark``,
    /// ``HitTestRegion/HandlerID/boxRowMark``), so a clip that cuts an edge
    /// away, the box wider or taller than its place, cuts its mark away too,
    /// and a divider beside the cut is a rule of its own rather than joined
    /// into an edge that is not drawn. A header row is one mark, its cells
    /// (``HitTestRegion/HandlerID/headerRowMark``).
    package mutating func markDividerEdge(_ edge: DividerEdge) {
        guard width > 0, height > 0 else { return }
        switch edge {
        case .box:
            hitTestRegions.append(
                HitTestRegion(offsetX: 0, offsetY: 0, width: 1, height: height, handlerID: .boxColumnMark))
            if width > 1 {
                hitTestRegions.append(
                    HitTestRegion(offsetX: width - 1, offsetY: 0, width: 1, height: height, handlerID: .boxColumnMark))
            }
            hitTestRegions.append(
                HitTestRegion(offsetX: 0, offsetY: 0, width: width, height: 1, handlerID: .boxRowMark))
            if height > 1 {
                hitTestRegions.append(
                    HitTestRegion(offsetX: 0, offsetY: height - 1, width: width, height: 1, handlerID: .boxRowMark))
            }
        case .headerRow:
            hitTestRegions.append(
                HitTestRegion(offsetX: 0, offsetY: 0, width: width, height: 1, handlerID: .headerRowMark))
        }
    }

    /// Marks this buffer, drawn in `context`, as ``markDividerEdge(_:)``
    /// does, where a split view could take the mark: not while measuring, and
    /// not in a scroll view's content, whose edges on screen are wherever the
    /// scroll view has got to.
    ///
    /// Every view that draws what a divider can be marks it here: a `Panel`,
    /// a `Card`, a `Dialog`, an `AlertPanel`, a `.border()` (and so a
    /// `GroupBox` and a bordered text field), a bordered `List`, a `Table`.
    @MainActor package mutating func markDividerEdge(_ edge: DividerEdge, drawnIn context: RenderContext) {
        guard !context.isMeasuring, context.scrollContentOriginDepth == 0 else { return }
        markDividerEdge(edge)
    }
}
