//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollView+Covered.swift
//
//  A `ScrollView` in a navigation stack's covered root: its content drawn,
//  and nothing it holds moved (A-NAVHIDDEN-1 (b)).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension _ScrollViewCore {
    /// This view drawn in a navigation stack's covered root
    /// (``EnvironmentValues/isCoveredByPushedScreen``), or `nil` anywhere else.
    ///
    /// The content is drawn, at the offset and width the view last drew it at,
    /// so what in it is not a lazy container still runs and keeps its state;
    /// a lazy container in it draws no rows (``RenderContext/drawsNoLazyRows()``),
    /// so the content comes back short of what it was. Nothing the handler
    /// holds is written from that drawing: measured against it, the offset
    /// would be clamped to the top, a view glued to its bottom moved to the
    /// short content's end, and the pop's frame would open the list scrolled
    /// back to its first row. So no clamp, no re-glue, no seek, no reveal, no
    /// extents recorded and no focus registration: the frame is thrown away
    /// whole, and the pop's frame draws the view from where it stood.
    ///
    /// The read is one no memo keys on, as the lazy containers' is, and the
    /// view's state is kept as theirs is.
    func coveredDrawing(handler: ScrollViewHandler, viewport: CellSize, context: RenderContext) -> FrameBuffer? {
        guard context.environment.isCoveredByPushedScreen, !context.isMeasuring else { return nil }
        context.environment.volatileReadTracker?.recordCoverableUnkeyedRead()
        // What the full render keeps by drawing it: the handler and the rest of
        // this view's state (read here, which marks nothing), and anything it
        // holds below its identity that the short content does not draw.
        context.stateStorage?.markActive(context.identity)
        context.stateStorage?.retainSubtree(context.identity)
        let contentWidth = handler.lastContentWidth ?? viewport.width
        let contentViewportHeight = handler.viewportHeight > 0 ? handler.viewportHeight : viewport.height
        let scrollSpace = enterScrollSpace(
            viewport: CellSize(width: contentWidth, height: contentViewportHeight), context: context)
        defer { leaveScrollSpace(scrollSpace, context: context) }
        _ = renderedContent(
            contentWidth: contentWidth, viewportHeight: contentViewportHeight, horizontal: axes.contains(.horizontal),
            verticalScrollOffset: handler.scrollOffset, horizontalScrollOffset: handler.horizontal.scrollOffset,
            contentAnchor: nil, context: context)
        return FrameBuffer(footprintWidth: viewport.width, height: viewport.height)
    }
}
