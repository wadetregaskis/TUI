//  🖥️ TUI — A Terminal UI framework for Swift
//  StackAnchoredMeasure.swift
//
//  The anchored window's measure: what a large, variable-height lazy stack
//  answers when asked its size, without walking every row. Its render — the
//  anchor walk and the outward fill — is `StackAnchoredWindow.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIView

/// Cached 16-row anchored measure sample for a large variable-height lazy stack.
struct AnchoredSampleRecord {
    var rows: AnyEquatableBox
    var rowsCount: Int
    let sampleCount: Int
    let proposalWidth: Int
    let availableWidth: Int
    let hasExplicitWidth: Bool
    let hasExplicitHeight: Bool
    let sizes: [ViewSize]
    /// Where the sampled rows are drawn: what a write inside one of them is
    /// told by (`RenderCache.sizesWereCleared(in:since:)`).
    let identities: [ViewIdentity]
    let pureRowBuilder: PureRowBuilder?
    let sampleTotal: Int
    let widestOrdinal: Int
    let widthGeneration: Int
    let measureGeneration: UInt8
    let clearGeneration: Int
    let sampledGeneration: Int
    var verifiedGeneration: Int
    var lapsesAt: Date?
    let lease: ObservationLease?
    var challengeLease: ObservationLease?

    @MainActor
    func use(in context: RenderContext) {
        guard let leases = context.renderCache?.leases else { return }
        leases.use(lease)
        leases.use(challengeLease)
    }

    @MainActor
    static func verified(
        for children: ChildViewCollection, state: StackWindowState,
        width: Int, context: RenderContext
    ) -> Self? {
        guard let signature = children.dataSignature else { return nil }
        let sampleSize = min(children.count, 16)
        let currentSizeGen = context.renderCache?.sizeClearGeneration ?? 0
        guard
            let record = state.anchoredSamples.first(where: {
                $0.sampledGeneration == currentSizeGen
                    && $0.isCurrent(in: context, proposalWidth: width, sampleCount: sampleSize)
            }),
            children.count >= record.sampleCount,
            signature.prefixMatches(record.rows, count: record.sampleCount)
        else { return nil }
        record.use(in: context)
        context.environment.volatileReadTracker?.recordServedHold(lapsingAt: record.lapsesAt)
        return record
    }

    /// Returns the sampled natural size for `ordinal` if valid for `context`'s
    /// vertical budget, verifying against a fresh measure when
    /// `RenderCache.verifiesMeasureMemo` is enabled.
    @MainActor
    func naturalSize(
        at ordinal: Int, children: ChildViewCollection, proposal: ProposedViewSize,
        context: RenderContext, onFresh: (ChildView) -> Void
    ) -> ViewSize? {
        guard ordinal < sizes.count, sizes[ordinal].isNaturalSize, sizes[ordinal].height <= context.availableHeight
        else { return nil }
        guard RenderCache.verifiesMeasureMemo else { return sizes[ordinal] }
        let child = children[ordinal]
        let fresh = child.measure(proposal: proposal, context: context)
        context.renderCache?.markActive(child.identity(under: context))
        onFresh(child)
        if fresh != sizes[ordinal] {
            context.renderCache?.noteMeasureMemoMismatch(
                viewType: "AnchoredSampleRow[\(ordinal)]", served: sizes[ordinal], fresh: fresh,
                proposal: proposal, availableWidth: context.availableWidth,
                availableHeight: context.availableHeight, identity: context.identity.path)
        }
        return fresh
    }

    /// Measures `ordinal` using the sampled natural size when available,
    /// otherwise building and measuring `children[ordinal]`.
    @MainActor
    static func measureRow(
        _ sample: Self?, at ordinal: Int, children: ChildViewCollection,
        proposal: ProposedViewSize, context: RenderContext, onBuilt: (ChildView) -> Void
    ) -> ViewSize {
        if let served = sample?.naturalSize(
            at: ordinal, children: children, proposal: proposal, context: context, onFresh: onBuilt)
        {
            return served
        }
        let child = children[ordinal]
        let measured = child.measure(proposal: proposal, context: context)
        context.renderCache?.markActive(child.identity(under: context))
        onBuilt(child)
        return measured
    }

    func isCurrent(in context: RenderContext, proposalWidth: Int, sampleCount: Int) -> Bool {
        self.proposalWidth == proposalWidth
            && availableWidth == context.availableWidth
            && hasExplicitWidth == context.hasExplicitWidth
            && hasExplicitHeight == context.hasExplicitHeight
            && self.sampleCount == sampleCount
            && widthGeneration == TerminalWidthTraits.generation
            && measureGeneration == context.measureGeneration
            && clearGeneration == (context.renderCache?.clearGeneration ?? 0)
            && RenderCache.holds(lapsingAt: lapsesAt, in: context.renderCache)
    }
}

@MainActor extension _VStackCore {
    // B-SCROLLFIT-13: drawn whole below a container that does not pull.
    // "Locating things without drawing them" §3 declares the scrollbar and the clip
    // bound estimated. The walk priced at the sample was design D's.
    /// `windowSizeThatFits` for anchored (large, variable) content: the
    /// total is the running estimate, exact at the endpoints; width and
    /// flexibility come from a bounded sample. Estimation here is honest —
    /// the absolute total feeds only the scrollbar and the clip bound, both
    /// of which are estimates.
    ///
    /// Honest wherever a request reaches the stack: at the scroll content's
    /// origin, or nested in it under containers that pull it — below a header,
    /// in a row of an outer lazy stack (`StackPulledColumn.swift`), beside views
    /// in an `HStack`, in a box, a `Grid` cell or an app's `Layout` — where it is
    /// drawn as a band from its own anchor, never into the height answered here.
    ///
    /// Not where none does: below a container that does not pull,
    /// or in a `Layout` or `Grid` filed as drawn whole, whose
    /// places the pull cannot serve. There it is drawn whole, by `renderWindow`'s
    /// append-while-fits walk, into the height its parent gives it, which is
    /// the height measured here — so it is measured over the rows its budget
    /// reaches instead (`reachedRows`): exactly the rows the walk draws. Priced
    /// at the sample, 300 rows of which all but sixteen were two lines ended
    /// the scroll view at row 157 (the path every nested stack took before the
    /// pull: forty groups of 300 rows built 27,932 rows on a frame after a
    /// write).
    func anchoredSizeThatFits(
        _ children: ChildViewCollection, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize? {
        let state = uniformWindowState(context: context)
        let count = children.count
        guard count > 0 else { return ViewSize.fixed(0, 0) }

        var measureContext = context
        measureContext.isMeasuring = true
        measureContext.leaveScrollOrigin()
        let widthLimit = proposal.width ?? context.availableWidth
        let heightLimit = proposal.height ?? context.availableHeight
        let sampleProposal = ProposedViewSize(width: widthLimit, height: nil)
        let sampleSize = min(count, Self.anchoredWidthSampleCount)

        // A whole-content ask is not the prefix question the sample below
        // answers: it is a two-axis `ScrollView` asking how far right its
        // content can be scrolled, and a sample cannot answer it — see
        // `StackContentWidth.swift`. Which ask this is comes from
        // `contentWidthAsk`, by marks rather than by the size of the offer.
        //
        // Asked BEFORE the sample, as the uniform twin asks it: its challenge
        // can find the widest row moved and drop that row's memoized sizes, and
        // a sample taken first had already been served the old one — so the
        // ask that corrected the record answered with the width it corrected.
        //
        // Not asked of a NESTED stack outside the ideal-width probe. It is drawn
        // whole, every row its budget reaches (`reachedRows`), so the rows it
        // measures below are the rows it draws, and their width is the width
        // the question wants — which is how the eager column and a nested stack
        // of 256 rows or fewer (`windowSizeThatFits`) answer it too, whatever
        // the canvas. Asked here, the kept record made every such answer a
        // whole-content one, which reads the budget to classify itself and so
        // may not claim a natural size: in a view that scrolls both ways every
        // ask walked the stack again. The probe itself still asks, because its
        // budget can stop the walk short of rows the record has counted.
        let isNested = isNestedInScrollContent(context: context) && !isPulledWhereItStands(context: context)
        let ask =
            isNested && !context.asksIdealWidth
            ? .prefix
            : context.contentWidthAsk(
                proposal: proposal, widthLimit: widthLimit, heightLimit: heightLimit)
        let exact =
            ask == .prefix
            ? nil
            : contentWidthOverAllRows(
                children, widthLimit: widthLimit, ask: ask, state: state, context: context)

        // The rows whose widths count, and the height: estimated for a stack
        // whose window will band it, exact for one that will be drawn whole.
        let counted: ArraySlice<ViewSize>
        let height: Int
        var isNatural = false
        if isNested {
            // Declined for the same reason the render declines it — see
            // `renderAnchoredWindow`.
            guard !children[0].mayHaveExplicitGuide(.horizontal(alignment)) else { return nil }
            let sampleChildren = (0..<sampleSize).map { children[$0] }
            guard !sampleChildren.contains(where: \.isSpacer) else { return nil }
            guard
                let reached = reachedRows(
                    children, built: sampleChildren, proposal: sampleProposal,
                    heightLimit: heightLimit, context: measureContext)
            else { return nil }
            (counted, height) = (reached.counted, reached.height)
            // A whole-content width ask reads the budget to classify itself
            // (`contentWidthAsk`), so only the prefix answer may claim it —
            // for a nested stack, every answer but the probe's (above).
            isNatural = reached.isNatural && exact == nil
        } else {
            let answersWhole =
                proposal.height == nil && pullsItsRows(context: context)
                && NaturalExtent.isBudget(heightLimit)
            if let cached = cachedAnchoredSample(
                children, state: state, sampleSize: sampleSize, widthLimit: widthLimit,
                heightLimit: heightLimit, proposal: sampleProposal, answersWhole: answersWhole,
                context: measureContext)
            {
                (counted, height) = cached
            } else {
                // Declined for the same reason the render declines it — see
                // `renderAnchoredWindow`.
                guard !children[0].mayHaveExplicitGuide(.horizontal(alignment)) else { return nil }
                // Built once, for the check below and the sample: a subscript BUILDS
                // its child, and building the sixteen twice cost a million-row
                // `scrollfollow` 4-5% of its frame (measured). Declined before anything
                // is measured, because the eager path that answers instead measures
                // every row, and an exact walk here first would be paid for twice.
                let sampleChildren = (0..<sampleSize).map { children[$0] }
                guard !sampleChildren.contains(where: \.isSpacer) else { return nil }
                (counted, height) = sampledRows(
                    sampleChildren, of: children, state: state, proposal: sampleProposal,
                    widthLimit: widthLimit, heightLimit: heightLimit,
                    answersWhole: answersWhole, context: measureContext)
            }
        }

        var maxWidth = 0
        var widthFlexible = false
        var heightFlexible = false
        for size in counted {
            // With the exact answer in hand a row counts as the walk counts it
            // — a filler its flexibility, not the budget it was measured under
            // (`ContentWidthAsk.wholeContentWidth(of:limit:)`) — so that this arm and the walk
            // give one answer to one question: the uniform path answers with
            // the walk from the second frame for rows of one height, and this
            // answers every frame for rows of several.
            maxWidth = max(
                maxWidth,
                exact == nil
                    ? min(size.width, widthLimit)
                    : ContentWidthAsk.wholeContentWidth(of: size, limit: widthLimit))
            if size.isWidthFlexible { widthFlexible = true }
            if size.isHeightFlexible { heightFlexible = true }
        }

        if let exact {
            maxWidth = max(maxWidth, exact.width)
            widthFlexible = ContentWidthAsk.wholeContentFlexibility(
                widthFlexible || exact.isWidthFlexible, width: maxWidth, limit: widthLimit)
        } else if !isNested {
            // The rows past the sample that a render has drawn, as the uniform
            // measure counts them: one that filled its offer within this
            // budget's reach makes the stack as wide as the ask, though the
            // sample holds only short rows. Without it a list whose rows
            // stopped being of one height — a filling row that wraps when
            // squeezed — answered with its first sixteen rows for good.
            let walked = Self.walkedRowCount(
                budget: heightLimit, pitch: state.estimatedPitch(spacing: spacing), spacing: spacing, count: count)
            let fillers = widthCountingFillers(
                min(maxWidth, widthLimit), children: children, walked: walked, state: state, proposal: proposal,
                widthLimit: widthLimit, context: context)
            maxWidth = fillers.width
            widthFlexible = widthFlexible || fillers.isFlexible
        }

        return ViewSize(
            width: maxWidth, height: height,
            isWidthFlexible: widthFlexible, isHeightFlexible: heightFlexible
        ).declaringNaturalSize(isNatural)
    }

    /// Runs `body` with a volatile-read tracker in force: the context's own, or a
    /// new one for the length of the call where the context has none.
    private func withSampleTracker<R>(
        _ context: RenderContext, _ body: (RenderContext, VolatileReadTracker) -> R
    ) -> R {
        if let tracker = context.environment.volatileReadTracker {
            return body(context, tracker)
        }
        let tracker = VolatileReadTracker()
        return context.withVolatileReadTracker(tracker) { body($0, tracker) }
    }

    /// The sample kept from an earlier measure of these rows at this width,
    /// priced again for this budget, or `nil` where none is kept or it can no
    /// longer be trusted: the rows it sampled have changed, or the one row
    /// measured again to check it came out a different size.
    private func cachedAnchoredSample(
        _ children: ChildViewCollection, state: StackWindowState, sampleSize: Int,
        widthLimit: Int, heightLimit: Int, proposal: ProposedViewSize,
        answersWhole: Bool, context: RenderContext
    ) -> (counted: ArraySlice<ViewSize>, height: Int)? {
        guard let signature = children.dataSignature,
            let slotIndex = state.anchoredSamples.firstIndex(where: {
                $0.isCurrent(in: context, proposalWidth: widthLimit, sampleCount: sampleSize)
            })
        else { return nil }
        var record = state.anchoredSamples[slotIndex]

        let count = children.count
        guard count >= record.sampleCount,
            signature.prefixMatches(record.rows, count: record.sampleCount)
        else { return nil }

        let currentSizeGen = context.renderCache?.sizeClearGeneration ?? 0
        if record.verifiedGeneration != currentSizeGen {
            // An in-place `@State` write without collection growth can change
            // any sampled row's width when the row builder captures external
            // state; re-sample all 16 unless the builder is capture-free.
            let isPure = record.pureRowBuilder != nil && record.pureRowBuilder == children.pureRowBuilder
            guard isPure || count > record.rowsCount else { return nil }
            // A capture-free builder makes the same row of the same element,
            // and says nothing of what the row keeps itself: a write INSIDE a
            // sampled row (its own `@State`, a model its body reads) can have
            // moved that row, which the one row measured below need not be.
            guard context.renderCache?.sizesWereCleared(in: record.identities, since: record.verifiedGeneration) != true
            else { return nil }
            // Verify one row to confirm no captured or inherited state shifted
            // row widths, and keep that row's size entry active across walks.
            let verified: (SizeHold, ObservationLease?)? = withSampleTracker(context) { checkContext, tracker in
                let mark = tracker.beginScope()
                let leaseMark = context.renderCache?.leases.beginComputation()
                let probe = children[record.widestOrdinal]
                let probed = probe.measure(proposal: proposal, context: checkContext)
                context.renderCache?.markActive(probe.identity(under: checkContext))
                let challengeLease = context.renderCache?.leases.endComputation(leaseMark)
                let hold = tracker.sizeHold(since: mark)
                tracker.endScope(mark)
                guard let hold, !checkContext.environment.hasUncomparableEnvironmentValue,
                    probed == record.sizes[record.widestOrdinal]
                else { return nil }
                return (hold, challengeLease)
            }
            guard let (hold, challengeLease) = verified else {
                state.anchoredSamples.remove(at: slotIndex)
                return nil
            }
            record.rowsCount = count
            record.verifiedGeneration = currentSizeGen
            record.lapsesAt = SizeHold.earlier(record.lapsesAt, hold.lapsesAt)
            record.challengeLease = challengeLease
            state.anchoredSamples[slotIndex] = record
        } else if count != record.rowsCount {
            record.rowsCount = count
            state.anchoredSamples[slotIndex] = record
        }

        record.use(in: context)
        context.environment.volatileReadTracker?.recordServedHold(lapsingAt: record.lapsesAt)

        var estimate = state.estimatedPitch(spacing: spacing)
        if state.measuredPitchCount < 1, !record.sizes.isEmpty {
            estimate = max(1, record.sampleTotal / record.sizes.count)
        }
        let prefix = min(
            record.sizes.count,
            Self.walkedRowCount(budget: heightLimit, pitch: estimate, spacing: spacing, count: count))
        let total = Int.lines(ofRows: count, pitch: estimate).saturatingSubtracting(spacing)
        return (record.sizes.prefix(prefix), answersWhole ? max(0, total) : min(total, max(0, heightLimit)))
    }

    /// The estimate: the first sixteen rows measured, the pitch averaged over
    /// them (or the running average the windowed render keeps), and every row
    /// priced at it — capped at the budget, unless `answersWhole`. Returns
    /// the sampled rows whose widths count, and the height.
    ///
    /// `answersWhole` is a scroll view's natural-extent ladder asking how tall
    /// a stack that places its rows as a pulled column is with nothing to
    /// stop it (``NaturalExtent/isBudget(_:)``, ``pullsItsRows(context:)``):
    /// the estimate is an answer for the whole stack, not for the prefix a
    /// budget reaches, so it is answered whole, and the ladder steps past a
    /// rung it overflows in one informed step (`NaturalExtent.answer`). Capped, a
    /// clamp said nothing of what lay past it, so the ladder climbed by eight
    /// until a rung cleared the estimate, measuring the sample again on every
    /// rung: in a trace of a write over 320 sections, each a lazy stack, 986
    /// rows were built to 40 sections' 746, a rung more per eightfold height.
    /// Answered whole, both build 746: two rungs, whatever the height. Any
    /// other stack keeps the cap, as an eager stack does under a budget
    /// (`LazyStackSemanticsTests`): one that is all a scroll view's content
    /// takes the climb, a sample a rung.
    private func sampledRows(
        _ sample: [ChildView], of children: ChildViewCollection, state: StackWindowState,
        proposal: ProposedViewSize, widthLimit: Int, heightLimit: Int, answersWhole: Bool, context: RenderContext
    ) -> (counted: ArraySlice<ViewSize>, height: Int) {
        let count = children.count
        let signature = children.dataSignature

        var estimate = state.estimatedPitch(spacing: spacing)
        var sampleTotal = 0
        var widestWidth = -1
        var widestOrdinal = 0
        var sampled: [ViewSize] = []
        sampled.reserveCapacity(sample.count)
        var identities: [ViewIdentity] = []
        identities.reserveCapacity(sample.count)

        let capture: (SizeHold?, ObservationLease?, Bool) = withSampleTracker(context) { samplingContext, tracker in
            let mark = signature != nil ? tracker.beginScope() : nil
            let leaseMark = signature != nil ? context.renderCache?.leases.beginComputation() : nil
            for (index, child) in sample.enumerated() {
                let size = child.measure(proposal: proposal, context: samplingContext)
                // Sample rows are measured but never rendered — keep their memo
                // entries alive (see `AnchoredWindowFrame.pitch`).
                let identity = child.identity(under: samplingContext)
                context.renderCache?.markActive(identity)
                identities.append(identity)
                // Each row with the gap below it, the last too, as the running
                // pitch counts it (`AnchoredWindowFrame.pitch`): the total below
                // takes the last gap off once. Left out of the last row, a sample
                // of every row took it off twice, so a loop of one one-line row at
                // spacing 1 measured no lines, and a section drawing it drew only
                // its header until a render measured the row (H-71d).
                sampleTotal += max(1, size.height) + spacing
                if size.width > widestWidth {
                    widestWidth = size.width
                    widestOrdinal = index
                }
                sampled.append(size)
            }
            let lease = leaseMark.flatMap { context.renderCache?.leases.endComputation($0) }
            let hold = mark.flatMap { tracker.sizeHold(since: $0) }
            if let mark { tracker.endScope(mark) }
            return (hold, lease, samplingContext.environment.hasUncomparableEnvironmentValue)
        }
        let (hold, lease, hasUncomparable) = capture

        // Not asked with no space, as a column asks a child its least height:
        // there no row has lines, whatever it draws, and every one was
        // measured to find that out.
        if heightLimit > 0, (proposal.width ?? context.availableWidth) > 0, sampled.allSatisfy({ $0.height <= 0 }),
            !holdsRowWithLines(children, from: sample.count, state: state, proposal: proposal, context: context)
        {
            return (sampled[...], 0)
        }
        if let signature, let prefixRows = signature.prefixSnapshot(count: sample.count),
            let hold, !sampled.isEmpty,
            !sampled.allSatisfy({ $0.height <= 0 }),
            !hasUncomparable
        {
            let sizeGen = context.renderCache?.sizeClearGeneration ?? 0
            let record = AnchoredSampleRecord(
                rows: prefixRows, rowsCount: count,
                sampleCount: sample.count, proposalWidth: widthLimit,
                availableWidth: context.availableWidth,
                hasExplicitWidth: context.hasExplicitWidth,
                hasExplicitHeight: context.hasExplicitHeight,
                sizes: sampled, identities: identities,
                pureRowBuilder: children.pureRowBuilder, sampleTotal: sampleTotal, widestOrdinal: widestOrdinal,
                widthGeneration: TerminalWidthTraits.generation,
                measureGeneration: context.measureGeneration,
                clearGeneration: context.renderCache?.clearGeneration ?? 0,
                sampledGeneration: sizeGen,
                verifiedGeneration: sizeGen,
                lapsesAt: hold.lapsesAt, lease: lease, challengeLease: nil)
            if let existing = state.anchoredSamples.firstIndex(where: {
                $0.proposalWidth == widthLimit
                    && $0.availableWidth == context.availableWidth
                    && $0.hasExplicitWidth == context.hasExplicitWidth
                    && $0.hasExplicitHeight == context.hasExplicitHeight
                    && $0.measureGeneration == context.measureGeneration
            }) {
                state.anchoredSamples[existing] = record
            } else {
                if state.anchoredSamples.count >= 4 { state.anchoredSamples.removeFirst() }
                state.anchoredSamples.append(record)
            }
        }
        if state.measuredPitchCount < 1, !sample.isEmpty {
            estimate = max(1, sampleTotal / sample.count)
        }

        // The PITCH is a property of the content, so it averages the whole
        // sample. The WIDTH is not: this stack hugs the rows it draws, and at
        // this budget it draws the ones the exact walk would have reached —
        // so only those may widen it. Sampling sixteen rows for a width the
        // budget has room for eight of made the same stack answer 24 wide to
        // the natural-size ask on its first frame and 2 wide from its second
        // (once the render's own band-derived hypothesis took over), for a
        // tree nothing had changed.
        let prefix = min(sample.count, Self.walkedRowCount(
            budget: heightLimit, pitch: estimate, spacing: spacing, count: count))
        let total = Int.lines(ofRows: count, pitch: estimate).saturatingSubtracting(spacing)
        return (sampled.prefix(prefix), answersWhole ? max(0, total) : min(total, max(0, heightLimit)))
    }

    /// Whether any row of `children` from `first` on has lines, asked where a
    /// sample of the rows before it has none.
    ///
    /// An estimate prices a row at a line or more, so that a sample of rows
    /// that draw nothing, as a filter leaves them, does not say the rest draw
    /// nothing either. Where none does, though, the stack is no lines: priced
    /// at one a row, a scroll view opening at its content's end stood hundreds
    /// of lines past the end, over nothing.
    ///
    /// The row that answered last time is asked first, so a stack scrolled
    /// past a long run of such rows does not walk them at every measure.
    /// Where no row has lines each is measured, as the render measures them
    /// looking for a screenful.
    private func holdsRowWithLines(
        _ children: ChildViewCollection, from first: Int, state: StackWindowState, proposal: ProposedViewSize,
        context: RenderContext
    ) -> Bool {
        func hasLines(_ row: Int) -> Bool {
            let child = children[row]
            let size = child.measure(proposal: proposal, context: context)
            context.renderCache?.markActive(child.identity(under: context))
            return size.height > 0
        }
        if let known = state.rowSeenWithLines, known < children.count, hasLines(known) { return true }
        state.rowSeenWithLines = (first..<children.count).first(where: hasLines)
        return state.rowSeenWithLines != nil
    }

    // See "What ships" under §6b of Documentation/Layout and scrolling/Locating things without
    // drawing them.md, which also says why a count of rows built can move.
    /// Every row a stack drawn WHOLE will draw under `heightLimit`, measured,
    /// and the height they take — `reachedRowSlots`, the same fit test the
    /// append-while-fits walk makes, so the two cannot disagree about where the
    /// stack ends. Every reached row counts for the width: the walk draws each,
    /// the last one clipped. `nil` at a spacer, whose share of the height only
    /// the full walk can distribute.
    ///
    /// `isNatural` when the walk took every row inside the budget and every
    /// row's own answer was natural: the budget then shaped nothing, and the
    /// measure memo may serve this answer to any ask at the same width with
    /// room for it (`ViewSize.isNaturalSize`). A scroll view asks its content
    /// at several budgets a pass — each rung of the natural-extent ladder, then
    /// the render's own canvas — and without the claim each ask walked every
    /// row again.
    ///
    /// Ω(rows reached) per measure, and inside a scroll view that is every row.
    /// Where the stack is drawn, that is the order of the drawing itself, which
    /// builds, measures and renders each of those rows. Where it is NOT drawn
    /// it is pure cost: a nested stack in a row of an outer lazy stack is
    /// measured whenever the outer stack places its rows, on screen or not.
    /// Forty such rows of 300 rows each, with a `@State` write above the scroll
    /// view every frame, build 14,662 rows a frame where the estimate built
    /// 4,402, each the same in three runs of the probe that counted it — one
    /// walk of each at the width the content is drawn at, since the
    /// scrollbar's first round asks the other width only a screenful
    /// (`contentOverflowsCanvas`).
    private func reachedRows(
        _ children: ChildViewCollection, built: [ChildView], proposal: ProposedViewSize,
        heightLimit: Int, context: RenderContext
    ) -> (counted: ArraySlice<ViewSize>, height: Int, isNatural: Bool)? {
        let slots = reachedRowSlots(
            children, built: built, heightLimit: heightLimit, width: proposal.width,
            context: context)
        guard !slots.contains(where: \.child.isSpacer) else { return nil }
        // A walk that stopped past the limit reports the LIMIT, as the exact
        // walk does (`windowSizeThatFits`): the row it stopped at is drawn
        // clipped to it.
        let bottom = slots.last.map { $0.y + $0.height } ?? 0
        let isNatural =
            slots.count == children.count && bottom <= max(0, heightLimit)
            && slots.allSatisfy(\.size.isNaturalSize)
        return (slots.map(\.size)[...], min(bottom, max(0, heightLimit)), isNatural)
    }

    /// How many rows a walk of this stack touches under `budget`: the ones
    /// that wholly fit, plus the first that does not — the exact walk measures
    /// that one too, because a windowed stack under a `ScrollView` draws its
    /// clipped remainder, and the stack hugs what it draws.
    static func walkedRowCount(budget: Int, pitch: Int, spacing: Int, count: Int) -> Int {
        guard pitch > 0 else { return count }
        let whole = max(0, min(count, max(0, budget).saturatingAdding(spacing) / pitch))
        return min(count, whole + (whole < count ? 1 : 0))
    }
}
