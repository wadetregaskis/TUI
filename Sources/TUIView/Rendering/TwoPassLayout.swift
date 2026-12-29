//  🖥️ TUI — A Terminal UI framework for Swift
//  TwoPassLayout.swift
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import TUICore

// MARK: - Two-Pass Layout Support

/// Measures a child view without rendering it.
///
/// Uses `sizeThatFits` if the view is `Layoutable`, otherwise falls back
/// to rendering and measuring the buffer.
///
/// - Parameters:
///   - view: The child view.
///   - proposal: The proposed size from the parent.
///   - context: The rendering context.
/// - Returns: The size this view needs.
@MainActor
package func measureChild<V: View>(_ view: V, proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
    MeasureWalk.memoizedMeasure(view, proposal: proposal, context: context, remembersDescendants: true)
}

/// How ``measureChild(_:proposal:context:)`` measures a view, and the measures
/// that ask it something narrower.
package enum MeasureWalk {
    /// ``measureChild(_:proposal:context:)`` for a question nothing else in the
    /// pass will ask: this pass's memo keeps the answer, and none of the answers
    /// the measure found on the way to it.
    ///
    /// For a probe — a measure made to learn one thing about a subtree that is
    /// drawn, and so measured, somewhere else, at another identity or from a
    /// view value built afresh. Every node a measure visits leaves an entry in
    /// the per-pass memo, and a probe's are dead weight: nothing but the probe
    /// measures there, and the probe's own entry already answers a repeat of it.
    /// They are not free, either. The memo is one dictionary, emptied every pass
    /// with its capacity kept, so what a probe adds to the biggest pass is paid
    /// until the scratch trimmer next looks, and enough of it tips the table past
    /// a power of two — a doubled table kept for hundreds of frames, and the old
    /// one alive beside the new one while it rehashes.
    ///
    /// Lookups still read the memo, the probe's own and every one beneath it: an
    /// answer another measure stored is as good here as anywhere, and the subtree
    /// a probe asks about has usually just been measured by the render that laid
    /// it out. Only storing stops — beneath the probe a miss is measured and kept
    /// nowhere, which a probe inside a probe finds too (``RenderCache/isProbing``).
    @MainActor
    package static func measureChildRememberingOnlyItself<V: View>(
        _ view: V, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize {
        memoizedMeasure(view, proposal: proposal, context: context, remembersDescendants: false)
    }

    /// The body of ``measureChild(_:proposal:context:)`` and its probe twin
    /// ``measureChildRememberingOnlyItself(_:proposal:context:)``: the
    /// deep-nesting guard, this pass's measure memo, and the measure itself.
    ///
    /// Inlined into both, so the flag is a constant each folds away:
    /// `measureChild` is on the path deep nesting recurses through, and a branch
    /// or a larger frame there is paid by every measured node.
    @inline(__always)
    @MainActor
    fileprivate static func memoizedMeasure<V: View>(
        _ view: V, proposal: ProposedViewSize, context: RenderContext, remembersDescendants: Bool
    ) -> ViewSize {
        // Deep-nesting guard: if the recursion is about to overflow the stack, stop
        // descending and answer the size of the notice drawn in its place, rather
        // than crash with SIGSEGV. See StackGuard — this measures the real remaining
        // stack, so it only ever trips on pathologically deep trees. Not zero: see
        // `DepthLimit`.
        if !StackGuard.hasHeadroom() { return DepthLimit.measured(V.self, proposal: proposal, context: context) }

        // Serve this pass's memo if the same view has already been measured at the
        // same proposal. Two-pass layout re-measures a subtree once per enclosing
        // level, so a chain of N nested containers measures the tail N times —
        // O(depth²) work for O(depth) tree (measured: the `deep` stress scenario
        // costs 7.0ms / 78.2ms / 474.7ms per frame at 1×/4×/10× depth).
        //
        // Only when a `VolatileReadTracker` is already installed: the render loop
        // installs one for each walk, and requiring it keeps this off standalone
        // measurement paths (and off the cost of minting one per call) and off
        // what is measured between walks, when the loop has taken it down
        // (`RenderCache.endVolatileReadTracking()`).
        //
        // Read off the CACHE, not out of the environment. It is the same object —
        // `EnvironmentValues.installVolatileReadTracker` puts it in both places —
        // but this gate is passed once per measured node, ~14,400 times on a
        // `fanout` frame, and an `EnvironmentValues` read of a present key is a
        // hash, an `[ObjectIdentifier: Any]` probe, a `swift_dynamicCast` and a
        // retain, where the mirror is a load from a class this context already
        // holds as a stored field. The same hoist `renderCache` and `stateStorage`
        // got, one level further in.
        if let cache = context.renderCache, let tracker = cache.volatileReadTracker {
            // Debug-only, and the whole reason reading the mirror is sound: if some
            // path installed a tracker into the environment WITHOUT mirroring it,
            // or measured in a context an earlier walk captured after a later walk
            // installed its own, the counters snapshotted below belong to a
            // different object than the one this subtree's volatile reads record
            // to, and every unsafe measurement would be stored as safe — wrong
            // sizes, no diagnostic.
            // Costs exactly the environment probe this change removes, in builds
            // where nothing is being measured.
            assert(
                context.environment.volatileReadTracker === tracker,
                "the pass's volatile-read tracker was installed without mirroring it onto the render "
                    + "cache — install one with EnvironmentValues.installVolatileReadTracker(_:) — or "
                    + "outlived its walk (RenderCache.endVolatileReadTracking())")
            // `nil` for a view whose value cannot be hashed without reading bytes
            // it may leave undefined (see `ValueHashPlan.Shape.bypass`): measured,
            // and neither looked up nor kept.
            let key = measureKey(for: view, proposal: proposal, context: context, cache: cache)
            if let key,
                let served = servedMeasure(view, key: key, proposal: proposal, context: context, cache: cache)
            {
                return served
            }
            // The same gate `EquatableView`/`_MemoizedRow` use: a subtree that
            // declares a render side effect or reads a per-frame-volatile value is
            // measured, but not remembered.
            let unsafeBefore = tracker.cacheUnsafeCount
            // A computation of its own, whose lease the entry records and a hit
            // hands on: a size measured here and served later this pass into a
            // computation whose result is kept — a hug's walk, a memo's size —
            // keeps the scopes this measure armed. Its OWN lease, never the one
            // enclosing it: that may be the frame's, which a kept result must never
            // hold (it holds every lease the frame used, and each frame would hold
            // the one before), or an enclosing computation's, which holds this one
            // (see `ObservationLeases`).
            let leaseMark = cache.leases.beginComputation()
            let size: ViewSize
            if remembersDescendants {
                size = measureChildUncached(view, proposal: proposal, context: context)
            } else {
                // The memo detached from everything beneath, and read-only there:
                // the probe's subtree reads it (below) but stores nothing, and this
                // measure's own store below is the one entry a probe keeps.
                // Detached rather than held by a count every store would test:
                // that check, on the store path every measured node takes, cost
                // `churn` 2.1% and `gradients` 1.2% with no probe in the tree at
                // all. Put back as found, for a tracker installed beneath a probe
                // (`withVolatileReadTracker`) with a probe of its own under it.
                let wasProbing = cache.isProbing
                cache.volatileReadTracker = nil
                cache.isProbing = true
                size = measureChildUncached(view, proposal: proposal, context: context)
                cache.isProbing = wasProbing
                cache.volatileReadTracker = tracker
            }
            let lease = cache.leases.endComputation(leaseMark)
            if let key, tracker.cacheUnsafeCount == unsafeBefore {
                cache.storeMeasure(
                    key: key,
                    proposalWidthWasSpecified: proposal.width != nil,
                    proposalHeight: proposal.height,
                    availableHeight: context.availableHeight,
                    size: size,
                    lease: lease,
                    measuring: view)
            }
            return size
        }
        // Beneath a probe: asked only where the gate above found no tracker, so an
        // ordinary measure in the render loop, which always has one, never reads it.
        if let cache = context.renderCache, cache.isProbing {
            return measureBeneathProbe(view, proposal: proposal, context: context, cache: cache)
        }
        return measureChildUncached(view, proposal: proposal, context: context)
    }

    /// A measure beneath a probe: served from this pass's memo when it can be, and
    /// measured and kept nowhere when it cannot. See
    /// ``measureChildRememberingOnlyItself(_:proposal:context:)``.
    ///
    /// Out of line, so the path an ordinary measure takes is only the call to it,
    /// behind a test it never passes.
    @inline(never)
    @MainActor
    private static func measureBeneathProbe<V: View>(
        _ view: V, proposal: ProposedViewSize, context: RenderContext, cache: RenderCache
    ) -> ViewSize {
        let key = measureKey(for: view, proposal: proposal, context: context, cache: cache)
        if let key, let served = servedMeasure(view, key: key, proposal: proposal, context: context, cache: cache) {
            return served
        }
        cache.measuresBeneathProbes &+= 1
        if cache.probeMissLog != nil {
            if let key {
                cache.probeMissLog?.append(
                    "\(V.self) \(key); held: \(cache.measureKeys(sharingTypeAndIdentityWith: key))")
            } else {
                cache.probeMissLog?.append("\(V.self) unhashable")
            }
        }
        return measureChildUncached(view, proposal: proposal, context: context)
    }

    /// This pass's measure-memo key for `view` asked `proposal` in `context`, or
    /// `nil` when `view`'s value cannot be hashed — its type holds something the
    /// value hash cannot read without reading bytes a value may leave undefined —
    /// and the memo must measure it without looking it up or keeping it.
    @inline(__always)
    @MainActor
    private static func measureKey<V: View>(
        for view: V, proposal: ProposedViewSize, context: RenderContext, cache: RenderCache
    ) -> RenderCache.MeasureKey? {
        // An action never sizes a view: see `_SizedWithoutItsActions`.
        guard let valueHash = cache.valueHashPlans.viewValueHash(view, leavingOutActions: true) else {
            cache.noteMeasureMemoBypass()
            // A chain of `AnyView`s too long to hash asks for a whole stack of steps
            // at every level: it counts toward what stops the walk.
            if cache.valueHashPlans.takeStackRanShort() { StackGuard.noteStop() }
            return nil
        }
        return RenderCache.MeasureKey(
            identityHash: measureIdentityHash(context),
            effectiveWidth: proposal.width ?? context.availableWidth,
            availableWidth: context.availableWidth,
            hasExplicitWidth: context.hasExplicitWidth,
            hasExplicitHeight: context.hasExplicitHeight,
            viewType: ObjectIdentifier(V.self),
            valueHash: valueHash)
    }

    /// What this pass's measure memo holds at `key` for this query, or `nil` when
    /// it holds nothing that can serve it.
    ///
    /// Under ``RenderCache/verifiesMeasureMemo`` a hit is measured afresh and the
    /// fresh size returned, with any difference from the served one noted.
    @inline(__always)
    @MainActor
    private static func servedMeasure<V: View>(
        _ view: V, key: RenderCache.MeasureKey, proposal: ProposedViewSize, context: RenderContext,
        cache: RenderCache
    ) -> ViewSize? {
        // What this query can accept without a clamp — the gate a stored
        // ``ViewSize/isNaturalSize`` answer has to clear to serve it.
        let verticalBudget = min(proposal.height ?? Int.max, context.availableHeight)
        guard
            let cached = cache.lookupMeasure(
                key: key,
                proposalWidthWasSpecified: proposal.width != nil,
                proposalHeight: proposal.height,
                availableHeight: context.availableHeight,
                verticalBudget: verticalBudget)
        else { return nil }
        if RenderCache.verifiesMeasureMemo {
            // The fresh size, not the served one: a debugging aid the layout
            // shows, as the render verifier draws its fresh render. Observing
            // nothing past the check (see `ValueMemo.verifyServe`).
            let checkMark = cache.leases.beginDetachedComputation()
            let fresh = measureChildUncached(view, proposal: proposal, context: context)
            _ = cache.leases.endComputation(checkMark)
            if fresh != cached {
                cache.noteMeasureMemoMismatch(
                    viewType: String(describing: V.self), served: cached, fresh: fresh,
                    proposal: proposal, availableWidth: context.availableWidth,
                    availableHeight: context.availableHeight,
                    identity: context.identity.path)
            }
            return fresh
        }
        return cached
    }

    /// The identity half of a ``RenderCache/MeasureKey``: the identity's structural
    /// hash, with ``RenderContext/measureGeneration`` folded in when a container has
    /// set one.
    ///
    /// Folded here rather than carried as its own key field because the key is
    /// probed around two thousand times a frame and copied on every probe: an eighth
    /// field grew it by a word and cost **+2.1% on the `anyview` stress scenario**,
    /// for a value that is 0 for every view in almost every pass. This way the
    /// common path is one integer compare.
    /// Branchless, and deliberately: generation 0 multiplies to zero and the xor is
    /// the identity, so the common path is one multiply and one xor with no
    /// prediction to get wrong. A `guard generation != 0` here measured +1.5% on the
    /// `modifiers` stress scenario, which is the shape with the most `measureChild`
    /// calls per row.
    @inline(__always)
    private static func measureIdentityHash(_ context: RenderContext) -> Int {
        measureIdentityHash(context.identity, generation: context.measureGeneration)
    }

    /// `measureChild`'s key hash for `identity` measured under `generation` — also
    /// what `RenderCache.forgetSizes(of:measureGeneration:)` matches a per-pass
    /// entry by, so the two cannot disagree about where an entry lives.
    @inline(__always)
    static func measureIdentityHash(_ identity: ViewIdentity, generation: UInt8) -> Int {
        let structural = UInt64(bitPattern: Int64(identity.structuralHash))
        // The golden-ratio odd constant: each of the 255 non-zero generations gets a
        // distinct, well-spread mask, and generation 0 gets none at all.
        let folded = UInt64(generation) &* 0x9E37_79B9_7F4A_7C15
        return Int(truncatingIfNeeded: structural ^ folded)
    }

    /// ``measureChild`` without the per-pass memo — the measurement itself.
    @MainActor
    private static func measureChildUncached<V: View>(
        _ view: V, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize {
        // Measure what will be DRAWN: an `Animatable` view mid-animation is a
        // different size from the one the tree describes, and a measure that used
        // the target would lay out for a frame that is not on screen yet. Here
        // rather than in `measureChild` so it falls INSIDE that memo's
        // cache-unsafe window — an animating subtree must be measured every frame,
        // not remembered. Reads the store without writing it.
        //
        // Branched, not folded, for the reason `renderToBuffer` gives: rebinding
        // `view` unconditionally copies the struct on every measured child, and
        // deep nesting measures the tail once per enclosing level.
        if V._isAnimatable { return measureAnimating(view, proposal: proposal, context: context) }
        return measureResolved(view, proposal: proposal, context: context)
    }

    /// ``measureChildUncached(_:proposal:context:)`` for an `Animatable` view, out
    /// of line for the reason `RenderWalk.renderAnimating` is: its `V?` was an `Optional<V>`
    /// metadata lookup at the unspecialised caller's entry, paid by every measured
    /// view.
    @MainActor
    @inline(never)
    private static func measureAnimating<V: View>(
        _ view: V, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize {
        if let animated = RenderWalk.resolvingAnimation(view, context: context, isMeasuring: true) {
            return measureResolved(animated, proposal: proposal, context: context)
        }
        return measureResolved(view, proposal: proposal, context: context)
    }

    /// ``measureChildUncached(_:proposal:context:)`` once the animation
    /// substitution is settled.
    @MainActor
    private static func measureResolved<V: View>(
        _ view: V, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize {
        #if DEBUG
        context.renderCache?.witnessWalk(V.self, context: context, isMeasuring: true)
        #endif
        // Use Layoutable if available (mark as measuring to suppress side-effects).
        //
        // Spacer is handled here too: it conforms to `Layoutable` and its
        // `sizeThatFits` returns the same fully-flexible size a dedicated
        // `SpacerProtocol` branch would build by hand — so checking `as?
        // SpacerProtocol` first only added a redundant runtime conformance cast to
        // EVERY measured child (Spacer is the sole conformer and is `Layoutable`).
        // `SpacerProtocol` is still used by the stacks for fill distribution.
        // The common path, and the one deep nesting recurses through. When the
        // parent is already measuring, the context is unchanged — skip the copy
        // that only flips `isMeasuring` (a no-op then), so a deep chain doesn't
        // re-copy the context at every level.
        if context.isMeasuring {
            if let size = V._measureSelf(view, proposal: proposal, context: context) {
                return size
            }
        } else {
            var measureContext = context
            measureContext.isMeasuring = true
            if let size = V._measureSelf(view, proposal: proposal, context: measureContext) {
                return size
            }
        }

        // For composite views (Body != Never, NOT Renderable), descend into the
        // body — extracted into a separate, non-inlined function so materialising
        // `body` (a stack local as large as `V.Body`) stays OUT of this frame. The
        // common `Layoutable` path above then recurses with a smaller frame, which
        // matters under deep nesting where every level adds one.
        //
        // Skip Renderable views: their rendering logic (including environment
        // injection) lives in renderToBuffer, not in body. They fall through
        // to the single-render fallback below.
        if V.Body.self != Never.self, !(view is Renderable) {
            if let comparison = context.plainMemoComparison(of: V.self) {
                return PlainMemo.measurePlainMemoized(view, comparison: comparison, proposal: proposal, context: context) {
                    measureCompositeBody($0, proposal: proposal, context: $1)
                }
            }
            return measureCompositeBody(view, proposal: proposal, context: context)
        }

        // Fallback: a `Renderable` view with no `Layoutable` conformance. Measure by
        // a SINGLE render, reported fixed.
        //
        // This used to render the view *twice* — once at the proposal, then again at
        // `naturalWidth + 8` to probe whether the view grows (and so is width-
        // flexible). That probe is now retired: every view whose measure depends on
        // width-flexibility (the stacks, frames, containers, controls, the
        // behavioural decorators, AnyView, …) conforms to `Layoutable` and is handled
        // above, where its `sizeThatFits` reports flexibility precisely. The probe was
        // also imprecise — it called any view that *reflows* wider (a wrapping `Text`)
        // "flexible", contradicting the `ViewSize` flexibility contract.
        //
        // What reaches here now is the fixed-size Renderable long tail: structural
        // wrappers that vertically stack (`TupleView`, `ViewArray`), and leaf cores
        // rendered within already-`Layoutable` parents or directly by the render loop
        // (the status bar, table rows, list content, the alert button row, …). For
        // these a single render is size-exact; they don't fill, so reporting fixed is
        // correct. A NEW Renderable view that genuinely fills its width must conform
        // to `Layoutable` to advertise that — the equivalence harness
        // (`MeasureRenderEquivalenceTests`) is the guard that catches one that doesn't.
        return measureFixedByRendering(view, proposal: proposal, context: context)
    }

    /// Measures a composite view (`Body != Never`, not `Renderable`) by descending
    /// into its body to find an inner `Layoutable`. This handles cases like
    /// `TextField<Text>` whose body is `_TextFieldCore<Text>` which IS `Layoutable`.
    ///
    /// Kept a **separate, non-inlined** function (called by ``measureChild``) so the
    /// `body` stack local — as large as `V.Body` — does not inflate every
    /// `measureChild` frame, only the frames that actually descend into a composite.
    /// Under deep nesting, where each level contributes a frame, keeping the common
    /// path's frame small is what buys the extra depth.
    ///
    /// Descends under the SAME child identity `renderToBuffer` uses (it appends the
    /// body type via `withChildIdentity`). Measuring under the parent identity
    /// instead made the measure pass hydrate a composite view's `@State` from a
    /// different slot than the render pass, so a state-dependent view could measure
    /// a different size than it rendered. Hydration still keys off `context` (the
    /// parent), exactly as render does; only the recursion descends with the child
    /// identity.
    ///
    /// The body is observed, at the view's own identity as a render observes it,
    /// when its type is known to read an `@Observable`
    /// (``RenderCache/readingTypes``). Unobserved, a result kept from this measure
    /// — a hugging `List`'s width, a `ViewThatFits`'s choice drawn into an
    /// `.equatable()` view's buffer, a size in the cross-frame table — went on
    /// being served after a write to something only the measure read, and was
    /// right only while some draw of the same reader happened to watch the same
    /// reads. A type not known to read is measured as it always was: the
    /// tracking's thread-local swap stays off the measure path of every body that
    /// never reads, which is almost all of them, and a type that reads only while
    /// measured and is never drawn is never learned.
    @inline(never)
    @MainActor
    private static func measureCompositeBody<V: View>(
        _ view: V, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize {
        let childContext = context.withChildIdentity(type: V.Body.self)
        // The properties prepared exactly as the render path prepares them:
        // `@Environment` resolved into its boxes, `@State` bound. Resolving used
        // to be a `StateRegistration.withHydration` task local instead, which was
        // both slower and *wrong* here: hydration publishes an environment for
        // the fallback to find but never fills the boxes, so a measure-time
        // `@Environment` read that happened to consult its box got the default. A
        // view branching on `\.terminalWidth` would measure the subtree it would
        // have rendered at 80 columns, whatever the terminal actually was.
        let plan = SlotPlan.propertyPlan(for: V.self)
        // What the body's walk hands the `@Environment`s inside a class property
        // lasts while the body's content is measured, and is put back after, as
        // the render path puts it back (`StateStorage.restoreEnvironments(to:)`).
        let restoreDepth = context.stateStorage?.environmentRestoreDepth ?? 0
        defer { context.stateStorage?.restoreEnvironments(to: restoreDepth) }
        // Kept from the last frame above a live timeline (`FrameBodyKeep`). Asked
        // only where something is kept here, and out of line, as the draw's is
        // (`RenderWalk.renderCompositeWhileTimelinesLive`): its `V.Body?` is generic metadata
        // asked of the runtime.
        if let cache = context.renderCache, cache.plainMemo.frameBodies.holds(context.identity, isMeasuring: true),
            let size = FrameBodyKeep.measureFrameKeptBody(view, proposal: proposal, context: context, childContext: childContext)
        {
            return size
        }
        // Evaluated once a walk and kept (`BodyKeep`), and so always observed, since
        // the draw that takes it evaluates nothing to be observed under.
        if let cache = context.renderCache,
            cache.bodyKeep.keeps(V.self, unservable: context.environment.hasUncomparableEnvironmentValue),
            cache.bodyKeep.mayKeep(view, plan: plan)
        {
            return measureWithBodyKeep(
                view, plan: plan, proposal: proposal, context: context, childContext: childContext, cache: cache)
        }
        // As the render path evaluates it, `update()` inside the scope where there
        // is one: see `RenderWalk.evaluateCompositeBody`.
        guard let cache = context.renderCache, cache.readingTypes.contains(V.self) else {
            let started = context.renderCache?.bodyKeep.startTiming()
            let body = plan.map { $0.preparedBody(of: view, context: context, isMeasuring: true) } ?? view.body
            context.renderCache?.bodyKeep.noteEvaluation(of: V.self, since: started)
            BodyChangeReport.noteBodyEvaluated(view, context: context)
            return measureChild(body, proposal: proposal, context: childContext)
        }
        let sentinel = cache.leases.isActive ? cache.leases.sentinel(at: context.identity) : nil
        let started = cache.bodyKeep.startTiming()
        let body = withObservationTracking(
            {
                sentinel?.touch()
                guard let plan else { return view.body }
                return plan.preparedBody(of: view, context: context, isMeasuring: true)
            },
            onChange: RenderObservation.observedChange(of: context, kind: .bodyMeasure, reader: V.self, sentinel: sentinel))
        cache.bodyKeep.noteEvaluation(of: V.self, since: started)
        BodyChangeReport.noteBodyEvaluated(view, context: context)
        return measureChild(body, proposal: proposal, context: childContext)
    }

    /// Evaluates or reuses a body kept for this pass (`BodyKeep`), and across
    /// frames (`FrameBodyKeep`) when a live timeline was drawn below. Out of line
    /// so unkept composites in `measureCompositeBody` never allocate stack slots
    /// for `(V.Body, V)`.
    @inline(never)
    @MainActor
    private static func measureWithBodyKeep<V: View>(
        _ view: V, plan: SlotPlan?, proposal: ProposedViewSize, context: RenderContext,
        childContext: RenderContext, cache: RenderCache
    ) -> ViewSize {
        if let taken = cache.bodyKeep.take(view, context: context, cache: cache) {
            if let plan {
                var prepared = taken.preparedView
                plan.prepareProperties(
                    of: &prepared, identity: context.identity, storage: context.stateStorage,
                    environment: context.environment, isMeasuring: true)
            }
            return measureChild(taken.body, proposal: proposal, context: childContext)
        }
        let mark = cache.leases.beginComputation()
        // A live timeline was drawn below this view last frame, and its body
        // was not kept across frames (`FrameBodyKeep`): what is evaluated
        // here is kept there, not for this pass alone. The draw would take
        // this pass's keep, and so never reach its own keep across frames,
        // and the body ran at every entry of the timeline (VIEWR-3).
        let framesWant = cache.plainMemo.frameBodies.wantsMeasured(context.identity)
        let unsafeBefore = framesWant ? context.environment.volatileReadTracker?.cacheUnsafeCount ?? 0 : 0
        let sentinel = cache.scopeSentinel(forReader: V.self, at: context.identity)
        let (body, preparedView) = withObservationTracking(
            {
                sentinel?.touch()
                guard let plan else { return (view.body, view) }
                return plan.preparedBodyWithView(of: view, context: context, isMeasuring: true)
            },
            onChange: RenderObservation.observedChange(of: context, kind: .bodyMeasure, reader: V.self, sentinel: sentinel))
        let lease = cache.leases.endComputation(mark)
        BodyChangeReport.noteBodyEvaluated(view, context: context)
        let keptAcrossFrames =
            framesWant
            && FrameBodyKeep.keepMeasuredFrameBody(
                body, of: view, preparedView: preparedView, lease: lease, unsafeBefore: unsafeBefore, context: context)
        if !keptAcrossFrames {
            cache.bodyKeep.keep(
                body, of: view, preparedView: preparedView, lease: lease, context: context, cache: cache)
        }
        return measureChild(body, proposal: proposal, context: childContext)
    }

    /// Measures a fixed-size view by rendering it ONCE in measuring mode and
    /// reporting the result as a fixed size.
    ///
    /// This is the measure used by a `Layoutable` view that never grows to fill — a
    /// `Button`, `Toggle`, `Stepper`, a `Menu`, and the like — whose width can't be
    /// derived structurally (it's assembled procedurally in `renderToBuffer`). It is
    /// also exactly what `measureChild`'s fallback now does for the Renderable long
    /// tail that isn't `Layoutable`: render once, report fixed. (Historically that
    /// fallback rendered *twice* — a second render at `naturalWidth + 8` to probe
    /// width-flexibility — but that probe was retired once the flexible views became
    /// `Layoutable`; see `measureChild`.)
    ///
    /// The single render goes through the same clamped `renderToBuffer(_:context:)`
    /// the real layout pass uses, and sets `isMeasuring` / `hasExplicitWidth` so the
    /// view reports its natural (minimum) size — identical to what render produces.
    /// A view that needs to advertise width/height *flexibility* must not use this
    /// alone (it always reports fixed): see how `_ToggleCore` combines it with a
    /// structural label probe.
    ///
    /// - Parameters:
    ///   - view: The fixed-size view.
    ///   - proposal: The proposed size from the parent.
    ///   - context: The rendering context.
    /// - Returns: The view's size, always reported as fixed.
    @MainActor
    package static func measureFixedByRendering<V: View>(_ view: V, proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let buffer = renderToBuffer(view, context: context.fixedMeasureContext(proposal: proposal))
        return ViewSize.fixed(buffer.width, buffer.height)
    }
}

extension RenderContext {
    /// The context ``MeasureWalk/measureFixedByRendering(_:proposal:context:)`` draws in:
    /// measuring, with no explicit width, and the proposal, where there is one, as
    /// the space.
    ///
    /// For a view that draws to measure and then asks a second question of what
    /// it drew, which has to be asked under the same context for the two answers
    /// to be about one drawing.
    @MainActor
    package func fixedMeasureContext(proposal: ProposedViewSize) -> RenderContext {
        var measureContext = self
        measureContext.isMeasuring = true
        // Clear hasExplicitWidth so the view reports its natural (minimum) size
        // rather than expanding to fill the full available width.
        measureContext.hasExplicitWidth = false
        if let width = proposal.width {
            measureContext.availableWidth = width
        }
        if let height = proposal.height {
            measureContext.availableHeight = height
        }
        return measureContext
    }
}

extension RenderWalk {
    /// Renders a child view with a specific size allocation.
    ///
    /// - Parameters:
    ///   - view: The child view.
    ///   - width: The allocated width.
    ///   - height: The allocated height.
    ///   - context: The rendering context.
    /// - Returns: The rendered buffer.
    @MainActor
    package static func renderChild<V: View>(_ view: V, width: Int, height: Int, context: RenderContext) -> FrameBuffer {
        var renderContext = context
        renderContext.availableWidth = width
        renderContext.availableHeight = height
        // Safety net: a child must never exceed the space allocated to it,
        // otherwise it would overwrite a sibling or overflow the stack.
        return renderToBuffer(view, context: renderContext).clamped(toWidth: width, height: height)
    }
}

// MARK: - Child Info Resolution

extension ChildInfo {
    /// Resolves child infos from a view's content.
    ///
    /// If the content conforms to `ChildInfoProvider` (e.g. TupleViews),
    /// it returns individual child infos. Otherwise it returns the content
    /// as a single-element array.
    ///
    /// - Parameters:
    ///   - content: The content view.
    ///   - context: The rendering context.
    /// - Returns: An array of `ChildInfo`.
    @MainActor
    package static func infos<V: View>(from content: V, context: RenderContext) -> [ChildInfo] {
        if let provider = content as? ChildInfoProvider {
            return provider.childInfos(context: context)
        }
        return [make(for: content, context: context)]
    }
}

// MARK: - Two-Pass Layout Resolution

/// Resolves child views from a view's content for two-pass layout.
///
/// If the content conforms to `ChildViewProvider` (e.g. TupleViews),
/// it returns individual child views. Otherwise it wraps the content
/// in a single-element array.
///
/// - Parameters:
///   - content: The content view.
///   - context: The rendering context.
/// - Returns: An array of `ChildView`.
@MainActor
package func resolveChildViews<V: View>(from content: V, context: RenderContext) -> [ChildView] {
    guard let provider = content as? ChildViewProvider, !provider.staysWhole(in: context) else {
        // A view of the app's own whose body is several views is those views,
        // at the identity it would have drawn at — the container's own, as a
        // container's whole content (`compositeMembers(context:)`).
        if V._handsOverChildren, let members = content.compositeMembers(context: context) {
            return members
        }
        return [ChildView(content)]
    }
    return resolveChildViews(from: content, as: provider, context: context)
}

extension RenderContext {
    // SwiftUI's fresh start: lane MODALS's probe.
    /// Records which arm of the `if`/`else` at `identity` a container
    /// taking it apart is drawing — `label`, its `ChildViewProvider/identityBranchLabel`
    /// — and, where that flipped since it was last drawn, drops the arm it left,
    /// the arm's own identity included: what `ConditionalView.renderToBuffer`
    /// does, which a stack or a list taking the conditional apart never calls.
    ///
    /// The prune at the pass's end took the arm left wherever nothing retains it;
    /// under a container that keeps its subtree's — a lazy stack, a `List`, a
    /// `Table` — its views came back with their `@State`, where SwiftUI's start
    /// afresh. Not on a measure, and not inside
    /// `keepsStateWhileHidden()`, as for a conditional drawn whole. One access to
    /// the conditional's record a render, as that path pays.
    @MainActor
    package func noteConditionalArm(_ label: String) {
        guard let storage = stateStorage else { return }
        // An arm left earlier in this walk loses its state before it draws again,
        // as for a conditional drawn whole.
        if storage.hasLeftBranches { storage.settleLeftBranch(beforeDrawing: identity.branch(label)) }
        guard !isMeasuring else { return }
        // The labels `identityBranchLabel` and `ConditionalView.renderToBuffer` use.
        let isTrueBranch = label == "true"
        guard storage.recordConditionalBranch(identity, isTrueBranch: isTrueBranch) else { return }
        let left = identity.branch(isTrueBranch ? "false" : "true")
        if environment.keepsHiddenState { storage.noteHiddenBranch(left) } else { storage.dropLeftBranch(left) }
    }
}

/// ``resolveChildViews(from:context:)`` for content the caller has already
/// cast: `provider` is `content`, as a `ChildViewProvider`.
///
/// For a caller that needed the cast for a decision of its own first, so the
/// conformance is looked up once rather than twice — an optional deciding
/// whether its present view flattens at all is one, on every walk.
///
/// - Parameters:
///   - content: The content view.
///   - provider: `content`, as a provider.
///   - context: The rendering context.
/// - Returns: An array of `ChildView`.
@MainActor
package func resolveChildViews<V: View>(
    from content: V, as provider: ChildViewProvider, context: RenderContext
) -> [ChildView] {
    // An `if`/`else` handed over WHOLE: a container's only content, which
    // `buildBlock` passes through bare, so no tuple splice ran to apply the
    // branch step (`ChildViewProvider/identityBranchLabel`). Without it both
    // branches resolved against the container's context — and a branch that
    // is one plain view came back transparent, rendering at the container's
    // own identity whichever branch it was: `VStack { if a { Row("1") } else
    // { Row("2") } }` handed the second row the first one's `@State`.
    //
    // Written INTO each child, not merely used to build them: a `ChildView`
    // does not remember the context it was built in, it derives its identity
    // from the context the container later measures and renders it in, which
    // is the container's. Keyed `ForEach` rows take the step as well, unlike
    // in the tuple splice, which leaves keyed rows unstepped for speed — here
    // there is no sibling slot to namespace them by, and without the step two
    // branches looping over the same ids alias exactly as plain views do. They
    // are marked as holding it, too (`ChildView.resolvingIdentity(inBranch:)`):
    // when this conditional is a `Group`'s or an `if`'s whole content, a tuple
    // splice further out must keep the step rather than flatten it away.
    // Ahead of the memo and never through it: its key knows nothing of
    // branches, and no conditional opts into memoising.
    if let branch = provider.identityBranchLabel {
        context.noteConditionalArm(branch)
        let branchContext = context.withBranchIdentity(branch)
        let branchIdentity = branchContext.identity
        return provider.childViews(context: branchContext).map {
            $0.resolvingIdentity(inBranch: branchIdentity)
        }
    }
    // Once per PASS, not once per walk. A stack resolves its children in
    // `sizeThatFits` and again in `renderToBuffer`, and a stack inside a
    // `ScrollView` is measured for the enclosing stack's natural-size ask,
    // for each scrollbar probe, and for the render's own layout — five
    // resolutions of the same content value in one frame, each building a
    // `_MemoizedRow` per element: 26% of a `fanout` frame. Keyed the way the
    // measure memo is (identity, type, the content's value hash), and scratch
    // for the pass like it, so a content value that changed is resolved
    // afresh and nothing outlives the walk that could have made it stale.
    // A content value that cannot be hashed (see `MeasureWalk.measureKey`) is resolved as
    // content not worth memoising is: afresh, and kept nowhere.
    guard provider.childViewsAreWorthMemoising, let cache = context.renderCache else {
        return provider.childViews(context: context)
    }
    guard let valueHash = cache.valueHashPlans.viewValueHash(content) else {
        cache.noteChildViewsMemoBypass()
        return provider.childViews(context: context)
    }
    // A walk that keeps sections whole resolves the same content differently
    // (`RenderContext.sectionWholeness`): a `List` and the stack drawing one
    // of its rows can resolve one content value at one identity in a pass.
    let identityHash = RenderCache.ChildViewsKey.saltedIdentityHash(
        for: context.identity, sectionWholeness: context.sectionWholeness)
    let key = RenderCache.ChildViewsKey(
        identityHash: identityHash, viewType: ObjectIdentifier(V.self), valueHash: valueHash)
    if let remembered = cache.lookupChildViews(key: key) { return remembered }
    // Identities resolved once here, for the same reason the array is: every
    // later use of this entry is under `context.identity` (it is in the key).
    let children = provider.childViews(context: context).map {
        $0.resolvingIdentity(under: context.identity)
    }
    cache.storeChildViews(key: key, children: children, resolvedFrom: content)
    return children
}
