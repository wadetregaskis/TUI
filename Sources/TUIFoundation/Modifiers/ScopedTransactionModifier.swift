//  🖥️ TUI — A Terminal UI framework for Swift
//  ScopedTransactionModifier.swift
//
//  A transaction (or an animation) for the modifiers written inside a closure,
//  and the view they wrap left under the transaction it had:
//  `View.transaction(_:body:)`, `View.animation(_:body:)`, and their
//  `ViewModifier` counterparts.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension View {
    /// Applies the given transaction mutation function to all animations used
    /// within the `body` closure.
    ///
    /// Any modifiers applied to the content of `body` will be applied to this
    /// view, and the changes to the transaction performed in the `transform`
    /// will only affect the modifiers defined in the `body`.
    ///
    /// The following code animates the opacity changing with a faster
    /// animation, while the contents of `MyView` are animated with the implicit
    /// transaction:
    ///
    /// ```swift
    /// MyView(isActive: isActive)
    ///     .transaction { transaction in
    ///         transaction.animation = transaction.animation?.speed(2)
    ///     } body: { content in
    ///         content.opacity(isActive ? 1.0 : 0.0)
    ///     }
    /// ```
    ///
    /// - Parameters:
    ///   - transform: The transformation to apply to the transaction the
    ///     modifiers in `body` render under. It runs on both the measure and the
    ///     render walk, so it must be a pure function of the value it is handed.
    ///   - body: Builds the modifiers around `content`, a stand-in for this
    ///     view, which keeps the transaction it had.
    nonisolated public func transaction<V: View>(
        _ transform: @escaping (inout Transaction) -> Void,
        @ViewBuilder body: (PlaceholderContentView<Self>) -> V
    ) -> some View {
        let scope = TransactionScope()
        let built = body(PlaceholderContentView(source: scope.source(drawing: self)))
        return _ScopedTransactionView(content: built, scope: scope, transform: transform)
    }

    /// Applies the given animation to all animatable values within the `body`
    /// closure.
    ///
    /// Any modifiers applied to the content of `body` will be applied to this
    /// view, and the `animation` will only be used on the modifiers defined in
    /// the `body`.
    ///
    /// The following code animates the opacity changing with an easeInOut
    /// animation, while the contents of `MyView` are animated with the implicit
    /// transaction's animation:
    ///
    /// ```swift
    /// MyView(isActive: isActive)
    ///     .animation(.easeInOut) { content in
    ///         content.opacity(isActive ? 1.0 : 0.0)
    ///     }
    /// ```
    ///
    /// The modifiers in `body` animate every change of theirs, not only those
    /// made inside `withAnimation`; a subtree that has opted out with
    /// `Transaction.disablesAnimations` stays out.
    nonisolated public func animation<V: View>(
        _ animation: Animation?, @ViewBuilder body: (PlaceholderContentView<Self>) -> V
    ) -> some View {
        transaction({ $0.applying(animation) }, body: body)
    }
}

extension View where Self: Equatable {
    /// Applies the given animation to this view when this view changes.
    ///
    /// ```swift
    /// Gauge(level: level).animation(.easeInOut)
    /// ```
    ///
    /// The view's own value is what is watched: the animation applies on the
    /// frames it differs from the last one, as ``View/animation(_:value:)``
    /// with the view as its value.
    ///
    /// - Parameter animation: The animation to apply. If `animation` is `nil`,
    ///   the view doesn't animate.
    /// - Returns: A view that applies `animation` to this view whenever it
    ///   changes.
    nonisolated public func animation(_ animation: Animation?) -> some View {
        self.animation(animation, value: self)
    }
}

extension ViewModifier {
    /// Returns a new version of the modifier that will apply the transaction
    /// mutation function `transform` to all transactions within the modifier.
    ///
    /// The view the modifier is applied to keeps the transaction it had, as in
    /// ``View/transaction(_:body:)``.
    nonisolated public func transaction(_ transform: @escaping (inout Transaction) -> Void) -> some ViewModifier {
        _PushPopTransactionModifier(base: self, transform: transform)
    }

    /// Returns a new version of the modifier that will apply `animation` to all
    /// animatable values within the modifier.
    nonisolated public func animation(_ animation: Animation?) -> some ViewModifier {
        transaction { $0.applying(animation) }
    }
}

extension Transaction {
    /// `animation` in force, unless the subtree has opted out of animating —
    /// what SwiftUI's own `animation` forms do to the transaction.
    fileprivate mutating func applying(_ animation: Animation?) {
        guard !disablesAnimations else { return }
        self.animation = animation
    }
}

// MARK: - The scope

/// The transaction a ``View/transaction(_:body:)`` found where it was drawn,
/// and the place, kept for the view it wraps.
///
/// The body is built where the modifier is written — SwiftUI's closure does not
/// escape — before either is known, so the placeholder handed to it reads them
/// from here when it draws.
final class TransactionScope {
    /// The transaction in force around the scoped modifiers.
    @MainActor var outer = Transaction()

    /// Where the scoped view is drawn: the wrapped view is drawn here too,
    /// as it would be with its modifiers written directly on it.
    @MainActor var identity: ViewIdentity?

    /// What the placeholder draws: `content`, at the scope's place, under the
    /// transaction it had.
    nonisolated func source<Content: View>(drawing content: Content) -> PlaceholderSource {
        PlaceholderSource(drawing: ScopedPlaceholder(scope: self, content: content))
    }

    @MainActor fileprivate func restored(_ context: RenderContext) -> RenderContext {
        var restored = context
        restored.environment.transaction = outer
        if let identity { restored.identity = identity }
        return restored
    }
}

/// `content`, drawn at its scope's place, under the transaction it had.
private struct ScopedPlaceholder<Content: View>: PlaceholderDrawing {
    let scope: TransactionScope
    let content: Content

    @MainActor func render(_ context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: scope.restored(context))
    }

    @MainActor func measure(_ proposal: ProposedViewSize, _ context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: scope.restored(context))
    }
}

/// The modifiers a ``View/transaction(_:body:)`` built, drawn under the
/// transformed transaction.
nonisolated struct _ScopedTransactionView<Content: View>: View {
    let content: Content
    let scope: TransactionScope
    let transform: (inout Transaction) -> Void

    @MainActor var body: Never {
        fatalError("_ScopedTransactionView renders via Renderable")
    }

    /// `context` under the transformed transaction, having noted what it was.
    @MainActor private func scoped(_ context: RenderContext) -> RenderContext {
        scope.outer = context.environment.transaction
        scope.identity = context.identity
        var scoped = context
        transform(&scoped.environment.transaction)
        return scoped
    }
}

@MainActor extension _ScopedTransactionView: Renderable, Layoutable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: scoped(context))
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: scoped(context))
    }
}

/// A modifier with a transaction transform of its own — what
/// ``ViewModifier/transaction(_:)`` returns.
nonisolated struct _PushPopTransactionModifier<Base: ViewModifier>: ViewModifier {
    let base: Base
    let transform: (inout Transaction) -> Void

    @MainActor func body(content: Content) -> some View {
        content.transaction(transform) { $0.modifier(base) }
    }
}

// MARK: - Each Member of a Group

// Measured: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// SwiftUI puts a modifier written on a group round each of its members
/// (measured), so the container round the group still lays out, lists or lays
/// out as form rows each member, this modifier on each.
@MainActor extension _ScopedTransactionView: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _ScopedTransactionView<V>(content: view, scope: scope, transform: transform)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _ScopedTransactionView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _ScopedTransactionView: GridRowProviding where Content: GridRowProviding {}
