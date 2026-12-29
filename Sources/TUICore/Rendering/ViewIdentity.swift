//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewIdentity.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - View Identity

/// A stable identifier for a view based on its **structural position** in the
/// view tree.
///
/// `ViewIdentity` lets `StateStorage` persist `@State` across render passes and
/// keys the `RenderCache` memos. Each view's identity is the path of type
/// names and child indices from the root to the view.
///
/// ## Representation
///
/// The identity is stored as a **parent-linked chain of nodes** (see
/// `IdentityNode`), one node per descent — a node holds its view's *type*
/// (an 8-byte metatype) and child index, not a string. The human-readable
/// path (`"ContentView/VStack.1/Menu"`) is rendered **on demand** by
/// ``path``, so descending the tree — which happens hundreds of times per
/// frame across the measure and render passes — never materialises or copies a
/// path string. Equality and hashing walk / fold the structural chain
/// (`ObjectIdentifier`-cheap), so `StateStorage` / `RenderCache` lookups don't
/// touch the path either.
///
/// Profiling motivated this: on the `nested` harness tree the old flat-`String`
/// path allocated ~400 KB of path strings per frame (each descent copied the
/// growing parent path, dominated by long demangled generic type names), about
/// the measured 6% of render CPU in `withChildIdentity`.
///
/// ## Construction
///
/// - ``init(rootType:)`` — the structural render root (renders its bare type
///   name, e.g. `"ContentView"`).
/// - ``child(type:index:)`` / ``child(type:)`` / ``branch(_:)`` — structural
///   descents (container child, composite body, conditional branch).
/// - ``init(path:)`` — a **raw string** identity. Retained for the empty-root
///   default and for tests; it renders as its literal string and compares by
///   it. Production builds identities structurally; structural children of a
///   raw root compose correctly because the raw string is simply the path
///   prefix. (Two identities with the same rendered `path` but different
///   construction — a structural root vs. a raw one — are *not* equal; this
///   never arises in practice, where a render tree is uniformly structural or
///   uniformly raw.)
///
/// ## Stability
///
/// The identity is **stable across render passes** as long as the tree
/// structure does not change. If a `ConditionalView` switches branches, the
/// old branch's state is invalidated (see ``isAncestor(of:)``).
///
/// `@usableFromInline`: TUIFoundation's `@inlinable` `FocusRegistration.register`
/// and `RenderContext.publishingContainerSize(_:noting:)` reach it.
@usableFromInline package struct ViewIdentity: Hashable, Sendable, CustomStringConvertible {
    /// The structural node chain. The public face is ``path`` (rendered on
    /// demand) plus the `Hashable` / `Equatable` / ``isAncestor(of:)`` API.
    let node: IdentityNode

    /// Creates a root identity for the given view type.
    ///
    /// - Parameter type: The type of the root view.
    package init<V>(rootType type: V.Type) {
        self.node = IdentityNode(parent: nil, step: .typed(type, index: nil))
    }

    /// Creates an identity from a raw path string.
    ///
    /// Used for the empty-root default and by tests; production identities are
    /// built structurally (``init(rootType:)`` + ``child(type:index:)`` /
    /// ``branch(_:)``) so that descents don't allocate the path. A raw identity
    /// renders as its string and compares by it.
    ///
    /// - Parameter path: The full identity path.
    package init(path: String) {
        self.node = IdentityNode(parent: nil, step: .raw(path))
    }

    init(node: IdentityNode) { self.node = node }

    /// The structural path from root to this view, rendered on demand.
    ///
    /// Format: `"TypeA/TypeB.childIndex/TypeC"`. Computed from the node chain —
    /// not stored — so descents pay nothing; only focus-ID generation and
    /// debug logging materialise it.
    package var path: String { node.renderPath() }

    @usableFromInline package var description: String { path }

    @usableFromInline package static func == (lhs: Self, rhs: Self) -> Bool {
        IdentityNode.structurallyEqual(lhs.node, rhs.node)
    }

    @usableFromInline package func hash(into hasher: inout Hasher) {
        hasher.combine(node.cachedHash)
    }
}

// MARK: - Public API

extension ViewIdentity {
    /// Returns a child identity by appending a type name and child index.
    ///
    /// Used by container views (`TupleView`, `ViewArray`) to assign
    /// identities to their children.
    ///
    /// - Parameters:
    ///   - type: The child view's type.
    ///   - index: The child's position within the container.
    /// - Returns: A new `ViewIdentity` for the child.
    package func child<V>(type: V.Type, index: Int) -> ViewIdentity {
        ViewIdentity(node: node.appending(.typed(type, index: index)))
    }

    /// Type-erased form of ``child(type:index:)`` for when the child's type is
    /// only known dynamically (e.g. a `ChildView` that stores `any View`). The
    /// node keys on the same `ObjectIdentifier`, so the identity is byte-for-byte
    /// the same as the generic form for the same concrete type.
    package func child(erasedType type: Any.Type, index: Int) -> ViewIdentity {
        ViewIdentity(node: node.appending(.typed(type, index: index)))
    }

    /// Returns a child identity by appending a type name without an index.
    ///
    /// Used when traversing into a composite view's `body` where there
    /// is exactly one child (no sibling disambiguation needed).
    ///
    /// - Parameter type: The child view's type.
    /// - Returns: A new `ViewIdentity` for the child.
    package func child<V>(type: V.Type) -> ViewIdentity {
        ViewIdentity(node: node.appending(.typed(type, index: nil)))
    }

    /// Returns a child identity by appending a type name and a stable string
    /// key — the id-keyed sibling of ``child(erasedType:index:)``.
    ///
    /// Used by `ForEach` so each row's identity follows its element's `id`
    /// rather than its position: reordering, inserting or removing elements
    /// then moves each row's `@State` / focus / lifecycle with the element,
    /// as SwiftUI's `ForEach` identity contract requires. (Positional
    /// identity handed every row its *neighbour's* state on reorder.)
    ///
    /// - Parameters:
    ///   - type: The row content's type.
    ///   - key: A stable, per-sibling-unique key (the element id's string
    ///     form). Duplicate ids collapse onto one identity and alias state —
    ///     the same app bug it is in SwiftUI.
    /// - Returns: A new `ViewIdentity` for the keyed child.
    package func child(erasedType type: Any.Type, key: String) -> ViewIdentity {
        ViewIdentity(node: node.appending(.keyed(type, key: key)))
    }

    /// Returns a child identity by appending a branch label.
    ///
    /// Used by ``ConditionalView`` to distinguish between the
    /// `true` and `false` branches of an `if-else`.
    ///
    /// - Parameter label: The branch label (`"true"` or `"false"`).
    /// - Returns: A new `ViewIdentity` for the branch.
    package func branch(_ label: String) -> ViewIdentity {
        ViewIdentity(node: node.appending(.branch(label)))
    }

    // The routing answer of "Locating things without drawing them" §5a.
    /// The identity-chain step directly below `ancestor` on this identity's
    /// chain, by which a container routes without drawing: one at depth *d*
    /// holding a target's identity reads step *d+1* and knows which child
    /// leads there, in O(depth), with nothing measured or drawn.
    ///
    /// Returns `nil` when `ancestor` is not on this chain (the target is
    /// `notMine`) or when the step below is a conditional branch (containers
    /// address children by index or key, never by branch).
    ///
    /// Raw-ROOTED chains work: at runtime a container's identity and its
    /// descendants' share one chain (the child steps are structural whatever
    /// the root is), so the climb-and-compare is exact. Two *independently
    /// built* raw identities ("A/B" vs "A/B/C" as single opaque nodes) have
    /// no shared steps to climb and correctly answer `nil` — unlike
    /// `isAncestor(of:)`, this never falls back to string comparison, because
    /// an opaque path holds no index/key payload to route by.
    ///
    /// - Parameter ancestor: The identity of the routing container.
    /// - Returns: The index or key of the ancestor's immediate child on the
    ///   way to this identity.
    package func childStep(below ancestor: ViewIdentity) -> ChildStep? {
        let ancestorDepth = ancestor.node.depth
        guard node.depth > ancestorDepth else { return nil }

        // Climb to depth ancestorDepth+1, remembering the node one below.
        var below = node
        var cursor: IdentityNode? = node
        while let n = cursor, n.depth > ancestorDepth {
            below = n
            cursor = n.parent
        }
        guard let candidate = cursor, IdentityNode.structurallyEqual(candidate, ancestor.node)
        else { return nil }

        switch below.step {
        case .typed(_, let index): return ChildStep(index: index, key: nil)
        case .keyed(_, let key): return ChildStep(index: nil, key: key)
        case .branch, .raw: return nil
        }
    }

    /// Whether this identity descends from `ancestor` through single-child
    /// steps only — typed steps with no sibling index, or conditional
    /// branches — i.e. no multi-child container (no indexed or keyed step)
    /// sits between them.
    ///
    /// This is how a windowed stack decides it is the *direct* content of a
    /// ScrollView and may consume its published window: a stack that is one
    /// sibling among several is NOT at the scroll origin, and windowing
    /// against the scroll offsets there would blank the wrong rows.
    ///
    /// - Parameter ancestor: The candidate origin.
    /// - Returns: `true` when every step from `ancestor` down to this
    ///   identity is a single-child descent.
    package func isDirectDescent(from ancestor: ViewIdentity) -> Bool {
        guard let candidate = singleChildAncestor(atDepth: ancestor.node.depth) else { return false }
        return IdentityNode.structurallyEqual(candidate, ancestor.node)
    }

    /// Whether this identity descends from `ancestor` through single-child
    /// steps only (``isDirectDescent(from:)``), none of them into a view of a
    /// type `isContainer` picks out.
    ///
    /// A container of ONE view takes no sibling step to it, so the steps'
    /// shape alone cannot tell a stack round a view from the view's own body.
    /// The types can. Neither end is asked about: only the views between.
    package func isDirectDescent(
        from ancestor: ViewIdentity, withoutEntering isContainer: (Any.Type) -> Bool
    ) -> Bool {
        guard isDirectDescent(from: ancestor) else { return false }
        var cursor = node.parent
        while let step = cursor, step.depth > ancestor.node.depth {
            if case .typed(let type, _) = step.step, isContainer(type) { return false }
            cursor = step.parent
        }
        return true
    }

    /// Whether the view here is all there is of the view at `ancestor`, but
    /// for modifiers round it and views whose body it is: no step between
    /// them is to a second child or a keyed one, or into a view of a type
    /// `isContainer` picks out.
    ///
    /// Not ``isDirectDescent(from:withoutEntering:)``, which stops at every
    /// indexed step: a border, a sheet and most modifiers with state of their
    /// own draw their one view as a first child, so it is the types that tell
    /// one of those from a stack. And this identity's own last step is asked
    /// about: a modifier on the one view in a stack takes no step of its own,
    /// so its identity ends in the stack's.
    package func isWholeContent(of ancestor: ViewIdentity, withoutEntering isContainer: (Any.Type) -> Bool) -> Bool {
        guard node.depth >= ancestor.node.depth else { return false }
        var cursor = node
        while cursor.depth > ancestor.node.depth {
            switch cursor.step {
            case .typed(let type, let index):
                guard (index ?? 0) == 0, !isContainer(type) else { return false }
            case .branch:
                break
            case .keyed, .raw:
                return false
            }
            guard let parent = cursor.parent else { return false }
            cursor = parent
        }
        return IdentityNode.structurallyEqual(cursor, ancestor.node)
    }

    /// ``isDirectDescent(from:)`` for an ancestor known only by its DEPTH:
    /// whether every step from that depth down to this identity is a
    /// single-child descent.
    ///
    /// The lineage is not compared, so this is sound only where the caller
    /// knows the identity at `ancestorDepth` on this chain IS the ancestor it
    /// means — a scroll view's content origin, carried down its content's own
    /// contexts (`RenderContext.scrollContentOriginDepth`), say. It is what
    /// lets that origin travel as two bytes rather than as an identity.
    package func isDirectDescent(fromDepth ancestorDepth: Int) -> Bool {
        singleChildAncestor(atDepth: ancestorDepth) != nil
    }

    /// How many SIBLING steps — indexed or keyed descents, each a child among
    /// others — lie between the identity at `ancestorDepth` on this chain and
    /// this one, or `nil` when this identity is shallower than that.
    ///
    /// Single-child steps (a view's body, a modifier's content) and
    /// conditional branches are not counted. So one is "a child of the
    /// container at `ancestorDepth`, however wrapped": a lazy stack's section
    /// is pinned only when it is the stack's own, written in its content or
    /// produced by a `ForEach` there, and not when it sits inside one of the
    /// stack's rows. Like ``isDirectDescent(fromDepth:)``, the lineage is not
    /// compared: the caller knows which identity sits at that depth.
    package func siblingSteps(belowDepth ancestorDepth: Int) -> Int? {
        guard node.depth >= ancestorDepth else { return nil }
        var count = 0
        var cursor: IdentityNode? = node
        while let n = cursor, n.depth > ancestorDepth {
            switch n.step {
            case .typed(_, let index):
                if index != nil { count += 1 }
            case .branch:
                break
            case .keyed, .raw:
                count += 1
            }
            cursor = n.parent
        }
        return count
    }

    // SCROLL-FIT's pulled consumers (`PullConsumers`) are such a set.
    /// The highest identity this one descends from by single-child steps
    /// alone: itself, or the nearest ancestor reached by a sibling step — an
    /// indexed or keyed descent, a child among others — or the root.
    ///
    /// So every identity ``isDirectDescent(from:)`` holds for lies on the chain
    /// from this down to the identity it is asked of, and "is `X` a direct
    /// descent of a container's child `C`" is, for a child reached by a
    /// sibling step, `X.singleChildRoot == C`: one comparison, which a set
    /// keyed by roots answers for many `X` at once (`PullConsumers`).
    package var singleChildRoot: ViewIdentity {
        var cursor = node
        while let parent = cursor.parent {
            switch cursor.step {
            case .typed(_, let index):
                guard index == nil else { return ViewIdentity(node: cursor) }
            case .branch:
                break
            case .keyed, .raw:
                return ViewIdentity(node: cursor)
            }
            cursor = parent
        }
        return ViewIdentity(node: cursor)
    }

    /// Whether this identity's own step is a conditional's branch: the view
    /// an `if`/`else` holds, one of two, never beside another.
    package var isBranchStep: Bool {
        if case .branch = node.step { return true }
        return false
    }

    /// Whether this identity's own step is a sibling step: an indexed or keyed
    /// descent, a child among others (see ``singleChildRoot``).
    package var isSiblingStep: Bool {
        switch node.step {
        case .typed(_, let index): index != nil
        case .branch: false
        case .keyed, .raw: true
        }
    }

    /// The node at `ancestorDepth` on this chain, when every step below it
    /// down to this identity is a single-child descent; else `nil`.
    private func singleChildAncestor(atDepth ancestorDepth: Int) -> IdentityNode? {
        guard node.depth >= ancestorDepth else { return nil }

        var cursor: IdentityNode? = node
        while let n = cursor, n.depth > ancestorDepth {
            switch n.step {
            case .typed(_, let index):
                guard index == nil else { return nil }
            case .branch:
                break
            case .keyed, .raw:
                return nil
            }
            cursor = n.parent
        }
        return cursor
    }

    /// One routing step below a container on a target's identity chain:
    /// which child (by position or `ForEach` key) leads toward the target.
    package struct ChildStep: Sendable, Equatable {
        /// The child's positional index, when the step is positional
        /// (`nil` for a composite body's single, unindexed child too).
        package let index: Int?
        /// The child's stable `ForEach` key, when the step is keyed.
        package let key: String?
    }

    /// The view type this identity's last structural step names, or `nil` when
    /// the step names no type (a conditional branch label, a raw path).
    ///
    /// With ``parent`` this is enough to ask "is this the slot a child of that
    /// type would occupy?" without knowing which index it landed on — the
    /// question a flattening container has when a child has become `nil` and
    /// only the child's *type* is still statically known.
    package var leafType: Any.Type? {
        switch node.step {
        case .typed(let type, _): return type
        case .keyed(let type, _): return type
        case .branch, .raw: return nil
        }
    }

    /// How many steps below the root this identity is; the root is 0.
    package var depth: Int { node.depth }

    /// Whether this identity's root is a raw path string (``init(path:)``):
    /// such identities have no chain to climb — ancestry is a string prefix,
    /// and only ``isAncestor(of:)`` can answer it.
    package var isRawRooted: Bool { node.rootIsRaw }

    /// The structural hash — what ``hash(into:)`` combines — exposed so a
    /// caller holding many identities can index them by it (see
    /// `RetainedSubtreeIndex`) and confirm with `==` only on a hit.
    package var structuralHash: Int { node.cachedHash }

    /// The identity one structural step up, or `nil` at the root.
    ///
    /// Answers "was this registered directly under that container?" without
    /// rendering either path — the question a container asks when it has to
    /// decide whether something it no longer contains is still on its way out.
    /// A raw-rooted identity (``init(path:)``) has no structure to climb and
    /// returns `nil`.
    package var parent: ViewIdentity? {
        guard let parentNode = node.parent else { return nil }
        return ViewIdentity(node: parentNode)
    }

    /// Whether `descendant` sits anywhere below this identity in the view
    /// tree — at any depth, not merely as a direct child (``parent``).
    ///
    /// The containment test the windowing containers rely on: a `ScrollView`
    /// or `List` that has rendered only part of its content asks it to decide
    /// whether a `@State` box or a cache entry belongs to a subtree it is
    /// still responsible for, and so must survive the pass's prune (see
    /// `StateStorage.retainSubtree(_:)`).
    ///
    /// Structural chains are compared step by step, so a name that merely
    /// *starts with* another's text is not mistaken for a descendant.
    /// Raw-rooted identities (``init(path:)``) carry their path as opaque
    /// string data with no structure to climb, so those fall back to a
    /// prefix comparison that respects the path's `/` and `#` boundaries.
    ///
    /// - Parameter descendant: The identity to test for containment.
    /// - Returns: `true` when `descendant` is below this one. An identity is
    ///   **not** its own ancestor.
    package func isAncestor(of descendant: ViewIdentity) -> Bool {
        // Raw-rooted identities carry their path as opaque string data; only the
        // string-prefix comparison can see their component boundaries.
        guard !node.rootIsRaw, !descendant.node.rootIsRaw else {
            let prefix = path
            let candidate = descendant.path
            return candidate.hasPrefix(prefix + "/") || candidate.hasPrefix(prefix + "#")
        }

        let ancestorDepth = node.depth
        // A node is its ancestor's *strict* descendant only if it sits deeper in
        // the chain. Equal-or-shallower can't be a strict descendant.
        guard descendant.node.depth > ancestorDepth else { return false }

        // Climb the descendant's chain up to the ancestor's depth.
        var cursor: IdentityNode? = descendant.node
        while let n = cursor, n.depth > ancestorDepth {
            cursor = n.parent
        }
        guard let candidate = cursor else { return false }

        // `candidate` is the descendant's ancestor at exactly `ancestorDepth`.
        // It must structurally equal `self`'s node for `self` to be an ancestor.
        return IdentityNode.structurallyEqual(candidate, node)
    }
}

// MARK: - Structural Node

/// One link in a `ViewIdentity`'s parent-linked chain.
///
/// Immutable and `Sendable`. A node stores its view's type (an 8-byte
/// metatype, not a name string) plus its child index, a back-pointer to its
/// parent, its depth, and a precomputed structural hash. The readable path is
/// rendered on demand from the chain (``renderPath()``); equality and hashing
/// use the chain directly.
final class IdentityNode: Sendable {
    /// One structural step.
    enum Step: Sendable {
        /// A typed descent: the view's type, and its child index when it has
        /// siblings (`nil` for a composite body's single child).
        case typed(Any.Type, index: Int?)
        /// A conditional branch (`ConditionalView`): the branch label.
        case branch(String)
        /// A typed descent disambiguated by a stable string key instead of a
        /// positional index — `ForEach` rows keyed by their element's `id`.
        case keyed(Any.Type, key: String)
        /// A raw, pre-rendered path string — the root of a non-structural
        /// identity (`ViewIdentity/init(path:)`). Only ever a chain's root.
        case raw(String)
    }

    let parent: IdentityNode?
    let step: Step
    let depth: Int
    /// Structural hash, `combine(parent.cachedHash, step)`, computed once.
    /// Feeds `ViewIdentity/hash(into:)` and fast-rejects unequal nodes in
    /// ``structurallyEqual(_:_:)`` — so keying a `StateStorage` / `RenderCache`
    /// dictionary never walks or renders the path.
    let cachedHash: Int

    /// Chains deeper than this stop growing (``appending(_:)`` returns the same
    /// node) instead of allocating without bound — graceful degradation for a
    /// pathological tree. 2^16 is far past any real UI, and a tree that deep
    /// would be unusably slow to render regardless.
    static let maxDepth = 1 << 16

    init(parent: IdentityNode?, step: Step) {
        self.parent = parent
        if let parent {
            self.rootIsRaw = parent.rootIsRaw
        } else if case .raw = step {
            self.rootIsRaw = true
        } else {
            self.rootIsRaw = false
        }
        self.step = step
        self.depth = (parent?.depth ?? -1) + 1
        var acc = HashFold.mix(HashFold.seed, UInt64(bitPattern: Int64(parent?.cachedHash ?? 0)))
        switch step {
        case .typed(let type, let index):
            acc = HashFold.mix(acc, 0)
            acc = HashFold.mix(acc, UInt64(UInt(bitPattern: ObjectIdentifier(type))))
            if let index {
                acc = HashFold.mix(HashFold.mix(acc, 1), UInt64(bitPattern: Int64(index)))
            } else {
                acc = HashFold.mix(acc, 0)
            }
        case .branch(let label):
            acc = HashFold.mix(acc, 1)
            var hasher = Hasher()
            hasher.combine(label)
            acc = HashFold.mix(acc, UInt64(bitPattern: Int64(hasher.finalize())))
        case .raw(let raw):
            acc = HashFold.mix(acc, 2)
            var hasher = Hasher()
            hasher.combine(raw)
            acc = HashFold.mix(acc, UInt64(bitPattern: Int64(hasher.finalize())))
        case .keyed(let type, let key):
            acc = HashFold.mix(acc, 3)
            acc = HashFold.mix(acc, UInt64(UInt(bitPattern: ObjectIdentifier(type))))
            var hasher = Hasher()
            hasher.combine(key)
            acc = HashFold.mix(acc, UInt64(bitPattern: Int64(hasher.finalize())))
        }
        self.cachedHash = HashFold.finalize(acc)
    }

    /// Returns a child node, or `self` once ``maxDepth`` is reached (cap).
    func appending(_ step: Step) -> IdentityNode {
        guard depth < Self.maxDepth else { return self }
        return IdentityNode(parent: self, step: step)
    }

    /// Whether this chain is rooted in a `.raw` (opaque-string) node.
    ///
    /// A `.raw` step is only ever a chain's *root* (see ``Step/raw(_:)``), so the
    /// answer is fixed by walking to the root once. `ViewIdentity/isAncestor(of:)`
    /// uses this to decide between the structural walk (structural chains) and the
    /// string-prefix fall-back (raw chains, whose `/` / `#` boundaries live inside
    /// the opaque string).
    /// Whether the chain's root is a raw path string. Stored at creation —
    /// the root never changes — because `isAncestor(of:)` asks it of both
    /// sides on every call, and walking to the root each time was 2.5% of a
    /// live frame on its own (`clearAffected` and `isRetained` ask
    /// `isAncestor` of every cached entry, every frame).
    let rootIsRaw: Bool

    /// Renders the readable `"TypeA/TypeB.1/TypeC"` path. Iterative (root→leaf)
    /// so even a maximally deep chain cannot overflow the stack. A typed root
    /// (no parent) renders its bare name; deeper typed steps prepend `/`. A
    /// generic type's arguments are written as a digest (``ViewIdentity/cachedTypeName(_:)``):
    /// `"VStack<1c0e…>/Button<77ab…>.0"`.
    func renderPath() -> String {
        var chain: [IdentityNode] = []
        var cursor: IdentityNode? = self
        while let node = cursor {
            chain.append(node)
            cursor = node.parent
        }

        var result = ""
        for node in chain.reversed() {
            switch node.step {
            case .raw(let raw):
                result += raw
            case .typed(let type, let index):
                if node.parent == nil {
                    result += ViewIdentity.cachedTypeName(type)
                } else {
                    result += "/" + ViewIdentity.cachedTypeName(type)
                    if let index { result += ".\(index)" }
                }
            case .branch(let label):
                result += "#" + label
            case .keyed(let type, let key):
                if node.parent == nil {
                    result += ViewIdentity.cachedTypeName(type)
                } else {
                    result += "/" + ViewIdentity.cachedTypeName(type)
                }
                result += "[\(key)]"
            }
        }
        return result
    }

    private static func stepsEqual(_ lhs: Step, _ rhs: Step) -> Bool {
        switch (lhs, rhs) {
        case let (.typed(lt, li), .typed(rt, ri)):
            return ObjectIdentifier(lt) == ObjectIdentifier(rt) && li == ri
        case let (.branch(ll), .branch(rl)):
            return ll == rl
        case let (.raw(lr), .raw(rr)):
            return lr == rr
        case let (.keyed(lt, lk), .keyed(rt, rk)):
            return ObjectIdentifier(lt) == ObjectIdentifier(rt) && lk == rk
        default:
            return false
        }
    }

    // `unowned(unsafe)` cursors were tried on 2026-10-17.
    /// Structural equality: the chains match step-for-step. `cachedHash`
    /// fast-rejects (equal structure ⇒ equal hash, so unequal hashes ⇒ unequal
    /// without walking); a hash collision falls through to the full walk, so
    /// equality is exact — no `@State` aliasing.
    ///
    /// Both cursors are unretained: `lhs` and `rhs` are held for the call and
    /// each node holds its parent, so every node the walk passes outlives it,
    /// and strong cursors retained and released each one. Inside
    /// `_withUnsafeGuaranteedRef` a node is borrowed, so the load of its
    /// `let parent` is a borrow too. (`unowned(unsafe)` cursors still retain
    /// on every load of `parent`, and measured slower.)
    static func structurallyEqual(_ lhs: IdentityNode, _ rhs: IdentityNode) -> Bool {
        var x = unsafe Unmanaged.passUnretained(lhs)
        var y = unsafe Unmanaged.passUnretained(rhs)
        while true {
            // A verdict, or `nil` to compare the parents. Equal depths make the
            // two parents both present or both absent.
            let verdict: Bool? = unsafe x._withUnsafeGuaranteedRef { xn in
                unsafe y._withUnsafeGuaranteedRef { yn in
                    if xn === yn { return true }
                    if xn.cachedHash != yn.cachedHash || xn.depth != yn.depth { return false }
                    guard stepsEqual(xn.step, yn.step) else { return false }
                    return xn.parent == nil ? yn.parent == nil : nil
                }
            }
            if let verdict { return verdict }
            guard let xParent = unsafe x._withUnsafeGuaranteedRef({ node in
                    unsafe node.parent.map { unsafe Unmanaged.passUnretained($0) }
                }),
                let yParent = unsafe y._withUnsafeGuaranteedRef({ node in
                    unsafe node.parent.map { unsafe Unmanaged.passUnretained($0) }
                })
            else { return false }
            unsafe x = xParent
            unsafe y = yParent
        }
    }
}

// MARK: - Type-name memo

extension ViewIdentity {
    /// Process-wide memo of each view type's name in a rendered path
    /// (``cachedTypeName(_:)``), keyed by the type's `ObjectIdentifier`.
    ///
    /// Rendering a `ViewIdentity` path stringifies each segment's type name, and
    /// `String(describing:)` on a metatype demangles the runtime type name — a
    /// runtime call that allocates. The set of view types is fixed at compile
    /// time, so the first render per type pays the demangle and every later one is
    /// a dictionary lookup.
    ///
    /// ## Lifecycle
    ///
    /// Never flushed — a permanent memo, not an invalidating cache, and it needs
    /// no eviction:
    ///
    /// - **Entries can't go stale.** The value (`String(describing: T)`) is a pure
    ///   function of the type, fixed for the life of the process. And the key
    ///   (`ObjectIdentifier(T.self)` — the type-metadata pointer) is stable and
    ///   unique process-wide: unlike `ObjectIdentifier` of a class *instance*
    ///   (whose address can be freed and reused), the Swift runtime never
    ///   deallocates *type* metadata, so two types can't collide on a key and a
    ///   type's key never changes. (The only way to reuse a type-metadata address
    ///   is unloading a dynamic image via `dlclose`, which this library never
    ///   does.)
    /// - **It's bounded.** One entry per distinct concrete view type whose
    ///   identity is rendered — a set fixed at compile time (Swift has no runtime
    ///   type creation; generics are specialised during the build) — so it reaches
    ///   steady state and stops growing.
    ///
    /// Contrast `RenderCache`, which *does* invalidate: it caches rendered buffers
    /// that depend on mutable `@State` / environment, not a pure function.
    private static let typeNameCache = Lock<[ObjectIdentifier: String]>(initialState: [:])

    /// `type`'s name in a rendered path, memoised per type (see ``typeNameCache``):
    /// `String(describing: type)`, with its generic arguments, if it has any,
    /// replaced by a digest of the whole name — `ModifiedView<9f3a…>`.
    ///
    /// Not the whole name, because a view's type names every view nested inside
    /// it: `ModifiedView<ModifiedView<VStack<TupleView<(…)>>, …>, …>`. A path
    /// repeats that at every step, each step's type holding the types of the
    /// steps below it, so the path of a control a few dozen steps deep ran to
    /// tens of kilobytes — and a focusable control's default id is its path
    /// (`FocusRegistration.persistFocusID`), kept in its state box for as long as
    /// the control is, and hashed and compared each frame it registers. The
    /// Example's Buttons page left 5 MB of such ids behind it.
    ///
    /// The digest keeps the name as distinct as the whole name was: it is FNV-1a
    /// of the whole name's UTF-8, 64 bits, the same in every run (Swift's own
    /// `Hasher` is seeded per process, and an id may outlive one). Two types
    /// whose whole names are equal were already one name in a path; two whose
    /// names differ share a digest with a chance of 2⁻⁶⁴. Identity itself never
    /// reads this: equality and hashing go by the types (``IdentityNode``).
    static func cachedTypeName(_ type: Any.Type) -> String {
        let key = ObjectIdentifier(type)
        return typeNameCache.withLock { cache in
            if let cached = cache[key] { return cached }
            let name = pathName(of: String(describing: type))
            cache[key] = name
            return name
        }
    }

    /// `fullName` as ``cachedTypeName(_:)`` writes it in a path: up to its first
    /// `<`, then the whole name's digest in angle brackets; untouched if it has
    /// no `<`.
    static func pathName(of fullName: String) -> String {
        guard let open = fullName.utf8.firstIndex(of: UInt8(ascii: "<")) else { return fullName }
        return String(fullName[..<open]) + "<" + fullName.stableDigest + ">"
    }
}

// MARK: - Asking "is this under any of these roots?" of many identities

/// The retained subtree roots of a pass, indexed so that asking whether an
/// identity lies below any of them is one climb of that identity's chain
/// rather than one climb per root.
///
/// A cache prunes what a pass did not mark active, and a memo hit at a
/// subtree root marks nothing below it — it declares the subtree retained
/// instead. So at the end of every pass the prune asks, of every entry not
/// marked, whether some retained root is its ancestor: on a page of a dozen
/// memoised cards that was 764 of 788 entries, each climbing to every root's
/// depth for every root, and all of them retained. Here the roots' structural
/// hashes go in a set, the entry's chain is climbed once from its parent, and
/// `==` (the structural walk) runs only on a hash hit.
package struct RetainedSubtreeIndex {
    private let roots: [ViewIdentity]
    /// The roots' structural hashes (``PrehashedVerdicts``: asked once per
    /// node climbed through).
    private var hashes = PrehashedVerdicts()
    /// The roots by structural hash, where there are more than
    /// ``scannedRoots``: what a hash hit is confirmed against. A scan of every
    /// root on every hit made the prune O(entries × roots), and an open menu
    /// of 500 rows serves 500 roots a frame — 27% of its frame was this scan
    /// (H-92b).
    private var rootsByHash: [Int: [ViewIdentity]] = [:]

    /// How many roots a hash hit is confirmed against by a scan of them all.
    private static let scannedRoots = 8
    private var shallowest = Int.max
    private var anyRootIsRaw = false
    /// The verdict for every ancestor node already climbed through, by its
    /// structural hash: the entries of one pass share most of their chains
    /// (a page of a dozen cards has a few hundred distinct ancestors under
    /// seven hundred entries), so a chain is climbed once and every later
    /// entry that reaches a node already judged stops there. Keyed by hash
    /// alone — a collision would only make two unrelated nodes share a
    /// verdict, and the structural confirmation on a root hit still runs.
    /// A table rather than a stamp on the node: two more stored
    /// properties on `IdentityNode` cost every deep-chain page that never
    /// climbs at all (+9.5% on `modifiers`, allocation size), measured.
    private var verdicts = PrehashedVerdicts()
    /// The hashes one ``retains(_:)`` climbed through, to write its verdict
    /// back on — kept between calls so the prune's hundreds of climbs share
    /// one buffer instead of allocating one each.
    private var climbed: [Int] = []
    /// What ``verdicts`` is sized for when it is made.
    private let expectedChecks: Int
    // STILL-PASS, 2026-11-29: the tables are made at the first `retains(_:)`.
    /// Whether the tables above are made: at the first ``retains(_:)``, not
    /// here. A pass asks before it knows whether it
    /// will ask at all — a still frame's prune skips its walk
    /// (`PruneWitness`) and asks of nothing — and making them, the
    /// verdicts sized for the walk the last prune made, would be 9.1% of the main
    /// thread of `kitchensink`, whose still frames are served whole from the
    /// root's memo: two tables of thousands of slots allocated and zeroed,
    /// and let go, every frame. The answers are the same either way: the
    /// tables are a function of the roots, made from them alone.
    private(set) var isBuilt = false

    /// - Parameters:
    ///   - roots: The pass's retained subtree roots, in any order.
    ///   - expectedChecks: About how many identities will be asked of — room
    ///     for their verdicts is made up front, where growing to it one rehash
    ///     at a time was a percent of a frame (`kitchensink`). Made at the
    ///     first ask, so an index never asked makes none.
    package init(roots: [ViewIdentity], expectedChecks: Int = 0) {
        self.roots = roots
        self.expectedChecks = expectedChecks
    }

    /// Makes the tables ``retains(_:)`` climbs against, once.
    private mutating func build() {
        isBuilt = true
        var hashes = PrehashedVerdicts(minimumCount: roots.count)
        for root in roots { hashes.set(true, for: root.structuralHash) }
        self.hashes = hashes
        rootsByHash = roots.count > Self.scannedRoots ? Dictionary(grouping: roots, by: \.structuralHash) : [:]
        shallowest = roots.map(\.depth).min() ?? .max
        anyRootIsRaw = roots.contains(where: \.isRawRooted)
        verdicts = PrehashedVerdicts(minimumCount: expectedChecks)
    }

    /// Whether nothing is retained at all — the caller can skip the ask.
    package var isEmpty: Bool { roots.isEmpty }

    /// Whether some root is a strict ancestor of `identity`.
    ///
    /// Mutating only to remember what it climbed through (see `verdicts`);
    /// the answer for a given identity never changes within a pass.
    package mutating func retains(_ identity: ViewIdentity) -> Bool {
        guard !roots.isEmpty else { return false }
        if !isBuilt { build() }
        // A raw-rooted identity has no chain: ancestry is a path-string prefix
        // that only `isAncestor(of:)` can see, so it takes the walk.
        if anyRootIsRaw || identity.isRawRooted {
            return roots.contains { $0.isAncestor(of: identity) }
        }
        // Climb until a root, a node already judged, or above the shallowest
        // root; then write the verdict back on every node passed on the way.
        var cursor = identity.parent
        climbed.removeAll(keepingCapacity: true)
        var verdict = false
        while let candidate = cursor, candidate.depth >= shallowest {
            let hash = candidate.structuralHash
            if let known = verdicts[hash] {
                verdict = known
                break
            }
            climbed.append(hash)
            if hashes[hash] != nil,
                (roots.count > Self.scannedRoots ? rootsByHash[hash] ?? [] : roots)
                    .contains(where: { $0.depth == candidate.depth && $0 == candidate })
            {
                verdict = true
                break
            }
            cursor = candidate.parent
        }
        for hash in climbed { verdicts.set(verdict, for: hash) }
        return verdict
    }
}
