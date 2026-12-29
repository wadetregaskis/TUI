//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCache+Revalidation.swift
//
//  What a render cache keeps to re-check a row instead of dropping it.
//
//  Option C serves a memoized row after a parent's write when the row's
//  rebuilt value and its environment compare equal to what it was drawn
//  from. Everything the cache keeps for that lives in one object, held in one
//  stored property of the cache, so each piece added is a field here and not
//  another stored property on a class already at its file's length ceiling.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// The cache's state for re-checking rows.
///
/// A class held by a `let`: reading a field reaches it through a pointer the
/// cache never reassigns. Main-actor only, as the cache's tables are.
package final class RevalidationState {
    /// What each row type can hold, walked once per type: whether a row of it
    /// can be re-checked by its value at all. See ``TypeWalk``.
    package var typeWalk = TypeWalk()

    /// The environments rows were drawn under, as compared: what tells
    /// whether a row would be drawn differently under the environment it
    /// would get now. See ``EnvironmentStamp``.
    package let stamps = EnvironmentStamps()

    /// The environments this pass's stacks made from another by one write,
    /// so siblings making the same write share one copy — see
    /// ``DerivedEnvironments``. Here because they are kept and let go exactly
    /// as the stamps' environments are, for the pass and no longer: an
    /// environment holds the cache, and kept past a pass, a cycle with it.
    package let derivedEnvironments = DerivedEnvironments()

    // Option C, step C4b: the re-check that needs the stamps.
    /// Whether every value-memo store stamps the environment it was drawn
    /// under, so the stamps' counts say which keys would keep rows from being
    /// re-checked (`Stress --census`). Off, nothing is stamped: no store does
    /// so until the re-check needs it.
    package var countsStamps = false

    /// What the soft drain and the lookups have done, for the census and
    /// the tests.
    package var counts = Counts()

    /// See ``counts``.
    package struct Counts: Equatable {
        /// Stores that recorded what they were drawn from and under.
        package var stamped = 0
        /// Entries a soft drain kept, marked suspect.
        package var suspectsMarked = 0
        /// Entries a soft drain dropped below a soft writer, because they
        /// recorded nothing to re-check them by.
        package var unstampedDropped = 0
        /// Suspects dropped when they were looked up without being re-checked.
        package var suspectsDropped = 0
        // Option C, step C4c.
        /// Suspects re-checked and found unchanged: served.
        package var rechecked = 0
        /// Suspect sizes whose environment differed only in ink: served, as a
        /// size is the same under any (``_InkEnvironmentKey``). Counted in
        /// ``rechecked`` too.
        package var servedApartFromInk = 0
        /// Suspects whose rebuilt value differed from what they were drawn from.
        package var unequalValues = 0
        /// Suspects whose environment, or modifier depth, differed.
        package var unequalEnvironments = 0
        /// Suspects never looked up, kept at the prune because they were below
        /// an entry a re-check found unchanged (``VerifiedSubtrees``).
        package var suspectsKept = 0
        /// Re-checks that took the row an earlier one in the walk built, rather
        /// than building it again (``rowBuiltOncePerWalk(by:at:build:)``).
        package var rebuildsShared = 0
        /// Re-checks that found the row's builder captures nothing and is the
        /// one that built the row the entry was drawn from, from an equal key:
        /// served without building or comparing the row (``PureRowBuilder``).
        /// Counted in ``rechecked`` too.
        package var builtFromKey = 0
        /// Re-checks that took the verdict an earlier one in the walk reached
        /// comparing the same rebuilt row with the same snapshot, rather than
        /// comparing them again (``RebuiltRowVerdict``).
        package var comparisonsShared = 0
    }

    // Option C, step C4c.
    /// Whether a suspect is re-checked and served when it is unchanged,
    /// rather than dropped as a hard drain would have dropped it. On, now
    /// that every framework environment class has a decision
    /// (`EnvironmentClassAuditTests`); `TUI_OPTION_C=0` turns it off, to
    /// compare a frame drawn without it.
    package var servesRechecked = RevalidationState.servesRecheckedByDefault

    /// Why re-checks found environments unequal, by the first key that
    /// differed — or `depth` and `uncomparable` — when ``countsStamps`` is on
    /// (the census): what to make neutral, project or audit next.
    package private(set) var unequalEnvironmentReasons: [String: Int] = [:]

    func noteUnequalEnvironment(_ reason: @autoclosure () -> String) {
        guard countsStamps else { return }
        unequalEnvironmentReasons[reason(), default: 0] += 1
    }

    private static let servesRecheckedByDefault =
        ProcessInfo.processInfo.environment["TUI_OPTION_C"] != "0"

    /// The passes begun: what a cooldown is counted in.
    private var pass = 0

    /// The identities a re-check found unchanged this pass, `false` once one
    /// there found otherwise: the roots the prune keeps suspects below
    /// (``VerifiedSubtrees``). See `RenderCache+VerifiedSubtrees.swift`.
    var verifiedRoots: [ViewIdentity: Bool] = [:]

    /// The lease the walk's re-checks arm their rebuilds' scopes under, made
    /// by the first (``walkRebuildLease()``): one for the walk, not one a row.
    /// See `RenderCache.recheckRow`.
    private var rebuildLease: ObservationLease?

    /// The rows, by identity hash, whose rebuild a re-check has observed this
    /// walk: a row is looked up by its measure and by its draw, often more
    /// than once a walk, and one scope over its builder's reads is enough.
    var rearmedRows: Set<Int> = []

    /// The rows the walk's re-checks built, by identity hash, each with what
    /// built it, held (a ``RebuiltRow``): a later re-check of the row in the
    /// walk, its draw's after its measure's, takes it where the same builder
    /// would build it again (``rowBuiltOncePerWalk(by:at:build:)``). Emptied
    /// as the walk starts and as the pass ends, so nothing is kept past a pass.
    private var rebuiltRows: [Int: AnyObject] = [:]

    /// What the last ``rowBuiltOncePerWalk(by:at:build:)`` handed back, read
    /// and cleared by the re-check that called it (`RenderCache.recheckRow`),
    /// which compares by it once a walk (``RebuiltRowVerdict``).
    var lastRebuilt: RebuiltRowVerdict?

    /// The last snapshot given out (``newSnapshotID()``).
    private var lastSnapshotID: UInt64 = 0

    /// A snapshot's name, never given before: what tells two records whose
    /// snapshots are copies of one value (``RenderCache/Revalidation/snapshotID``).
    func newSnapshotID() -> UInt64 {
        lastSnapshotID &+= 1
        return lastSnapshotID
    }

    /// The walk's rebuild lease, made on first use.
    func walkRebuildLease() -> ObservationLease {
        if let rebuildLease { return rebuildLease }
        let made = ObservationLease()
        rebuildLease = made
        return made
    }

    /// Starts a walk: its re-checks arm afresh, under a lease of their own.
    /// At each pass (``beginPass()``) and each walk a pass makes again, since
    /// what the walk before's effects wrote may have fired its scopes.
    package func beginWalk() {
        rebuildLease = nil
        if !rearmedRows.isEmpty { rearmedRows.removeAll(keepingCapacity: true) }
        if !rebuiltRows.isEmpty { rebuiltRows.removeAll(keepingCapacity: true) }
    }

    /// The row `builder` builds at `identity` for a re-check: the one a
    /// re-check built earlier in the walk, when that one's builder builds what
    /// `builder` would (``_RebuildsRowsOnce/buildsSameRow(as:)``); otherwise
    /// `build`'s, kept with `builder` for the next. See
    /// `_MemoizedRow.rebuiltContent(at:)`.
    @MainActor package func rowBuiltOncePerWalk<Builder: _RebuildsRowsOnce, Row>(
        by builder: Builder, at identity: ViewIdentity, build: () -> Row
    ) -> Row {
        let key = identity.structuralHash
        if let kept = rebuiltRows[key] as? RebuiltRow<Builder, Row>, kept.identity == identity,
            builder.buildsSameRow(as: kept.builder)
        {
            counts.rebuildsShared &+= 1
            lastRebuilt = kept
            return kept.row
        }
        let row = build()
        let made = RebuiltRow(identity: identity, builder: builder, row: row, snapshotID: newSnapshotID())
        rebuiltRows[key] = made
        lastRebuilt = made
        return row
    }

    // Option C, step C5.
    /// Rows whose value keeps changing, by identity hash: how many re-checks
    /// in a row found the value unequal, and the pass until which the row is
    /// neither recorded nor re-checked. A row that changes every frame — a
    /// churning list — was rebuilt to be compared, found unequal, and drawn
    /// anyway, every frame: +25% on `churn`.
    private var cooldowns: [Int: (run: Int, until: Int)] = [:]

    /// Starts a pass: this pass's stamps, and the cooldowns that have run out.
    package func beginPass() {
        pass &+= 1
        beginWalk()
        forgetVerifiedRoots()
        stamps.beginPass()
        derivedEnvironments.beginPass()
        if pass.isMultiple(of: 64), !cooldowns.isEmpty { cooldowns = cooldowns.filter { $0.value.until >= pass - 64 } }
    }

    /// Ends a pass: this pass's stamps, and the environments they were
    /// memoised by, are let go (``EnvironmentStamps/endPass()``), and the
    /// environments its stacks derived (``DerivedEnvironments/endPass()``).
    package func endPass() {
        forgetVerifiedRoots()
        if !rebuiltRows.isEmpty { rebuiltRows.removeAll(keepingCapacity: true) }
        stamps.endPass()
        derivedEnvironments.endPass()
    }

    /// Whether the row at `identityHash` is cooling down: its stores record
    /// nothing, so a parent's write drops it, unchecked, as it did before.
    package func isCoolingDown(_ identityHash: Int) -> Bool {
        guard !cooldowns.isEmpty, let cooldown = cooldowns[identityHash] else { return false }
        return cooldown.until > pass
    }

    /// Notes a re-check's verdict at `identityHash`: an unequal value extends
    /// the row's run — from the second, a cooldown of 2, 4, 8 … at most 64
    /// passes — and an equal one ends it.
    package func noteVerdict(_ verdict: RecheckVerdict, at identityHash: Int) {
        switch verdict {
        case .unchanged, .unchangedButInk:
            if !cooldowns.isEmpty { cooldowns[identityHash] = nil }
        case .valueChanged:
            let run = (cooldowns[identityHash]?.run ?? 0) + 1
            let until = run >= 2 ? pass + min(64, 1 << min(run - 1, 6)) : pass
            cooldowns[identityHash] = (run, until)
        case .environmentChanged, .off:
            break
        }
    }

    /// What ``eligibility(ofRowsOf:)`` has answered, by type.
    private var eligibilities: [ObjectIdentifier: RowEligibility] = [:]

    /// The `==` of each eligible row type, made once from its metatype: what
    /// a record compares its snapshot by, so a store casts nothing.
    private var equalities: [ObjectIdentifier: (Any, Any) -> Bool] = [:]
    private var lastEqualityType: ObjectIdentifier?
    private var lastEquality: ((Any, Any) -> Bool)?

    package init() {}

    // The render-cache design (Option C), §5.2.
    /// Whether a memoised row whose built view is of `type` can be re-checked
    /// by its value, rather than drawn again, when a parent writes: its view
    /// must be `Equatable` — the re-check is its `==` — and
    /// hold nothing the type walk refuses: a `Binding`, whose value its own
    /// bytes do not say; an existential, which a hand-written `==` over it
    /// cannot see all of; or a type the runtime cannot describe. Or it must be
    /// a wrapper compared by its parts (``_RecheckedByParts``), every one of
    /// which can be re-checked so: the first that cannot answers for the row.
    /// Decided once per type.
    package func eligibility(ofRowsOf type: Any.Type) -> RowEligibility {
        if let known = eligibilities[ObjectIdentifier(type)] { return known }
        let decided: RowEligibility
        if type is any Equatable.Type || type is any _RecheckedByFields.Type {
            decided = typeWalk.verdict(for: type).refusal.map(RowEligibility.refused) ?? .eligible
        } else if let wrapper = type as? any _RecheckedByParts.Type {
            // A part's type is a generic parameter of the wrapper's, so the
            // question never comes back round to a type it is answering.
            decided = wrapper.recheckedPartTypes.lazy.map(eligibility(ofRowsOf:)).first { $0 != .eligible } ?? .eligible
        } else {
            decided = .notEquatable
        }
        eligibilities[ObjectIdentifier(type)] = decided
        return decided
    }

    /// The `==` rows of `type` are compared by, when they can be re-checked
    /// (``eligibility(ofRowsOf:)``); `nil` when they cannot. Made once per
    /// type, by opening its metatype — not by casting each row to
    /// `any Equatable` as it is stored, which cost a dynamic cast per store
    /// (3.9% of a `scrollfollow` frame).
    package func equality(ofRowsOf type: Any.Type) -> ((Any, Any) -> Bool)? {
        let id = ObjectIdentifier(type)
        // The last type asked first: a list stores rows of one type in a run.
        if id == lastEqualityType { return lastEquality }
        defer { lastEqualityType = id }
        if let known = equalities[id] {
            lastEquality = known
            return known
        }
        lastEquality = nil
        guard eligibility(ofRowsOf: type) == .eligible else { return nil }
        guard let equatable = type as? any Equatable.Type else {
            let equal: (Any, Any) -> Bool
            if let fields = type as? any _RecheckedByFields.Type {
                func make<R: _RecheckedByFields>(_: R.Type) -> (Any, Any) -> Bool {
                    { lhs, rhs in
                        guard let left = lhs as? R, let right = rhs as? R else { return false }
                        return R.rowsEqual(left, right)
                    }
                }
                equal = make(fields)
            } else if let wrapper = type as? any _RecheckedByParts.Type {
                // Weakly: this state keeps the closure. A row compared once
                // the state has gone (a record outliving its cache) is unequal.
                func make<P: _RecheckedByParts>(_: P.Type) -> (Any, Any) -> Bool {
                    { [weak self] lhs, rhs in
                        guard let self, let left = lhs as? P, let right = rhs as? P else { return false }
                        return P.partsEqual(left, right, by: RowPartComparison(state: self))
                    }
                }
                equal = make(wrapper)
            } else {
                return nil
            }
            equalities[id] = equal
            lastEquality = equal
            return equal
        }
        // A row of plain data every byte of which is defined is also equal when
        // its bytes are, as an `.equatable()` view's lookup is (O-26): the same
        // bytes build the same row, whatever its `==` says of a NaN.
        let comparesBytes = unsafe ValueHashPlanBuilder().readsWhole(type)
        func make<E: Equatable>(_: E.Type) -> (Any, Any) -> Bool {
            { lhs, rhs in
                guard let left = lhs as? E, let right = rhs as? E else { return false }
                return (comparesBytes && ValueComparison.sameBytes(left, right)) || left == right
            }
        }
        let equal = make(equatable)
        equalities[id] = equal
        lastEquality = equal
        return equal
    }

    /// How a part of each type is compared (``RowPartComparison``), by type.
    private var partKinds: [ObjectIdentifier: RowPartKind] = [:]

    /// Whether the parts of type `type` at `lhs` and `rhs` compare equal, by
    /// the rules a row of that type is re-checked by: `false` for a type a row
    /// of which cannot be (``eligibility(ofRowsOf:)``).
    func partsEqual(
        _ type: Any.Type, _ lhs: UnsafeRawPointer, _ rhs: UnsafeRawPointer, by parts: RowPartComparison
    ) -> Bool {
        unsafe partKind(of: type).equal(lhs, rhs, by: parts)
    }

    private func partKind(of type: Any.Type) -> RowPartKind {
        let id = ObjectIdentifier(type)
        if let known = partKinds[id] { return known }
        let kind: RowPartKind =
            if eligibility(ofRowsOf: type) != .eligible {
                .none
            } else if let equatable = type as? any Equatable.Type {
                .equatable(equatable, comparesBytes: unsafe ValueHashPlanBuilder().readsWhole(type))
            } else if let fields = type as? any _RecheckedByFields.Type {
                .fields(fields)
            } else if let wrapper = type as? any _RecheckedByParts.Type {
                .parts(wrapper)
            } else {
                .none
            }
        partKinds[id] = kind
        return kind
    }
}

/// What builds a row a re-check compares, asked whether another builds the
/// same row: see ``RevalidationState/rowBuiltOncePerWalk(by:at:build:)``.
package protocol _RebuildsRowsOnce {
    /// Whether `kept`, which built a row earlier in this walk, builds the row
    /// this one would.
    @MainActor func buildsSameRow(as kept: Self) -> Bool
}

// COMPARE-ONCE: the 1,349 pairs a frame on `app-shapes/chat-eager`.
/// A row a re-check built this walk, by its name as a snapshot, and the last
/// comparison of it: what a later re-check in the walk compares by, once.
///
/// A row is re-checked by its measure and by its draw, and by each measure
/// under another proposal, each against the snapshot its own entry holds; the
/// draw takes the row the measure built (``RevalidationState/rowBuiltOncePerWalk(by:at:build:)``),
/// and an entry a re-check found unchanged takes the row it was compared with,
/// so the next walk's re-checks of one row compare the same two values, bit
/// for bit, again and again: 1,349 pairs a frame on `app-shapes/chat-eager`,
/// each a walk down a bubble's parts. The first comparison's
/// verdict stands for the rest. Not by value but by name: a snapshot is named
/// when it is made (``RevalidationState/newSnapshotID()``) and takes this row's
/// name when it takes this row, so two records share a name only where they
/// hold copies of one value, and an entry holding anything else compares for
/// itself.
class RebuiltRowVerdict {
    /// The name a snapshot taken from this row has.
    let snapshotID: UInt64
    /// The snapshot this row was last compared with, by name (0: none yet).
    var comparedWith: UInt64 = 0
    /// Whether that comparison found the two equal.
    var comparedEqual = false

    init(snapshotID: UInt64) { self.snapshotID = snapshotID }
}

/// A row a re-check built this walk, with what built it: one object, so a
/// later re-check finds both by one cast.
private final class RebuiltRow<Builder, Row>: RebuiltRowVerdict {
    let identity: ViewIdentity
    let builder: Builder
    let row: Row

    init(identity: ViewIdentity, builder: Builder, row: Row, snapshotID: UInt64) {
        self.identity = identity
        self.builder = builder
        self.row = row
        super.init(snapshotID: snapshotID)
    }
}

/// A view of TUI's own that is not `Equatable`, as SwiftUI's type is not, but
/// whose rows a re-check may compare all the same (Option C): ``rowsEqual(_:_:)``
/// answers `true` only where the two draw the same under the same
/// environment, as a row's `==` must (``RevalidationState/eligibility(ofRowsOf:)``).
///
/// Not `Equatable` itself: a conformance of a public type is public, and an
/// app's own `extension NavigationLink: Equatable`, which compiles against
/// SwiftUI, would no longer compile here. The type walk still vets the type,
/// as it vets an `Equatable` row's.
package protocol _RecheckedByFields {
    /// Whether `lhs` and `rhs` draw the same under the same environment.
    static func rowsEqual(_ lhs: Self, _ rhs: Self) -> Bool
}

extension AnyHashable {
    /// Whether `other` is this value as a re-checked row must see it: equal,
    /// and of the same dynamic type.
    ///
    /// Not `==` alone, which calls `1`, `Int8(1)` and `1.0` equal: what a row
    /// does with an erased value, a link pushing it or a tag matching a
    /// selection, goes by its type (a destination is looked up by the type it
    /// was pushed as, and a tag is cast to the selection's type), so two values
    /// `==` calls equal can route or match differently, and a row served on
    /// that `==` would replay a push of the value it was drawn with.
    package func isSameValue(as other: AnyHashable) -> Bool {
        self == other && type(of: base) == type(of: other.base)
    }
}

/// What a re-check found.
package enum RecheckVerdict {
    /// The row and its environment are what it was drawn from and under.
    case unchanged
    /// The row is what it was measured from, and its environment differs
    /// only in ink (``_InkEnvironmentKey``): a kept size is served, and the
    /// row is no verified root, since what it drew is in other ink. Only a
    /// size's re-check answers it (`apartFromInk`).
    case unchangedButInk
    /// The rebuilt row differs.
    case valueChanged
    /// The environment, or the modifier depth above it, differs.
    case environmentChanged
    /// Serving re-checked rows is off; nothing was compared.
    case off
}

/// Whether rows of a type can be re-checked by their value: see
/// ``RevalidationState/eligibility(ofRowsOf:)``.
package enum RowEligibility: Equatable, Sendable {
    /// They can.
    case eligible
    /// The row's view is not `Equatable`, nor compared by its fields or its
    /// parts: there is no `==` to re-check it by.
    case notEquatable
    /// The type walk refused it, and why.
    case refused(TypeWalk.Refusal)
}

// MARK: - What an entry is re-checked by

extension RenderCache {
    // The render-cache design (Option C), §2.4.
    /// What a memoised subtree was drawn from and under, kept with its entry
    /// so a parent's write can re-check it rather than drop it.
    ///
    /// A class: an entry holds it by one reference, which the drain and the
    /// lookups read without copying an existential and a stamp each time.
    package final class Revalidation {
        // The render-cache design (Option C), v4 §2.4.
        /// The row's view value as it was built when drawn — or, after a
        /// re-check found it unchanged, as rebuilt then: what the rebuilt value
        /// is compared with, by ``equal``. Replaced on an equal verdict, so it
        /// holds the row's current captures, which the live model holds anyway,
        /// and not those of the render that drew it.
        package var snapshot: Any
        /// The snapshot's name: its own, or the rebuilt row's it was taken
        /// from, which every record taking that row shares (``RebuiltRowVerdict``).
        package var snapshotID: UInt64
        /// The `==` of the snapshot's type.
        package let equal: (Any, Any) -> Bool
        /// The environment it was drawn under (``EnvironmentStamp``), from the
        /// context the memo was handed.
        package var environment: EnvironmentStamp
        /// How many environment modifiers that note themselves were above it.
        package let depth: Int
        /// The lease of the last observed re-check's rebuild, which keeps the
        /// scope it was built under alive while the entry is kept
        /// (``recheckRow``): replaced by the next, so the scope before goes
        /// once no other entry holds its walk's lease.
        package var rebuildLease: ObservationLease?
        /// The builder that built the row the entry was drawn from, when it
        /// captures nothing and built it from a source equal to the entry's
        /// key (``PureRowBuilder``): a re-check that finds the same key and
        /// the same builder knows the row without building it. Kept from the
        /// store, as the key is: what the entry was drawn from does not change.
        package let builder: PureRowBuilder?

        init(
            snapshot: Any, equal: @escaping (Any, Any) -> Bool, environment: EnvironmentStamp, depth: Int,
            snapshotID: UInt64, builder: PureRowBuilder? = nil
        ) {
            self.snapshot = snapshot
            self.snapshotID = snapshotID
            self.equal = equal
            self.environment = environment
            self.depth = depth
            self.builder = builder
        }
    }

    /// The record for a row of `row`'s value drawn under `context`, or `nil`
    /// when it cannot be re-checked: its view is not eligible
    /// (``RevalidationState/eligibility(ofRowsOf:)``), or its environment
    /// cannot be compared. An entry stored with `nil` is dropped by a soft
    /// drain, as every entry below a writer is today.
    ///
    /// `builder`: the builder that built `row` from a source equal to the
    /// key the entry is stored under, when it captures nothing
    /// (``Revalidation/builder``).
    package func revalidationRecord<Row>(
        for row: Row, context: RenderContext, builder: PureRowBuilder? = nil
    ) -> Revalidation? {
        guard let equal = revalidation.equality(ofRowsOf: Row.self),
            !revalidation.isCoolingDown(context.identity.structuralHash),
            let stamp = revalidation.stamps.stamp(of: context.environment)
        else { return nil }
        revalidation.counts.stamped &+= 1
        return Revalidation(
            snapshot: row, equal: equal, environment: stamp, depth: context.environmentApplicationDepth,
            snapshotID: revalidation.newSnapshotID(), builder: builder)
    }
}

// MARK: - Re-checking a suspect

extension RenderCache {
    // The unscoped rebuild that lost a change: VIEWR-1 (2026-11-20). The
    // `flow-10k` leases: CHAT-SHAPES-2.
    /// The value memo's re-check of a suspect, `record`: the row rebuilt
    /// (`build`) and compared by its `==` with the snapshot; the environment
    /// it would be drawn under now, by its stamp; and the depth of
    /// environment modifiers above it. On an equal verdict the record takes
    /// the rebuilt row and the current stamp. `false` without a look when
    /// serving re-checked rows is off (``RevalidationState/servesRechecked``).
    ///
    /// The lookup is handed the memo's own `build` and environment and makes
    /// the closure that calls this only for a suspect: a lookup that finds
    /// none — 4,000 a frame on `fanout` — makes nothing. A re-check closure
    /// made for every lookup cost that scenario 19% (stored, capturing the
    /// render context) and `anyview` 4% (on the stack).
    ///
    /// The row is rebuilt under the scope a miss builds it under
    /// (`RenderObservation.observingRowBuild`), reporting softly at the parent of `identity`,
    /// the row's, with `reader` the memo's key type: the scope that marked
    /// the row suspect has fired, and fires once, and a row served on an
    /// equal verdict arms nothing else.
    /// Rebuilt under no scope, nothing watched what the row's builder read
    /// once a frame had re-checked every row and found each equal, and the
    /// next change to it was never drawn. The scope is
    /// armed under the walk's rebuild lease, which the record holds
    /// (``Revalidation/rebuildLease``), so it lives while the entry is kept,
    /// and once a row a walk: its size and its buffer, and each measure, are
    /// looked up apart, and a scope and a lease for each re-check cost the
    /// `editor` session 28% a frame (`ab_bench`, 1,519 → 1,955 µs).
    /// Under no lease where rows keyed by `reader` are not known to read
    /// (`readingTypes`): the scope then reads no lease's sentinel
    /// (`scopeSentinel(forReader:at:)`), so the lease guards nothing it arms,
    /// and holding it made every row's measure a lease of its own, held by
    /// what encloses it and let go at the pass's end — on `flow-10k`, 10,000
    /// leases a frame guarding nothing.
    /// `build` may hand back the row an earlier re-check in the walk built,
    /// which that one observed (`_MemoizedRow.rebuiltContent(at:)`), and
    /// that one's verdict where it compared it with this record's snapshot
    /// (``RebuiltRowVerdict``).
    ///
    /// `apartFromInk` for a kept SIZE's record: an environment that differs
    /// from the kept one only in keys holding ink is the same to it
    /// (``EnvironmentStamps/isEquivalentApartFromInk(_:toKept:)``). A buffer's
    /// record is compared on every key.
    ///
    /// `builder`: the builder that would build the row now, when it captures
    /// nothing, and the row's key is the one the entry was stored under and
    /// equal to the builder's source (``PureRowBuilder``); `nil` otherwise.
    /// Asked only of a record that kept one. The same builder as the record's
    /// builds the row the entry was drawn from, so the row is neither built
    /// nor compared — unless rows keyed by `reader` have read observed state
    /// (`readingTypes`): then shared state the builder reads may have
    /// changed, and its scope must be armed again, so it is built.
    package func recheckRow<Row>(
        _ record: Revalidation, rebuild build: () -> Row, builder: () -> PureRowBuilder? = { nil },
        of reader: Any.Type, at identity: ViewIdentity, environment: EnvironmentValues, depth: Int,
        apartFromInk: Bool = false
    ) -> RecheckVerdict {
        guard revalidation.servesRechecked else { return .off }
        if let kept = record.builder, !readingTypes.contains(reader), builder() == kept {
            guard let verdict = recheckEnvironment(record, environment: environment, depth: depth, apartFromInk: apartFromInk)
            else { return .environmentChanged }
            revalidation.counts.builtFromKey &+= 1
            return verdict
        }
        var rebuildLease: ObservationLease?
        let row: Row
        revalidation.lastRebuilt = nil
        if let parent = identity.parent, revalidation.rearmedRows.insert(identity.structuralHash).inserted {
            rebuildLease = leases.isActive && readingTypes.contains(reader) ? revalidation.walkRebuildLease() : nil
            let leaseMark = rebuildLease.flatMap(leases.beginComputation(under:))
            row = RenderObservation.observingRowBuild(of: reader, parent: parent, cache: self, link: link, build)
            _ = leases.endComputation(leaseMark)
            // What is drawing this row holds the lease, as one it made itself.
            leases.use(rebuildLease)
        } else {
            row = build()
        }
        let rebuilt = revalidation.lastRebuilt
        revalidation.lastRebuilt = nil
        let equal: Bool
        if let rebuilt, rebuilt.comparedWith == record.snapshotID {
            revalidation.counts.comparisonsShared &+= 1
            equal = rebuilt.comparedEqual
        } else {
            equal = record.equal(record.snapshot, row)
            if let rebuilt {
                rebuilt.comparedWith = record.snapshotID
                rebuilt.comparedEqual = equal
            }
        }
        guard equal else {
            revalidation.counts.unequalValues &+= 1
            return .valueChanged
        }
        guard let verdict = recheckEnvironment(record, environment: environment, depth: depth, apartFromInk: apartFromInk)
        else { return .environmentChanged }
        record.snapshot = row
        record.snapshotID = rebuilt?.snapshotID ?? revalidation.newSnapshotID()
        if let rebuildLease { record.rebuildLease = rebuildLease }
        return verdict
    }

    /// Whether `view` is `kept`, the key an entry was stored under, as the
    /// lookup that follows a re-check asks: what a re-check by the row's
    /// builder asks first (``PureRowBuilder``), since that builder built the
    /// entry's row from its key and builds this one from `view`.
    static func isSameKey<V: Equatable>(_ kept: Any, _ view: V, comparesBytes: Bool) -> Bool {
        guard let kept = kept as? V else { return false }
        return (comparesBytes && ValueComparison.sameBytes(kept, view)) || kept == view
    }

    /// The environment half of ``recheckRow(_:rebuild:builder:of:at:environment:depth:apartFromInk:)``,
    /// for a row found unchanged: its verdict, with the record taking the
    /// current stamp, or `nil` where the environment or the modifier depth
    /// differs.
    private func recheckEnvironment(
        _ record: Revalidation, environment: EnvironmentValues, depth: Int, apartFromInk: Bool
    ) -> RecheckVerdict? {
        let stamp = record.depth == depth ? revalidation.stamps.stamp(of: environment) : nil
        let verdict: RecheckVerdict? = stamp.flatMap { stamp in
            if revalidation.stamps.isEquivalent(stamp, toKept: record.environment) { return .unchanged }
            if apartFromInk, revalidation.stamps.isEquivalentApartFromInk(stamp, toKept: record.environment) {
                return .unchangedButInk
            }
            return nil
        }
        guard let stamp, let verdict else {
            revalidation.counts.unequalEnvironments &+= 1
            revalidation.noteUnequalEnvironment(
                record.depth != depth
                    ? "depth \(record.depth) → \(depth)"
                    : revalidation.stamps.stamp(of: environment)
                        .flatMap { $0.firstDifference(from: record.environment) }
                        .map(EnvironmentStamps.debugName(of:)) ?? "uncomparable now")
            return nil
        }
        record.environment = stamp
        if verdict == .unchangedButInk { revalidation.counts.servedApartFromInk &+= 1 }
        return verdict
    }

    /// ``recheckRow(_:rebuild:builder:of:at:environment:depth:apartFromInk:)`` for a
    /// kept SIZE's record, compared apart from ink: what a size lookup asks.
    package func recheckSize<Row>(
        _ record: Revalidation, rebuild build: () -> Row, builder: () -> PureRowBuilder? = { nil },
        of reader: Any.Type, at identity: ViewIdentity, environment: EnvironmentValues, depth: Int
    ) -> RecheckVerdict {
        recheckRow(
            record, rebuild: build, builder: builder, of: reader, at: identity, environment: environment,
            depth: depth, apartFromInk: true)
    }

    /// What a lookup does with `entry`, a suspect: re-checked by `recheck`
    /// and, unchanged, unmarked and `true` — the lookup goes on to its usual
    /// checks; otherwise dropped and `false`. Dropped DIRECTLY, not through
    /// a clear: ``Stats/subtreeClears`` does not move, so the memo around it
    /// still stores what it draws (`ValueMemo.renderMemoized`'s
    /// `invalidatedDuringRender`).
    func resolveSuspect(_ entry: CacheEntry, recheck: (Revalidation) -> RecheckVerdict, drop: () -> Void) -> Bool {
        let verdict = unsafe entry.revalidation.map(recheck) ?? .off
        revalidation.noteVerdict(verdict, at: entry.identity.structuralHash)
        revalidation.noteVerifiedRoot(verdict, at: entry.identity)
        guard verdict == .unchanged else {
            drop()
            return false
        }
        unsafe entry.isSuspect = false
        revalidation.counts.rechecked &+= 1
        return true
    }
}
