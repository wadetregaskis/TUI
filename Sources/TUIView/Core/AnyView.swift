//  🖥️ TUI — A Terminal UI framework for Swift
//  AnyView.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - AnyView

/// A type-erased view.
///
/// Use `AnyView` when you need to store or return heterogeneous view types
/// whose concrete type cannot be expressed statically — for example, in an
/// array of mixed views or a dynamic plugin boundary.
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
///
/// Prefer ``ViewBuilder`` conditionals (`if`/`else`, `switch`) or `Group` over
/// `AnyView` whenever the branches are known at compile time: swapping the
/// concrete view type inside an `AnyView` resets its `@State` and invalidates
/// cached subtrees beneath it.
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

// MARK: - AnyView Layout

// AnyView forwards its measurement to the wrapped view (opening the stored
// `any View` existential to its concrete type), so its type-erased subtree is
// measured structurally — like transparent wrappers — instead of through
// measureChild's render-to-measure fallback (which rendered the whole erased
// subtree to measure it). This is behaviour-correct: the flexibility contract
// (`ViewSize`) settled that `sizeThatFits` is canonical and the fallback's old
// "+8" probe *over-reported* flexibility for wrapping content; with the
// stacks/containers reconciled to the contract, the forwarded measure agrees
// with the render (the measure/render equivalence harness — the oracle —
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
