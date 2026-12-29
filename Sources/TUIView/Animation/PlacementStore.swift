//  🖥️ TUI — A Terminal UI framework for Swift
//  PlacementStore.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// Probe: Tools/SwiftUIProbes/Insertion and removal (FB16)/samples.txt. The
// +557% is a Time Profiler trace of 2026-10-18.
/// Where each container last placed its children, so that a change of layout
/// under an animation can move them from there instead of jumping.
///
/// ## Why a container has to remember
///
/// SwiftUI animates every view's frame: inside `withAnimation`, a row inserted
/// above another pushes it down by gliding it, and a row removed lets the ones
/// below glide up into its space (measured: a sibling
/// below an inserted row moved 187 → 194 → 202 → 218 → 234 → 247 over an 8 s
/// linear animation, for every transition, `.identity` included). A terminal
/// rebuilds its whole frame from the tree, so on the frame of the change the
/// tree says only where each child IS — where it was is gone unless something
/// kept it. This is what keeps it: one record per container, holding what each
/// child is and where it was drawn when the container last rendered.
///
/// The motion itself is not here. A child that has to move is given a value in
/// the ``AnimationStore`` — its placement, keyed by its identity — so a glide
/// is interrupted, merged, held still by reduce motion and waited on by a
/// `withAnimation` completion exactly as every other animated value is. This
/// store is only the memory those glides start from.
///
/// ## What keeps a record alive
///
/// Not re-declaration, which is how the ``AnimationStore`` prunes. A container
/// whose subtree a memo serves is not rendered, so it re-declares nothing —
/// and its record, pruned, made the next change a first sight, which never
/// moves anything. That is the commonest shape there is: a page re-rendered
/// because something ELSE on it changed, its stacks served, then the change
/// that matters. So a record lives while its container renders, or while a
/// memo serves a subtree it stands in (`retainServedSubtree(_:)`): the one
/// way a container is on screen without being rendered.
///
/// Not for as long as `@State` lives, which also outlasts a window's skip
/// (`StateStorage.retainSubtree(_:)`: the rows a `List` scrolled past, a
/// collapsed `DisclosureGroup`'s content, a toolbar's hidden items). What
/// those hold is not drawn, so where it was drawn is a place nobody has seen
/// since: when it comes back it is placed directly, as SwiftUI places a view
/// it inserts, not glided from wherever it stood when it went. And kept, a
/// record per stack in every row a list had been scrolled through was a table
/// that grew with the scrolling.
///
/// ## When records are forgotten
///
/// Not every pass. Telling a record a memo served from one nothing rendered
/// takes a structural compare against every served root, and a page whose
/// memos serve something on every frame — nearly every page — paid it for
/// every record on every frame: 81.5% of a `fanout` frame, and that scenario
/// +557% (Time Profiler, `PlacementStore.endRenderPass` under
/// `StateStorage.endRenderPass`). So the table is pruned only when it has
/// grown past `pruneThreshold` — twice what the last prune left, and never
/// below `minimumPruneThreshold` — which a page whose containers stay the
/// same never reaches, and which a list scrolled through reaches once per
/// doubling: amortised, a constant per record. Until then a record that
/// went off screen lingers, and a container that renders again after a pass
/// in which it was neither rendered nor served is a first sight, its record
/// made afresh (`record(at:)`): it went, and it is back as a view SwiftUI
/// inserts. Read, the lingering record faded in the rows its container had
/// gained while it was gone and glided the rest from places nobody had seen
/// since — `if show { Column() }`, its rows changed while hidden, shown again
/// under an animation.
///
/// Not `Sendable`, exactly as ``StateStorage`` is not: it is a stored property
/// of one, and the compiler keeps it on the main-actor render path that holds it.
package final class PlacementStore {

    /// Whether a throwaway draw is under way (``StateStorage/isDrawingThrowaway``):
    /// suppresses mutations so probed rows leave no placement records behind.
    package var isDrawingThrowaway = false

    /// One container's memory of its children.
    ///
    /// A class, so a container that finds its record mutates it where it lies
    /// rather than copying it out and writing it back: a container whose
    /// layout has not changed, which is nearly all of them on nearly every
    /// frame, writes nothing at all.
    package final class Record: PassStamped {
        /// The container's children as it last laid them out, in order — the
        /// departing ones aside.
        package var entries: [ChildPlacementEntry]

        /// The identities of ``entries``, worked out the first time a change
        /// needed them and kept while the children stay the same: a glide asks
        /// for its child's on every frame it moves.
        package var identities: [ViewIdentity]?

        /// Which of ``entries`` are moving, or `nil` when none is — the one
        /// question a settled container's frame asks.
        package var gliding: [Bool]?

        /// Where each child that is leaving was drawn when it left, and at
        /// what z-index, keyed by what it was among the children.
        package var departed: [ChildIdentityStep: (placement: ChildPlacement, zIndex: Double)] = [:]

        /// Where each child that has come to draw nothing is drawn while its
        /// glide runs — where it was — keyed by what it is among the
        /// children; empty when nothing moves. See
        /// ``RenderContext/glidingPlacements(of:drawing:at:departing:)``.
        package var held: [ChildIdentityStep: ChildPlacement] = [:]

        /// Which of ``entries`` are fading in, or `nil` when none is — the
        /// question a settled container's frame asks beside ``gliding``.
        package var arriving: [Bool]?

        /// The children that have gone and are still playing a transition of
        /// their own where they were. Empty, nearly always.
        ///
        /// Not what a child drew: one with no transition of its own goes at
        /// once (`ChildFade`), so a record keeps no picture from one frame to
        /// the next.
        package var leaving: [LeavingChild] = []
        /// What a container that windows its rows drew of them
        /// (``WindowedRowFade``), which keeps no ``entries``: `nil` for every
        /// other container.
        package var window: WindowedRowRecord?

        /// The pass this record was last asked about.
        package var lastPass: UInt64

        /// The pass and walk it was first made in. A change in a LATER walk of
        /// that same pass is still its appearance — the walk before was never
        /// shown — and moves nothing, as ``AnimationStore`` treats a value.
        package let appeared: (pass: UInt64, walk: UInt64)

        init(entries: [ChildPlacementEntry], pass: UInt64, walk: UInt64) {
            self.entries = entries
            self.lastPass = pass
            self.appeared = (pass, walk)
        }
    }

    /// A bordered box's memory of its size, kept by the same rules as a
    /// ``Record`` (see ``RenderContext/glidingSize(width:height:)``).
    package final class SizeRecord: PassStamped {
        /// The size the box last laid itself out at, `x` its width and `y`
        /// its height: what it glides to, or draws at when it is not gliding.
        package var size: ChildPlacement

        /// Whether the box is drawn at a size gliding to ``size``: the one
        /// question a box at rest asks.
        package var gliding = false

        /// The size its glide started from: its old size, or where a glide it
        /// interrupted had got to.
        package var from: ChildPlacement

        package var lastPass: UInt64
        package let appeared: (pass: UInt64, walk: UInt64)

        init(size: ChildPlacement, pass: UInt64, walk: UInt64) {
            self.size = size
            self.from = size
            self.lastPass = pass
            self.appeared = (pass, walk)
        }
    }

    private var records = PassTable<Record>()
    private var sizes = PassTable<SizeRecord>()

    /// Which pass is being rendered — see ``AnimationStore``'s, which this
    /// copies rather than shares, so that each store prunes by its own.
    private var pass: UInt64 = 0

    /// The subtrees a memo served this pass (``retainServedSubtree(_:)``).
    private var servedRoots: [ViewIdentity] = []

    /// The subtrees a memo served on the pass before this one, and an index of
    /// them made the first time this pass asks (``wasServedLastPass(_:)``).
    private var servedRootsLastPass: [ViewIdentity] = []
    private var servedLastPassIndex: RetainedSubtreeIndex?

    /// The fewest records a prune is run at: see "When records are
    /// forgotten".
    package static let minimumPruneThreshold = 512

    /// How many records the table may hold before the end of a pass prunes
    /// it: twice what the last prune left, and at least
    /// ``minimumPruneThreshold``.
    package var pruneThreshold: Int { records.pruneThreshold }

    /// Creates an empty store.
    package init() {}

    /// How many containers are remembered (tests, diagnostics).
    package var count: Int { records.entries.count }
}

/// A record a ``PlacementStore`` keeps while its view is on screen: stamped
/// with the pass it was last asked about.
package protocol PassStamped: AnyObject {
    /// The pass this record was last asked about.
    var lastPass: UInt64 { get set }

    /// The pass and walk it was first made in. A change in a LATER walk of
    /// that same pass is still its appearance — the walk before was never
    /// shown — and moves nothing, as ``AnimationStore`` treats a value.
    var appeared: (pass: UInt64, walk: UInt64) { get }
}

/// One table of a ``PlacementStore``'s records, by identity, with what its
/// pruning keeps of it: see "When records are forgotten".
private struct PassTable<Entry: PassStamped> {
    var entries: [ViewIdentity: Entry] = [:]

    /// How many records this pass has asked about or made: when that is all
    /// of them, nothing can be stale and the end of the pass looks at none.
    var askedThisPass = 0

    /// How many records the table may hold before the end of a pass prunes
    /// it: twice what the last prune left, and at least
    /// ``PlacementStore/minimumPruneThreshold``.
    var pruneThreshold = PlacementStore.minimumPruneThreshold

    /// Notes that `replaced`, the record a new one took the place of, if
    /// any, was not yet asked about this pass.
    mutating func made(replacing replaced: Entry?, pass: UInt64) {
        if replaced?.lastPass != pass { askedThisPass += 1 }
    }

    /// Whether the end of a pass has anything to prune.
    var needsPruning: Bool { entries.count > pruneThreshold && entries.count > askedThisPass }

    /// Forgets the records not asked about in `pass` that `served` does not
    /// keep, and sets the next threshold from what is left.
    /// Collect-then-remove, the spelling ``AnimationStore/endRenderPass()``
    /// uses and says why.
    mutating func prune(pass: UInt64, served: inout RetainedSubtreeIndex) {
        var stale: [ViewIdentity] = []
        for (identity, record) in entries where record.lastPass != pass {
            if !served.retains(identity) { stale.append(identity) }
        }
        for identity in stale { entries.removeValue(forKey: identity) }
        pruneThreshold = max(PlacementStore.minimumPruneThreshold, 2 * entries.count)
    }

    mutating func removeAll() {
        entries.removeAll()
        askedThisPass = 0
        pruneThreshold = PlacementStore.minimumPruneThreshold
    }
}

extension PlacementStore {
    /// The record of the container at `identity`, stamped as asked about this
    /// pass, or `nil` the first time it is seen — and the first time it is
    /// seen again after a pass it was not on screen: neither rendered nor in
    /// a subtree a memo served. Such a record is of a frame nobody has seen
    /// since, and is dropped (see "When records are forgotten").
    package func record(at identity: ViewIdentity) -> Record? {
        live(in: &records, at: identity)
    }

    /// The record at `identity` in `table`, stamped as asked about this pass,
    /// or `nil` where ``record(at:)`` says.
    private func live<Entry>(in table: inout PassTable<Entry>, at identity: ViewIdentity) -> Entry? {
        guard let record = table.entries[identity] else { return nil }
        if record.lastPass != pass {
            guard record.lastPass == pass &- 1 || wasServedLastPass(identity) else {
                table.entries.removeValue(forKey: identity)
                return nil
            }
            record.lastPass = pass
            table.askedThisPass += 1
        }
        return record
    }

    /// Whether the view at `identity` stood in a subtree a memo served on the
    /// pass before this one — on screen as it was last drawn, though nothing
    /// in it rendered. Asked of a record a pass went by without, which is
    /// rare: a container rendered on every pass never asks.
    package func wasServedLastPass(_ identity: ViewIdentity) -> Bool {
        guard !servedRootsLastPass.isEmpty else { return false }
        // Taken out while it is asked, so the verdicts it keeps are written
        // in place rather than into a copy.
        var index = servedLastPassIndex ?? RetainedSubtreeIndex(roots: servedRootsLastPass)
        servedLastPassIndex = nil
        defer { servedLastPassIndex = index }
        return index.retains(identity) || servedRootsLastPass.contains(identity)
    }

    /// Remembers `entries` as the container at `identity` first lays them
    /// out, on `walk` of the pass.
    package func remember(_ entries: [ChildPlacementEntry], at identity: ViewIdentity, walk: UInt64) {
        guard !isDrawingThrowaway else { return }
        let record = Record(entries: entries, pass: pass, walk: walk)
        records.made(replacing: records.entries.updateValue(record, forKey: identity), pass: pass)
    }

    /// The size record of the box at `identity`, stamped as asked about this
    /// pass, or `nil` where ``record(at:)`` gives none.
    package func sizeRecord(at identity: ViewIdentity) -> SizeRecord? {
        live(in: &sizes, at: identity)
    }

    /// Remembers `size` as the box at `identity` first lays itself out at, on
    /// `walk` of the pass.
    package func remember(size: ChildPlacement, at identity: ViewIdentity, walk: UInt64) {
        guard !isDrawingThrowaway else { return }
        let record = SizeRecord(size: size, pass: pass, walk: walk)
        sizes.made(replacing: sizes.entries.updateValue(record, forKey: identity), pass: pass)
    }

    /// Whether `record` was made in this pass, on a walk other than `walk`.
    package func appearedEarlierThisPass(_ record: some PassStamped, walk: UInt64) -> Bool {
        record.appeared.pass == pass && record.appeared.walk != walk
    }

    /// Starts a pass.
    ///
    /// Called from ``StateStorage/beginRenderPass()``.
    package func beginRenderPass() {
        pass &+= 1
        records.askedThisPass = 0
        sizes.askedThisPass = 0
        swap(&servedRoots, &servedRootsLastPass)
        servedRoots.removeAll(keepingCapacity: true)
        servedLastPassIndex = nil
    }

    /// Declares that a memo served the subtree at `root` this pass: the
    /// containers below it are on screen as they last drew, so their records
    /// are kept though none of them rendered.
    ///
    /// Called where a memo serves (`ValueMemo.renderMemoized`) — beside
    /// `StateStorage.retainSubtree(_:)`, which a window that skips its rows
    /// calls too, and that one is not this: see "What keeps a record alive".
    package func retainServedSubtree(_ root: ViewIdentity) {
        guard !isDrawingThrowaway else { return }
        servedRoots.append(root)
    }

    /// Whether a view stands in a subtree a memo served this pass, as an
    /// answer to ask of many: on screen as it last drew, though nothing in it
    /// rendered. For the end of a pass, which ``wasServedLastPass(_:)`` is
    /// not (it asks of the pass before).
    package func servedThisPass() -> (ViewIdentity) -> Bool {
        let roots = servedRoots
        guard !roots.isEmpty else { return { _ in false } }
        var index = RetainedSubtreeIndex(roots: roots)
        return { index.retains($0) || roots.contains($0) }
    }

    /// Once the table has outgrown ``pruneThreshold``, forgets the
    /// containers that neither rendered this pass nor stand in a subtree a
    /// memo served, and sets the next threshold from what is left.
    ///
    /// Called from ``StateStorage/endRenderPass()``. Below the threshold it
    /// looks at nothing — see "When records are forgotten" for why not every
    /// pass.
    package func endRenderPass() {
        guard records.needsPruning || sizes.needsPruning else { return }
        var served = RetainedSubtreeIndex(roots: servedRoots)
        if records.needsPruning { records.prune(pass: pass, served: &served) }
        if sizes.needsPruning { sizes.prune(pass: pass, served: &served) }
    }

    /// Forgets everything.
    package func removeAll() {
        records.removeAll()
        sizes.removeAll()
        servedRootsLastPass.removeAll()
        servedLastPassIndex = nil
    }
}

// MARK: - What is remembered of a child

/// Where a container drew a child, in cells from the container's top-leading
/// corner.
package struct ChildPlacement: Equatable, Sendable {
    package var x: Int
    package var y: Int

    package init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    /// The placement as an animatable value, for the ``AnimationStore``.
    var animatable: AnimatablePair<Double, Double> {
        AnimatablePair(Double(x), Double(y))
    }

    /// The cell a placement part-way through a glide is drawn at.
    init(_ value: AnimatablePair<Double, Double>) {
        // `Int(cells:)`: an animation's value between two placements is the
        // curve's, and a custom curve can overshoot to anything, NaN included;
        // held as a stated length, as it is where the child is composited.
        self.init(
            x: Int(cells: value.first.rounded()).heldToStatedLength,
            y: Int(cells: value.second.rounded()).heldToStatedLength)
    }
}

/// One child as a container last laid it out: what it is, where it went, how
/// it stacks against its siblings, and whether it drew anything there.
package struct ChildPlacementEntry: Equatable {
    package var step: ChildIdentityStep
    package var placement: ChildPlacement
    package var zIndex: Double
    /// Whether it drew no rows or no columns: what it shows, if anything, is
    /// what it carries past its frame.
    package var drawsNothing: Bool
    /// Whether it was the slot of a view still leaving (`ChildView.isDeparting`),
    /// laid out by a container that holds a removal's room: when the slot
    /// goes, the removal has played, and nothing is left to play.
    package var isDeparting: Bool
    /// The type of the view it was — what a transition of its own was left by,
    /// where its step does not say (`ChildFade`). Read once a child has gone.
    package var viewType: Any.Type

    package init(
        step: ChildIdentityStep, placement: ChildPlacement, zIndex: Double, drawsNothing: Bool,
        isDeparting: Bool, viewType: Any.Type
    ) {
        self.step = step
        self.placement = placement
        self.zIndex = zIndex
        self.drawsNothing = drawsNothing
        self.isDeparting = isDeparting
        self.viewType = viewType
    }

    package static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.step == rhs.step && lhs.placement == rhs.placement && lhs.zIndex == rhs.zIndex
            && lhs.drawsNothing == rhs.drawsNothing && lhs.isDeparting == rhs.isDeparting
            && ObjectIdentifier(lhs.viewType) == ObjectIdentifier(rhs.viewType)
    }
}

/// A child that has gone from its container, still drawn where it was while
/// it plays a transition of its own — see `ChildFade`.
package struct LeavingChild {
    /// What it was among the children.
    package var step: ChildIdentityStep
    /// Where it is drawn: where it was when it went.
    package var placement: ChildPlacement
    /// How it stacked against its siblings.
    package var zIndex: Double
    /// Where its removal is played from: what it left in the
    /// `DepartureStore` at this identity, by a view of ``type``.
    package var identity: ViewIdentity
    package var type: Any.Type
}
