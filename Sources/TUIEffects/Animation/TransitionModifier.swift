//  🖥️ TUI — A Terminal UI framework for Swift
//  TransitionModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

extension View {
    // Probes: Tools/SwiftUIProbes/Transitions/tr1.out (T6: a transition's own
    // animation plays with no animated change; the default `.opacity`) and
    // Tools/SwiftUIProbes/Insertion and removal (FB16)/samples.txt (the row
    // below an inserted one moved 187 → 202 → 218 → 247). Fading in only is
    // the owner's fallback, Deliberate deviations A10.
    /// How this view arrives when it is inserted, and how it leaves when it is
    /// removed.
    ///
    /// ```swift
    /// if showDetail {
    ///     Detail().transition(.move(edge: .top).combined(with: .opacity))
    /// }
    /// ```
    ///
    /// A transition runs when the change that caused it was animated —
    /// inside ``withAnimation(_:_:)``, or under a ``View/animation(_:value:)``
    /// watching the condition — or when it names an animation of its own
    /// (``AnyTransition/animation(_:)``), which plays with no animated change
    /// at all, as SwiftUI's does: an `if`'s view, a branch, a case or a row
    /// alike. Otherwise an
    /// unanimated appearance is instant, which is what makes it safe to leave
    /// a transition on a view that appears for other reasons (a page being
    /// opened, a list being rebuilt).
    ///
    /// ## The views around it
    ///
    /// The transition decides only how the view itself arrives and leaves. The
    /// layout changes at once, as SwiftUI's does: inserted, the view takes its
    /// room on the frame it appears; removed, it gives the room back on the
    /// frame it goes. Under the animation, every view the change moved glides
    /// from its old place to its new one — measured in SwiftUI, the row below
    /// an inserted one moved 187 → 202 → 218 → 247 over an 8 s linear
    /// animation, whatever the transition,
    /// `.identity` included. So a fading view is drawn where it lands from the
    /// first frame, and the row below slides away from over it; a view fading
    /// out is drawn where it was, and the row below slides up over it. A view
    /// leaving is drawn beneath the views around it, as SwiftUI draws it,
    /// unless a `.zIndex` lifts it.
    ///
    /// A stack whose whole content is the `if` — `VStack { if show { Card() }
    /// }`, a view's body as often as not — draws nothing once the view has
    /// gone, and in a stack with gaps its place moves with the gap it no
    /// longer takes (TUI's rule: a child with no extent takes no stack
    /// spacing). The view still leaves where it was, and arrives where it
    /// lands: a container holds a child that has come to draw nothing where
    /// it was while the change plays, and places one that has come to draw
    /// something directly. A removal with a longer animation of its own than
    /// the change's finishes at the stack's new place.
    ///
    /// That is what an eager `VStack`, `HStack` and `ZStack` do, a `Layout`
    /// with its subviews' places, and a `Grid` with its cells', though a cell
    /// leaving keeps its room while it plays, as a `nil` rendered on its own
    /// does. The rows of a lazy stack, a `List` and a `Table` take their new
    /// places at once; a lazy stack's row leaving by its own transition plays
    /// over them where it was, drawn only where it paints.
    /// ``View/transitionSpace(_:)`` keeps the room in an eager stack too, for
    /// an app that wants the views around to stand still while a view leaves.
    ///
    /// ## How a view that no longer exists still leaves
    ///
    /// An **insertion** works wherever the view appears, because the view is
    /// there to be drawn.
    ///
    /// A **removal** has no view: the body no longer produces one, and a
    /// terminal rebuilds its whole frame from the tree. What plays it is
    /// whatever still stands where it stood — the `nil` the optional became —
    /// drawing the picture the view left behind on its last frame, where the
    /// view last was.
    ///
    /// This holds both where the optional is itself the thing being rendered (a
    /// page's body, a modifier's content) and for the far commoner `if` inside a
    /// stack. A stack asks its children to flatten themselves, and a `nil`
    /// flattens to no children at all; it makes the one exception for a `nil`
    /// something is still leaving from, and only for as long as that is true.
    ///
    /// The exception is claimed by address — the enclosing identity plus the
    /// wrapped view's type — so a `nil` in a tree that is animating nothing
    /// contributes no child and changes no spacing, exactly as before. The
    /// present view is given that same address, so the claim finds it wherever
    /// the `if` stands: beside siblings, as a stack's only content, or under a
    /// modifier that reaches each member of what it wraps (`.frame`,
    /// `.opacity`, `.disabled`, `.padding`, `.background`). In a stack the
    /// same holds through structure that holds one view with nothing drawn
    /// around it — `if a { if b { X } }`, `if a { Group { X } }`, `if a { if c
    /// { X } else { Y } }` — whose `nil` asks that structure where it put the
    /// view. A transition written on such structure — `if a { Group { X; Y
    /// }.transition(t) }`, a `ForEach`, an `if`/`else` — is put round each of
    /// its members, as SwiftUI puts a modifier written on a group, and each
    /// member leaves where it was: the `if` remembers the members it handed
    /// the stack, and its `nil` keeps a slot for each one still leaving.
    ///
    /// The picture a removal plays is the transitioning view's, so a wrapper
    /// written outside the transition may stand between it and the `if` only
    /// if it draws nothing of its own: environment and style modifiers
    /// (`.foregroundStyle`, `.tint`, `.disabled`, `.environment`), lifecycle
    /// and event modifiers (`.onAppear`, `.task`, `.onChange`, `.onKeyEvent`,
    /// `.onHover`, `.onPreferenceChange`), focus modifiers (`.focusable`,
    /// `.focused`), `AnyView`, `.id`, a modifier built as a view with a body
    /// (`.tag`, `.zIndex`) and a view of your own whose `body` is the
    /// transition, and a presentation modifier (`.sheet`, `.alert`, `.popover`,
    /// `.contextMenu`) that is not presenting.
    /// `if show { Toast().transition(.opacity).onAppear { … } }` plays.
    ///
    /// A view that goes with no `nil` to stand in for it — the branch an
    /// `if`/`else` leaves, a `switch`'s case, a `ForEach`'s row, the views of
    /// an `if` holding several — is seen to go by the container that placed
    /// it, where that is an eager `VStack`, `HStack` or `ZStack` or a
    /// `Layout`. It plays the removal where the view was, from what the view
    /// left behind, when the view the container held is the one carrying the
    /// transition, give or take the wrappers above; otherwise the view goes at
    /// once, as one with no transition does there. An `if`/`else` drawn whole
    /// — a view's whole `body`, a modifier's content — plays the branch it
    /// leaves the same way, at its own origin, past its frame.
    ///
    /// ## A view with no transition
    ///
    /// A view that comes under an animated change fades in where it lands
    /// when no transition is written on it: the default is
    /// ``AnyTransition/opacity``, as SwiftUI's is — an `if`'s view, the branch
    /// an `if`/`else` takes, a `switch`'s case, a `ForEach`'s row (measured).
    /// A fade is not motion, so it
    /// plays under reduce motion too.
    ///
    /// On the way out an `if`'s view fades where it was, beneath the views
    /// around it, as SwiftUI's does: the `if` keeps what its view last drew.
    /// The branch an `if`/`else` leaves, a `switch`'s case and a `ForEach`'s
    /// row go at once, where SwiftUI's fade, and in a stack so do the views an
    /// `if` hands the stack rather than holding them itself — several views, a
    /// `Group` with or without a modifier on it, an `if`/`else` — and the view
    /// of an `if` with `.id` written on it. Fading them would take every
    /// container keeping what each of its children drew from one frame to the
    /// next, which cost too much with nothing animating, so these fade in
    /// only. An `if` rendered
    /// directly — a view's whole `body`, a modifier's content — fades out
    /// whatever it holds. Written on a branch, a case or a row,
    /// `.transition(.opacity)` fades it out as well. In a lazy stack, a
    /// `Grid`, a `List` and a `Table` a branch, a case and a row fade in too,
    /// and an `if`'s view fades there both ways. A row's own removal plays in
    /// a lazy stack, drawn over the rows, which have taken its room at once,
    /// and in a `Grid`; in a `List` and a `Table`, which compose their rows as
    /// lines, it goes at once.
    ///
    /// ## What does not play its transition
    ///
    /// The claim finds a departure only where the view carrying the transition
    /// rendered at exactly that address, or something that draws it unchanged
    /// said so, so these removals do not play it. The view does instead what
    /// one with no transition does there: where its `if` holds it, it fades,
    /// its whole picture where it was; where the stack does — the first of
    /// these in a stack, and the last — it goes at once:
    ///
    /// - One view behind a modifier on the structure around it that draws,
    ///   `if a { Group { X }.padding() }`, whose picture the transition's
    ///   would lose. In a stack the member is a child of the stack, which
    ///   keeps no picture of it, so it goes at once; rendered directly, the
    ///   `if` fades it. With a modifier that draws nothing,
    ///   `.foregroundStyle(.red)` on that `Group`, the stack sees the member
    ///   go: it plays.
    /// - A transition inside a presentation modifier that is presenting: the
    ///   presentation goes with it, and the view fades.
    /// - A transition with a modifier outside it in the `if` that moves,
    ///   resizes or draws: `X.transition(t).padding()`, and so `.frame`,
    ///   `.offset`, `.position`, `.background`, `.overlay`, `.border`,
    ///   `.opacity`, `.hidden()`, `.help`, a colour effect, a list row's insets
    ///   or colours — inside an `AnyView` or behind a wrapper that draws
    ///   nothing as much as bare. The picture the removal would play is the
    ///   transition's alone, so drawing it would drop the padding and move the
    ///   view; it fades instead. `X.padding().transition(t)` plays, padding and
    ///   all — write the transition after anything that draws.
    /// - A view with no `nil` to stand in for it — the branch an `if`/`else`
    ///   leaves, a `switch`'s case, a `ForEach`'s row, the views of an `if`
    ///   holding several — whose transition has a modifier outside it that
    ///   draws, as above, or that is in a `List` or a `Table`. Nothing keeps a
    ///   picture of the whole to fade.
    ///
    /// - Parameter transition: How to come and go.
    /// - Returns: A view that transitions.
    nonisolated public func transition(_ transition: AnyTransition) -> some View {
        _TransitionView(content: self, transition: transition)
    }

    /// How this view arrives when it is inserted, and how it leaves when it is
    /// removed, described by a ``Transition``.
    ///
    /// ```swift
    /// if showDetail {
    ///     Detail().transition(.push(from: .trailing))
    /// }
    /// ```
    ///
    /// The transition is erased to an ``AnyTransition`` and then plays exactly
    /// as `transition(_:)` with an `AnyTransition` describes, including what does
    /// not play it. A transition with a body of your own is drawn through that body —
    /// see ``Transition``.
    ///
    /// - Parameter transition: How to come and go.
    /// - Returns: A view that transitions.
    @MainActor public func transition<T: Transition>(_ transition: T) -> some View {
        _TransitionView(content: self, transition: AnyTransition(transition))
    }
}

/// Applies a transition to its content while the content is arriving, and
/// leaves behind what is needed to play it out when the content goes.
/// See `View.transition(_:)`.
///
/// Where the environment reduces motion, a transition with motion plays as a
/// fade instead (``AnyTransition/reducingMotion(in:)``), decided as it renders.
nonisolated struct _TransitionView<Content: View>: View {
    let content: Content
    let transition: AnyTransition

    @MainActor var body: Never {
        fatalError("_TransitionView renders via Renderable")
    }
}

/// Which of a transitioning view's animation-store slots is which.
private enum StateIndex {
    static let phase = 0
}

@MainActor extension _TransitionView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let transition = transition.reducingMotion(in: context.environment)
        if let custom = transition.custom { return renderBody(of: custom, context: context) }
        let buffer = TUIView.renderToBuffer(content, context: context)
        guard !context.isMeasuring, let storage = context.stateStorage else { return buffer }

        let animation = Self.insertionAnimation(of: transition, context: context)

        let key = AnimationStore.Key(
            identity: context.identity, owner: ObjectIdentifier(Self.self),
            slot: StateIndex.phase)
        // Kept while the view is drawn or served and no longer: a served
        // view's record goes with its picture (`DepartureStore.Departure.arrivalKey`).
        let phase = storage.animations.arrivalPhase(
            for: key, animation: animation,
            nowNanos: context.environment.frameNowNanos, isMeasuring: false, keptByMemos: false)

        // The departure re-declaration is per-frame work a served buffer
        // skips: unmade, the store prunes the record and the removal snaps.
        // At rest the record is a function of what the memo keys on (this
        // buffer, the transition, the palette the fade reads), so the value
        // memo leaves it again on a hit (`DepartureStore.declareAgain(_:animations:)`):
        // a replayable effect, which every gate that cannot replay still
        // declines. Arriving, or back while leaving, the picture moves each
        // frame and no memo may keep it (H91-TRANSITION, 2026-11-28).
        if phase == 1 {
            context.environment.volatileReadTracker?.recordReplayableEffect()
        } else {
            context.environment.volatileReadTracker?.recordRenderSideEffect()
        }

        // Leave the parting picture behind on EVERY frame, so whatever holds
        // this slot can play it out if the next frame does not contain us.
        // Re-declared each frame because nothing else can report an absence —
        // see `DepartureStore` — and unconditionally, because how the view
        // will leave cannot be known while it is present: that is decided by
        // the transaction of the change that removes it, which the slot host
        // hands to the store at removal time.
        //
        // The arrival is folded in. A view removed mid-insertion is only PART
        // present, and its arrival runs on beneath the removal, as SwiftUI's
        // does: the removal takes the view from wherever the arrival has it
        // (`AnyTransition.Effect.leaving`). Once it had arrived, the clock is
        // `nil` and the removal plays as it is.
        //
        // A view that came back while it was leaving is the same view, and
        // the removal runs on beneath its return (`TransitionClock`): it
        // comes back by the removal's effect, from where that has it, so an
        // `asymmetric` move returns from the side it was leaving by. The
        // insertion's effect never plays then, so a removal of the returning
        // view takes the removal's effect alone from where the return has it.
        let now = context.environment.frameNowNanos
        let returning = phase == 1 ? nil : storage.departures.removalInterrupted(at: context.identity, nowNanos: now)
        let (insertion, removal) = (returning == nil ? transition.insertion : transition.removal, transition.removal)
        let arrival = phase == 1 ? nil : storage.animations.arrivalClock(at: key)
        storage.departures.present(
            DepartureStore.Departure(
                viewType: Self.self, width: buffer.width, height: buffer.lines.count,
                explicitAnimation: transition.departureAnimation, arrivalKey: key,
                render: { departurePhase, now in
                    let arrived = TransitionClock.presence(
                        arriving: arrival?.fraction(at: now) ?? 1, returningFrom: returning, at: now)
                    return AnyTransition.Effect.leaving(
                        buffer, insertion: insertion, removal: removal, presence: departurePhase,
                        arrived: min(1, max(0, arrived)), context: context
                    ).slotBuffer()
                }),
            at: context.identity, returningFrom: returning)

        // `!= 1`, not `< 1`: a spring goes PAST its target and comes back, and
        // above 1 is a picture (the view a cell beyond where it lands) rather
        // than a rounding artefact — see ``AnyTransition/Effect/apply(to:phase:context:)``.
        // Exactly 1 is the settled value the store returns for a finished or
        // unanimated arrival, so the fast path still catches every idle frame.
        guard phase != 1 else { return buffer }
        guard let returning else {
            return transition.insertion.apply(to: buffer, phase: phase, context: context).slotBuffer()
        }
        let presence = TransitionClock.presence(arriving: phase, returningFrom: returning, at: now)
        return transition.removal.apply(to: buffer, phase: presence, context: context).slotBuffer()
    }
}

@MainActor extension _TransitionView {
    /// The animation the view arrives with: the one the transition names for
    /// its insertion — `nil`, for none, included — or else the change's, where
    /// the frame can animate. How it leaves is decided on the frame it goes,
    /// from the one the transition names for its removal
    /// (``AnyTransition/departureAnimation``) or that frame's change.
    static func insertionAnimation(of transition: AnyTransition, context: RenderContext) -> Animation? {
        if case .some(let named) = transition.insertionAnimation { return named }
        return context.environment.canAnimate ? context.environment.transaction.effectiveAnimation : nil
    }
}

@MainActor extension _TransitionView: Layoutable {
    /// A transition never changes the size of its slot — see ``AnyTransition``
    /// on why the effects are applied to the buffer rather than to layout — so
    /// this measures exactly as its content, or as a custom body at rest.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard let custom = transition.reducingMotion(in: context.environment).custom else {
            return measureChild(content, proposal: proposal, context: context)
        }
        return custom.measure(
            phase: .identity,
            content: .transitionContent(
                content, at: context.identity, keepingIn: TransitionContentPicture()),
            proposal: proposal, context: context)
    }
}

// MARK: - A body of the app's own

@MainActor extension _TransitionView {
    /// A ``Transition`` with a body of the app's own: the body at rest, or —
    /// arriving — scrubbed from `.willAppear`, leaving behind the body
    /// scrubbed towards `.didDisappear` around the content's last picture.
    ///
    /// The same arrival phase, explicit animation and departure contract as
    /// the effects path above; only what is drawn at a given presence
    /// differs. See ``Transition`` and `TransitionScrub`.
    private func renderBody(of custom: _AnyTransitionBox, context: RenderContext) -> FrameBuffer {
        let picture = TransitionContentPicture()
        let live = PlaceholderSource.transitionContent(
            content, at: context.identity, keepingIn: picture)
        guard !context.isMeasuring, let storage = context.stateStorage else {
            return custom.render(phase: .identity, content: live, context: context)
        }

        let animation = Self.insertionAnimation(of: transition, context: context)
        // Per-frame work no memo may skip, for the reasons the effects path
        // gives.
        context.environment.volatileReadTracker?.recordRenderSideEffect()

        let key = AnimationStore.Key(
            identity: context.identity, owner: ObjectIdentifier(Self.self),
            slot: StateIndex.phase)
        let now = context.environment.frameNowNanos
        let phase = storage.animations.arrivalPhase(
            for: key, animation: animation, nowNanos: now, isMeasuring: false)
        // Back while it was leaving: from `.didDisappear`, where the removal
        // running on has it, as the effects path comes back by the removal.
        let returning = phase == 1 ? nil : storage.departures.removalInterrupted(at: context.identity, nowNanos: now)
        var buffer = custom.render(
            presence: TransitionClock.presence(arriving: phase, returningFrom: returning, at: now),
            from: returning == nil ? .willAppear : .didDisappear, content: live,
            recordingAround: .transitionBlank(content, at: context.identity), context: context)
        if phase != 1 {
            // The slot is the body's size at rest, which is what the layout
            // measured; a body bigger part-way is drawn inside it.
            let rest = custom.measure(
                phase: .identity, content: live,
                proposal: ProposedViewSize(width: context.availableWidth, height: context.availableHeight),
                context: context)
            buffer = buffer.clamped(toWidth: rest.width, height: rest.height)
        }

        // The content's picture, as the body was handed it this frame: a
        // departing view has nothing else left to draw.
        let parting = picture.buffer ?? FrameBuffer()
        let arrival = phase == 1 ? nil : storage.animations.arrivalClock(at: key)
        let (width, height) = (buffer.width, buffer.lines.count)
        storage.departures.present(
            DepartureStore.Departure(
                viewType: Self.self, width: width, height: height,
                explicitAnimation: transition.departureAnimation,
                render: { departurePhase, now in
                    let arrived = min(
                        1,
                        max(
                            0,
                            TransitionClock.presence(
                                arriving: arrival?.fraction(at: now) ?? 1, returningFrom: returning, at: now)))
                    // Returning, its values were never at `.willAppear`'s:
                    // each is taken from where the return has it.
                    return custom.render(
                        presence: returning == nil ? departurePhase : departurePhase * arrived,
                        arrived: returning == nil ? arrived : 1, from: .didDisappear,
                        content: .departedContent(parting),
                        recordingAround: .departedBlank(parting), context: context
                    ).clamped(toWidth: width, height: height)
                }),
            at: context.identity, returningFrom: returning)
        return buffer
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

@MainActor extension _TransitionView: CarriesTransition {}

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _TransitionView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    /// Its content's geometry is its own — a transition draws its view displaced, but lays it out where it is, as an offset does — so a guide
    /// inside it passes unmoved (``SingleContentWrapper/_keepsContentGeometry``).
    static var _keepsContentGeometry: Bool { true }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - In a Form

// Probe: Tools/SwiftUIProbes/Form rows.
/// A transition written on a form row — the row an animated `if` holds — is
/// the row's the form lays out, which keeps its place, as SwiftUI's form keeps
/// it (measured).
@MainActor extension _TransitionView: FormRowRewrapping {
    var formRowContent: Content { content }

    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        _TransitionView<V>(content: row, transition: transition)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _TransitionView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _TransitionView: GridRowProviding where Content: GridRowProviding {}
