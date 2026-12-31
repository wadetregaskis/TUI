//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitPaneMove.swift
//
//  What a move of a split view's divider makes of the two panes either side
//  of it: how a drag and a key press are worked out from where they began.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// What a move of a divider makes of the panes either side of it.
enum SplitPaneMove: Equatable {
    /// Both show, the pane before the divider this size.
    case shown(Int)
    /// The pane at this place has collapsed, and the other has the room.
    case collapsed(Int)

    /// Whether it leaves the pane at `index` collapsed.
    func collapses(_ index: Int) -> Bool { self == .collapsed(index) }

    /// How the panes either side of divider `index` stand in `base`, or `nil`
    /// where neither has any room or `index` is out of range.
    static func standing(index: Int, base: SplitPaneSizes.Moment) -> Self? {
        guard index >= 0, index + 1 < base.sizes.count else { return nil }
        return switch (base.sizes[index], base.sizes[index + 1]) {
        case (0, 0): nil
        case (0, _): .collapsed(index)
        case (_, 0): .collapsed(index + 1)
        case (let size, _): .shown(size)
        }
    }

    /// How far divider `index` can go with both panes showing: the smallest
    /// and largest the pane before it can be. Empty where the two panes'
    /// bounds leave it nowhere to go.
    private static func limits(index: Int, base: SplitPaneSizes.Moment) -> ClosedRange<Int>? {
        let pair = base.sizes[index] + base.sizes[index + 1]
        guard pair >= 2 else { return nil }
        let (this, next) = (base.bounds[index], base.bounds[index + 1])
        let lowest = max(1, this.minimum, pair - next.maximum)
        let highest = min(pair - 1, this.maximum, pair - next.minimum)
        return lowest <= highest ? lowest...highest : nil
    }

    // The distance is SwiftUI's for an inspector and a sidebar, measured:
    // `Tools/SwiftUIProbes/Collapsing a split's pane by its divider
    // (SPLIT-COLLAPSE)/`.
    /// What a drag that has moved divider `index` by `delta` cells since it
    /// began at `base` makes of the panes: the divider where the pointer has
    /// taken it, held inside the panes' bounds, or, past them, a pane that can
    /// collapse collapsed, once less than half its minimum is left between the
    /// divider and its far edge. A drag back past the same place opens it.
    ///
    /// `nil` where the divider has nowhere to go.
    static func dragged(_ delta: Int, index: Int, base: SplitPaneSizes.Moment) -> Self? {
        guard index + 1 < base.sizes.count, let standing = standing(index: index, base: base) else { return nil }
        guard delta != 0 else { return standing }
        let pair = base.sizes[index] + base.sizes[index + 1]
        let size = base.sizes[index] + delta
        // The pane the divider moves towards first: both may be past half
        // where the two have hardly any room.
        for pane in delta < 0 ? [index, index + 1] : [index + 1, index] {
            guard base.panes[pane] != nil else { continue }
            let started = base.sizes[pane]
            let left = pane == index ? size : pair - size
            // Only a drag towards a pane collapses it.
            guard left < started || started == 0 else { continue }
            // The cells of the pane the divider is not drawn in.
            let own = left - (pane == index ? base.dividerCells[pane].after : base.dividerCells[pane].before)
            // A pane with less than its minimum already, for want of room, is
            // asked for half of what it has.
            let minimum = min(base.bounds[pane].minimum, started > 0 ? started : max(1, pair - 1))
            if own * 2 < minimum { return .collapsed(pane) }
        }
        if let limits = limits(index: index, base: base) {
            return .shown(min(max(limits.lowerBound, size), limits.upperBound))
        }
        // Nowhere to go between two open panes; a collapsed one opens where
        // it is dragged to, for the render to fit the two in as it can.
        guard case .collapsed = standing, pair >= 2 else { return standing }
        return .shown(min(max(1, size), pair - 1))
    }

    /// What a key press that moves divider `index` by `delta` cells makes of
    /// the panes of `base`, or `nil` where it changes nothing
    /// (``_SplitPaneDividerHandler/moveByKey(_:isRepeat:)``).
    static func pressed(_ delta: Int, index: Int, base: SplitPaneSizes.Moment, isRepeat: Bool) -> Self? {
        guard index + 1 < base.sizes.count, delta != 0, let standing = standing(index: index, base: base)
        else { return nil }
        let pair = base.sizes[index] + base.sizes[index + 1]
        let size = base.sizes[index] + delta
        let limits = limits(index: index, base: base)
        switch standing {
        case .collapsed(let pane):
            // Only the way it opens.
            guard (pane == index) == (delta > 0), pair >= 2 else { return nil }
            let range = limits ?? 1...(pair - 1)
            return .shown(min(max(range.lowerBound, size), range.upperBound))
        case .shown(let current):
            let moved = limits.map { min(max($0.lowerBound, size), $0.upperBound) } ?? current
            if moved != current { return .shown(moved) }
            let pane = delta < 0 ? index : index + 1
            return !isRepeat && base.panes[pane] != nil ? .collapsed(pane) : nil
        }
    }
}
