//  🖥️ TUI — A Terminal UI framework for Swift
//  DefaultTransition.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// The default transition: a view an `if` puts in or takes out under an animated
// change fades, as SwiftUI's does with no `.transition` written. The branch an
// `if`/`else` takes, a `switch`'s case and a `ForEach`'s row fade in too,
// through the container that places them (`ChildFade`) or, for a conditional
// drawn whole, through its own branch record (`BranchTransition`); what they
// leave goes at once, which `ChildFade` says why.
//
// ## Why one record per `if`, and not a re-declaration per frame
//
// An explicit `.transition` re-declares its view every frame it renders (see
// `DepartureStore`): nothing else can report that the view has gone. That made
// every subtree holding one uncacheable, which was fine for the views an app
// chose to transition and not for every `if` in it — measured, a version that
// did that cost +9.5% on `dashboard` and +7.4% on `menus`, warm. (Since
// H91-TRANSITION a memo stores a subtree whose transitions are at rest and
// leaves their records again on each hit, `DepartureStore.declareAgain(_:animations:)`:
// a journal entry and a write per record, where this record costs nothing.)
//
// Here the `if` reports for itself instead: it renders both ways, so it can say
// "I hold a view, and this is what it drew" and "I am empty" (`OptionalPresence`),
// the way an `if`/`else` notes which branch it took. The record is written only
// when the `if` renders, and a memo that serves the subtree leaves it standing —
// it is swept as the branch records are, so a served subtree keeps it — so
// nothing is replayed and no cache is turned off. The closure that draws the
// view leaving is made only when an animated change takes it out.
//
// An arrival is an `if` that was empty and now holds a view. One seen for the
// first time is not, so an `if` inside a view that is itself arriving does not
// fade a second time: SwiftUI transitions the view that was inserted, not each
// view inside it. Nor is one seen again after a pass unseen — inside a view
// that went and has come back — whose record is of a frame nobody has seen
// since; and a view it held then does not leave now
// (`StateStorage.wasOnScreenLastPass(writtenOn:at:)`).

/// A view that carries a transition of its own, so the default one stands
/// aside for it.
package protocol CarriesTransition {}

/// What an `if`'s slot held when it last rendered.
struct OptionalPresence {
    /// The picture its view drew, or `nil` when the slot was empty.
    var picture: FrameBuffer?
    /// Where the view drew it — the address a `nil` keeps a slot open at.
    var identity: ViewIdentity?
    /// The arrival in progress, if the view is still fading in.
    var arrival: TransitionClock?
    /// The removal the view came back during, while it is fading in again:
    /// it comes back from wherever that has it (``TransitionClock``).
    var returningFrom: TransitionClock?
    /// The render pass that last wrote the record (`StateStorage.currentPass`),
    /// which keeps it through the sweep.
    var pass: UInt32 = 0
    /// Whether the `if` had rendered before: `false` on a record made just
    /// now, which is a first sight and never an arrival.
    var seen = false
    /// Whether the `if` held a view when it last rendered — through its
    /// default transition or not, or as the members of structure it handed to
    /// the stack (`StateStorage.holdProvidedMembers(_:at:transitioned:)`) —
    /// so that the render that finds it empty drops that view's state
    /// (``StateStorage/dropOptionalContent(at:heldAt:)``).
    var holds = false
    /// The members a transition written on the structure the `if` holds was
    /// put round, as the `if` last handed them over, while any may yet leave
    /// (``StateStorage/departingTransitionedMembers(at:context:)``).
    var transitionedMembers: [ChildView] = []
}

/// An `if`'s present view as a stack draws it: unchanged, with its picture
/// recorded against the `if` and faded while it arrives.
///
/// A view of its own rather than a `ModifiedView`, so that what inspects a
/// stack's children — a `List` reading a `Section`, a split view reading a
/// column's frame — can look through it: see `ChildView.wrappedView`.
struct _DefaultTransitionView<Content: View>: View {
    let content: Content

    var body: Never {
        fatalError("_DefaultTransitionView renders via Renderable")
    }
}

/// Content an `if` draws through its default transition, and nothing else.
@MainActor
protocol DefaultTransitionWrapping {
    var transitionedView: any View { get }
}

extension _DefaultTransitionView: DefaultTransitionWrapping {
    var transitionedView: any View { content }
}

extension _DefaultTransitionView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let buffer = TUIView.renderToBuffer(content, context: context)
        guard let scope = context.identity.parent else { return buffer }
        return DefaultTransition.present(buffer, scope: scope, context: context)
    }
}

extension _DefaultTransitionView: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

package enum DefaultTransition {
    /// Whether an `if` holding a view whose picture is of `type` takes the
    /// default: not where that view is a transition of the app's own.
    @MainActor
    static func applies(toPictureType type: Any.Type) -> Bool {
        !(type is CarriesTransition.Type)
    }

    /// The animation the current frame's change runs under, if it animates.
    @MainActor
    static func frameAnimation(_ context: RenderContext) -> Animation? {
        let environment = context.environment
        return environment.animationFrame.canAnimate ? environment.transaction.effectiveAnimation : nil
    }

    /// Records `buffer` as what the `if` at `scope` holds, and returns it as
    /// it is drawn this frame: faded while it arrives.
    @MainActor
    static func present(_ buffer: FrameBuffer, scope: ViewIdentity, context: RenderContext) -> FrameBuffer {
        guard !context.isMeasuring, let storage = context.stateStorage, !storage.isDrawingThrowaway else {
            return buffer
        }
        // A transition of the view's own, declared at this address as the
        // content drew, plays the arrival. The picture is kept all the same:
        // where something is drawn round that transition — `X.transition(t)
        // .padding()` — its own removal would lose it, and the `if` fades the
        // whole picture out instead (`absentOptional`).
        let ownsArrival = storage.departures.isPresent(at: context.identity)
        let phase = storage.presentOptional(
            at: scope, identity: context.identity, picture: buffer,
            animation: ownsArrival ? nil : frameAnimation(context), nowNanos: context.environment.frameNowNanos)
        guard phase != 1 else { return buffer }
        // Moving: a function of time, which no memo may keep.
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        return faded(buffer, by: min(1, max(0, phase)))
    }

    /// Tells the `if` at `scope` it is empty: what it held starts leaving, if
    /// it was drawn and this change animates; and, on the render that finds
    /// it empty, the view it held loses its state.
    @MainActor
    static func absent(scope: ViewIdentity, pictureType: Any.Type, context: RenderContext) {
        guard let storage = context.stateStorage, !storage.isDrawingThrowaway else { return }
        let emptied = storage.absentOptional(
            at: scope, pictureType: pictureType, frameAnimation: frameAnimation(context),
            nowNanos: context.environment.frameNowNanos, isMeasuring: context.isMeasuring)
        dropState(of: emptied, at: scope, storage: storage, context: context)
    }

    /// Notes that the `if` at `scope` holds a view with a transition of its
    /// own, which takes no default — drawn at `identity` when the `if` draws
    /// it itself, below `scope` otherwise — so that the render that finds it
    /// empty drops the view's state, as ``absent(scope:pictureType:context:)``
    /// does for the default's. Nothing on a measure.
    @MainActor
    static func held(scope: ViewIdentity, drawnAt identity: ViewIdentity?, context: RenderContext) {
        guard !context.isMeasuring, let storage = context.stateStorage, !storage.isDrawingThrowaway else { return }
        storage.holdOptional(at: scope, drawnAt: identity)
    }

    /// Tells the `if` at `scope`, whose view has a transition of its own, that
    /// it is empty: on the render that finds it so, that view loses its state.
    @MainActor
    static func emptied(scope: ViewIdentity, context: RenderContext) {
        guard !context.isMeasuring, let storage = context.stateStorage, !storage.isDrawingThrowaway else { return }
        dropState(of: storage.emptyOptional(at: scope), at: scope, storage: storage, context: context)
    }

    // Found by lane MODALS's probe.
    /// Drops the state of the view the `if` at `scope` held, where it has
    /// just been emptied, as a removed view's state goes in SwiftUI. The prune
    /// at the pass's end did it wherever nothing retains it; under a container
    /// that keeps its subtree's — a lazy stack, a `List`, a `Table` — the
    /// view came back with it. Not inside
    /// `keepsStateWhileHidden()`, which asks for the state to be kept, as a
    /// conditional's flip there keeps it.
    @MainActor
    private static func dropState(
        of emptied: (Bool, heldAt: ViewIdentity?), at scope: ViewIdentity, storage: StateStorage,
        context: RenderContext
    ) {
        guard emptied.0 else { return }
        if context.environment.keepsHiddenState {
            storage.noteHiddenBranch(scope, includingItself: emptied.heldAt == scope)
        } else {
            storage.dropOptionalContent(at: scope, heldAt: emptied.heldAt)
        }
    }

    // Probes: Tools/SwiftUIProbes/Transitions/tr3.out T14,
    // Tools/SwiftUIProbes/Matched geometry/mg3.out A1, A2.
    /// `buffer` at `factor` of its strength, as `.opacity` draws it: its
    /// lines, and the layers it draws past them — an `.offset` child, a matched
    /// view carried from another's frame — which are its own drawing,
    /// displaced, and fade with it as SwiftUI's do (measured). A layer over the
    /// whole screen it only hosts — a sheet — is left alone
    /// (``OpacityFading/fadingOverlays(_:by:cycle:)``).
    package static func faded(_ buffer: FrameBuffer, by factor: Double) -> FrameBuffer {
        guard factor < 1 else { return buffer }
        var faded = buffer
        faded.opacityRegions = OpacityFading.fading(
            buffer.opacityRegions, by: factor, cycle: nil, wholeOf: buffer, appendingRectangle: !buffer.isEmpty)
        if !buffer.overlays.isEmpty { faded.overlays = OpacityFading.fadingOverlays(buffer.overlays, by: factor) }
        return faded
    }
}

extension StateStorage {
    /// Whether the `if` at `scope` is fading its view in — so the container
    /// that view is a child of leaves it to the `if` (`ChildFade`).
    func isArrivingOptional(at scope: ViewIdentity) -> Bool {
        optionalPresence[scope]?.arrival != nil
    }

    // A/B of 2026-10-14: the 3.4% below.
    /// Records that the `if` at `scope` holds a view that drew `picture` at
    /// `identity`, and returns how far it has arrived: `1` at rest, less while
    /// it fades in after an animated change put it there.
    ///
    /// One access to the table a render — the record is read and written where
    /// it lies, through the dictionary's in-place accessor — and no mark in the
    /// active set: the record carries the pass that wrote it, which is what
    /// the sweep keeps it by. A lookup, a store and a mark per `if` per frame
    /// cost up to 3.4% of a cold `menus` frame.
    ///
    /// An `if` that has come back after a pass unseen is a new view's, and
    /// what it holds appears rather than arrives
    /// (``wasOnScreenLastPass(writtenOn:at:)``).
    func presentOptional(
        at scope: ViewIdentity, identity: ViewIdentity, picture: FrameBuffer, animation: Animation?,
        nowNanos: Int64
    ) -> Double {
        let (phase, isArriving, started) = Self.present(
            &optionalPresence[scope, default: OptionalPresence()], identity: identity, picture: picture,
            animation: animation, nowNanos: nowNanos, pass: currentPass,
            wasOnScreen: { self.wasOnScreenLastPass(writtenOn: $0, at: scope) },
            endingRemoval: { self.departures.endRemoval(at: identity, nowNanos: nowNanos) })
        if isArriving { optionalArrivalWalk = currentWalk }
        // The change's completion waits for it, as for every other animation
        // the change starts.
        if started, let animation { animationCompletions.noteStarted(animation, at: nowNanos, key: nil) }
        return phase
    }

    /// Whether an `if` drew its view part of the way through its arrival in
    /// the walk just made, and so needs another frame: the run loop's
    /// question, asked once a frame.
    ///
    /// The arrival's clock is in the `if`'s own record, not the animation
    /// store's, so nothing else asks for its frames: a view that faded in
    /// alone, nothing beside it moving, was drawn once, at nothing, and
    /// stayed so until something else drew a frame.
    ///
    /// A note the `if` leaves as it draws, not a count of the records with a
    /// clock: an `if` that has left the tree, is windowed out or is served
    /// from a memo draws nothing and asks for nothing, and a still screen
    /// walks no table to say so.
    package var hasArrivingOptionals: Bool {
        optionalArrivalWalk == currentWalk
    }

    /// ``presentOptional(at:identity:picture:animation:nowNanos:)`` on the
    /// record in place; `wasOnScreen` answers for the pass the record was
    /// last written on, and is asked only of an `if` that held nothing;
    /// `endingRemoval` ends the removal of the view it held, if one is
    /// playing, and is asked only of an `if` its view has come back to.
    /// Returns how far the view has arrived, whether it is still arriving,
    /// and whether it started to on this render.
    private static func present(
        _ record: inout OptionalPresence, identity: ViewIdentity, picture: FrameBuffer, animation: Animation?,
        nowNanos: Int64, pass: UInt32, wasOnScreen: (UInt32) -> Bool, endingRemoval: () -> TransitionClock?
    ) -> (phase: Double, isArriving: Bool, started: Bool) {
        var started = false
        // Seen before and empty: the view has come back, and whatever removal
        // of it was playing ends. Put there by an animated change: arriving,
        // from wherever that removal had it (`TransitionClock`) — removed and
        // inserted again at 30%, SwiftUI's fade went on from 0.71, not 0.
        if record.seen, record.picture == nil, wasOnScreen(record.pass) {
            let interrupted = endingRemoval()
            if let animation {
                record.arrival = TransitionClock(animation: animation, startNanos: nowNanos)
                record.returningFrom = interrupted
                started = true
            }
        }
        record.picture = picture
        record.identity = identity
        record.pass = pass
        record.seen = true
        record.holds = true
        guard let arrival = record.arrival else { return (1, false, false) }
        guard !arrival.animation.isFinished(at: Double(nowNanos - arrival.startNanos) / 1_000_000_000) else {
            record.arrival = nil
            record.returningFrom = nil
            return (1, false, started)
        }
        let phase = TransitionClock.presence(
            arriving: arrival.fraction(at: nowNanos), returningFrom: record.returningFrom, at: nowNanos)
        return (phase, true, started)
    }

    /// Records that the `if` at `scope` is empty. If it held a view that drew
    /// and `frameAnimation` animates the change, that view's picture starts
    /// leaving from where it drew, for the slot the `nil` keeps to play.
    ///
    /// A measure may start the departure — it is what the render that follows
    /// would start, and the slot must be measured with it — but writes nothing
    /// else, so it looks the record up rather than making one. A render makes
    /// or changes the record in place, with one access, as
    /// ``presentOptional(at:identity:picture:animation:nowNanos:)`` does.
    ///
    /// Returns whether this render emptied it — it held a view when it last
    /// rendered — and where that view drew; never on a measure.
    func absentOptional(
        at scope: ViewIdentity, pictureType: Any.Type, frameAnimation: Animation?, nowNanos: Int64,
        isMeasuring: Bool
    ) -> (Bool, heldAt: ViewIdentity?) {
        if isMeasuring, optionalPresence[scope]?.picture == nil { return (false, nil) }
        let pass = isMeasuring ? nil : currentPass
        return Self.absent(
            &optionalPresence[scope, default: OptionalPresence()], pictureType: pictureType,
            frameAnimation: frameAnimation, nowNanos: nowNanos, pass: pass, departures: departures,
            wasOnScreen: { self.wasOnScreenLastPass(writtenOn: $0, at: scope) })
    }

    /// Records that the `if` at `scope` holds a view with a transition of its
    /// own (``DefaultTransition/held(scope:drawnAt:context:)``): one access to
    /// the table, stamped with the pass as ``presentOptional(at:identity:picture:animation:nowNanos:)``
    /// stamps its record.
    func holdOptional(at scope: ViewIdentity, drawnAt identity: ViewIdentity?) {
        let pass = currentPass
        Self.hold(&optionalPresence[scope, default: OptionalPresence()], drawnAt: identity, pass: pass)
    }

    private static func hold(_ record: inout OptionalPresence, drawnAt identity: ViewIdentity?, pass: UInt32) {
        record.holds = true
        record.identity = identity
        record.pass = pass
        record.seen = true
    }

    /// Records that the `if` at `scope`, whose view has a transition of its
    /// own, is empty, and returns whether this render emptied it and where its
    /// view drew. An `if` that never held one has no record, and is looked up
    /// and left.
    func emptyOptional(at scope: ViewIdentity) -> (Bool, heldAt: ViewIdentity?) {
        guard optionalPresence[scope]?.holds == true else { return (false, nil) }
        let pass = currentPass
        return Self.empty(&optionalPresence[scope, default: OptionalPresence()], pass: pass)
    }

    private static func empty(_ record: inout OptionalPresence, pass: UInt32) -> (Bool, heldAt: ViewIdentity?) {
        let heldAt = record.identity
        record.holds = false
        record.identity = nil
        record.pass = pass
        return (true, heldAt)
    }

    /// ``absentOptional(at:pictureType:frameAnimation:nowNanos:isMeasuring:)``
    /// on the record in place; `pass` is `nil` on a measure, which stamps
    /// nothing. A view the `if` held before it went unseen for a pass is
    /// not one anybody saw leave: its picture is dropped, not played.
    private static func absent(
        _ record: inout OptionalPresence, pictureType: Any.Type, frameAnimation: Animation?, nowNanos: Int64,
        pass: UInt32?, departures: DepartureStore, wasOnScreen: (UInt32) -> Bool
    ) -> (Bool, heldAt: ViewIdentity?) {
        let lastWritten = record.pass
        // Emptied by this render: it held a view when it last rendered. A
        // measure empties nothing.
        let emptied = pass != nil && record.holds
        let heldAt = emptied ? record.identity : nil
        if let pass {
            record.pass = pass
            record.seen = true
            record.holds = false
        }
        guard let picture = record.picture else { return (emptied, heldAt) }
        // A view with a transition of its own left its picture here too, and
        // plays its removal itself — where that picture is all the `if` drew.
        // Where something was drawn round the transition (`X.transition(t)
        // .padding()`), its picture would lose that, and the whole picture
        // fades instead, as a view with no transition does.
        if let frameAnimation, let identity = record.identity,
            !departures.hasEntry(at: identity, leftBy: pictureType), wasOnScreen(lastWritten)
        {
            // A view removed while it was still fading in leaves from where
            // its arrival has got by then, the arrival running on beneath the
            // removal as SwiftUI's does (``TransitionClock``): it is
            // `arrived × phase` present, not `phase` (the first frame of its
            // removal popped it to full strength) nor its strength when it
            // went times `phase`.
            let (arrival, returning) = (record.arrival, record.returningFrom)
            departures.beginDeparture(
                DepartureStore.Departure(
                    viewType: pictureType, width: picture.width, height: picture.lines.count,
                    explicitAnimation: nil,
                    render: { phase, now in
                        let arrived: Double = min(
                            1,
                            max(
                                0,
                                TransitionClock.presence(
                                    arriving: arrival?.fraction(at: now) ?? 1, returningFrom: returning, at: now)))
                        return DefaultTransition.faded(picture, by: phase * arrived)
                    }),
                at: identity, animation: frameAnimation, nowNanos: nowNanos)
        }
        record.picture = nil
        record.identity = nil
        record.arrival = nil
        record.returningFrom = nil
        return (emptied, heldAt)
    }
}
