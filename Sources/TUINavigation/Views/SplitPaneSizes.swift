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
    /// reader left them, not at a fresh start. Every pane is open in them: which
    /// are collapsed is the app's to say, each frame.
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

    /// How each pane collapses, or `nil` for one that does not, as the last
    /// frame found them.
    var panes: [SplitPaneCollapse?] = []

    /// The cells of each pane that the dividers either side of it are drawn in,
    /// as the last frame drew them.
    var dividerCells: [(before: Int, after: Int)] = []

    /// The panes that take no room in ``sizes``, by place, and what each had
    /// before it collapsed.
    var collapsed: [Int: Kept] = [:]

    /// The run of key presses that last moved a divider, or `nil` once
    /// something else did.
    var keyRun: KeyRun?

    /// The sizes the reader chose with a divider, in each arrangement: what
    /// ``restoration`` keeps across launches. A fresh start is not a choice,
    /// so it is never kept, and the next launch starts afresh, at the
    /// terminal's size then.
    var chosen: [Arrangement: [Int]] = [:]

    /// Where ``chosen`` is kept across launches, or `nil` where the app keeps
    /// nothing (``EnvironmentValues/keepsViewState``).
    var restoration: SplitPaneRestoration?

    /// A copy for a measure to resolve sizes in (``_SplitViewCore/resolvedSizes``
    /// writes what it resolves from): the sizes and what they scale from, and
    /// nothing that reaches outside the copy.
    func copyForMeasuring() -> SplitPaneSizes {
        let copy = SplitPaneSizes()
        copy.sizes = sizes
        copy.reference = reference
        copy.resolved = resolved
        copy.remembered = remembered
        copy.layout = layout
        copy.collapsed = collapsed
        return copy
    }

    /// Notes `sizes`, every pane open, just set by a divider, as the reader's
    /// choice for `arrangement`, and keeps it; `nil` for no choice.
    func choose(_ sizes: [Int]?, for arrangement: Arrangement) {
        if sizes == nil, chosen[arrangement] == nil { return }
        chosen[arrangement] = sizes
        restoration?.keep(chosen)
    }

    /// Takes up the sizes `restoration` kept from an earlier launch, as if the
    /// reader had just left the panes at them in this one. An arrangement the
    /// reader has already chosen sizes for in this launch, while restoring was
    /// off, keeps them.
    func restore(from restoration: SplitPaneRestoration) {
        self.restoration = restoration
        for (arrangement, sizes) in restoration.kept() where chosen[arrangement] == nil {
            chosen[arrangement] = sizes
            remembered[arrangement] = (sizes, sizes.reduce(0, +))
        }
    }
}
