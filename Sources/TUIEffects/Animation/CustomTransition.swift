//  🖥️ TUI — A Terminal UI framework for Swift
//  CustomTransition.swift
//
//  How a `Transition` with a body of the app's own is drawn: erased into an
//  `AnyTransition`, and scrubbed between its phases.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - The erased body

/// A ``Transition``'s body, erased so ``AnyTransition`` can hold it.
///
/// Two closures over the concrete transition, so the body is still built and
/// drawn as its own type — no `AnyView` between the body and the modifiers in
/// it — and a class, so two transitions compare by whether they are the same
/// one (``AnyTransition`` is `Equatable`; a transition of the app's own need
/// not be).
///
/// Not main-actor isolated itself: ``AnyTransition`` is a value made anywhere
/// (its built-ins are `static let`s), and combining one with a body of the
/// app's own must not need the main actor. Drawing does, and the closures are
/// isolated to it.
final class _AnyTransitionBox: Equatable, Sendable {
    private let draw: @MainActor (TransitionPhase, PlaceholderSource, RenderContext) -> FrameBuffer
    private let size:
        @MainActor (TransitionPhase, PlaceholderSource, ProposedViewSize, RenderContext) -> ViewSize

    /// Whether the transition has motion — its ``TransitionProperties``, or
    /// for a composed pair either half's — which decides whether it is
    /// replaced by a fade where motion is reduced.
    let hasMotion: Bool

    /// Whether a view leaving by it looks the same throughout: its body is the
    /// content alone, or it's a pair whose leaving half, or both of whose
    /// halves combined, change nothing.
    let removalChangesNothing: Bool

    /// `transition`'s body.
    @MainActor
    init<T: Transition>(_ transition: T) {
        draw = { transition.renderBody(phase: $0, content: $1, context: $2) }
        size = { transition.measureBody(phase: $0, content: $1, proposal: $2, context: $3) }
        hasMotion = T.properties.hasMotion
        removalChangesNothing = T.Body.self == T.Content.self
    }

    /// How two erased transitions are put together, where one of them has a
    /// body of the app's own — so the pair has to be drawn as bodies too.
    enum Composition {
        /// ``Transition/combined(with:)``: the first, then the second around it.
        case combined
        /// ``AsymmetricTransition``: the first arriving, the second leaving.
        case asymmetric
    }

    /// `first` and `second`, composed. Holds the two values rather than the
    /// composed ``Transition``, which is main-actor isolated and could not be
    /// built where an `AnyTransition` is.
    init(_ composition: Composition, _ first: AnyTransition, _ second: AnyTransition) {
        // Either half, combined or asymmetric — as SwiftUI's pairs report it.
        hasMotion = first.hasMotion || second.hasMotion
        switch composition {
        case .combined:
            removalChangesNothing = first.removalChangesNothing && second.removalChangesNothing
            draw = { phase, content, context in
                _CombinedTransition(first: _ErasedTransition(first), second: _ErasedTransition(second))
                    .renderBody(phase: phase, content: content, context: context)
            }
            size = { phase, content, proposal, context in
                _CombinedTransition(first: _ErasedTransition(first), second: _ErasedTransition(second))
                    .measureBody(phase: phase, content: content, proposal: proposal, context: context)
            }
        case .asymmetric:
            removalChangesNothing = second.removalChangesNothing
            draw = { phase, content, context in
                AsymmetricTransition(
                    insertion: _ErasedTransition(first), removal: _ErasedTransition(second)
                ).renderBody(
                    phase: phase, content: content, context: context)
            }
            size = { phase, content, proposal, context in
                AsymmetricTransition(
                    insertion: _ErasedTransition(first), removal: _ErasedTransition(second)
                ).measureBody(
                    phase: phase, content: content, proposal: proposal, context: context)
            }
        }
    }

    /// The body at `phase`, built around `content` and drawn in `context`.
    @MainActor
    func render(
        phase: TransitionPhase, content: PlaceholderSource, context: RenderContext
    ) -> FrameBuffer {
        draw(phase, content, context)
    }

    /// The body at `phase`, built around `content` and measured.
    @MainActor
    func measure(
        phase: TransitionPhase, content: PlaceholderSource, proposal: ProposedViewSize,
        context: RenderContext
    ) -> ViewSize {
        size(phase, content, proposal, context)
    }

    /// The same transition, by identity: a body is not a value to compare.
    static func == (lhs: _AnyTransitionBox, rhs: _AnyTransitionBox) -> Bool {
        lhs === rhs
    }
}

extension Transition {
    /// This transition's body at `phase` around `content`, drawn one identity step in,
    /// as a view's body is — the same step on every pass, so the body's animatable
    /// values are filed at the same places whichever phase it is drawn at.
    @MainActor
    fileprivate func renderBody(
        phase: TransitionPhase, content: PlaceholderSource, context: RenderContext
    ) -> FrameBuffer {
        let bodyContext = context.withChildIdentity(type: Body.self)
        // Observed as a view's body is: it is evaluated here, in the walk, after
        // the body that applied the transition has returned.
        let drawn = RenderObservation.observingBodyClosure(of: Self.self, context: bodyContext) {
            body(content: PlaceholderContentView(source: content), phase: phase)
        }
        return TUIView.renderToBuffer(drawn, context: bodyContext)
    }

    /// The measuring twin of `renderBody(phase:content:context:)`.
    @MainActor
    fileprivate func measureBody(
        phase: TransitionPhase, content: PlaceholderSource, proposal: ProposedViewSize,
        context: RenderContext
    ) -> ViewSize {
        let bodyContext = context.withChildIdentity(type: Body.self)
        let drawn = RenderObservation.observingBodyClosure(of: Self.self, context: bodyContext) {
            body(content: PlaceholderContentView(source: content), phase: phase)
        }
        return measureChild(drawn, proposal: proposal, context: bodyContext)
    }
}

/// An ``AnyTransition`` as a ``Transition`` — how one made of effects is
/// combined with, or made asymmetric against, one with a body of its own.
struct _ErasedTransition: Transition {
    let base: AnyTransition

    init(_ base: AnyTransition) {
        self.base = base
    }

    func body(content: Content, phase: TransitionPhase) -> some View {
        _ErasedTransitionBody(base: base, content: content, phase: phase)
    }

    var _erased: AnyTransition { base }
}

/// What ``_ErasedTransition``'s body draws: the erased body, or the effects as
/// the one animatable modifier the built-in transitions are made of.
nonisolated struct _ErasedTransitionBody<Content: View>: View {
    let base: AnyTransition
    let content: Content
    let phase: TransitionPhase

    @MainActor var body: Never {
        fatalError("_ErasedTransitionBody renders via Renderable")
    }

    @MainActor private var effects: ModifiedView<Content, _TransitionEffectModifier> {
        content.modifier(
            _TransitionEffectModifier(insertion: base.insertion, removal: base.removal, phase: phase))
    }
}

@MainActor extension _ErasedTransitionBody: Renderable, Layoutable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard let custom = base.custom else {
            return TUIView.renderToBuffer(effects, context: context)
        }
        return custom.render(phase: phase, content: PlaceholderSource(view: content), context: context)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard let custom = base.custom else {
            return measureChild(effects, proposal: proposal, context: context)
        }
        return custom.measure(
            phase: phase, content: PlaceholderSource(view: content), proposal: proposal,
            context: context)
    }
}

// MARK: - Drawing between two phases

extension _AnyTransitionBox {
    /// The body drawn `presence` of the way from `end` to `.identity`: 0 is
    /// the body at `end`, 1 at rest, and above 1 a spring carrying it past.
    ///
    /// Recorded at `end` around an empty box, then drawn at `.identity` around
    /// `content` with every animatable value interpolated — see
    /// ``TransitionScrub``. A scrub already installed (a transition drawn
    /// inside another's departing picture) is put back afterwards.
    ///
    /// A removal that interrupted the view's arrival `arrived` of the way
    /// (`arrived < 1`, from `.didDisappear`) is recorded at `.willAppear` as
    /// well, and each value is drawn from where the arrival has it towards
    /// the removal's end (``TransitionScrub/Mode/drawLeaving(presence:arrived:)``),
    /// as an effect's is (`AnyTransition.Effect.leaving`).
    @MainActor
    func render(
        presence: Double, arrived: Double = 1, from end: TransitionPhase, content: PlaceholderSource,
        recordingAround blank: PlaceholderSource, context: RenderContext
    ) -> FrameBuffer {
        let interrupted = arrived < 1 && end == .didDisappear
        guard presence != 1 || interrupted, let store = context.stateStorage?.animations else {
            return render(phase: .identity, content: content, context: context)
        }
        let scrub = TransitionScrub()
        let enclosing = store.scrub
        store.scrub = scrub
        defer { store.scrub = enclosing }
        if interrupted {
            scrub.mode = .recordArrival
            _ = render(phase: .willAppear, content: blank, context: context)
            scrub.mode = .record
        }
        _ = render(phase: end, content: blank, context: context)
        scrub.mode = interrupted ? .drawLeaving(presence: presence, arrived: arrived) : .draw(presence: presence)
        return render(phase: .identity, content: content, context: context)
    }
}

// MARK: - What the placeholder draws

/// The picture a transitioning view's content drew on its latest frame, kept
/// for the departure that may play it.
@MainActor
final class TransitionContentPicture {
    var buffer: FrameBuffer?
}

@MainActor extension PlaceholderSource {
    /// A transitioning view's live content: drawn at `identity` — the
    /// transition's own, wherever in the body the placeholder stands — under
    /// the environment the body gives it, with any scrub lifted so the
    /// content's own animations run as they would without the transition.
    /// What it draws is kept in `picture`.
    static func transitionContent<Content: View>(
        _ content: Content, at identity: ViewIdentity, keepingIn picture: TransitionContentPicture
    ) -> PlaceholderSource {
        PlaceholderSource(
            render: { context in
                let buffer = context.withScrubLifted {
                    TUIView.renderToBuffer(content, context: context.pinned(to: identity))
                }
                picture.buffer = buffer
                return buffer
            },
            measure: { proposal, context in
                context.withScrubLifted {
                    measureChild(content, proposal: proposal, context: context.pinned(to: identity))
                }
            })
    }

    /// An empty box the size the content measures at — what a body is
    /// recorded around, so the content draws once a frame and its side effects
    /// (focus, hit regions, lifecycle) happen once.
    static func transitionBlank<Content: View>(
        _ content: Content, at identity: ViewIdentity
    ) -> PlaceholderSource {
        PlaceholderSource(
            render: { context in
                let size = context.withScrubLifted {
                    measureChild(
                        content,
                        proposal: ProposedViewSize(
                            width: context.availableWidth, height: context.availableHeight),
                        context: context.pinned(to: identity))
                }
                return FrameBuffer(footprintWidth: size.width, height: size.height)
            },
            measure: { proposal, context in
                context.withScrubLifted {
                    measureChild(content, proposal: proposal, context: context.pinned(to: identity))
                }
            })
    }

    /// The picture a departed view's content left: what its body is drawn
    /// around while it leaves.
    static func departedContent(_ picture: FrameBuffer) -> PlaceholderSource {
        PlaceholderSource(
            render: { _ in picture },
            measure: { _, _ in .fixed(picture.width, picture.lines.count) })
    }

    /// An empty box the size of a departed view's picture.
    static func departedBlank(_ picture: FrameBuffer) -> PlaceholderSource {
        PlaceholderSource(
            render: { _ in FrameBuffer(footprintWidth: picture.width, height: picture.lines.count) },
            measure: { _, _ in .fixed(picture.width, picture.lines.count) })
    }
}

extension RenderContext {
    /// This with its identity replaced: the content's place in the tree is
    /// the transition's, not the placeholder's.
    @MainActor
    fileprivate func pinned(to identity: ViewIdentity) -> RenderContext {
        var pinned = self
        pinned.identity = identity
        return pinned
    }

    /// `body`, run with no scrub installed on this context's animation store.
    @MainActor
    fileprivate func withScrubLifted<R>(_ body: () -> R) -> R {
        guard let store = stateStorage?.animations, let scrub = store.scrub else {
            return body()
        }
        store.scrub = nil
        defer { store.scrub = scrub }
        return body()
    }
}
