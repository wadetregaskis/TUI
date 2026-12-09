//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitPaneSizes.swift
//
//  A split view's pane sizes along its axis, kept between frames.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// The panes' sizes along the split axis, shared between frames and the
/// divider handlers that change them.
final class SplitPaneSizes {
    var sizes: [Int] = []

    /// The sizes as last set — by the divider, or by a fresh start — and the
    /// total they were set at. A split the terminal resizes scales these, not
    /// the last scaling's result, whose rounding each trip would compound:
    /// narrowed and widened again, the panes are what they were.
    var reference: (sizes: [Int], total: Int)?

    /// What the last render resolved `sizes` to. `sizes` differing from it is
    /// a divider's move since, which becomes the new ``reference``.
    var resolved: [Int] = []

    /// The ``reference`` the split last had at each number of panes in each
    /// layout, so a pane that goes and comes back — an inspector hidden and
    /// shown, or moved to another edge and back — finds the panes as the
    /// reader left them, not at a fresh start.
    var remembered: [Arrangement: (sizes: [Int], total: Int)] = [:]

    /// The layout the sizes are for (``_SplitViewCore/layout``).
    var layout = 0

    /// A layout and a number of panes in it: what a ``remembered`` reference
    /// is for.
    struct Arrangement: Hashable {
        var layout: Int
        var count: Int
    }

    /// Each pane's bounds, as the last frame found them — read by the divider
    /// handlers, which move at event time, outside any render.
    var bounds: [SplitPaneBounds] = []
}
