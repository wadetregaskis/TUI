//  🖥️ TUI — A Terminal UI framework for Swift
//  EquatableView.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - EquatableView

/// A wrapper that enables subtree memoisation for views conforming to `Equatable`.
///
/// When TUI renders an `EquatableView`, it compares the current content with
/// the previously cached value. If the content is unchanged **and** the available
/// size hasn't changed, the cached rendering is reused immediately — skipping
/// the entire subtree.
///
/// ## Usage
///
/// Apply `.equatable()` to any `Equatable` view:
///
/// ```swift
/// struct ScoreDisplay: View, Equatable {
///     let name: String
///     let score: Int
///
///     var body: some View {
///         VStack {
///             Text(name)
///             Text("Score: \(score)")
///         }
///     }
/// }
///
/// // In a parent view:
/// ScoreDisplay(name: "Player 1", score: 42).equatable()
/// ```
///
/// When `name` and `score` are unchanged between frames, the `VStack` and both
/// `Text` views are never re-rendered — the cached buffer is returned directly.
///
/// ## How It Compares
///
/// By `==`, and, for a view of plain data every byte of which is defined (only
/// numbers, `Bool`s and structs of them, with no padding), by its bytes too:
/// the content is unchanged when its bytes are the same OR its `==` says so,
/// matching SwiftUI's `EquatableView`. So a view holding a `NaN` is served
/// even though `NaN != NaN`. A view that is not plain data — one holding a
/// `String`, for example — is compared by its `==` alone.
///
/// ## When to Use
///
/// - **Large static subtrees** — views with many children that rarely change
/// - **Expensive rendering** — views whose `body` is costly to evaluate
/// - **Animation siblings** — static views next to animated ones
///
/// ## When NOT to Use
///
/// - Views that read `@State` directly (state lives in a reference-type box,
///   so the view struct compares as equal even when state changed)
/// - Views that change every frame (the cache overhead adds no value)
/// - Views that depend on environment values that change frequently
/// - Views containing interactive elements (`Button`, `Toggle`, `Slider`, …) or
///   animating ones (`Spinner`, an indeterminate `ProgressView`): TUI detects
///   these automatically and declines the cache, so the wrapper is *safe* — it
///   just buys nothing there.
///
/// ## Cache Invalidation
///
/// The render cache is selectively cleared when `@State` values change:
/// only cache entries in the ancestor/descendant path of the changed state
/// are invalidated. Sibling subtrees retain their cached results.
/// Focus and ambient animations do **not** invalidate the cache, which is why
/// subtrees containing focused interactive views should not be wrapped.
///
/// - SeeAlso: ``View/equatable()``
nonisolated public struct EquatableView<Content: View & Equatable>: View {
    /// The wrapped view content.
    public var content: Content

    /// Creates an equatable view wrapping the given content.
    ///
    /// - Parameter content: The equatable view to memoise.
    public init(content: Content) {
        self.content = content
    }

    @MainActor public var body: Never {
        fatalError("EquatableView is a primitive view")
    }
}

// MARK: - Rendering

@MainActor extension EquatableView: Renderable {
    /// Memoized by the whole VIEW value, through the shared value memo — see
    /// `ValueMemo.renderMemoized(key:viewType:context:build:render:)`.
    ///
    /// The soundness argument is this type's own, and it is the strong form: the
    /// key IS the view, so a hit means the very thing that would have been
    /// rendered compares equal. `_MemoizedRow`, the other caller, keys on a
    /// `ForEach` element instead and so claims something weaker — that the row is
    /// a pure function of that element — which is why the argument lives here and
    /// at that type rather than once in the shared code.
    ///
    /// The content is drawn, and its picture kept, a step below this view's
    /// identity (`contentContext(_:)`); what it drew is all this view draws,
    /// so a removal transition written on it plays, as under a `body`.
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let inner = contentContext(context)
        let buffer = ValueMemo.renderMemoized(
            key: content, viewType: Content.self, context: inner, comparesBytes: comparesBytes(context),
            build: { content }, render: { TUIView.renderToBuffer($0, context: $1) })
        context.noteDepartureDrawnWhole(of: Content.self, at: inner.identity, by: Self.self)
        return buffer
    }
}

// MARK: - Layout

@MainActor extension EquatableView: Layoutable {
    /// Measures the wrapped content, memoised by the content's *value*
    /// (`Equatable.==`, or its bytes where every one is defined) — the size
    /// twin of the buffer memo above, and the same shared implementation.
    ///
    /// Two-pass layout measures the same subtree repeatedly, and across frames a
    /// static subtree measures to the same size every time. Because the memo is
    /// keyed by the whole view value (not just identity), a hit means identical
    /// content — and therefore, between cache invalidations (which also bound the
    /// environment changes a measure could depend on), an identical size. That
    /// value comparison is exactly why this is safe where an identity-keyed
    /// measure memo is not.
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ValueMemo.measureMemoized(
            key: content, proposal: proposal, context: contentContext(context), comparesBytes: comparesBytes(context),
            build: { content }, measure: { measureChild($0, proposal: proposal, context: $1) })
    }
}

@MainActor extension EquatableView {
    // LAUNCHER-2 (fun's card launcher, 2026-12-21): `ForEach(games) { game in
    // Card(game).equatable().overlay { Preview(game) } }`. Drawn at this
    // view's own identity, the card's picture shared it with the `ForEach`
    // row's memo and the overlay modifier round it — one cache key for two
    // memos, each storing over the other — and the preview's identity was
    // below it, so every frame the preview moved dropped the card it is laid
    // over, as a read in the preview drops what contains it, and its body ran
    // again: 96 bodies a frame for six cards that never changed.
    /// The context the content is drawn and measured in, and its picture and
    /// size kept at: a step below this view's identity, as a `body` is below
    /// the view that has it. What is laid round this view at its identity — an
    /// overlay beside it, a `ForEach` row's memo — is then not the content's
    /// container, so a change there does not drop the content's picture, and
    /// a change inside the content still does.
    @inline(__always)
    package func contentContext(_ context: RenderContext) -> RenderContext {
        context.withChildIdentity(type: Content.self)
    }

    // O-26 (owner, 2026-11-21); Tools/SwiftUIProbes/POD-COMPARE.
    /// Whether the content is also equal when its bytes are the same: plain
    /// data every byte of which is defined (``ValueHashPlans/readsWhole(_:)``).
    /// SwiftUI's rule for `.equatable()` and `EquatableView`, measured: a view
    /// of plain data is unchanged when its bits are the same OR its `==` says
    /// so — a NaN field is served, and so is a field an `==` leaves out. A view
    /// that is not plain data (a `String` field, a reference, padding) is
    /// compared by its `==` alone: its bytes are never read where one may be
    /// undefined.
    @inline(__always)
    private func comparesBytes(_ context: RenderContext) -> Bool {
        context.renderCache?.valueHashPlans.readsWhole(Content.self) ?? false
    }
}

// MARK: - View Extension

extension View where Self: Equatable {
    /// Wraps this view in an ``EquatableView`` for subtree memoisation.
    ///
    /// When the view's properties are unchanged between frames, the entire
    /// subtree is skipped and the cached rendering result is reused.
    ///
    /// ```swift
    /// struct MyView: View, Equatable {
    ///     let title: String
    ///     var body: some View { Text(title) }
    /// }
    ///
    /// MyView(title: "Hello").equatable()
    /// ```
    ///
    /// - Returns: An ``EquatableView`` wrapping this view.
    nonisolated public func equatable() -> EquatableView<Self> {
        EquatableView(content: self)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Not public. Could be public with child hosting (`renderToBuffer(_:context:)`), if wrappers an app writes
// need their content's guides and priorities to pass through.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. Read-only: it does
/// NOT conform to ``ContentRewrapping``, so nothing about it is distributed to
/// the members of multi-view content.
@MainActor extension EquatableView: SingleContentWrapper {
    @usableFromInline package var wrappedContent: Content { content }

    /// It lays its content out where it is laid out itself, at its size and
    /// origin, so a guide its content states is its own.
    public static var _keepsContentGeometry: Bool { true }

    /// Its content is laid out a step below its identity (`contentContext(_:)`).
    @usableFromInline
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { contentContext(context) }

    // `View`'s requirements, stated here because this type is public: see `extension View where Self:
    // SingleContentWrapper`, whose answers these are.
    /// The content's answer: a guide its content states is its own.
    public static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }

    /// The content's answer.
    public static var _providesZIndex: Bool { Content._providesZIndex }

    /// The content's answer.
    public static var _providesContainerValues: Bool { Content._providesContainerValues }

    /// The content's answer.
    public static var _providesLayoutValues: Bool { Content._providesLayoutValues }

    /// The content's answer.
    nonisolated public static var _paintsToItsEdges: Bool { Content._paintsToItsEdges }

    /// The content's answer.
    public static var _statesSpacingPreference: Bool { Content._statesSpacingPreference }
}

/// Draws its content unchanged, a step below its identity, and says so as it
/// draws (``EquatableView/renderToBuffer(context:)``).
@MainActor extension EquatableView: DrawsContentUnchangedBelow {}
