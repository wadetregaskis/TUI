//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCache+PassCompositions.swift
//
//  What a layout composes from its content, made once a pass at its place and
//  served to the measures and the draw after it: a `Form` reads its content
//  into rows and measures every one of them to find its label column and its
//  width before it can lay out a column, and was asked for that column three
//  times a frame — two measures and the draw — each reading and measuring
//  every row again, and each a fresh set of values for the measure memo to
//  store and keep. A `Table` whose tree is row content flattens it into the
//  rows that show before it can measure or draw, and was asked to by every
//  measure and the draw.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// A place a layout composed something this pass: its identity, hashed as the
/// measure memo hashes it (the measure generation folded in, so a composition
/// made under one generation is never served under another), and the width
/// it was laid out at — ``anyWidth`` for one that reads no layout, or that is
/// kept one to a place (``PassCompositionEnvironment/trusted``).
struct PassCompositionKey: Hashable {
    let identityHash: Int
    let availableWidth: Int

    /// The width of a composition made without reading the layout
    /// (`readsLayout: false`), which serves every width, or of one kept one to
    /// a place, which says itself which width it serves: none a context has.
    static let anyWidth = Int.min
}

/// What ``RenderCache/composedOncePerPass(for:context:readsLayout:environment:tally:where:_:)``
/// keeps at a place.
struct PassComposition {
    /// The type and the value hash of the view the composition was made from.
    let viewType: ObjectIdentifier
    let valueHash: Int
    /// The view itself, kept so that no address its hash read can be handed
    /// to another value while the entry stands, as the measure memo keeps the
    /// values it stores sizes for (`measuredValues`); `nil` where the
    /// composition holds its every part already (`keepsView`).
    let view: Any?
    /// The environment it was made under; `nil` for a composition that reads
    /// none, or trusts it, served under any.
    let environment: EnvironmentStamp?
    /// What the making observed, which a computation it is served to holds.
    let lease: ObservationLease?
    let composed: AnyObject
}

/// How a composition is served under another environment than its own.
package enum PassCompositionEnvironment {
    /// Compared: served only under one a render could not tell from it.
    case compared
    /// Trusted, as the per-pass measure memo trusts it for a size: a
    /// composition that is sizes, and what the content's value alone resolves
    /// to, which is what a measure at the same place, width and value is
    /// served whatever environment asks (`HStackRowComposition.swift`).
    ///
    /// Kept one to a place, not one to a place and width: a later one at the
    /// place replaces it, and its `serves` says whether the width asked is
    /// its own. A row measured at several widths — a probe, a scroll view's
    /// two walks — would otherwise keep its children and layout once for
    /// each until the pass ends, every row's at once, and the page's peak
    /// resident size grew by them (kitchensink 32 -> 35 MB).
    case trusted
}

/// Which of a render cache's tallies a composition is counted in: a layout's
/// reading of its content (a `Form`'s rows, a `Table`'s), or an eager row's
/// layout (`HStackRowComposition.swift`), of which a page holds one per row.
package enum PassCompositionTally {
    case compositions
    case rowLayouts
}

extension RenderCache {
    /// `make()`'s result for `view` at `context`'s place, made once a pass and
    /// served again while the pass lasts to the same value laid out at the same
    /// width under an environment it cannot tell from the one it was made under.
    ///
    /// For a layout that composes its content before it can measure or draw
    /// it, and is asked to do both more than once a pass: `make()` reads only
    /// `view` and `context`'s identity, environment and width, never whether
    /// the context measures or draws, nor its height. Under the conditions the
    /// measure memo keeps a size under, and no others: a pass's volatile-read
    /// tracker installed (none beneath a probe), the view's value hashable,
    /// the environment comparable, and nothing volatile read while it is made.
    /// The environment has to be compared, not trusted: a measure's is not a
    /// draw's (``BodyKeep/take(_:context:cache:)``).
    ///
    /// With `readsLayout` false, `make()` promises more: it reads neither the
    /// environment nor the width nor how a measure asks, only `view` and the
    /// state at `context`'s place — a `Table` flattening its tree of row
    /// content, which its row builders make with no context at all. Then one
    /// composition serves every measure and the draw, at any width, under any
    /// environment, and whatever marks a measure's generation carries (an
    /// ideal-width or overflow ask).
    ///
    /// With `environment` ``PassCompositionEnvironment/trusted``, a
    /// composition that reads the layout is served under any environment, as
    /// the measure memo serves a size. `serves` is asked of a kept composition
    /// before it is served, for what `make()` reads that the key does not
    /// hold: one it turns down is made afresh and kept in its place. An eager
    /// row's layout reads its height. Counted in ``compositionCounts``, or with
    /// `tally` ``PassCompositionTally/rowLayouts`` in ``rowLayoutCounts``.
    ///
    /// With `keepsView` false the view is not kept beside the composition,
    /// for one that holds every part of the view its hash reads (a row's
    /// children, where they are its content's elements).
    @MainActor
    package func composedOncePerPass<V: View, Composed: AnyObject>(
        for view: V, context: RenderContext, readsLayout: Bool = true,
        environment comparing: PassCompositionEnvironment = .compared, tally: PassCompositionTally = .compositions,
        keepsView: Bool = true, where serves: (Composed) -> Bool = { _ in true }, _ make: () -> Composed
    ) -> Composed {
        guard let tracker = volatileReadTracker, let valueHash = valueHashPlans.viewValueHash(view)
        else { return make() }
        var environment: EnvironmentStamp?
        if readsLayout, comparing == .compared {
            guard let stamp = revalidation.stamps.stamp(of: context.environment) else { return make() }
            environment = stamp
        }
        // The generation without its marks (bits 6 and 7), for a composition
        // that reads no layout: they say how a measure asks, not what it sees.
        let generation = readsLayout ? context.measureGeneration : context.measureGeneration & 0x3F
        let key = PassCompositionKey(
            identityHash: MeasureWalk.measureIdentityHash(context.identity, generation: generation),
            availableWidth: readsLayout && comparing == .compared ? context.availableWidth : PassCompositionKey.anyWidth)
        if let kept = passCompositions[key], kept.viewType == ObjectIdentifier(V.self), kept.valueHash == valueHash,
            Self.stamp(kept.environment, serves: environment),
            let composed = kept.composed as? Composed, serves(composed)
        {
            count(served: true, in: tally)
            leases.use(kept.lease)
            return composed
        }
        let unsafeBefore = tracker.cacheUnsafeCount
        let mark = leases.beginComputation()
        let composed = make()
        let lease = leases.endComputation(mark)
        if tracker.cacheUnsafeCount == unsafeBefore {
            count(served: false, in: tally)
            passCompositions[key] = PassComposition(
                viewType: ObjectIdentifier(V.self), valueHash: valueHash, view: keepsView ? view : nil, environment: environment,
                lease: lease, composed: composed)
        }
        return composed
    }

    /// The composition ``composedOncePerPass(for:context:readsLayout:environment:tally:where:_:)``
    /// kept this pass for `view` at `context`'s place with `environment`
    /// ``PassCompositionEnvironment/trusted``, where `serves` takes it, or `nil`:
    /// looked up as that does, and nothing made or kept on a miss. Counted as
    /// that counts.
    ///
    /// For a layout whose measure composes and whose draw would rather lay out
    /// afresh than keep what nothing after it will ask for: an eager row
    /// (`HStackRowComposition.swift`).
    @MainActor
    package func keptTrustedComposition<V: View, Composed: AnyObject>(
        for view: V, context: RenderContext, tally: PassCompositionTally = .compositions,
        where serves: (Composed) -> Bool
    ) -> Composed? {
        guard volatileReadTracker != nil, !passCompositions.isEmpty else { return nil }
        let key = PassCompositionKey(
            identityHash: MeasureWalk.measureIdentityHash(context.identity, generation: context.measureGeneration),
            availableWidth: PassCompositionKey.anyWidth)
        // The value is hashed last, where something kept at the place would
        // serve: it is the dear part.
        guard let kept = passCompositions[key], kept.viewType == ObjectIdentifier(V.self), kept.environment == nil,
            let composed = kept.composed as? Composed, serves(composed),
            let valueHash = valueHashPlans.viewValueHash(view), kept.valueHash == valueHash
        else { return nil }
        count(served: true, in: tally)
        leases.use(kept.lease)
        return composed
    }

    /// `body`'s result, with no eager row measured in it keeping its layout
    /// for the pass (``keepsRowLayouts``). The measure memo stores its sizes
    /// as ever.
    ///
    /// For a walk that measures rows only to size something by them, and
    /// draws few of them or none: a `List` that hugs its rows measures every
    /// one to find the widest and draws the window's ~40. Each row measured
    /// kept its children, their views' boxes and its layout's arrays
    /// (~1.3 KB) until the pass ended, for a draw that never came:
    /// kitchensink's 2,000-row sidebar held 2.7 MB of them at its peak. Not
    /// a probe (`MeasureWalk.measureChildRememberingOnlyItself`), which stores no size
    /// beneath it either: the walk's sizes are what the window's rows, and
    /// any later measure of a row in the pass, are served.
    ///
    /// A row the walk measured that the frame then draws lays itself out
    /// again in its draw, from the sizes the memo serves it, unless a measure
    /// of its own outside the walk kept a layout first.
    @MainActor
    package func sizingRowsItWillNotDraw<T>(_ body: () -> T) -> T {
        let kept = keepsRowLayouts
        keepsRowLayouts = false
        defer { keepsRowLayouts = kept }
        return body()
    }

    private func count(served: Bool, in tally: PassCompositionTally) {
        switch (tally, served) {
        case (.compositions, false): compositionCounts.kept &+= 1
        case (.compositions, true): compositionCounts.served &+= 1
        case (.rowLayouts, false): rowLayoutCounts.kept &+= 1
        case (.rowLayouts, true): rowLayoutCounts.served &+= 1
        }
    }

    /// Whether a composition made under `kept` serves a context under
    /// `asked`: both `nil` (one that reads no layout, kept at ``PassCompositionKey/anyWidth``,
    /// where nothing else is), or stamps that cannot be told apart.
    private static func stamp(_ kept: EnvironmentStamp?, serves asked: EnvironmentStamp?) -> Bool {
        guard let kept, let asked else { return kept == nil && asked == nil }
        return kept === asked || kept.isEquivalent(to: asked)
    }

    /// Lets go of every composition kept this pass, trimming oversized capacity
    /// on the ``ScratchTrimmer`` schedule.
    func forgetPassCompositions() {
        passCompositionScratch.endOfPass(&passCompositions)
    }

    /// Lets go of the compositions kept at one place, whatever width: what
    /// ``forgetSizes(of:measureGeneration:)`` forgets with its sizes.
    func forgetPassCompositions(atIdentityHash identityHash: Int) {
        guard !passCompositions.isEmpty else { return }
        let stale = passCompositions.keys.filter { $0.identityHash == identityHash }
        for key in stale { passCompositions.removeValue(forKey: key) }
    }
}
