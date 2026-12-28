//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutPlacing.swift
//
//  The first stage of "Locating things without drawing them" (§5b): a
//  container that can enumerate its children's placements (child + identity +
//  rect, computed from measurement, not rendering). The design meant locate
//  ("where is X?"), window ("what meets the viewport?"), enumerate ("what can
//  be focused?") and extent ("how tall is it all?") to be visitors over this
//  one enumeration.
//
//  That is not where the code is. The protocol has one conformer,
//  `_VStackCore` (`StackLayoutPlacing.swift`), and no caller outside its
//  tests: the stacks' windows, the reveal and the focus ring each walk the
//  rows themselves (`naturalRowSlots`, `StackUniformWindow`,
//  `StackAnchoredWindow`, `ScrollContentWindow`), and are held in agreement
//  by their own tests, not by sharing this. Read those for how a window or a
//  reveal is answered today.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Placement

/// One child's resolved place within its container: the child itself, the
/// identity it will measure/render under, and its container-relative rect.
@MainActor
package struct Placement {
    /// The child, ready to measure or render further (or to recurse into,
    /// when it is itself a `LayoutPlacing` container).
    package let child: ChildView

    /// The identity the child measures/renders under — the routing address.
    package let identity: ViewIdentity

    // The cross-axis rule: "Locating things without drawing them" §5j.
    /// Container-relative horizontal origin.
    ///
    /// Vertical stacks report `0` here: a row's aligned x-offset depends on
    /// the column's final width (alignment against the widest sibling), which
    /// is exactly the global aggregate that must not be derived from all
    /// children.
    /// Vertical reveal — the shipping axis — needs only `y`/`height`.
    package let x: Int

    /// Container-relative vertical origin (below any inter-child spacing).
    package let y: Int

    /// The child's extent along the container's horizontal axis.
    package let width: Int

    /// The child's extent along the container's vertical axis.
    package let height: Int

    /// Records where a container placed one child.
    ///
    /// Built by a container as it lays out, and read by the reveal machinery
    /// to answer "where on screen did this identity end up?" without
    /// re-running the layout. All coordinates are container-relative and
    /// exclude inter-child spacing; see ``x`` for why vertical stacks report
    /// `0` for it.
    ///
    /// - Parameters:
    ///   - child: The child that was placed.
    ///   - identity: That child's resolved identity, so a later lookup can
    ///     match it without rebuilding the subtree.
    ///   - x: Container-relative horizontal origin.
    ///   - y: Container-relative vertical origin.
    ///   - width: The child's horizontal extent.
    ///   - height: The child's vertical extent.
    package init(child: ChildView, identity: ViewIdentity, x: Int, y: Int, width: Int, height: Int) {
        self.child = child
        self.identity = identity
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

// MARK: - LayoutPlacing

/// A container that can place its children without rendering them.
///
/// The signature is **seekable and bidirectional**: placements are addressed
/// by ordinal so a caller can start at an anchor and walk outward in both
/// directions rather than from child 0. (A `forEach`-with-stop shape could
/// only stop early — reaching row 49,999,999 would still cost 49,999,999
/// callbacks, and filling a viewport upward from an anchor has no direction
/// at all.)
///
/// The one conformer is `_VStackCore`. The design's others (the remaining
/// stacks, `List`, `Section`, `ViewThatFits`, and single-content containers
/// forwarding with an offset) were not written; app-level views would never
/// implement this, since their `body` composes containers that do.
@MainActor
package protocol LayoutPlacing {
    /// The number of placements (children) this container lays out.
    func placementCount(context: RenderContext) -> Int

    /// The placement of the child at `ordinal`, or `nil` when out of range.
    ///
    /// Geometry is computed from measurement under `proposal`; nothing is
    /// rendered and no side effects run.
    func placement(at ordinal: Int, proposal: ProposedViewSize, context: RenderContext) -> Placement?

    /// Routes a target identity to the ordinal of the child leading to it —
    /// `nil` when the target is not under this container ("not mine").
    ///
    /// O(1) chain inspection plus a child lookup; never measures or renders.
    func ordinal(of target: ViewIdentity, context: RenderContext) -> Int?
}
