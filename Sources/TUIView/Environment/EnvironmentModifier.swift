//  🖥️ TUI — A Terminal UI framework for Swift
//  EnvironmentModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIStyling

// MARK: - Environment Modifier

/// A modifier that injects a value into the environment for child views.
///
/// `EnvironmentModifier` conforms to both `View` and ``Renderable``.
/// Because ``renderToBuffer(_:context:)`` checks `Renderable` first,
/// the `body` property below is **never called during rendering**.
/// It exists only to satisfy the `View` protocol requirement.
/// All actual work happens in `renderToBuffer(context:)`.
@usableFromInline nonisolated package struct EnvironmentModifier<Content: View, V>: View {
    // The key path, the content, then the value: the per-pass memos key a
    // view by a hash of its bytes, and padding is whatever the memory held
    // before — skipped by the hash, where a type with none is plain words.
    // The content first left a gap before the word-aligned key path whatever
    // its size; here only a word-aligned value after an odd-sized content can
    // leave one, and most environment values are byte-aligned (flags, colours,
    // enums). `ContainerLayoutPaddingTests`.

    /// The key path to modify.
    package let keyPath: WritableKeyPath<EnvironmentValues, V>

    /// The content view.
    package let content: Content

    /// The value to inject.
    package let value: V

    /// Creates a new environment modifier.
    @usableFromInline package init(content: Content, keyPath: WritableKeyPath<EnvironmentValues, V>, value: V) {
        self.content = content
        self.keyPath = keyPath
        self.value = value
    }
    /// Not used during rendering — ``Renderable`` conformance takes priority.
    @MainActor @usableFromInline package var body: some View {
        content
    }
}

@MainActor extension EnvironmentModifier: Renderable {
    @usableFromInline package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: contentContext(context))
    }

    /// The context the content is drawn in: `context` with the value written
    /// — and noted, for the caches below (``RenderContext/noteEnvironmentChange(_:at:paint:)``). For the
    /// render, and for a caller that takes the content apart instead of
    /// drawing it whole: a `List` reading the rows of a `Section` this wraps.
    package func contentContext(_ context: RenderContext) -> RenderContext {
        context.settingNotedEnvironment(keyPath, to: value)
    }
}

extension RenderContext {
    /// This context with `value` at `keyPath`, noted for the caches below as an
    /// environment modifier notes what it injects — for a view that sets a
    /// value on the context it draws a child with, rather than wrapping the
    /// child in a modifier.
    ///
    /// Assigned straight into `environment` instead, a value is compared by
    /// nothing: a memoised child drawn under it is served what it drew under
    /// the old value whenever its own value is unchanged. A segmented picker
    /// inks each segment's label by its state, and focusing the picker left the
    /// selected segment in its resting colour (the file panel's path control,
    /// found by `TUI_VERIFY_RENDER_MEMO`); a hovered toggle's or radio
    /// button's label could keep its unhovered ink.
    ///
    /// `paint` for an ink, which moves no cell: only the render walk notes it,
    /// and its clear keeps the memoised sizes. A control works its ink out from
    /// the focus or the pointer, which its measure may not see as its render
    /// does, and a slot is compared once a pass — so the measure's value,
    /// noted first, would answer for the render's. And a picker whose
    /// selection moves every frame re-inks two segments a row: measured
    /// (`pickers`), noting on both walks and clearing sizes cost a tenth of
    /// its frame.
    package func settingNotedEnvironment<V>(
        _ keyPath: WritableKeyPath<EnvironmentValues, V>, to value: V, paint: Bool = false
    ) -> RenderContext {
        if paint, isMeasuring {
            var modified = self
            modified.environment[keyPath: keyPath] = value
            modified.environmentApplicationDepth += 1
            return modified
        }
        var modifiedEnvironment: EnvironmentValues
        switch noteEnvironmentChange(value, at: keyPath, paint: paint) {
        case .comparable: modifiedEnvironment = environment.setting(keyPath, to: value)
        case .handler(let latest): modifiedEnvironment = environment.setting(keyPath, to: latest)
        case .uncomparable:
            modifiedEnvironment = environment.setting(keyPath, to: value)
            modifiedEnvironment.hasUncomparableEnvironmentValue = true
        }
        // Derived from `environment` one line up, so the services are the same
        // two objects and the mirrors need no re-deriving.
        var modifiedContext = withDerivedEnvironment(modifiedEnvironment)
        modifiedContext.environmentApplicationDepth += 1
        return modifiedContext
    }
}

// MARK: - Cache Coherency

extension RenderContext {
    /// Drops cached buffers below an environment modifier when the value it
    /// injects at `keyPath` has changed since the last pass — for
    /// ``EnvironmentModifier`` and ``TransformEnvironmentModifier`` alike, the one
    /// place it is implemented.
    ///
    /// On the context, and generic over the VALUE alone, so neither caller has to
    /// name the other's type to reach it: a transform calling a static on
    /// `EnvironmentModifier<Content, V>` would instantiate that type's metadata —
    /// a hashed runtime lookup — on every visit, for nothing.
    ///
    /// The render cache keys on identity, view value and size — not on the
    /// environment. That is what makes it cheap, and it is why a **scoped**
    /// style change is invisible to it: `.foregroundStyle(x)` applied *above* an
    /// `.equatable()` boundary leaves the view value identical, so the lookup
    /// hits and hands back the buffer rendered under the old style. Wrong
    /// pixels, not merely stale work.
    ///
    /// Detecting it here rather than in the key is the cheaper half of the
    /// trade: one comparison per environment modifier per pass, against a
    /// dictionary walk per memoised view per pass. The `@State`-driven case was
    /// already covered by accident (the declaring view's identity is an ancestor
    /// of the cached one, so `clearAffected(by:)` reaches it); this covers the
    /// rest — a preference written by a sibling, an `@AppStorage` value, a
    /// binding threaded down from somewhere that is not an ancestor.
    ///
    /// A value that is not `Equatable` is compared as an environment stamp
    /// compares it — an object by identity, an `Optional`'s `nil` as such — and
    /// one that even a stamp cannot compare (a closure, a non-`Equatable` struct)
    /// cannot be compared at all, so the subtree declares itself cache-unsafe
    /// instead: `EquatableView` already refuses to
    /// store a buffer whose render tripped the tracker. Memoization is lost
    /// under such a modifier, which is a performance cost rather than a
    /// correctness one — the right way round.
    ///
    /// This context is the modifier's own: its identity, its depth, and the
    /// environment ABOVE it, whose tracker an uncomparable value trips.
    ///
    /// - Parameters:
    ///   - value: The value the modifier injects.
    ///   - keyPath: Where it injects it — the slot it is noted under.
    /// - Returns: What the caller passes down: the value, marking the environment
    ///   where it is uncomparable, or the copy of a handler to pass instead.
    func noteEnvironmentChange<V>(
        _ value: V, at keyPath: WritableKeyPath<EnvironmentValues, V>, paint: Bool = false
    ) -> NotedEnvironmentValue<V> {
        guard let cache = renderCache else { return .comparable }
        // A palette is noted as every other keeper of one compares it —
        // `ComparablePalette`: by value where it is `Equatable`, through its
        // derivation for the framework's own wrappers, by its id otherwise, as
        // `Palette`'s documentation asks of a palette whose colours change. Noted
        // raw, a palette with no `Equatable` of its own — the Theming guide's
        // shape, and the Terminal palette once the environment has grounded it —
        // answered `.incomparable`, and `.palette(_:)` turned off every memo below
        // it for good. `.theme(_:)` and the render loop's snapshot already compare
        // it this way.
        //
        // Handed over as the expression, not a value made here: the parameter
        // is an autoclosure, so the cast and the `Any` box happen only on the
        // visits that compare — once a pass — and not on the repeat visits of
        // two-pass layout, which the once-per-pass check answers without them.
        switch cache.noteAppliedEnvironment(
            (value as? any Palette).map(ComparablePalette.init) ?? value, identity: identity,
            keyPath: keyPath, depth: environmentApplicationDepth)
        {
        case .changed:
            // A paint moves no cell: the memoized sizes below stay, as
            // `.foregroundStyle(_:)`'s own clear keeps them.
            cache.clearAffected(by: identity, keepingSizes: paint)
        case .incomparable:
            // A handler only events call: the subtree gets one box a modifier, which
            // compares equal to itself (`_LatestHandlerEnvironmentValue`). wym's own
            // `\.openURL`, round its window, turned off every memo in it.
            if let handler = value as? any _LatestHandlerEnvironmentValue,
                let latest = cache.latestHandler(
                    handler, identity: identity, keyPath: keyPath, depth: environmentApplicationDepth) as? V
            {
                return .handler(latest)
            }
            // Two routes, because a memoizing view can sit on either side of
            // this modifier. Below it: the tracker exists by then, and
            // `EquatableView` already declines to store when it is tripped.
            // Above it — the usual arrangement, `.equatable().foregroundStyle(…)`
            // — there is no tracker here yet, so the signal has to travel *down*
            // the environment instead. Hence the flag as well.
            environment.volatileReadTracker?.recordRenderSideEffect()
            // And with no memo below to serve a body, a measure's is kept for the
            // draw, so each runs once a frame rather than twice (`BodyKeep`).
            cache.bodyKeep.noteUnservableEnvironment()
            return .uncomparable
        case .first, .unchanged:
            break
        }
        return .comparable
    }
}

/// What ``RenderContext/noteEnvironmentChange(_:at:paint:)`` found a value to be.
enum NotedEnvironmentValue<V> {
    /// The caches below can tell when it changes.
    case comparable
    /// They can't.
    case uncomparable
    /// A handler, whose copy they can: what goes down in its place.
    case handler(V)
}

// MARK: - Layoutable

@MainActor extension EnvironmentModifier: Layoutable {
    /// Measures the wrapped content under the modified environment without
    /// rendering it.
    ///
    /// Without this conformance, `measureChild` would fall through to its
    /// render-to-measure fallback (the view is `Renderable` and its body
    /// returns the same content — `V.Body == Content`, which is also
    /// `View`, so it would still hit the fallback). That fallback renders
    /// the content to measure it (historically *twice* per measure — a
    /// second render at `naturalWidth + 8` probed flexibility, since
    /// retired). With `Image` typically wrapped in several environment
    /// modifiers (character set, colour mode, dithering, placeholder, …)
    /// and each layout pass touching it multiple times, that escalates
    /// into many ASCIIConverter runs per frame — the demo's "twelve-second
    /// render" was almost entirely re-running the ASCII conversion to
    /// *measure* the same image.
    ///
    /// Forwarding the measurement to the content under the modified
    /// environment matches the semantics of the render path and skips
    /// rendering the (possibly expensive) content to measure it.
    @usableFromInline package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // Also on the measure walk. The measure memo has the same environment
        // blind spot as the buffer cache, and measurement runs first, so a
        // change noticed only on the render walk would already have served a
        // stale size. The once-per-pass short circuit in
        // `noteAppliedEnvironment` is what makes this affordable: two-pass
        // layout visits the same modifier many times per frame. The render's
        // own context, so the two cannot describe different environments.
        measureChild(content, proposal: proposal, context: contentContext(context))
    }
}
