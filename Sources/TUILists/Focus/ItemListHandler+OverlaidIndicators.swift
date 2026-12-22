//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+OverlaidIndicators.swift
//
//  A `List`'s or a `Table`'s scroll indicators drawn over its rows, which
//  follow the pointer.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension FrameBuffer {
    /// ``observePointerForOverlaidIndicators(of:showsIndicators:context:)`` for
    /// a `List` or a `Table`, which watches the pointer only while it has an
    /// indicator to show (``ItemListHandler/showsIndicatorsForPointer``).
    @MainActor
    package mutating func observePointerForOverlaidIndicators(
        of handler: ItemListHandler<some Hashable>, context: RenderContext
    ) {
        observePointerForOverlaidIndicators(
            of: handler, showsIndicators: handler.showsIndicatorsForPointer, context: context)
    }
}

// Its indicators drawn over the rows follow the pointer — see the protocol.
extension ItemListHandler: ScrollIndicatorPointerTracking {
    /// Decides whether this frame draws the indicators over the rows —
    /// ``overlaysScrollbar`` and ``overlaysTextIndicators`` — as a `List` and a
    /// `Table` both do: under `.scrollIndicatorPlacement(.overContent)`, with
    /// the pointer over the control, the focus elsewhere (holding it, the
    /// control has them beside the rows) and the rows overflowing. Nothing is
    /// reserved for them, so only the drawing learns of it.
    ///
    /// - Parameters:
    ///   - overflowing: Whether the rows overflow the content area.
    ///   - contentHeight: The content area's height, in lines: the "N more"
    ///     lines need ``ResolvedScrollIndicators/minimumTextHeight`` of them.
    ///   - environment: The control's environment.
    ///   - horizontalOverflow: Whether the columns overflow sideways, for a
    ///     `Table` that scrolls that way; `nil` for one that does not. Its
    ///     horizontal bar is drawn over the rows for the pointer too, so the
    ///     pointer is watched for it.
    package func resolveOverlaidIndicators(
        overflowing: Bool, contentHeight: Int, environment: EnvironmentValues, horizontalOverflow: Bool? = nil
    ) {
        let overlaid = environment.overlaidVerticalScrollIndicators(overflowing: overflowing, hovered: isPointerOver)
        showsIndicatorsForPointer = environment.showsScrollIndicatorsForPointer(
            verticalOverflow: overflowing, horizontalOverflow: horizontalOverflow)
        overlaysScrollbar = overlaid.bar
        overlaysTextIndicators = overlaid.text && contentHeight >= ResolvedScrollIndicators.minimumTextHeight
    }
}
