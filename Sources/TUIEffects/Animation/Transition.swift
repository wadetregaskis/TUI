//  🖥️ TUI — A Terminal UI framework for Swift
//  Transition.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// How a view looks on its way onto the screen and on its way off it, which
/// the change in between animates.
///
/// A transition is made by applying modifiers to the `content` it is handed.
/// For a symmetric transition, read the phase's `isIdentity`; for an
/// asymmetric one, the phase itself:
///
/// ```swift
/// struct SlideAndFade: Transition {
///     func body(content: Content, phase: TransitionPhase) -> some View {
///         content
///             .opacity(phase.isIdentity ? 1 : 0)
///             .offset(x: Int(phase.value) * 4)
///     }
/// }
///
/// if showDetail {
///     Detail().transition(SlideAndFade())
/// }
/// ```
///
/// Don't change the structure of `content` between phases — no `.id`, `if` or
/// `switch` on it — since what animates is each modifier's value between one
/// phase and the next, and a modifier that is there in one phase and not the
/// other has nothing to animate between.
///
/// ## How the body is drawn
///
/// A view appearing under an animated change is drawn with its body at
/// ``TransitionPhase/willAppear`` and moves to ``TransitionPhase/identity``; one
/// leaving moves from `.identity` to ``TransitionPhase/didDisappear``. What
/// moves is every animatable value the body produces — an ``Animatable`` view
/// or modifier's data (`.opacity`, `.offset`, `.padding`, a modifier of your
/// own) and the colours `.foregroundStyle`, `.background` and `.border` paint —
/// each interpolated from its value at one phase to its value at the other,
/// exactly as SwiftUI interpolates them. An unanimated change, as everywhere,
/// is instant. At rest the body is drawn at `.identity`, for as long as the
/// view is shown.
///
/// Three things differ from SwiftUI, each because a terminal frame is rebuilt
/// from the tree:
///
/// - **While a view leaves, its content is the picture it last drew.** The
///   view no longer exists — see `View.transition(_:)` — so the body's own
///   modifiers move around the cells the content left behind, and nothing the
///   body changes INSIDE the content changes any more.
/// - **The view keeps the size its body has at `.identity`** while it comes and
///   goes. A body that changes the view's size between phases is drawn inside
///   that size rather than re-laying its siblings out on every frame, which is
///   the rule ``AnyTransition``'s own effects follow.
/// - **A body that is not an identity at `.identity`** — SwiftUI says it
///   "should generally" be — is still drawn every frame, so a custom
///   transition costs a body evaluation per frame at rest, as a `ViewModifier`
///   does, and two while it plays.
///
/// The built-in transitions — ``OpacityTransition``, ``MoveTransition``,
/// ``OffsetTransition``, ``ScaleTransition``, ``SlideTransition``,
/// ``PushTransition``, ``IdentityTransition`` and ``AsymmetricTransition`` —
/// have bodies of their own, so they can be composed into yours with
/// ``apply(content:phase:)``; applied with `View.transition(_:)` they cost
/// what ``AnyTransition``'s effects always have.
@MainActor @preconcurrency
public protocol Transition {
    /// The type of view this transition draws its view as.
    associatedtype Body: View

    /// Draws the view at `phase`.
    ///
    /// `content` stands in for the view coming or going; apply modifiers to it
    /// and return the result.
    @ViewBuilder
    func body(content: Content, phase: TransitionPhase) -> Body

    /// What this kind of transition does, such as whether it moves the view.
    ///
    /// Defaults to `TransitionProperties()`.
    static var properties: TransitionProperties { get }

    /// The type of the stand-in view ``body(content:phase:)`` is handed.
    typealias Content = PlaceholderContentView<Self>

    /// This transition as an ``AnyTransition``. Not to be implemented by hand:
    /// a transition of your own is drawn through its body, and the built-in
    /// ones answer with the buffer effects they are made of.
    var _erased: AnyTransition { get }
}

extension Transition {
    /// A transition has motion unless it says otherwise.
    nonisolated public static var properties: TransitionProperties { TransitionProperties() }

    /// A transition of the app's own is drawn through its body.
    public var _erased: AnyTransition {
        AnyTransition(custom: _AnyTransitionBox(self))
    }

    /// This transition's body, built around `content` at `phase` — how one
    /// transition is composed into another's body.
    ///
    /// ```swift
    /// func body(content: Content, phase: TransitionPhase) -> some View {
    ///     OpacityTransition().apply(content: content, phase: phase)
    ///         .padding(.leading, phase.isIdentity ? 0 : 2)
    /// }
    /// ```
    @MainActor public func apply<V: View>(content: V, phase: TransitionPhase) -> some View {
        body(content: PlaceholderContentView(source: PlaceholderSource(view: content)), phase: phase)
    }

    /// This transition and `other`, applied together: this one to the view,
    /// and `other` to the result.
    nonisolated public func combined<T: Transition>(with other: T) -> some Transition {
        _CombinedTransition(first: self, second: other)
    }

    /// Attaches an animation to this transition: it runs with `animation`
    /// whatever the change that caused it was made under — or, with `nil`, at
    /// once, even inside `withAnimation`. An animation this transition already
    /// names for a phase is kept: the one nearest the view wins, as
    /// ``AnyTransition/animation(_:)`` says.
    nonisolated public func animation(_ animation: Animation?) -> some Transition {
        _AnimatedTransition(base: self, animation: animation)
    }
}

// MARK: - Phases and properties

/// Where a transition has got to: before the view arrives, while it is shown,
/// or after it leaves.
///
/// An arriving view is drawn at ``willAppear`` and at once animates to
/// ``identity``. A leaving view animates from `identity` to ``didDisappear``.
/// A view taken away before it has finished arriving animates to
/// `didDisappear` from wherever it was.
///
/// Keep `identity` plain: whatever a transition does there stays on the view
/// for as long as it is on screen. The other two phases are where the effect
/// goes, and only an animatable change shows; a transition that changes
/// nothing animatable there does nothing.
@frozen
public enum TransitionPhase: Hashable, Sendable {
    /// The view is about to arrive.
    ///
    /// Draw it as it should look at the very start of its entrance: the
    /// animation runs from here to `identity`.
    case willAppear

    /// The view is on screen.
    ///
    /// Draw it as it looks at rest, which is usually just as it is.
    case identity

    /// The view is leaving.
    ///
    /// Draw it as it should look at the very end of its exit: the animation
    /// runs from `identity` to here.
    case didDisappear

    /// Whether the view is at rest, where a transition usually leaves it
    /// alone.
    ///
    /// `true` only in the `identity` phase.
    public var isIdentity: Bool { self == .identity }

    /// The phase as a number, for scaling an effect by: `-1` before the view
    /// arrives, `0` at rest and `1` as it leaves.
    ///
    /// Multiply an offset by it, say, and the view comes in from one side and
    /// leaves by the other.
    public var value: Double {
        switch self {
        case .willAppear: -1
        case .identity: 0
        case .didDisappear: 1
        }
    }
}

/// The properties a ``Transition`` can have.
///
/// They say, in broad terms, what the transition does, so that settings such
/// as reduced motion can stand in a gentler one.
public struct TransitionProperties: Sendable, Equatable {
    /// Whether the transition moves the view about.
    ///
    /// When it does, the transition is replaced by `.opacity` wherever
    /// ``EnvironmentValues/accessibilityReduceMotion`` is `true` — as SwiftUI
    /// replaces it when Reduce Motion is on. In a terminal that is the user's
    /// `TUI_REDUCE_MOTION=1` or the app's `Scene.reduceMotion(_:)`; the
    /// replacement keeps the transition's own animation, if it has one.
    ///
    /// Defaults to `true`.
    public var hasMotion: Bool

    /// Describes a transition, by whether it moves the view.
    public init(hasMotion: Bool = true) {
        self.hasMotion = hasMotion
    }
}

// MARK: - Composition

/// Two transitions applied together — what ``Transition/combined(with:)``
/// returns.
nonisolated struct _CombinedTransition<First: Transition, Second: Transition>: Transition {
    let first: First
    let second: Second

    @MainActor func body(content: Content, phase: TransitionPhase) -> some View {
        second.apply(content: first.apply(content: content, phase: phase), phase: phase)
    }

    /// Motion if either half has it (measured on SwiftUI: opacity with move
    /// has motion, opacity with opacity has none).
    @MainActor static var properties: TransitionProperties {
        TransitionProperties(
            hasMotion: First.properties.hasMotion || Second.properties.hasMotion)
    }

    @MainActor var _erased: AnyTransition {
        first._erased.combined(with: second._erased)
    }
}

/// A transition with an animation of its own — what
/// ``Transition/animation(_:)`` returns.
nonisolated struct _AnimatedTransition<Base: Transition>: Transition {
    let base: Base
    let animation: Animation?

    @MainActor func body(content: Content, phase: TransitionPhase) -> some View {
        base.apply(content: content, phase: phase)
    }

    @MainActor static var properties: TransitionProperties { Base.properties }

    @MainActor var _erased: AnyTransition {
        base._erased.animation(animation)
    }
}
