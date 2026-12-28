//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitPaneBounds.swift
//
//  How far a split view's pane may shrink and grow, read off its frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// How far a pane may shrink and grow along its split's axis, and where it
/// starts: what a frame on the pane states (``SplitPaneBoundsProviding``).
struct SplitPaneBounds: Equatable {
    /// The fewest cells the pane takes — never fewer than one, but for a
    /// collapsed pane's, which takes none.
    var minimum = 1

    /// Where the pane starts, when a frame named it.
    var ideal: Int?

    /// The most cells the pane takes; `Int.max` for no limit.
    var maximum = Int.max

    /// A pane with nothing stated: anything from one cell up.
    static let free = Self()

    /// `size` held inside the bounds.
    func clamp(_ size: Int) -> Int {
        Swift.min(Swift.max(size, minimum), maximum)
    }
}

/// A view that states a split pane's bounds — a frame.
@MainActor
protocol SplitPaneBoundsProviding {
    /// The bounds this view states along `axis`.
    func splitPaneBounds(along axis: Axis) -> SplitPaneBounds
}

@MainActor extension FlexibleFrameView: SplitPaneBoundsProviding {
    /// The frame's minimum, ideal and maximum on the split's axis. A
    /// `maxWidth: .infinity` states no maximum, and a maximum below the
    /// minimum is the minimum, as a frame's own layout takes it.
    func splitPaneBounds(along axis: Axis) -> SplitPaneBounds {
        let (minimum, ideal, maximum) =
            axis == .horizontal ? (minWidth, idealWidth, maxWidth) : (minHeight, idealHeight, maxHeight)
        var bounds = SplitPaneBounds(ideal: ideal)
        if let minimum { bounds.minimum = Swift.max(1, minimum) }
        if case .fixed(let limit)? = maximum { bounds.maximum = Swift.max(bounds.minimum, limit) }
        return bounds
    }
}

extension SplitPaneBounds {
    /// The bounds a split pane's view states: those of the frame that is the
    /// pane's outermost geometry, found through the wrappers that draw their
    /// content unchanged (environment, event, focus and lifecycle modifiers),
    /// and stopping at anything else — a `.padding()` outside the frame makes
    /// the pane wider than the frame says, so its numbers no longer bound it.
    @MainActor
    static func of(_ view: any View, along axis: Axis) -> Self {
        var current = view
        while true {
            if let provider = current as? SplitPaneBoundsProviding {
                return provider.splitPaneBounds(along: axis)
            }
            guard let content = contentDrawnUnchanged(by: current) else { return .free }
            current = content
        }
    }
}
