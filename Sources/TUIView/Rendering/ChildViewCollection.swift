//  🖥️ TUI — A Terminal UI framework for Swift
//  ChildViewCollection.swift
//
//  Stage 4 of "Locating things without drawing them" (§10, the foundation
//  blocker): `ChildViewProvider.childViews` returns an eager array — for a
//  huge `ForEach` that builds every row view and allocates every id string
//  before any layout question is even asked. This collection is the lazy
//  alternative: O(1) count, per-ordinal construction on demand, and stable
//  keys answerable WITHOUT building the row — à la SwiftUI's LayoutSubviews,
//  minus the eager identity pass SwiftUI itself pays (design doc §4, the
//  identity tax).
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Child View Collection

/// A random-access view of a provider's children, built on demand.
///
/// Two backings:
/// - **Lazy** (`init(count:key:build:)`): children are constructed per
///   subscript; `key(at:)` answers from the provider's data without invoking
///   the row builder. Repeated subscripts rebuild — construction is cheap
///   next to measure/render, and the row memo already deduplicates the
///   expensive part for `Equatable` elements.
/// - **Eager** (`init(eager:)`): wraps an existing `[ChildView]`, so every
///   provider that hasn't opted into laziness participates unchanged.
@MainActor
package struct ChildViewCollection {
    /// The number of children. O(1) for both backings.
    package let count: Int

    /// Whether there are no children.
    package var isEmpty: Bool { count < 1 }

    /// Whether EVERY child is identified by a stable key (a homogeneous
    /// keyed provider — `ForEach`). When `true`, a positional-index routing
    /// query can answer `nil` without building a single child: keyed
    /// children never match an index step.
    package let isUniformlyKeyed: Bool

    /// The provider's DATA, boxed for comparison, when it can be compared at
    /// all — what a cross-frame aggregate over the rows checks its kept answer
    /// against (`_VStackCore.contentWidthOverAllRows`).
    ///
    /// Carried here rather than recovered with `content as? any …` at the point
    /// of use, because that cast is not free: on a `ForEach` of a deeply generic
    /// row type it measured **~108 µs a call**, twice a frame, which was most of
    /// the exact-width fix's cost on a table whose answer was already memoised.
    /// The collection is built once per measure and already closes over the
    /// data, so the cast happens where the data is rather than where the
    /// question is.
    package let dataSignature: AnyEquatableBox?

    /// Non-nil when a lazy `ForEach` builds its rows with a capture-free
    /// closure, so unchanged prefix elements cannot depend on external captures.
    package let pureRowBuilder: PureRowBuilder?

    private let build: (Int) -> ChildView
    private let keyAt: ((Int) -> String)?
    private let anyIDAt: ((Int) -> AnyHashable?)?
    private let eagerChildren: [ChildView]?

    /// A lazy collection: `build` constructs the child at an ordinal;
    /// `key` returns its stable identity key without building it, and
    /// `anyID` the id VALUE that key was derived from.
    package init(
        count: Int, key: ((Int) -> String)?, anyID: ((Int) -> AnyHashable?)? = nil,
        dataSignature: AnyEquatableBox? = nil,
        pureRowBuilder: PureRowBuilder? = nil,
        build: @escaping (Int) -> ChildView
    ) {
        self.count = count
        self.isUniformlyKeyed = key != nil
        self.build = build
        self.keyAt = key
        self.anyIDAt = anyID
        self.dataSignature = dataSignature
        self.pureRowBuilder = pureRowBuilder
        self.eagerChildren = nil
    }

    /// An eager collection wrapping already-built children.
    package init(eager children: [ChildView]) {
        self.count = children.count
        self.isUniformlyKeyed = false
        self.build = { children[$0] }
        self.keyAt = nil
        self.anyIDAt = nil
        self.dataSignature = nil
        self.pureRowBuilder = nil
        self.eagerChildren = children
    }

    /// The child at `ordinal`, built on demand for lazy backings.
    package subscript(ordinal: Int) -> ChildView {
        build(ordinal)
    }

    /// The stable identity key of the child at `ordinal`, or `nil` for
    /// positionally-identified children. Never builds a row for a lazy
    /// backing; reads the already-built child for an eager one.
    package func key(at ordinal: Int) -> String? {
        if let keyAt { return keyAt(ordinal) }
        return build(ordinal).identityChildKey
    }

    /// The id VALUE of the child at `ordinal` — what ``key(at:)`` is the
    /// string of — or `nil` when the provider doesn't supply one.
    ///
    /// A key is a string made from an id (`identityKey(_:)`: its description,
    /// with its hash value where needed), which is a one-way trip: fine
    /// for MATCHING a target (that is all a seek needs), useless for REPORTING
    /// one back to a `Binding<ID?>`, which needs the value itself. Hence this
    /// parallel accessor, and hence it is optional: only a provider that
    /// actually has ids (`ForEach`) can answer.
    package func anyID(at ordinal: Int) -> AnyHashable? {
        anyIDAt?(ordinal)
    }

    /// Whether ``key(at:)`` answers without building a row: the provider
    /// supplies keys, or the children are built already.
    package var readsKeysWithoutBuilding: Bool { keyAt != nil || eagerChildren != nil }

    // Deferred identity's cost: the design doc's §12 ("Locating things without
    // drawing them", the identity tax).
    /// The first ordinal whose stable key (or typed `id`, when provided and of
    /// the collection's own id type) matches, or `nil`.
    ///
    /// Probes head, optional `±64` ring around `origin`, tail, integer
    /// direct/offset, and monotonic `Comparable` binary search via
    /// ``RowIDLookup`` before falling back to a linear scan, never building a
    /// row when the provider supplies keys or ids.
    package func firstOrdinal(
        forKey key: String, id: AnyHashable? = nil, near origin: Int? = nil
    ) -> Int? {
        guard !isEmpty else { return nil }
        if let id, let anyIDAt, let sample = anyIDAt(0),
            Swift.type(of: sample.base) == Swift.type(of: id.base)
        {
            return RowIDLookup.findIndex(of: id, count: count, near: origin, idAt: anyIDAt)
        }
        return RowIDLookup.findIndex(of: key, count: count, near: origin, idAt: self.key(at:))
    }

    /// The first ordinal a `scrollTo` of `key` names (`ChildView.matchesSeekKey`):
    /// a `ForEach` row's by its typed id or key, never building a row when the
    /// provider supplies keys; any other child's by its `.id(_:)` too, which
    /// only a built child can tell.
    package func seekOrdinal(
        forKey key: String, id: AnyHashable? = nil, near origin: Int? = nil
    ) -> Int? {
        if keyAt != nil { return firstOrdinal(forKey: key, id: id, near: origin) }
        for ordinal in 0..<count where build(ordinal).matchesSeekKey(key) {
            return ordinal
        }
        return nil
    }

    /// The wrapped eager array, or `nil` for a lazy collection — for a
    /// question asked of each child that a lazy collection answers from its
    /// provider instead (``anyID(at:)``), and must not build every row for.
    package var eagerChildViews: [ChildView]? { eagerChildren }

    /// The wrapped eager array when this collection has one, else builds
    /// every child — the bridge for call sites not yet converted to
    /// per-ordinal access. Named to make the cost visible at the call site.
    package func buildingAll() -> [ChildView] {
        if let eagerChildren { return eagerChildren }
        return (0..<count).map(build)
    }
}

// MARK: - Lazy Child View Provider

/// A `ChildViewProvider` that can enumerate its children without building
/// them all. `ForEach` is the conformer that matters: its count and keys
/// come straight from the data collection.
@MainActor
package protocol LazyChildViewProvider {
    /// The provider's children as an on-demand collection.
    ///
    /// - Parameter context: The rendering context (for child identity).
    func childViewCollection(context: RenderContext) -> ChildViewCollection
}

extension ChildViewCollection {
    /// Resolves content into a child collection: lazily when the content can
    /// (`LazyChildViewProvider`), else by wrapping the eager resolution — so
    /// callers get one shape and providers opt into laziness independently.
    @MainActor
    package static func resolve<V: View>(
        from content: V, context: RenderContext
    ) -> ChildViewCollection {
        if let lazyProvider = content as? LazyChildViewProvider {
            return lazyProvider.childViewCollection(context: context)
        }
        return ChildViewCollection(eager: resolveChildViews(from: content, context: context))
    }
}
