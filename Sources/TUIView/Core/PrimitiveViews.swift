//  🖥️ TUI — A Terminal UI framework for Swift
//  PrimitiveViews.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - EmptyView

/// A view that displays no content.
///
/// `EmptyView` is useful for placeholders or when a view
/// should display nothing under certain conditions.
///
/// ```swift
/// if showContent {
///     Text("Content")
/// } else {
///     EmptyView()
/// }
/// ```
nonisolated public struct EmptyView: View, Equatable, Sendable {
    /// Creates an empty view.
    ///
    /// `nonisolated`, as SwiftUI's is: it makes nothing, and a shape's
    /// `stroke(_:lineWidth:antialiased:)` — nonisolated in SwiftUI and here —
    /// hands one over as the stroke's background.
    nonisolated public init() {}

    @MainActor public var body: Never {
        fatalError("EmptyView has no body")
    }
}

// MARK: - ConditionalView

/// A view that represents either the true or false branch of a conditional.
///
/// This type is used internally by `ViewBuilder` for if-else statements.
///
/// - Important: This is framework infrastructure. Created automatically by
///   `@ViewBuilder` for `if`/`else` branches. Do not instantiate directly.
nonisolated public enum ConditionalView<TrueContent: View, FalseContent: View>: View {
    /// The true branch was executed.
    case trueContent(TrueContent)

    /// The false branch was executed.
    case falseContent(FalseContent)

    @MainActor public var body: Never {
        fatalError("ConditionalView renders its children directly")
    }

    /// Either branch's answer: the type cannot tell which one a value holds.
    @MainActor public static var _providesAlignmentGuide: Bool {
        TrueContent._providesAlignmentGuide || FalseContent._providesAlignmentGuide
    }

    /// Either branch's answer, as for a guide.
    @MainActor public static var _statesSpacingPreference: Bool {
        TrueContent._statesSpacingPreference || FalseContent._statesSpacingPreference
    }
}

// MARK: - ViewArray

/// A view that contains an array of identical views.
///
/// This type is used internally by `ViewBuilder` for for-in loops.
///
/// ```swift
/// ForEach(items) { item in
///     Text(item.name)
/// }
/// ```
///
/// - Important: This is framework infrastructure. Created automatically by
///   `@ViewBuilder` for array content. Do not instantiate directly.
nonisolated public struct ViewArray<Element: View>: View {
    /// The contained views.
    let elements: [Element]

    /// Creates a ViewArray from an array of views.
    ///
    /// - Parameter elements: The views this container holds.
    public init(_ elements: [Element]) {
        self.elements = elements
    }

    @MainActor public var body: Never {
        fatalError("ViewArray renders its children directly")
    }
}

// MARK: - AnyView

/// A type-erased view for conditional returns.
///
/// Use `AnyView` when you need to return different view types
/// from a conditional expression.
///
/// ```swift
/// func content(showDetail: Bool) -> AnyView {
///     if showDetail {
///         return AnyView(DetailView())
///     } else {
///         return AnyView(SummaryView())
///     }
/// }
/// ```
nonisolated public struct AnyView: View {
    /// The wrapped child, stored as a single existential so the (often large,
    /// deeply-generic) view value is boxed ONCE here rather than captured into a
    /// pair of escaping measure / render closure contexts. The `Renderable` /
    /// `Layoutable` conformances open it back to the concrete type via implicit
    /// existential opening — identical dispatch to the old captured closures.
    /// Mirrors `ChildView` (see `ChildInfo.swift`).
    ///
    /// The value hash reads it as the plan reads any existential field: its
    /// content's type, then the content by its own plan — opened from the
    /// existential by Swift, never read out of its container, and never the
    /// address of the box holding it, which names a value only while that
    /// value is alive (a freed box's comes straight back for the next one).
    /// The type is mixed because nothing else in the key says it: the key's
    /// own view type is `AnyView` for every erased view.
    private let view: any View

    /// The type of the view this erases: what a control asks to know whether
    /// a label it holds erased is a `Text` (`_ButtonStyleBody`).
    package var erasedViewType: any View.Type { type(of: view) }

    /// Creates an AnyView wrapping the given view.
    ///
    /// - Parameter view: The view to type-erase.
    public init<V: View>(_ view: V) {
        self.view = view
    }

    /// Creates an AnyView wrapping the given view — SwiftUI's labelled
    /// spelling of ``init(_:)``, which generic code reaches for when the
    /// unlabelled one would be ambiguous.
    ///
    /// - Parameter view: The view to type-erase.
    public init<V: View>(erasing view: V) {
        self.init(view)
    }

    @MainActor public var body: Never {
        fatalError("AnyView renders via Renderable")
    }

    /// The view this one erases — for a container that reads its content's
    /// structure (a `Form`'s rows) to see through the erasure, as it sees
    /// through a `Group`.
    @MainActor package var erasedView: any View { view }

    /// Whether two erased views compare equal: the same type erased, and the
    /// two values equal by that type's comparison (``ValueHashPlans/comparison(for:)``),
    /// or `false` when it has none.
    ///
    /// Not a conformance to ``_ValueComparing``, which would make every view
    /// holding an `AnyView` comparable, and so memoized, at once: a type that
    /// holds one asks here for its own field (a `Button`'s label).
    package nonisolated static func valuesEqual(
        _ lhs: Self, _ rhs: Self, strict: Bool, plans: ValueHashPlans
    ) -> Bool {
        func same<T: View>(_ left: T) -> Bool {
            guard let right = rhs.view as? T else { return false }
            return plans.comparison(for: T.self)?.equal(left, right, strict: strict, plans: plans) ?? false
        }
        return same(lhs.view)
    }

    /// Whether two erased views compare equal as parts of a re-checked row:
    /// the same type erased, and the two equal by ``RowPartComparison``.
    package nonisolated static func partsEqual(_ lhs: Self, _ rhs: Self, by parts: RowPartComparison) -> Bool {
        func same<T: View>(_ left: T) -> Bool {
            guard let right = rhs.view as? T else { return false }
            return parts(left, right)
        }
        return same(lhs.view)
    }
}

// MARK: - ConditionalView's Value

@MainActor extension ConditionalView: _ValueHashing {
    /// The branch, then its content by its own plan — read by a `switch`,
    /// never from the case's byte, and never the other branch's payload,
    /// which holds whatever the memory held before. `nonisolated`, as every
    /// step is (see `ValueHashPlans`).
    package nonisolated static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        switch unsafe pointer.assumingMemoryBound(to: Self.self).pointee {
        case .trueContent(let content):
            hash = mixHashWord(hash, ValueHashMark.firstBranch)
            return plans.mixValue(content, into: &hash)
        case .falseContent(let content):
            hash = mixHashWord(hash, ValueHashMark.secondBranch)
            return plans.mixValue(content, into: &hash)
        }
    }
}

// MARK: - AnyView Rendering

@MainActor extension AnyView: Renderable {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // A chain of these built at run time passes no `body` on the way down,
        // the other place the draw's guard is (`renderToBuffer(_:context:)`).
        if !StackGuard.hasHeadroom() { return DepthLimit.drawn(AnyView.self, context: context) }
        let buffer = drawingContent(noting: context, comparing: true) { TUIView.renderToBuffer(view, context: $0) }
        // Its content drew at this identity, unchanged: a transition in it
        // left the picture a slot that held this `AnyView` would play. Said
        // here, by value, because the slot knows only the type `AnyView`.
        context.noteDepartureDrawnWhole(byErasing: type(of: view))
        return buffer
    }
}

// MARK: - AnyView Cache Coherency

@MainActor extension AnyView {
    /// The context the content is drawn and measured in, after telling the
    /// render cache what TYPE of content it is.
    ///
    /// An `AnyView` draws its content at its own identity, and so does every
    /// modifier inside it. Swapping the content for one of another type —
    /// `AnyView(row.foregroundStyle(.red))` one frame, `AnyView(row)` the next,
    /// the usual type-erased conditional — therefore leaves every memo below
    /// at the identity it had, keyed by a value that did not change. It was
    /// served drawn in the style of the content that had gone. The type is
    /// noted (`RenderCache.noteErasedContent`), and a change clears the
    /// subtree, on whichever walk sees it first.
    ///
    /// Not by giving the content a child identity named by its type, which is
    /// what SwiftUI's identity amounts to: a node built on every visit cost
    /// `anyview` +21% and `deep` +5.8%, where this costs a table probe.
    ///
    /// The depth goes up for the content, as an environment modifier's does,
    /// so two `AnyView`s nested at one identity note under two keys rather
    /// than the outer answering for both.
    ///
    /// Asked by every path the content takes: drawn whole (the render and the
    /// measure), and taken apart into its views (`childViews(context:)`),
    /// whose views sit below this identity too.
    ///
    /// A render, and a render's walk of its views, notes the type with the
    /// state storage too (`comparing`), which drops the state the content
    /// made when the type changes: content of another type is a new view, as
    /// SwiftUI makes it (``StateStorage/noteErasedContentDrawn(_:at:depth:handsOverMembers:)``).
    /// The cache is cleared again then, for the measures this pass made
    /// before the draw, which read the state that has gone. A measure never
    /// compares: it must not drop state.
    package func contentContext(
        noting context: RenderContext, comparing: Bool = false, handsOverMembers: Bool = false
    ) -> RenderContext {
        var contentContext = context
        contentContext.environmentApplicationDepth += 1
        let erasedType = ObjectIdentifier(type(of: view))
        let depth = context.environmentApplicationDepth
        let cache = context.renderCache
        if comparing, !context.isMeasuring, let storage = context.stateStorage,
            storage.noteErasedContentDrawn(
                erasedType, at: context.identity, depth: depth, handsOverMembers: handsOverMembers)
        {
            cache?.clearAffected(by: context.identity)
        }
        guard let cache else { return contentContext }
        if cache.noteErasedContent(erasedType, identity: context.identity, depth: depth) {
            cache.clearAffected(by: context.identity)
        }
        return contentContext
    }

    /// `body` run on the context the content is drawn or measured in
    /// (``contentContext(noting:comparing:handsOverMembers:)``), with the
    /// state storage told that what is made meanwhile is the content's
    /// (``StateStorage/beginErasedContent(_:at:depth:)``): what a change of
    /// type drops.
    @inline(__always)
    func drawingContent<R>(
        noting context: RenderContext, comparing: Bool, _ body: (RenderContext) -> R
    ) -> R {
        let contentContext = contentContext(noting: context, comparing: comparing)
        guard let storage = context.stateStorage else { return body(contentContext) }
        storage.beginErasedContent(
            ObjectIdentifier(type(of: view)), at: context.identity, depth: context.environmentApplicationDepth)
        defer { storage.endErasedContent() }
        return body(contentContext)
    }
}

// MARK: - EmptyView Rendering

// MARK: - EmptyView as Content With No Members

// Measured 2026-09-24 and 2026-10-18: Tools/SwiftUIProbes/Alignment
// guides/layout1.out, case D.
/// No views, to a container that resolves its content as views: a stack, a
/// layout, a grid, a list. SwiftUI treats `EmptyView` as it treats a `nil`, so
/// a modifier on one has nothing to apply to — `EmptyView().frame(height: 50)`
/// and `EmptyView().padding(20)` add nothing to a `VStack` (measured on macOS
/// 15.8). As a provider of none, it is reached through
/// every wrapper that hands its content's members on (``ContentRewrapping``,
/// a ``ModifiedView``), as a `nil` already was. Drawn on its own — a sheet's
/// whole content, say — it is still a view that draws nothing.
@MainActor extension EmptyView: ChildViewProvider {
    package func childViews(context: RenderContext) -> [ChildView] { [] }

    /// It hands its container its members — none — so a view of the app's own
    /// whose body is an `EmptyView` is none too, as SwiftUI counts it.
    public static var _handsOverChildren: Bool { true }

    /// It states no spacing, having nothing to space: stated, not the default
    /// (``View/_handsOverChildren``), which would put every row holding an
    /// `if`/`else` with an `EmptyView` arm on the per-pair path.
    public static var _statesSpacingPreference: Bool { false }
}

@MainActor extension EmptyView: Renderable {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        FrameBuffer()
    }
}

// MARK: - ConditionalView Child Flattening

/// A conditional's active branch flattens into the enclosing stack — SwiftUI
/// semantics: `if`/`else` around a `ForEach` (or several views) contributes
/// the branch's CHILDREN to the parent, it does not bundle them into one
/// opaque block. Without this, a `ForEach` under an `if` reached the
/// bare-`ForEach` render path, which is deliberately empty (`ForEach` has no
/// standalone rendering), and the rows silently vanished.
@MainActor extension ConditionalView: ChildViewProvider {
    package func childViews(context: RenderContext) -> [ChildView] {
        switch self {
        case .trueContent(let content):
            resolveChildViews(from: content, context: context)
        case .falseContent(let content):
            resolveChildViews(from: content, context: context)
        }
    }

    /// The branch step `renderToBuffer` applies, made available to the
    /// FLATTENING path — which is the one a stack takes, and which had no way
    /// to tell the branches apart. The labels match that method's exactly, or
    /// an identity built by one would not equal an identity built by the other.
    package var identityBranchLabel: String? {
        switch self {
        case .trueContent: "true"
        case .falseContent: "false"
        }
    }
}

/// An optional view (an `if` without `else`) flattens the same way: present
/// content contributes its children, `nil` contributes nothing — *unless* what
/// was there is still leaving.
///
/// ## Why `nil` is sometimes not nothing
///
/// A removal transition has no view to play it: the body no longer produces
/// one. What plays it is whatever still stands in its place, and for an
/// optional rendered directly (a page's body, a modifier's content) that is the
/// `nil` itself — see ``DepartureStore``.
///
/// Flattening took even that away. `if` inside a stack is the commonest way a
/// view comes and goes, and flattening `nil` to *no children at all* meant the
/// instant the condition went false there was no slot left to draw into: such
/// views animated in and jumped out. So a `nil` that something is still leaving
/// from keeps one slot — a `DepartureSlot`, drawing the picture that view left
/// behind — until the removal has played out, and then goes back to
/// contributing nothing. Whether the slot takes room is the container's
/// business: an eager stack gives the room back at once and draws the slot
/// where the view was (`StackGlide`).
///
/// The slot borrows `Wrapped`'s identity rather than `Optional`'s, so it lands
/// on exactly the address the present view rendered at and finds what that view
/// left behind. It is claimed only when the store confirms a live departure at
/// that address, LEFT BY a view of that type or by one inside it that it draws
/// unchanged (`departingPictureType(heldAs:)`) — the transition must be the
/// view the `if` held, give or take wrappers that draw nothing of their own,
/// or the picture would be drawn without what stood around it (see
/// `DepartureStore.departing(at:ofType:nowNanos:frameAnimation:)`). The
/// store's emptiness is checked first, which is what keeps every `nil` in every
/// app that animates nothing costing exactly what it did before.
///
/// ## The present view is addressed the way the `nil` will be
///
/// "Exactly the address the present view rendered at" holds only if the
/// present view is given that address outright, as `(Wrapped, 0)` under the
/// context this is handed — the same child the `nil` below builds. Handed over
/// as a bare child instead, its address was worked out later from whatever it
/// had become by then, and two ordinary shapes made that something else:
///
/// - Under a wrapper that distributes over its content's members (`.frame`,
///   `.opacity`, `.disabled` — ``ContentRewrapping``), the member is re-wrapped
///   before anything addresses it, so it rendered as `FlexibleFrameView<Wrapped>`
///   while the `nil` looked for `Wrapped`. `(show ? panel : nil).frame(…)` in a
///   stack animated in and jumped out.
/// - As a container's only content, or a lone branch's, a bare child is
///   TRANSPARENT — it renders at the container's own identity — while the
///   `nil` claims a step below it. `VStack { if show { panel } }` did the same.
///
/// Content that is itself a provider still flattens through that provider, and
/// its members are addressed by it rather than by this. Where it holds ONE view
/// with nothing drawn between — a nested `if`, a `Group` of one view, an
/// `if`/`else` — the provider says where it put that view
/// (`DepartingSlotAddressing`), and the `nil` claims that instead. A `Group`
/// of one view comes back transparent, so it is pinned to `(its type, 0)` here,
/// the step a tuple splice would give it, or as a container's only content it
/// rendered at the container's own identity. Content with several members (a
/// tuple, a `ForEach`) has no single slot to keep; `View.transition(_:)`
/// lists it among the removals that still jump.
///
/// Unless the transition is written on the structure itself, `Group { a; b
/// }.transition(t)`: it is put round each member, and each leaves a picture of
/// its own, at the member's address, which only this side knows. So the
/// present view records the members it hands over, and the `nil` keeps a slot
/// for each still leaving (`StateStorage.departingTransitionedMembers(at:context:)`).
extension Optional: ChildViewProvider where Wrapped: View {
    package func childViews(context: RenderContext) -> [ChildView] {
        switch self {
        case .some(let wrapped):
            guard let provider = wrapped as? ChildViewProvider, !provider.staysWhole(in: context) else {
                // A view of the app's own whose body is several views is those
                // views, at the identity it would have drawn at.
                if Wrapped._handsOverChildren,
                    let members = compositeMembers(
                        of: wrapped, context: context.withChildIdentity(erasedType: Wrapped.self, index: 0))
                {
                    return members
                }
                let child = ChildView(wrapped, childIndex: 0)
                let pictureType = departingPictureType(heldAs: Wrapped.self)
                guard DefaultTransition.applies(toPictureType: pictureType) else {
                    // Drawn by the stack, below this identity.
                    DefaultTransition.held(scope: context.identity, drawnAt: nil, context: context)
                    return [child]
                }
                return [child.transitioningByDefault()]
            }
            let resolved = resolveChildViews(from: wrapped, as: provider, context: context)
            let children =
                resolved.count == 1 ? [resolved[0].addressedIfTransparent(under: context.identity)] : resolved
            // The members are held as one view is (`DefaultTransition.held`),
            // so that the render that finds the `if` empty drops their state.
            // And where a transition written on the structure was put round
            // each member, the `nil` finds them only by what was handed over
            // here. Static, by `Wrapped`; on a render only.
            if !context.isMeasuring, let storage = context.stateStorage, !storage.isDrawingThrowaway {
                storage.holdProvidedMembers(
                    children, at: context.identity,
                    transitioned: !DefaultTransition.applies(toPictureType: departingPictureType(heldAs: Wrapped.self)))
            }
            return children
        case .none:
            let pictureType = departingPictureType(heldAs: Wrapped.self)
            if DefaultTransition.applies(toPictureType: pictureType) {
                DefaultTransition.absent(scope: context.identity, pictureType: pictureType, context: context)
            } else {
                DefaultTransition.emptied(scope: context.identity, context: context)
            }
            // The fast path, and all an app that animates nothing pays.
            guard let storage = context.stateStorage, !storage.departures.isEmpty else { return [] }
            // A transition written on the structure: a slot for each member
            // still leaving, where the present `if` handed it over.
            if !DefaultTransition.applies(toPictureType: pictureType),
                let members = storage.departingTransitionedMembers(at: context.identity, context: context)
            {
                return members
            }
            // The present view's address — `(Wrapped, 0)` for a plain view,
            // wherever its provider put it otherwise. A splice keeps a
            // positional child's inner index and a resolved child's identity,
            // so both land on the same step under the same parent.
            return TUIView.departingSlot(
                heldAs: Wrapped.self, context: context, transparentAtScope: false
            ).map { [$0] } ?? []
        }
    }
}

// MARK: - ConditionalView Rendering

@MainActor extension ConditionalView: Renderable {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let isTrueBranch: Bool
        switch self {
        case .trueContent: isTrueBranch = true
        case .falseContent: isTrueBranch = false
        }
        let branchContext = context.withBranchIdentity(Self.branchLabel(isTrueBranch))
        // A branch left earlier in this walk loses its state before it draws
        // again: a correction drawing a subtree again with another answer may
        // take it back (``StateStorage/dropLeftBranch(_:)``).
        context.stateStorage?.settleLeftBranch(beforeDrawing: branchContext.identity)
        let buffer: FrameBuffer
        switch self {
        case .trueContent(let content): buffer = TUIView.renderToBuffer(content, context: branchContext)
        case .falseContent(let content): buffer = TUIView.renderToBuffer(content, context: branchContext)
        }

        // A measure records nothing and invalidates NOTHING. Measuring must
        // not mutate persistent state, and a measure that reaches this path
        // does — `_ButtonCore` (and every other `measureFixedByRendering`
        // view) measures by rendering, so a plain `Button` inside an `if` ran
        // a full sweep of the state store on every measure of every frame. It
        // was also pure waste: the branch that is about to flip is
        // invalidated by the RENDER, so dropping the inactive branch's state
        // early cannot change what any frame contains.
        guard !context.isMeasuring, let stateStorage = context.stateStorage else { return buffer }

        // Drawn whole, this conditional is what it draws, and an `if` holding it
        // finds what its branch left here (`if a { if c { X.transition(t) } else { Y } }`).
        context.noteDepartureDrawnWhole(
            of: isTrueBranch ? TrueContent.self : FalseContent.self, at: branchContext.identity, by: Self.self)

        // The branch taken is recorded, in one access, and under an animated
        // change it fades in while the branch left goes — at once, or by a
        // transition of its own (`BranchTransition`).
        let (flipped, drawn) = present(buffer, isTrueBranch: isTrueBranch, context: context, storage: stateStorage)

        // Only when the case actually FLIPPED since the last rendered frame is
        // the now-inactive branch invalidated. On a non-flip frame the
        // inactive branch was never rendered (or was already pruned by
        // `endRenderPass` when it last left the tree), so it holds no persisted
        // state and dropping it would find nothing — eliding it, and the
        // branch identity-node alloc it needs, is byte-identical. Only a flip
        // queues the branch, swept with every other branch the walk left
        // (``StateStorage/dropLeftBranch(_:)``): one sweep of the state
        // storage for a frame in which five hundred rows' `if`s change arm,
        // not five hundred.
        //
        // After the branch taken has drawn, not before: it draws under its own
        // branch's identity, and the other's state is no part of it. Inside
        // `keepsStateWhileHidden()` the branch left keeps its state: the flip
        // is still recorded, and the state is left for the retained subtree
        // to keep.
        //
        // The branch's identity itself too: the view the branch held draws
        // at it, and a composite's `@State` is kept at its own identity. The
        // prune at the pass's end took that state wherever nothing retains
        // it, but under a container that keeps its subtree's — a lazy stack,
        // a `List`, a `Table` — the view came back with it, where SwiftUI's
        // starts afresh (lane MODALS's probe).
        if flipped {
            let left = context.identity.branch(Self.branchLabel(!isTrueBranch))
            if context.environment.keepsHiddenState {
                stateStorage.noteHiddenBranch(left)
            } else {
                stateStorage.dropLeftBranch(left)
            }
        }
        return drawn
    }
}

// MARK: - ViewArray Rendering

@MainActor extension ViewArray: Renderable, ChildInfoProvider {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        FrameBuffer(verticallyStacking: childInfos(context: context).compactMap(\.buffer))
    }

    package func childInfos(context: RenderContext) -> [ChildInfo] {
        elements.enumerated().map { index, element in
            makeChildInfo(
                for: element,
                context: context.withChildIdentity(type: type(of: element), index: index)
            )
        }
    }
}

// MARK: - Transparent-wrapper Layout

// These wrappers impose no geometry of their own — their size is exactly
// the size of the view they wrap. Declaring `Layoutable` (forwarding the
// measurement to the child) keeps the wrapped subtree out of measureChild's
// render-to-measure fallback, which would otherwise render it to measure it
// (historically twice — a second render probed flexibility, since retired) on
// top of the real render. The render paths are unchanged, so output is
// identical; only the measure pass gets cheaper.

// AnyView forwards its measurement to the wrapped view (opening the stored
// `any View` existential to its concrete type), so its type-erased subtree is
// measured structurally — like the transparent wrappers above — instead of
// through measureChild's render-to-measure fallback (which rendered the whole
// erased subtree to measure it). This is behaviour-correct: the flexibility
// contract (`ViewSize`) settled that `sizeThatFits` is canonical and the
// fallback's old "+8" probe *over-reported* flexibility for wrapping content;
// with the stacks/containers reconciled to the contract, the forwarded measure
// agrees with the render (the measure/render equivalence harness — the oracle —
// covers AnyView(Text) and AnyView(flexFrame), and any wrapped content it
// covers). The earlier "forwarded measure differs" objection was against that
// imprecise +8 probe, not the render.
//
// ⚠️ Changing AnyView's stored layout (it holds a single `any View`
// existential — a fixed 5-word inline buffer + metadata + witness table) requires
// a CLEAN build (`swift package clean`). AnyView is a non-resilient struct used
// across TUIView → TUI → consumers; a size change does not bump
// TUIView's public interface hash, so an INCREMENTAL build may not recompile
// cross-module dependents — they keep the old layout and corrupt memory at
// runtime. This is an incremental-compilation (Swift driver / SwiftPM) bug, not
// a codegen bug (witnesses are correct in -Onone IR). Clean builds are fine, so
// this is benign in practice: clean-build after pulling a change to AnyView's
// storage.

@MainActor extension AnyView: Layoutable {
    /// Forwards measurement to the wrapped view — see the note above — after
    /// noting its type, as the render does (`contentContext(noting:)`): the
    /// measure walk runs first, and a swap noticed only by the render would
    /// already have served a stale size.
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        drawingContent(noting: context, comparing: false) {
            measureChild(view, proposal: proposal, context: $0)
        }
    }
}

@MainActor extension EmptyView: Layoutable {
    /// An empty view occupies no cells.
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ViewSize.fixed(0, 0)
    }
}

@MainActor extension ConditionalView: Layoutable {
    /// Measures whichever branch is present, using the same branch identity
    /// the render pass uses so `@State` resolves identically. The inactive-
    /// branch state invalidation in `renderToBuffer` is a render-time
    /// side-effect and is intentionally not repeated during measurement.
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        switch self {
        case .trueContent(let content):
            return measureChild(content, proposal: proposal, context: context.withBranchIdentity("true"))
        case .falseContent(let content):
            return measureChild(content, proposal: proposal, context: context.withBranchIdentity("false"))
        }
    }
}
