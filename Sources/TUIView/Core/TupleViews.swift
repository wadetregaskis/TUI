//  🖥️ TUI — A Terminal UI framework for Swift
//  TupleViews.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

/// A view that contains multiple child views packed via a parameter pack.
///
/// `TupleView` replaces the previous `TupleView2` through `TupleView10`
/// types with a single generic struct using Swift Parameter Packs (SE-0393).
/// This removes the 10-child limit and eliminates ~400 lines of boilerplate.
///
/// `TupleView` is created automatically by `ViewBuilder` when multiple
/// views appear in a `@ViewBuilder` closure.
///
/// - Important: This is framework infrastructure. Created automatically by
///   `@ViewBuilder`. Do not instantiate directly.
nonisolated public struct TupleView<each V: View>: View {
    /// The packed child views.
    public let children: (repeat each V)

    /// Creates a tuple view from a parameter pack of child views.
    ///
    /// - Parameter children: The child views.
    init(_ children: repeat each V) {
        self.children = (repeat each children)
    }

    /// Creates a tuple view from a tuple of views — SwiftUI's spelling, where
    /// the tuple is the type's one generic parameter.
    ///
    /// - Parameter value: The child views, as a tuple.
    public init(_ value: (repeat each V)) {
        self.children = value
    }

    /// The child views, as a tuple — SwiftUI's name for ``children``.
    @MainActor public var value: (repeat each V) { children }

    @MainActor public var body: Never {
        fatalError("TupleView renders its children directly")
    }
}

// MARK: - Alignment Guides

@MainActor extension TupleView {
    /// Whether any element holds an explicit alignment guide: a stack whose
    /// content this is lays the elements out as its children, so a guide in
    /// any of them can be the stack's to report.
    public static var _providesAlignmentGuide: Bool {
        func holdsGuide<T: View>(_: T.Type) -> Bool { T._providesAlignmentGuide }
        var provides = false
        repeat provides = provides || holdsGuide((each V).self)
        return provides
    }

    /// Whether any element may state a spacing preference: a row whose
    /// content this is lays the elements out as its children, side by side.
    public static var _statesSpacingPreference: Bool {
        func states<T: View>(_: T.Type) -> Bool { T._statesSpacingPreference }
        var any = false
        repeat any = any || states((each V).self)
        return any
    }
}

// MARK: - Equatable Conformance

// A main-actor-isolated conformance (SE-0470), NOT the `@preconcurrency
// Equatable` every other view spells. Both run `==` on the main actor; the
// isolated one is also refused, statically, outside it, and everything here
// still compiles. The reason is a compiler bug: swift.org's Swift 6.2.4 is an
// assertions build, and SILGen aborts (`Assertion failed: (isPreconcurrency),
// function emitProtocolWitness`) on a `@preconcurrency` conformance of a type
// with a parameter pack, stored or not, when the witness for a synchronous
// requirement is actor-isolated, as the main-actor `==` is here. Xcode's 6.2.4
// compiles either spelling. See Tools/CompilerBugs/README.md, section 3.
extension TupleView: @MainActor Equatable where repeat each V: Equatable {
    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: TupleView, _ rhs: TupleView) -> Bool {
        func isEqual<T: Equatable>(_ left: T, _ right: T) -> Bool { left == right }
        var result = true
        repeat result = result && isEqual(each lhs.children, each rhs.children)
        return result
    }
}

// MARK: - TupleView Rendering + ChildInfoProvider

@MainActor extension TupleView: Renderable, ChildInfoProvider {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        FrameBuffer(verticallyStacking: childInfos(context: context).compactMap(\.buffer))
    }

    package func childInfos(context: RenderContext) -> [ChildInfo] {
        var infos: [ChildInfo] = []
        var slot = 0
        repeat Self.appendChildInfos(
            from: each children,
            into: &infos,
            slot: &slot,
            context: context
        )
        return infos
    }

    /// Appends one or more `ChildInfo` entries for `child`.
    ///
    /// When `child` is itself a `ChildInfoProvider` (a nested
    /// `TupleView`, a `Group`, a `Section`), its `childInfos` are
    /// spliced in so the surrounding container sees the children
    /// as individual siblings — rather than treating the whole
    /// provider as one opaque element.
    ///
    /// Note that `ForEach` is *not* a `ChildInfoProvider` — it
    /// implements only the two-pass `ChildViewProvider` — so any
    /// remaining consumer of this legacy single-pass path pushes
    /// a `ForEach` child through the universal `renderToBuffer`,
    /// where (body: Never, not Renderable) it silently yields an
    /// empty buffer. The stacks and `ZStack` all resolve children
    /// through `resolveChildViews` for exactly that reason; this
    /// path remains only for `List`/`Section` row extraction,
    /// which handles `ForEach` separately.
    ///
    /// A provider's children are made one identity step in, at the provider's
    /// STATIC `slot`, as ``childViews(context:)`` makes them — not at this
    /// tuple's own identity. Made at the tuple's own, as they were, their
    /// indices started again at 0 beside the tuple's own children, so the first
    /// views of an `if` met the first views of the tuple: `Button("A"); Button("B"); if c { Button("D");
    /// Button("E") }`, drawn whole, put D on A's identity and E on B's — one
    /// `@State` box each, and in a menu one row each, so choosing A ran D
    /// (bonsai's feedback, Milestone 2 item 1, a table's selection menu, whose
    /// items are drawn whole behind an `AnyView`). The cast below is what
    /// reaches an `if`'s views: Swift's `as?` looks through an `Optional`.
    @MainActor
    private static func appendChildInfos<C: View>(
        from child: C,
        into infos: inout [ChildInfo],
        slot: inout Int,
        context: RenderContext
    ) {
        defer { slot += 1 }
        if let provider = child as? ChildInfoProvider {
            infos.append(
                contentsOf: provider.childInfos(context: context.withChildIdentity(erasedType: C.self, index: slot)))
        } else {
            // At its STATIC slot too, not the count of infos before it: an `if`
            // or a loop before it adds as many as it holds, so `Text("a"); if c
            // { X(); Y() }; Counter()` drawn whole put the counter at index 2 or
            // 3 by `c`, a new identity on every flip, its `@State` and focus id
            // gone (VIEWS-11), where SwiftUI keeps them (measured on macOS
            // 15.8.3, `Tools/SwiftUIProbes/AnyView type swap (H-08)/anyview.out`).
            // A provider's children are a step further in, so the two never meet.
            infos.append(
                makeChildInfo(
                    for: child,
                    context: context.withChildIdentity(
                        type: type(of: child), index: slot)
                )
            )
        }
    }
}

// MARK: - TupleView Two-Pass Layout Support

@MainActor extension TupleView: ChildViewProvider {
    package func childViews(context: RenderContext) -> [ChildView] {
        var views: [ChildView] = []
        var slot = 0
        repeat Self.appendChildViews(
            from: each children,
            into: &views,
            slot: &slot,
            context: context
        )
        return views
    }

    /// Appends one or more `ChildView` entries for `child`. See
    /// the matching note on `appendChildInfos` — this exists for
    /// the same reason on the two-pass layout side.
    ///
    /// `slot` is the element's STATIC position in the tuple — one per pack
    /// element regardless of how many children it flattens to — which is what
    /// namespaces keyed rows spliced from sibling providers. See
    /// `ChildView.spliced(fromSlot:under:branched:)`.
    @MainActor
    private static func appendChildViews<C: View>(
        from child: C,
        into views: inout [ChildView],
        slot: inout Int,
        context: RenderContext
    ) {
        defer { slot += 1 }
        // An `AnyView` around one view is a provider that is one child in every
        // context: handed over here as the plain view it was before it was a
        // provider, without the step below (`AnyView.erasesOneView(_:)`).
        guard let provider = child as? ChildViewProvider, !AnyView.erasesOneView(child) else {
            // A view of the app's own whose body is several views is those
            // views (`compositeMembers(of:context:)`), resolved at the identity
            // it would have drawn at; any other view is one child, at the
            // STATIC position, not the flattened one — see below.
            if C._handsOverChildren {
                let scope = context.withChildIdentity(erasedType: C.self, index: slot)
                if let members = compositeMembers(of: child, context: scope) {
                    // Spliced from this slot as a provider's children are, so
                    // a keyed row among them says which slot it came from
                    // (`ChildView.spliceSlot`) and is placed with that slot's
                    // loops. Every member is pinned already, so its identity
                    // stays where it was resolved.
                    for member in members {
                        views.append(member.spliced(fromSlot: slot, under: scope.identity, branched: false))
                    }
                    return
                }
            }
            views.append(ChildView(child, childIndex: slot))
            return
        }
        // A provider gets an identity step of its OWN, at its static slot,
        // and its children are indexed WITHIN it — `/ForEach.0/Text[2]`,
        // not `/Text.2`.
        //
        // What that buys is the thing the flattened index could not give:
        // a sibling's identity no longer depends on how many children the
        // providers before it happened to produce. Keyed rows were already
        // safe (`"\(slot)#\(key)"` is namespaced by the static slot and
        // stable across insertions), but everything positional took
        // `views.count`, so adding one row to a `ForEach` moved the
        // `Button` after it from `/Button.3` to `/Button.4` — a different
        // identity, which means a reset `@State`, a new focus id, a
        // re-fired `onAppear` and a dropped buffer. A form under a list
        // lost what you had typed into it when the list grew.
        //
        // Indexing within the provider is also what makes the static slot
        // usable below. The two namespaces have to be disjoint: with the
        // children still flattened, giving the direct child its slot would
        // have aliased it onto one of them — `VStack { Group { Counter();
        // Counter() }; Counter() }` puts the last at slot 1 and the Group's
        // second child at index 1, same type, same parent, one `@State`
        // box between them.
        //
        // What a nested provider's level already worked out is KEPT, not
        // replaced by this one. Only that level knew what told its
        // children apart — an inner tuple slot, an inner provider's step, a
        // branch — and nothing handed up to this level can rebuild it. This
        // used to re-address everything from its own slot, on the belief
        // that each level re-enumerates its children 0..<n; it does not (a
        // positional child keeps its INNER index, below), so two levels
        // down distinct children met: `Group { if a { Counter() }; if b {
        // Counter() } }` beside a sibling put both counters on one
        // `@State` box, and `Group { ForEach(0..<2); ForEach(0..<2) }` put
        // both loops' rows on the same two identities, so the row memo drew
        // the first loop twice. See `ChildView.spliced(fromSlot:under:branched:)`.
        //
        // The provider builds its children in its OWN scope, not the
        // stack's. It has to: `Optional.childViews` asks the departure
        // store whether anything is still leaving `directlyUnder:
        // context.identity`, and the answer has to be asked at the address
        // the present view actually rendered at — which is now under this
        // step, not beside it. Handing it the stack's context instead makes
        // every removal transition inside an `if` stop playing.
        var providerContext = context.withChildIdentity(erasedType: C.self, index: slot)
        // A provider that stays whole here (`ChildViewProvider/staysWhole(in:)`
        // — a `Section` in a `List`) is one child, addressed as any other
        // view is. Asked in its own step, where its children would have
        // resolved: a pinned stack's own section is one sibling step down.
        if provider.staysWhole(in: providerContext) {
            views.append(ChildView(child, childIndex: slot))
            return
        }
        // An `if`/`else` offers one branch or the other from the same slot,
        // and the two must not share an identity — see
        // `ChildViewProvider/identityBranchLabel`. The same step
        // `ConditionalView.renderToBuffer` applies, so the flattened path
        // and the whole-view path agree on where a branch's children live.
        let branch = provider.identityBranchLabel
        if let branch {
            noteConditionalArm(branch, in: providerContext)
            providerContext = providerContext.withBranchIdentity(branch)
        } else if provider.childViewsAreWorthMemoising, let cache = context.renderCache {
            if let valueHash = viewValueHash(child, plans: cache.valueHashPlans) {
                let identityHash = RenderCache.ChildViewsKey.saltedIdentityHash(
                    for: providerContext.identity, sectionWholeness: context.sectionWholeness, spliced: true)
                let key = RenderCache.ChildViewsKey(
                    identityHash: identityHash, viewType: ObjectIdentifier(C.self), valueHash: valueHash)
                if let remembered = cache.lookupChildViews(key: key) {
                    views.append(contentsOf: remembered)
                    return
                }
                let spliced = provider.childViews(context: providerContext).map {
                    $0.spliced(fromSlot: slot, under: providerContext.identity, branched: false)
                        .resolvingIdentity(under: context.identity)
                }
                cache.storeChildViews(key: key, children: spliced, resolvedFrom: child)
                views.append(contentsOf: spliced)
                return
            }
            cache.noteChildViewsMemoBypass()
        }
        for entry in provider.childViews(context: providerContext) {
            // A KEYED row needs none of this and must not pay for it.
            // `"\(slot)#\(key)"` is already unique across sibling
            // providers and already follows its element across
            // insertions, so it was never the half that broke — and it
            // is the hot half. Putting `ForEach` rows under an extra
            // identity step deepened every chain in the tree that
            // matters most, and identity chains are hashed and walked
            // on the measure and state paths: it measured **menus
            // +6.2%**, against +2.6% once the rows were left where they
            // were. That is the row nothing below has namespaced and no
            // branch separates, here or one provider further in (`Group {
            // if … else … }`, whose conditional marked its rows). A row with
            // either takes the step, since a flat key can carry neither, and
            // only nested shapes make one.
            //
            // A POSITIONAL child is the half that broke, and it keeps
            // the index the level below already gave it — its static
            // slot there — rather than taking the enumeration position
            // here. Re-indexing to the enumeration would reintroduce
            // the bug one level down: in `Group { ForEach(rows); Text }`
            // the `Text` would count the rows before it and move every
            // time the collection grew.
            views.append(
                entry.spliced(
                    fromSlot: slot, under: providerContext.identity, branched: branch != nil))
        }
    }
}
