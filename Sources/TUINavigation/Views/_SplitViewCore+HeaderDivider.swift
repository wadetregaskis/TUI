//  🖥️ TUI — A Terminal UI framework for Swift
//  _SplitViewCore+HeaderDivider.swift
//
//  A split view's divider drawn as the header row of the pane below it: the
//  row the pane draws, a drag up or down on it moving the divider.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIGestures

// The owner's request C1 (2026-12-08), HEADER-EDGE.
extension _SplitViewCore {
    /// Makes the first row of `buffer`, a pane that starts with a header row
    /// (``SplitDividerJoin/headerAfter``), the divider before it — the
    /// `index`th — `length` cells long.
    ///
    /// The row is drawn as the pane drew it. A drag up or down on it moves
    /// the divider, focusing it, and the pointer shows the divider's resize
    /// arrow there, unless the header shows its own (a column's gap). A click,
    /// and a drag along the row, are still the header's: the drag gives the
    /// press up the moment the pointer moves across before it moves along, or
    /// is let go without moving (``AxisDragGesture``), so a title still sorts,
    /// moves its column, and a gap still resizes one.
    ///
    /// The divider is the same focus stop as ever, between the panes either
    /// side; while it holds the focus, the row breathes in the focus's colour
    /// in its place.
    func drawHeaderDivider(
        _ mark: SplitDividerMark, index: Int, over buffer: inout FrameBuffer, length: Int, context: RenderContext
    ) {
        if mark.showsFocus, let line = buffer.lines.first {
            let text = line.stripped
            let cells = min(length, text.strippedLength)
            let ink = BorderGrip.ink(isFocused: true, isHovered: false, environment: context.environment)
            BorderGrip.mark(text, cells: cells, into: &buffer, at: (0, 0), ink: ink)
        }
        let handler = mark.handler
        let focusID = mark.focusID
        let focusManager = context.environment.focusManager
        let focus: () -> Void = { _ = focusManager?.focus(id: focusID) }
        // The release's value goes to `onEnded` alone: it moves the divider
        // too, to where the pointer was let go.
        let drag = AxisDragGesture(axis: axis)
            .onChanged { value in handler.dragHeader(value, began: focus) }
            .onEnded { value in
                handler.dragHeader(value, began: focus)
                handler.headerDrag = nil
            }
        fileHandleGesture(
            drag,
            key: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.headerGestureBase + index),
            over: (0, 0, length, 1), pointerShape: axis == .horizontal ? .columnResize : .rowResize,
            into: &buffer, context: context)
    }
}
