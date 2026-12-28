//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutSubview.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

// MARK: - Placement Sink

/// Where ``LayoutSubview/place(at:anchor:proposal:)`` records its decisions.
///
/// `LayoutSubview` is a value type whose `place` is non-mutating (SwiftUI's
/// shape, and the one that lets a layout write `subviews[i].place(…)` while
/// iterating), so the decisions have to land somewhere shared. This is that
/// somewhere: one instance per render pass, owned by `_LayoutCore`.
@MainActor
final class LayoutPlacements {
    // Measured in SwiftUI on macOS 15.8: a subview placed again is drawn once,
    // at its last place.
    /// The placement recorded for a subview index, in the order placed, which
    /// is the order the subviews are then rendered in, and so the order Tab
    /// visits them in. It is not the order they are drawn over one another in:
    /// that is the content's (`_LayoutCore.composited`).
    /// One each: a subview placed again is moved, and keeps its turn.
    /// One that `drawsPast` is drawn whole past a layout's edges where it does
    /// not fit them (``LayoutSubviews/placeUnplaced(in:proposal:)``); the rest
    /// are cut at them.
    private(set) var entries: [(index: Int, x: Int, y: Int, proposal: ProposedViewSize, drawsPast: Bool)] = []

    /// Whether the layout wants what it left without a place left undrawn too
    /// (``LayoutSubviews/leaveUnplacedUndrawn()``).
    var leavesUnplacedUndrawn = false

    /// Where in ``entries`` each subview's is, by its index; -1 for none.
    private var slots: [Int] = []

    func record(index: Int, x: Int, y: Int, proposal: ProposedViewSize, drawsPast: Bool = false) {
        while slots.count <= index { slots.append(-1) }
        guard slots[index] < 0 else {
            entries[slots[index]] = (index, x, y, proposal, drawsPast)
            return
        }
        slots[index] = entries.count
        entries.append((index, x, y, proposal, drawsPast))
    }

    /// Whether the subview at `index` has a placement.
    func isPlaced(_ index: Int) -> Bool {
        index < slots.count && slots[index] >= 0
    }
}

// MARK: - The Subviews' Views

/// What the proxies of one layout pass reach: the children, the context they
/// measure and draw in, and where their placements land.
///
/// The proxies are nonisolated, as ``Layout`` is, and the views they measure
/// are the main actor's. A layout is only ever called on the main actor, from
/// the render that drives it, so a proxy asserts that
/// (`MainActor.assumeIsolated`) and reaches the views through this, which,
/// being isolated, may be held by a `Sendable` proxy. The same bridge a
/// `GraphicsContext` crosses to its views (`CanvasViews`).
@MainActor
final class LayoutSubviewsStorage {
    let children: [ChildView]

    /// The context children measure and render in.
    let context: RenderContext

    /// Where `place` records its decisions.
    let placements: LayoutPlacements

    /// The element id of each looped child, resolved only when a subview's
    /// ``LayoutSubview/containerValues`` asks.
    let rowIDs: FlattenedRowIDs<AnyHashable>

    /// For each child, its index among the children `rowIDs` was built over,
    /// when a whole grid row was taken apart into cells; `nil` when the two
    /// lists are one.
    let sourceIndices: [Int]?

    // Decisions B20: spacing resolved per pair.
    /// Whether a subview may state a spacing preference of its own: the
    /// layout content's ``View/_statesSpacingPreference``, a compile-time
    /// chain. Where it is `false`, no subview states one, so ``HStackLayout``
    /// given `spacing: nil` asks none of them — the row of
    /// texts every app writes pays nothing, as an `HStack`'s does.
    let mayStateSpacing: Bool

    init(
        children: [ChildView], context: RenderContext, placements: LayoutPlacements,
        rowIDs: FlattenedRowIDs<AnyHashable>, sourceIndices: [Int]?, mayStateSpacing: Bool
    ) {
        self.children = children
        self.context = context
        self.placements = placements
        self.rowIDs = rowIDs
        self.sourceIndices = sourceIndices
        self.mayStateSpacing = mayStateSpacing
    }
}

// MARK: - Layout Subview

/// A proxy for one of the views a ``Layout`` arranges.
///
/// A layout measures a subview through ``sizeThatFits(_:)`` or
/// ``dimensions(in:)``, then positions it with one of the `place` methods. A
/// subview that is never placed is drawn all the same, as in SwiftUI: centred
/// in the layout's bounds, at the size it takes for the proposal the layout
/// itself was given. Where subviews overlap, a later one in the layout's
/// content is drawn over an earlier one, placed or not, whatever order they
/// were placed in, unless ``View/zIndex(_:)`` says otherwise. To leave a view out,
/// leave it out of the layout's content. A layout that answers a size with no
/// cells in it draws none of its subviews.
///
/// Nonisolated, as ``Layout`` is, so a layout's nonisolated methods can call
/// it. Measuring a subview measures a view, which only the main actor may do,
/// and a layout is always called on the main thread, by the render that drives
/// it: each member asserts the main actor, and traps if called anywhere else.
public struct LayoutSubview: Equatable, Sendable {
    /// This subview's position in its ``LayoutSubviews`` collection.
    let index: Int

    /// The views of the pass this subview belongs to.
    let storage: LayoutSubviewsStorage

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.index == rhs.index && lhs.storage.placements === rhs.storage.placements
    }

    /// The wrapped child.
    @MainActor package var child: ChildView { storage.children[index] }

    /// The context children measure and render in.
    @MainActor var context: RenderContext { storage.context }

    /// This subview's index among the children `rowIDs` was built over —
    /// ``index`` itself unless a grid row was taken apart into cells.
    @MainActor var rowIndex: Int { storage.sourceIndices?[index] ?? index }

    // MARK: - Reading a Subview

    /// The value this subview set for `key`, or the key's default.
    public subscript<K: LayoutValueKey>(key: K.Type) -> K.Value {
        // A value of any type, so not one `assumeIsolated` can return.
        onTheMainThread {
            guard child.providesLayoutValues else { return nil }
            return layoutValue(for: ObjectIdentifier(K.self), in: child.wrappedView) as? K.Value
        } ?? K.defaultValue
    }

    /// The size this subview needs for `proposal`.
    ///
    /// Returns TUI's ``ViewSize`` rather than a bare size: it carries
    /// `isWidthFlexible` / `isHeightFlexible`, which is what SwiftUI layouts
    /// infer by probing three times with `.zero`, `.unspecified` and
    /// `.infinity`. `.width` and `.height` read the same either way.
    public func sizeThatFits(_ proposal: ProposedViewSize) -> ViewSize {
        MainActor.assumeIsolated { child.measure(proposal: proposal, context: context) }
    }

    /// This subview's size and alignment guides for `proposal`.
    ///
    /// Guides a subview set with
    /// ``View/alignmentGuide(_:computeValue:)-(HorizontalAlignment,_)`` are
    /// carried through, so `subview.dimensions(in: p)[.leading]` reports what
    /// the subview asked for rather than the guide's default.
    public func dimensions(in proposal: ProposedViewSize) -> ViewDimensions {
        MainActor.assumeIsolated {
            let size = child.measure(proposal: proposal, context: context)
            let bare = ViewDimensions(width: size.width, height: size.height)
            guard child.providesAlignmentGuide, let provider = alignmentGuideProvider(of: child.wrappedView)
            else { return bare }
            var explicit: [AlignmentKey: Double] = [:]
            for key in provider.explicitAlignmentGuideKeys {
                explicit[key] = provider.explicitAlignmentGuide(for: key, in: bare)
            }
            return ViewDimensions(width: size.width, height: size.height, explicitGuides: explicit)
        }
    }

    /// The value this subview gives `guide` laid out `width` by `height`, and
    /// whether it set it (`ChildView.guide(_:width:height:context:)`): for a
    /// layout in another module that works its own guide arithmetic out,
    /// `GridLayout`.
    @MainActor
    package func guide(_ guide: HorizontalAlignment, width: Int, height: Int) -> (value: Double, isExplicit: Bool) {
        child.guide(guide, width: width, height: height, context: context)
    }

    /// The vertical twin of the horizontal `guide(_:width:height:)`.
    @MainActor
    package func guide(_ guide: VerticalAlignment, width: Int, height: Int) -> (value: Double, isExplicit: Bool) {
        child.guide(guide, width: width, height: height, context: context)
    }

    /// The spacing this subview prefers between itself and the next view.
    ///
    /// A ``ViewSpacing``: for every view, one column beside it and no row above
    /// or below, which is what TUI's stacks put between views; for a
    /// subview that is itself a ``Layout``, what its
    /// ``Layout/spacing(subviews:cache:)`` says — through the wrappers that
    /// move none of its edges, and through padding on the edges it does not
    /// pad, as SwiftUI's is.
    public var spacing: ViewSpacing {
        MainActor.assumeIsolated { statedSpacing(of: child, context: context) ?? ViewSpacing() }
    }

    /// The container values associated with this subview.
    ///
    /// What ``View/containerValue(_:_:)`` and ``View/tag(_:includeOptional:)``
    /// wrote on it, read through any modifiers that are not containers; a
    /// `ForEach` row is also tagged with its element's `id`, unless it tags
    /// itself. A value written inside a container this subview holds — a
    /// `VStack`, another layout — is not this subview's: it stops there.
    public var containerValues: ContainerValues {
        // Not `Sendable`, so not one `assumeIsolated` can return.
        onTheMainThread {
            ContainerValues(of: child, implicitTag: storage.rowIDs.elementID(ofChildAt: rowIndex))
        }
    }

    // MARK: - Placing a Subview

    /// Places this subview so that `anchor` lands on `position`.
    ///
    /// The SwiftUI-shaped placement, with a ``CellPoint`` for SwiftUI's
    /// `CGPoint`. `position` is a whole cell; `anchor` is fractional, because
    /// it is multiplied by the subview's size and then **floored once** to a
    /// cell — the arithmetic ``AlignmentID`` explains at length. Doing that
    /// subtraction yourself against a pre-floored midpoint floors twice and
    /// lands a cell off in a quarter of cases, which is why ``CellRect`` has
    /// no `midX`. When the target is a region rather than a point, prefer
    /// ``place(in:anchor:proposal:)``.
    ///
    /// ```swift
    /// subview.place(at: bounds.origin, proposal: .unspecified)
    /// subview.place(at: CellPoint(x: x, y: bounds.y), anchor: .top, proposal: .unspecified)
    /// ```
    ///
    /// - Parameters:
    ///   - position: The cell `anchor` should land on, in the bounds passed to
    ///     `placeSubviews`.
    ///   - anchor: The point *within the subview* that meets `position`.
    ///     Defaults to `.topLeading`, which needs no arithmetic at all.
    ///   - proposal: The size to offer the subview.
    public func place(at position: CellPoint, anchor: UnitPoint = .topLeading, proposal: ProposedViewSize) {
        MainActor.assumeIsolated {
            let size = child.measure(proposal: proposal, context: context)
            // `Int(cells:)`, not `Int(_:)`: a `UnitPoint` holds whatever the app
            // computed (`index / (count - 1)` with one element is NaN), and the
            // product is held, not the anchor, as anchors outside 0...1 are legal.
            // And held as a stated length: the placement is where the subview is
            // composited, and a canvas grown to 2^30 rows is no better than a trap.
            let x = Int(cells: (Double(position.x) - anchor.x * Double(size.width)).rounded(.down)).heldToStatedLength
            let y = Int(cells: (Double(position.y) - anchor.y * Double(size.height)).rounded(.down)).heldToStatedLength
            storage.placements.record(index: index, x: x, y: y, proposal: proposal)
        }
    }

    /// Places this subview within `bounds` at `anchor`.
    ///
    /// TUI-specific, and the one to reach for when the answer is "centre
    /// this in that" — the overwhelmingly common case, and the one that is easy
    /// to get wrong by hand. The subview's anchor point meets the region's, in
    /// a single flooring step, and the result is clamped inside the region so a
    /// subview larger than its bounds is never pushed off the leading edge.
    ///
    /// - Parameters:
    ///   - bounds: The region to place within.
    ///   - anchor: The point of both the subview and the region that meet.
    ///   - proposal: The size to offer the subview.
    public func place(in bounds: CellRect, anchor: UnitPoint, proposal: ProposedViewSize) {
        MainActor.assumeIsolated {
            let size = child.measure(proposal: proposal, context: context)
            // Converted with `Int(cells:)` BEFORE the clamp below, which a trap in
            // `Int(_:)` never reached.
            let x = Int(cells: (anchor.x * Double(bounds.width - size.width)).rounded(.down))
            let y = Int(cells: (anchor.y * Double(bounds.height - size.height)).rounded(.down))
            storage.placements.record(
                index: index,
                x: bounds.x + min(max(0, x), max(0, bounds.width - size.width)),
                y: bounds.y + min(max(0, y), max(0, bounds.height - size.height)),
                proposal: proposal)
        }
    }
}

// MARK: - Layout Subviews

/// The collection of views a ``Layout`` arranges.
///
/// A `RandomAccessCollection` of ``LayoutSubview``, so the usual `for`, `map`,
/// `enumerated()` and slicing all work. `Sendable`, as SwiftUI's is: a layout
/// may keep it in its cache.
public struct LayoutSubviews: RandomAccessCollection, Equatable, Sendable {
    public typealias Element = LayoutSubview
    public typealias Index = Int
    public typealias Indices = Range<Int>

    /// The views of this pass.
    let storage: LayoutSubviewsStorage

    /// How many subviews there are, kept here so counting asks no actor.
    private let subviewCount: Int

    @MainActor
    init(
        children: [ChildView], context: RenderContext, placements: LayoutPlacements,
        rowIDs: FlattenedRowIDs<AnyHashable>, sourceIndices: [Int]? = nil, mayStateSpacing: Bool = true
    ) {
        storage = LayoutSubviewsStorage(
            children: children, context: context, placements: placements, rowIDs: rowIDs,
            sourceIndices: sourceIndices, mayStateSpacing: mayStateSpacing)
        subviewCount = children.count
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool { lhs.storage === rhs.storage }

    public var startIndex: Int { 0 }
    public var endIndex: Int { subviewCount }

    public subscript(index: Int) -> LayoutSubview {
        precondition(indices.contains(index), "Index out of range")
        return LayoutSubview(index: index, storage: storage)
    }

    /// The children the subviews stand for.
    @MainActor var children: [ChildView] { storage.children }

    /// The context the children measure and render in.
    @MainActor var context: RenderContext { storage.context }

    /// Where the subviews' placements land.
    @MainActor var placements: LayoutPlacements { storage.placements }

    /// Whether a subview may state a spacing preference of its own
    /// (``LayoutSubviewsStorage/mayStateSpacing``).
    @MainActor var mayStateSpacing: Bool { storage.mayStateSpacing }

    /// The explicit values the placed subviews give `query`'s guide, each
    /// moved by where it was placed, merged by the guide's rule — the default
    /// ``Layout/explicitAlignment(of:in:proposal:subviews:cache:)-(HorizontalAlignment,_,_,_,_)``.
    /// A subview the layout did not place counts where it is drawn, at the
    /// centre (``placeUnplaced(in:proposal:)``).
    @MainActor
    package func mergedExplicitGuide(_ query: AlignmentGuideQuery) -> Double? {
        let entries = placements.entries
        let placedChildren = entries.map { children[$0.index] }
        let frames = entries.map { entry -> (x: Int, y: Int, width: Int, height: Int) in
            let size = children[entry.index].measure(proposal: entry.proposal, context: context)
            return (
                x: entry.x, y: entry.y,
                width: Swift.min(size.width, entry.proposal.width ?? size.width),
                height: Swift.min(size.height, entry.proposal.height ?? size.height)
            )
        }
        return TUIFoundation.mergedExplicitGuide(query, of: placedChildren, frames: frames, context: context)
    }

    // Probe: `Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED, LAYOUT-ORDER)/layoutplace.out`:
    // an unplaced subview is centred on the bounds' centre, past their edges
    // when it is the larger, and is sized by the proposal the layout was given,
    // not by its bounds. It is drawn in its turn in the content, as every
    // subview is (`_LayoutCore.composited`), though it is rendered, and so
    // visited by Tab, after those that were placed.
    /// Gives every subview `placeSubviews` left without a place the one
    /// SwiftUI gives it: centred in `bounds`, offered `proposal`, the layout's
    /// own. Called after every `placeSubviews`, so the draw, a guide's merge
    /// and a pulled view's serving all see the same places.
    ///
    /// The centre is floored once, as ``LayoutSubview/place(in:anchor:proposal:)``
    /// floors it, and is not held inside the bounds: a subview larger than they
    /// are hangs over both edges. A spacer is skipped: it draws nothing
    /// wherever it is, and `ZStackLayout` leaves its spacers unplaced.
    ///
    /// In bounds with no cells, those of a layout that answers a zero width or
    /// height, the centre is a point or an edge and the subview is drawn round
    /// it, past the layout and over what is there, as SwiftUI draws it.
    @MainActor
    package func placeUnplaced(in bounds: CellRect, proposal: ProposedViewSize) {
        let placements = placements
        guard placements.entries.count < count, !placements.leavesUnplacedUndrawn else { return }
        let hasNoCells = bounds.width <= 0 || bounds.height <= 0
        for subview in self where !placements.isPlaced(subview.index) && !subview.child.isSpacer {
            let offer = hasNoCells ? offerWhereNoRoomIsLeft(to: subview.child, of: proposal) : proposal
            let size = subview.child.measure(proposal: offer, context: context)
            let x = Int(cells: (Double(bounds.width - size.width) / 2).rounded(.down)).heldToStatedLength
            let y = Int(cells: (Double(bounds.height - size.height) / 2).rounded(.down)).heldToStatedLength
            placements.record(
                index: subview.index, x: bounds.x + x, y: bounds.y + y, proposal: offer, drawsPast: hasNoCells)
        }
    }

    /// `proposal`, with `child`'s ideal size on each side it leaves no room:
    /// what a subview with no place is offered in a layout of no size.
    ///
    /// SwiftUI offers it what the layout was offered. A container here draws a
    /// layout in the room it measured, so one that answered a height of zero
    /// is drawn with zero rows, and what it was offered before that is no
    /// longer known. Its ideal size is what the subview takes of any offer big
    /// enough. One with none, that fills what it is given (a `Color`), keeps
    /// the zero, and draws nothing.
    @MainActor
    private func offerWhereNoRoomIsLeft(to child: ChildView, of proposal: ProposedViewSize) -> ProposedViewSize {
        var offer = proposal
        let budget = naturalExtentStartingBudget(forVisible: 0)
        if proposal.width == 0 {
            var probe = context.askingIdealWidth()
            probe.availableWidth = budget
            if proposal.height == 0 { probe.availableHeight = budget }
            let height = proposal.height == 0 ? nil : proposal.height
            let ideal = child.measure(proposal: ProposedViewSize(width: nil, height: height), context: probe)
            if ideal.width < budget { offer.width = ideal.width }
        }
        if proposal.height == 0 {
            var probe = context
            probe.availableWidth = offer.width ?? context.availableWidth
            probe.hasExplicitHeight = false
            let ideal = naturalExtent(along: .vertical, context: probe, startingBudget: budget) {
                child.measure(proposal: ProposedViewSize(width: offer.width, height: nil), context: $0)
            }
            if !ideal.fillsBudget { offer.height = ideal.size.height }
        }
        return offer
    }

    /// Leaves the subviews this layout gives no place undrawn, where every
    /// other layout's are drawn at its centre: for a layout of the framework's
    /// whose arrangement has no room for a view at all, a lazy grid with no
    /// columns.
    @MainActor
    package func leaveUnplacedUndrawn() {
        placements.leavesUnplacedUndrawn = true
    }

    // Probe: `Tools/SwiftUIProbes/Stack spacing per pair/distances.out`, the
    // `merging()` row.
    /// Every subview's spacing preference merged on every edge, or
    /// ``ViewSpacing/zero`` when there are none — the default
    /// ``Layout/spacing(subviews:cache:)``, the grid's included.
    ///
    /// Merged from the default rather than from `.zero`: a stated edge
    /// outweighs a default one (``ViewSpacing``), so starting from `.zero` would
    /// answer `.zero` for every layout.
    ///
    /// An `EmptyView` member is left out (`isEmptyMember`): SwiftUI does not
    /// count one as a subview, so it states nothing there, and a layout whose
    /// only members are empty — its empty content resolves to one `EmptyView`
    /// here — answers `.zero`, as SwiftUI's with no subviews does (measured).
    /// Taken in, its default edges were harmless in a merge,
    /// but stating `.zero` for it let one `else { EmptyView() }` decide the
    /// whole merge.
    @MainActor
    package var mergedSpacing: ViewSpacing {
        var merged = ViewSpacing()
        var mergedAny = false
        for subview in self where !isEmptyMember(subview.child) {
            merged.formUnion(subview.spacing)
            mergedAny = true
        }
        return mergedAny ? merged : .zero
    }

    /// The layout direction inherited by the container view — always
    /// left-to-right, until TUI supports right-to-left (see
    /// ``EnvironmentValues/layoutDirection``).
    public var layoutDirection: LayoutDirection {
        MainActor.assumeIsolated { storage.context.environment.layoutDirection }
    }
}

// MARK: - Main-thread access

/// `body`'s result, from nonisolated code that is running on the main thread.
///
/// `MainActor.assumeIsolated` without its `Sendable` bound on the result: a
/// layout value or a subview's container values may be of any type, and the
/// caller, a ``LayoutSubview`` member, is always on the main thread, where a
/// layout is called. Traps, as `assumeIsolated` does, anywhere else.
///
/// The cast is the one `assumeIsolated` makes itself: `@MainActor` is no part
/// of a synchronous closure's representation, so this calls `body` as it is,
/// with no thunk. It is not a hop to the main actor.
@inline(__always)
func onTheMainThread<T>(_ body: @MainActor () -> T) -> T {
    MainActor.preconditionIsolated()
    return withoutActuallyEscaping(body) { body in
        unsafe unsafeBitCast(body, to: (() -> T).self)()
    }
}
