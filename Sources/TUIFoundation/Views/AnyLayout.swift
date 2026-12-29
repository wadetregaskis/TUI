//  🖥️ TUI — A Terminal UI framework for Swift
//  AnyLayout.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

// MARK: - Any Layout

/// A type-erased ``Layout``.
///
/// Lets one view switch between arrangements without the branches having
/// different types — which matters here for the reason it matters in SwiftUI:
/// the two branches keep **one** identity, so the subviews keep their `@State`
/// and focus across the switch instead of being torn down and rebuilt.
///
/// ```swift
/// let layout = isWide ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout())
/// layout {
///     Text("one")
///     Text("two")
/// }
/// ```
///
/// ``VStackLayout``, ``HStackLayout`` and ``ZStackLayout`` are the stacks'
/// arrangements as values, which is what this is usually erasing.
nonisolated public struct AnyLayout: Layout {
    /// The erased cache of whichever layout this wraps.
    public struct Cache {
        var base: Any
    }

    private let box: any AnyLayoutBox

    /// Wraps `layout`.
    public init<L: Layout>(_ layout: L) {
        self.box = ConcreteBox(layout: layout)
    }

    public func makeCache(subviews: Subviews) -> Cache {
        Cache(base: box.makeCache(subviews: subviews))
    }

    public func updateCache(_ cache: inout Cache, subviews: Subviews) {
        box.updateCache(&cache.base, subviews: subviews)
    }

    public func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) -> ViewSize {
        box.sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache.base)
    }

    public func placeSubviews(
        in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) {
        box.placeSubviews(
            in: bounds, proposal: proposal, subviews: subviews, cache: &cache.base)
    }

    /// The erased layout's preference.
    public func spacing(subviews: Subviews, cache: inout Cache) -> ViewSpacing {
        box.spacing(subviews: subviews, cache: &cache.base)
    }

    /// The erased layout's answer.
    public func explicitAlignment(
        of guide: HorizontalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout Cache
    ) -> Double? {
        box.explicitAlignment(
            of: guide, in: bounds, proposal: proposal, subviews: subviews, cache: &cache.base)
    }

    /// The erased layout's answer.
    public func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout Cache
    ) -> Double? {
        box.explicitAlignment(
            of: guide, in: bounds, proposal: proposal, subviews: subviews, cache: &cache.base)
    }
}

@MainActor extension AnyLayout: WholeGridRowExpanding {
    /// Whether the erased layout lays out grid cells.
    package var expandsWholeGridRows: Bool { box.expandsWholeGridRows }
}

@MainActor extension AnyLayout: ContentOrderedLayout {
    /// Whether the focus goes through the erased layout's subviews in the
    /// content's order.
    package var visitsInContentOrder: Bool { box.visitsInContentOrder }
}

@MainActor extension AnyLayout: ExplicitAlignmentForwarding {
    /// Whether the erased layout defines guides of its own along `axis` —
    /// what the static ``Layout/_definesExplicitAlignment``, `true` here,
    /// cannot know.
    func definesExplicitAlignment(along axis: Axis) -> Bool { box.definesExplicitAlignment(along: axis) }
}

/// Animates nothing: no layout animates its properties here yet, so there is
/// nothing to forward from the erased layout. (SwiftUI's is an erased type
/// that carries the wrapped layout's data; it becomes that the day a `Layout`
/// can animate.)
extension AnyLayout: Animatable {
    public typealias AnimatableData = EmptyAnimatableData
}

@MainActor extension AnyLayout: AxisPublishingLayout {
    /// Forwarded from whatever was erased: `AnyLayout(HStackLayout())` has to
    /// publish `.horizontal` to its subviews, or a ``Divider`` inside it draws
    /// the rule for whatever stack the `AnyLayout` itself happens to sit in —
    /// or, standing alone, the width-flexible horizontal one that eats the row.
    var containerAxis: Axis? { box.containerAxis }
}

// MARK: - Erasure

@MainActor extension AnyLayout {
    /// The value hash's opener for the erased box (see `ValueHashOpener`):
    /// declared here because the box's protocol is private to this file, and
    /// `nonisolated` because the value hash runs off the main actor, which a
    /// layout's members are otherwise isolated to.
    nonisolated enum ValueHashOpening: ValueHashOpener {
        static var existential: Any.Type { (any AnyLayoutBox).self }

        static func mix(at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans) -> Bool {
            func open<Box: AnyLayoutBox>(_ box: Box) -> Bool { mixOpened(box, into: &hash, plans: plans) }
            return unsafe open(pointer.assumingMemoryBound(to: (any AnyLayoutBox).self).pointee)
        }
    }
}

/// The existential the erased layout is called through. `Cache` is `Any` here
/// and cast back at each entry point — the cast cannot fail, because the only
/// thing that ever produced the value is this same box.
///
/// `Sendable`, as the `AnyLayout` holding one is, and nonisolated, as the
/// layout it erases is; the four questions the framework's own protocols ask
/// (its axis, whether it lays out grid cells, whether the focus goes in its
/// content's order, whether it defines guides) are
/// the main actor's, as those protocols are.
private protocol AnyLayoutBox: Sendable {
    /// The erased layout's axis, if it has one — see `AxisPublishingLayout`.
    @MainActor var containerAxis: Axis? { get }
    func makeCache(subviews: LayoutSubviews) -> Any
    func updateCache(_ cache: inout Any, subviews: LayoutSubviews)
    func sizeThatFits(
        proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout Any) -> ViewSize
    func placeSubviews(
        in bounds: CellRect, proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout Any)
    func spacing(subviews: LayoutSubviews, cache: inout Any) -> ViewSpacing
    /// Whether the erased layout lays out grid cells.
    @MainActor var expandsWholeGridRows: Bool { get }
    /// Whether the focus goes through the erased layout's subviews in the
    /// content's order.
    @MainActor var visitsInContentOrder: Bool { get }
    /// Whether the erased layout defines guides of its own along `axis`,
    /// through a nested `AnyLayout` too.
    @MainActor func definesExplicitAlignment(along axis: Axis) -> Bool
    func explicitAlignment(
        of guide: HorizontalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: LayoutSubviews, cache: inout Any) -> Double?
    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: LayoutSubviews, cache: inout Any) -> Double?
}

nonisolated private struct ConcreteBox<L: Layout>: AnyLayoutBox {
    let layout: L

    /// The wrapped layout's stack orientation. A nested `AnyLayout` states none
    /// of its own and answers through its `AxisPublishingLayout` conformance
    /// instead, so the forwarding recurses.
    @MainActor var containerAxis: Axis? {
        L.layoutProperties.stackOrientation ?? (layout as? any AxisPublishingLayout)?.containerAxis
    }

    func makeCache(subviews: LayoutSubviews) -> Any {
        layout.makeCache(subviews: subviews)
    }

    func updateCache(_ cache: inout Any, subviews: LayoutSubviews) {
        guard var typed = cache as? L.Cache else { return }
        layout.updateCache(&typed, subviews: subviews)
        cache = typed
    }

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout Any
    ) -> ViewSize {
        guard var typed = cache as? L.Cache else { return ViewSize.fixed(0, 0) }
        let size = layout.sizeThatFits(proposal: proposal, subviews: subviews, cache: &typed)
        cache = typed
        return size
    }

    func placeSubviews(
        in bounds: CellRect, proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout Any
    ) {
        guard var typed = cache as? L.Cache else { return }
        layout.placeSubviews(
            in: bounds, proposal: proposal, subviews: subviews, cache: &typed)
        cache = typed
    }

    @MainActor func definesExplicitAlignment(along axis: Axis) -> Bool {
        layout.definesExplicitAlignment(along: axis)
    }

    @MainActor var visitsInContentOrder: Bool {
        (layout as? any ContentOrderedLayout)?.visitsInContentOrder ?? false
    }

    @MainActor var expandsWholeGridRows: Bool {
        (layout as? any WholeGridRowExpanding)?.expandsWholeGridRows ?? false
    }

    func spacing(subviews: LayoutSubviews, cache: inout Any) -> ViewSpacing {
        guard var typed = cache as? L.Cache else { return ViewSpacing() }
        let spacing = layout.spacing(subviews: subviews, cache: &typed)
        cache = typed
        return spacing
    }

    func explicitAlignment(
        of guide: HorizontalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: LayoutSubviews, cache: inout Any
    ) -> Double? {
        guard var typed = cache as? L.Cache else { return nil }
        let value = layout.explicitAlignment(
            of: guide, in: bounds, proposal: proposal, subviews: subviews, cache: &typed)
        cache = typed
        return value
    }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: LayoutSubviews, cache: inout Any
    ) -> Double? {
        guard var typed = cache as? L.Cache else { return nil }
        let value = layout.explicitAlignment(
            of: guide, in: bounds, proposal: proposal, subviews: subviews, cache: &typed)
        cache = typed
        return value
    }
}
