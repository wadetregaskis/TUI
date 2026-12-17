//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCache.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore
import TUIStyling

// MARK: - Render Cache

// History: `@Observable` writes scoped to an identity since commit 96c12acb
// (2026-09-05); the measure memo since ec91cabe (2026-08-12); the child-views
// memo since 90a608df (2026-09-05); the size memo's `List` caller since
// 32b87838 (2026-09-05).
/// Caches rendered ``FrameBuffer`` results for views that opt into subtree memoization.
///
/// `RenderCache` is Phase 5 of TUI's render pipeline optimization. It stores
/// the output of the two wrappers that memoize a subtree by the value of
/// something — ``EquatableView`` by the whole view value, `_MemoizedRow` by a
/// `ForEach` row's data element — keyed by their `ViewIdentity`'s structural hash, allowing
/// unchanged subtrees to skip rendering entirely.
///
/// ## How It Works
///
/// When an `EquatableView<V>` renders, it:
/// 1. Looks up a cached entry by the current `ViewIdentity`'s structural hash
/// 2. Compares the new view value with the stored snapshot (`Equatable.==`)
/// 3. Checks that the available size hasn't changed
/// 4. On hit: returns the cached ``FrameBuffer`` — **the entire subtree is skipped**
/// 5. On miss: renders normally and stores the result
///
/// ## Invalidation
///
/// A `@State` write does **not** clear the cache. `StateBox.value`'s `didSet`
/// calls ``invalidateRender(for:)`` with the box's own identity, which enqueues
/// it; the queue drains at the next ``beginRenderPass()``, dropping for each
/// queued identity what `clearAffected(by:)` drops — that identity,
/// everything **below** it, and everything **above** it on the ancestor spine
/// — in one walk of each table however many are queued. Siblings survive.
///
/// An `@Observable` mutation is scoped the same way: every composite body is
/// evaluated under `withObservationTracking` at its own identity, so the `onChange` calls
/// ``invalidateRender(for:)`` with that identity — the same sink and the same
/// scope as a `@State` write. It used to arrive with no identity, via
/// `setNeedsRenderWithCacheClear`, and a model that changed every frame — a
/// clock, a progress counter, a download's byte count — therefore made every
/// frame a cold render of the whole tree, and nothing the memo held was ever
/// served while it did.
///
/// The whole cache is dropped only by: a palette / appearance / locale /
/// toggle-glyph change, a change to the width claim the memoized sizes were
/// measured under (checked once per ``beginRenderPass()``), an explicit `nil`
/// invalidation, the `setNeedsRenderWithCacheClear` fallback that a render
/// with no `RenderCache` in its context still takes, or — once per view type —
/// the first time a body of a type is seen to read an `@Observable`, after
/// which that type's bodies are observed when measured too (see
/// `noteReads(_:)`).
///
/// Two consequences worth knowing before relying on this:
///
/// - Because the **ancestors** go too, a state change deep inside a memoized
///   subtree evicts every memoized entry on the spine above it. Nesting
///   `.equatable()` buys less than it looks under churn.
/// - Only ``EquatableView`` and `_MemoizedRow` consult the **buffer** memo —
///   `renderChild` does not, so a tree with neither is re-rendered in full
///   every frame, cache or no cache. That exclusivity is the buffer's alone;
///   the other three tables are not so narrow. Every measured child goes
///   through the measure memo (`measureChild`) and every provider's child
///   list through the child-views memo (`resolveChildViews`) — both per-pass
///   scratch, emptied by ``beginRenderPass()``, so what they spare is the
///   SECOND walk of a subtree inside one frame, never the first. The size memo
///   is cross-frame like the buffer's, and it has a caller that is not a memo
///   wrapper at all: a hugging `List` keeps its widest row there, asked by its
///   rows' DATA rather than by a view value.
///
/// ## Garbage Collection
///
/// Cache entries for `ViewIdentity` paths not seen during the current
/// render pass are removed in ``removeInactive()``, matching
/// `StateStorage`'s existing GC pattern.
///
/// ## Debug Logging
///
/// Set the environment variable `TUI_DEBUG_RENDER=1` to enable per-frame
/// cache statistics logging to stderr. This logs hit/miss counts, cache size,
/// and individual identity lookups to help diagnose memoization effectiveness.
///
/// ## Thread Safety
///
/// The cache is not `Sendable`, so the compiler keeps its tables on the main
/// actor, where the walk that holds it runs. What another thread can reach is its
/// ``Link``: an `@Observable` property's write reports there, from whatever thread
/// it is made on. That path only takes a lock and enqueues; every mutation of
/// `entries` / `sizeEntries` happens on the main actor when the queue drains.
@usableFromInline package final class RenderCache {

    // `SizeKey`/`ChildViewsKey` took this bargain in commit 7db94fe9.
    /// Cached entries keyed by the view identity's STRUCTURAL HASH.
    ///
    /// The hash, not the identity — the bargain ``MeasureKey`` documents and
    /// `SizeKey`/`ChildViewsKey` took, made here last because here
    /// it is both the most valuable and the most consequential. A `ViewIdentity`
    /// is a chain of class nodes: every probe copies it (retain/release) and every
    /// HIT compares two *equal* chains step for step, because
    /// `IdentityNode.structurallyEqual`'s `===` shortcut cannot fire — the walk
    /// that stored the entry built its chain on an earlier frame and the walk
    /// probing it built a fresh one. For a `ForEach` row the step is `.keyed`, so
    /// that per-level compare includes a `String ==`.
    ///
    /// The collision argument is `SizeKey`'s in shape, and NOT inherited from
    /// `MeasureKey`'s "nothing here outlives the pass" — this table is
    /// cross-frame. A false hit needs two distinct identity chains to collide on a
    /// full 64-bit `Hasher.finalize()` AND the stored snapshot to accept the
    /// probing type AND both context extents, the surface and the gradient frame
    /// to match AND two *different* view values to compare equal.
    ///
    /// What differs from `SizeKey`, and it is worth saying plainly: a collision
    /// here serves the OTHER subtree's cells — wrong pixels — where `SizeKey`'s
    /// serves a wrong number. `TUI_VERIFY_RENDER_MEMO` re-renders every serve
    /// and compares the cells, which is the standing check on exactly that; it
    /// cannot see a 64-bit collision, but it is the net for a fumbled guard.
    ///
    /// A confirmation on the hit path is deliberately NOT added: comparing
    /// `entry.identity == identity` re-introduces the walk this removes, and
    /// comparing only `depth` adds no bits, because `structurallyEqual` already
    /// fast-rejects on depth. Take the bargain or don't.
    var entries: [Int: CacheEntry] = [:]

    /// A memoized measurement: the view value at cache time, its size, and the
    /// identity ``SizeKey`` stopped carrying.
    ///
    /// - Note: A `final class`, not a struct, for the reason ``CacheEntry`` is one
    ///   and now with the same two refcounted fields: ``lookupSize(key:view:)``
    ///   pulls an entry out of the dictionary on the REJECT path as well as the
    ///   hit, and both prunes copy one per entry they walk, so a struct copy
    ///   would retain the snapshot existential AND the identity chain every
    ///   time. One reference instead. Every property but the two Option C
    ///   keeps (as ``CacheEntry``'s) is `let`, so sharing the instance cannot
    ///   alias a mutation.
    final class SizeEntry {
        /// What the size was measured from and under; see ``CacheEntry``.
        @exclusivity(unchecked) var revalidation: Revalidation?
        /// See ``CacheEntry``.
        @exclusivity(unchecked) var isSuspect = false
        let viewSnapshot: Any
        let size: ViewSize
        /// Where the measured view sat — read by ``removeInactive()`` and
        /// ``clearAffected(by:keepingSizes:includingDescendants:)``, which is the only reason it is
        /// kept. Overwritten by each store, so it is the most recent
        /// structurally-equal chain rather than the first one the key ever saw;
        /// both prunes compare identities structurally, so that is the same
        /// answer to the same question.
        let identity: ViewIdentity
        /// The first frame instant the size no longer holds at, when a live
        /// timeline's clock was read measuring it (`SizeHold`); `nil`, for
        /// almost every entry, when nothing but this cache's own invalidation
        /// can move it.
        let lapsesAt: Date?
        /// The lease of the measure that found `size`: what keeps the
        /// observation scopes that measure armed alive while the size is kept
        /// (see ``ObservationLeases``). `nil` when nothing beneath it read.
        let lease: ObservationLease?
        init(
            viewSnapshot: Any, size: ViewSize, identity: ViewIdentity, lapsesAt: Date?, lease: ObservationLease?,
            revalidation: Revalidation?
        ) {
            unsafe self.revalidation = revalidation
            self.viewSnapshot = viewSnapshot
            self.size = size
            self.identity = identity
            self.lapsesAt = lapsesAt
            self.lease = lease
        }
    }

    /// Memoized value-keyed measurements (see ``lookupSize`` / ``storeSize``).
    var sizeEntries: [SizeKey: SizeEntry] = [:]

    /// How many times this cache has been dropped WHOLE.
    ///
    /// A counter rather than a notification because the thing that needs it is
    /// not in the cache: `_VStackCore`'s content-width record lives in `@State`
    /// precisely so that a `@State` write cannot sweep it (see
    /// `StackContentWidth.swift`), which also means the cache's own
    /// invalidation never reaches it. The two events that clear everything —
    /// a moved `EnvironmentSnapshot` and a moved width or colour generation —
    /// are exactly the ones such a record cannot detect for itself, so it
    /// carries this number and compares it.
    public private(set) var clearGeneration = 0

    /// How many subtree clears have dropped memoized SIZES — every
    /// ``clearAffected(by:keepingSizes:includingDescendants:)`` that does not keep them. That is the
    /// `@State` and `@Observable` writes drained at frame start, and also the
    /// focus moves and scoped environment changes applied mid-pass, so it can
    /// move between two measures of one frame. A clear that keeps sizes (a
    /// paint, a tint) does not count: it promises that no cell moved.
    ///
    /// Beside ``clearGeneration`` for the same reason: something that keeps a
    /// size OUTSIDE this cache, and needs to hear when one in it would have
    /// been dropped, carries this number and compares it.
    public internal(set) var sizeClearGeneration = 0

    /// How many clears this cache has made, whole or of a subtree, sizes kept
    /// or not: every `@State` and `@Observable` write drained, every focus move
    /// and environment change applied. A frame that changed nothing a drawing
    /// can show moves it not at all, so something kept OUTSIDE the cache that
    /// a change to any view could make stale carries this number and compares
    /// it — the focus ring's probe beside a lazy stack's focused row
    /// (`_VStackCore.nearFocusContinuation`).
    package internal(set) var invalidationGeneration = 0

    /// Forgets every size memoized AT `identity` — in the cross-frame table,
    /// and in this pass's under `measureGeneration` — and nothing else: no
    /// buffer, no ancestor, no descendant, no generation moves. What is next
    /// asked there is measured rather than served; a memo deeper inside the
    /// view, keyed on something the change did not touch, is not reached.
    ///
    /// For a caller that has been told an answer may have moved and has to find
    /// out. A value memo compares only the value it was keyed on, and a view
    /// that reads anything else — a `ForEach` row reading data its element does
    /// not carry, or an `@Observable` read while it was measured but not drawn
    /// by a type never seen to read while drawn, which nothing tracks (see
    /// ``readingTypes``) — goes on being served its old answer until something
    /// clears it. Forgetting it first is the only way to ask it
    /// again: a bumped ``RenderContext/measureGeneration`` is not one, because
    /// what is measured under the bump is stored under the bump, and the next
    /// bump of the same generation is served it. Nor is a lookup that misses on
    /// request, which puts a branch in every lookup in every app for the sake
    /// of this one — an earlier form of this did, and measured +0.5% to +0.8%
    /// on the memo-heavy scenarios.
    ///
    /// Matched by hash, which is all the keys hold: the identity's own for the
    /// cross-frame table, and for this pass's the one `measureChild` folds the
    /// generation into. A collision forgets an
    /// unrelated entry, which costs a measure and nothing else. A scan of both
    /// size tables, so for a single identity on an uncommon event.
    package func forgetSizes(of identity: ViewIdentity, measureGeneration: UInt8) {
        let hash = identity.structuralHash
        var staleSizes: [SizeKey] = []
        for key in sizeEntries.keys where key.identityHash == hash { staleSizes.append(key) }
        for key in staleSizes { sizeEntries.removeValue(forKey: key) }
        let folded = measureIdentityHash(identity, generation: measureGeneration)
        var staleMeasures: [MeasureKey] = []
        for key in measureEntries.keys where key.identityHash == folded { staleMeasures.append(key) }
        for key in staleMeasures { measureEntries.removeValue(forKey: key) }
        forgetPassCompositions(atIdentityHash: folded)
    }

    /// Forgets every size this pass has memoized.
    ///
    /// For state a render writes and a measure reads, which breaks the premise
    /// the per-pass memo rests on — that within one pass the tree, the state and
    /// the environment are fixed. A windowed stack's measure answers from the
    /// running pitch its own render refines as it touches rows, so a measure
    /// taken before the render and one asked after it, at the same key, have
    /// different answers, and the memo served the first to the second: a chat
    /// of 257 messages measured 1,284 lines tall where a fresh measure said
    /// 1,027, the pitch having moved from five to four in between. The caller
    /// says when its state moved, which is rare, and everything goes: the
    /// stale answer is in the entries of every ancestor that measured the
    /// stack, and those are not reachable from the stack's identity.
    package func forgetPassMeasures() {
        measureEntries.removeAll(keepingCapacity: true)
        unsafe measuredValues.release()
        forgetPassCompositions()
    }

    /// One measurement under one vertical budget: what ``MeasureKey`` leaves out.
    ///
    /// A key holds at most one of these. The pattern the memo exists for is a
    /// pair of walks over the same subtree — the enclosing stack's natural-size
    /// ask at (`proposal.width` nil, `availableHeight` the viewport) and the
    /// ScrollView's content-extent walk at (the width proposed, `availableHeight`
    /// the measuring canvas) — and one slot serves it: the first walk stores, the
    /// second reads. A key queried under a third budget replaces the slot rather
    /// than growing a list, except that a natural answer is never displaced by a
    /// budget-shaped one (it is the entry that can still serve a later query).
    struct MeasureEntry {
        /// Whether the width arrived as `proposal.width` rather than inherited
        /// from `context.availableWidth`. Only distinguishable when the two are
        /// equal — which is exactly the pair of walks above.
        let proposalWidthWasSpecified: Bool
        let proposalHeight: Int?
        let availableHeight: Int
        let size: ViewSize
        /// Where the measure's lease sits in ``passLeases``, or `-1` for none.
        /// An index rather than the lease so the entry stays trivially
        /// copyable: every probe and store copies one, some fourteen thousand
        /// times a `fanout` frame, and a reference in it would make each copy
        /// a retain and a release.
        let leaseIndex: Int32
    }

    /// The leases of this pass's measures, indexed by
    /// ``MeasureEntry/leaseIndex``: what a per-pass hit hands the computation
    /// it serves, so that a size measured under one computation and served
    /// into another that keeps it keeps the scopes the measure armed (see
    /// ``ObservationLeases``).
    ///
    /// Let go of when the pass ENDS (``removeInactive()``), a slot at a time,
    /// and emptied with the entries when the next begins. A computation that
    /// used one holds it itself, and the frame holds those its own measures
    /// made, so nothing kept needs the table past the pass. Held until the
    /// next pass began, a measure's scopes outlived what they guard by the
    /// whole gap between frames — and a memo verifier's fresh measure, whose
    /// scopes must end with the check, stored its leases here and so watched
    /// the reader it checked until the next frame, which is exactly the watch
    /// a kept result that forgot its lease relies on.
    private var passLeases: [ObservationLease?] = []

    /// The values this pass's measures were stored for, kept alive until the
    /// entries are emptied: a ``MeasureKey``'s value hash reads the addresses
    /// a value holds — a class instance, a closure's context, an array's or a
    /// string's buffer — and an address names a value only while that value
    /// lives. Freed during the pass, one could be handed straight back to a
    /// different value measured at the same identity, which then had the
    /// first one's key and was served its size. Kept beside the entries rather
    /// than in them, which stay trivially copyable (see
    /// ``MeasureEntry/leaseIndex``), and only for a type that holds a
    /// reference: a value of one that holds none has no address in its key
    /// that can be freed. `@exclusivity(unchecked)`: kept into on every
    /// store, and a keep or a release calls nothing that reaches this cache,
    /// so no two accesses can overlap and the run-time check is pure cost.
    @exclusivity(unchecked) private var measuredValues = PassValueKeep()

    /// What layouts composed this pass, by place: see
    /// ``composedOncePerPass(for:context:_:)``. Emptied with the measure
    /// memo's entries, since what is kept here is measured too.
    var passCompositions: [PassCompositionKey: PassComposition] = [:]

    /// How many compositions ``composedOncePerPass(for:context:_:)`` has kept
    /// and served, over every pass: what a test reads.
    package internal(set) var compositionCounts = (kept: 0, served: 0)
    /// The same of eager rows' layouts (``PassCompositionTally/rowLayouts``).
    package internal(set) var rowLayoutCounts = (kept: 0, served: 0)
    /// Whether an eager row's measure keeps its layout for the pass: `false`
    /// while a walk sizes rows it will not draw
    /// (``sizingRowsItWillNotDraw(_:)``).
    package internal(set) var keepsRowLayouts = true

    /// Memoized `measureChild` results — see ``lookupMeasure`` / ``storeMeasure``.
    ///
    /// Per-pass, unlike ``sizeEntries``: cleared by every ``beginRenderPass()``,
    /// so nothing here outlives the frame that measured it. That is what makes
    /// an unkeyed-by-value memo defensible where the cross-frame one was not —
    /// within one pass the tree, the state and the environment are fixed, so a
    /// repeat measurement of the same view at the same proposal is a repeat of
    /// work already done, not a guess about a different frame. A render that
    /// moves state a measure reads says so, and the pass's entries are dropped
    /// (``forgetPassMeasures()``).
    private var measureEntries: [MeasureKey: MeasureEntry] = [:]

    /// How many answers this pass's measure memo holds — what a test counts
    /// to see what a measure left behind.
    var measureEntryCount: Int { measureEntries.count }

    /// The memory policy for the two per-pass scratch dictionaries above — one
    /// each, because they are sized by different things. See ``ScratchTrimmer``.
    private var measureScratch = ScratchTrimmer()
    private var childViewScratch = ScratchTrimmer()

    /// What ``verifiesMeasureMemo`` found: one line per served size that a fresh
    /// measurement disagreed with. Capped, because a broken memo produces them by
    /// the thousand and the first few say everything.
    public internal(set) var measureMemoMismatches: [String] = []

    /// What ``verifiesRenderMemo`` found: one line per served buffer a fresh
    /// render disagreed with. Capped, for the reason the measure twin is.
    public internal(set) var renderMemoMismatches: [String] = []

    /// This pass's resolved children, per stack — scratch, like
    /// ``measureEntries``; emptied by ``beginRenderPass()``.
    private var childViewEntries: [ChildViewsKey: ChildViewsEntry] = [:]

    /// How many entries the private tables hold: ``entryCounts``'s share of them.
    var privateEntryCounts: [(name: String, count: Int)] { [
        ("render.measure", measureEntries.count), ("render.childViews", childViewEntries.count), ("render.passLeases", passLeases.count),
        ("render.activeIdentities", activeIdentities.count), ("render.retainedRoots", retainedSubtreeRoots.count)] }
    /// Measure-memo hit/miss counts for this frame, reported by
    /// ``logFrameStats()``.
    ///
    /// Kept because a memo that silently never engages looks exactly like a
    /// memo that engages and does not help — this one shipped inert once
    /// already (the bench harness installed no ``VolatileReadTracker``, so the
    /// gate below never opened and the whole thing was dead code that still
    /// cost a call). The hit rate is the only thing that tells the difference.
    private var measureHits = 0
    private var measureMisses = 0

    /// Cumulative measure-memo counts across every pass this cache has served.
    ///
    /// Separate from the per-frame pair above, which ``beginRenderPass()``
    /// resets. A benchmark run wants the total over its iterations, not the
    /// last frame's — and wants it without `TUI_DEBUG_RENDER`, because the
    /// number is the only way to tell a memo that never engaged from one that
    /// engaged and did not pay (this memo shipped inert once already).
    public private(set) var measureMemoTotals: (hits: Int, misses: Int) = (0, 0)

    /// Cumulative measure-memo stores across every pass this cache has served:
    /// the misses whose answer was kept, where ``measureMemoTotals`` says only
    /// how many missed.
    public private(set) var measureMemoStores = 0

    /// Cumulative child-views memo counts across every pass this cache has
    /// served — `resolveChildViews(from:context:)`, for content that asks to be
    /// remembered. The twin of ``measureMemoTotals``, for the same reason: a
    /// memo that never engages looks exactly like one that engages and does not
    /// help.
    public private(set) var childViewsMemoTotals: (hits: Int, misses: Int) = (0, 0)

    /// Cumulative measures the measure memo neither looked up nor kept because
    /// the view's value could not be hashed (the value-hash plan's `bypass` shape) —
    /// counted beside ``measureMemoTotals``, where they are neither a hit nor a
    /// miss.
    public private(set) var measureMemoBypasses = 0

    /// Cumulative resolutions the child-views memo neither looked up nor kept
    /// because the content's value could not be hashed — the twin of
    /// ``measureMemoBypasses``.
    public private(set) var childViewsMemoBypasses = 0

    /// The value-hash plans this cache's memos key views by: which bytes of a
    /// type's values the hash may read, and what it reads through typed Swift
    /// instead — see ``ValueHashPlans``.
    ///
    /// Handed in by whoever makes the cache, and not the cache's to empty: a
    /// plan is a fact about a TYPE, the same in every pass, for every value and
    /// under every cache, so a table outlives any one of them. `TUIContext`
    /// makes one per context; `Stress --bench --cold`, which makes a cache
    /// every frame so that every frame misses every memo, keeps one table for
    /// all of them, so a cold frame is all-miss and not also the first sight
    /// of every type. A cache made bare (``init()``) gets a table of its own.
    package let valueHashPlans: ValueHashPlans

    // The count is from `Full performance profile of Stress and the Example
    // (2026-08).md`, §3's measures/frame table. The memo that shipped inert
    // once: §27.
    /// This pass's ``VolatileReadTracker``, mirrored here from the environment by
    /// ``EnvironmentValues/installVolatileReadTracker(_:)``.
    ///
    /// NOT the owner, and NOT one this cache mints. The environment's tracker is
    /// the single per-frame instance every `recordVolatileRead()` /
    /// `recordRenderSideEffect()` site writes to, and this has to be that same
    /// object: the measure memo's store gate reads a delta off it, so a
    /// different instance would read counters nothing moves and store every
    /// unsafe measurement as safe. Minting one in ``beginRenderPass()`` would do
    /// exactly that on every path that installs no tracker (`ViewRenderer`'s
    /// snapshot render, most test fixtures) — which is the measurement the gate
    /// exists to refuse.
    ///
    /// It exists because `measureChild` consulted the memo through
    /// `context.environment.volatileReadTracker`: an `ObjectIdentifier` hash, an
    /// `[ObjectIdentifier: Any]` probe, a `swift_dynamicCast` and a retain, paid
    /// ~14,400 times on a `fanout` frame. `RenderContext` already mirrors this
    /// cache as a stored field for the same reason, so from there this is one
    /// more load.
    ///
    /// Strong, not weak like ``StateStorage/renderCache``: a weak read is a
    /// side-table check, and this is read once per measured node. The object is
    /// two counters, and the render loop replaces it every frame.
    ///
    /// Deliberately NOT cleared by ``beginRenderPass()``. `RenderLoop` installs
    /// a fresh tracker every frame, but `Stress`'s bench and the profiling
    /// harness install one per context and then open a pass per frame — clearing
    /// would switch the memo off there from frame two onwards, which is how this
    /// memo shipped inert once already. `RenderLoop` clears it instead as
    /// each walk ends (``endVolatileReadTracking()``), because between walks a
    /// context a walk captured may name an earlier walk's tracker than this —
    /// the one that last drew a control a later walk kept from a memo — and the
    /// wheel over a `List` measured rows in one, against these counters.
    public internal(set) var volatileReadTracker: VolatileReadTracker?

    /// Whether a probe (`measureChildRememberingOnlyItself`) is measuring,
    /// with ``volatileReadTracker`` detached for the subtree beneath it.
    ///
    /// Beneath a probe the measure memo is READ, and nothing is stored: what
    /// an ordinary measure stored this pass — the render that laid the probed
    /// subtree out, most often — serves the probe's subtree as it serves
    /// anyone, and the probe keeps only its own answer. Except under
    /// ``verifiesMeasureMemo``, whose fresh re-measures of a served size run
    /// with a tracker attached and so store what they visit, beneath a probe
    /// too — a verifier run fills the memo a little differently from a normal
    /// one. The cross-frame `SizeKey` memo is a separate store, and a probe
    /// does not hold it.
    ///
    /// A flag of its own rather than a count on the store path: it is asked
    /// only where there is no tracker, which in the render loop is only
    /// beneath a probe, so an ordinary measure never reads it. A check that
    /// every store takes cost `churn` 2.1% with no probe in the tree.
    package internal(set) var isProbing = false

    /// How many measures probes have made beneath themselves that the memo
    /// could not serve, over every pass — what the probes cost beyond their
    /// own answers. Counted on the probe's path only.
    package internal(set) var measuresBeneathProbes = 0

    /// A test's record of each measure counted in ``measuresBeneathProbes``:
    /// the view's type and key, and every key this pass's memo held for the
    /// same type at the same identity — so a count that comes out differently
    /// says which view missed, and whether it was its value or a width that
    /// failed to match. `nil`, and never written, unless a test sets it; kept
    /// on the probe's path, which an ordinary measure never takes.
    package var probeMissLog: [String]?

    /// This pass's memo keys for `key`'s view type at `key`'s identity.
    package func measureKeys(sharingTypeAndIdentityWith key: MeasureKey) -> [MeasureKey] {
        measureEntries.keys.filter { $0.viewType == key.viewType && $0.identityHash == key.identityHash }
    }

    // SCROLL-FIT.
    /// The views in scroll content that are pulled: kept across passes, as
    /// each files itself from its own measure. See ``PullConsumers``.
    package var pullConsumers = PullConsumers()

    /// The width-traits generation this cache's contents were measured under.
    ///
    /// The claim is part of what a measurement means, so memos taken under one
    /// host's traits are wrong under another's. See
    /// ``TerminalWidthTraits/generation`` and ``beginRenderPass()``.
    private var measuredUnderWidthGeneration = TerminalWidthTraits.generation

    /// The terminal-colours generation this cache's contents were rendered under.
    ///
    /// A buffer spells some colours from what the terminal reported: a colour
    /// that is the terminal's own, drawn in the other slot, is its reported RGB,
    /// and a blend with one mixes that RGB. So buffers rendered under one report
    /// are wrong under the next. Checked in ``beginRenderPass()``.
    ///
    /// Internal, not private, so a test can age it. Moving the process-wide
    /// generation instead would clear every cache in the test process.
    var renderedUnderTerminalColorsGeneration = TerminalColors.generation

    /// The process-wide answers this cache's buffers were drawn under, `nil`
    /// until its first pass. See ``RenderedUnder``.
    ///
    /// Not the answers when the cache was made: nothing is drawn under them.
    /// A `TestApp` makes its cache at the process's depth (none, under the
    /// `NO_COLOR` a piped `swift test` sets) and draws every pass at 24-bit,
    /// so its first pass found the depth moved and cleared, as a terminal's
    /// did not, and a test counting bodies counted differently down a pipe.
    private var renderedUnder: RenderedUnder?

    /// Identities seen during the current render pass (for garbage collection).
    private var activeIdentities: Set<ViewIdentity> = []

    /// What the last ``removeInactive()`` walked and dropped — the
    /// `TUI_DEBUG_RENDER` frame line prints it, since the retained-subtree
    /// walk is per entry NOT marked active and its cost is the count of those.
    private var lastPrune = (renderEntries: 0, sizeEntries: 0, retainedChecks: 0, prunedRender: 0, prunedSizes: 0)

    /// What the last ``removeInactive()`` walked and dropped, for a harness
    /// that reports it beside its timings (`Stress --bench` does).
    public var lastPruneSummary: String {
        "render: \(lastPrune.renderEntries) sizes: \(lastPrune.sizeEntries) retainedChecks: \(lastPrune.retainedChecks) "
            + "dropped: \(lastPrune.prunedRender)+\(lastPrune.prunedSizes)"
    }

    /// Subtree roots whose descendants must survive this pass's collection even
    /// though nothing below them was visited. See ``retainSubtree(_:)``.
    private var retainedSubtreeRoots: [ViewIdentity] = []

    /// What the last ``removeInactive()`` decided from, so a pass that changed
    /// none of it skips the walk (``PruneWitness``). Internal for the drain,
    /// which counts the entries it marks suspect.
    var pruneWitness = PruneWitness()

    /// The value each environment slot applied, so a change can be detected.
    /// Internal, not private, only so `RenderCache+EnvironmentSlots.swift` can
    /// reach it: nothing but ``noteAppliedEnvironment(_:identity:keyPath:depth:)``
    /// and the prune may touch it.
    var appliedEnvironment: [EnvironmentSlot: AppliedEnvironment] = [:]

    /// The members drawn away from their own identity, by the identity of the
    /// place they are drawn — see ``noteHostedMember(_:host:)``. Internal, for
    /// the clear and the prune only.
    var hostedMembers: [ViewIdentity: HostedMembers] = [:]

    /// Every host in ``hostedMembers`` under the structural hash of each of
    /// its ancestors, and its own: what a clear looks a host up by.
    var hostsByAncestor: [Int: [ViewIdentity]] = [:]

    /// The content type each `AnyView` drew last, keyed by its identity's hash
    /// folded with its depth — see ``noteErasedContent(_:identity:depth:)``.
    /// Internal for the same reason as ``appliedEnvironment``.
    var erasedContent: [Int: ErasedContent] = [:]

    /// Told of every note ``noteErasedContent(_:identity:depth:)`` takes —
    /// the erased type, the `AnyView`'s identity and depth, and the walk —
    /// before it is compared: what a test reads to see that every walk finds
    /// one type at each place. `nil`, and so one load and a branch a visit,
    /// outside the tests that set it.
    package var erasedContentWitness: ((ObjectIdentifier, ViewIdentity, Int, UInt64) -> Void)?

    #if DEBUG
    /// Told of every view a walk measures (`measureChild`, past its memo) and
    /// every view it draws or measures by drawing (`renderToBuffer`): what
    /// ``WalkDepthAudit`` reads to see that a view is measured at the
    /// environment depth it is drawn at. Debug builds only, so a release
    /// walk pays nothing for it; `nil` outside the tests that set it.
    package var walkWitness: ((WalkVisit) -> Void)?
    #endif

    /// Bumped once per walk: at each pass, and at each walk a pass makes again
    /// (``beginRewalk()``). What the environment slots, the erased-content
    /// table and the hosted members answer a repeat visit by, and prune by.
    private(set) var frameCounter: UInt64 = 0

    /// The ``frameCounter`` value at which ``removeInactive()`` last swept
    /// ``appliedEnvironment``, ``erasedContent``, and ``hostedMembers``. Tracked
    /// by elapsed walks rather than modulo so rewalks/rollbacks that step by 2
    /// cannot skip every multiple of ``slotSweepInterval``.
    private var lastSlotSweepFrame: UInt64 = 0

    /// The way back to this cache for whatever keeps one past a render — a
    /// `@State` box, an observation registration, a control's handler — in
    /// place of a weak reference to it, which would put every retain and
    /// release of the cache through the runtime's slow path. It also holds the
    /// queue of invalidations ``invalidateRender(for:)`` makes from any thread,
    /// drained on the main actor at ``beginRenderPass()``. See ``Link``.
    package let link = Link()

    /// What a holder on the render path names this cache by.
    package let handle = Handle()

    /// Cumulative cache performance statistics.
    public internal(set) var stats = Stats()

    /// Cumulative row-shaped work, for the controls that draw rows.
    ///
    /// Lives beside ``stats`` and is deliberately NOT part of it: these count
    /// what the RENDER did, not what the cache did. They are here because this
    /// is the object a row memo would live on and the one a harness already
    /// holds per context — a control reads it from the environment exactly as
    /// it reads the cache.
    ///
    /// `@exclusivity(unchecked)`: a class's stored variable is otherwise
    /// checked for exclusive access at run time on every write, and
    /// ``RowWork/bodies`` is written once per composite body evaluated, the
    /// commonest event of a frame. The cache is used on the main actor alone,
    /// so two accesses never overlap.
    @exclusivity(unchecked) public var rowWork = RowWork()

    /// Where the animation clocks stand at the frame being drawn: the instant an
    /// entry stored now draws its animated cells at, and the one a lookup asks
    /// whether they still show — see
    /// ``lookupEntry(identity:view:contextWidth:contextHeight:gradientFrame:surfaceBackground:effectScope:animationMustBeCurrent:)``.
    ///
    /// Set by `RenderLoop` at the start of every render, from the same readings the
    /// views draw from: the frame's own timestamp for the content clock, and the
    /// cursor timer's focus-relative clock (0 without one, as a view reads it then).
    /// `nil` for a cache nothing draws frames with — a snapshot render, a bench
    /// harness — whose entries then keep no instant and are served as they always
    /// were. Not cleared by ``beginRenderPass()``: the loop replaces it every frame,
    /// and a harness that opens passes without it never set one.
    package var frameInstant: AnimationInstant?

    /// The wall clock at the frame being drawn: the one `now` every walk of the
    /// pass resolves a `TimelineView`'s schedule against, stamped by `RenderLoop`
    /// at the same moment as the frame's monotonic `frameNowNanos`.
    ///
    /// One date a frame, not one a read. The measure and the render each read
    /// the clock for themselves, microseconds apart, and a frame that began just
    /// before an entry boundary measured the entry before it and drew the one
    /// after it: a timer laid out for "9s" drew "10s" into two cells, "1…". And
    /// a timeline notes its entry once a pass (`noteAppliedEnvironment` answers
    /// the later walks without comparing), so the walk that saw the new entry
    /// was not the one that cleared what the old one drew.
    ///
    /// Here rather than beside `frameNowNanos` in the environment's
    /// `AnimationFrame`, which is 17 bytes and fits an existential's inline
    /// buffer: a `Date` would make it 32, and box the one value every frame of
    /// every app publishes. Set with `frameInstant`, and like it not cleared by
    /// ``beginRenderPass()``; `nil` where nothing stamps frames (a bare test
    /// context), and a timeline then reads the clock as it always did.
    package var frameDate: Date?

    /// The monotonic instant (on `frameNowNanos`' scale) of the last frame drawn
    /// at a terminal size different from the frame before it: the latest resize
    /// of the burst `onInteractiveResizeChange` reports. `nil` until the
    /// terminal has been resized, and where nothing stamps frames.
    ///
    /// Stamped by `RenderLoop` from the size it reads for every frame anyway,
    /// so an app pays one comparison a frame and nothing else unless a view
    /// asks. A size change is the test rather than the signal: a `SIGWINCH`
    /// that leaves the grid as it was — tmux's client-change hooks raise one,
    /// and so does a drag that has not yet crossed a cell — draws nothing
    /// differently and is not a resize. Here for `frameDate`'s reason: the
    /// environment's `AnimationFrame` has no room left in its inline buffer.
    package var terminalResizedAtNanos: Int64?

    /// Reports `@State` written mid-walk, when `TUI_DIAGNOSE_BODY_MUTATION=1`
    /// asked for it. `nil` otherwise, which is the whole of its cost.
    public var bodyMutationDiagnostic: BodyMutationDiagnostic? =
        BodyMutationDiagnostic.isEnabled ? BodyMutationDiagnostic() : nil
    {
        didSet { link.setDiagnostic(bodyMutationDiagnostic) }
    }

    /// Stats snapshot taken at the start of each render pass (for per-frame deltas).
    private var statsAtFrameStart = Stats()

    /// The registrations the value memos record while they render, so a cache
    /// hit can make them again — see `EffectJournal`.
    package let effectJournal = EffectJournal()

    /// What the cache keeps to re-check a row after a parent's write rather
    /// than drop it — see ``RevalidationState``.
    package let revalidation = RevalidationState()

    /// The bodies this walk's measures evaluated: see ``BodyKeep``.
    package let bodyKeep = BodyKeep()

    /// The memo on plain composites, and whether it is on: see ``PlainMemo``.
    package let plainMemo = PlainMemo()

    /// The view types whose bodies have armed an observation registration
    /// under this cache — whose bodies are therefore observed when measured
    /// too. See ``ReadingTypes`` and ``noteReads(_:)``.
    package let readingTypes = ReadingTypes()

    /// Whether something the walk learned asks for the whole cache to be dropped
    /// at the next pass — at the next, not now, because a memo around the walk is
    /// still drawing, and would store what it drew over the clear. Main actor
    /// only: set from the walk, read by ``beginRenderPass()``.
    ///
    /// A type learned to read: see ``noteReads(_:)``. Or a walk stopped at the
    /// depth limit (``DepthLimit``), so that what is kept from it may hold the
    /// limit's notice. Where the limit falls is the thread's stack as well as the
    /// tree, and a page that has become shallower need not change a kept view's
    /// value or identity, so nothing else would drop such a buffer. A page past
    /// the limit therefore draws cold every frame, which only such a page pays.
    package var clearsAtNextPass = false

    /// Whether the walk being drawn has drawn the limit's notice somewhere, which
    /// the frame is then checked for. A measure's stop does not set it: a measure
    /// from a draw already deep in the stack can stop where the draw itself goes
    /// on to reach the leaf, and that frame has lost nothing. Main actor only:
    /// cleared before each walk by whoever draws frames, read once a frame.
    package var drewDepthLimitNotice = false

    /// The computations this cache's walks arm observation scopes under, and
    /// when a scope may be cancelled — see ``ObservationLeases``.
    package let leases = ObservationLeases()

    /// Counts the observation registrations bodies drawn with this cache arm,
    /// fire and drop, by kind of reader, when a harness or a test installs one;
    /// `nil` otherwise, which is the whole of its cost — see
    /// ``ObservationCensus``. Read only where a scope armed.
    package var observationCensus: ObservationCensus?

    /// Ids interned per view identity that have to live exactly as long as the
    /// entries here do — in practice the mouse dispatcher's handler ids, which
    /// a stored buffer carries baked into its hit-test regions. Pruned in
    /// ``removeInactive()`` by this cache's own retention rule; see
    /// ``InternedIDTable``.
    ///
    /// Weak, and wired by the `TUIContext` that owns both sides, so a cache
    /// outliving nothing keeps nothing alive.
    package weak var internedIDTable: (any InternedIDTable)?

    /// Whether debug logging is enabled via the `TUI_DEBUG_RENDER` environment variable.
    public static let debugEnabled: Bool = {
        ProcessInfo.processInfo.environment["TUI_DEBUG_RENDER"] == "1"
    }()

    /// Creates an empty render cache.
    public convenience init() {
        self.init(valueHashPlans: ValueHashPlans())
    }

    /// Creates an empty render cache whose memos key views by `valueHashPlans`
    /// — a table its maker keeps, and may hand to the caches it makes after
    /// this one (see ``valueHashPlans``).
    package init(valueHashPlans: ValueHashPlans) {
        self.valueHashPlans = valueHashPlans
        handle.attach(self)
        link.setDiagnostic(bodyMutationDiagnostic)
    }

    deinit {
        // First, so that nothing reading the link can find a cache that is
        // going: a holder that outlives the cache reads `nil` from here on, and
        // a write reports to nothing.
        handle.detach()
        link.detach()
    }

    /// The number of cached entries (for testing/debugging).
    public var count: Int { entries.count }

    /// Whether the cache is empty.
    public var isEmpty: Bool { entries.isEmpty }
}

// MARK: - Internal API

extension RenderCache {
    /// Looks up a cached buffer for a view, returning it if the view and context match.
    ///
    /// The caller provides the new view value and the current context size.
    /// If a cached entry exists with an equal view and matching size, the
    /// cached buffer is returned. Otherwise returns `nil`.
    ///
    /// - Parameters:
    ///   - identity: The view's structural identity.
    ///   - view: The current view value to compare against the snapshot.
    ///   - contextWidth: The current available width.
    ///   - contextHeight: The current available height.
    ///   - gradientFrame: Where this view sits in a spanning gradient now.
    ///     `nil` — the default, and the overwhelmingly common case — means no
    ///     `.gradientExtent(.subtree)` is in force.
    ///   - surfaceBackground: The surface this view's translucent ink would be
    ///     composited against now. A cached buffer holds ink already blended,
    ///     so an entry made over a different surface has to miss.
    /// - Returns: The cached ``FrameBuffer`` if valid, or `nil` on miss.
    ///
    /// An entry that stored registrations is looked up as if no focus section
    /// were in force; the value memo asks `lookupEntry`, which is told the
    /// section.
    public func lookup<V: Equatable>(
        identity: ViewIdentity,
        view: V,
        contextWidth: Int,
        contextHeight: Int,
        gradientFrame: GradientFrame? = nil,
        surfaceBackground: Color? = nil
    ) -> FrameBuffer? {
        lookupEntry(
            identity: identity, view: view, contextWidth: contextWidth, contextHeight: contextHeight,
            gradientFrame: gradientFrame, surfaceBackground: surfaceBackground, effectScope: .none,
            animationMustBeCurrent: true
        )?.buffer
    }

    /// The whole entry for a view, under the same rules as
    /// ``lookup(identity:view:contextWidth:contextHeight:gradientFrame:surfaceBackground:)``,
    /// plus one: an entry that stored registrations misses when `effectScope`
    /// is not where they were recorded — another focus section, or a backdrop
    /// where they were live, or the reverse (see ``EffectScope``).
    ///
    /// The scope is not in the key because it is assigned straight into the
    /// environment (`.focusSection` and six other sites, `isolatedForBackground`),
    /// so nothing notices it change. An autoclosure, read only for an entry that
    /// has registrations.
    ///
    /// And, when `animationMustBeCurrent`, one more: an entry whose buffer shows an
    /// animated cell run at a different frame from the one that run shows at
    /// ``frameInstant`` misses. A run's cells hold the frame of the instant the
    /// buffer was drawn, and the run loop moves them on only at its next tick, so
    /// such a hit put the OLD frame back on screen until then: every spinner in a
    /// memoized row stepped back to wherever it stood when the row was stored, at
    /// every render — the Spinners page's catalogue "shuddered" whenever a click
    /// rendered it. Nothing else in the key can see it: the view, the size and the
    /// place are all unchanged, and only time has moved. A measure pass passes
    /// `false`, as a frame changes no cell's width and a measure draws nothing.
    ///
    /// One caller, the value memo.
    package func lookupEntry<V: Equatable>(
        identity: ViewIdentity,
        view: V,
        contextWidth: Int,
        contextHeight: Int,
        gradientFrame: GradientFrame?,
        surfaceBackground: Color?,
        effectScope: @autoclosure () -> EffectScope,
        animationMustBeCurrent: Bool
    ) -> CacheEntry? {
        lookupEntryRechecking(
            identity: identity, view: view, contextWidth: contextWidth, contextHeight: contextHeight,
            gradientFrame: gradientFrame, surfaceBackground: surfaceBackground, effectScope: effectScope(),
            animationMustBeCurrent: animationMustBeCurrent, rebuild: {}, recheckingUnder: nil, depth: 0)
    }

    /// ``lookupEntry(identity:view:contextWidth:contextHeight:gradientFrame:surfaceBackground:effectScope:animationMustBeCurrent:)``
    /// for the value memo, which can re-check a suspect (Option C): `rebuild`
    /// makes the row, and `environment` and `depth` are what it would be drawn
    /// under now; `nil` drops a suspect unchecked. `environment` is also what
    /// an entry's registrations are asked whether a hit may make them again
    /// under (``CacheEntry/canReplayEffects(under:)``); `nil` does not ask.
    /// The re-check's inputs are parameters, not a closure the caller makes,
    /// so a lookup that finds no suspect makes no closure at all — hence the
    /// parameter count.
    package func lookupEntryRechecking<V: Equatable, Row>(  // swiftlint:disable:this function_parameter_count
        identity: ViewIdentity,
        view: V,
        contextWidth: Int,
        contextHeight: Int,
        gradientFrame: GradientFrame?,
        surfaceBackground: Color?,
        effectScope: @autoclosure () -> EffectScope,
        animationMustBeCurrent: Bool,
        rebuild: () -> Row,
        builder: () -> PureRowBuilder? = { nil },
        recheckingUnder environment: EnvironmentValues?,
        depth: Int,
        slot: Int = 0,
        comparesBytes: Bool = false
    ) -> CacheEntry? {
        // Read at most once, and only for an entry that has registrations.
        var scopeRead: EffectScope?
        func scope() -> EffectScope {
            if let scopeRead { return scopeRead }
            let read = effectScope()
            scopeRead = read
            return read
        }
        guard let entry = scopedEntry(for: identity, slot: slot, effectScope: scope) else {
            stats.misses &+= 1
            logDebug("MISS (no entry) \(identity.path)")
            return nil
        }
        // A suspect — a parent wrote above it — is re-checked and goes on to
        // the usual checks if unchanged; otherwise, or with nothing to
        // re-check it by, it is what the hard drain would have dropped, and
        // goes now (Option C).
        // Whether `view` is the key the entry was stored under: asked once, by
        // a re-check by the row's builder and by the check below.
        var keyStands: Bool?
        func sameKey() -> Bool {
            if let keyStands { return keyStands }
            let same = Self.isSameKey(entry.viewSnapshot, view, comparesBytes: comparesBytes)
            keyStands = same
            return same
        }
        guard unsafe !entry.isSuspect
            || resolveSuspect(
                entry,
                recheck: { record in
                    environment.map {
                        recheckRow(
                            record, rebuild: rebuild, builder: { sameKey() ? builder() : nil },
                            of: V.self, at: identity, environment: $0, depth: depth)
                    } ?? .off
                },
                drop: { dropSuspect(entry, at: identity, slot: slot) })
        else {
            stats.misses &+= 1
            logDebug("MISS (suspect) \(identity.path)")
            return nil
        }
        guard entry.contextWidth == contextWidth,
            entry.contextHeight == contextHeight
        else {
            stats.misses &+= 1
            logDebug("MISS (size changed) \(identity.path)")
            return nil
        }
        // Translucent ink is composited at render time, so a buffer holds a
        // blend that is only right over the surface it was painted on.
        guard entry.surfaceBackground == surfaceBackground else {
            stats.misses &+= 1
            logDebug("MISS (surface changed) \(identity.path)")
            return nil
        }
        // The ramp's colours are baked into the buffer, so a view that has
        // MOVED within one must re-render even though nothing about it changed.
        guard entry.gradientFrame == gradientFrame else {
            stats.misses &+= 1
            logDebug("MISS (gradient moved) \(identity.path)")
            return nil
        }
        // `comparesBytes`: an `.equatable()` view of plain data is also equal
        // when its bytes are (O-26). Of another type, it is another view.
        guard sameKey() else {
            stats.misses &+= 1
            logDebug("MISS (view changed) \(identity.path)")
            return nil
        }
        guard !animationMustBeCurrent || entry.showsItsAnimations(asAt: frameInstant) else {
            stats.misses &+= 1
            logDebug("MISS (animation moved on) \(identity.path)")
            return nil
        }
        // Replaying would file the registrations in the section they were
        // recorded in, not the one in force here — and a backdrop's picture
        // shows its controls unfocused, which the live page's may not.
        guard entry.effects.isEmpty || entry.effectScope == scope() else {
            stats.misses &+= 1
            logDebug("MISS (focus section or backdrop changed) \(identity.path)")
            return nil
        }
        // A registration a hit could not make again: a view that left the
        // frame while the entry was kept, its picture deleted, whose cells
        // would name it still. Drawn, it is sent again.
        if !entry.effects.isEmpty, let environment, !entry.canReplayEffects(under: environment) {
            stats.misses &+= 1
            logDebug("MISS (a view in it left the frame) \(identity.path)")
            return nil
        }
        stats.hits &+= 1
        logDebug("HIT \(identity.path)")
        leases.use(entry.lease)
        return entry
    }

    /// Where an entry drawn as a backdrop with registrations is kept: beside
    /// the identity's own slot, not in it — see
    /// ``scopedEntry(for:effectScope:)``. A mix of the structural hash, under
    /// the bargain the plain key already strikes: a false hit needs this word
    /// to equal another identity's hash AND the view values to compare equal.
    ///
    /// The step is Knuth's MMIX LCG, taken in `UInt64` and truncated back, not
    /// in `Int`: TUI also builds for `wasm32-unknown-wasip1`, where `Int` is
    /// 32 bits and neither constant is a literal it can hold, so the `Int`
    /// spelling this had first did not compile there. On a 64-bit target the
    /// two spellings are the same bits (wrapping arithmetic is sign-blind), so
    /// no key moves; on a 32-bit one the low word is kept, which depends only
    /// on the low words of the operands and is still a mix.
    static func backdropKey(_ hash: Int) -> Int {
        Int(truncatingIfNeeded:
            UInt64(truncatingIfNeeded: hash) &* 0x5851_F42D_4C95_7F2D &+ 0x1405_7B7E_F767_814F)
    }

    // `surfaceBackground` in the key: commit 54977d08 (2026-09-06).
    /// Stores a rendered buffer for a view identity.
    ///
    /// Overwrites any existing entry for the same identity.
    ///
    /// - Parameters:
    ///   - identity: The view's structural identity.
    ///   - view: The view value to snapshot for future comparisons.
    ///   - buffer: The rendered output to cache.
    ///   - contextWidth: The available width during rendering.
    ///   - contextHeight: The available height during rendering.
    ///   - gradientFrame: Where the view sat in a spanning gradient while it
    ///     rendered, so a later lookup from a different place misses.
    ///   - surfaceBackground: The surface the view was painted OVER while it
    ///     rendered, for the same reason: its translucent ink is already
    ///     blended against this colour, so a later lookup over another one
    ///     misses.
    public func store<V: Equatable>(
        identity: ViewIdentity,
        view: V,
        buffer: FrameBuffer,
        contextWidth: Int,
        contextHeight: Int,
        gradientFrame: GradientFrame? = nil,
        surfaceBackground: Color? = nil
    ) {
        store(
            identity: identity, view: view, buffer: buffer,
            contextWidth: contextWidth, contextHeight: contextHeight,
            gradientFrame: gradientFrame, surfaceBackground: surfaceBackground,
            recorded: (effects: [], scope: .none, lease: nil))
    }

    /// Stores a rendered buffer with the registrations to make again on a hit.
    ///
    /// - Parameter recorded: What the render recorded besides its buffer: the
    ///   replayable registrations it made into its own key channels, in order,
    ///   and where they were made (`.none` when there are none); and the lease
    ///   of the computation that drew it (``ObservationLeases/endComputation(_:)``),
    ///   which the entry keeps so the observation scopes that computation
    ///   armed live as long as the entry does — a store that keeps a result
    ///   says what it keeps with it. One parameter, as what one render recorded
    ///   is only ever meaningful together.
    package func store<V: Equatable>(
        identity: ViewIdentity,
        view: V,
        buffer: FrameBuffer,
        contextWidth: Int,
        contextHeight: Int,
        gradientFrame: GradientFrame?,
        surfaceBackground: Color?,
        recorded: (effects: [EffectJournal.Entry], scope: EffectScope, lease: ObservationLease?),
        revalidation: Revalidation? = nil,
        slot: Int = 0
    ) {
        noteStore()
        let hash = identity.structuralHash ^ slot
        if slot != 0 { plainMemo.lastStored = hash }
        let key =
            !recorded.effects.isEmpty && recorded.scope.isBackdrop
            ? Self.backdropKey(hash) : hash
        entries[key] = CacheEntry(
            identity: identity,
            viewSnapshot: view,
            buffer: buffer,
            contextWidth: contextWidth,
            contextHeight: contextHeight,
            gradientFrame: gradientFrame,
            surfaceBackground: surfaceBackground,
            effects: recorded.effects,
            effectScope: recorded.scope,
            drawnAt: frameInstant,
            lease: recorded.lease,
            revalidation: revalidation
        )
        logDebug("STORE \(identity.path)")
    }

    /// Whether a rendered buffer may be stored — the conditions every memo has
    /// to satisfy before a frame it produced can be served again.
    ///
    /// One predicate because there were two, five conditions each, and they
    /// differed by one: `_MemoizedRow` was missing the uncomparable-environment
    /// clause `EquatableView` had, so a `ForEach` row under a non-`Equatable`
    /// environment injection cached a buffer that nothing could invalidate.
    ///
    /// - **A measure pass** produces an INCOMPLETE buffer — interactive
    ///   controls suppress their hit-test regions while measuring — and it
    ///   CLOBBERS, since a non-`Layoutable` ancestor renders its children once
    ///   per measure and again per render at a different size.
    /// - **An overlay** is a layer this buffer has not composited yet: what it
    ///   draws, and where, is settled by the frame rather than by this subtree.
    ///   Hit-test **regions** were refused here too, for a reason that no
    ///   longer holds — a region names its handler by an id, that id is the
    ///   control's own (`MouseHandlerIDTable`), and the closure behind it is
    ///   registered again on every hit from the effect journal.
    /// - **A volatile read** means the next frame differs even though the value
    ///   compares equal — a cached `Spinner` would freeze.
    /// - **An invalidation during the render** — an environment change or a
    ///   `ScrollViewReader` publish calling `clearAffected` synchronously; NOT
    ///   a `@State` write, which is queued and drained at the next pass —
    ///   already cleared this entry; storing now would resurrect the
    ///   pre-clear buffer.
    /// - **An uncomparable environment value** could change under the subtree
    ///   with nothing to notice, the cache key being free of the environment
    ///   precisely because the modifier compares.
    /// - **A draw nobody keeps** (``StateStorage/isDrawingThrowaway``): a row
    ///   of a lazy stack drawn only to see whether Tab can stop at it, or to
    ///   find the row a waiting focus value binds. Nothing draws it on the
    ///   next frame, so the entry lived one frame to be pruned on the next: a
    ///   Tab past 100,000 rows stored 60,000 entries, and the still frame after
    ///   it spent 100 ms freeing them.
    public static func isStorable(
        buffer: FrameBuffer,
        context: RenderContext,
        readVolatile: Bool,
        invalidatedDuringRender: Bool
    ) -> Bool {
        !context.isMeasuring
            && buffer.overlays.isEmpty
            && !readVolatile
            && !invalidatedDuringRender
            && !context.environment.hasUncomparableEnvironmentValue
            && context.stateStorage?.isDrawingThrowaway != true
    }

    /// The memoized measurement for `key`, or `nil` when there is none or the
    /// view value has changed.
    ///
    /// Three callers: `measureValueMemoized`, which both ``EquatableView`` and
    /// `_MemoizedRow` reach — they were the same code written twice — and two
    /// containers that keep a width of their own here, a hugging `List`'s widest
    /// row (through `lookupHeldSize(key:view:)`, for its lapse) and a
    /// `Table`'s `.fit` column. Each checks what it is served under
    /// ``verifiesMeasureMemo`` (`verifyServedSize`), since nothing here can.
    ///
    /// The measure-side counterpart to ``lookup(identity:view:contextWidth:contextHeight:gradientFrame:surfaceBackground:)``.
    /// Both the key and the value are checked: `key` covers the identity and
    /// the proposal, and `view` — compared with `==` against the snapshot
    /// taken when the size was stored — covers the content, so a row whose
    /// data changed re-measures even though it sits at the same identity under
    /// the same proposal.
    ///
    /// Unlike the buffer cache this is safe to populate from a measure pass:
    /// entries are keyed by proposal, so a measure cannot overwrite what a
    /// render stored (see ``store(identity:view:buffer:contextWidth:contextHeight:gradientFrame:surfaceBackground:)``,
    /// which must not be called while measuring).
    ///
    /// - Parameters:
    ///   - key: Identity plus the proposal the size was measured under.
    ///   - view: The current view value, compared against the stored snapshot.
    /// - Returns: The cached size, or `nil` on a miss.
    ///   A size stored with a lapse is a miss from the frame drawn at that
    ///   instant on (`holds(lapsingAt:)`).
    public func lookupSize<V: Equatable>(key: SizeKey, view: V) -> ViewSize? {
        lookupHeldSize(key: key, view: view)?.size
    }

    /// Stores a memoized measurement — see ``lookupSize(key:view:)`` for who
    /// asks. `lapsingAt` is `SizeHold.lapsesAt`, for the stores that honour
    /// one; every other store keeps the size until the cache drops it.
    ///
    /// Holds no observation lease: for a size measured outside any computation
    /// the cache's walks open. The kept sizes the framework measures are
    /// stored with the lease of the measure that found them
    /// (the package `storeSize(key:identity:view:size:lapsingAt:lease:)`).
    public func storeSize<V: Equatable>(
        key: SizeKey, identity: ViewIdentity, view: V, size: ViewSize, lapsingAt: Date? = nil
    ) {
        storeSize(key: key, identity: identity, view: view, size: size, lapsingAt: lapsingAt, lease: nil, revalidation: nil)
    }

    /// Stores a memoized measurement with the lease of the measure that found
    /// it (``ObservationLeases/endComputation(_:)``), which the entry keeps so
    /// the scopes that measure armed live as long as the size does. No
    /// default: a store that keeps a result must say what it keeps with it.
    package func storeSize<V: Equatable>(
        key: SizeKey, identity: ViewIdentity, view: V, size: ViewSize, lapsingAt: Date? = nil,
        lease: ObservationLease?, revalidation: Revalidation? = nil
    ) {
        noteStore()
        sizeEntries[key] = SizeEntry(
            viewSnapshot: view, size: size, identity: identity, lapsesAt: lapsingAt, lease: lease,
            revalidation: revalidation)
    }

    /// Looks up this pass's memoized `measureChild` result.
    ///
    /// Two ways to hit. The same question asked twice — same width form, same
    /// vertical budget — is the memo's original job. The second is the point of
    /// ``ViewSize/isNaturalSize``: a stored answer that no budget shaped may
    /// answer a query under a *different* budget, provided that budget is at
    /// least as tall as the answer, since a clamp that did not bite at the
    /// stored height cannot bite at a budget above it either.
    ///
    /// - Parameters:
    ///   - key: What is being measured, and at what width.
    ///   - proposalWidthWasSpecified: Whether this query proposed the width.
    ///   - proposalHeight: This query's proposed height, if any.
    ///   - availableHeight: This query's available height.
    ///   - verticalBudget: `min(proposalHeight ?? .max, availableHeight)` — the
    ///     tallest answer this query could accept unclamped.
    public func lookupMeasure(
        key: MeasureKey,
        proposalWidthWasSpecified: Bool,
        proposalHeight: Int?,
        availableHeight: Int,
        verticalBudget: Int
    ) -> ViewSize? {
        if let entry = measureEntries[key],
            (entry.size.isNaturalSize && entry.size.height <= verticalBudget)
                || (entry.proposalWidthWasSpecified == proposalWidthWasSpecified
                    && entry.proposalHeight == proposalHeight
                    && entry.availableHeight == availableHeight)
        {
            measureHits += 1
            measureMemoTotals.hits &+= 1
            if entry.leaseIndex >= 0 { leases.use(passLeases[Int(entry.leaseIndex)]) }
            return entry.size
        }
        measureMisses += 1
        measureMemoTotals.misses &+= 1
        return nil
    }

    /// ``storeMeasure(key:proposalWidthWasSpecified:proposalHeight:availableHeight:size:measuring:)``
    /// with the lease of the measure that found `size` — the per-pass slot
    /// `measureChild` opens around a miss — which a later hit this pass hands
    /// to the computation it serves.
    package func storeMeasure<Value>(
        key: MeasureKey,
        proposalWidthWasSpecified: Bool,
        proposalHeight: Int?,
        availableHeight: Int,
        size: ViewSize,
        lease: ObservationLease?,
        measuring value: Value
    ) {
        measureMemoStores &+= 1
        unsafe measuredValues.keep(value)
        var leaseIndex: Int32 = -1
        if let lease {
            leaseIndex = Int32(truncatingIfNeeded: passLeases.count)
            passLeases.append(lease)
        }
        let entry = MeasureEntry(
            proposalWidthWasSpecified: proposalWidthWasSpecified,
            proposalHeight: proposalHeight,
            availableHeight: availableHeight,
            size: size,
            leaseIndex: leaseIndex)
        // `updateValue` so the common case is ONE dictionary access: the key
        // carries a `ViewIdentity`, whose hashing and structural comparison are
        // the most expensive thing here, and a read-then-write to decide the
        // rare demotion below paid for them twice on every measured view.
        if let previous = measureEntries.updateValue(entry, forKey: key),
            previous.size.isNaturalSize, !size.isNaturalSize
        {
            measureEntries[key] = previous
        }
    }

    /// Counts a measure the memo could not key: see ``measureMemoBypasses``.
    func noteMeasureMemoBypass() {
        measureMemoBypasses &+= 1
    }

    /// Counts a resolution the memo could not key: see
    /// ``childViewsMemoBypasses``.
    func noteChildViewsMemoBypass() {
        childViewsMemoBypasses &+= 1
    }

    /// The children a stack resolved earlier this pass for the same content
    /// value, or `nil`. See `resolveChildViews(from:context:)`.
    public func lookupChildViews(key: ChildViewsKey) -> [ChildView]? {
        guard let entry = childViewEntries[key] else {
            childViewsMemoTotals.misses &+= 1
            return nil
        }
        childViewsMemoTotals.hits &+= 1
        return entry.children
    }

    /// Remembers a stack's resolved children for the rest of the pass, and
    /// keeps the content value `key` was made from alive with them (see
    /// `ChildViewsEntry`).
    public func storeChildViews(key: ChildViewsKey, children: [ChildView], resolvedFrom content: Any) {
        childViewEntries[key] = ChildViewsEntry(children: children, content: content)
    }

    /// Marks an identity as active during the current render pass.
    ///
    /// Identities not marked active by the end of the render pass
    /// are candidates for garbage collection.
    ///
    /// - Parameter identity: The view identity to mark as active.
    public func markActive(_ identity: ViewIdentity) {
        activeIdentities.insert(identity)
    }

    /// Declares that everything cached *below* `root` is still live, without
    /// visiting it.
    ///
    /// A cache hit at an `.equatable()` view returns its stored buffer and skips
    /// the subtree entirely, so no view inside ever reaches ``markActive(_:)``.
    /// Without this the nested entries look absent from the tree and
    /// ``removeInactive()`` collects them — so the first frame the *outer* value
    /// changes, every inner entry has to be rendered from scratch even though
    /// none of them changed. The steady state was one entry where there should
    /// have been two.
    ///
    /// The twin of `StateStorage.retainSubtree(_:)`, which already protects the
    /// `@State` inside a cached subtree for exactly the same reason; per-pass in
    /// the same way, so a subtree that stops being declared becomes collectable
    /// on the next frame.
    ///
    /// - Parameter root: The cached view's own identity.
    public func retainSubtree(_ root: ViewIdentity) {
        retainedSubtreeRoots.append(root)
    }

    /// Begins a new render pass by draining any deferred `@State` invalidations,
    /// clearing the active identity set, and snapshotting the current stats for
    /// per-frame delta calculation.
    public func beginRenderPass() {
        // The claim moved — a different host is being rendered as — so every
        // memoized size was measured against a width that no longer applies.
        // Or the terminal reported different colours, so every buffer that
        // spelled or blended the ones before is stale. Its sizes are not, but
        // both events are rare enough that one clear of everything is simplest.
        // Checked once per pass rather than per lookup: the width moves only in
        // the diagnostic app that switches hosts at runtime, and the colours
        // only when the terminal reports them.
        let widthMoved = measuredUnderWidthGeneration != TerminalWidthTraits.generation
        let coloursMoved = renderedUnderTerminalColorsGeneration != TerminalColors.generation
        let now = RenderedUnder.now
        // An empty cache draws its first pass under whatever answers it finds.
        if renderedUnder == nil { renderedUnder = now }
        if widthMoved || coloursMoved || now != renderedUnder || clearsAtNextPass {
            measuredUnderWidthGeneration = TerminalWidthTraits.generation
            renderedUnderTerminalColorsGeneration = TerminalColors.generation
            renderedUnder = now
            clearsAtNextPass = false
            clearAllAsPassBegins()
        }

        // Snapshot stats *before* the drain so the deferred clears it applies
        // count toward this frame's delta (they are the first thing this frame
        // does). Then apply invalidations enqueued — possibly off the main actor
        // — by `@State` writes since the last frame, on the main actor, before
        // this frame reads the cache.
        statsAtFrameStart = stats
        // Before the drain: the drain's own invalidations belong to the frame
        // that requested them, not to this one.
        bodyMutationDiagnostic?.beginFrame()
        drainPendingInvalidations()
        pruneWitness.adopt(active: &activeIdentities, roots: &retainedSubtreeRoots)
        activeIdentities.removeAll(keepingCapacity: true)
        retainedSubtreeRoots.removeAll(keepingCapacity: true)
        frameCounter &+= 1
        // The measure memo is this frame's scratch space and nothing more.
        measureScratch.endOfPass(&measureEntries)
        unsafe measuredValues.release()
        forgetPassCompositions()
        valueHashPlans.forgetElementDigests()
        bodyKeep.beginPass()
        passLeases.removeAll(keepingCapacity: true)
        revalidation.beginPass()
        plainMemo.beginPass()
        childViewScratch.endOfPass(&childViewEntries)
        measureHits = 0
        measureMisses = 0
    }

    /// Starts a walk of the frame made again within the pass, for what the
    /// effects of the walk before it wrote (`FrameSettling`): the writes are
    /// applied — what they invalidated is dropped, as at a pass's start — and
    /// the pass's measure memos are emptied, since a view whose value is the
    /// same bytes may now read different state, and so measure differently.
    /// What the pass has marked active, and the leases its measures hold,
    /// stand: a walk made again prunes nothing the walk before kept alive.
    package func beginRewalk() {
        drainPendingInvalidations()
        // A walk of its own for the noted values: the slots answer a repeat
        // visit without comparing (`noteAppliedEnvironment`), and in this walk
        // a value moved by what the effects wrote — a `GeometryReader`'s size,
        // beside a sidebar an `onAppear` widened — is handed in afresh. Left at
        // the pass's count, every slot the walk before visited answered
        // unchanged whatever it was handed, the memos below it were served the
        // first walk's picture, and that was the frame written (VIEWR-2,
        // 2026-11-20).
        frameCounter &+= 1
        // And the re-checks arm afresh: the effects may have fired their scopes.
        revalidation.beginWalk()
        resetWalkScratch()
    }

    /// Drops pass-scoped measure/body-keep scratch before re-walking the tree
    /// or a rolled-back subtree within the same render pass.
    private func resetWalkScratch() {
        measureEntries.removeAll(keepingCapacity: true)
        unsafe measuredValues.release()
        forgetPassCompositions()
        valueHashPlans.forgetElementDigests()
        childViewEntries.removeAll(keepingCapacity: true)
        bodyKeep.reset()
    }

    /// Rolls back cached entries for a subtree whose walk registrations were
    /// rewound (`RenderWalkCheckpoint.rollBack(context:)`), advancing
    /// ``frameCounter`` so the second drawing re-compares applied environment
    /// values and erased content instead of short-circuiting on the discarded
    /// drawing's frame count.
    package func rollBackSubtree(at identity: ViewIdentity) {
        clearAffected(by: identity)
        frameCounter &+= 1
        revalidation.forgetVerifiedRoots()
        resetWalkScratch()
    }

    /// ``removeInactive()``, then lets go now of the identities the pass
    /// marked when they can spare the next pass's prune nothing, rather than
    /// in a later frame (``PruneWitness/letGo(of:entryCount:)``). For the run
    /// loop, whose passes prune once: a prune after it in the same pass would
    /// find nothing marked.
    package func removeInactiveLettingGoOfMarks() {
        removeInactive()
        pruneWitness.letGo(of: &activeIdentities, entryCount: entries.count + sizeEntries.count)
    }

    /// Removes cache entries for views no longer in the tree.
    ///
    /// Any entry whose identity was not marked active during this render pass
    /// is removed. Prevents memory leaks from permanently removed views.
    public func removeInactive() {
        bodyKeep.reset()
        var retainedChecks = 0
        // The pass's retained roots, indexed for the prune: it asks of every
        // unmarked entry where it walks them (``PruneWitness``), and so does a
        // pass the environment slots are swept on. Sized by the last walk's
        // asks for those: a page asks much the same of every frame, and a big
        // cache whose entries were all marked asks nothing. A prune that skips
        // the walk asks only of what else it prunes — the interned ids no walk
        // asked for, a handful — and sizing for the walk there was most of a
        // still frame's end (STILL-PASS: see `RetainedSubtreeIndex.isBuilt`).
        let walks = pruneWalks(active: activeIdentities, roots: retainedSubtreeRoots)
        var retained = RetainedSubtreeIndex(
            roots: retainedSubtreeRoots,
            expectedChecks: walks || frameCounter &- lastSlotSweepFrame >= Self.slotSweepInterval
                ? pruneWitness.expectedChecks : 0)
        // Read once: a read of a class's stored property is checked for
        // exclusivity at run time, and this one was read once per entry.
        let active = activeIdentities
        func isLive(_ identity: ViewIdentity) -> Bool {
            if active.contains(identity) { return true }
            retainedChecks += 1
            return retained.retains(identity)
        }
        // Over the PAIRS, not the keys: a key is now just a hash, and `isLive`
        // needs the chain `retained.retains` climbs, which lives in the entry.
        // Collect-then-remove is kept, so nothing mutates the dictionary mid-walk.
        // A suspect still unresolved at the pass's end goes too, unless it is
        // below an entry a re-check found unchanged (`VerifiedSubtrees`, why it
        // is sound there): then it is unmarked and kept, an ordinary entry. A
        // pane re-checked and served after its page's write kept nothing below
        // it, and the next change inside the pane drew every row again
        // (VIEWR-4, O-21, 2026-11-23). Kept MARKED, every suspect was walked by
        // every drain after (measured on `scrollfollow`: 2.6× the entries a
        // clear visited, the sizes at proposals nobody asked again), for a
        // re-check that may never come; so the rest still go, as the hard drain
        // would have dropped them. The A/B of keeping these is in
        // `Documentation/Historical/State and dynamic properties/When a body
        // runs - the plain-body memo.md` (O-21).
        //
        // Not at all when the pass changed nothing a verdict reads: every
        // entry is live again (`PruneWitness`). A page served whole from a
        // memo marks next to nothing, and every entry kept below it was
        // asked about, and kept, on every frame.
        let (staleKeys, staleSizeKeys) = walks ? staleEntryKeys(isLive: isLive) : ([], [])
        for key in staleKeys { entries.removeValue(forKey: key) }
        for key in staleSizeKeys { sizeEntries.removeValue(forKey: key) }
        // Ids interned per identity go the same way, and by the same rule: a
        // handler id baked into a stored buffer's regions must still name its
        // control for as long as that buffer can be served, so retention — not
        // merely "something asked for it this pass" — is what keeps one.
        //
        // And the identity itself counts, as it does for the entries above: a
        // memo marks its own identity active and retains strictly BELOW it, so
        // an id interned AT a served memo's identity — a modifier written
        // outermost on a `ForEach` row, which a `Renderable` row memo shares
        // its identity with — asked for nothing and was covered by nothing.
        // Dropped on the first frame it was served, it came back under a new
        // id on the row's next miss: a scroll visibility observer on screen
        // was told it appeared and that its old id had left (SCROLL-2), and a
        // tap's region named no control while the row was served.
        internedIDTable?.pruneInternedIDs { active.contains($0) || retained.retains($0) }
        lastPrune = (
            renderEntries: entries.count + staleKeys.count, sizeEntries: sizeEntries.count + staleSizeKeys.count,
            retainedChecks: retainedChecks, prunedRender: staleKeys.count, prunedSizes: staleSizeKeys.count)
        pruneWitness.noteChecks(retainedChecks)
        // The frame just drawn is on screen, and the one before it lets go of
        // what it observed — after the prune, so what the prune dropped is
        // released with it.
        for index in passLeases.indices { passLeases[index] = nil }
        leases.endPass { retained.retains($0) }
        // And the environments this pass's stamps were memoized by, which hold
        // this cache: kept to the next pass, they were a cycle with it.
        revalidation.endPass()
        // Environment slots are pruned by pass number, not by `activeIdentities`
        // — only memoizing views mark themselves active, and an environment
        // modifier is not one, so an identity check would drop every slot on
        // every frame and the comparison above could never fire.
        //
        // But NOT a slot inside a subtree a memo served this pass. Nothing
        // below a hit is visited, so its slots go unseen while the entries they
        // guard are retained (`retainSubtree`). Pruned, such a slot came back as
        // `.first` the next time the subtree rendered — and `.first` clears
        // nothing, so an inner memo served what it had drawn under the OLD
        // value: an outer row re-rendered for a new tint, its inner rows still
        // in the old one. So a slot is kept for as long as anything cached below
        // it is live.
        //
        // And only every `slotSweepInterval` passes, because the liveness check
        // is the price: every slot inside a served row is unseen on every frame
        // it is served, and asking each whether it is retained, every frame,
        // was +10.9% on `menus`. Keeping a dead slot a while is safe — at worst
        // it answers `.changed` for a subtree that returns, one conservative
        // clear — where dropping a live one is not. Sweeping periodically also
        // spares the frames between sweeps the walk over the whole table that
        // pruning by pass number made on every one of them.
        guard frameCounter &- lastSlotSweepFrame >= Self.slotSweepInterval else { return }
        lastSlotSweepFrame = frameCounter
        var staleSlots: [EnvironmentSlot] = []
        for (slot, applied) in appliedEnvironment
        where applied.lastSeenFrame < frameCounter && !isLive(slot.identity) {
            staleSlots.append(slot)
        }
        for slot in staleSlots { appliedEnvironment.removeValue(forKey: slot) }
        var staleErasures: [Int] = []
        for (key, erased) in erasedContent
        where erased.lastSeenFrame < frameCounter && !isLive(erased.identity) {
            staleErasures.append(key)
        }
        for key in staleErasures { erasedContent.removeValue(forKey: key) }
        var staleHosts: [ViewIdentity] = []
        for (host, record) in hostedMembers where record.lastSeenFrame < frameCounter && !isLive(host) {
            staleHosts.append(host)
        }
        for host in staleHosts { forgetHost(host) }
    }

    /// How many passes apart ``removeInactive()`` sweeps the environment slots
    /// — see there.
    package static var slotSweepInterval: UInt64 { 64 }

    /// Clears all cached entries.
    ///
    /// Called by `RenderLoop` when global environment values change
    /// (theme, appearance) that affect all views simultaneously.
    /// For state changes that only affect a subtree, prefer
    /// ``clearAffected(by:keepingSizes:includingDescendants:)``.
    public func clearAll() {
        clearGeneration &+= 1
        invalidationGeneration &+= 1
        stats.clears &+= 1
        logDebug("CLEAR ALL (\(entries.count) entries)")
        plainMemo.noteCleared()
        entries.removeAll(keepingCapacity: true)
        sizeEntries.removeAll(keepingCapacity: true)
    }

    /// Removes all cached entries, resets GC state, and clears statistics.
    public func reset() {
        entries.removeAll()
        sizeEntries.removeAll()
        plainMemo.frameBodies.dropAll()
        plainMemo.layerComposites.dropAll()
        leases.reset()
        activeIdentities.removeAll()
        retainedSubtreeRoots.removeAll()
        pruneWitness.reset()
        appliedEnvironment.removeAll()
        lastSlotSweepFrame = frameCounter
        erasedContent.removeAll()
        hostedMembers.removeAll()
        hostsByAncestor.removeAll()
        revalidation.endPass()
        revalidation.stamps.forgetCarriedAnchor()
        stats = Stats()
        statsAtFrameStart = Stats()
    }

    /// Resets the cumulative statistics counters to zero.
    public func resetStats() { stats = Stats() }

    /// Logs a per-frame summary to stderr if debug logging is enabled.
    ///
    /// Call this at the end of each render pass (after ``removeInactive()``)
    /// to emit a one-line summary showing **this frame's** cache activity
    /// (delta since ``beginRenderPass()``) plus the current entry count.
    public func logFrameStats() {
        guard Self.debugEnabled else { return }
        let frame = stats.delta(since: statsAtFrameStart)
        let rate =
            frame.lookups > 0
            ? "\(Int(clamping: (frame.hitRate * 100).rounded(.toNearestOrEven)))%"
            : "n/a"
        // One literal rather than a `+` chain of interpolations, which cost
        // this body most of its type-checking time.
        logDebug(
            """
            FRAME — hits: \(frame.hits), misses: \(frame.misses), \
            stores: \(frame.stores), clears: \(frame.clears), \
            subtreeClears: \(frame.subtreeClears), \
            entries: \(entries.count), hit rate: \(rate) | \
            MEASURE hits: \(measureHits) misses: \(measureMisses) \
            entries: \(measureEntries.count) | \
            PRUNE render: \(lastPrune.renderEntries) sizes: \(lastPrune.sizeEntries) \
            retainedChecks: \(lastPrune.retainedChecks) \
            dropped: \(lastPrune.prunedRender)+\(lastPrune.prunedSizes)
            """
        )
    }
}

// MARK: - Process-Wide Answers

extension RenderCache {
    /// What a render reads from process-wide answers and bakes into what it
    /// draws: the colour depth, which decides how every colour is spelled and
    /// how a blend is quantised; whether the terminal takes OSC 8 links and
    /// Kitty pictures, which decide whether a `Link` emits one and whether a
    /// picture is placed or drawn in glyphs; whether a glyph over a frosted
    /// picture can stand on the picture itself; and whether it draws
    /// hairlines, which decides whether a list's separator takes a row of its
    /// own.
    ///
    /// None has a generation, and each can change while an app runs — a
    /// runtime `ColorDepth.cap`, a diagnostic override — or for one task, under
    /// the task-local pins tests use. A buffer served across the change drew
    /// the old answer: under a 256-colour cap, a memo went on spelling its
    /// colours in truecolor. So ``beginRenderPass()`` reads the effective
    /// answers, pins included, and clears everything when they moved.
    ///
    /// Links and pictures are a margin today — both renders declare side
    /// effects, so neither is ever stored — kept because six reads a pass is
    /// nothing, and a memo that could hold one some day would otherwise
    /// inherit the hole. Hairlines are not a margin: the answer changes what a
    /// list's separator costs, a row or none, in rows a memo does store.
    ///
    /// `package`, for a harness that draws only the frames an app asks for
    /// (`HeadlessApp`): a test's pin asks the app for nothing, yet changes
    /// what its next frame draws, so the harness compares these with the ones
    /// its last frame was drawn under.
    package struct RenderedUnder: Equatable {
        var colorDepth: ColorDepth
        var hyperlinks: Bool
        var pictures: Bool
        var compressedPictures: Bool
        var picturesUnderText: Bool
        var hairlines: Bool

        /// The answers in force on this task, its pins included.
        package static var now: Self {
            Self(
                colorDepth: ColorDepth.current, hyperlinks: TerminalHyperlink.isSupported,
                pictures: KittyGraphics.isSupported, compressedPictures: KittyGraphics.isCompressionSupported,
                picturesUnderText: KittyGraphics.isPictureUnderTextSupported,
                hairlines: KittyGraphics.isHairlineSupported)
        }
    }
}

// MARK: - Private Helpers

extension RenderCache {
    /// Writes a debug message to stderr when `TUI_DEBUG_RENDER=1` is set.
    ///
    /// Uses stderr so debug output never interferes with the terminal UI
    /// rendered on stdout. Redirect with `2>render.log` to capture.
    func logDebug(_ message: @autoclosure () -> String) {
        guard Self.debugEnabled else { return }
        StandardError.write("[RenderCache] \(message())\n")
    }
}
