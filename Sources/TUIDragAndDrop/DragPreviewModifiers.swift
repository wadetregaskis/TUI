//  🖥️ TUI — A Terminal UI framework for Swift
//  DragPreviewModifiers.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIView

extension View {
    /// Sets how the floating preview of drags started in this view's
    /// subtree anchors to the cursor (default: ``DragPreviewAnchor/grabPoint``).
    nonisolated public func dragPreviewAnchor(_ anchor: DragPreviewAnchor) -> some View {
        environment(\.dragPreviewAnchor, anchor)
    }
}

extension View {
    /// Sets how many rows the floating preview shows when a drag carries a
    /// selection, before it sums up the rest in a line such as "+2 more".
    ///
    /// Dragging one of several selected rows of a `List` or a `Table` carries
    /// them all. The preview stacks the rows' own pictures in the container's
    /// order, up to `limit` of them, always including the row the pointer took
    /// hold of; that row stays under the pointer. With the default limit of 1
    /// the preview is the grabbed row alone, with a line under it counting the
    /// others, so twenty selected rows do not hang twenty lines off the pointer.
    ///
    /// ```swift
    /// List(cards, selection: $selection) { card in
    ///     CardRow(card).draggable(card.id)
    /// }
    /// .dragPreviewRowLimit(5)  // up to five rows ride the pointer
    /// ```
    ///
    /// The container composes the picture, so set this on the `List` or
    /// `Table`, or on a view containing it. A drag that carries one row is
    /// unaffected.
    ///
    /// SwiftUI has no equivalent: the system draws a multi-item drag's stack
    /// itself (`dragPreviewsFormation(_:)` arranges it, and no count limits
    /// it). This is a TUI-specific modifier.
    ///
    /// - Parameter limit: The most rows the preview shows, or `nil` for all of
    ///   them. A limit below 1 is taken as 1: the grabbed row always shows.
    nonisolated public func dragPreviewRowLimit(_ limit: Int?) -> some View {
        environment(\.dragPreviewRowLimit, limit.map { max(1, $0) })
    }
}
