//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimationStore.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

import TUICore

/// What each animating thing in the tree is doing, and where its picture has
/// got to.
///
/// A terminal rebuilds its whole frame from the view tree, so nothing about a
/// view persists between passes except what a store like this remembers. An
/// animation is precisely a thing that must persist: the tree says the value is
/// `1`, and the picture has to keep saying `0.4` until the animation is done.
/// So the store holds, per animating place, where the value was when the change
/// arrived, where it is going, and when it started — and every pass asks it
/// what to draw.
///
/// ## What it is keyed by
///
/// A `ViewIdentity` (the view's structural position, as `@State` uses), plus
/// the *type* that owns the animation and a slot within it. The type is needed
/// because modifiers do not descend the identity — `.opacity(x)` renders at its
/// content's identity — so two different animatable modifiers wrapping the same
/// view would otherwise collide. Nesting the same modifier twice changes its
/// generic type, so that case is distinguished too.
///
/// Deliberately NOT a per-frame claimed counter, which is how `onChange`
/// disambiguates: a counter is only stable if every pass walks the tree the
/// same way, and the measure walk does not — it visits subtrees the render
/// walk skips, and vice versa. A key built from what the code says rather than
/// from what the walk did is the same in both.
package final class AnimationStore {

    /// Whether a throwaway draw is under way (``StateStorage/isDrawingThrowaway``):
    /// treats queries as read-only and suppresses writes so probed rows leave no
    /// animation or trigger records behind.
    package var isDrawingThrowaway = false

    /// Identifies one animating value at one place in the tree.
    package struct Key: Hashable, Sendable {
        /// The view's structural position.
        package let identity: ViewIdentity

        /// The type that owns the animation — the animatable view, or the
        /// modifier that paints with the value.
        package let owner: ObjectIdentifier

        /// Which of that type's animatable values this is. `0` unless a type
        /// animates more than one thing.
        package let slot: Int

        /// Creates a key.
        package init(identity: ViewIdentity, owner: ObjectIdentifier, slot: Int = 0) {
            self.identity = identity
            self.owner = owner
            self.slot = slot
        }
    }

    /// One animating value's history. Type-erased for the same reason
    /// `StateStorage.trackedValues` is: the store is one dictionary and the
    /// values in it are of whatever type each call site animates.
    private struct Record {
        /// Where the picture was when this animation began — and, once the
        /// animation has retired (`animation == nil`), where it SETTLED, which
        /// is the target: first sight and unanimated snaps settle at it, and
        /// retirement at what the final frame presented, which an animation
        /// that is over presents (an even count of autoreversing passes
        /// included, as SwiftUI's).
        var from: Any

        /// What the tree last said the value is.
        var target: Any

        /// What is running, or `nil` when the picture has arrived.
        var animation: Animation?

        /// When it began, on the frame clock.
        var startNanos: Int64

        /// Whether this frame's render handed the run loop the whole cycle
        /// pre-rendered, so the loop needs no further renders for it.
        ///
        /// Cleared every pass by ``beginRenderPass()`` and re-declared by
        /// whoever emitted the runs, exactly as the animation scheduler makes
        /// a view re-declare its rate: a producer that stops emitting (its
        /// content changed shape, its cycle grew past the cap) stops being
        /// counted as served and the loop starts rendering for it again.
        var servedByRuns = false

        /// The pass this record was last asked about. See ``pass``.
        var lastPass: UInt64 = 0

        /// The last pass a memo serving this record's view keeps it through
        /// (``declareAgain(_:)``), though nothing asks about it.
        var keptUntil: UInt64 = 0

        /// The pass and walk a first sight stored this record in — `nil` once
        /// anything has stored over it. See
        /// ``value(for:target:animation:nowNanos:isMeasuring:)``.
        var appeared: (pass: UInt64, walk: UInt64)?

        /// The animations of earlier changes still running beside this one,
        /// each with the change it animates — `nil`, nearly always, when
        /// nothing overlaps. See ``Segment``.
        var earlier: [Segment]?

        /// Whether this record can present anything but its target: something
        /// is running (finished or not, until it retires). Counted in
        /// ``unsettledCount``.
        var isUnsettled: Bool { animation != nil }
    }

    /// An earlier change's animation, still running beside a later one —
    /// SwiftUI's additive model: a change that interrupts an animation which
    /// does not merge with it (`Animation.shouldMerge`) animates only its own
    /// part of the way, from the earlier target to its own, and the earlier
    /// animation runs on to where it was headed. What is drawn is the later
    /// animation's value less what each earlier one has yet to cover.
    private struct Segment {
        /// The change this animated: its target, less where it started.
        let delta: Any
        let animation: Animation
        let startNanos: Int64
    }

    private var records: [Key: Record] = [:]

    /// The keys declared while a memo renders on a miss (``beginLogging()``),
    /// for the memo to declare again each time it serves what it drew
    /// (``declareAgain(_:)``).
    private var declaredLog: [Key] = []

    /// The `View.animation(_:value:)` triggers asked about while a memo
    /// renders on a miss, kept apart from ``declaredLog`` because a serve
    /// stamps them on every hit, where it renews records only now and then
    /// (``declareAgain(_:)``).
    private var declaredTriggerLog: [Key] = []

    /// How many memos are rendering on a miss, outermost to innermost.
    private var loggingDepth = 0

    /// Which logging the logs hold, bumped as the outermost memo begins one:
    /// a place in them noted during an earlier one (``DeclaredRecords/logged``)
    /// names nothing in these.
    private var logSerial: UInt64 = 0

    /// Notes `key` as declared this pass for the memos rendering around it.
    @inline(__always)
    private func logDeclaration(_ key: Key) {
        if loggingDepth > 0 { declaredLog.append(key) }
    }

    /// Notes `key`, a trigger, as asked about this pass for the memos
    /// rendering around it.
    @inline(__always)
    private func logTrigger(_ key: Key) {
        if loggingDepth > 0 { declaredTriggerLog.append(key) }
    }

    /// Where a memo's slices of the two logs start (``beginLogging()``).
    package struct LogStart {
        let records: Int
        let triggers: Int
    }

    /// Begins a memo's log of the keys its render declares, returning where
    /// its slices start (``endLogging(from:carriedBy:)``).
    package func beginLogging() -> LogStart {
        if loggingDepth == 0 { logSerial &+= 1 }
        loggingDepth += 1
        return LogStart(records: declaredLog.count, triggers: declaredTriggerLog.count)
    }

    // REPLAY-EFFECTS (2026-11-29): what `carried` holds is left out of the log.
    /// Ends the innermost memo's log and returns the keys its render
    /// declared that `carried` does not; the log empties when the outermost
    /// ends. An inner memo's keys stay in the log for the memo around it.
    ///
    /// - Parameter carried: The declared records of the registrations the memo
    ///   keeps from inside it (its journal's), each of which declares its keys
    ///   again wherever the memo serves: asked only when the memo's slice of a
    ///   log holds something.
    ///
    /// What `carried` holds is left out. An inner
    /// memo's keys stay in the log, so the memo around it logged them too, and
    /// kept the inner memo's entry, which declares them, beside its own: a
    /// chain of nested memos `d` deep held `d(d+1)/2` keys for `d` views, all
    /// declared again by a serve of the outermost. `deep` (41 memos, 80
    /// records) stamped 1,720 every half keep, and the lookups, each hashing
    /// an identity and comparing its chain, were 21% of its still frames' main
    /// thread. What a serve declares is the union of its entries' keys, which
    /// this keeps: a key is left out only for an entry the memo keeps.
    package func endLogging(from start: LogStart, carriedBy carried: () -> [DeclaredRecords] = { [] }) -> DeclaredRecords? {
        loggingDepth -= 1
        let records = start.records..<declaredLog.count
        let triggers = start.triggers..<declaredTriggerLog.count
        var declared: DeclaredRecords?
        if !records.isEmpty || !triggers.isEmpty {
            let places = carriedPlaces(carried(), records: records, triggers: triggers)
            let keys = Self.uncarried(declaredLog, records, places.records)
            let triggerKeys = Self.uncarried(declaredTriggerLog, triggers, places.triggers)
            if !keys.isEmpty || !triggerKeys.isEmpty {
                let made = DeclaredRecords(keys, triggers: triggerKeys)
                made.logged = DeclaredRecords.Place(
                    store: ObjectIdentifier(self), serial: logSerial, records: records, triggers: triggers)
                declared = made
            }
        }
        if loggingDepth == 0 {
            declaredLog.removeAll(keepingCapacity: true)
            declaredTriggerLog.removeAll(keepingCapacity: true)
        }
        return declared
    }

    /// Where in this logging of these logs `carried` lie, within a memo's
    /// `records` and `triggers`: a place noted in another store, in an earlier
    /// logging, or outside the slices, is passed by, and so its keys are kept.
    private func carriedPlaces(
        _ carried: [DeclaredRecords], records: Range<Int>, triggers: Range<Int>
    ) -> (records: [Range<Int>], triggers: [Range<Int>]) {
        var places: (records: [Range<Int>], triggers: [Range<Int>]) = ([], [])
        for declared in carried {
            guard let place = declared.logged, place.store == ObjectIdentifier(self), place.serial == logSerial
            else { continue }
            if !place.records.isEmpty, records.contains(place.records.lowerBound),
                place.records.upperBound <= records.upperBound
            {
                places.records.append(place.records)
            }
            if !place.triggers.isEmpty, triggers.contains(place.triggers.lowerBound),
                place.triggers.upperBound <= triggers.upperBound
            {
                places.triggers.append(place.triggers)
            }
        }
        return places
    }

    /// The keys of `log` in `range` and in none of `carried`.
    ///
    /// A copy, and of exactly the slice. `Array(_:)` of a slice that is the whole
    /// log shares the log's buffer: an entry kept all the capacity an enclosing
    /// memo's page had grown it to, and the `removeAll` in ``endLogging(from:carriedBy:)``,
    /// no longer unique, allocated as much again, 8 KB a row on `session/log`.
    private static func uncarried(_ log: [Key], _ range: Range<Int>, _ carried: [Range<Int>]) -> [Key] {
        guard !range.isEmpty else { return [] }
        guard !carried.isEmpty else { return log[range].map(\.self) }
        var kept: [Key] = []
        var next = range.lowerBound
        for place in carried.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if place.lowerBound > next { kept.append(contentsOf: log[next..<place.lowerBound]) }
            next = max(next, place.upperBound)
        }
        if next < range.upperBound { kept.append(contentsOf: log[next..<range.upperBound]) }
        return kept
    }

    // The To do clip's strikethrough found 2026-10-28; the `ForEach` trigger
    // pruning found 2026-11-20 (VIEWS-1).
    /// Declares `keys` again, as the views that declared them would had they
    /// been drawn: what a memo serving a subtree does for the records in it
    /// (`ValueMemo`). Nothing in a served subtree is drawn, so nothing in it
    /// declares its records; dropped at the end of the pass, the value a
    /// change there animates FROM was gone, and the change jumped to its end
    /// — the To do clip's strikethrough, whose row the memo served on every
    /// frame after the first, drew whole. A record that has
    /// gone is not made again.
    ///
    /// A `View.animation(_:value:)` trigger in the subtree is asked about
    /// again too, as its modifier would ask on a render: stamped this pass, so
    /// it lives while it is served and goes on the first pass that neither
    /// draws nor serves it. Pruned on a served frame, the value it last saw
    /// was gone, and the next change to it was a first sight, which never
    /// animates: a `ForEach` row over `Equatable` data snapped on any page
    /// where something else drew a frame between two changes. Stamped on
    /// every hit, not kept for
    /// ``keepPasses`` as records are, so that a row that left is still a
    /// first sight when it comes back; a memo holding no trigger pays one
    /// emptiness check for it.
    package func declareAgain(_ declared: DeclaredRecords) {
        guard !isDrawingThrowaway else { return }
        // Where its keys go in the logs, for the memo rendering around this
        // serve, which keeps the serve's entry and so need not log them again
        // (``endLogging(from:carriedBy:)``).
        let logged = loggingDepth > 0 ? (records: declaredLog.count, triggers: declaredTriggerLog.count) : nil
        if !declared.triggers.isEmpty { declareTriggersAgain(declared.triggers) }
        // A memo serving a list's rows serves hundreds a frame, and a lookup
        // of every record of every one, hashing its identity, was 5.5% of a
        // `menus` frame (A/B +6.5%). So a served subtree keeps its records
        // for ``keepPasses`` passes, and is asked again only once half of
        // them have gone: one comparison on every other hit.
        if let logged {
            for key in declared.keys { logDeclaration(key) }
            declared.logged = DeclaredRecords.Place(
                store: ObjectIdentifier(self), serial: logSerial,
                records: logged.records..<declaredLog.count, triggers: logged.triggers..<declaredTriggerLog.count)
        }
        guard declared.keptUntil < pass + Self.keepPasses / 2 else { return }
        let until = pass + Self.keepPasses
        for key in declared.keys {
            guard let index = records.index(forKey: key) else { continue }
            records.values[index].keptUntil = until
        }
        declared.keptUntil = until
    }

    /// ``declareAgain(_:)``'s half for triggers: each stamped this pass, and
    /// logged for a memo rendering around the one serving them.
    private func declareTriggersAgain(_ keys: [Key]) {
        for key in keys {
            logTrigger(key)
            guard let index = triggerPasses.index(forKey: key) else { continue }
            triggerPasses.values[index] = pass
        }
    }

    /// How many passes a record a memo served stays without being asked
    /// about (``declareAgain(_:)``): a second at 60 frames a second. A view
    /// that has left keeps its record that long, and coming back within it
    /// carries on from it rather than appearing afresh.
    static let keepPasses: UInt64 = 64

    /// The records a memo's render declared, which every hit of the memo
    /// keeps (``declareAgain(_:)``), and how long it has kept them for.
    package final class DeclaredRecords {
        let keys: [Key]
        /// The `View.animation(_:value:)` triggers asked about, which every
        /// hit stamps again.
        let triggers: [Key]
        /// The last pass the records are kept through, as this last set it.
        var keptUntil: UInt64 = 0

        /// Where its keys and triggers lie in a store's logs, and in which of
        /// its loggings: where they were logged when it was made, its own and
        /// what it carries (``AnimationStore/endLogging(from:carriedBy:)``),
        /// or where a serve last logged them (``AnimationStore/declareAgain(_:)``).
        var logged: Place?

        /// A place in a store's logs (``logged``).
        struct Place {
            let store: ObjectIdentifier
            let serial: UInt64
            let records: Range<Int>
            let triggers: Range<Int>
        }

        init(_ keys: [Key], triggers: [Key] = []) {
            self.keys = keys
            self.triggers = triggers
        }
    }

    /// How many of ``records`` are ``Record/isUnsettled``: kept by every write
    /// and removal, so ``presentsEveryTarget`` is a load and a compare.
    private var unsettledCount = 0

    /// How many unsettled records sit at each ``ViewIdentity/structuralHash``,
    /// so ``presentsEveryTarget(at:)`` skips measure-pass store lookups at
    /// every unaffected node even while another view is animating.
    private var unsettledByStructuralHash: [Int: Int] = [:]

    /// The pass each `View.animation(_:value:)` trigger was last seen on.
    private var triggerPasses: [Key: UInt64] = [:]

    /// The last value each `View.animation(_:value:)` saw, so it can tell a
    /// change from a re-render. Kept here rather than in `StateStorage`'s
    /// tracked values because those are keyed by a *positionally claimed*
    /// property index, and this is read on the measure walk as well as the
    /// render one — where the claim order does not hold.
    private var triggers: [Key: Any] = [:]

    /// Which pass is being rendered, so a record can carry the last one it was
    /// asked about and the prune becomes a comparison.
    ///
    /// The store cannot lean on `StateStorage`'s active-identity set the way
    /// `@State` does, and finding that out cost a live debugging session: a
    /// modifier that animates — `.opacity(_:)` — is a `Renderable`, and a
    /// `Renderable` renders at its PARENT's identity and marks nothing active.
    /// So every record here was pruned on the pass that created it, and every
    /// pass then saw a first sight, which never animates. The fade froze on its
    /// target and the loop went quiet, which looks exactly like success.
    ///
    /// Re-declaration instead: anything the tree asks about is alive, and
    /// anything it stops asking about has left. A stamp rather than a
    /// `Set<Key>` of everything seen, because with `.padding` and `.frame`
    /// animatable this is touched once per layout node per walk, and hashing a
    /// key into a second table is the kind of cost that only shows up on a tree
    /// deep enough to measure it twice.
    private var pass: UInt64 = 0

    /// Which walk of the pass is being rendered — see ``beginWalk()``.
    private var walk: UInt64 = 0

    /// Whether anything declared itself served by runs last pass, so the clear
    /// sweep can be skipped entirely when nothing did.
    private var servedAnyByRuns = false

    // STILL-PASS (2026-11-29).
    /// What lets ``endRenderPass()`` know, without walking every record, that
    /// none has gone. A record goes at the end of a
    /// pass it was neither asked about in (`lastPass`) nor kept through by a
    /// memo (`keptUntil`); the walk that found which was most of a still
    /// frame's end on a page of many animatable modifiers served from one memo
    /// (12% of the main thread of `deep`).
    ///
    /// The last walk split what it kept in two. Those kept past its pass by a
    /// memo stay through ``keptThrough``, the earliest of their `keptUntil`s:
    /// a `keptUntil` only grows (``declareAgain(_:)`` sets the pass's, plus
    /// ``keepPasses``). The rest stayed only for being asked about, and must
    /// be asked about on every pass to stay: ``mustBeAsked`` counts them, and
    /// every record stored since, each a new one asked about as it is stored.
    /// ``askedOfThem`` counts the records asked about this pass, the first
    /// time each is, while not kept through it: none of the first kind is
    /// among them while the pass is at most ``keptThrough``, so when they
    /// number ``mustBeAsked``, every one of the rest was asked about, and
    /// nothing goes. A record dropped or stored over since counts in both,
    /// which only ever sends the pass to the walk.
    private var keptThrough = UInt64.max
    private var mustBeAsked = 0
    private var askedOfThem = 0

    /// How many passes walked the records to find what had gone, rather than
    /// knowing nothing had (``keptThrough``): for the tests.
    package private(set) var recordWalks = 0

    /// Notes the record at `index` asked about this pass (``keptThrough``).
    @inline(__always)
    private func noteAsked(at index: [Key: Record].Index) {
        guard records.values[index].lastPass != pass else { return }
        records.values[index].lastPass = pass
        if records.values[index].keptUntil < pass { askedOfThem &+= 1 }
    }

    /// A transition body being drawn part-way between two of its phases, which
    /// answers every lookup while it is installed — see ``TransitionScrub``.
    ///
    /// `nil` but for the length of one such draw. The one cost it puts on
    /// everything else is a load and a compare in ``isSettled(_:at:isMeasuring:)``
    /// and ``value(for:target:animation:nowNanos:isMeasuring:)``: a field of
    /// this object, beside the records already being read, not an environment
    /// probe or a field of every `RenderContext` copy.
    package var scrub: TransitionScrub?

    /// Where the animations a pass starts are reported, for the completions
    /// waiting on them — see `AnimationCompletionTracker`. Wired by the
    /// ``StateStorage`` that owns both.
    package var completionTracker: AnimationCompletionTracker?

    /// Creates an empty store.
    package init() {}

    /// How many animating values are being tracked (tests, diagnostics).
    package var count: Int { records.count }

    // WL-Q3.
    /// Whether every value the store is asked about draws exactly what the
    /// tree says it is, unless a change made now animates: no record is
    /// running or settled away from its target, and no transition scrub is
    /// answering for the records.
    ///
    /// What lets the measure walk skip the store
    /// (``Animatable/animatedValue(owner:context:isMeasuring:)``): a measure writes
    /// nothing, so where this holds and no animation is in force its every
    /// lookup answers the target — and a lookup is not cheap on a deep tree,
    /// where the key's identity is compared node by node to the root.
    package var presentsEveryTarget: Bool { unsettledCount == 0 && scrub == nil }

    /// Whether every value recorded at `structuralHash` presents its target on
    /// a measure walk (unless a change made now animates): `true` whenever the
    /// whole store is settled, or when no unsettled record shares this
    /// structural hash and no transition scrub is active.
    @inline(__always)
    package func presentsEveryTarget(at structuralHash: Int) -> Bool {
        guard scrub == nil else { return false }
        if unsettledCount == 0 { return true }
        return unsettledByStructuralHash[structuralHash] == nil
    }
}

// MARK: - Asking what to draw

extension AnimationStore {
    /// The value to draw this frame for `key`, given what the tree now says it
    /// is and how the change was meant to arrive.
    ///
    /// - Parameters:
    ///   - key: The animating value's place in the tree.
    ///   - target: What the view tree says the value is now.
    ///   - animation: The animation in force for this change, or `nil` to snap.
    ///   - nowNanos: The frame's timestamp. The *frame's*, not a live reading:
    ///     a pass may walk the tree more than once, and two walks of one frame
    ///     must agree on what the picture shows.
    ///   - isMeasuring: Whether this is a measure pass, which must not mutate.
    /// - Returns: The value to draw.
    package func value<D: VectorArithmetic>(
        for key: Key, target: D, animation: Animation?, nowNanos: Int64, isMeasuring: Bool
    ) -> D {
        value(for: key, target: target, isMeasuring: isMeasuring) { (animation, nowNanos) }
    }

    /// ``value(for:target:animation:nowNanos:isMeasuring:)``, asking `inForce`
    /// for the animation and the frame's instant only where the answer
    /// depends on them: not for a value settled at `target`, which draws
    /// `target` whatever is in force.
    ///
    /// For a lookup made for every colour on every frame (``ColorAnimation``,
    /// `PaintAnimation`), where almost every one is settled: the two
    /// environment reads `inForce` makes (the transaction and the frame) were
    /// paid by each of them before the store was asked. And ONE lookup of the
    /// record answers the settled case, the guard and the fetch the
    /// `isSettled(_:at:isMeasuring:)` notes ask for, where this used to make
    /// two: the fetch, and a write-back of the whole record to stamp the pass,
    /// each comparing the key's identity node by node up to the root (records
    /// keep the nodes of the frame that first saw them).
    ///
    /// - Parameters:
    ///   - key: The animating value's place in the tree.
    ///   - target: What the view tree says the value is now.
    ///   - isMeasuring: Whether this is a measure pass, which must not mutate.
    ///   - inForce: The animation in force for this change, or `nil` to snap,
    ///     and the frame's timestamp (see the other form's `nowNanos`). Called
    ///     at most once.
    /// - Returns: The value to draw.
    package func value<D: VectorArithmetic>(
        for key: Key, target: D, isMeasuring: Bool,
        inForce: () -> (animation: Animation?, nowNanos: Int64)
    ) -> D {
        let readOnly = isMeasuring || isDrawingThrowaway
        // A transition body drawn part-way answers from its own two renders,
        // and must neither read nor write the records — see `TransitionScrub`.
        if let scrub { return scrub.value(for: key, target: target) }
        guard let index = records.index(forKey: key),
            let from = records.values[index].from as? D,
            let recorded = records.values[index].target as? D
        else {
            // First sight of this value. An appearance is not a change, so it
            // does not animate — a view that faded in from nothing every time it
            // scrolled into view would be a distraction, not an animation, and
            // SwiftUI does not do it either.
            store(appearance(of: target, at: inForce().nowNanos), for: key, isMeasuring: readOnly)
            return target
        }
        // The re-declaration, on an entry already in hand. Logged on every
        // ask, not only the pass's first: a memo drawing its subtree a second
        // time in one pass (a geometry owner's correction, a walk made again)
        // otherwise stored a log without the record, and the passes that
        // served it then let the record go (VIEWS-4). Stamped in place, as
        // `isSettled(_:at:isMeasuring:)` does: no copy out and write back.
        if !readOnly {
            logDeclaration(key)
            noteAsked(at: index)
        }
        // Settled at `target`: nothing running, unchanged, presenting `from`,
        // which is the target. What the rest would answer (the unchanged
        // branch below, with no animation to retire), without reading what
        // is in force.
        if records.values[index].animation == nil, recorded == target, from == target { return target }
        let record = records.values[index]
        let (animation, nowNanos) = inForce()

        let presented = presented(record, from: from, target: recorded, nowNanos: nowNanos)

        guard recorded != target else {
            // Unchanged. Retire a finished animation so the next frame does not
            // have to ask again, and so the loop stops rendering for it, at
            // what this frame presents: with every animation over, the target.
            _ = retireIfFinished(
                record, presented: presented, target: recorded, for: key, nowNanos: nowNanos, readOnly: readOnly)
            return presented
        }

        if let appeared = record.appeared, appeared.pass == pass, appeared.walk != walk {
            // Changed since a first sight in an earlier walk of THIS pass —
            // one the pass then walked again (the scene root's geometry
            // correction, which walks the whole scene again; a
            // geometry owner drawing a reader again with where it really is,
            // ``beginWalk()``), whose drawing is never shown. So this is still
            // the appearance, and does not animate either: animated, it slid
            // from the first walk's value, a motion nothing on screen made.
            store(appearance(of: target, at: nowNanos), for: key, isMeasuring: readOnly)
            return target
        }

        guard let animation else {
            // Changed, with nothing to animate it: the picture jumps, and any
            // animation that WAS running is abandoned where it stood. That is
            // what an unanimated change means — not "finish the old one first".
            store(Record(from: target, target: target, animation: nil, startNanos: nowNanos),
                for: key, isMeasuring: readOnly)
            return target
        }

        store(
            retargeted(record, from: from, to: target, by: animation, presented: presented, nowNanos: nowNanos),
            for: key, isMeasuring: readOnly)
        noteStarted(animation, at: nowNanos, key: key, isMeasuring: readOnly)
        return presented
    }

    /// How present a view arriving at `key` is — `0` on the frame it appears
    /// under an animation, rising to `1`.
    ///
    /// The deliberate opposite of ``value(for:target:animation:nowNanos:isMeasuring:)``,
    /// which never animates a first sight: an appearance is exactly what a
    /// transition animates, and everything else is exactly what it must not.
    /// Without an animation, or once the arrival is over, this is `1` and the
    /// view is simply drawn.
    package func arrivalPhase(
        for key: Key, animation: Animation?, nowNanos: Int64, isMeasuring: Bool
    ) -> Double {
        arrivalPhase(for: key, animation: animation, nowNanos: nowNanos, isMeasuring: isMeasuring, keptByMemos: true)
    }

    /// ``arrivalPhase(for:animation:nowNanos:isMeasuring:)``, where
    /// `keptByMemos: false` leaves the record out of what a memo rendering
    /// around it declares again (``declareAgain(_:)``), which keeps a record
    /// for ``keepPasses`` after its view was last served: a caller that
    /// declares it again itself on every hit (``declareArrivalAgain(_:)``)
    /// keeps it exactly while the view is drawn or served. A transition's
    /// view does, so that a row that left and comes back within that second
    /// arrives again rather than being found already there.
    package func arrivalPhase(
        for key: Key, animation: Animation?, nowNanos: Int64, isMeasuring: Bool, keptByMemos: Bool
    ) -> Double {
        let readOnly = isMeasuring || isDrawingThrowaway
        if let record = records[key], let from = record.from as? Double,
            let target = record.target as? Double
        {
            let phase = presented(record, from: from, target: target, nowNanos: nowNanos)
            // An arrival over is retired as a value's is, at what it presented,
            // so a view that arrived under an animation does not keep the store
            // unsettled (``presentsEveryTarget``) for as long as it stays.
            if !retireIfFinished(
                record, presented: phase, target: target, for: key, nowNanos: nowNanos, readOnly: readOnly,
                logs: keptByMemos), !readOnly
            {
                // Logged on every ask, as `value(for:…)` logs (VIEWS-4).
                if keptByMemos { logDeclaration(key) }
                if record.lastPass != pass, let index = records.index(forKey: key) { noteAsked(at: index) }
            }
            return phase
        }
        guard let animation else {
            store(
                Record(from: 1.0, target: 1.0, animation: nil, startNanos: nowNanos),
                for: key, isMeasuring: readOnly, logs: keptByMemos)
            return 1
        }
        store(
            Record(from: 0.0, target: 1.0, animation: animation, startNanos: nowNanos),
            for: key, isMeasuring: readOnly, logs: keptByMemos)
        noteStarted(animation, at: nowNanos, key: key, isMeasuring: readOnly)
        return 0
    }

    /// Retires `record` at `presented` if its running animation and any earlier
    /// additive layers have finished at `nowNanos`, returning `true` if retired.
    private func retireIfFinished(
        _ record: Record, presented: Any, target: Any, for key: Key, nowNanos: Int64,
        readOnly: Bool, logs: Bool = true
    ) -> Bool {
        guard let running = record.animation, running.isFinished(at: elapsed(record, nowNanos)),
            Self.earlierFinished(record, at: nowNanos)
        else { return false }
        store(
            Record(from: presented, target: target, animation: nil, startNanos: nowNanos),
            for: key, isMeasuring: readOnly, logs: logs)
        return true
    }

    /// Declares the arrival at `key` again this pass, as its view would had
    /// it been drawn: what a memo serving a transition at rest does for its
    /// arrival record (`DepartureStore.declareAgain(_:animations:)`), which it asked for
    /// with `keptByMemos: false`. Stamped on every hit, as a trigger is, so
    /// the record goes on the first pass that neither draws nor serves it.
    package func declareArrivalAgain(_ key: Key) {
        guard !isDrawingThrowaway else { return }
        guard let index = records.index(forKey: key) else { return }
        noteAsked(at: index)
    }

    /// The arrival running at `key` (``arrivalPhase(for:animation:nowNanos:isMeasuring:)``):
    /// its animation and when it began, or `nil` where the view has arrived
    /// or arrived at once. What a removal that interrupts it carries on with
    /// (``TransitionClock``). Reads only.
    package func arrivalClock(at key: Key) -> TransitionClock? {
        guard let record = records[key], let animation = record.animation else { return nil }
        return TransitionClock(animation: animation, startNanos: record.startNanos)
    }

    /// Reports an animation this pass started to the completions waiting on
    /// the change — a measure starts nothing.
    private func noteStarted(
        _ animation: Animation, at nowNanos: Int64, key: Key, isMeasuring: Bool
    ) {
        guard !isMeasuring, let completionTracker, completionTracker.isCollecting else { return }
        completionTracker.noteStarted(animation, at: nowNanos, key: key)
    }

    /// Where the picture of the value at `key` is at `nowNanos` — what an
    /// unchanged value there would draw — or `nil` where nothing of type `D`
    /// is recorded (a first sight) or while a transition scrub draws, which
    /// answers from its own renders. Reads only: asking writes nothing.
    package func presentedValue<D: VectorArithmetic>(at key: Key, as _: D.Type, nowNanos: Int64) -> D? {
        guard scrub == nil, let record = records[key],
            let from = record.from as? D, let target = record.target as? D
        else { return nil }
        return presented(record, from: from, target: target, nowNanos: nowNanos)
    }

    /// Whether anything is recorded at `key` — whether the tree still asks
    /// about the value there.
    package func hasRecord(at key: Key) -> Bool {
        records[key] != nil
    }

    /// How many earlier changes' animations the record at `key` still keeps
    /// beside its own; `nil` without a record. For tests.
    func earlierCount(at key: Key) -> Int? {
        records[key].map { $0.earlier?.count ?? 0 }
    }

    /// Whether the value at `key` is still moving at `nowNanos`.
    package func isAnimating(at key: Key, nowNanos: Int64) -> Bool {
        guard let record = records[key], let animation = record.animation else { return false }
        return !animation.isFinished(at: elapsed(record, nowNanos)) || !Self.earlierFinished(record, at: nowNanos)
    }

    /// Whether `value` differs from the last one seen at `key`.
    ///
    /// First sight is **not** a change: a view appearing is not a value moving,
    /// so `.animation(_:value:)` does not animate a subtree into existence.
    ///
    /// Records on render passes only, so a measure that runs before the render
    /// of the same frame reaches the same answer it will.
    package func triggerChanged<V: Equatable>(
        _ value: V, for key: Key, isMeasuring: Bool
    ) -> Bool {
        let previous = triggers[key] as? V
        if !isMeasuring && !isDrawingThrowaway {
            triggers[key] = value
            triggerPasses[key] = pass
            // For a memo around it, which asks again for it on each serve.
            logTrigger(key)
        }
        guard let previous else { return false }
        return previous != value
    }

    /// Whether anything is still moving at `nowNanos` — the run loop's whole
    /// question, asked once per frame rather than per animating view.
    package func hasLiveAnimations(at nowNanos: Int64) -> Bool {
        // Settled, the common case, is answered without a walk of every
        // record: a record is live only while it holds an animation, and
        // ``unsettledCount`` counts exactly those (every write of a record's
        // animation goes through `store` or `removeRecord`, which keep it). A
        // page of a few thousand records asked each of them every frame
        // (hunt 11-20, VIEWS-8).
        guard unsettledCount > 0 else { return false }
        return records.values.contains { record in
            guard let animation = record.animation, !record.servedByRuns else { return false }
            return !animation.isFinished(at: elapsed(record, nowNanos)) || !Self.earlierFinished(record, at: nowNanos)
        }
    }

    /// The repeating animation at `key` sampled onto the replay clock, or `nil`
    /// when there is nothing repeating there (or its cycle is too long to hold).
    ///
    /// Asking changes nothing: a caller that asks and then cannot emit runs —
    /// because its phases disagreed about the shape of the picture — must leave
    /// the animation being rendered for. Declaring it served is a separate,
    /// deliberate step, so the "a dropped run looks like a win" trap cannot be
    /// sprung by an early return.
    ///
    /// - Parameters:
    ///   - key: The animating value's place in the tree.
    ///   - nowNanos: This frame's timestamp.
    ///   - step: The replay clock's step count for this frame. See
    ///     ``AnimationFrame/step``.
    package func cycle<D: VectorArithmetic & Sendable>(
        for key: Key, nowNanos: Int64, step: Int
    ) -> AnimationCycle<D>? {
        // A scrubbed body is a picture of one instant, not a cycle to replay.
        guard scrub == nil, let record = records[key],
            let animation = record.animation, animation.repeatsForever, record.earlier == nil,
            let from = record.from as? D, let target = record.target as? D
        else { return nil }
        return AnimationCycle<D>(
            animation: animation, from: from, to: target,
            startNanos: record.startNanos, nowNanos: nowNanos, step: step)
    }

    /// Declares that this frame handed the run loop the whole cycle at `key`,
    /// so the loop needs no further renders for it.
    ///
    /// Re-declared every frame — ``beginRenderPass()`` clears it — exactly as
    /// an animating view re-declares its rate to the scheduler. A producer that
    /// stops emitting runs starts being rendered for again on the next frame.
    package func noteServedByRuns(_ key: Key) {
        guard !isDrawingThrowaway else { return }
        records[key]?.servedByRuns = true
        servedAnyByRuns = true
    }

    /// Starts another walk of the tree within the pass — the drawing a walk
    /// makes after this replaces what the walks before it drew, so a value
    /// first seen by one of those and seen differently now has still not
    /// been shown, and appears rather than animates.
    ///
    /// Called from ``StateStorage/beginSceneRender()`` (every walk of the
    /// scene, the first one included), and by a view that draws its subtree
    /// again within one walk (a geometry owner's correction, a scroll view's
    /// band drawn again at a new offset).
    package func beginWalk() {
        walk &+= 1
    }

    /// Which walk of the pass is being rendered — see ``beginWalk()``.
    package var currentWalk: UInt64 { walk }

    /// Records the value at `key` as standing at `value`, settled there, where
    /// nothing has asked about it before — so that the next
    /// ``value(for:target:animation:nowNanos:isMeasuring:)`` with a different
    /// target animates FROM `value`, where a first sight would draw the
    /// target at once.
    ///
    /// For a value whose last position is known to something other than the
    /// store: a container's child, whose placement the container remembers
    /// (``PlacementStore``) and asks the store about only while it moves. A
    /// record already here is left alone — the value is in flight, and its
    /// picture is where the next change starts from. Not marked as an
    /// appearance, so a change on the same walk animates.
    package func settle<D: VectorArithmetic>(_ key: Key, at value: D, nowNanos: Int64) {
        guard !isDrawingThrowaway, scrub == nil, records[key] == nil else { return }
        store(Record(from: value, target: value, animation: nil, startNanos: nowNanos), for: key, isMeasuring: false)
    }

    /// Records the value at `key` as standing at `value`, whatever it was: what
    /// the next ``value(for:target:animation:nowNanos:isMeasuring:)`` animates
    /// from.
    ///
    /// For a value that starts again: a view that fades in from nothing each
    /// time it is shown, a row moved again part-way through a glide. A record
    /// outlives what it was made for by some passes (a memo that serves the
    /// view keeps it), so ``settle(_:at:nowNanos:)`` would leave the old one,
    /// already at its target, and nothing would animate.
    package func restart<D: VectorArithmetic>(_ key: Key, at value: D, nowNanos: Int64) {
        guard !isDrawingThrowaway, scrub == nil else { return }
        store(Record(from: value, target: value, animation: nil, startNanos: nowNanos), for: key, isMeasuring: false)
    }

    /// A record of `target` first seen now: settled at it, nothing running.
    private func appearance<D>(of target: D, at nowNanos: Int64) -> Record {
        Record(from: target, target: target, animation: nil, startNanos: nowNanos, appeared: (pass, walk))
    }

    /// Starts a pass: nothing has been asked about yet, and nothing has been
    /// served by runs yet.
    ///
    /// Called from ``StateStorage/beginRenderPass()``.
    package func beginRenderPass() {
        pass &+= 1
        askedOfThem = 0
        // Gated on a flag rather than swept: with `.padding` and `.frame`
        // animatable, `records` holds an entry per layout node, and a page with
        // a thousand of them would walk all thousand every frame to clear a
        // flag almost none of them ever set.
        guard servedAnyByRuns else { return }
        servedAnyByRuns = false
        for key in records.keys where records[key]?.servedByRuns == true {
            records[key]?.servedByRuns = false
        }
    }

    // PAINT-ANIM (2026-11-29): the shared lookup below.
    /// Whether `key` is settled at `target`: recorded, unchanged, and with
    /// nothing running — so there is nothing to substitute and nothing to
    /// store. One lookup, two casts, no environment read.
    ///
    /// This is the answer for every animatable view but the animating ones, on
    /// every frame, which makes it the store's hot path: with `.padding`,
    /// `.frame` and `.offset` animatable there is an entry per layout node,
    /// asked once per render and once more per uncached measure.
    /// ``value(for:target:animation:nowNanos:isMeasuring:)`` answered the same
    /// question at the cost of two lookups — a copy out of the record and a
    /// write back to stamp the pass, each hashing and structurally comparing
    /// the identity — plus a cast of both halves and, before it was even
    /// called, three environment probes for a transaction that is almost never
    /// there. Measured on the menu render benchmark (500 renders, debug), the
    /// frame the modifiers became animatable cost +25%: 0.356 → 0.451 s.
    ///
    /// A settled record presents `from`, which every way of settling one sets
    /// to its target (see `Record.from`); both are compared with `target`, so
    /// a record that broke that would be drawn by `value(for:…)`, not missed.
    ///
    /// Stamps the pass in place when rendering, so the record stays alive
    /// without being copied out and written back.
    ///
    /// **It pays only where records EXIST, which is why the other three
    /// `value(for:…)` call sites deliberately do not use it.** Where there is no
    /// record — a `.padding()` or `.foregroundStyle` on a view that has never
    /// animated, which is nearly all of them — this is a dictionary lookup that
    /// misses, and `value(for:…)` then does the same lookup again: pure added
    /// cost. Measured (`ab_bench.py`, 15 reps, idle box) with the guard added to
    /// `BufferModifier._animated`, `ColorAnimation.resolving` and
    /// `PaintAnimation.scalar`:
    ///
    ///     modifiers      +0.8%  (CI +0.4% … +1.1%)   slower
    ///     deep           −0.9%  (CI −1.6% … −0.7%)   faster
    ///     menus          −1.2%  (CI −2.2% … −0.9%)   faster
    ///     framedcolumns  −0.1%   dashboard −0.9%   gradients −0.0%   all inside noise
    ///
    /// A wash, with a real regression on the modifier-dense scenario it was
    /// aimed at, so it was reverted. The view half above keeps it because its
    /// records DO exist: an `Animatable` view that reached the store once has a
    /// record from then on, and the guard answers from it. Anything that
    /// revisits this needs the settled test and the value fetch to share ONE
    /// lookup, not two — which ``value(for:target:isMeasuring:inForce:)`` is,
    /// and what the colour and ramp lookups use.
    package func isSettled<D: VectorArithmetic>(_ key: Key, at target: D, isMeasuring: Bool) -> Bool {
        // Never settled while a scrub is drawing: the value must reach
        // `value(for:…)`, where the scrub answers it.
        guard scrub == nil, let index = records.index(forKey: key),
            records.values[index].animation == nil,
            let recorded = records.values[index].target as? D, recorded == target,
            let from = records.values[index].from as? D, from == target
        else { return false }
        if !isMeasuring && !isDrawingThrowaway {
            noteAsked(at: index)
            logDeclaration(key)
        }
        return true
    }

    /// Where the picture is now, under whatever is running.
    private func presented<D: VectorArithmetic>(
        _ record: Record, from: D, target: D, nowNanos: Int64
    ) -> D {
        // A record with no animation is settled, at `from`, which is its
        // target (see `Record.from`).
        guard let animation = record.animation else { return from }
        // An animation that is over has arrived, whatever its curve last said:
        // an even count of autoreversing passes ends where it began, and the
        // value then snaps to the target, as SwiftUI's does (measured, `Tools/
        // SwiftUIProbes/Animation curves, springs and keyframes/p11.out`: back
        // to 0.10, then 1.00 for good). Left at the curve's 0, the view stayed
        // at the value before the change, and a view inserted under one was
        // never seen.
        let elapsedTime: TimeInterval = elapsed(record, nowNanos)
        var value =
            animation.isFinished(at: elapsedTime)
            ? target : from.interpolated(towards: target, amount: animation.fraction(at: elapsedTime))
        if let earlier = record.earlier {
            for segment in earlier {
                guard let delta = segment.delta as? D else { continue }
                let time = Double(nowNanos - segment.startNanos) / 1_000_000_000
                // A finished one has arrived, whatever its curve last said:
                // an even count of autoreversing passes ends where it began,
                // and its change snaps to the target then, as SwiftUI's does.
                guard !segment.animation.isFinished(at: time) else { continue }
                value -= delta.scaled(by: 1 - segment.animation.fraction(at: time))
            }
        }
        return value
    }

    /// Whether every earlier change's animation at `record` has finished.
    private static func earlierFinished(_ record: Record, at nowNanos: Int64) -> Bool {
        record.earlier?.allSatisfy {
            $0.animation.isFinished(at: Double(nowNanos - $0.startNanos) / 1_000_000_000)
        } ?? true
    }

    // Decisions O3.
    /// The record of a change to `target` animated by `animation`, arriving
    /// while the picture stands at `presented` — SwiftUI's two ways to take
    /// over a running animation.
    ///
    /// - **It merges** (`Animation.shouldMerge(previous:…)`, which a spring
    ///   answers yes): the new animation replaces the running one from where
    ///   the picture is, carrying how fast it is moving — a spring keeps its
    ///   momentum, where it used to restart at rest.
    /// - **It does not**: the running animation goes on beside it to where it
    ///   was headed, and the new one animates only the rest of the way, from
    ///   that target to its own (see ``Segment``).
    ///
    /// With nothing running, it starts from where the picture is, at rest, as
    /// it always did: a retarget from a settled picture has nothing to carry.
    private func retargeted<D: VectorArithmetic>(
        _ record: Record, from: D, to target: D, by animation: Animation, presented: D, nowNanos: Int64
    ) -> Record {
        guard let running = record.animation, !running.isFinished(at: elapsed(record, nowNanos)),
            let recorded = record.target as? D
        else {
            return Record(from: presented, target: target, animation: animation, startNanos: nowNanos)
        }
        var context = AnimationContext<D>()
        let elapsedTime = elapsed(record, nowNanos)
        if animation.shouldMerge(previous: running, value: target - presented, time: elapsedTime, context: &context) {
            // From the running animation's own value, not the picture: the
            // earlier changes still running beside it go on subtracting what
            // they have yet to cover, and starting from the picture would
            // count that twice.
            let own = from.interpolated(towards: recorded, amount: running.fraction(at: elapsedTime))
            let velocity = Self.velocity(of: running, from: from, target: recorded, at: elapsedTime)
            return Record(
                from: own, target: target,
                animation: animation.carrying(velocity: Self.share(of: velocity, along: target - own)),
                startNanos: nowNanos, earlier: record.earlier)
        }
        // Only the ones still running: a finished one adds nothing, and a
        // value retargeted on every frame would otherwise keep them all.
        var earlier = (record.earlier ?? []).filter {
            !$0.animation.isFinished(at: Double(nowNanos - $0.startNanos) / 1_000_000_000)
        }
        earlier.append(Segment(delta: recorded - from, animation: running, startNanos: record.startNanos))
        return Record(from: recorded, target: target, animation: animation, startNanos: nowNanos, earlier: earlier)
    }

    /// How fast `animation`, taking a value from `from` to `target`, moves it
    /// `time` seconds in, per second: the change across the frame before.
    private static func velocity<D: VectorArithmetic>(
        of animation: Animation, from: D, target: D, at time: TimeInterval
    ) -> D {
        // The frame grid every animation steps on: 1/60 s.
        let frame = 1.0 / 60
        guard time >= frame else { return .zero }
        let before = from.interpolated(towards: target, amount: animation.fraction(at: time - frame))
        let now = from.interpolated(towards: target, amount: animation.fraction(at: time))
        return (now - before).scaled(by: 1 / frame)
    }

    /// `velocity` as a share of `change` per second — the part of it along
    /// the change, which is all a spring's initial velocity can say.
    private static func share<D: VectorArithmetic>(of velocity: D, along change: D) -> Double {
        let changeSquared = change.magnitudeSquared
        guard changeSquared > 0 else { return 0 }
        // The dot product, from magnitudes: |v + c|² = |v|² + 2 v·c + |c|².
        let dot = ((velocity + change).magnitudeSquared - velocity.magnitudeSquared - changeSquared) / 2
        return dot / changeSquared
    }

    private func elapsed(_ record: Record, _ nowNanos: Int64) -> TimeInterval {
        Double(nowNanos - record.startNanos) / 1_000_000_000
    }

    /// Writes a record, unless this is a measure pass.
    ///
    /// Measuring must be free of side effects — it happens an unpredictable
    /// number of times per frame, and on subtrees that are never drawn — so it
    /// reads the store and never writes it. It still gets the right answer:
    /// every branch above computes the value it returns *before* deciding what
    /// to store, so measure and render agree on the frame a change lands.
    private func store(_ record: Record, for key: Key, isMeasuring: Bool, logs: Bool = true) {
        guard !isMeasuring else { return }
        var stamped = record
        stamped.lastPass = pass
        if logs { logDeclaration(key) }
        let unsettles = stamped.isUnsettled ? 1 : 0
        // Swapped in through the subscript, which keeps the key already filed
        // and hands back the record it replaces, in one lookup. NOT
        // `updateValue(_:forKey:)`, which files the NEW key over the old: an
        // equal identity, but another object, and `removeDescendants(of:)`
        // and the transitions' pinned identities then disagreed about it
        // (seven custom-transition and reduce-motion tests failed).
        var replaced: Record? = stamped
        swap(&records[key], &replaced)
        let delta = unsettles - (replaced?.isUnsettled == true ? 1 : 0)
        if delta != 0 {
            unsettledCount += delta
            adjustUnsettledHash(key.identity.structuralHash, by: delta)
        }
        // A new record, asked about as it is stored (``keptThrough``).
        mustBeAsked &+= 1
        if stamped.keptUntil < pass { askedOfThem &+= 1 }
    }

    /// Removes the record at `key`, keeping ``unsettledCount``.
    private func removeRecord(at key: Key) {
        if records.removeValue(forKey: key)?.isUnsettled == true {
            unsettledCount -= 1
            adjustUnsettledHash(key.identity.structuralHash, by: -1)
        }
    }

    private func adjustUnsettledHash(_ hash: Int, by delta: Int) {
        let updated = (unsettledByStructuralHash[hash] ?? 0) + delta
        if updated > 0 {
            unsettledByStructuralHash[hash] = updated
        } else {
            unsettledByStructuralHash.removeValue(forKey: hash)
        }
    }
}

// MARK: - Lifetime

extension AnimationStore {
    /// Drops the animations the tree stopped asking about.
    ///
    /// Called from ``StateStorage/endRenderPass()``. Keyed on what was asked
    /// this pass rather than on `@State`'s active-identity set: a modifier that
    /// animates is a `Renderable`, which renders at its parent's identity and
    /// marks nothing active, so that set can never answer this question.
    package func endRenderPass() {
        guard !records.isEmpty || !triggers.isEmpty else { return }
        // Not at all when none can have gone (``keptThrough``).
        if pass > keptThrough || askedOfThem < mustBeAsked { removeUnaskedRecords() }

        guard !triggers.isEmpty else { return }
        var staleTriggers: [Key] = []
        for (key, seen) in triggerPasses where seen != pass { staleTriggers.append(key) }
        for key in staleTriggers {
            triggers.removeValue(forKey: key)
            triggerPasses.removeValue(forKey: key)
        }
    }

    /// Drops each record neither asked about this pass nor kept through it,
    /// and notes what the next passes need to know that none has gone
    /// (``keptThrough``) from what is kept.
    private func removeUnaskedRecords() {
        recordWalks &+= 1
        // Collect-then-remove rather than `filter`, which builds a WHOLE NEW
        // dictionary every pass. On a deeply nested tree that is thousands of
        // entries reallocated per frame to drop, almost always, none of them —
        // it measured as most of a +7.6% on `deep`.
        // A record in a subtree a memo served was declared again by it
        // (``declareAgain(_:)``).
        var stale: [Key] = []
        var keptThrough = UInt64.max
        var mustBeAsked = 0
        for (key, record) in records {
            if record.keptUntil > pass {
                keptThrough = min(keptThrough, record.keptUntil)
            } else if record.lastPass == pass || record.keptUntil == pass {
                mustBeAsked += 1
            } else {
                stale.append(key)
            }
        }
        for key in stale { removeRecord(at: key) }
        self.keptThrough = keptThrough
        self.mustBeAsked = mustBeAsked
    }

    /// Drops the animations of everything below `ancestor`, and at it where
    /// `includingItself` — what `StateStorage/invalidateDescendants(of:includingItself:)`
    /// performs for state.
    package func removeDescendants(of ancestor: ViewIdentity, includingItself: Bool = false) {
        removeRecords { identity in ancestor.isAncestor(of: identity) || (includingItself && identity == ancestor) }
    }

    /// Drops the animations and the triggers of every identity `isGone`
    /// names.
    ///
    /// Collected, then removed, as ``endRenderPass()`` does: a removal inside
    /// a loop over `records.keys` wrote to the table while the loop held its
    /// storage, so the first one copied the whole table (the trap
    /// `RenderCache.staleEntryKeys` names).
    func removeRecords(at isGone: (ViewIdentity) -> Bool) {
        var stale: [Key] = []
        for key in records.keys where isGone(key.identity) { stale.append(key) }
        for key in stale { removeRecord(at: key) }
        guard !triggers.isEmpty else { return }
        var staleTriggers: [Key] = []
        for key in triggers.keys where isGone(key.identity) { staleTriggers.append(key) }
        for key in staleTriggers {
            triggers.removeValue(forKey: key)
            triggerPasses.removeValue(forKey: key)
        }
    }

    /// Drops everything.
    package func removeAll() {
        records.removeAll()
        keptThrough = .max
        mustBeAsked = 0
        askedOfThem = 0
        unsettledCount = 0
        unsettledByStructuralHash.removeAll()
        triggers.removeAll()
        triggerPasses.removeAll()
    }
}
