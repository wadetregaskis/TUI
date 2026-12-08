//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCache+WalkWitness.swift
//
//  What a walk visits, told to a test: the view, its identity, its
//  environment depth, and whether it was measured or drawn. Debug builds only.
//
//  Created by Wade Tregaskis
//  License: MIT

#if DEBUG

/// One view a walk visited: measured (`measureChild`, or drawn to be measured)
/// or drawn. See ``RenderCache/walkWitness``.
package struct WalkVisit {
    /// The view's type.
    package let type: Any.Type
    /// Where it was visited.
    package let identity: ViewIdentity
    /// Its context's ``RenderContext/environmentApplicationDepth``: half of the
    /// key its environment slots and an `AnyView`'s erased type are noted under.
    package let depth: Int
    /// The walk (``RenderCache``'s frame counter): a pass, or a walk a pass
    /// makes again.
    package let walk: UInt64
    /// Whether it was measured, not drawn.
    package let isMeasuring: Bool
}

extension RenderCache {
    /// Tells ``walkWitness`` of a visit to a `V` in `context`, if a test is
    /// listening.
    @inline(__always)
    package func witnessWalk<V>(_ type: V.Type, context: RenderContext, isMeasuring: Bool) {
        guard let walkWitness else { return }
        walkWitness(
            WalkVisit(
                type: type, identity: context.identity, depth: context.environmentApplicationDepth,
                walk: frameCounter, isMeasuring: isMeasuring))
    }
}

// The bugs this catches: ANYVIEW-FLIP and HUNT-DEPTH.
/// Whether every view a walk both measures and draws is measured at the
/// environment depth it is drawn at.
///
/// A view measured at one ``RenderContext/environmentApplicationDepth`` and
/// drawn at another notes its environment slots, and an `AnyView` the type it
/// erases, at two places: with `AnyView`s nested at one identity the measure's
/// outer note is the drawing's inner one, and the place changes type whenever
/// one walk visits it without the other, which clears its ancestors' kept
/// answers. Record walks with
/// ``record(_:during:)``, which listens to ``RenderCache/walkWitness``, and
/// read ``disagreements``. Asked by the tests, and by `Stress --selfcheck`
/// under `TUI_AUDIT_WALK_DEPTHS`.
@MainActor
package final class WalkDepthAudit {
    private struct Place: Hashable {
        let identity: ViewIdentity
        let type: ObjectIdentifier
    }

    private struct Depths {
        var measured: Set<Int> = []
        var drawn: Set<Int> = []
    }

    /// Where an `AnyView` notes the type it erases.
    private struct ErasedPlace: Hashable {
        let identity: ViewIdentity
        let depth: Int
    }

    private var walks: [UInt64: [Place: Depths]] = [:]
    private var erased: [UInt64: [ErasedPlace: Set<ObjectIdentifier>]] = [:]
    private var names: [ObjectIdentifier: String] = [:]

    package init() {}

    /// Listens to every walk `cache` makes during `body`.
    package func record<R>(_ cache: RenderCache, during body: () -> R) -> R {
        listen(to: cache)
        defer { stopListening(to: cache) }
        return body()
    }

    /// Stops listening to `cache`.
    package func stopListening(to cache: RenderCache) {
        cache.walkWitness = nil
        cache.erasedContentWitness = nil
    }

    /// Listens to every walk `cache` makes until ``stopListening(to:)``.
    package func listen(to cache: RenderCache) {
        cache.erasedContentWitness = { [weak self] type, identity, depth, walk in
            self?.erased[walk, default: [:]][ErasedPlace(identity: identity, depth: depth), default: []].insert(type)
        }
        cache.walkWitness = { [weak self] visit in
            guard let self else { return }
            let type = ObjectIdentifier(visit.type)
            if names[type] == nil { names[type] = String(describing: visit.type) }
            let place = Place(identity: visit.identity, type: type)
            if visit.isMeasuring {
                walks[visit.walk, default: [:]][place, default: Depths()].measured.insert(visit.depth)
            } else {
                walks[visit.walk, default: [:]][place, default: Depths()].drawn.insert(visit.depth)
            }
        }
    }

    // The settings-session case: HUNT-DEPTH-2.
    /// Every view a walk both measured and drew, and measured at a depth no
    /// walk drew it at, the topmost of each subtree only — what lies under
    /// a place measured too shallow is too shallow with it — one line each:
    /// the type, where, and the depths. Empty when every walk agreed.
    ///
    /// A depth drawn and never measured is not one: a measure may go round a
    /// wrapper the drawing goes through (a labelled control's label is
    /// measured past the `AnyView` it is drawn in, at the depth that `AnyView`
    /// draws it at), and it notes nothing there for the drawing to differ
    /// from. Two types drawn at one depth are ``mixedErasedTypes``.
    ///
    /// A walk's measures are held to the depths any walk drew the place at,
    /// not only that walk: a drawing served from a memo stops at the view the
    /// memo is kept at, so with `AnyView`s nested at one identity (a form's
    /// memoised row) a walk that measured the row afresh and was served its
    /// picture drew the outer one only, and its measure of the inner one, at
    /// the depth every walk that drew it drew it at, looked one too deep
    /// (`Stress`'s settings session).
    package var disagreements: [String] {
        var drawnEver: [Place: Set<Int>] = [:]
        for places in walks.values {
            for (place, depths) in places { drawnEver[place, default: []].formUnion(depths.drawn) }
        }
        var lines: Set<String> = []
        var paths: [(path: String, line: String)] = []
        for places in walks.values {
            for (place, depths) in places where !depths.measured.isEmpty && !depths.drawn.isEmpty {
                let everDrawn = drawnEver[place] ?? depths.drawn
                guard !depths.measured.isSubset(of: everDrawn) else { continue }
                let measured = depths.measured.sorted().map(String.init).joined(separator: ",")
                let drawn = everDrawn.sorted().map(String.init).joined(separator: ",")
                let path = place.identity.path
                let line = "\(names[place.type] ?? "?") at \(path): measured at \(measured), drawn at \(drawn)"
                if lines.insert(line).inserted { paths.append((path, line)) }
            }
        }
        let topmost = paths.filter { candidate in
            !paths.contains { other in other.path != candidate.path && candidate.path.hasPrefix(other.path + "/") }
        }
        return topmost.map(\.line).sorted()
    }

    /// Every place a walk found `AnyView`s of two erased types at, one line
    /// each: where, and the types. A place's type is compared once a walk, by
    /// whichever visit comes first, so two types at one place change it
    /// whenever the visits come in another order, which drops what was kept
    /// beneath it. Empty when every walk found one type at each.
    package var mixedErasedTypes: [String] {
        var lines: Set<String> = []
        for places in erased.values {
            for (place, types) in places where types.count > 1 {
                let spelled = types.map { names[$0] ?? "\($0)" }.sorted().joined(separator: ", ")
                lines.insert("\(place.identity.path) at depth \(place.depth): \(spelled)")
            }
        }
        return lines.sorted()
    }

    /// How many places the walks visited, measured or drawn: a check that the
    /// audit heard anything.
    package var visitedPlaces: Int { walks.values.reduce(0) { $0 + $1.count } }
}

#endif
