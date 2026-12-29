//  🖥️ TUI — A Terminal UI framework for Swift
//  MemoizedView.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - Memoizing by a caller-supplied token

/// A view that reuses its previous rendering while a caller-supplied token is
/// unchanged.
///
/// The token counterpart to ``EquatableView``. `.equatable()` proves a subtree
/// is unchanged by comparing the view value with `==`; this one takes the
/// caller's word for it, which is the only option available to a view that
/// cannot reasonably be `Equatable` — one holding a closure (every `Button`
/// action), an `AnyView`, or anything else whose equality is not decidable.
///
/// - Important: Framework infrastructure. Use ``View/memoized(id:)``.
nonisolated public struct _MemoizedView<Content: View, ID: Hashable>: View {
    /// What the caller says the appearance is a function of.
    let id: ID

    /// The subtree whose rendering is reused while ``id`` holds.
    let content: Content

    /// Creates a token-memoized view. Internal, though the type is public:
    /// the type has to be, as `View/memoized(id:)` returns it by name, but
    /// that modifier is the only way to make one.
    init(id: ID, content: Content) {
        self.id = id
        self.content = content
    }

    /// The whole mechanism: its rendering is kept under the caller's token (and
    /// the content's type), whatever the content happens to be.
    ///
    /// `Content` is deliberately NOT compared. It usually cannot be — that is
    /// the reason this type exists — and comparing what part of it can be would
    /// be worse than not comparing at all: a promise that holds sometimes reads
    /// as a guarantee.
    @MainActor public var body: Never {
        fatalError("_MemoizedView renders via Renderable")
    }
}

// NOT `Equatable`. It was, comparing the tokens, so that `.memoized(id:)` could
// be an `EquatableView` of it — which made a token-only `==` look like a view's
// own equality to anything that asks a view whether it is unchanged. Option C
// re-checks a row by its view's `==` and serves it when that says "unchanged"
// (C4c): a token memo inside a row would then be served by its token whether or
// not the row around it was. So the token is a memo KEY, private to this type,
// and the view is no more `Equatable` than its content is.

/// What a token memo is filed under: the token, and the content's type, so a
/// token memo and a row memo of the same key type at one identity do not
/// share an entry.
private struct MemoKey<ID: Hashable>: Equatable {
    let contentType: ObjectIdentifier
    let id: ID
}

// MARK: - Rendering

// `Renderable` rather than a real `body`, so this wrapper adds NO level to the
// render identity. A composite body would append `V.Body.self` via
// `withChildIdentity`, which re-keys every `@State` slot beneath it — so adding
// or removing `.memoized(id:)` would silently reset the state of the subtree it
// was meant only to speed up. `EquatableView` is `Renderable` for the same
// reason.
@MainActor extension _MemoizedView: Renderable {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        ValueMemo.renderMemoized(
            key: memoKey, viewType: Content.self, context: context, build: { content },
            render: { TUIView.renderToBuffer($0, context: $1) })
    }

    private var memoKey: MemoKey<ID> { MemoKey(contentType: ObjectIdentifier(Content.self), id: id) }
}

@MainActor extension _MemoizedView: Layoutable {
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ValueMemo.measureMemoized(
            key: memoKey, proposal: proposal, context: context, build: { content },
            measure: { measureChild($0, proposal: proposal, context: $1) })
    }
}

// MARK: - View Extension

extension View {
    /// Reuses this view's previous rendering for as long as `id` is unchanged.
    ///
    /// For a subtree that is expensive to draw and rarely changes. Where the
    /// view can be `Equatable`, prefer ``View/equatable()``: it *proves* the subtree
    /// is unchanged, where this *believes* you.
    ///
    /// ```swift
    /// ExpensiveChart(samples: samples)
    ///     .memoized(id: samples.count)
    /// ```
    ///
    /// # What the token has to cover
    ///
    /// Everything the subtree's appearance depends on that the framework cannot
    /// see for itself. A token that misses something leaves the old picture on
    /// screen — wrong pixels, and no error. The framework still invalidates the
    /// entry for the things it *can* see: a `@State` write, an `@Observable`
    /// read, an environment value applied by a modifier, and a change in the
    /// space the view is offered.
    ///
    /// # What is never reused
    ///
    /// The same rules ``EquatableView`` obeys, so an unsafe subtree is refused
    /// rather than served wrongly:
    ///
    /// * anything interactive — a buffer carrying hit-test regions, because
    ///   those hold handler registrations belonging to the frame that made them;
    /// * anything with overlays, for the same reason;
    /// * anything time-varying — a subtree that read the animation clock or the
    ///   pulse phase would freeze on the frame it was cached;
    /// * a measure pass, which draws an incomplete picture on purpose.
    ///
    /// The practical consequence is that a row containing a `Button` is not
    /// memoised today. That is a real limit, not an oversight, and it is why
    /// this is worth reaching for around expensive *presentation* rather than
    /// around controls.
    ///
    /// # Memory
    ///
    /// One rendered buffer per memoised identity, released when the view leaves
    /// the tree. A subtree scrolled out of view is dropped like any other, so
    /// this speeds up a view that stays put and changes rarely — it does not
    /// make scrolling back to an off-screen row free.
    ///
    /// - Parameter id: What this subtree's appearance is a function of.
    /// - Returns: A view that reuses its rendering while `id` holds.
    nonisolated public func memoized<ID: Hashable>(id: ID) -> _MemoizedView<Self, ID> {
        _MemoizedView(id: id, content: self)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. Read-only: it does
/// NOT conform to ``ContentRewrapping``, so nothing about it is distributed to
/// the members of multi-view content.
@MainActor extension _MemoizedView: SingleContentWrapper {
    @usableFromInline package var wrappedContent: Content { content }

    /// Its content is laid out in its own context (`SingleContentWrapper.wrappedContentContext(_:)`).
    @usableFromInline
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }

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

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _MemoizedView: DrawsContentUnchanged {}
