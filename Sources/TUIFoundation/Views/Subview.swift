//  🖥️ TUI — A Terminal UI framework for Swift
//  Subview.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - Subview

// Alignment guide, zIndex and layoutValue forwarding verified on macOS 15.8.
/// One member of another view, handed to you to place as you like.
///
/// You get one from ``Group/init(subviews:transform:)`` or
/// ``ForEach/init(subviews:content:)``. A subview is a proxy for the resolved
/// view it stands for, and draws that view where you place it:
///
/// - Modifiers written on the original view apply before modifiers applied to
///   the proxy — `.foregroundStyle` on the proxy reaches the view, and the
///   view's own `.foregroundStyle` wins over it.
/// - Its ``id`` is the identity the view resolved to, so it is the same across
///   updates and across reordering, and the view's `@State` and focus follow it.
/// - Placed twice, it draws twice — one view, with one `@State`, in two
///   places, as in SwiftUI.
///
/// To the container it is placed in, a proxy is its view: a `Spacer` placed
/// through one is a spacer, with its minimum length; an `.alignmentGuide`, a
/// `.zIndex` or a `.layoutValue` on the view is the proxy's. A guide or a value
/// written on the proxy itself wins over the view's, as any modifier outside
/// does.
nonisolated public struct Subview: View, @MainActor Identifiable {
    /// The member, its identity pinned where it was resolved.
    let child: ChildView

    /// The members this one was taken from, and its index among them — where
    /// the element id a `ForEach` row is tagged with is asked, lazily.
    private let members: SubviewMembers
    private let index: Int

    @MainActor init(members: SubviewMembers, index: Int) {
        self.child = members.child(at: index)
        self.members = members
        self.index = index
    }

    /// The member's own view, as it was written: what a container that draws
    /// its members itself — a dialog's buttons — looks through.
    @MainActor package var memberView: any View { child.wrappedView }

    /// A unique identifier for a subview.
    public struct ID: Hashable, Sendable, CustomStringConvertible {
        /// The identity the subview's view resolved to.
        let identity: ViewIdentity

        public var description: String { identity.description }
    }

    /// The unique identifier of the view.
    ///
    /// The identity the view resolved to: it persists across updates and
    /// changes to the order of subviews, so it can track a subview's lifetime.
    @MainActor public var id: ID {
        guard let identity = child.pinnedIdentity else {
            preconditionFailure("a subview's member is pinned by the walk that resolved it")
        }
        return ID(identity: identity)
    }

    /// The container values associated with the given subview — what
    /// ``View/containerValue(_:_:)`` and ``View/tag(_:includeOptional:)`` set on
    /// it, and the element id a `ForEach` row is tagged with.
    @MainActor public var containerValues: ContainerValues {
        ContainerValues(of: child, implicitTag: members.implicitTag(at: index))
    }

    @MainActor public var body: some View {
        _SubviewCore(child: child)
    }

    /// MAY be a spacer: the member says, when the proxy's `ChildView` is built
    /// (``LayoutTraitsForwarding``).
    @MainActor public static var _isSpacer: Bool { true }

    /// MAY carry a z-index: the member's, read as ``_isSpacer`` is.
    @MainActor public static var _providesZIndex: Bool { true }

    /// MAY carry an alignment guide: the member's, read as ``_isSpacer`` is.
    @MainActor public static var _providesAlignmentGuide: Bool { true }
    /// MAY carry a layout value: the member's, read through the proxy as a
    /// z-index is.
    @MainActor public static var _providesLayoutValues: Bool { true }
}

// MARK: - The Member's Layout Traits

/// The proxy lays out as its member: a container building its `ChildView`
/// takes the member's spacer flag, z-index and guide flag from here.
@MainActor extension Subview: LayoutTraitsForwarding {
    package var forwardedChild: ChildView { child }
}

/// The member's guides, worked out where the member is: its pinned identity,
/// at the dimensions the proxy was laid out at — which are the member's, since
/// the proxy measures and draws it unchanged.
@MainActor extension Subview: AlignmentGuideQuerying {
    package func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        child.explicitGuide(query, at: dimensions, context: context)
    }
}

/// The member's layout values, for the `Layout` the proxy is placed in.
@MainActor extension Subview: LayoutValueProviding {
    package func layoutValue(for key: ObjectIdentifier) -> Any? {
        guard child.providesLayoutValues else { return nil }
        return ChildView.layoutValue(for: key, in: child.wrappedView)
    }
}

/// The member's preferred spacing, when it is a `Layout`.
@MainActor extension Subview: SpacingPreferenceProviding {
    func preferredSpacing(context: RenderContext) -> ViewSpacing {
        ViewSpacing.stated(of: child, context: context) ?? ViewSpacing()
    }
}

@MainActor extension Subview {
    /// Whether a container gives its subviews one size between them or lets
    /// each take its own.
    ///
    /// Not about how one view measures alone: it describes the sizing of a
    /// group of subviews together, and only a container acts on it. Nothing in
    /// SwiftUI's own API takes one yet, and nothing here does either.
    public enum ContainerSizingOptions: Hashable, Sendable {
        /// Every subview gets the same size along `axis`.
        case uniform(axis: Axis.Set)

        /// Each subview gets the size it asks for.
        case variable
    }
}

/// Draws a subview's member: measured and rendered with the context of the
/// place the proxy is put, at the identity the member was pinned to.
private struct _SubviewCore: View, Renderable, Layoutable {
    let child: ChildView

    var body: Never {
        fatalError("_SubviewCore renders via Renderable")
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        notingHost(context)
        return child.measure(proposal: proposal, context: context)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        notingHost(context)
        return child.render(
            width: max(0, context.availableWidth), height: max(0, context.availableHeight),
            context: context)
    }

    /// Records the place the member is drawn as its host, so a change of
    /// environment there reaches what is cached at the member's own identity
    /// (`RenderCache.noteHostedMember(_:host:)`): a container that inks its
    /// subviews by its own state was served each member in its old ink.
    private func notingHost(_ context: RenderContext) {
        guard let cache = context.renderCache, let member = child.pinnedIdentity else { return }
        cache.noteHostedMember(member, host: context.identity)
    }
}

// MARK: - Subviews Collection

/// An opaque collection representing the subviews of a view.
///
/// The collection builds subviews on demand, so access only the part you need.
/// Its elements are the pieces that make up the view; the collection as a whole
/// is also a view, and a proxy for the original: placed in a container, it
/// contributes each member as a separate child, so `HStack { subviews }` lays
/// them out side by side and `subviews[1...]` contributes all but the first.
/// Placed where nothing lays its members out, it stacks them vertically, as a
/// `ForEach` does.
nonisolated public struct SubviewsCollection: View {
    let members: SubviewMembers

    @MainActor public var body: some View {
        _SubviewMembersCore(members: members, range: 0..<members.count)
    }

    /// Its members may be anything, a layout among them, and a row takes the
    /// collection apart into them — so, like a ``Subview``, it MAY state one.
    @MainActor public static var _statesSpacingPreference: Bool { true }
}

@MainActor extension SubviewsCollection: @MainActor RandomAccessCollection {
    public typealias Element = Subview
    public typealias Index = Int
    public typealias Indices = Range<Int>
    public typealias SubSequence = SubviewsCollectionSlice

    /// The index of the first subview (always `0`).
    public var startIndex: Int { 0 }

    /// One past the index of the last subview.
    public var endIndex: Int { members.count }

    /// Returns the index immediately after `i`.
    public func index(after i: Int) -> Int { i + 1 }

    /// Returns the index immediately before `i`.
    public func index(before i: Int) -> Int { i - 1 }

    /// Returns the subview at `position`.
    public subscript(position: Int) -> Subview {
        Subview(members: members, index: position)
    }

    /// Returns a slice covering the subviews in `bounds`.
    public subscript(bounds: Range<Int>) -> SubviewsCollectionSlice {
        SubviewsCollectionSlice(members: members, bounds: bounds)
    }
}

@MainActor extension SubviewsCollection: ChildViewProvider, LazyChildViewProvider {
    package func childViews(context: RenderContext) -> [ChildView] {
        members.children(0..<members.count)
    }

    package func childViewCollection(context: RenderContext) -> ChildViewCollection {
        members.childViewCollection(0..<members.count)
    }
}

// MARK: - Subviews Collection Slice

/// A slice of a ``SubviewsCollection``.
///
/// Keeps its parent's indices, as every `Collection` slice does: in
/// `subviews[1...]` the first member is at index 1.
nonisolated public struct SubviewsCollectionSlice: View {
    let members: SubviewMembers
    let bounds: Range<Int>

    @MainActor public var body: some View {
        _SubviewMembersCore(members: members, range: bounds)
    }

    /// As for ``SubviewsCollection``: its members may state one.
    @MainActor public static var _statesSpacingPreference: Bool { true }
}

@MainActor extension SubviewsCollectionSlice: @MainActor RandomAccessCollection {
    public typealias Element = Subview
    public typealias Index = Int
    public typealias Indices = Range<Int>
    public typealias SubSequence = SubviewsCollectionSlice

    /// The index of the first subview in this slice.
    public var startIndex: Int { bounds.lowerBound }

    /// One past the index of the last subview in this slice.
    public var endIndex: Int { bounds.upperBound }

    /// Returns the subview at `position` (in the parent collection's index space).
    public subscript(position: Int) -> Subview {
        Subview(members: members, index: position)
    }

    /// Returns a sub-slice covering the subviews in `bounds`.
    public subscript(bounds: Range<Int>) -> SubviewsCollectionSlice {
        SubviewsCollectionSlice(members: members, bounds: bounds)
    }
}

@MainActor extension SubviewsCollectionSlice: ChildViewProvider, LazyChildViewProvider {
    package func childViews(context: RenderContext) -> [ChildView] {
        members.children(bounds)
    }

    package func childViewCollection(context: RenderContext) -> ChildViewCollection {
        members.childViewCollection(bounds)
    }
}

// MARK: - Drawn Alone

/// A run of members nothing above laid out: stacked vertically, as a
/// `ForEach` that is a view's whole body is.
private struct _SubviewMembersCore: View, Renderable, Layoutable {
    let members: SubviewMembers
    let range: Range<Int>

    var body: Never {
        fatalError("_SubviewMembersCore renders via Renderable")
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ChildView.measureStackedVertically(members.children(range), proposal: proposal, context: context)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        ChildView.renderStackedVertically(members.children(range), context: context)
    }
}
