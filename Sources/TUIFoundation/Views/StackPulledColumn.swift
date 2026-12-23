//  🖥️ TUI — A Terminal UI framework for Swift
//  StackPulledColumn.swift
//
//  SCROLL-FIT's pull (design B-SCROLLFIT-11, 12, 14), for a column whose
//  children include a pulled view — a windowed lazy stack anywhere below it,
//  or another such column: `VStack { title; LazyVStack(10k) }`, two lazy
//  stacks stacked, a lazy stack of sections each with a lazy stack of its
//  own. The column keeps its position as an anchor on one child, routes the
//  request there, and fills outward from it: down from the child's end, up
//  from its top, a pulled child handed a request of its own that says where
//  its top or end falls in the viewport, every other child drawn whole. So no
//  row of a pulled child off screen is built, and nothing needs the content's
//  total height to draw: each child reached is placed against the one before
//  it, by what that one drew.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - What the fill draws

/// One child as the fill drew it, in the column's lines.
private struct PulledPiece {
    let ordinal: Int
    /// The column line the buffer's first line falls on.
    let top: Int
    let buffer: FrameBuffer
    /// The column lines of the child's first line and past its last, when the
    /// buffer holds them: a child drawn whole always; a pulled child when its
    /// band reached its first or last row.
    let firstLine: Int?
    let endLine: Int?
    /// A pulled child's reply: where the viewport's top fell in its lines,
    /// where it ends in them, and the column line its line 0 falls on.
    let position: Int?
    let end: Int?
    let zero: Int?
    /// Whether a pulled child resolved the seek it was handed: its position
    /// is where the seek put the viewport's top in its lines.
    var resolvedSeek = false
    /// The rows a pulled child marked with `scrollTargetLayout()` reported,
    /// in the column's lines.
    var targetRows: TargetLayoutSpans?
    /// The rows a loop among a column of several's views reported, in the
    /// column's lines (`StackPulledColumn+LoopRows.swift`).
    var loopRows: PulledLoopRows?
    /// How far the anchored pulled child moved the viewport's top down its
    /// lines to hold a row where it was, as rows changed above it: its top
    /// row (``ScrollContentWindow/topRowHold``), or the row
    /// `.anchorPosition(.row(id))` names (`heldRowIsTopRow` false).
    var heldShift = 0
    var heldRowIsTopRow = true

    /// The piece `delta` lines further down the column.
    func shifted(by delta: Int) -> Self {
        var piece = Self(
            ordinal: ordinal, top: top + delta, buffer: buffer, firstLine: firstLine.map { $0 + delta },
            endLine: endLine.map { $0 + delta }, position: position, end: end, zero: zero.map { $0 + delta })
        piece.resolvedSeek = resolvedSeek
        piece.targetRows = targetRows?.shifted(by: delta)
        piece.loopRows = loopRows?.shifted(by: delta)
        piece.heldShift = heldShift
        piece.heldRowIsTopRow = heldRowIsTopRow
        return piece
    }
}

/// Where a child is to be drawn.
private enum PulledPlace {
    /// Its top at this column line.
    case top(Int)
    /// Its end (past its last line) at this column line.
    case end(Int)
    /// It holds the anchor: the viewport's top `within` lines below its top,
    /// counted as `edge` says, for a pulled child; for a whole one, from its
    /// top.
    case anchored(within: Int, edge: PullEdge)

    /// The top, in the column's lines, of a row `height` lines tall drawn
    /// whole here, with the viewport's top at `viewportTop`.
    func top(ofHeight height: Int, viewportTop: Int) -> Int {
        switch self {
        case .top(let y): y
        case .end(let y): y - height
        case .anchored(let within, _): viewportTop - within
        }
    }
}

// MARK: - The pulled render

@MainActor extension _VStackCore {
    /// The window this stack places its children against as a pulled column
    /// (the file header), or `nil` when it does not: no window reaches it, or
    /// none of its children is pulled, as its own measure found
    /// (`notePulled`).
    func pulledColumnWindow(context: RenderContext) -> ScrollContentWindow? {
        guard !context.isMeasuring, let window = consumableScrollWindow(context: context), window.reply != nil,
            context.renderCache?.pullConsumers.kind(of: context.identity) == .pullsChildren
        else { return nil }
        return window
    }

    /// Files this stack as pulled, or withdraws it, once its measure has
    /// measured `children`: a column holding a pulled child places its
    /// children as one (`renderPulledColumn`), and is pulled itself by the
    /// column above it; `bandsRows` says the stack windows its own rows
    /// whatever they hold. Only in scroll content, where there is a request to
    /// pull by.
    /// `children` may be lazy: they are read only until one holds a pulled
    /// child.
    func notePulled<Children: Sequence<ViewIdentity>>(
        bandsRows: Bool, children: () -> Children, context: RenderContext
    ) {
        guard context.scrollContentOriginDepth != 0, let cache = context.renderCache else { return }
        // Only once something is filed at all, which on most pages nothing
        // ever is.
        let holdsPulled = !cache.pullConsumers.isEmpty
            && children().contains { cache.pullConsumers.holdsConsumer(below: $0) }
        let kind: PullConsumers.Kind? = holdsPulled ? .pullsChildren : bandsRows ? .bandsRows : nil
        cache.pullConsumers.note(context.identity, as: kind)
    }

    // FORM-WINDOW-2.
    /// `size`, the measure of a stack over `collection`, once this stack is
    /// filed as pulled or withdrawn. A large stack bands its own rows
    /// wherever a request reaches it (``isPulledWhereItStands(context:)``),
    /// unless its rows are pulled themselves — asked of the first, which the
    /// closure that builds every row answers for all, and which the sample has
    /// measured — when it places them as a pulled column. Filed after the
    /// answer, whose sample is what files a pulled row. A small stack's
    /// uniform answer withdraws it, but for a column of several's loop
    /// (``bandsItsFewRows(context:)``); its exact walk files it on its own
    /// (`windowSizeThatFits`).
    ///
    /// A stack whose rows are not one closure's (``rowsAreUnalike``) asks
    /// each of a few: a grouped form's column of sections and rows, a short
    /// one of controls above a long loop. Asked of the first alone, a form
    /// whose long section came second was never a pulled column, and that
    /// section drew every row of it on screen. Not every stack
    /// estimated however few its rows (``estimatesWhateverItsCount``): a
    /// section's loop is one closure's, and asking each of its hundred rows on
    /// every measure cost a lazy stack of 100 sections of 100 (`section-loop`)
    /// 82% a frame.
    func filingPulled(
        _ size: ViewSize, _ collection: ChildViewCollection, measureContext: RenderContext, context: RenderContext
    ) -> ViewSize {
        guard estimatesRows(count: collection.count, context: context) else {
            if !pullsItsRows(context: context) {
                let bands = bandsItsFewRows(context: context)
                notePulled(
                    bandsRows: bands,
                    children: { bands && !collection.isEmpty ? [collection[0].identity(under: measureContext)] : [] },
                    context: context)
            }
            return size
        }
        let asksEach = rowsAreUnalike && collection.count <= Self.anchoredWindowThreshold
        notePulled(
            bandsRows: isPulledWhereItStands(context: context),
            children: {
                // Lazily: a form's column of 40 sections asks the first that
                // holds one, as a stack of one closure's rows asks its first.
                (0..<(asksEach ? collection.count : 1)).lazy.map { collection[$0].identity(under: measureContext) }
            }, context: context)
        return size
    }

    /// Whether this stack, within the threshold, bands its rows wherever a
    /// request reaches it all the same: the loop of a lazy stack's column of
    /// several (``_ImplicitColumnOfSeveral``), drawn as a lazy stack of its
    /// own at its own identity (``RenderContext/drawingImplicitColumn()``),
    /// which stands in for the stack the column stands in for. That stack,
    /// drawn flat, takes the scroll view's window at any count and holds the
    /// row at its top as rows come and go above it; the loop drawn whole took
    /// none, the column drew whole, and the scroll view kept its offset in
    /// lines, so rows inserted at the top of `LazyVStack { title;
    /// ForEach(rows) }` moved the rows on screen down (H-71f). Pulled, the
    /// loop is handed the window in its own lines, the hold with it, and
    /// answers by its uniform arithmetic or its exact walk, whose total is
    /// exact (`renderViewportWindow`'s pulled answer).
    ///
    /// Under `scrollTargetLayout()` too: the exact walk reports every row's
    /// place, and the column reports them all, and its views beside the band
    /// (`columnOfSeveralRows`), so a behaviour settles a move of any length as
    /// over the flat stack (H-71g).
    func bandsItsFewRows(context: RenderContext) -> Bool {
        context.environment.implicitColumnDrawnAt == context.identity && isPulledWhereItStands(context: context)
    }

    /// A request read by the exact walk, whose lines are exact: a pulled one
    /// counted from this stack's end (``PullEdge/end``) is put in its own
    /// lines from the total the walk measured, as ``PulledBandRequest/band(total:seekLine:)``
    /// puts it for a view that knows its total. Its top or its own position
    /// is a line of it already, and any other request is the scroll view's.
    static func enteringPulledExactWalk(_ window: ScrollContentWindow, total: Int) -> ScrollContentWindow {
        guard window.isPulled, window.edge == .end else { return window }
        var window = window
        window.offset = window.offset.saturatingAdding(total)
        window.edge = .position
        return window
    }

    /// Answers the column that pulled the exact walk (this file) as a band
    /// of its `total` lines — the rows from the first `rendersRow` draws to
    /// the last, which its canvas holds (those between blank placeholders) —
    /// and where the viewport's top fell in its lines, after a seek or the
    /// top-row hold moved it (``ScrollContentReply/pulledPosition``); and
    /// returns that band, `nil` when the walk is not pulled, or draws no row.
    /// A column of several's loop within the threshold is pulled so
    /// (``bandsItsFewRows(context:)``, H-71f).
    static func answerPulledExactWalk(
        _ rendersRow: [Bool], slots: [RowSlot], window: ScrollContentWindow, total: Int
    ) -> ClosedRange<Int>? {
        guard window.isPulled, let reply = window.reply else { return nil }
        let band = rendersRow.firstIndex(of: true).flatMap { first in rendersRow.lastIndex(of: true).map { first...$0 } }
        reply.drawnLines = nil
        reply.sliceOriginY = band.map { slots[$0.lowerBound].y - slots[$0.lowerBound].spacingBefore } ?? 0
        reply.sliceTotalHeight = total
        reply.sliceTotalIsEstimate = false
        reply.sliceHoldsFirstRow = band.map { $0.lowerBound == 0 } ?? true
        reply.sliceHoldsLastRow = band.map { $0.upperBound == slots.count - 1 } ?? true
        reply.pulledPosition = window.offset
        return band
    }

    /// Whether this stack places its rows as a pulled column: then it is
    /// estimated whatever its count, as it is drawn from its anchor whatever
    /// its count. Measured over every row, forty sections each sampling its
    /// own stack were measured on every frame a write cleared them.
    func pullsItsRows(context: RenderContext) -> Bool {
        context.renderCache?.pullConsumers.kind(of: context.identity) == .pullsChildren
    }

    /// `renderWindow`'s pulled column: the band, or `nil` when no request
    /// reaches this stack as one. A render that moved the pitch it estimates
    /// rows at drops the sizes kept for it, as the windowed paths' do.
    func renderPulledRows(context: RenderContext) -> FrameBuffer? {
        guard let window = pulledColumnWindow(context: context) else { return nil }
        let state = uniformWindowState(context: context)
        let before = state.measuredEstimate(spacing: spacing)
        let pulled = renderPulledColumn(window: window, context: context)
        if state.measuredEstimate(spacing: spacing) != before {
            context.renderCache?.forgetPassMeasures()
            forgetKeptSizes(context: context)
        }
        return pulled
    }

    /// A request from a column above counting from this stack's end is, under
    /// the uniform hypothesis, a line of its own: arithmetic. With none yet,
    /// it is left for the anchored walk to read. Either way a pulled request
    /// answers where the viewport's top fell (``ScrollContentReply/pulledPosition``).
    func resolveUniformPullEdge(_ window: inout ScrollContentWindow, count: Int, state: StackWindowState) {
        guard window.isPulled else { return }
        if window.edge == .end, !state.broken, let extent = state.hypothesisExtent {
            window.offset = window.offset.saturatingAdding(
                Int.lines(ofRows: count, pitch: extent + spacing).saturatingSubtracting(spacing))
            window.edge = .top
        }
        if window.edge != .end { window.reply?.pulledPosition = window.offset }
    }

    /// Drops the sizes kept across frames for this stack and every view that
    /// holds it, when a render has moved the pitch its measure estimates
    /// rows at: a pulled stack is measured by that estimate wherever it
    /// stands, and a `ForEach` row holding one — a section of a feed — keeps
    /// its size from frame to frame as a row does (`measureValueMemoized`),
    /// so it would go on being served the height the old pitch priced.
    /// Buffers below are kept: they hold rows, which a pitch does not move.
    func forgetKeptSizes(context: RenderContext) {
        guard context.scrollContentOriginDepth != 0 else { return }
        context.renderCache?.clearAffected(by: context.identity, includingDescendants: false)
    }

    /// Draws the band of this column a pulled request asks for, outward from
    /// its anchor, and answers `window`'s reply as a windowed stack does: the
    /// band's place, the column's estimated height, and where the viewport's
    /// top fell. `nil` when it cannot (a spacer, whose share of the height only
    /// the whole column can deal), and the caller draws the column whole.
    func renderPulledColumn(window: ScrollContentWindow, context: RenderContext) -> FrameBuffer? {
        guard let reply = window.reply else { return nil }
        var childContext = context
        childContext.leaveScrollOrigin()
        // A row held by `.anchorPosition(.row(id))` is held by the child the
        // viewport's top lies in, handed it with its request; no other child
        // holds it.
        let heldRow = context.environment.anchorPosition
        childContext.environment.anchorPosition = nil
        // Marked with `scrollTargetLayout()`, the column's own children are the
        // views a behaviour settles on, and none of theirs: the mark the
        // environment carries down is taken off them.
        let spanRequest = targetSpanRequest(window: window, context: context)
        let reportsOwnRows = spanRequest?.layout == true
        if reportsOwnRows { childContext.environment.isScrollTargetLayout = false }
        let children = resolveChildViewCollection(from: content, context: childContext)
        guard !children.isEmpty else { return nil }
        let state = uniformWindowState(context: context)
        // Rows off the band leave the window, not the tree (§5h).
        context.stateStorage?.retainSubtree(context.identity)
        let width = context.availableWidth
        let frame = PulledColumnFrame(
            children: children, spacing: spacing, state: state,
            anchor: window.anchor?.claimed(byColumn: context.identity, state: state) ?? state.ownAnchor,
            proposal: ProposedViewSize(width: width, height: nil), context: childContext)
        frame.asksTargetLayout = window.reportsTargetLayout && !reportsOwnRows
        // A column of several reads back its loops' rows, not their stacks.
        frame.readsLoopRows = context.identity.isColumnOfSeveral && (spanRequest != nil || window.reportsIDAt != nil)
        frame.heldRow = heldRow

        var window = window
        let before = (ordinal: frame.anchor.ordinal, key: frame.anchor.key)
        frame.rebindAnchor(holdsRow: frame.anchor.key != nil)
        if let row = state.pulledAnchorRow, row.ordinal == frame.anchor.ordinal,
            row.key == children.key(at: row.ordinal)
        {
            frame.knownHeights[row.ordinal] = row.end
        }
        // A request counted from this column's top or end — the column above
        // fills to it from a neighbour, or has just moved its anchor into it —
        // places the anchor afresh, whatever this column remembers of it.
        let enteredAtAnEdge = window.edge != .position
        frame.enter(edgeOf: &window)
        // A seek moves from the rows on screen, read from the anchor, so the
        // anchor is walked to this frame's offset first, as the anchored
        // window walks it (`renderAnchoredWindow`).
        if window.seek != nil {
            frame.advanceAnchor(to: window.offset, viewportHeight: window.viewportHeight, linesBelow: 0)
        }
        let seeking = resolvePulledSeek(frame: frame, window: &window, width: width)
        // A row handed a seek keeps the anchor wherever the viewport's top is
        // in it until it answers: the walk would move a place above its top
        // onto the row above, which the seek never reaches.
        if seeking?.handed == nil {
            frame.advanceAnchor(to: window.offset, viewportHeight: window.viewportHeight, linesBelow: 0)
            frame.anchorBelowPulledGap()
        }
        frame.anchor.key = children.key(at: frame.anchor.ordinal)
        guard !frame.sawSpacer else { return nil }

        // Which edge a pulled anchored row counts from: its own position when
        // the anchor stayed in it, else the edge it is nearer. Not after an
        // entry at an edge, which moved the anchor even where it names the row
        // it named before: a column in a row of an outer one, entered from
        // below, handed its last row the position that row had frames ago.
        let anchored = frame.anchor.ordinal
        let stayed =
            !enteredAtAnEdge && state.pulledAnchorRow?.ordinal == anchored && before.ordinal == anchored
            && before.key == frame.anchor.key && seeking == nil
        let edge: PullEdge =
            seeking?.handedEdge
            ?? (stayed ? .position : frame.anchor.within * 2 < frame.height(of: anchored) ? .top : .end)

        frame.focusMark = context.environment.focusManager.map { ($0, $0.registrationMark()) }
        frame.focusBeyond = pulledFocusNeighbours(frame: frame, beyond: window.focusBeyond, context: context)
        frame.focusEntry = entryChildren(
            window.focusEntry, frame: frame, viewportHeight: window.viewportHeight, context: context)
        var drawn = fillPulled(
            frame: frame, window: window, anchoredEdge: edge, seek: seeking?.handed, width: width,
            context: childContext)
        guard !frame.sawSpacer, !drawn.isEmpty else { return nil }
        let resolvedSeek = settle(seeking, of: anchored, drawn: &drawn, window: &window)
        let held = resolvedSeek == nil ? holdingRow(of: anchored, drawn: &drawn, window: &window) : nil
        guard let first = drawn.first, let last = drawn.last else { return nil }

        // The anchored row's place for the next frame: a pulled one's own
        // position and end, which the walk then moves from and across.
        if let piece = drawn.first(where: { $0.ordinal == anchored }), let position = piece.position {
            frame.anchor.within = position
            state.pulledAnchorRow = piece.end.map { (anchored, frame.anchor.key, $0) }
        } else {
            state.pulledAnchorRow = nil
        }

        // From the viewport's top where the first row drawn lies below it with
        // rows above it: the gap above an anchor moved off a pulled row
        // (`anchorBelowPulledGap`), whose row is not drawn. The band holds the
        // viewport's lines; begun at the row, it was drawn from the viewport's
        // top, a gap's lines too high.
        let bandTop = first.ordinal > 0 ? min(first.top, window.offset) : first.top
        var result = assemblePulled(
            drawn, from: bandTop, frame: frame, window: window, width: width, context: childContext)
        var memo: [String: Int] = [:]
        for piece in drawn { if let key = children.key(at: piece.ordinal) { memo[key] = piece.ordinal } }
        state.rowOrdinalMemo = memo

        // The column's height, estimated past what the band reached: the rows
        // below priced at their measures, eager or lazy alike — an eager
        // column measured every one anyway, and a lazy one prices those it
        // never reached at the running pitch.
        let lastEnd = last.endLine ?? (last.zero.flatMap { zero in last.end.map { zero + $0 } } ?? last.top + last.buffer.height)
        var total = max(bandTop + result.height, lastEnd)
        if last.ordinal < children.count - 1 {
            // The gap below the last row drawn with lines is above the next
            // that has some, whatever rows of none lie between.
            let row = drawn.last { frame.height(of: $0.ordinal) > 0 }?.ordinal ?? last.ordinal
            total = total.saturatingAdding(
                overflow == .clip
                    ? frame.lines(from: row) - frame.height(of: row)
                    : frame.gap(after: row).saturatingAdding(
                        frame.estimatedLines(ofRows: children.count - 1 - last.ordinal)))
        }
        drawOffBand(drawn, frame: frame, window: window, into: &result, bandTop: bandTop, width: width, context: childContext)
        state.pulledRequests = frame.handed
        frame.anchor.reportedTotal = total
        frame.anchor.derivedOffset = window.offset
        reply.sliceOriginY = bandTop
        reply.sliceTotalHeight = total
        reply.sliceTotalIsEstimate = true
        reply.sliceHoldsFirstRow = first.ordinal == 0 && first.firstLine != nil
        reply.sliceHoldsLastRow = last.ordinal == children.count - 1 && last.endLine != nil
        reply.pulledPosition = window.offset
        reply.reportResolvedOffset(resolvedSeek ?? held?.offset, isHold: resolvedSeek == nil && held?.isTopRow == true)
        reportPulledRows(
            drawn, anchored: anchored, request: spanRequest, frame: frame, window: window,
            band: bandTop...max(bandTop, bandTop + result.height - 1), into: reply, context: context)
        ScrollContentReply.journal(from: context)
        return result
    }

    /// The offset this frame's seek moved the column to, for the scroll view
    /// to adopt, or `nil`. A seek the anchored row resolved moved the
    /// viewport's top in it from where it was handed to where the row answers:
    /// the column's offset moves with it, and so does every piece, each placed
    /// against that row, so the rows around it keep their places in the
    /// column's lines.
    private func settle(
        _ seeking: PulledSeek?, of anchored: Int, drawn: inout [PulledPiece], window: inout ScrollContentWindow
    ) -> Int? {
        switch seeking {
        case .moved(let offset): return offset
        case .handed(_, let top, _):
            guard let piece = drawn.first(where: { $0.ordinal == anchored }), piece.resolvedSeek,
                let position = piece.position
            else { return nil }
            let delta = top + position - window.offset
            window.offset += delta
            drawn = drawn.map { $0.shifted(by: delta) }
            return window.offset
        case nil: return nil
        }
    }

    /// The offset a held row moved the column to, or `nil`, and whether the
    /// row was the top-row hold's. The anchored child, pulled and handed the
    /// scroll view's hold or its `.anchorPosition(.row(id))`, kept the row on
    /// its line as rows changed above it, moving the viewport's top down its
    /// lines by what the change put above that row: the column's offset moves
    /// as far, and every piece with it, so the rows keep their places on
    /// screen and the offset counts the lines now above them, as a top-level
    /// stack's hold reports it.
    private func holdingRow(
        of anchored: Int, drawn: inout [PulledPiece], window: inout ScrollContentWindow
    ) -> (offset: Int, isTopRow: Bool)? {
        guard let piece = drawn.first(where: { $0.ordinal == anchored }), piece.heldShift != 0,
            !piece.heldRowIsTopRow || window.topRowHold == .holding
        else { return nil }
        window.offset += piece.heldShift
        drawn = drawn.map { $0.shifted(by: piece.heldShift) }
        return (window.offset, piece.heldRowIsTopRow)
    }

    /// The fill: the anchored row, then outward — down from each row's end
    /// while the viewport (and one row past it) wants lines, up from each
    /// row's top while the viewport's top lies above it, and one whole row
    /// past it as the margin a directional move steps into.
    private func fillPulled(
        frame: PulledColumnFrame, window: ScrollContentWindow, anchoredEdge: PullEdge, seek: HandedSeek?,
        width: Int, context: RenderContext
    ) -> [PulledPiece] {
        let anchored = frame.anchor.ordinal
        let top = window.offset
        let bottom = top + window.viewportHeight
        let anchorPiece = drawPulledRow(
            anchored, at: .anchored(within: frame.anchor.within, edge: anchoredEdge), seek: seek,
            frame: frame, window: window, width: width, context: context)
        var below: [PulledPiece] = []
        var lastEnd = anchorPiece.endLine
        // The gap below the last row with lines, charged above the next one
        // that has some, as an eager column charges it: rows of no lines at the
        // column's end are not a gap below it.
        var gap = frame.gap(after: anchored)
        var ordinal = anchored + 1
        while let end = lastEnd, ordinal < frame.rowCount {
            let hasLines = frame.height(of: ordinal) > 0
            let y = hasLines ? end + gap : end
            let isMargin = y >= bottom
            let piece = drawPulledRow(ordinal, at: .top(y), frame: frame, window: window, width: width, context: context)
            below.append(piece)
            // Past the margin row only where nothing with lines is left, so that
            // the column is seen to end here, as the engine's fill goes on.
            if isMargin,
                frame.rowCount - ordinal > scrollWalkableDelta || frame.rowWithLines(below: ordinal) != nil
            { break }
            lastEnd = piece.endLine
            if hasLines { gap = frame.gap(after: ordinal) }
            ordinal += 1
        }
        var above: [PulledPiece] = []
        ordinal = anchored - 1
        var nextEnd = anchorPiece.firstLine.map { $0 - (ordinal >= 0 ? frame.gap(after: ordinal) : 0) }
        while let end = nextEnd, ordinal >= 0 {
            let isMargin = end <= top
            // A margin row above is drawn whole or not at all: a pulled one
            // would be asked only for lines no one sees.
            if isMargin, frame.isPulled(ordinal) { break }
            let piece = frame.drawingAbove {
                drawPulledRow(ordinal, at: .end(end), frame: frame, window: window, width: width, context: context)
            }
            above.append(piece)
            if isMargin { break }
            nextEnd = piece.firstLine.map { $0 - (ordinal > 0 ? frame.gap(after: ordinal - 1) : 0) }
            ordinal -= 1
        }
        return above.reversed() + [anchorPiece] + below
    }

    /// Draws row `ordinal` at `place`: whole, or — when it is pulled — handed a
    /// request in its own lines, and placed by what it answers.
    private func drawPulledRow(
        _ ordinal: Int, at place: PulledPlace, seek: HandedSeek? = nil, frame: PulledColumnFrame,
        window: ScrollContentWindow, width: Int, context: RenderContext
    ) -> PulledPiece {
        let child = frame.child(at: ordinal)
        let height = frame.height(of: ordinal)
        let viewportTop = window.offset
        guard frame.isPulled(ordinal) else {
            let rowTop = place.top(ofHeight: height, viewportTop: viewportTop)
            let buffer = child.render(width: width, height: height, context: context)
                .horizontallyAligned(toWidth: width, alignment: alignment)
            return PulledPiece(
                ordinal: ordinal, top: rowTop, buffer: buffer, firstLine: rowTop, endLine: rowTop + height,
                position: nil, end: nil, zero: nil)
        }
        let request = pulledRequest(
            ordinal, at: place, seek: seek, height: height, frame: frame, window: window, context: context)
        var rowContext = handing(request, to: request.contentIdentity!, frame: frame, context: context)
        if request.holdsDesignatedRow { rowContext.environment.anchorPosition = frame.heldRow }
        let canvas = max(context.availableHeight, height, window.viewportHeight * 4)
        let buffer = child.render(width: width, height: canvas, context: rowContext)
            .horizontallyAligned(toWidth: width, alignment: alignment)
        let answer = request.reply!
        guard let origin = answer.sliceOriginY, let end = answer.sliceTotalHeight else {
            // Drawn whole after all: placed as a whole row is.
            let rowTop = place.top(ofHeight: buffer.height, viewportTop: viewportTop)
            return PulledPiece(
                ordinal: ordinal, top: rowTop, buffer: buffer, firstLine: rowTop, endLine: rowTop + buffer.height,
                position: nil, end: nil, zero: nil)
        }
        // The column line of the child's line 0.
        let zero: Int
        let position = answer.pulledPosition ?? request.offset
        switch place {
        case .top(let y): zero = y
        case .end(let y): zero = y - end
        case .anchored: zero = viewportTop - position
        }
        let pieceTop = zero + origin
        var piece = PulledPiece(
            ordinal: ordinal, top: pieceTop, buffer: buffer,
            firstLine: answer.sliceHoldsFirstRow ? pieceTop : nil,
            endLine: answer.sliceHoldsLastRow ? pieceTop + buffer.height : nil,
            position: position, end: end, zero: zero)
        piece.resolvedSeek = seek != nil && answer.seekResolvedOffset != nil
        piece.targetRows = answer.targetLayoutRows?.shifted(by: zero)
        if request.reportsTargetVisibility { piece.loopRows = PulledLoopRows(answer, zero: zero) }
        if seek == nil, answer.seekResolvedOffset != nil {
            let requestedPosition = request.edge == .end ? end + request.offset : request.offset
            piece.heldShift = position - requestedPosition
            piece.heldRowIsTopRow = answer.resolvedOffsetIsHold
        }
        return piece
    }

    /// The request pulled row `ordinal`, `height` lines tall by its measure,
    /// is handed at `place`, with `seek` when it is handed one.
    private func pulledRequest(
        _ ordinal: Int, at place: PulledPlace, seek: HandedSeek?, height: Int, frame: PulledColumnFrame,
        window: ScrollContentWindow, context: RenderContext
    ) -> ScrollContentWindow {
        var request = ScrollContentWindow(
            offset: 0, viewportHeight: window.viewportHeight,
            contentIdentity: frame.child(at: ordinal).identity(under: context), reply: ScrollContentReply())
        request.isPulled = true
        request.focusBeyond = frame.focusBeyond[ordinal] ?? []
        request.focusEntry = frame.focusEntry[ordinal] ?? []
        request.reportsTargetLayout = frame.asksTargetLayout
        // A loop among a column of several's views reports its rows, which
        // the column reports as its own (`StackPulledColumn+LoopRows.swift`).
        request.reportsTargetVisibility = frame.readsLoopRows && frame.child(at: ordinal).isLoopAmongColumnOfSeveral
        switch place {
        case .top(let y):
            request.offset = window.offset - y
            request.edge = .top
        case .end(let y):
            request.offset = window.offset - y
            request.edge = .end
        case .anchored(let within, let edge):
            request.edge = edge
            request.offset = edge == .end ? within - height : within
            // The row at the viewport's top is this child's: held as the
            // scroll view asks, where it stays, and so is a row the app
            // holds, if it is one of this child's. Placed afresh from an
            // edge, it holds nothing this frame but remembers its top row,
            // so the next frame's change above it is held: handed nothing, a
            // jump into it (End) left nothing remembered, and rows inserted
            // at the top of a titled loop in the frame after moved the rows
            // on screen down (H-71f).
            request.topRowHold = edge == .position || window.topRowHold == .off ? window.topRowHold : .tracking
            request.holdsDesignatedRow = frame.heldRow != nil
        }
        if let seek {
            request.seek = seek.request
            request.linesAbove = seek.linesAbove
            request.linesBelow = seek.linesBelow
        }
        return request
    }

    /// `context` with `request` in it for the pulled child at `identity`
    /// (``RenderContext/handingPulled(_:to:last:)``), remembered as handed
    /// this frame.
    private func handing(
        _ request: ScrollContentWindow, to identity: ViewIdentity, frame: PulledColumnFrame, context: RenderContext
    ) -> RenderContext {
        frame.handed[identity] = request
        return context.handingPulled(request, to: identity, last: frame.state.pulledRequests[identity])
    }

    /// The band, from column line `top`: the pieces in row order, one below
    /// another. A piece placed above the end of the one before — an extent a
    /// child refined while it drew — is moved down to it, as the anchored
    /// window moves a row.
    private func assemblePulled(
        _ drawn: [PulledPiece], from top: Int, frame: PulledColumnFrame, window: ScrollContentWindow, width: Int,
        context: RenderContext
    ) -> FrameBuffer {
        var result = FrameBuffer()
        guard !drawn.isEmpty else { return result }
        var cursor = top
        for piece in drawn {
            if piece.top > cursor {
                result.appendVertically(FrameBuffer(emptyWithHeight: piece.top - cursor), spacing: 0)
                cursor = piece.top
            }
            result.appendVertically(piece.buffer, spacing: 0)
            cursor += piece.buffer.height
        }
        return result
    }

    // B-SCROLLFIT-14 (an eager column's children exist as SwiftUI's do); B-SCROLLFIT-2.
    /// The children the band leaves out that are drawn all the same, for their
    /// regions and their places in the focus ring, with no lines: every one of
    /// an eager column's (its children exist as SwiftUI's do), and a lazy
    /// column's focused row and pending focus target. A pulled one is handed a
    /// request that does not move while it stays off the band, so its memo
    /// holds.
    private func drawOffBand(
        _ drawn: [PulledPiece], frame: PulledColumnFrame, window: ScrollContentWindow, into result: inout FrameBuffer,
        bandTop: Int, width: Int, context: RenderContext
    ) {
        guard let first = drawn.first, let last = drawn.last else { return }
        var ordinals: [Int]
        if overflow == .clip {
            ordinals = Array(0..<first.ordinal) + Array((last.ordinal + 1)..<frame.rowCount)
        } else {
            let focus = context.environment.focusManager
            ordinals = [focus?.currentFocusedID, focus?.pendingFocusID].compactMap {
                targetOrdinal(for: $0, children: frame.children, state: frame.state, context: context)
            }
            // And the children holding the rows a `@FocusState` value set to a
            // row not drawn, or a `.defaultFocus` not yet applied, binds
            // (`StackBoundFocusSeek.swift`): drawn, its own column draws the
            // row, or the child is the row.
            ordinals += boundFocusRows(
                count: frame.rowCount, child: { frame.child(at: $0) },
                lazy: lazyFocusSeek(children: frame.children, state: frame.state, around: first.ordinal), width: width,
                rowHeight: { _ in window.viewportHeight }, context: context)
            // And the children beside the focus, for the focusable nearest it.
            ordinals = Array(Set(ordinals + frame.focusBeyond.keys + frame.focusEntry.keys)).filter {
                $0 < first.ordinal || $0 > last.ordinal
            }.sorted()
        }
        guard !ordinals.isEmpty else { return }
        let bandHeight = result.height
        // Those above, nearest first, each filed ahead of the one before in
        // the focus ring: so they run in order, ahead of the band.
        let above = ordinals.filter { $0 < first.ordinal }
        for ordinal in above.reversed() + ordinals.filter({ $0 > last.ordinal }) {
            let isAbove = ordinal < first.ordinal
            let estimate =
                isAbove
                ? first.top.saturatingSubtracting(frame.estimatedLines(ofRows: first.ordinal - ordinal))
                : (bandTop + bandHeight).saturatingAdding(frame.estimatedLines(ofRows: ordinal - last.ordinal - 1))
            let drawnRow: FrameBuffer
            if isAbove {
                drawnRow = frame.drawingAbove {
                    drawOffBandChild(ordinal, frame: frame, window: window, width: width, context: context)
                }
            } else {
                drawnRow = drawOffBandChild(ordinal, frame: frame, window: window, width: width, context: context)
            }
            let bandLocalY =
                isAbove ? min(estimate - bandTop, -window.viewportHeight) : max(estimate - bandTop, bandHeight)
            graftOffBandRow(drawnRow, into: &result, bandLocalY: bandLocalY)
        }
    }

    /// Off-band child `ordinal`, drawn for its regions and its places in the
    /// focus ring: a pulled one handed a request that stays still while it is
    /// off the band, any other drawn as an off-band row is.
    private func drawOffBandChild(
        _ ordinal: Int, frame: PulledColumnFrame, window: ScrollContentWindow, width: Int, context: RenderContext
    ) -> FrameBuffer {
        guard frame.isPulled(ordinal) else {
            return drawOffBandRow(
                frame.child(at: ordinal), width: width, height: window.viewportHeight, context: context)
        }
        var request = ScrollContentWindow(
            offset: -window.viewportHeight, viewportHeight: window.viewportHeight,
            contentIdentity: frame.child(at: ordinal).identity(under: context), reply: ScrollContentReply())
        request.isPulled = true
        request.edge = .top
        request.focusBeyond = frame.focusBeyond[ordinal] ?? []
        request.focusEntry = frame.focusEntry[ordinal] ?? []
        let rowContext = handing(request, to: request.contentIdentity!, frame: frame, context: context)
        return frame.child(at: ordinal).render(
            width: width, height: max(context.availableHeight, window.viewportHeight * 4), context: rowContext)
    }

    /// What the column reports of its rows (``reportPulledTargets(_:anchored:request:asksChildren:frame:loopRows:into:context:)``)
    /// and the id of the row at `window`'s report anchor, for `.scrollPosition`
    /// to read back: a column of several's loops' rows in their place, every
    /// other column's own children. `band` is the lines the fill drew.
    private func reportPulledRows(
        _ drawn: [PulledPiece], anchored: Int, request: TargetSpanRequest?, frame: PulledColumnFrame,
        window: ScrollContentWindow, band: ClosedRange<Int>, into reply: ScrollContentReply, context: RenderContext
    ) {
        let loopRows = frame.readsLoopRows ? columnOfSeveralRows(drawn, frame: frame, context: context) : nil
        reportPulledTargets(
            drawn, anchored: anchored, request: request, asksChildren: frame.asksTargetLayout, frame: frame,
            loopRows: loopRows, into: reply, context: context)
        guard let at = window.reportsIDAt, let first = drawn.first else { return }
        let sampleY = window.sampleY(at: at, contentBelow: !reply.sliceHoldsLastRow)
        if let rows = loopRows {
            reply.anchorID = rows.sampled(at: sampleY, band: band).flatMap { rows.ids($0) }
        } else {
            let sampled = drawn.last { $0.top <= sampleY } ?? first
            reply.anchorID = frame.children.reportedID(
                at: sampled.ordinal, content: content, sectionsWhole: context.keepsSectionsWhole)
        }
    }

    /// What the column reports of the rows a scroll view settles on and
    /// observes (`StackTargetLayout.swift`): its own children as the fill
    /// placed them, for the visibility observers and, marked, for a behaviour
    /// — the band's, which is all a windowed stack knows — and otherwise, for
    /// a behaviour, the rows of the marked stack a child is: the anchored
    /// child's, or the first drawn that has some. A column of several reports
    /// its loops' rows in their place (`loopRows`).
    private func reportPulledTargets(
        _ drawn: [PulledPiece], anchored: Int, request: TargetSpanRequest?, asksChildren: Bool,
        frame: PulledColumnFrame, loopRows: ColumnOfSeveralRows?, into reply: ScrollContentReply,
        context: RenderContext
    ) {
        if asksChildren,
            let rows = drawn.first(where: { $0.ordinal == anchored })?.targetRows
                ?? drawn.first(where: { $0.targetRows != nil })?.targetRows
        {
            reply.targetLayoutRows = rows
        }
        guard let request else { return }
        if let loopRows {
            if request.layout { reply.targetLayoutRows = loopRows.spans }
            if request.visibility {
                reply.targetVisibleRows = loopRows.spans
                reply.targetIDs = loopRows.ids
            }
            return
        }
        let spans: [TargetLayoutSpans.Span] = drawn.compactMap { piece in
            guard !frame.child(at: piece.ordinal).isSpacer else { return nil }
            let (origin, end) = piece.lines
            return end > origin ? .init(origin: origin, length: end - origin, ordinal: piece.ordinal) : nil
        }
        reply.deliverTargetRows(TargetLayoutSpans(placed: spans), for: request) { targetRowIDs(context: context) }
    }

    /// The rows of this column of several the fill drew, its loops' rows in
    /// their place (`StackPulledColumn+LoopRows.swift`): of a loop that knows
    /// every row's place (``PulledLoopRows/isWhole``) all of them, of any
    /// other the band's; and the views beside the band whose places follow
    /// from it (``PulledColumnFrame/viewsBeside(above:below:)``).
    private func columnOfSeveralRows(
        _ drawn: [PulledPiece], frame: PulledColumnFrame, context: RenderContext
    ) -> ColumnOfSeveralRows {
        let pieces = drawn.compactMap { piece -> ColumnRowPiece? in
            guard !frame.child(at: piece.ordinal).isSpacer else { return nil }
            let (origin, end) = piece.holdsItsLines ? piece.lines : (piece.top, piece.top + piece.buffer.height)
            return ColumnRowPiece(ordinal: piece.ordinal, origin: origin, end: end, loopRows: piece.loopRows)
        }
        // From the first piece's first line, and past the last's last line,
        // where they are known: drawn, or a loop's that knows its rows.
        typealias Edge = (ordinal: Int, line: Int)
        let first = drawn.first.flatMap { piece -> Edge? in
            piece.firstLine != nil || piece.isWholeLoop ? (piece.ordinal, piece.lines.origin) : nil
        }
        let last = drawn.last.flatMap { piece -> Edge? in
            piece.endLine != nil || piece.isWholeLoop ? (piece.ordinal, piece.lines.end) : nil
        }
        let (above, below) = frame.viewsBeside(above: first, below: last)
        return ColumnOfSeveralRows(above + pieces + below, viewIDs: targetRowIDs(context: context))
    }
}

extension PulledPiece {
    /// The child's first line and the line past its last, in the column's
    /// lines: where its buffer puts them, or, for a pulled child whose band
    /// holds neither, where its line 0 and its end fall.
    fileprivate var lines: (origin: Int, end: Int) {
        let origin = firstLine ?? zero ?? top
        let end = endLine ?? zero.flatMap { zero in self.end.map { zero + $0 } } ?? top + buffer.height
        return (origin, end)
    }

    /// Whether this child is a loop that knows every row's place
    /// (``PulledLoopRows/isWhole``), so its ``lines`` are exact.
    fileprivate var isWholeLoop: Bool { loopRows?.isWhole == true }

    /// Whether ``lines`` are this child's rows' too: it is no loop, or a loop
    /// that knows every row's place. Any other loop's rows are the band's.
    fileprivate var holdsItsLines: Bool { loopRows?.isWhole ?? true }
}
