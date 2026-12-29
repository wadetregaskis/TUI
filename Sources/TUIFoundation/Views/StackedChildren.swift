//  🖥️ TUI — A Terminal UI framework for Swift
//  StackedChildren.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - Members Nothing Laid Out

extension ChildView {
    // Owner's ruling WINDOWED-GLIDE b, 2026-12-06.
    /// `children` drawn top to bottom, each at the full available width and the
    /// height it measures there.
    ///
    /// How a provider of several members draws when nothing above resolved them
    /// into siblings of their own — a `ForEach` that is a view's entire `body`, for
    /// one. Vertical for the reason `TupleView` stacks that way: it is what an
    /// un-laid-out run of sibling views means here.
    ///
    /// Where `glides`, the children glide to their places and fade in as an eager
    /// column's do (`StackGlide`): a `ForEach`'s rows drawn on their own — a short
    /// `GroupBox`'s or `DisclosureGroup`'s, whose rows glide once windowed past
    /// 256.
    package static func renderStackedVertically(
        _ children: [ChildView], context: RenderContext, glides: Bool = false
    ) -> FrameBuffer {
        let width = context.availableWidth
        let buffers = children.map { child in
            let size = child.measure(proposal: ProposedViewSize(width: width, height: nil), context: context)
            return child.render(width: width, height: size.height, context: context)
        }
        guard glides else { return FrameBuffer(verticallyStacking: buffers) }
        var targets: [ChildPlacement] = []
        targets.reserveCapacity(buffers.count)
        var height = 0
        for buffer in buffers {
            targets.append(ChildPlacement(x: 0, y: height))
            height += buffer.height
        }
        return context.glidingStackBuffer(
            children, buffers: buffers, at: targets, departing: [], width: buffers.map(\.width).max() ?? 0,
            height: height) ?? FrameBuffer(verticallyStacking: buffers)
    }

    /// The size ``ChildView/renderStackedVertically(_:context:)`` draws `children` at: the
    /// widest of them, and their heights summed.
    ///
    /// Each child is asked what the render asks it, the width offered and no
    /// height: nothing deals the height out among them, so the height it draws at
    /// is its answer to none. Asked the whole proposed height each, three rows that
    /// take what they are offered summed three times the height they were given,
    /// and drew at an answer to a question nobody asked.
    package static func measureStackedVertically(
        _ children: [ChildView], proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize {
        var width = 0
        var height = 0
        var widthFlexible = false
        let rowProposal = ProposedViewSize(width: proposal.width, height: nil)
        for child in children {
            let size = child.measure(proposal: rowProposal, context: context)
            width = max(width, size.width)
            height += size.height
            widthFlexible = widthFlexible || size.isWidthFlexible
        }
        return ViewSize(
            width: width, height: height,
            isWidthFlexible: widthFlexible, isHeightFlexible: false)
    }
}
