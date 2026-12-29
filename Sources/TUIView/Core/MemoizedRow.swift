//  🖥️ TUI — A Terminal UI framework for Swift
//  MemoizedRow.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - Type-erased Equatable

/// A type-erased `Equatable` value, for a comparison whose operands' type is
/// not statically known to conform to `Equatable`: a `List`'s or `Table`'s
/// data compared frame to frame, a lifecycle modifier's `id`.
///
/// Comparing two boxes is an `Element == Element` only when the dynamic types
/// match; a type mismatch compares unequal. Not a row memo's key any longer:
/// `ForEach` recovers the conformance at run time (`element as? any
/// Equatable`) and keys the row by the element OPENED from that, as its own
/// type, which compares with one cast and its own `==` and hashes as plain
/// words (see `ForEach.memoizedChild(keyedBy:element:key:)`).
@usableFromInline package struct AnyEquatableBox: Equatable {
    @usableFromInline let value: any Equatable

    package init<E: Equatable>(_ value: E) {
        self.value = value
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    @_implements(Equatable, ==(_:_:))
    @usableFromInline package static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        // Open `lhs`'s existential to its concrete type, then compare against
        // `rhs` cast to that same type. This is exactly the old stored `isEqual`
        // closure — `(rhs as? typeof(lhs)) == lhs` — but without allocating a
        // heap closure per box: a `ForEach`/`List` row built one box per
        // element every frame, when rows were keyed by it, so that per-row
        // closure allocation was pure churn on the hottest general path. A
        // dynamic-type mismatch casts to nil and compares unequal, so values of
        // two types never produce a false cache hit.
        func equal<L: Equatable>(_ lhsValue: L) -> Bool {
            (rhs.value as? L) == lhsValue
        }
        return equal(lhs.value)
    }

    /// When both boxes wrap same-length `[Element]` arrays of the same
    /// `Equatable` `Element` type, returns an O(1) per-index equality test.
    package func elementEquality(with other: Self, count: Int) -> ((Int) -> Bool)? {
        guard let lhs = value as? any _EquatableElementCollection, lhs.equatableElementCount == count else {
            return nil
        }
        return lhs.equatableElementPredicate(comparing: other.value)
    }
}

private protocol _EquatableElementCollection {
    var equatableElementCount: Int { get }
    func equatableElementPredicate(comparing other: Any) -> ((Int) -> Bool)?
}

extension Array: _EquatableElementCollection where Element: Equatable {
    fileprivate var equatableElementCount: Int { count }
    fileprivate func equatableElementPredicate(comparing other: Any) -> ((Int) -> Bool)? {
        guard let rhs = other as? [Element], rhs.count == count else { return nil }
        return { index in self[index] == rhs[index] }
    }
}

// MARK: - Memoized Row

// "Which writes save it" was measured on 2026-08-24.
/// Memoizes a row's render (and measure) by the value of its *data element*,
/// rather than by the view value (`EquatableView`) — because a `ForEach` row is
/// `content(element)`, an arbitrary non-`Equatable` view, but is a pure function
/// of its `Equatable` element. `ForEach.extractListRows` wraps rows in this
/// automatically when the element is `Equatable`.
///
/// A row is the natural unit for a list: `List` renders every row to a buffer
/// each frame (then windows to the viewport), so unchanged rows re-render
/// needlessly. Keying the existing `RenderCache` on the element collapses that —
/// one `Element ==` skips the whole row subtree.
///
/// ## Correctness
///
/// Reuses `RenderCache` and its lifecycle. `@State` / `@Observable` changes
/// already invalidate the cache (`StateBox.didSet` → `clearAffected`, keyed on
/// the changed identity's ancestors — which includes the row), so a stateful
/// row is re-rendered when its state changes; no special handling needed.
///
/// The one thing the cache deliberately does **not** invalidate is the
/// per-frame pulse tick, so this declines to cache a row that would freeze:
///   - an **interactive** subtree (a focused, pulsing control) — detected by
///     hit-test regions / overlays in the row's rendered buffer; or
///   - a subtree that reads a **per-frame-volatile** environment value
///     (`pulsePhase`) — detected via a ``VolatileReadTracker``.
///
/// **Known hole — captured data.** The memo assumes a row is a pure function
/// of its element. A row whose content *captures* mutable data from outside
/// its own subtree (e.g. `ForEach(0..<2) { _ in row drawn from some outer
/// state }`) can serve a stale buffer when that data changes: the element key
/// is unchanged, so nothing but `clearAffected` can save it.
///
/// **Which writes save it, and which do not** — measured, because
/// the boundary decides whether a given `ForEach` is a bug or merely ugly.
/// `clearAffected(by:)` drops the writer's identity, its ANCESTORS and its
/// DESCENDANTS. So:
///
/// - **A write from an ancestor reaches the row.** `@State` in an enclosing
///   view — the overwhelmingly common case — clears the row and it rebuilds.
///   This is why the pattern survives in so much code without being noticed.
/// - **A write from a COUSIN does not.** State owned by a sibling subtree is
///   neither, so the clear matches nothing and the row keeps its buffer for as
///   long as its element is unchanged.
///
/// The second is not hypothetical. `ColorPickerPanel`'s preview block was
/// `ForEach(0..<5)` reading a colour from outside, and the writes that moved
/// that colour came from the panel's OWN sliders and tabs — `_TabViewCore`,
/// `_EditableValueField`, siblings of the block. Measured on the live app:
/// four slider drags, six `clearAffected` calls, `0 of 5` entries dropped
/// every time, and the swatch held the colour the dialog opened with while the
/// read-out beside it — the same value, not memoised — followed every drag.
///
/// Undetectable here (closures are opaque). Framework views must not build
/// display-only rows from captured mutable data under an `Equatable`-element
/// `ForEach` — iterate the data itself (so it IS the element), or drop the
/// `ForEach`. The gradient editor's frozen preview strip was this exact shape.
///
/// **The hole covers actions too.** A served row makes its replayable
/// registrations again (`EffectJournal`), and what it replays is the handler it
/// built when it rendered. A handler that reads data captured from a cousin
/// subtree keeps the old data, and nothing shows it: a stale picture can be
/// seen, a stale action only does the wrong thing. The rule above is the same
/// for a row that acts on captured data as for one that draws it.
///
/// For `List` the selection highlight is applied *outside* the cached row
/// buffer, so selection/scroll never invalidate it — only the row's own content
/// matters.
///
/// It is `Renderable` (and so adds no child identity), so the inner content
/// keeps whatever identity it would have had unwrapped: the memo is
/// identity-transparent to `@State` / focus.
nonisolated package struct _MemoizedRow<Element: Equatable, Source, Content: View>: View, Renderable, Layoutable {
    package let element: Element
    /// The value the row is built FROM, and the builder that builds it.
    ///
    /// Deliberately not a built `Content`. The memo's whole premise is that
    /// most rows hit — 94% of them in the `fanout` stress scenario — and on a
    /// hit the built row view is never looked at: the cached buffer (or cached
    /// size) is returned and the view is discarded. Building it eagerly, once
    /// per row per pass, was `ForEach.makeChild`'s 21% of that scenario's
    /// frame, nearly all of it thrown away.
    ///
    /// A `(Source) -> Content` rather than a captured `() -> Content` so
    /// deferral costs no allocation: `build` is the enclosing `ForEach`'s own
    /// content closure, which already exists and is shared by every row, so
    /// storing it is a retain. A per-row capturing closure would trade the row
    /// view's allocations for a closure box's, one per row per pass.
    private let source: Source
    private let build: (Source) -> Content
    private let isMemoized: Bool

    /// The row view. **Builds it** — call once, and only where the memo has
    /// already missed.
    @MainActor private var content: Content { build(source) }

    /// Memoizes `build(source)` under the key `element`.
    package init(
        element: Element, source: Source, isMemoized: Bool = true,
        build: @escaping (Source) -> Content
    ) {
        self.element = element
        self.source = source
        self.isMemoized = isMemoized
        self.build = build
    }

    /// Memoizes an already-built row.
    ///
    /// For a caller that already holds the built row — which, in the framework,
    /// none does: `ForEach` and `List`'s row extraction both use
    /// ``init(element:source:build:)``, so a served row never builds its view.
    /// Tests construct rows this way. The identity builder captures nothing, so
    /// it is a static thunk, not an allocation.
    package init(element: Element, content: Content, isMemoized: Bool = true) where Source == Content {
        self.init(element: element, source: content, isMemoized: isMemoized, build: { $0 })
    }

    @MainActor package var body: Never {
        fatalError("_MemoizedRow renders via Renderable")
    }

    /// Memoized by the row's DATA ELEMENT, through the shared value memo — see
    /// `ValueMemo.renderMemoized(key:viewType:context:build:render:)`.
    ///
    /// The soundness argument is this type's own, and it is the weaker of the
    /// two the shared memo serves. `EquatableView` keys on the whole view value,
    /// so a hit means the very thing that would have been rendered compares
    /// equal. Here the key is the element and the claim is that the row is a pure
    /// function of it — true for a row built from its element, and NOT true for
    /// one that captures mutable data from outside its own subtree, which is the
    /// known hole documented on the type above.
    ///
    /// The weaker claim is exactly why this half is the one worth verifying, and
    /// under `TUI_VERIFY_RENDER_MEMO` it now is. It was not: the shared memo
    /// took a `verifies` flag and this caller passed `false`, so the standing CI
    /// net — `Stress --selfcheck` with that variable set, whose whole job is to
    /// catch a memo serving a stale picture — checked **nothing**, because every
    /// buffer that harness serves is one of these (no scenario uses
    /// `.equatable()`). It now checks 4,565 of them across 14 of the 21
    /// scenarios.
    @MainActor package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard isMemoized else { return TUIView.renderToBuffer(content, context: context) }
        return ValueMemo.renderMemoized(
            key: element, viewType: Content.self, context: context, build: { content },
            rebuild: { rebuiltContent(at: context) }, builder: { pureBuilder },
            render: { TUIView.renderToBuffer($0, context: $1) })
    }

    /// The size twin, same shared implementation.
    ///
    /// `content` is a computed property that BUILDS the row, so it must be
    /// touched only inside `build` — which the memo calls only on a miss.
    /// That is the whole reason the row view is not a stored property: 94% of
    /// rows hit in the `fanout` stress scenario, and building the view eagerly
    /// once per row per pass was `ForEach.makeChild`'s 21% of that frame, nearly
    /// all of it thrown away.
    @MainActor package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard isMemoized else { return measureChild(content, proposal: proposal, context: context) }
        return ValueMemo.measureMemoized(
            key: element, proposal: proposal, context: context, build: { content },
            rebuild: { rebuiltContent(at: context) }, builder: { pureBuilder },
            measure: { measureChild($0, proposal: proposal, context: $1) })
    }

    /// The size ``sizeThatFits(proposal:context:)`` would serve from the memo,
    /// or `nil` where it would build the row and measure it, which this never
    /// does: for a caller that can use a kept answer and do without a fresh
    /// one.
    @MainActor package func keptSize(proposal: ProposedViewSize, context: RenderContext) -> ViewSize? {
        guard isMemoized else { return nil }
        return ValueMemo.keptSize(
            key: element, proposal: proposal, context: context, build: { content },
            rebuild: { rebuiltContent(at: context) }, builder: { pureBuilder },
            measure: { measureChild($0, proposal: proposal, context: $1) })
    }

    // CHAT-SHAPES-2.
    /// The builder, when it captures nothing and builds the row from its key
    /// itself (``PureRowBuilder``): a `ForEach` row's, whose source is its
    /// element and whose key is that element as its own type, when its
    /// closure captures nothing — `ForEach(messages) { message in Bubble(message) }`.
    /// A re-check of a row so built and kept under an equal key serves it
    /// without building it again to compare. Asked only by a
    /// store and a re-check, never a plain hit: the key's `==` is paid there.
    @MainActor private var pureBuilder: PureRowBuilder? {
        // The source as the element's type without a dynamic cast: they are
        // one type, which the check before it is all a cast would have asked.
        guard Source.self == Element.self, unsafe unsafeBitCast(source, to: Element.self) == element else { return nil }
        return PureRowBuilder(build)
    }

    // REBUILD-ONCE.
    /// The row a re-check of a suspect compares (Option C): built once a walk.
    ///
    /// A row's size and its buffer are looked up apart, each a suspect after a
    /// write above it, and each re-check rebuilt the row to compare it: on
    /// `app-shapes/mail-client` the reading pane's paragraphs, sentences the
    /// row's builder synthesises, were built for the measure and again for the
    /// draw, 8% of the frame. A later re-check in the walk takes
    /// the row an earlier one built when this row would build it from the same
    /// builder — the same closure, its captures held by the row kept, so its
    /// context cannot have been freed and another made at its address — and an
    /// equal source: nothing in a walk writes what a builder reads, so by the
    /// purity the memo already asks of a row (see the type) it builds the same.
    ///
    /// Not by the environment. A measure's and a draw's differ (a scroll view
    /// hands its content its window and viewport only to draw it; a split
    /// view its columns' scopes; the focus keys), and a builder reads none of
    /// it: a closure reads only what it captured, so where its captures could
    /// differ — a body above it run again under another environment — the
    /// closure is another one, and the row is built again.
    @MainActor private func rebuiltContent(at context: RenderContext) -> Content {
        guard let revalidation = context.renderCache?.revalidation else { return content }
        return revalidation.rowBuiltOncePerWalk(by: self, at: context.identity) { content }
    }
}

@MainActor extension _MemoizedRow: _RebuildsRowsOnce {
    /// Whether `kept` builds the row this one would: the same builder, by its
    /// bytes (its function and its context), from an equal source. Only a
    /// source of the element's type, compared by the element's `==` — a
    /// `ForEach` row's, whose source is its element — and never another: a
    /// cast to `any Equatable` boxed the source and cost about what the
    /// build it saves did on `app-shapes/chat-eager`.
    package func buildsSameRow(as kept: Self) -> Bool {
        guard ValueComparison.sameBytes(build, kept.build), let mine = source as? Element, let theirs = kept.source as? Element
        else { return false }
        return mine == theirs
    }
}

// MARK: - Seeing past the wrapper

/// A value memo, asked what it wraps.
///
/// ``_MemoizedRow`` is `Renderable` and therefore *opaque*: a container that
/// reads a child's view VALUE — `List` asking whether a row is a `Section`, so
/// it can splice that section's own rows in — finds the wrapper, not the row.
/// This is the way through. It is the same class of problem the `memoisable`
/// gate in `ForEach.makeChild` already solves for z-index and spacers, which
/// are answered by a static witness on the row type, and that the memo answers
/// for alignment guides by asking its row; this question belongs to a
/// framework layer above `TUIView` and cannot be.
///
/// The two members are deliberately separate. ``memoizedContentType`` answers
/// *what the row is* without building it, so an ordinary row keeps the memo's
/// whole saving (94% of rows hit in the `fanout` scenario, and building them
/// eagerly was 21% of that frame). ``memoizedContent`` builds — for the caller
/// that has already learned from the type that it must.
@MainActor
package protocol _ValueMemoWrapping {
    /// The wrapped row's type, without building the row.
    var memoizedContentType: any View.Type { get }

    /// The wrapped row itself. **Builds it** — see the type's note above.
    var memoizedContent: any View { get }
}

@MainActor extension _MemoizedRow: _ValueMemoWrapping {
    package var memoizedContentType: any View.Type { Content.self }
    package var memoizedContent: any View { content }
}

@MainActor extension _MemoizedRow {
    /// Its row's answer: the memo lays its row out where it is itself, so a
    /// guide in the row is the memo's to report. TUIFoundation answers the
    /// query, building the row to ask it (`WrapperGuidePropagation.swift`).
    package static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }

    /// Its row's answer, for the same reason: the spacing a row states is the
    /// memo's to state (`StackSpacingPreference.swift` answers it).
    package static var _statesSpacingPreference: Bool { Content._statesSpacingPreference }

    /// Its row's answer: layout values and priorities set on a memoised row
    /// belong to the row's container.
    package static var _providesLayoutValues: Bool { Content._providesLayoutValues }
}

// MARK: - Prefix extension

/// A value that can say whether another value of its own type is a PREFIX of
/// it — the same leading elements, in the same order, with none lost.
///
/// `Equatable` answers "must this be re-derived from scratch"; this answers
/// "how much of it still holds". The difference is the whole of an incremental
/// aggregate: a maximum over a collection that GREW is the old maximum joined
/// with the new elements, where a maximum over a collection that lost members
/// has to be taken again.
///
/// Deliberately not an `extends(_: Self)` requirement: the caller holds an
/// ``AnyEquatableBox``, whose payload is an existential, and a same-type
/// requirement cannot be called through one. The `Any` is narrowed by a cast in
/// each conformance, and a dynamic-type mismatch answers `false` — the same
/// shape, and the same conservatism, as ``AnyEquatableBox``'s equality.
package protocol PrefixExtending {
    /// Whether `previous` is a prefix of this value.
    func extends(_ previous: Any) -> Bool

    /// Whether the first `count` elements of this value match the first `count`
    /// elements of `previous` (O(1) for ranges, O(count) for arrays).
    func prefixMatches(_ previous: Any, count: Int) -> Bool

    /// Lightweight snapshot of the first `count` elements so retaining it does
    /// not hold a strong reference to a large growing collection's buffer.
    func prefixSnapshot(count: Int) -> AnyEquatableBox?

    /// How many of this value's first elements, and of its last, `previous`
    /// holds too, one after another as they are here, neither counting an
    /// element the other does. (0, 0) for a value of another type.
    func elementsHeld(by previous: Any) -> (leading: Int, trailing: Int)

    /// How many elements it has.
    var elementCount: Int { get }
}

extension RandomAccessCollection where Element: Equatable {
    /// ``PrefixExtending/elementsHeld(by:)``, by comparing elements from each
    /// end. Where the first is another, `previous` is searched for it: a log
    /// that keeps its last thousand lines drops one from its start for each
    /// it gains.
    fileprivate func commonEnds(with previous: Self) -> (leading: Int, trailing: Int) {
        guard let first, let start = previous.firstIndex(of: first) else {
            return (0, zip(reversed(), previous.reversed()).prefix { $0 == $1 }.count)
        }
        let leading = zip(self, previous[start...]).prefix { $0 == $1 }.count
        let trailing = zip(dropFirst(leading).reversed(), previous.reversed()).prefix { $0 == $1 }.count
        return (leading, trailing)
    }
}

extension AnyEquatableBox {
    /// Whether the data this box holds begins with the data `previous` holds.
    ///
    /// `false` whenever the question cannot be answered cheaply — a payload
    /// that is not ``PrefixExtending``, a different dynamic type, a collection
    /// that shrank — which means "re-derive", and is always safe.
    package func extends(_ previous: AnyEquatableBox) -> Bool {
        guard let extending = value as? any PrefixExtending else { return false }
        return extending.extends(previous.value)
    }

    /// Whether the first `count` elements of this box match the first `count`
    /// elements of `previous`, in O(1) for ranges and O(`count`) for arrays.
    package func prefixMatches(_ previous: AnyEquatableBox, count: Int) -> Bool {
        guard let extending = value as? any PrefixExtending else { return false }
        return extending.prefixMatches(previous.value, count: count)
    }

    /// Lightweight snapshot of the first `count` elements of this box so
    /// retaining it does not force copy-on-write on a growing collection.
    package func prefixSnapshot(count: Int) -> AnyEquatableBox? {
        guard let extending = value as? any PrefixExtending else { return nil }
        return extending.prefixSnapshot(count: count)
    }

    /// How many of the first and of the last of the data this box holds
    /// `previous` holds too (``PrefixExtending/elementsHeld(by:)``), when the
    /// two are collections of `count` and `previousCount` elements — a row to
    /// each, where those are the counts of the rows — or `nil`.
    package func rowsHeld(
        by previous: AnyEquatableBox, count: Int, previousCount: Int
    ) -> (leading: Int, trailing: Int)? {
        guard let mine = value as? any PrefixExtending, let theirs = previous.value as? any PrefixExtending,
            mine.elementCount == count, theirs.elementCount == previousCount
        else { return nil }
        return mine.elementsHeld(by: previous.value)
    }
}

/// `ForEach(0..<n)` — the overwhelmingly common growing collection, and the one
/// case this answers in O(1) rather than by comparing elements.
///
/// The lower bound must MATCH, not merely contain: a window that slides
/// (`n..<m` with `n` rising, a tailing log with a cap) has dropped rows, and a
/// maximum over a set that lost members may have come from one of them.
extension Range: PrefixExtending where Bound: Strideable, Bound.Stride: SignedInteger {
    @usableFromInline
    package func extends(_ previous: Any) -> Bool {
        guard let previous = previous as? Self else { return false }
        return previous.lowerBound == lowerBound && previous.upperBound <= upperBound
    }

    package func prefixMatches(_ previous: Any, count: Int) -> Bool {
        guard let previous = previous as? Self else { return false }
        return previous.lowerBound == lowerBound && elementCount >= count && previous.elementCount >= count
    }

    package func prefixSnapshot(count: Int) -> AnyEquatableBox? {
        guard elementCount >= count else { return nil }
        return AnyEquatableBox(self)
    }

    package func elementsHeld(by previous: Any) -> (leading: Int, trailing: Int) {
        guard let previous = previous as? Self else { return (0, 0) }
        let shared = clamped(to: previous)
        guard !shared.isEmpty else { return (0, 0) }
        if shared.lowerBound == lowerBound { return (shared.elementCount, 0) }
        return (0, shared.upperBound == upperBound ? shared.elementCount : 0)
    }

    package var elementCount: Int { Int(clamping: lowerBound.distance(to: upperBound)) }
}

/// The general case: a leading-element comparison, O(previous.count) — which is
/// a scan of `Equatable` elements against a scan that would BUILD AND MEASURE a
/// view per element, and the two are not close. The count test alone rejects
/// every collection that shrank, before an element is touched.
extension Array: PrefixExtending where Element: Equatable {
    @usableFromInline
    package func extends(_ previous: Any) -> Bool {
        guard let previous = previous as? Self, previous.count <= count else { return false }
        return prefix(previous.count).elementsEqual(previous)
    }

    package func prefixMatches(_ previous: Any, count: Int) -> Bool {
        guard let previous = previous as? Self, self.count >= count, previous.count >= count else { return false }
        return prefix(count).elementsEqual(previous.prefix(count))
    }

    package func prefixSnapshot(count: Int) -> AnyEquatableBox? {
        guard self.count >= count else { return nil }
        return AnyEquatableBox(Array(prefix(count)))
    }

    package func elementsHeld(by previous: Any) -> (leading: Int, trailing: Int) {
        (previous as? Self).map(commonEnds(with:)) ?? (0, 0)
    }

    package var elementCount: Int { count }
}

extension ContiguousArray: PrefixExtending where Element: Equatable {
    @usableFromInline
    package func extends(_ previous: Any) -> Bool {
        guard let previous = previous as? Self, previous.count <= count else { return false }
        return prefix(previous.count).elementsEqual(previous)
    }

    package func prefixMatches(_ previous: Any, count: Int) -> Bool {
        guard let previous = previous as? Self, self.count >= count, previous.count >= count else { return false }
        return prefix(count).elementsEqual(previous.prefix(count))
    }

    package func prefixSnapshot(count: Int) -> AnyEquatableBox? {
        guard self.count >= count else { return nil }
        return AnyEquatableBox(ContiguousArray(prefix(count)))
    }

    package func elementsHeld(by previous: Any) -> (leading: Int, trailing: Int) {
        (previous as? Self).map(commonEnds(with:)) ?? (0, 0)
    }

    package var elementCount: Int { count }
}
