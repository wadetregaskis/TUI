//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimationCompletion.swift
//
//  Running code when the animations a change started have finished:
//  `withAnimation(_:completionCriteria:_:completion:isolation:)` and
//  `Transaction.addAnimationCompletion(criteria:_:)`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization

/// When an animation counts as finished, for a completion handler waiting on
/// it.
public struct AnimationCompletionCriteria: Hashable, Sendable {
    private enum Criterion: Hashable, Sendable {
        case logicallyComplete
        case removed
    }

    private let criterion: Criterion

    /// Finished for practical purposes: the change has visibly arrived, though
    /// a spring may still be making the last small wobbles.
    ///
    /// If a subsequent change starts more animations on the values this one
    /// moved, the completion still fires when the animations of the change it
    /// was registered with logically complete, ignoring the new ones.
    ///
    /// For a curve that is its end. For a spring it is the spring's pace — the
    /// `duration:` it was made with — with the settling still to come; see
    /// ``Animation/logicallyComplete(after:)`` to bring it forward.
    public static let logicallyComplete = Self(criterion: .logicallyComplete)

    /// Finished altogether: the value has stopped moving and the animation is
    /// gone.
    ///
    /// If a subsequent change starts more animations on the values this one
    /// moved, the completion waits for ALL of them to finish.
    public static let removed = Self(criterion: .removed)

    /// Whether this is ``removed``.
    package var waitsForRemoval: Bool { criterion == .removed }
}

/// One completion handler, waiting on the animations of the change it was
/// registered with.
///
/// A class, so the handler can be shared by every copy of the transaction that
/// carries it and still fire exactly once, and so the run loop can tell whether
/// a state change ever claimed it. Its state is guarded by a lock because a
/// state change — and so a claim — may be made from any thread
/// (`AppState.setNeedsRender()` is), while firing happens on the main actor.
@usableFromInline
package final class AnimationCompletion: Sendable {
    /// When the handler fires.
    @usableFromInline package let criteria: AnimationCompletionCriteria

    /// The handler, which runs on the main actor, where completions fire.
    private let handler: @MainActor () -> Void

    private struct State {
        /// Whether a state change made under the transaction recorded it, so
        /// the render that follows owns it.
        var claimed = false
        /// Whether it has run.
        var fired = false
    }

    private let state = Mutex(State())

    init(criteria: AnimationCompletionCriteria, handler: @escaping @MainActor () -> Void) {
        self.criteria = criteria
        self.handler = handler
    }

    /// Records that a state change was made under the transaction carrying
    /// this completion: the render that shows it decides when it fires.
    package func claim() {
        state.withLock { $0.claimed = true }
    }

    /// Whether a state change has claimed it.
    package var isClaimed: Bool { state.withLock { $0.claimed } }

    /// Runs the handler, unless it has already run.
    @MainActor package func fire() {
        if takeFiring() { handler() }
    }

    /// Runs the handler from code isolated to `isolation`, unless it has
    /// already run: at once on the main actor, and from anywhere else as soon
    /// as the main actor can take it.
    package func fire(from isolation: isolated (any Actor)?) {
        guard takeFiring() else { return }
        if isolation === MainActor.shared {
            MainActor.assumeIsolated { handler() }
        } else {
            let handler = handler
            Task { @MainActor in handler() }
        }
    }

    /// Whether this is the first time the handler was asked to run.
    private func takeFiring() -> Bool {
        state.withLock { state -> Bool in
            defer { state.fired = true }
            return !state.fired
        }
    }
}

extension Transaction {
    // Not `@preconcurrency`: the twin below takes a closure value, and with it
    // this would have the twin's mangled name.
    /// Runs `completion` once every animation started by a change made under
    /// this transaction has finished, by `criteria`.
    ///
    /// It runs exactly once. A change that starts no animation runs it as soon
    /// as the change has been made.
    ///
    /// "The animations created with this transaction" are the ones the render
    /// that shows the change starts: every animated value, arriving
    /// transition and departing one that begins moving on that frame.
    ///
    /// A completion is honoured on a transaction a change is made under —
    /// ``withTransaction(_:_:isolation:)``, ``withAnimation(_:completionCriteria:_:completion:isolation:)``,
    /// a binding's transaction — not on one a view's
    /// `transaction(_:)` modifier rewrites while rendering, which no change
    /// was made under.
    ///
    /// The completion runs on the main actor, wherever it was added. A
    /// closure written in place may use main-actor state from any caller, and
    /// a closure you hold in a variable is taken as it is.
    public mutating func addAnimationCompletion(
        criteria: AnimationCompletionCriteria = .logicallyComplete,
        _ completion: @escaping @MainActor () -> Void
    ) {
        appendCompletion(AnimationCompletion(criteria: criteria, handler: completion))
    }

    // SwiftUI's parameter takes a plain closure value, and a `@MainActor` one
    // from a module built in the Swift 5 language mode, and TUI's `@MainActor`
    // one refuses the first and warns at the second (see
    // MainActorClosureValues.swift), so this twin takes an `@isolated(any)`
    // one. Not disfavoured, as its `@MainActor` method isn't, so that it takes
    // the second; a closure literal is still the main actor's. Hidden, as it
    // adds nothing to read.

    /// As the method of the same shape taking a `@MainActor` completion, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    public mutating func addAnimationCompletion(
        criteria: AnimationCompletionCriteria = .logicallyComplete,
        _ completion: @escaping @isolated(any) () -> Void
    ) {
        addAnimationCompletion(criteria: criteria, MainActorClosure.assumedAction(MainActorClosure.plainAction(completion)))
    }
}

/// Runs `body`, animating the changes it makes with `animation`, then runs
/// `completion` once those animations have finished, and returns what `body`
/// returned.
///
/// It is ``withTransaction(_:_:isolation:)`` with a ``Transaction`` whose
/// ``Transaction/animation`` is `animation` and which carries `completion`, as
/// ``Transaction/addAnimationCompletion(criteria:_:)`` adds one.
///
/// `completion` runs exactly once. If `body` starts no animation, it runs as
/// soon as the change has been made.
///
/// ```swift
/// withAnimation(.easeOut(duration: 0.3)) {
///     isExpanded = false
/// } completion: {
///     showsDetail = false
/// }
/// ```
///
/// The completion runs on the main actor, wherever it was added. A closure
/// written in place may use main-actor state from any caller, and a closure you
/// hold in a variable is taken as it is.
public func withAnimation<Result>(
    // Not `@preconcurrency`: with an `isolated` parameter that trips an
    // assertion in the compiler (6.2.4), and the twin below takes a value.
    _ animation: Animation? = .default,
    completionCriteria: AnimationCompletionCriteria = .logicallyComplete,
    _ body: () throws -> Result,
    completion: @escaping @MainActor () -> Void,
    isolation: isolated (any Actor)? = #isolation
) rethrows -> Result {
    var transaction = Transaction(animation: animation)
    transaction.addAnimationCompletion(criteria: completionCriteria, completion)
    return try withTransaction(transaction, body, isolation: isolation)
}

// Hidden, and taking an `@isolated(any)` completion, as
// `Transaction.addAnimationCompletion(criteria:_:)`'s twin above.

/// As the function of the same shape taking a `@MainActor` completion, for a
/// closure value that is not one.
@_documentation(visibility: private)
public func withAnimation<Result>(
    _ animation: Animation? = .default,
    completionCriteria: AnimationCompletionCriteria = .logicallyComplete,
    _ body: () throws -> Result,
    completion: @escaping @isolated(any) () -> Void,
    isolation: isolated (any Actor)? = #isolation
) rethrows -> Result {
    try withAnimation(
        animation, completionCriteria: completionCriteria, body,
        completion: MainActorClosure.assumedAction(MainActorClosure.plainAction(completion)), isolation: isolation)
}
