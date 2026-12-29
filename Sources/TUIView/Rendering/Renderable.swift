//  🖥️ TUI — A Terminal UI framework for Swift
//  Renderable.swift
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import TUICore

// MARK: - Renderable Protocol

// The February 2026 migration: commits d9010bab, e2474a54 and friends.
/// A protocol for views that produce terminal output directly.
///
/// TUI uses a **dual rendering system** inspired by SwiftUI:
///
/// - **`View.body`** — Compositional path: views declare *what* they
///   are made of by composing other `View` types.
/// - **`Renderable.renderToBuffer`** — Primitive path: views define
///   *how* they look by producing a ``FrameBuffer`` directly.
///
/// When the free function `renderToBuffer(_:context:)` encounters a
/// view, it checks `Renderable` conformance **first**. If the view
/// conforms, `renderToBuffer(context:)` is called and `body` is never
/// consulted. Only if the view is *not* `Renderable` does the function
/// recurse into `body`.
///
/// ## Who conforms to Renderable?
///
/// - **Leaf views**: `Text`, `EmptyView`, `Spacer`, `Divider`
/// - **ViewBuilder glue**: `TupleView`, `ConditionalView`, `ViewArray`
/// - **Modifier infrastructure**: `ModifiedView`, `DimmedModifier`, etc.
/// - **Private `_*Core` views**: `_VStackCore`, `_HStackCore`, `_ZStackCore`,
///   `_ButtonCore`, `_StatusBarCore`, `_PanelCore`, `_ContainerViewCore`,
///   `_AlertPanelCore`, `_DialogCore`, `_CardCore`, and friends — the procedural
///   rendering behind the public controls
///
/// The public controls are deliberately **not** on that list: `VStack`,
/// `HStack`, `ZStack`, `Button`, `ButtonRow`, `Menu`, `StatusBar`, `Panel`,
/// `ContainerView`, `AlertPanel`, `Dialog` and `Card` each draw through a
/// private core. Every one of them is a `View`
/// with a real `body: some View`, which is what makes modifiers and
/// environment values flow through the whole hierarchy the way SwiftUI's do.
///
/// The types listed above do declare `body: Never` (which `fatalError`s)
/// because their rendering is fully handled by `Renderable`.
///
/// ## Composite views (body only)
///
/// Views that do **not** conform to `Renderable` use `body` to compose
/// other views. Example: `Box` returns `content.bordered(...)` from its
/// `body`, which builds a `ContainerView` — itself a composite now, whose
/// `body` wraps the `Renderable` `_ContainerViewCore`.
///
/// ## Adding a new view type
///
/// - If your view composes other views → implement `body`, skip `Renderable`.
/// - If your view produces terminal output directly → conform to `Renderable`
///   and set `body: Never`.
/// - **Warning**: A view with `body: Never` that does *not* conform to
///   `Renderable` will silently render as empty. There is no runtime error.
@MainActor
public protocol Renderable {
    /// Renders this view into a ``FrameBuffer``.
    ///
    /// TUI calls this to draw a view that conforms to `Renderable`. The
    /// `body` property is never consulted in this case.
    ///
    /// - Parameter context: The rendering context with layout constraints,
    ///   environment values, and the `TUIContext`.
    /// - Returns: A buffer containing the rendered terminal output.
    func renderToBuffer(context: RenderContext) -> FrameBuffer
}

// MARK: - Layoutable Protocol

/// A protocol for views that support two-pass layout.
///
/// Views conforming to `Layoutable` can participate in the two-pass layout system:
/// 1. **Measure pass**: `sizeThatFits` is called to determine how much space the view needs
/// 2. **Layout pass**: `renderToBuffer` is called with the final allocated size
///
/// This enables proper layout distribution in containers like HStack and VStack,
/// where flexible views (Spacer, TextField) share remaining space after fixed
/// views (Text, Button) have claimed their natural size.
///
/// ## Conformance
///
/// Views that conform to `Layoutable` must also conform to `Renderable`.
/// The `sizeThatFits` method should return consistent results with what
/// `renderToBuffer` actually produces.
///
/// ## Default Implementation
///
/// Views that don't implement `sizeThatFits` get a default implementation
/// that renders the view and measures the resulting buffer. This is less
/// efficient but ensures backward compatibility.
@MainActor
public protocol Layoutable: Renderable {
    /// Returns the size this view needs given a proposed size.
    ///
    /// Called during the measure pass of two-pass layout. The view should
    /// return its ideal size, optionally constrained by the proposal.
    ///
    /// - Parameters:
    ///   - proposal: The size proposed by the parent (nil dimensions mean "use ideal").
    ///   - context: The rendering context.
    /// - Returns: The size this view needs and whether it's flexible.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize
}

// MARK: - Default Layoutable Implementation

extension Layoutable {
    /// Default implementation that renders the view to measure its size.
    ///
    /// This fallback ensures backward compatibility but is less efficient
    /// than a proper `sizeThatFits` implementation that calculates size
    /// without rendering.
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // Create a context with proposed dimensions if available
        var measureContext = context
        if let width = proposal.width {
            measureContext.availableWidth = width
        }
        if let height = proposal.height {
            measureContext.availableHeight = height
        }

        // Render to measure
        let buffer = renderToBuffer(context: measureContext)
        return ViewSize.fixed(buffer.width, buffer.height)
    }
}

// MARK: - Rendering Dispatch

// Not public. Could be public if drawn views are to host other views; it would need a rule for child identities
// that an app cannot get wrong.
/// Renders any `View` into a ``FrameBuffer`` using the dual rendering system.
///
/// This is the **single entry point** for all view rendering in TUI.
/// Every recursive call in the view tree passes through this function.
///
/// ## Decision order
///
/// 1. **Renderable** — If the view conforms to ``Renderable``, call
///    `renderToBuffer(context:)` directly. The `body` property is
///    never accessed.
/// 2. **Body recursion** — If the view does *not* conform to `Renderable`
///    and its `Body` type is not `Never`, recurse into `view.body`.
/// 3. **Empty fallback** — If neither applies (`Body` is `Never` and no
///    `Renderable` conformance), return an empty ``FrameBuffer``.
///    This is a silent no-op — no error, no warning.
///
/// ## Example flow
///
/// ```
/// renderToBuffer(Box { Text("Hi") })
///   → Box is NOT Renderable, Body != Never
///   → recurse into Box.body → ContainerView
///     → ContainerView IS Renderable
///     → calls ContainerView.renderToBuffer(context:)
///       → internally calls renderToBuffer(Text("Hi"), context:)
///         → Text IS Renderable → produces FrameBuffer
/// ```
///
/// - Parameters:
///   - view: The view to render.
///   - context: The rendering context with layout constraints.
/// - Returns: A ``FrameBuffer`` containing the rendered terminal output.
@MainActor
@usableFromInline
package func renderToBuffer<V: View>(_ view: V, context: RenderContext) -> FrameBuffer {
    // `RenderContext` carries two services in stored mirrors, and only
    // `withEnvironment(_:)` re-derives them. Checked here because this is the
    // one function every rendered view passes through, and `assert` compiles
    // out of a release build — so the check exists exactly where it is free.
    assert(
        context.servicesAreMirrored,
        "RenderContext.environment was replaced without re-mirroring its services — assign through withEnvironment(_:)")
    // An `Animatable` view renders at where its picture has GOT to, not at what
    // the tree says — so substitute before anything reads it, INCLUDING the
    // `Renderable` branch below (a modifier that animates is a `Renderable`).
    //
    // Split rather than folded into one rebinding of `view`, because rebinding
    // copies the struct: doing it unconditionally cost a measured ~1% of a
    // frame on `table`, `deep` and `kitchensink`, paid by every app whether or
    // not it animates anything. The static witness makes the branch a constant
    // the specialiser can fold, and the common path never binds a new value.
    if V._isAnimatable { return RenderWalk.renderAnimating(view, context: context) }
    return RenderWalk.renderResolved(view, context: context)
}

/// How ``renderToBuffer(_:context:)`` draws a view: what it is drawn at, and the
/// evaluating of a composite's `body`.
package enum RenderWalk {
    /// ``renderToBuffer(_:context:)`` for an `Animatable` view: at where its
    /// picture has got to, if it is on its way somewhere.
    ///
    /// Out of line, and that is the point. The substitute is a `V?`, and in the
    /// unspecialised generic — which is how most views are rendered — an
    /// `Optional<V>` is a runtime metadata lookup that the compiler hoisted to the
    /// caller's entry, ahead of the `_isAnimatable` test: every view rendered paid
    /// it, animatable or not.
    @MainActor
    @inline(never)
    fileprivate static func renderAnimating<V: View>(_ view: V, context: RenderContext) -> FrameBuffer {
        if let animated = resolvingAnimation(view, context: context, isMeasuring: context.isMeasuring) {
            return renderResolved(animated, context: context)
        }
        return renderResolved(view, context: context)
    }

    /// ``renderToBuffer(_:context:)`` once the animation substitution is settled.
    @MainActor
    fileprivate static func renderResolved<V: View>(_ view: V, context: RenderContext) -> FrameBuffer {
        #if DEBUG
        context.renderCache?.witnessWalk(V.self, context: context, isMeasuring: context.isMeasuring)
        #endif
        // Priority 1: Direct rendering via Renderable protocol.
        //
        // The result is clamped to the available space — the universal layout
        // safety net. A view that mis-sizes itself can never overwrite a sibling
        // or overflow the terminal; at worst its own content is truncated.
        // Correctly-sized views hit `clamped`'s fast path, which is a no-op.
        // The composite `body` path below is covered transitively: it recurses
        // through this same function, whose base case is a `Renderable`.
        if let buffer = V._renderSelf(view, context: context) {
            return buffer.clamped(
                toWidth: context.availableWidth, height: context.availableHeight)
        }

        // Priority 2: Composite view — bind this view's @State to its own identity,
        // resolve its @Environment, then recurse into body, which renders one
        // identity step further in (the body's type).
        if V.Body.self != Never.self {
            // Deep-nesting guard, on the draw's way down (the measure's is in
            // `measureChild`). Here and in `AnyView`, because a view nested in itself
            // to any depth passes through one or the other at every level: types are
            // finite, so a chain with no end goes through a `body` or an erasure. A
            // guard on the children of containers alone let a chain with no container
            // in it — a view whose body is itself with a modifier, a `Group`, an
            // `if` — run off the end of the stack. See `DepthLimit`.
            if !StackGuard.hasHeadroom() { return DepthLimit.drawn(V.self, context: context) }
            if let comparison = context.plainMemoComparison(of: V.self) {
                return PlainMemo.renderPlainMemoized(view, comparison: comparison, context: context) {
                    renderComposite($0, context: $1)
                }
            }
            return renderComposite(view, context: context)
        }

        // Priority 3: No rendering path — return empty buffer silently.
        // This happens for types with body: Never that forgot Renderable conformance.
        return FrameBuffer()
    }

    /// The composite branch of ``renderResolved(_:context:)``: the body evaluated and
    /// drawn, one identity step further in.
    @inline(__always)
    @MainActor
    private static func renderComposite<V: View>(_ view: V, context: RenderContext) -> FrameBuffer {
        // Above a live timeline the body is kept from the last frame, and the
        // walk goes on from what it built (`FrameBodyKeep`): a function of its
        // own, NOT a branch here. As a branch its locals (a `FrameBodyPlan<V>?`,
        // a `V.Body` from four paths) asked the runtime for their generic
        // metadata on every unspecialised composite's draw, timeline or none:
        // 1-4% of a frame with no timeline in it (the commit that moved it out
        // has the profile and the A/B).
        if context.renderCache?.plainMemo.frameBodies.timelinesLive == true {
            return renderCompositeWhileTimelinesLive(view, context: context)
        }
        let childContext = context.withChildIdentity(type: V.Body.self)
        // What the body's walk hands the `@Environment`s inside a class
        // property it holds, as other than the object's first holder, lasts
        // while the body's content is drawn, and is put back after: a load
        // and a compare when it handed none (`StateStorage.restoreEnvironments(to:)`).
        let restoreDepth = context.stateStorage?.environmentRestoreDepth ?? 0
        let body = keptBody(of: view, context: context) ?? evaluateCompositeBody(of: view, context: context)
        let buffer = TUIView.renderToBuffer(body, context: childContext)
        context.stateStorage?.restoreEnvironments(to: restoreDepth)
        // What the body drew is all this view draws: a transition on the root of a
        // `body` leaves its picture a step below the address a `nil` claims.
        context.noteDepartureDrawnWhole(of: V.Body.self, at: childContext.identity, by: V.self)
        return buffer
    }

    /// ``renderComposite(_:context:)`` while some timeline asked for a wake this
    /// pass or the last (`FrameBodyKeep.timelinesLive`): the body is taken from
    /// the last frame where one was kept, and kept where a live timeline was drawn
    /// below. Out of line, so a frame with no live timeline pays for none of it.
    @inline(never)
    @MainActor
    private static func renderCompositeWhileTimelinesLive<V: View>(_ view: V, context: RenderContext) -> FrameBuffer {
        let childContext = context.withChildIdentity(type: V.Body.self)
        let restoreDepth = context.stateStorage?.environmentRestoreDepth ?? 0
        let wakesBefore = FrameBodyKeep.timelineWakesSoFar(context)
        var keptAcrossFrames = false
        let body: V.Body
        if let kept = FrameBodyKeep.frameKeptBody(of: view, context: context) {
            body = kept
            keptAcrossFrames = true
        } else if let kept = keptBody(of: view, context: context) {
            body = kept
        } else if let plan = FrameBodyKeep.beginFrameBody(of: view, context: context) {
            (body, keptAcrossFrames) = evaluateAndKeepFrameBody(of: view, plan: plan, context: context)
        } else {
            body = evaluateCompositeBody(of: view, context: context)
        }
        let buffer = TUIView.renderToBuffer(body, context: childContext)
        context.stateStorage?.restoreEnvironments(to: restoreDepth)
        if wakesBefore != nil {
            FrameBodyKeep.noteFrameBody(of: V.self, at: context, timelineWakesBefore: wakesBefore, kept: keptAcrossFrames)
        }
        context.noteDepartureDrawnWhole(of: V.Body.self, at: childContext.identity, by: V.self)
        return buffer
    }

    /// Evaluates a composite's body and keeps it in ``FrameBodyKeep`` along with
    /// the prepared view whose `@Environment` boxes the body's closures captured.
    /// Out of line so unkept composites pay no extra stack slots for `V`.
    @inline(never)
    @MainActor
    private static func evaluateAndKeepFrameBody<V: View>(
        of view: V, plan: FrameBodyPlan<V>, context: RenderContext
    ) -> (body: V.Body, kept: Bool) {
        let propPlan = SlotPlan.propertyPlan(for: V.self)
        let sentinel = context.renderCache?.scopeSentinel(forReader: V.self, at: context.identity)
        let (body, preparedView) = withObservationTracking(
            {
                sentinel?.touch()
                guard let propPlan else { return (view.body, view) }
                return propPlan.preparedBodyWithView(of: view, context: context, isMeasuring: context.isMeasuring)
            },
            onChange: RenderObservation.observedChange(
                of: context, kind: context.isMeasuring ? .bodyMeasure : .bodyRender, reader: V.self,
                sentinel: sentinel))
        context.stateStorage?.markActive(context.identity)
        BodyChangeReport.noteBodyEvaluated(view, context: context)
        let kept = FrameBodyKeep.keepFrameBody(body, preparedView: preparedView, plan: plan, context: context)
        return (body, kept)
    }

    /// What a measure of `view` evaluated this walk, prepared as an evaluation would
    /// have left it (`BodyKeep`), or `nil`.
    @inline(__always)
    @MainActor
    private static func keptBody<V: View>(of view: V, context: RenderContext) -> V.Body? {
        guard let cache = context.renderCache, !context.isMeasuring, cache.bodyKeep.hasKept else { return nil }
        let plan = SlotPlan.propertyPlan(for: V.self)
        guard cache.bodyKeep.mayKeep(view, plan: plan),
            let taken = cache.bodyKeep.take(view, context: context, cache: cache)
        else { return nil }
        if let plan {
            var prepared = taken.preparedView
            plan.prepareProperties(
                of: &prepared, identity: context.identity, storage: context.stateStorage,
                environment: context.environment, isMeasuring: false)
            var incoming = view
            plan.prepareProperties(
                of: &incoming, identity: context.identity, storage: context.stateStorage,
                environment: context.environment, isMeasuring: false, updates: .none)
        }
        context.stateStorage?.markActive(context.identity)
        return taken.body
    }
}

// MARK: - Evaluating a composite's body

extension RenderWalk {
    /// A composite view's `body`, evaluated exactly as the render walk evaluates it
    /// before descending into it: `@Environment` resolved, `@State` bound to the
    /// view's OWN identity, the evaluation observed, and the identity marked active.
    ///
    /// `context` is the context the view itself renders in. The body it returns is
    /// drawn one identity step further in — `context.withChildIdentity(type:
    /// V.Body.self)` — and that step is the caller's to take, as the render walk
    /// takes it.
    ///
    /// A function of its own so that anything needing a composite's body without
    /// drawing it evaluates that body exactly as a render would — a `List` or a
    /// `Section` asking a view of the app's own which rows its body holds
    /// (`ListRowsBody.body(of:context:)`, in `TUI`) is the other caller. A body
    /// evaluated any other way would bind the view's `@State` somewhere else, or
    /// read an `@Environment` it was never handed, or be one no change to an
    /// `@Observable` it read could ever invalidate.
    ///
    /// - `@Environment` is resolved against the environment the view renders in,
    ///   into its (reference) box. The box is shared with any closure `body`
    ///   creates that captures the view, so an `@Environment` read inside an event
    ///   handler or an action is correct, not just one during `body`.
    /// - `@State` binds here, not at construction: keyed by THIS view's render
    ///   identity, so views a conditional swaps between don't alias each other's
    ///   state. Mirrored in `measureChild`.
    /// - The evaluation is observed, so an `@Observable` property `body` read
    ///   re-renders the view when it changes. No environment hydration: the
    ///   `@Environment` step has already filled every `@Environment` (and
    ///   `@FocusState`) box on this view, so publishing the environment as well
    ///   was pure overhead on the single most-executed operation in the framework.
    ///
    ///   The change invalidates THIS view's identity — its subtree and the
    ///   ancestors whose buffers contain it — through the sink a `@State` write
    ///   uses, not the whole cache. It used to clear everything: a model that
    ///   changes every frame (a clock, a progress counter, a download's byte
    ///   count) then made every frame a cold render of the entire tree, and the
    ///   memo machinery never served a single buffer while it did. Measured on
    ///   `Stress` under autopilot, every scenario cost its `--bench --cold` price,
    ///   not its warm one — `fanout` 113 ms a frame for 12.8 ms of work. The
    ///   tracking is per body, so the identity whose body read the value is exactly
    ///   the one to drop; an ancestor that did not read it keeps a buffer that
    ///   never held it. The whole-cache clear remains only where there is no cache
    ///   to scope to (a headless render with no `RenderCache` in the environment).
    /// - The scope also reads the sentinel of the lease it is armed under, once
    ///   the type is known to read (``RenderCache/scopeSentinel(forReader:at:)``):
    ///   the lease of the innermost computation whose result may be kept, or the
    ///   frame's. When the last kept result that embeds this evaluation lets go
    ///   of that lease, the sentinel is written and the scope is cancelled —
    ///   without it, a registration lives until a property it read is written,
    ///   so a body drawn every frame that reads a property nobody writes left one
    ///   behind every frame. See ``ObservationLeases``.
    /// - The `onChange` holds the cache's ``RenderCache/Link``, not the cache. A
    ///   registration lives until it is written, cancelled or every object it
    ///   read from is deinitialized, and a strong capture kept the cache — every
    ///   buffer and size in it — alive with it, after the app that owned the cache
    ///   had gone. A weak one cost the cache instead, on every retain for the rest
    ///   of its life (see ``RenderCache/Link``). See
    ///   ``RenderObservation/reportObservedChange(at:to:fallback:)``.
    ///
    /// `@inline(__always)` so the render walk's own copy compiles to what it was
    /// before this was a function: it runs once per composite per frame, and it
    /// must not become a call there.
    @inline(__always)
    @MainActor
    package static func evaluateCompositeBody<V: View>(of view: V, context: RenderContext) -> V.Body {
        let plan = SlotPlan.propertyPlan(for: V.self)
        // Read inside the scope, so the lease the scope is armed under can
        // cancel it: `nil` — nothing extra read, and a scope that reads nothing
        // arms nothing — until the type is known to read and leases are on.
        let sentinel = context.renderCache?.scopeSentinel(forReader: V.self, at: context.identity)
        let body = withObservationTracking(
            {
                sentinel?.touch()
                // A view holding a property is evaluated on a copy the property
                // walk prepared; any other — nearly all of them — as it is, and
                // pays for no copy (`SlotPlan.preparedBody(of:context:isMeasuring:)`). Inside the
                // scope: what an app property's `update()` reads is observed as
                // what `body` reads is, as SwiftUI observes it.
                guard let plan else { return view.body }
                return plan.preparedBody(of: view, context: context, isMeasuring: context.isMeasuring)
            },
            onChange: RenderObservation.observedChange(
                of: context, kind: context.isMeasuring ? .bodyMeasure : .bodyRender, reader: V.self,
                sentinel: sentinel))
        // Optional on purpose, here and in the kept-body paths above: a context
        // with no storage (a bare `RenderContext(availableWidth:availableHeight:)`)
        // draws a composite with each `@State` at its initial value and keeps
        // nothing, which `BareRenderContextViewTests` holds. A control that must
        // keep something asks for `requiredStateStorage` instead, and stops.
        context.stateStorage?.markActive(context.identity)
        BodyChangeReport.noteBodyEvaluated(view, context: context)
        return body
    }
}

extension RenderObservation {
    /// Evaluates a deferred view-building closure — a `GeometryReader`'s, a
    /// `TimelineView`'s, or a modal presentation's — under observation tracking at
    /// `context`'s identity, as ``RenderWalk/evaluateCompositeBody(of:context:)`` and
    /// `MeasureWalk.measureCompositeBody` observe a composite view's `body`.
    ///
    /// The closure is the view's body, deferred until the core has resolved what
    /// it hands the closure (a `GeometryProxy`, a `TimelineView.Context`, or
    /// whether a sheet is presented). Only the closure itself runs inside the
    /// scope, not the render of what it returns, so nested bodies keep their own
    /// scopes.
    @inline(__always)
    @MainActor
    package static func observingBodyClosure<T>(
        of reader: Any.Type, context: RenderContext, observesWhenMeasuring: Bool = false, _ build: () -> T
    ) -> T {
        if !observesWhenMeasuring, context.isMeasuring, context.renderCache?.readingTypes.contains(reader) != true {
            return build()
        }
        let sentinel = context.renderCache?.scopeSentinel(forReader: reader, at: context.identity)
        return withObservationTracking(
            {
                sentinel?.touch()
                return build()
            },
            onChange: observedChange(
                of: context, kind: context.isMeasuring ? .bodyMeasure : .bodyRender, reader: reader,
                sentinel: sentinel))
    }

    /// The `onChange` a scope of `kind` arms at `context`'s identity, counted in
    /// the cache's ``ObservationCensus`` when one is installed.
    ///
    /// Called as the `onChange:` argument of `withObservationTracking`, an
    /// autoclosure, which the tracking evaluates only when the scope read
    /// something — exactly when it arms a registration. So the count is exact,
    /// and a scope that reads nothing observable pays for none of this: not the
    /// census lookup, not the closure. `kind` is written at the call site for the
    /// same reason: evaluated only on arming. A body a measure evaluates (a `List`
    /// asking a view of the app's which rows its body holds) is counted as
    /// measured, whichever site evaluated it.
    ///
    /// Arming is also how the cache learns that `reader`'s bodies read: the first
    /// scope a type arms makes it known (``RenderCache/readingTypes``), and from
    /// then on a body of that type evaluated to measure is observed too
    /// (`MeasureWalk.measureCompositeBody`). A result kept from a measure made before that —
    /// a hugging `List`'s width, a size in the cross-frame table — was measured
    /// untracked, so learning a type clears the cache once, at the next pass.
    ///
    /// The closure holds the cache's link — see
    /// ``reportObservedChange(at:to:fallback:)`` — and, when a census is
    /// installed, its ``ObservationCensus/Registration`` strongly: the closure is
    /// freed exactly when the registration is, so the token counts it as fired
    /// when the closure runs and as dropped when every object the scope read from
    /// is deinitialized and the closure goes without running. It keeps the census
    /// (a few counters) alive too, so a registration that fires or goes after its
    /// cache has gone still counts. With no census it is `nil`: one pointer, as
    /// the census reference it replaces was.
    ///
    /// `sentinel` is what the scope read besides the body's own reads, when its
    /// lease can cancel it (``RenderCache/scopeSentinel(forReader:at:)``). A
    /// closure that finds it retired was cancelled, not changed: it counts itself
    /// cancelled and reports nothing. The check is the whole of what a
    /// retirement runs, on whichever thread lets the lease go; and it makes the
    /// closure idempotent, since a retirement racing a write on another thread
    /// can run it twice. A scope armed with no sentinel while scopes can be
    /// cancelled is counted unleased: its reader was not known to read, and this
    /// arm is what teaches the cache that it does. No lease cancels it, but it
    /// checks the expiry of such scopes instead
    /// (``ObservationLeases/cancellation(armedWith:)``): it collected the
    /// sentinels of the scopes nested in it, and a retirement that fires it once
    /// what it watched is gone is no change.
    @inline(__always)
    package static func observedChange(
        of context: RenderContext, kind: ObservationCensus.Kind, reader: Any.Type, sentinel: ScopeSentinel?
    ) -> @Sendable () -> Void {
        let cache = context.renderCache
        if sentinel == nil { cache?.noteReads(reader) }
        let cancellation = cache?.leases.cancellation(armedWith: sentinel)
        let registration = cache?.observationCensus?.arm(
            kind, unleased: sentinel == nil && cache?.leases.retirement != .never)
        // A body's read is a parent's: its body runs again, and with it the
        // values of the views it makes (Option C, §2.1). A kept result's scope
        // collects reads made anywhere beneath it, a control's core's included,
        // so its change stays hard: unless composites are memoized (`PlainMemo`),
        // when there is one at every composite, and what a scope did not read
        // itself has a scope of its own. Then it drops what it kept and what holds
        // that, and nothing below (`keptOnly`): a hard report fired at a page took
        // every row below it, and a soft one every result below that recorded
        // nothing to be re-checked by — a hugging `List`'s width, walked over every
        // row again for a clock a leaf beside it read (`ListHugKeptScopeTests`).
        let softly = kind == .bodyRender || kind == .bodyMeasure
        let keptOnly = !softly && cache?.plainMemo.isOn == true && (kind == .keptRender || kind == .keptMeasure)
        return { [link = context.observationLink, identity = context.identity] in
            if let cancellation, cancellation.isRetired {
                registration?.cancel()
                return
            }
            registration?.fire()
            reportObservedChange(at: identity, to: link, softly: softly, keptOnly: keptOnly)
        }
    }

    /// Runs `compute` — a render or a measure whose result the cache keeps — under
    /// observation tracking at `context`'s identity, so a write to anything read
    /// beneath it drops what was kept.
    ///
    /// A body's own reads are observed where it is evaluated
    /// (``RenderWalk/evaluateCompositeBody(of:context:)``), and those reach a memo above it,
    /// since an invalidation takes the reader's ancestors. What no body reads is
    /// not: a control reads its `Binding` while it DRAWS, in its core, after the
    /// body that made the binding has returned; a `Table` calls its cells' closures
    /// while it scans a column. Unobserved, a toggle bound to an `@Observable`
    /// under an `.equatable()` view kept the buffer it was drawn with after the
    /// property changed — the view compares equal, since it holds the same model,
    /// and nothing else asked. An enclosing tracking scope collects every read
    /// made inside it, nested scopes' included, so one here observes all of them.
    ///
    /// Call it inside the computation's lease (after
    /// ``ObservationLeases/beginComputation()``), so the scope is cancelled when
    /// the kept result lets go: its sentinel is that computation's. A scope that
    /// reads nothing arms nothing and costs no registration.
    @inline(__always)
    @MainActor
    package static func observingKeptResult<T>(
        of reader: Any.Type, kind: ObservationCensus.Kind, context: RenderContext, _ compute: () -> T
    ) -> T {
        let sentinel = context.renderCache?.scopeSentinel(forReader: reader, at: context.identity)
        return withObservationTracking(
            {
                sentinel?.touch()
                return compute()
            },
            onChange: observedChange(of: context, kind: kind, reader: reader, sentinel: sentinel))
    }

    /// Builds a memoised row — `build`, its `ForEach` closure or builder — under
    /// a scope of its own that reports a change SOFTLY, at the row's `parent`
    /// (Option C): a read the builder makes is the parent's view of its rows, as
    /// SwiftUI re-evaluates a `ForEach` whose closure read what changed and keeps
    /// each row whose value compares equal. The rows below the parent are then
    /// re-checked by their rebuilt values — the edited line of an index-keyed
    /// editor drawn again, the others served — where under the row's kept scope,
    /// which reports hard, every row the builder read for was dropped.
    ///
    /// Only for a row that can be re-checked, while re-checked rows are served
    /// (`ValueMemo.renderMemoized`); any other keeps its builder under its kept scope.
    @inline(__always)
    @MainActor
    package static func observingRowBuild<T>(
        of reader: Any.Type, parent: ViewIdentity, context: RenderContext, _ build: () -> T
    ) -> T {
        observingRowBuild(
            of: reader, parent: parent, cache: context.renderCache, link: context.observationLink, build)
    }

    /// ``observingRowBuild(of:parent:context:_:)`` with the cache and the link in
    /// hand: what a re-check builds its row under (`RenderCache.recheckRow`),
    /// which has no render context. Not main-actor isolated, as the cache is not:
    /// it reads nothing a render context holds.
    @inline(__always)
    package static func observingRowBuild<T>(
        of reader: Any.Type, parent: ViewIdentity, cache: RenderCache?, link: RenderCache.Link?, _ build: () -> T
    ) -> T {
        let sentinel = cache?.scopeSentinel(forReader: reader, at: parent)
        return withObservationTracking(
            {
                sentinel?.touch()
                return build()
            },
            onChange: rowBuildChange(cache: cache, link: link, reader: reader, parent: parent, sentinel: sentinel))
    }

    /// ``observingRowBuild(of:parent:context:_:)``'s change: a soft invalidation
    /// at `parent`, unless the lease retired the scope.
    private static func rowBuildChange(
        cache: RenderCache?, link: RenderCache.Link?, reader: Any.Type, parent: ViewIdentity, sentinel: ScopeSentinel?
    ) -> @Sendable () -> Void {
        if sentinel == nil { cache?.noteReads(reader) }
        let cancellation = cache?.leases.cancellation(armedWith: sentinel)
        let registration = cache?.observationCensus?.arm(
            .bodyRender, unleased: sentinel == nil && cache?.leases.retirement != .never)
        return { [link] in
            if let cancellation, cancellation.isRetired {
                registration?.cancel()
                return
            }
            registration?.fire()
            reportObservedChange(at: parent, to: link, softly: true)
        }
    }
}

extension RenderContext {
    // The sheet-search case: PERFCASE-F15.
    /// The link a scope armed under `context` reports its change to: its render
    /// cache's, or, for a walk drawn with none in an app that has one, the app's.
    ///
    /// A walk whose pictures are thrown away is drawn with no render cache, so
    /// that nothing it measures or draws is kept or served: a presentation's first
    /// frame walks its content once to collect its toolbar items
    /// (`PresentationToolbarItems.hosting`), a scroll to a key searches rows
    /// (`NestedSeek`), a click on a tree table measures a cell. Its bodies are
    /// still evaluated under observation, at the identities the drawn walk uses,
    /// and with the app's state storage, which holds the app's cache's link, as
    /// every `@State` box it hands out does. Reported through the fallback
    /// instead, a write to what such a walk read cleared the app's whole render
    /// cache: the first keystroke in a sheet's search field redrew the page behind
    /// the sheet. Through the storage's link it invalidates where
    /// the body was drawn, as the drawn walk's own scope does. Only a render with
    /// no cache anywhere, its storage's included, is left the whole-cache fallback.
    @inline(__always)
    package var observationLink: RenderCache.Link? {
        renderCache?.link ?? stateStorage?.renderCacheLink
    }
}

extension RenderObservation {
    /// Where an observed body's change goes: to the cache the body was drawn
    /// with, as an invalidation at the body's identity, through the cache's link;
    /// to the whole-cache fallback when it was drawn with no cache; and nowhere
    /// when it was drawn with a cache that has since gone, whose link is closed.
    ///
    /// The last case is why the registration holds the link and not the cache. A
    /// registration is freed when a property it read is written, when every
    /// object it read from is deinitialized, or — under observation leases — when
    /// nothing the cache keeps depends on the evaluation that armed it. One that
    /// is never cancelled that way (the first of each reading type is unleased)
    /// and reads a property nothing ever writes lives for as long as the model
    /// does — and
    /// holding the cache strongly, it kept the whole render cache alive with it,
    /// long after the app, the `TUIContext` or the test that owned the cache had
    /// let it go. A cache that has gone has nothing left to invalidate, and
    /// whatever replaced it arms registrations of its own the first time it
    /// draws, so the change is dropped. The link is a few words, and a weak
    /// reference to the cache would have cost the cache every retain it makes.
    ///
    /// Runs on the writer's thread, which is why it goes through the link's
    /// queue and never reads the cache.
    ///
    /// - Parameters:
    ///   - identity: The identity whose body read the property.
    ///   - link: The link of the cache the body was drawn with; `nil` when it was
    ///     drawn with no cache, its state storage's included
    ///     (``RenderContext/observationLink``).
    ///   - softly: A parent's read (a body's): see
    ///     ``RenderCache/Link/invalidateRenderForObservedChange(at:softly:keptOnly:)``.
    ///   - keptOnly: A kept result's read, with a scope at every result below.
    ///   - fallback: What a change does to a render with no cache: asks the app
    ///     whose work made the change (``AmbientApp``), if any, for a frame drawn
    ///     from an empty cache. A parameter so a test can see it run.
    package static func reportObservedChange(
        at identity: ViewIdentity, to link: RenderCache.Link?, softly: Bool = false, keptOnly: Bool = false,
        fallback: () -> Void = { AmbientApp.renderState?.setNeedsRenderWithCacheClear() }
    ) {
        if let link {
            link.invalidateRenderForObservedChange(at: identity, softly: softly, keptOnly: keptOnly)
        } else {
            fallback()
        }
    }
}

// MARK: - Static witnesses

extension View where Self: Renderable {
    /// A ``Renderable`` view draws itself; the render walk calls this instead
    /// of descending into `body`. See ``View/_renderSelf(_:context:)`` for why
    /// this is a witness rather than a cast.
    @MainActor
    public static func _renderSelf(_ view: Self, context: RenderContext) -> FrameBuffer? {
        view.renderToBuffer(context: context)
    }
}

extension View where Self: Layoutable {
    /// A ``Layoutable`` view measures itself. See
    /// ``View/_measureSelf(_:proposal:context:)``.
    ///
    /// The `isMeasuring` flip stays at the CALL SITE rather than here, because
    /// it is the caller that knows whether the context already has it set —
    /// and skipping the copy when it does is what keeps a deep chain from
    /// re-copying the context at every level.
    @MainActor
    public static func _measureSelf(
        _ view: Self, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize? {
        view.sizeThatFits(proposal: proposal, context: context)
    }
}
