//  🖥️ TUI — A Terminal UI framework for Swift
//  StackUniformWindow.swift
//
//  The uniform-extent fast path of "Locating things without drawing them"
//  (§5i, worked example §6e): when a windowed lazy stack's rows provably
//  share one extent, every placement is arithmetic — the visible ordinals
//  come from a division, the prefix and suffix are single blank blocks of
//  exact height, and a frame touches O(window) rows instead of measuring
//  all N. The extent is a HYPOTHESIS: seeded from row 0, verified against
//  every row this path actually measures, and falsified same-frame — a row
//  of a different height flips the stack to the exact full walk before
//  anything wrong is drawn, permanently (the flag persists).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - Persistent hypothesis state

/// `StateStorage` property indices for `_VStackCore` (file-scope: a generic
/// type cannot hold static storage).
private enum VStackStateIndex {
    /// The `UniformWindowState` hypothesis box. Negative: the box lives at the
    /// stack's OWN identity, and a lone non-`ChildViewProvider` child (one
    /// composite view, `someView.padding()`, an `if` without `else`, an
    /// `AnyView`) is TRANSPARENT — it pushes no child identity, so its first
    /// `@State` would bind that very key. Range -70, claimed in
    /// ``StateStorage/StateKey``'s table.
    static let uniformWindow = -70
}

/// A band row as the uniform render measured it: `fills` when it is
/// width-flexible, whose `width` is then only how far it filled the width it
/// was offered (``RowWidthRecords``' `fills`).
typealias UniformBandRow = (ordinal: Int, child: ChildView, width: Int, fills: Bool)

/// The widest rows a windowed stack has measured, kept as the running maxima
/// of every row any of its paths has seen: records in increasing ordinal order
/// whose widths strictly increase, so ``width(forFirst:)`` is the widest known
/// row among the first `k`.
///
/// The ordinal is the part that matters. A windowed stack answers measures from
/// three paths — the uniform arithmetic seek, the anchored estimate, the exact
/// walk — and each reports for a different PREFIX of the stack: the rows its
/// height budget has room for. A single global maximum answers the short
/// budgets with a row they would never reach, which is how a stack came to
/// measure one width on its first frame (an arm that walks the prefix) and
/// another on its second (the seek, answering from a global maximum).
struct RowWidthRecords {
    /// Running maxima over rows filed by ordinal: records in increasing ordinal
    /// order whose widths strictly increase, so ``maximum(forFirst:)`` is the
    /// widest noted among the first `k`.
    struct RunningMaxima {
        private(set) var records: [(ordinal: Int, width: Int)] = []

        /// The widest noted among the first `count`, or 0 when none is.
        func maximum(forFirst count: Int) -> Int {
            var result = 0
            // Widths increase with ordinal, so the last record before the fold
            // is the maximum; the array holds only record-setting rows, so this
            // is a handful of steps even for a stack of millions.
            for record in records {
                guard record.ordinal < count else { break }
                result = record.width
            }
            return result
        }

        /// Files a width, keeping only what changes an answer.
        mutating func note(ordinal: Int, width measured: Int) {
            guard measured > maximum(forFirst: ordinal + 1) else { return }
            let index = records.firstIndex { $0.ordinal >= ordinal } ?? records.count
            if index < records.count, records[index].ordinal == ordinal {
                records[index].width = measured
            } else {
                records.insert((ordinal, measured), at: index)
            }
            // A wider row earlier makes every narrower record after it unreachable.
            while index + 1 < records.count, records[index + 1].width <= measured {
                records.remove(at: index + 1)
            }
        }
    }

    /// Rows with a width of their own.
    private var widths = RunningMaxima()

    /// Rows that reported themselves width-FLEXIBLE — they would take more if
    /// they were offered it — filed by the width they reported: how far they
    /// FILLED their offer. That is the offer itself for a row that fills it
    /// (a `Spacer` between two texts; a `.frame(maxWidth: 40)` offered less
    /// than 40), or a column or two short of it for one squeezed below what it
    /// wants, whose layout drops whatever no longer fits whole.
    ///
    /// Kept apart because that number is not a width. Such a row is as wide as
    /// any ask up to it, and wider than it by an amount the offer hid — to the
    /// next ask, a `.frame(maxWidth: 40)` filled at 39 and a `Spacer` between
    /// two texts filled at 39 look the same, and one of them is 40 wide at 60
    /// and the other 60. Filed with the widths, it answered every wider ask
    /// with the column count the render happened to offer: one short under a
    /// `ScrollView`, whose render offers its content the viewport less the
    /// scrollbar's column, and the OLD terminal's width after a resize. Filed
    /// as filling any width, it answered the capped row's asker with its whole
    /// offer. What it is at a wider ask only a measure at that ask can say —
    /// ``_VStackCore/widthCountingFillers(_:children:walked:state:proposal:widthLimit:context:)``.
    ///
    /// Told apart by flexibility alone, not by whether the row reached its
    /// offer (``ContentWidthAsk/hasNoWidthOfItsOwn(_:limit:)``): a filling row squeezed a
    /// column below its offer — `note 16`, a `Spacer` and `#16` offered 8
    /// reports 7, having dropped `#16` — has no more of a width of its own
    /// than one that reached it, and filed as 7 wide it was answered 7 at
    /// every ask.
    private var fills = RunningMaxima()

    /// Whether any row has been recorded yet — distinct from "widest is zero".
    private(set) var isSeeded = false

    /// The widest row with a width of its own known among the first `count`,
    /// or 0 when none is.
    func width(forFirst count: Int) -> Int {
        widths.maximum(forFirst: count)
    }

    /// How far the flexible rows among the first `count` filled their offers,
    /// at the most — 0 when none is known to be flexible.
    func fillReach(forFirst count: Int) -> Int {
        fills.maximum(forFirst: count)
    }

    /// The first row known to be flexible, when it is among the first
    /// `count`. Every row before it has a width of its own: the records keep
    /// the earliest filler whatever it filled, since nothing before it can
    /// have filled more.
    func firstFiller(before count: Int) -> Int? {
        guard let first = fills.records.first, first.ordinal < count else { return nil }
        return first.ordinal
    }

    /// The ordinals in `range` of the fillers the records keep — the first
    /// to fill as far as each, not every row that did.
    func recordedFillers(in range: Range<Int>) -> [Int] {
        fills.records.compactMap { range.contains($0.ordinal) ? $0.ordinal : nil }
    }

    /// Marks the records seeded even when no row set one (an empty stack, or
    /// rows of zero width): "seeded" is about whether the sample has run.
    mutating func markSeeded() {
        isSeeded = true
    }

    /// Records a measured row, keeping only what changes an answer: its width,
    /// or — when it is flexible — how far it filled.
    mutating func note(ordinal: Int, size: ViewSize) {
        if size.isWidthFlexible {
            fills.note(ordinal: ordinal, width: size.width)
        } else {
            widths.note(ordinal: ordinal, width: size.width)
        }
    }
}

// "Locating things without drawing them", §5e.
/// The windowed stack's persisted window state: the uniformity
/// hypothesis, and — for variable-height content — the scroll anchor
/// (`ScrollAnchor { item, offsetWithin }`, held here in ordinal
/// form beside the running extent estimate). File-scope (not nested in
/// `_VStackCore`) so non-generic helpers can hold it.
final class StackWindowState {
        /// Every row is exactly this tall, as far as this path has measured.
        /// `nil` until seeded (from row 0, on the render path only).
        ///
        /// Render-path-only because this is a HYPOTHESIS taken from a sample —
        /// one row, taken under one proposal — and a sample's answer depends on
        /// how it was taken. Row 0 is always the row, but not always at the same
        /// width: a measure asks at whatever width its caller is trying (a
        /// dialog's trial widths, a ladder's rungs), where row 0 can wrap to a
        /// different height than the render draws it at, and kept, that height
        /// would be every row's pitch. So the stack's size would depend on which
        /// speculative passes happened to run, which is the one thing a measure
        /// may not do (see ``RenderContext/isMeasuring``). A complete aggregate
        /// taken the same way whoever takes it has no such dependence and may be
        /// written from a measure — `StackContentWidth.swift` is the worked
        /// example.
        var hypothesisExtent: Int?

        /// A measured row disagreed: uniform arithmetic is dead, permanently
        /// — this stack uses the anchored walk (large N) or the exact full
        /// walk (small N) from then on.
        var broken = false

        /// The widest rows the render paths have measured — a one-time seed
        /// sample plus every verified band row, grow-only — each remembered
        /// with the ordinal it came from. Empty until the first uniform render
        /// seeds it (seeding is a render-path mutation, like the extent).
        /// Lets `uniformSeekSizeThatFits` answer without measuring: before it,
        /// every measure re-sampled up to 64 rows for width/flexibility, which
        /// on any cache-invalidating frame (any `@State` write clears the memo)
        /// is the WHOLE stack for ≤64 rows — every frame.
        var rowWidths = RowWidthRecords()

        /// The widest row over every row, and the prefix it was taken
        /// over — the two-axis content-width answer. See
        /// `StackContentWidth.swift`, which owns every rule about it.
        var contentWidth: ContentWidthRecord?

        /// Cached 16-row anchored width/flexibility samples (up to 4 slots keyed
        /// by proposal width and measure generation, e.g. scrollbar/no-scrollbar).
        var anchoredSamples: [AnchoredSampleRecord] = []

        /// The version of the rows ``contentWidth`` was taken over, by which
        /// the record is matched to the rows the stack is handed
        /// (``ContentWidthRecord/rowsToken``). Beside the record rather than
        /// in it, as the token outlives any one record: one is minted only
        /// when the rows change.
        let rowsVersion = DataVersion()

        /// The rows a walk in from an edge found nothing to focus in — their
        /// version (``rowsVersion``), their data and how many — or `nil`: the
        /// focus passes this stack by, as it passes an eager stack of rows with
        /// nothing to focus, without walking every row again on every Tab
        /// until the rows change, and then only the rows they gained when
        /// they grew (`_VStackCore.edgeFocusStop`). Rows with no data
        /// signature are kept by their count alone.
        var focuslessRows: (version: DataVersion.Token?, rows: AnyEquatableBox?, count: Int)?

        /// The rows the last walks in from each edge found (`nil`, nothing),
        /// kept for the frame they were walked in (the focus manager's render
        /// generation) so the content drawn again within it does not walk
        /// again (`_VStackCore.edgeFocusStop`).
        var edgeStopsOfFrame: (frame: UInt64, count: Int, stops: [VerticalEdge: Int?])?

        /// The row the last walk in from each edge found, by the rows' count
        /// and version (``rowsVersion``), or for rows with no data signature
        /// (`version` `nil`) the keys that had arrived
        /// (``FocusManager/keyGeneration``), so a walk asked again on every
        /// frame the focus stands beside the stack asks only that row again
        /// (`_VStackCore.edgeFocusStop`).
        var edgeStopsByVersion:
            [VerticalEdge: (version: DataVersion.Token?, keys: UInt64, count: Int, stop: Int)] = [:]

        /// The row the last walk past the continuation probe's reach found in
        /// each direction (+1, −1) from the focused row (`nil`, none to the
        /// stack's end), by the rows' count, the focused row and the rows'
        /// version (``rowsVersion``), or for rows with no data signature
        /// (`version` `nil`) the keys that had arrived
        /// (``FocusManager/keyGeneration``), so a walk asked on every frame
        /// the focus is in the stack is made once a focus move, and once a data
        /// change or a key (`_VStackCore.farFocusContinuation`).
        var farContinuations:
            [Int: (version: DataVersion.Token?, keys: UInt64, count: Int, focused: Int, stop: Int?)] = [:]

        /// What the probe beside the focused row found in each direction
        /// (+1, −1) within its reach (`nil`, nothing there), by everything a
        /// change to it would move (``ReachKey``), so a frame that changed
        /// nothing asks only the row found (`_VStackCore.nearFocusContinuation`).
        var nearContinuations: [Int: (key: ReachKey, stop: Int?)] = [:]

        /// The rows around where each long walk for the focus ring stopped,
        /// kept in the render cache while the focus stands at either end of
        /// the walk (`StackWalkWindow.swift`).
        var walkWindows: [WalkWindow.Key: WalkWindow] = [:]

        /// What the probe beside the focused row is kept by: the rows' version
        /// (``rowsVersion``) or, for rows with no data signature, the keys that
        /// had arrived (``FocusManager/keyGeneration``); the clears the render
        /// cache had made (``RenderCache/invalidationGeneration``), which any
        /// write a row's drawing could show moves; the rows' count; and the
        /// focused row.
        struct ReachKey: Equatable {
            let version: DataVersion.Token?
            let keys: UInt64
            let changes: Int
            let count: Int
            let focused: Int
        }

        /// The search of an app's lazy stack under way, for each store, for
        /// the row a waiting value binds, a slice of it a pass
        /// (`StackBoundFocusSeek.swift`).
        var boundFocusSearches: [String: LazyFocusSearch] = [:]

        /// The last search of an app's lazy stack, for each store, that looked
        /// at every row and found none binding a waiting value, so a stale
        /// value written again and again is searched for once while it and the
        /// rows stay the same.
        var boundFocusMisses: [String: LazyFocusMiss] = [:]

        /// Where a walk into a pulled column's children begins: the child,
        /// and the edge it comes in by.
        struct EntryWalkStart: Hashable {
            let start: Int
            let edge: VerticalEdge
        }

        /// The children each walk into this pulled column reached
        /// (`_VStackCore.entryWalk`), by where it began, kept for the version
        /// of the children's data (``rowsVersion``): asked on every frame the
        /// focus stands beside the column, and walked again only when the
        /// data changes. Nothing for children with no data signature.
        var entryWalks: (version: DataVersion.Token, walks: [EntryWalkStart: [Int]])?

        /// The rows the last band render DREW — the viewport's rows, not the
        /// focus targets rendered beside them. After a write, the challenge
        /// re-measures these with the row the record names as its widest
        /// (`StackContentWidth.swift`): a row being written on screen is the
        /// one most likely to have moved, and a write that widens a row the
        /// record does not name is otherwise unseen until a walk starts over.
        /// A render-path mutation, and what it records is what was drawn.
        var drawnOrdinals: Range<Int> = 0..<0

        /// The widest row the LAST uniform render actually drew. The reported
        /// width is never below it: a stack must not tell its parent it is
        /// narrower than the band it is putting on screen, however few of the
        /// first rows that band contains (scrolled to row 300, the first nine
        /// rows are not what is drawn). Rows with a width of their own only:
        /// the flexible ones are ``bandFillers``.
        var bandWidth = 0

        /// The rows the last uniform render drew that were width-flexible,
        /// and how far they filled — the same floor as ``bandWidth``, for rows
        /// whose width at a wider ask only a measure there can tell (see
        /// ``RowWidthRecords``' `fills`). Reused frame to frame, so keeping
        /// it allocates nothing once its capacity has settled.
        ///
        /// Whether the stack is width-flexible is theirs to say, at each ask:
        /// a flag kept from the band once said "flexible" for good, the first
        /// time any drawn row filled — a capped row drawn below its cap
        /// included, which past the cap is not.
        var bandFillers: [Int] = []
        var bandFillReach = 0

        var hypothesisHeightFlexible = false

        /// Ordinals of recently rendered rows by their stable key, so the
        /// focused row (which moved off-window and must keep registering)
        /// resolves O(1) instead of re-scanning all keys. Rebuilt each fast
        /// frame from the rows it rendered; a miss falls back to the key
        /// scan — the documented Ω(n) id→ordinal cost, paid only on a cold
        /// jump and memoised while focus stays put.
        var rowOrdinalMemo: [String: Int] = [:]

        // MARK: Anchor (variable-height content, §5e/§6a)

        /// The scroll position the anchored walk reads and moves when no scroll
        /// view hands it one — a window a test injects. Under a scroll view the
        /// walk moves the scroll view's own (``ScrollContentWindow/anchor``).
        let ownAnchor = ScrollContentAnchor()

        /// A pulled column's anchored row, when that row is pulled too: which
        /// row, and where its end fell in its own lines the last time it drew
        /// (`StackPulledColumn.swift`). Its pitch for the walk across it, which
        /// a measure knows only as an estimate in no particular lines.
        var pulledAnchorRow: (ordinal: Int, key: String?, end: Int)?

        /// The requests a pulled column handed its pulled children on the last
        /// frame, by the child's identity: a child handed another this frame
        /// has its memo entries dropped first (`StackPulledColumn.swift`).
        var pulledRequests: [ViewIdentity: ScrollContentWindow] = [:]

        /// The row key a bound `.anchorPosition(.row(id))` last DESIGNATED, or
        /// `nil` when the anchor is the implicit top-visible row.
        ///
        /// Remembered so a designation is *adopted* once, when it changes: the
        /// key itself is re-asserted every frame (that is what holds the row),
        /// but re-seeding ``ScrollContentAnchor/within`` every frame would drag the row
        /// to the viewport top instead of leaving it where it sits.
        var designatedAnchorKey: String?

        /// The screen line the designated row is held on — its distance below
        /// the viewport top, adopted when the designation changes and held
        /// thereafter. Used by the paths that place rows at ABSOLUTE content y
        /// (uniform arithmetic, exact walk), where holding a row means moving
        /// the offset under it; see `StackDesignatedAnchor.swift`. The anchored
        /// walk holds its row through ``ScrollContentAnchor/within`` instead, being
        /// anchor-relative by construction.
        var anchorHeldScreenLine = 0

        /// The row at the viewport's top when the stack last drew a frame, on
        /// whichever path, for ``ScrollWindowHold/topRow`` to hold on the next
        /// — see `StackTopRowHold.swift`. On the anchored walk it is the anchor.
        var heldTopRow: HeldTopRow?

        /// Running average of measured row pitches (row + spacing) over every
        /// measure of every frame, on every path: what a measure of the stack
        /// prices rows it never measured at, and what a pulled column prices
        /// its children past the band at. The anchored walk's own readings —
        /// its total, a far jump's landing, a seek's priced place — take the
        /// per-row sample of the rows it walks instead
        /// (``noteRowShape(width:children:)``).
        var measuredPitchTotal = 0
        var measuredPitchCount = 0

        func recordMeasuredPitch(_ pitch: Int) {
            // Halved together, so the average keeps its value, before either
            // can reach the top: the count of every row measured in every pass
            // is never reset, and on wasm32 (32-bit `Int`) a stack walked
            // every frame took it past `Int.max`, where the add trapped, and
            // the total to its saturation, where the average sank. Not a wrap,
            // as the statistics take: this count divides, and a wrapped one
            // would price rows at nonsense. Halving makes the older rows weigh
            // less, never the average move for rows that keep one pitch.
            if measuredPitchCount >= Self.pitchCountBound || measuredPitchTotal >= Int.max / 2 {
                measuredPitchTotal /= 2
                measuredPitchCount /= 2
            }
            measuredPitchTotal = measuredPitchTotal.saturatingAdding(pitch)
            measuredPitchCount += 1
        }

        /// A row with lines, below a sample of rows that had none: the first a
        /// measure asks again (`_VStackCore.holdsRowWithLines`).
        var rowSeenWithLines: Int?

        /// The count past which ``recordMeasuredPitch(_:)`` halves its running
        /// total and count: a million rows, far past any one pass, and far
        /// below the top of a 32-bit `Int`.
        static let pitchCountBound = 1 << 20

        /// The anchored walk's samples, one per run of rows it walks, the
        /// newest last, kept for the last four.
        private var pitchSamples: [RowPitchSampleRun] = []

        /// The sample for `children` drawn `width` wide, made the newest: the
        /// one an anchored walk of them records its pitches in and prices its
        /// rows by (``estimatedLines(ofRows:spacing:sample:)``).
        ///
        /// A run of rows is a width and the rows, told by their first and last
        /// rows' keys and their count: the same keys at the same count, or the
        /// old last row's key where it was under a greater count (an append),
        /// are the same run. Rows that are other rows — a replacement, a
        /// prepend, a cut from the front, a width that re-wraps them — get a
        /// sample of their own, afresh. Kept, a viewer that showed another
        /// document in the same stack priced it by the last one's rows, and a
        /// terminal made narrow enough to wrap every row went on pricing them
        /// at one line. Several runs, not one: a stack can walk several in a
        /// frame (at the width it is drawn and the one its scroll bar leaves,
        /// say), each of which would start the other's afresh.
        ///
        /// Keys, not the rows' data: a few key reads a frame, where comparing
        /// the data (or asking whether the new data extends the old) walked
        /// every row of a log on every frame it grew — `session/log` 15.6%
        /// slower — and ``rowsVersion``, which the content-width record keeps,
        /// remembers one value only, so the two would each see the other's as
        /// a change. Rows edited in place under the same keys keep their run;
        /// each re-measured row replaces its own sample.
        @MainActor func noteRowShape(width: Int, children: ChildViewCollection) -> RowPitchSampleBox {
            let count = children.count
            let firstKey = count > 0 ? children.key(at: 0) : nil
            let lastKey = count > 0 ? children.key(at: count - 1) : nil
            let index = pitchSamples.lastIndex { run in
                guard run.width == width, run.firstKey == firstKey else { return false }
                if run.rowCount == count { return run.lastKey == lastKey }
                return run.rowCount < count && run.lastKey != nil && children.key(at: run.rowCount - 1) == run.lastKey
            }
            var run = index.map { pitchSamples.remove(at: $0) } ?? RowPitchSampleRun(width: width)
            run.firstKey = firstKey
            run.lastKey = lastKey
            run.rowCount = count
            if pitchSamples.count >= 4 { pitchSamples.removeFirst() }
            pitchSamples.append(run)
            return run.box
        }

        /// What a measure of the stack reads from this state that its render
        /// writes: the pitch rows it never measured are estimated at, and
        /// whether that pitch came from rows the render measured (the measure
        /// estimates from its own sample until one has). A render that moves it
        /// has changed the stack's answer mid-pass — see `renderWindow`.
        struct MeasuredEstimate: Equatable {
            var pitch: Int
            var fromRenderedRows: Bool
        }

        func measuredEstimate(spacing: Int) -> MeasuredEstimate {
            MeasuredEstimate(pitch: estimatedPitch(spacing: spacing), fromRenderedRows: measuredPitchCount > 0)
        }

        /// The estimated pitch: measured average (rounded, not truncated —
        /// truncation systematically over-shoots seeks), else the uniform
        /// seed, else one line. Never below 1 (division safety). Of `sample`,
        /// an anchored walk's own, when it has one.
        func estimatedPitch(spacing: Int, sample: RowPitchSample? = nil) -> Int {
            if let rounded = sample?.roundedPitch { return rounded }
            if measuredPitchCount > 0 {
                let rounded = (measuredPitchTotal + measuredPitchCount / 2) / measuredPitchCount
                return max(1, rounded)
            }
            if let hypothesisExtent { return max(1, hypothesisExtent + spacing) }
            return 1
        }

        /// `rows` rows never measured, in lines: at the mean of `sample`, an
        /// anchored walk's own (``RowPitchSample/lines(ofRows:)``), else at
        /// ``estimatedPitch(spacing:sample:)``; held at
        /// ``StackWindowState/estimatedLinesCeiling``, as a `ForEach(0..<Int.max)` has more lines
        /// than `Int` counts.
        func estimatedLines(ofRows rows: Int, spacing: Int, sample: RowPitchSample? = nil) -> Int {
            (sample?.lines(ofRows: rows) ?? Int.lines(ofRows: rows, pitch: estimatedPitch(spacing: spacing)))
                .clampedToEstimatedLines
        }

        /// How many whole rows priced as ``estimatedLines(ofRows:spacing:sample:)``
        /// prices them `lines` lines hold: the row a far jump lands on.
        func estimatedRows(inLines lines: Int, spacing: Int, sample: RowPitchSample? = nil) -> Int {
            sample?.rows(inLines: lines) ?? lines / estimatedPitch(spacing: spacing)
        }
}

@MainActor extension _VStackCore {
    func uniformWindowState(context: RenderContext) -> StackWindowState {
        let stateStorage = context.requiredStateStorage
        let key = StateStorage.StateKey(
            identity: context.identity, propertyIndex: VStackStateIndex.uniformWindow)
        let box: StateBox<StackWindowState> = stateStorage.storage(
            for: key, default: StackWindowState())
        // The box lives at the stack's OWN identity, which nothing else marks
        // active: _VStackCore is Renderable (no body-hydration markActive) and
        // registers no focusable, and retainSubtree protects strict
        // DESCENDANTS only. Without this, endRenderPass pruned the anchor
        // and hypothesis every frame — each "anchored" frame silently
        // re-derived from scratch (deterministic, so single-data tests
        // couldn't see it; the §5f insert-above test caught it).
        stateStorage.markActive(context.identity)
        return box.value
    }
}

// MARK: - The rows a band drew

@MainActor extension _VStackCore {
    /// Records the rows a band render drew — the uniform and anchored paths,
    /// on the frames they draw: the span of the band's own, for the width
    /// record's challenge (``StackWindowState/drawnOrdinals``); and every row
    /// drawn, focus targets with them (`all`), for a live sheet docked over
    /// the page to ask whether its presenter was left out
    /// (`StateStorage.noteWindowedRows`) — its row found as a focus target's
    /// is (``targetOrdinal(for:children:state:context:)``), by its key. `all`
    /// is not evaluated on a walk nobody will ask about, which is almost
    /// every walk.
    func recordDrawnRows(
        band: Range<Int>, all ordinals: @autoclosure () -> [Int], of children: ChildViewCollection,
        state: StackWindowState, context: RenderContext
    ) {
        recordDrawnBand(band, children: children, state: state, context: context)
        guard !context.isMeasuring, let stateStorage = context.stateStorage, stateStorage.notesWindowedRows
        else { return }
        let ordinals = Set(ordinals())
        stateStorage.noteWindowedRows(
            WindowedRows(
                root: context.identity,
                row: { targetOrdinal(for: $0.path, children: children, state: state, context: context) },
                isDrawn: { ordinals.contains($0) }))
    }
}

// MARK: - Focus-target key extraction

@MainActor extension _VStackCore {
    /// The `ForEach` key of the row a (default, path-derived) focus ID
    /// addresses below this stack, parsed straight out of the ID — the row's
    /// path component is `TypeName[key]` immediately after the stack's path.
    /// Explicit `.focusID("…")` strings embed no path and return `nil`: their
    /// row is found by the path their control registered at instead
    /// (`focusAddress(_:belowStackPath:context:)`).
    static func rowKey(inFocusID id: String, belowStackPath stackPath: String) -> String? {
        guard !stackPath.isEmpty, let range = id.range(of: stackPath) else { return nil }
        let rest = id[range.upperBound...]
        guard rest.first == "/" else { return nil }
        guard let open = rest.firstIndex(of: "["),
            !rest[rest.startIndex..<open].dropFirst().contains("/"),
            let close = rest[rest.index(after: open)...].firstIndex(of: "]")
        else { return nil }
        return String(rest[rest.index(after: open)..<close])
    }
}

// MARK: - The seek render

@MainActor extension _VStackCore {
    /// Renders the window by arithmetic seek, or returns `nil` when the
    /// uniform hypothesis is unusable (unseeded on a measure-only frame,
    /// previously broken, or falsified by a row measured right now) — the
    /// caller then takes the exact full-walk path in the same frame.
    func renderUniformSeekWindow(
        _ children: ChildViewCollection, window: ScrollContentWindow, context: RenderContext
    ) -> FrameBuffer? {
        let state = uniformWindowState(context: context)
        guard !state.broken else { return nil }
        guard !children.isEmpty else { return FrameBuffer() }

        // An explicit `.alignmentGuide` needs the whole run to place a row, and
        // materialising the whole run is exactly what this arithmetic path
        // exists to avoid. Decline instead, and let the exact slot walk — which
        // measures every row anyway — do the placement. Row 0 answers for all of
        // them: this path only runs over a uniformly keyed collection, whose
        // rows are built by one closure.
        guard !children[0].mayHaveExplicitGuide(.horizontal(alignment)) else { return nil }

        // Off-window rows leave the WINDOW, not the tree (§5h).
        context.stateStorage?.retainSubtree(context.identity)

        var childContext = context
        childContext.leaveScrollOrigin()
        let width = context.availableWidth

        // Seed the hypothesis from row 0 (render path: mutation is legal).
        guard let extent = uniformSeedExtent(state: state, children: children, width: width, context: childContext)
        else { return nil }
        let pitch = extent + spacing
        guard pitch > 0 else {
            refuteHypothesis(state, window: window)
            return nil
        }
        let count = children.count
        let totalHeight = Int.lines(ofRows: count, pitch: pitch).saturatingSubtracting(spacing)

        let proposal = ProposedViewSize(width: width, height: nil)
        guard
            let seeking = resolvingUniformSeek(
                in: window, children: children, state: state, pitch: pitch, extent: extent,
                totalHeight: totalHeight, proposal: proposal, context: childContext)
        else { return nil }
        // A designated row overrides the offset: the position follows the ROW.
        // Exact here — a uniform row's absolute y is arithmetic. With neither
        // it nor a seek, the row at the top keeps its line as the content
        // above it changes (`StackTopRowHold.swift`).
        let topRows = TopRowGeometry(count: count, key: { children.key(at: $0) }, y: { $0 * pitch })
        var (window, resolved, resolvedIsHold, verified, heldShift) = holdingRow(
            after: seeking, children: children, state: state, rows: topRows, rowHeight: extent,
            totalHeight: totalHeight, context: context)
        // The offset can lie past the content THIS hypothesis describes: the
        // opening frame of a bottom-anchored view is placed at the tail a
        // measure of the real rows found, and a shrink reaches here before the
        // ScrollView clamps. Then no row meets the window, so none is drawn —
        // and none is VERIFIED, so a false hypothesis outlived the one frame
        // that could refute it, and that frame was blank. Clamped to the extent,
        // as the exact walk clamps (`renderViewportWindow`), the band is the
        // last rows: drawn if the rows really are uniform, refuted by the first
        // that is not, and the exact walk draws the frame instead.
        //
        // The read-back sample is taken at the offset clamped to the scroll
        // CONTENT's extent instead: a section's footer below the stack is room
        // to scroll past the stack's last screenful, and a sample from the
        // band's offset named a row the footer had pushed off the top.
        var sampling = window
        sampling.offset = min(
            window.offset, window.scrollableOffsets(stackHeight: totalHeight).upperBound)
        window.offset = min(window.offset, max(0, totalHeight - window.viewportHeight))

        let candidates = candidateOrdinals(
            children: children, window: window, pitch: pitch, state: state, context: context)
        // The ring must continue past a non-focusable run adjacent to the
        // focused row (a disabled neighbour registers nothing and would end
        // the ring, trapping Tab inside the band) — probe for the nearest
        // focusable in each direction and render it too.
        let focusedOrdinal = targetOrdinal(
            for: context.environment.focusManager?.currentFocusedID, children: children, state: state, context: context)
        let continuations = focusRingStops(
            focusedOrdinal: focusedOrdinal,
            edges: RingEdges(window, state: state, rows: children.dataSignature), count: count, child: { children[$0] },
            lazy: lazyFocusSeek(children: children, state: state, around: candidates.band.first ?? 0),
            width: width, rowHeight: { _ in extent }, context: childContext)
        let offBand = Set(candidates.offBand).union(continuations.filter { !candidates.band.contains($0) }).sorted()
        let ringOnly = Set(continuations).subtracting(candidates.band).subtracting(candidates.offBand)
        // Classic mode (no reply channel) keeps every row inline in the
        // full-height canvas, exactly at its y. Band mode must NOT stretch
        // the band to reach a far focus target: the gap would materialise as
        // O(distance) blank lines every frame — and the universal render
        // clamp then truncates the lines while keeping the regions, leaving
        // a corrupt band whose clip shows nothing. Off-band targets render
        // out-of-band instead (`graftOffBandRow`).
        let inline = window.reply == nil
            ? Set(candidates.band).union(offBand).sorted()
            : candidates.band
        let grafted = window.reply == nil ? [] : offBand

        // Build + verify each candidate. A disagreeing height falsifies the
        // hypothesis for good; the caller re-walks exactly, this same frame.
        guard
            let rows = verifiedUniformRows(
                inline, children: children, extent: extent,
                state: state, proposal: proposal, context: childContext),
            let graftRows = verifiedUniformRows(
                grafted, children: children, extent: extent,
                state: state, proposal: proposal, context: childContext)
        else {
            refuteHypothesis(state, window: window)
            return nil
        }
        recordWidths(
            band: rows, grafted: graftRows, children: children, state: state,
            proposal: proposal, context: childContext)
        recordDrawnRows(
            band: StackWindowState.ordinalSpan(of: candidates.band), all: (rows + graftRows).map(\.ordinal),
            of: children, state: state, context: context)

        // Assemble: exact blank blocks between the rendered rows. With a
        // reply channel (Stage 6), the buffer is just the rendered band —
        // the prefix/suffix become metadata instead of blank lines and the
        // ScrollView clips the band directly. Without one (tests, direct
        // injection), the classic full-height buffer is emitted.
        let rowContext = uniformRowPlacement(childContext, width: width, pitch: pitch, totalHeight: totalHeight)
        // Drawn ahead of the band, as each stands above it (`drawOffBandRow`).
        let drawnAbove = drawOffBandRows(
            graftRows, above: true, band: rows, width: width, extent: extent,
            unseen: ringOnly, rowContext: rowContext)

        var result = FrameBuffer()
        let sliceOrigin = window.reply != nil ? (rows.first.map { $0.ordinal * pitch } ?? 0) : 0
        var (cursor, memo) = appendUniformRows(
            rows, into: &result, from: sliceOrigin, children: children,
            geometry: (extent, pitch, width, window.viewportHeight, heldShift,
                       window.offset..<(window.offset + window.viewportHeight)),
            ringOnly: ringOnly, rowContext: rowContext, context: context)
        if let reply = window.reply {
            reply.sliceOriginY = sliceOrigin
            reply.sliceTotalHeight = totalHeight
            reply.sliceHoldsFirstRow = (rows.first?.ordinal ?? 0) == 0
            reply.sliceHoldsLastRow = (rows.last?.ordinal ?? count - 1) == count - 1
            reply.anchorID = sampledID(
                children, window: sampling, pitch: pitch, totalHeight: totalHeight, childContext: childContext)
        } else if cursor < totalHeight {
            result.appendVertically(FrameBuffer(emptyWithHeight: totalHeight - cursor), spacing: 0)
        }
        // And those below it after, where they stand.
        let drawn = drawnAbove + drawOffBandRows(
            graftRows, above: false, band: rows, width: width, extent: extent,
            unseen: ringOnly, rowContext: rowContext)
        for (ordinal, drawn) in drawn {
            graftOffBandRow(drawn, into: &result, bandLocalY: ordinal * pitch - sliceOrigin)
            if let key = children.key(at: ordinal) { memo[key] = ordinal }
        }
        // The rows around where a long walk for the ring stopped, kept
        // (`StackWalkWindow.swift`).
        keepUniformWalkWindows(
            state: state, focused: focusedOrdinal, children: children, drawn: (rows, graftRows),
            geometry: (extent, pitch, width, window.viewportHeight, totalHeight), proposal: proposal,
            context: childContext)
        state.rowOrdinalMemo = memo
        window.reportResolvedOffset(resolved, isHold: resolvedIsHold)
        state.rememberTopRow(
            atLine: window.offset, of: totalHeight, hold: window.topRowHold, ordinal: { $0 / pitch }, in: topRows, verified: verified)
        return result
    }

    /// Returns the uniform row height hypothesis from cache or measures row 0 to seed it.
    private func uniformSeedExtent(
        state: StackWindowState, children: ChildViewCollection, width: Int, context: RenderContext
    ) -> Int? {
        if let known = state.hypothesisExtent { return known }
        let seed = children[0].measure(proposal: ProposedViewSize(width: width, height: nil), context: context)
        guard seed.height > 0 else {
            state.broken = true
            return nil
        }
        state.hypothesisExtent = seed.height
        return seed.height
    }

    /// Places a uniform row inside a ramp spanning the whole CONTENT, so a row
    /// keeps its colour as it scrolls past rather than the band re-inking under
    /// a ramp pinned to the viewport.
    ///
    /// Constant pitch makes every row's absolute y a multiplication, which is
    /// exactly what the ramp needs and what this path already has. The width is
    /// the row's MEASURED one, from the hypothesis verification — the rendered
    /// one does not exist until after the render this colours.
    ///
    /// - Returns: `(ordinal, rowWidth) -> RenderContext`, the identity when no
    ///   `.gradientExtent(.subtree)` spans this stack.
    func uniformRowPlacement(
        _ context: RenderContext, width: Int, pitch: Int, totalHeight: Int
    ) -> (Int, Int) -> RenderContext {
        let frame = context.gradientContentFrame(width: width, height: totalHeight)
        return { ordinal, rowWidth in
            context.placingChild(
                gradient: frame,
                x: Self.gradientX(childWidth: rowWidth, extent: width, alignment: alignment),
                y: ordinal * pitch)
        }
    }

    /// Renders one uniform row into a slot of exactly `extent` lines
    /// (padded or clamped), aligned to the stack's width.
    func uniformRowSlot(
        _ child: ChildView, extent: Int, width: Int, viewportHeight: Int, context: RenderContext
    ) -> FrameBuffer {
        // Render at the slot's extent, not the viewport: a uniform row taller
        // than the viewport otherwise loses its tail to the render clamp
        // while the slot pads the loss with blanks (see the twin comment in
        // `_VStackCore.renderViewportWindow`).
        let rendered = child.render(width: width, height: extent, context: context)
            .horizontallyAligned(toWidth: width, alignment: alignment)
        return Self.slot(of: rendered, extent: extent, width: width)
    }

    /// `rendered`, a row aligned to the stack's `width`, in a slot of exactly
    /// `extent` lines: padded with blank lines below, or cut, so the rows
    /// after it stay at their true `y` whatever it rendered.
    static func slot(of rendered: FrameBuffer, extent: Int, width: Int) -> FrameBuffer {
        var slot = FrameBuffer()
        slot.appendVertically(rendered, spacing: 0)
        if slot.height < extent {
            slot.appendVertically(FrameBuffer(emptyWithHeight: extent - slot.height), spacing: 0)
        } else if slot.height > extent {
            slot = slot.clamped(toWidth: max(width, slot.width), height: extent)
        }
        return slot
    }

    /// Refutes the uniform hypothesis for good; the caller re-walks exactly,
    /// this same frame. The stack's measure may already have answered from
    /// it — the ScrollView sizes its canvas by that answer before it renders —
    /// so the ScrollView is told to measure again
    /// (``ScrollContentReply/measureWentStale``).
    private func refuteHypothesis(_ state: StackWindowState, window: ScrollContentWindow) {
        state.broken = true
        window.reply?.measureWentStale = true
    }

    /// Builds each ordinal's child, verifying the uniform hypothesis as it
    /// goes: a row measuring anything but `extent` — or a spacer — returns
    /// `nil` (falsified). Verified rows also SEED and GROW the width
    /// hypothesis (and its flexibility flags), render-path mutations both:
    /// the stack's O(1) measure answer tracks the widest row the render has
    /// ever seen, so scrolling a wider row into the band widens the report
    /// on the same frame — and no row beyond the ones the render already
    /// touches is ever measured for it (the O(window) build bound holds).
    /// Fidelity note: the answer is the max over VISITED rows, where the old
    /// per-measure sampling took the first 64 — both are heuristics for
    /// content the window has not reached. They are not discarded: a
    /// `ScrollView` asked for its ideal width answers with its content's, and
    /// a `TabView` sizes its panel to that. Each width is filed under its
    /// ordinal so a measure asking about a short prefix is not answered with a
    /// row far below the fold, and a row that filled its offer as a filler
    /// (``RowWidthRecords``), not as the width this render offered.
    private func verifiedUniformRows(
        _ ordinals: [Int], children: ChildViewCollection, extent: Int,
        state: StackWindowState, proposal: ProposedViewSize, context: RenderContext
    ) -> [UniformBandRow]? {
        var result: [UniformBandRow] = []
        result.reserveCapacity(ordinals.count)
        for ordinal in ordinals {
            let child = children[ordinal]
            let measured = child.measure(proposal: proposal, context: context)
            guard measured.height == extent, !child.isSpacer else { return nil }
            state.rowWidths.note(ordinal: ordinal, size: measured)
            if measured.isHeightFlexible { state.hypothesisHeightFlexible = true }
            // The measured width is kept for the ramp: it is what the row will
            // be aligned by, and the rendered one does not exist yet.
            result.append((ordinal, child, measured.width, measured.isWidthFlexible))
        }
        return result
    }

    /// Lays the band's rows into `result` at their exact arithmetic positions,
    /// with a blank block for each gap, and returns where the walk left the
    /// cursor plus the key→ordinal memo it built on the way. The geometry's
    /// `windowShift` is the lines the top-row hold moved the window by on this
    /// frame.
    private func appendUniformRows(
        _ rows: [UniformBandRow], into result: inout FrameBuffer,
        from sliceOrigin: Int, children: ChildViewCollection,
        geometry: (
            extent: Int, pitch: Int, width: Int, viewportHeight: Int, windowShift: Int,
            viewport: Range<Int>
        ),
        ringOnly: Set<Int>, rowContext: (Int, Int) -> RenderContext, context: RenderContext
    ) -> (cursor: Int, memo: [String: Int]) {
        var cursor = sliceOrigin
        var memo: [String: Int] = [:]
        // A row the change put in fades in, one it moved glides, and one with
        // a removal of its own plays it where it was (`WindowedRowFade`), kept
        // in the content's coordinates, which the band's origin does not move
        // — the rows the hold kept on screen as they were moving with the window.
        var fade = WindowedRowFade(context: context, windowShift: geometry.windowShift)
        var zOrder = WindowedZOrder()
        defer {
            // Drawn again in ascending z-index where a drawn row has one of its
            // own (`WindowedZOrder`).
            result = fade.finish(
                drawingOver: zOrder.finish(result, context: context), shiftedUpBy: sliceOrigin,
                isRow: WindowedRow.isAmong(children, under: context.identity))
        }
        for (ordinal, child, rowWidth, _) in rows {
            let rowY = ordinal * geometry.pitch
            if rowY > cursor {
                result.appendVertically(FrameBuffer(emptyWithHeight: rowY - cursor), spacing: 0)
            }
            let inViewport = rowY + geometry.extent > geometry.viewport.lowerBound && rowY < geometry.viewport.upperBound
            let placedContext = rowContext(ordinal, rowWidth)
            var slot = placedContext.withViewportDemand(
                inViewport: inViewport, unseen: ringOnly.contains(ordinal)
            ) {
                uniformRowSlot(
                    child, extent: geometry.extent, width: geometry.width,
                    viewportHeight: geometry.viewportHeight, context: $0)
            }
            slot = fade.drawn(
                slot, WindowedRow(child, under: context.identity, ordinal: ordinal),
                x: Self.gradientX(childWidth: rowWidth, extent: geometry.width, alignment: alignment), y: rowY,
                laidAtX: 0)
            // Up over the row before it, where a negative gap overlaps them.
            zOrder.append(slot, of: child, to: &result, spacing: min(0, rowY - cursor))
            cursor = rowY + geometry.extent
            if let key = children.key(at: ordinal) { memo[key] = ordinal }
        }
        return (cursor, memo)
    }

    /// The two render-path width mutations, together: what this frame's band
    /// is drawing (the floor the report may never fall below) and, once per
    /// stack, the sample a measure of it would have walked.
    private func recordWidths(
        band: [UniformBandRow],
        grafted: [UniformBandRow],
        children: ChildViewCollection, state: StackWindowState,
        proposal: ProposedViewSize, context: RenderContext
    ) {
        // Not `(band + grafted).reduce`: that concatenation would allocate a
        // fresh array of the band on every frame of every windowed stack.
        var bandWidth = 0
        var fillReach = 0
        state.bandFillers.removeAll(keepingCapacity: true)
        func draw(_ row: UniformBandRow) {
            if row.fills {
                fillReach = max(fillReach, row.width)
                state.bandFillers.append(row.ordinal)
            } else {
                bandWidth = max(bandWidth, row.width)
            }
        }
        for row in band { draw(row) }
        for row in grafted { draw(row) }
        state.bandWidth = bandWidth
        state.bandFillReach = fillReach
        seedWidthRecords(children, state: state, proposal: proposal, context: context)
    }

    /// Fills the width records from the same prefix a measure of this stack
    /// walks — every row for a small stack, the anchored estimate's sample for
    /// a large one — so the seek's later answers match the walk's.
    ///
    /// Without it the records hold the band alone, and the seek answered the
    /// whole-content question with the widest row on screen while the walk
    /// that had run moments earlier in the same pass had seen the whole
    /// prefix: a static tree measured 24 wide on its first frame and 2 on its
    /// second. Runs at most once per stack (`markSeeded` records that it has,
    /// even when no row set a record), and those same rows were measured by
    /// that walk in this pass, so the memo serves most of them; the steady
    /// state still measures nothing beyond the band.
    private func seedWidthRecords(
        _ children: ChildViewCollection, state: StackWindowState, proposal: ProposedViewSize,
        context: RenderContext
    ) {
        guard !state.rowWidths.isSeeded else { return }
        var measureContext = context
        measureContext.isMeasuring = true
        for ordinal in 0..<seededRowCount(children.count, context: context) {
            let child = children[ordinal]
            let size = child.measure(proposal: proposal, context: measureContext)
            // Measured but not drawn — keep the memo entry past the pass GC.
            measureContext.renderCache?.markActive(child.identity(under: measureContext))
            state.rowWidths.note(ordinal: ordinal, size: size)
        }
        state.rowWidths.markSeeded()
    }

    /// How many leading rows ``seedWidthRecords(_:state:proposal:context:)``
    /// measures. The exact walk measures every row it can reach; the anchored
    /// estimate samples sixteen. Mirror whichever would have answered, so the
    /// seek reproduces it rather than a third heuristic.
    func seededRowCount(_ count: Int, context: RenderContext) -> Int {
        max(0, estimatesRows(count: count, context: context) ? min(count, Self.anchoredWidthSampleCount) : count)
    }

    /// The id of the row under the sample line, when one was asked for.
    ///
    /// Constant pitch makes this a division rather than a walk: no row is
    /// built, and no key is compared.
    ///
    /// The row is the first whose bottom lies past the line, as on the other
    /// two paths: a line in the gap between two rows belongs to the row below
    /// it. The pitch carries the gap below each row, so the line is moved down
    /// one gap before dividing; divided as it was, a gap line was the row
    /// above it, where the exact walk names the row below.
    private func sampledID(
        _ children: ChildViewCollection, window: ScrollContentWindow, pitch: Int,
        totalHeight: Int, childContext context: RenderContext
    ) -> AnyHashable? {
        guard let unit = window.reportsIDAt, pitch > 0, !children.isEmpty else { return nil }
        let sampled = window.sampleY(
            at: unit, contentBelow: window.hasContentBelow(stackBottom: totalHeight))
        let ordinal = min(max(0, (sampled + spacing) / pitch), children.count - 1)
        return children.reportedID(at: ordinal, content: content, sectionsWhole: context.keepsSectionsWhole)
    }

    /// Resolves a pending scrollTo against uniform geometry — EXACT, the
    /// target's y is arithmetic. Returns the window re-aimed at the
    /// request's offset (so the band renders there and the same frame shows
    /// the target) plus the offset to report, or the window unchanged when
    /// there is no request or the key is absent. The reply is written only
    /// when the caller completes: a falsified hypothesis falls through, and
    /// the next path re-resolves for itself.
    ///
    /// `nil` when the target refutes the hypothesis. The seek prices it at
    /// the extent, and the band verifies only the rows it draws — which, for
    /// a custom anchor whose y is outside 0...1, need not include the target.
    /// Unverified, a target of sixty lines among rows of one was taken for
    /// one: `y: 1.5` put the offset eleven lines above it, where the row's
    /// real height names the eighteenth row past its end, and no row drawn
    /// there could refute the hypothesis. One row more, on a seek's frame.
    private func resolvingUniformSeek(
        in window: ScrollContentWindow, children: ChildViewCollection,
        state: StackWindowState, pitch: Int, extent: Int, totalHeight: Int,
        proposal: ProposedViewSize, context: RenderContext
    ) -> (window: ScrollContentWindow, resolved: Int?)? {
        var window = window
        guard let seek = window.seek else { return (window, nil) }
        window.seek = nil
        guard let ordinal = seekOrdinal(seek, children: children, state: state, context: context)
        else {
            // The key below a row (`StackNestedSeek.swift`): aimed at its place
            // in the row, which the band then draws, and so verifies.
            guard seek.focusID == nil,
                let target = NestedSeek.target(
                    holding: seek.key, count: children.count, child: { children[$0] },
                    width: proposal.width ?? context.availableWidth, rowHeight: { _ in extent }, context: context)
            else { return (window, nil) }
            let targetY = target.ordinal * pitch + target.y
            var request = seek
            if request.anchor == nil {
                let current = targetY - window.offset
                let line = NestedSeek.line(
                    for: seek, height: target.height, current: current, viewportHeight: window.viewportHeight)
                guard line != current else { return (window, window.offset) }
                request.anchor = current < line ? .top : .bottom
            }
            window.offset = window.offset(
                realising: request, targetY: targetY, rowHeight: target.height, stackHeight: totalHeight)
            return (window, window.offset)
        }
        guard
            verifiedUniformRows(
                [ordinal], children: children, extent: extent,
                state: state, proposal: proposal, context: context) != nil
        else {
            refuteHypothesis(state, window: window)
            return nil
        }
        let newOffset = window.offset(
            realising: seek, targetY: ordinal * pitch, rowHeight: extent,
            stackHeight: totalHeight)
        window.offset = newOffset
        return (window, newOffset)
    }

    // "Locating things without drawing them" §5d.
    /// The ordinals this frame renders: the contiguous window band (rows
    /// meeting the window plus one margin row past each edge), and the
    /// off-band focused row / pending focus target with their neighbours
    /// (they must render to keep registering, wherever they are).
    private func candidateOrdinals(
        children: ChildViewCollection, window: ScrollContentWindow, pitch: Int,
        state: StackWindowState, context: RenderContext
    ) -> (band: [Int], offBand: [Int]) {
        let count = children.count
        var band: [Int] = []
        // A negative gap leaves a row reaching that much further down, over
        // the rows after it.
        let firstVisible = max(0, (window.offset + min(0, spacing)) / pitch)
        let lastVisible = min(
            count - 1, max(firstVisible, (window.offset + window.viewportHeight - 1) / pitch))
        if firstVisible < count {
            band = Array(max(0, firstVisible - 1)...min(count - 1, lastVisible + 1))
        }
        var targets: Set<Int> = []
        if let focusManager = context.environment.focusManager {
            for target in [focusManager.currentFocusedID, focusManager.pendingFocusID] {
                guard let ordinal = targetOrdinal(
                    for: target, children: children, state: state, context: context)
                else { continue }
                for neighbour in max(0, ordinal - 1)...min(count - 1, ordinal + 1) {
                    targets.insert(neighbour)
                }
            }
        }
        return (band, targets.subtracting(band).sorted())
    }
}

// MARK: - The seek measure

@MainActor extension _VStackCore {
    /// `windowSizeThatFits` by arithmetic, or `nil` when the hypothesis is
    /// unavailable (never seeded — seeding is a render-path mutation) or
    /// broken. Mirrors append-while-fits exactly for uniform rows: the fit
    /// count is a division, the height is exact. Width and flexibility come
    /// from a bounded sample of the fitting rows (the full walk measured
    /// them all; uniform-height content overwhelmingly has uniform width
    /// and inert flags, and the render path's verification remains the
    /// falsification net for the height itself).
    func uniformSeekSizeThatFits(
        _ children: ChildViewCollection, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize? {
        let state = uniformWindowState(context: context)
        guard let extent = state.hypothesisExtent, !state.broken, extent > 0
        else { return nil }

        let count = children.count
        guard count > 0 else { return ViewSize.fixed(0, 0) }
        // Declined for the same reason the render declines it — the two must
        // agree on the width, and a guide can widen the stack past its widest
        // row.
        guard !children[0].mayHaveExplicitGuide(.horizontal(alignment)) else { return nil }
        let pitch = extent + spacing
        // Declined as the render declines it (`renderUniformSeekWindow`'s own guard):
        // a spacing of minus the row height or less pulls every row onto the
        // first, which no pitch describes. The guard there cannot cover this:
        // the frame that changes the spacing measures before it renders, with
        // the hypothesis the last frame seeded, and divided by zero.
        guard pitch > 0 else { return nil }
        let widthLimit = proposal.width ?? context.availableWidth
        let heightLimit = proposal.height ?? context.availableHeight

        guard heightLimit > 0 else { return ViewSize.fixed(0, 0) }
        // Append-while-fits: k rows fit whole when k*pitch - spacing <= limit.
        // When more rows follow (`fitCount < count`), saturate to `heightLimit`
        // as `windowSizeThatFits` and `anchoredSizeThatFits` do so overflow
        // probes and `NaturalExtent.measure` do not mistake a row boundary below
        // `heightLimit` (or zero whole rows when `extent > heightLimit`) for the
        // end of the stack.
        let fitCount = max(0, min(count, heightLimit.saturatingAdding(spacing) / pitch))
        let height = fitCount < count ? heightLimit : (fitCount > 0 ? fitCount * pitch - spacing : 0)

        // O(1) once the render has seeded the width records: the answer is
        // pure arithmetic plus the widest row already known within this
        // budget's reach — no row measures at all, the steady state. (The
        // sample below is the fallback for a live hypothesis whose records are
        // not seeded — a state no render currently leaves, since the render
        // that seeds the one seeds the other — and it must not persist
        // anything: a sample's answer depends on which rows were in it, so a
        // measure that kept one would make the stack's width depend on which
        // speculative passes ran. ``RenderContext/isMeasuring`` has the rule
        // and the line it draws.)
        //
        // Floored by the band the last render drew: a prefix answer is the
        // right one for a parent asking "how wide are you in N lines", but a
        // scrolled stack is drawing rows the prefix does not contain, and it
        // must never report itself narrower than what it is putting on screen.
        // The exact answer, for the one ask that needs it — see
        // `StackContentWidth.swift`, and `anchoredSizeThatFits` for the twin of
        // this block. Both paths need it: which of them answers depends on
        // whether a render has seeded the uniformity hypothesis yet, so wiring
        // only one left a two-axis `ScrollView` correct on its first frame and
        // wrong from its second (measured — the bar appeared and then went).
        let ask = context.contentWidthAsk(
            proposal: proposal, widthLimit: widthLimit, heightLimit: heightLimit)
        let exact =
            ask == .prefix
            ? nil
            : contentWidthOverAllRows(
                children, widthLimit: widthLimit, ask: ask, state: state, context: context)

        if state.rowWidths.isSeeded {
            let walked = Self.walkedRowCount(
                budget: heightLimit, pitch: pitch, spacing: spacing, count: count)
            // The exact answer is already a maximum over every row, so neither
            // floor applies to it. The records only ever grow, and hold the
            // widest any row was when some path last saw it, so a row that
            // NARROWED — a line backspaced, a toggle turned off — would keep
            // its old width in the extent for as long as the stack lived. And
            // the band is the one the LAST render drew: it floored the answer
            // once, so the rows on screen could never be wider than the extent,
            // at the price of a row that shrank reaching the extent a frame
            // late. The challenge measures those rows now, on the frame of the
            // write that moved them (``StackWindowState/drawnOrdinals``), so
            // the floor was only the lag.
            // The exact answer's flexibility is already over every row, so it
            // stands alone: the fillers the records keep are the records' —
            // they only ever grow — and would go on saying "flexible" after the
            // last filler had left the data.
            let width: Int
            let flexible: Bool
            if let exact {
                width = exact.width
                flexible = ContentWidthAsk.wholeContentFlexibility(
                    exact.isWidthFlexible, width: width, limit: widthLimit)
            } else {
                let seen = state.rowWidths.width(forFirst: walked)
                // Rows that filled the width THEY were offered, which is not
                // this ask's — see ``RowWidthRecords``.
                let fillers = widthCountingFillers(
                    min(max(seen, state.bandWidth), widthLimit), children: children,
                    walked: walked, state: state, proposal: proposal, widthLimit: widthLimit,
                    context: context)
                width = fillers.width
                flexible = fillers.isFlexible
            }
            return ViewSize(
                width: width,
                height: height,
                isWidthFlexible: flexible,
                isHeightFlexible: state.hypothesisHeightFlexible)
        }

        var measureContext = context
        measureContext.isMeasuring = true
        measureContext.leaveScrollOrigin()
        let sampleProposal = ProposedViewSize(width: widthLimit, height: nil)
        var maxWidth = 0
        var widthFlexible = false
        var heightFlexible = false
        for ordinal in 0..<min(count, min(max(1, fitCount), 64)) {
            let child = children[ordinal]
            let size = child.measure(proposal: sampleProposal, context: measureContext)
            // Sample rows are measured but never rendered — keep their memo
            // entries alive across the pass GC (see AnchoredWindowFrame.pitch).
            measureContext.renderCache?.markActive(child.identity(under: measureContext))
            guard size.height == extent else { return nil }  // falsified: exact walk
            // With the exact answer in hand, a row counts as the walk counts
            // it: a filler its flexibility, not the width it was offered.
            maxWidth = max(
                maxWidth,
                exact == nil
                    ? min(size.width, widthLimit)
                    : ContentWidthAsk.wholeContentWidth(of: size, limit: widthLimit))
            if size.isWidthFlexible { widthFlexible = true }
            if size.isHeightFlexible { heightFlexible = true }
        }
        let width = max(maxWidth, exact?.width ?? 0)
        let flexible = widthFlexible || (exact?.isWidthFlexible ?? false)
        return ViewSize(
            width: width, height: height,
            isWidthFlexible: exact == nil
                ? flexible : ContentWidthAsk.wholeContentFlexibility(flexible, width: width, limit: widthLimit),
            isHeightFlexible: heightFlexible)
    }
}
