//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+RowRendering.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Row Rendering

    /// The half of a row's key that the FRAME settles — see `TableRowMemo.swift`.
    private func rowFrameKey(
        columnWidths: [Int], gutter: Int, rowWidth: Int, stripe: Color?, context: RenderContext,
        palette: any Palette
    ) -> TableRowFrameKey {
        var columnKeys: [TableRowFrameKey.Column] = []
        columnKeys.reserveCapacity(columns.count)
        for column in columns {
            columnKeys.append(
                TableRowFrameKey.Column(
                    valueKeyPath: column.valueKeyPath,
                    cellFormat: column.cellFormat,
                    alignment: column.alignment,
                    truncationMode: column.truncationMode,
                    lineLimit: column.lineLimit))
        }
        return TableRowFrameKey(
            columnWidths: columnWidths,
            columnSpacing: columnSpacing,
            gutter: gutter,
            rowWidth: rowWidth,
            ink: cellColour(row: 0, ramp: nil, context: context, palette: palette),
            selectedMark: RowSelectionIndicator.forRow(
                isFocused: false, isSelected: true, context: context, palette: palette),
            unselectedMark: RowSelectionIndicator.forRow(
                isFocused: false, isSelected: false, context: context, palette: palette),
            // As `rowVisualState` decides it for a selected row the cursor is not on.
            selectedFill: context.environment.unfocusedSelectionVisibility != .hidden
                ? palette.selectedRowFill() : nil,
            stripe: stripe,
            firstColumn: horizontalWindow?.first ?? 0,
            columns: columnKeys,
            colorDepth: ColorDepth.current,
            colorGeneration: TerminalColors.generation,
            widthGeneration: TerminalWidthTraits.generation,
            cellText: cascadesCellText == false ? StyleAttributes() : Self.cellTextAttributes(context.environment),
            boldCells: context.environment.legibilityWeight.drawsPlainBold,
            insideListRow: context.environment.listRowEditRestrictions != nil)
    }

    /// Whether this table's rows may be kept across frames at all.
    ///
    /// Every column has to NAME its value rather than compute one. A key path
    /// cannot capture the search term, the formatter or the units toggle that a
    /// closure column captures and that no row value would ever show — so where
    /// every column is a key path, an equal row draws equal text, and where any
    /// column is a closure it does not and the memo stands aside. See
    /// `TableRowMemo.swift`; this is the whole of the soundness argument.
    private var columnsNameTheirValues: Bool {
        !columns.isEmpty && columns.allSatisfy(\.namesAProperty)
    }

    /// Opens the row store for a frame, or empties it if this table may not keep
    /// rows at all. Called once per frame by each row-composing path.
    ///
    /// - Parameter stripe: What this frame's striped rows wear
    ///   (`frameStripe(context:palette:)`), which the key carries.
    func beginRowMemo(
        handler: ItemListHandler<Value.ID>, columnWidths: [Int], gutter: Int, rowWidth: Int,
        stripe: Color?, context: RenderContext, palette: any Palette
    ) {
        guard !context.isMeasuring else {
            handler.tableRowMemo.removeAll()
            return
        }
        handler.tableRowMemo.begin(
            frame: rowFrameKey(
                columnWidths: columnWidths, gutter: gutter, rowWidth: rowWidth, stripe: stripe,
                context: context, palette: palette),
            viewportHeight: handler.viewportHeight,
            namesItsValues: columnsNameTheirValues)
    }

    func renderRow(
        item: Value,
        paint: RowPaint,
        columnWidths: [Int],
        isFocused: Bool,
        isSelected: Bool,
        isReturningHome: Bool = false,
        context: RenderContext,
        palette: any Palette,
        memo handler: ItemListHandler<Value.ID>? = nil
    ) -> DrawnSingleLineRow {
        /// What the cells' controls registered this frame. Fresh whichever
        /// line is drawn, kept or composed: see ``_TableRowPayload``.
        var payload = _TableRowPayload()
        /// Hands back a kept row, counted and — under the verifier — checked,
        /// with the payload its cells produced on THIS frame, never a kept one:
        /// see ``_TableRowPayload``.
        func serve(_ kept: TableRowDrawnLine) -> DrawnSingleLineRow {
            context.renderCache?.rowWork.served &+= 1
            verifyRowServe(
                kept.line, item: item, paint: paint, columnWidths: columnWidths,
                isFocused: isFocused, isSelected: isSelected, context: context, palette: palette)
            return (kept.line, kept.visibleWidth, nil, nil, kept.claims, payload)
        }
        /// `kept` as drawn at the stripe parity this row has NOW: as kept at
        /// that parity, or drawn there again from the cells it kept and kept
        /// there for the next time — no cell closure runs. `nil` for a line
        /// that would breathe, which is never kept. See
        /// ``TableRowMemoLine/drawn(striped:)``.
        func atParity(_ kept: TableRowMemoLine, isStriped: Bool) -> TableRowDrawnLine? {
            if let drawn = kept.drawn(striped: isStriped) { return drawn }
            let again = renderRowUncached(
                cells: kept.cells, paint: paint, columnWidths: columnWidths,
                isFocused: isFocused, isSelected: isSelected, context: context, palette: palette)
            guard again.pulseFrames == nil else { return nil }
            context.renderCache?.rowWork.repainted &+= 1
            let drawn = TableRowDrawnLine(line: again.line, visibleWidth: again.visibleWidth, claims: again.claims)
            var both = kept
            both.keep(drawn, striped: isStriped)
            handler?.tableRowMemo.keep(both, for: item.id)
            return drawn
        }
        /// The colour the row's cells asked for with `.listRowBackground(_:)`
        /// (``ListRowBackgroundReceiver``), filled in as they run.
        var rowBackground: Color?
        func compose(_ cells: [String]) -> DrawnSingleLineRow {
            // Composed from scratch, which for a `Table` without a memo is
            // every drawn row of every frame — the asymmetry with `List`, whose
            // rows reach `_MemoizedRow` and can be SERVED, in one number. See
            // ``RenderCache/RowWork``.
            context.renderCache?.rowWork.rendered &+= 1
            let row = renderRowUncached(
                cells: cells, paint: paint.withBackground(rowBackground), columnWidths: columnWidths,
                isFocused: isFocused, isSelected: isSelected, isReturningHome: isReturningHome,
                context: context, palette: palette)
            // A row walking home draws a blank, and a blank has nothing to click.
            return (
                row.line, row.visibleWidth, row.pulseFrames, row.pulseTiming, row.claims,
                isReturningHome ? _TableRowPayload() : payload)
        }
        // A ramp colours a row by its ORDINAL, which moves when the table
        // scrolls while the row does not, so a ramped table keeps nothing.
        //
        // Nor is the CURSOR row of a focused table ever kept or served: how it
        // looks answers to more than the row — whether it breathes is the
        // indicator style's to say, and nothing about the style is in the frame
        // key — so a cursor row kept while it was still, under `.none`, was
        // served still again once the style asked it to breathe. Every other
        // row's look is its data and its selection. It is one row a frame, and
        // one that was never kept while it breathed anyway.
        guard let handler, handler.tableRowMemo.isOpen, !isReturningHome, paint.ramp == nil,
            !isFocused
        else {
            // The focused, selected row's cells render over a raised background.
            let cellContext = isFocused && isSelected ? Self.raised(context) : context
            return compose(
                rowCells(
                    for: item, rowIndex: paint.row, columnWidths: columnWidths, context: cellContext,
                    payload: &payload, rowBackground: &rowBackground))
        }
        let kept = handler.tableRowMemo.entry(for: item.id)
        let rowBox = handler.tableRowMemo.namesItsValues ? Self.rowsSignature(of: item) : nil
        // A row that moved to the other parity changes its stripe, which
        // neither its cells nor its selection say — and which `atParity`
        // serves as kept at that parity, or draws there again from the cells
        // it kept, rather than running its cells again.
        let isStriped = paint.stripe != nil
        // And one that came to refuse selection draws faint, which its cells
        // do not say either.
        let isDimmed = selectionDisabledRows.contains(paint.row)

        // The cheapest hit there is: every column names its value, so the cells
        // are a pure function of the row, and an equal row needs no cells built
        // at all. Only available to a comparable row type. Nothing is lost by
        // not running the cells: a column that names its value is never a view,
        // so there is no control in the row to register.
        if let kept, let rowBox, handler.tableRowMemo.namesItsValues,
            kept.answers(row: rowBox, isSelected: isSelected, isDimmed: isDimmed),
            let atThisParity = atParity(kept, isStriped: isStriped)
        {
            return serve(atThisParity)
        }

        // Otherwise the closures have to run — that is the app's own cost and
        // nothing can skip it — but what they produced settles the question
        // outright, for any row type and any column.
        let cells = rowCells(
            for: item, rowIndex: paint.row, columnWidths: columnWidths, context: context, payload: &payload,
            rowBackground: &rowBackground)
        // A row its cells give a background is neither served nor kept: the
        // kept line's cells do not say the colour it was drawn on. Such a row
        // reports the colour as a replayable effect, which keeps it from the
        // memo below where a tracker counts (`cacheUnsafeCount`), but not where
        // none is installed.
        if let kept, rowBackground == nil,
            kept.answers(cells: cells, isSelected: isSelected, isDimmed: isDimmed),
            let atThisParity = atParity(kept, isStriped: isStriped)
        {
            // Re-point the entry at THIS row, or a row that changed in a way its
            // columns do not show would take this path for ever — see
            // `TableRowMemoStore.refresh(row:for:)`.
            if handler.tableRowMemo.namesItsValues, let rowBox, kept.row != rowBox {
                handler.tableRowMemo.refresh(row: rowBox, for: item.id)
            }
            // The kept line, and the payload of the cells that just ran: their
            // controls registered on THIS frame, under ids the line's regions
            // must name.
            return serve(atThisParity)
        }

        let tracker = context.environment.volatileReadTracker
        let unsafeBefore = tracker?.cacheUnsafeCount ?? 0
        let result = compose(cells)
        // A row that BREATHES is one frame of a cycle, and a row that consulted
        // a per-frame value said so — neither may be kept, by the rule every
        // other memo in the framework states as "never a time-varying subtree".
        guard result.pulseFrames == nil, rowBackground == nil, tracker?.cacheUnsafeCount ?? 0 == unsafeBefore
        else {
            return result
        }
        handler.tableRowMemo.keep(
            TableRowMemoLine(
                row: rowBox, cells: cells, isSelected: isSelected, isStriped: isStriped,
                isDimmed: isDimmed,
                drawn: TableRowDrawnLine(
                    line: result.line, visibleWidth: result.visibleWidth, claims: result.claims)),
            for: item.id)
        return result
    }

    /// Re-composes a served row and reports a disagreement, under
    /// `TUI_VERIFY_RENDER_MEMO`.
    ///
    /// The value memo gets this from `ValueMemo.verifyServe`; a store that lives outside
    /// the render cache has to say it, and saying it is the price of living
    /// outside. It costs more than the memo saves, so it is never on in an app
    /// — the flag is for the standing CI lane and the contract suite, both of
    /// which now cover rows.
    private func verifyRowServe(
        _ servedLine: String,
        item: Value, paint: RowPaint, columnWidths: [Int], isFocused: Bool, isSelected: Bool,
        context: RenderContext, palette: any Palette
    ) {
        guard RenderCache.verifiesRenderMemo, let cache = context.renderCache else { return }
        // The check compares lines; what the cells registered is the served
        // row's, already.
        var unused = _TableRowPayload()
        var rowBackground: Color?
        let cells = rowCells(
            for: item, rowIndex: paint.row, columnWidths: columnWidths, context: context, payload: &unused,
            rowBackground: &rowBackground)
        let fresh = renderRowUncached(
            cells: cells, paint: paint.withBackground(rowBackground), columnWidths: columnWidths,
            isFocused: isFocused,
            isSelected: isSelected, isReturningHome: false, context: context, palette: palette)
        guard fresh.line != servedLine else { return }
        cache.noteRenderMemoMismatch(
            viewType: "\(Self.self) row", served: FrameBuffer(lines: [servedLine]),
            fresh: FrameBuffer(lines: [fresh.line]), identity: identityKey(item.id))
    }

    /// The display string of every column for one row, in column order, asked
    /// exactly once each.
    ///
    /// Split out of the compose loop so that a row's cells can be compared with
    /// the ones a kept line was built from. That comparison is the whole of the
    /// memo's soundness for a closure column: the closure may capture anything,
    /// but once it has RUN, what it produced is not a proxy for the row's text
    /// — it is the row's text.
    ///
    /// A view cell drawn under a live context leaves what its controls
    /// registered in `payload`, placed in the row — see ``_TableRowPayload``
    /// — and the colour it asks the row for in `rowBackground`
    /// (``ListRowBackgroundReceiver``).
    private func rowCells(
        for item: Value, rowIndex: Int, columnWidths: [Int], context: RenderContext,
        payload: inout _TableRowPayload, rowBackground: inout Color?
    ) -> [String] {
        let count = min(columns.count, columnWidths.count)
        var cells: [String] = []
        cells.reserveCapacity(count)
        // Made for the row's first view cell, so a row of text columns makes none.
        var report: ListRowBackgroundReport?
        var row: RenderContext?
        for index in 0..<count {
            let column = columns[index]
            if index == 0, let outline, let raw = undisclosedFirstColumn,
                column.declarationIndex == raw.declarationIndex,
                let cell = outlineFirstCell(
                    raw, of: outline, for: item, rowIndex: rowIndex, as: column, width: columnWidths[index],
                    context: context, in: &row)
            {
                cells.append(cell)
                continue
            }
            guard case .view = column.cell, !context.isMeasuring else {
                cells.append(
                    cellValue(column, for: item, width: columnWidths[index], context: context, in: &row))
                continue
            }
            let rowReport = report ?? ListRowBackgroundReport()
            report = rowReport
            let buffer = viewCell(
                column, for: item, width: columnWidths[index], context: context, in: &row, report: rowReport)
            cells.append(Self.cellLines(buffer, limit: column.lineLimit))
            absorbPayload(
                of: buffer, column: index, columnWidths: columnWidths, context: context,
                into: &payload)
        }
        rowBackground = report?.color
        return cells
    }

    /// A view cell's buffer, counted as ``cellValue(_:for:width:context:)``
    /// counts it — the one place a view cell is rendered.
    ///
    /// The colour the cell asks its row for, with `.listRowBackground(_:)`,
    /// goes into `report`.
    func viewCell(
        _ column: _TableColumnSpec<Value>, for item: Value, width: Int, context: RenderContext,
        in row: inout RenderContext?, report: ListRowBackgroundReport
    ) -> FrameBuffer {
        guard case .view(let render) = column.cell else { return FrameBuffer() }
        context.renderCache?.rowWork.cellValues &+= 1
        return render(item, cellContext(column, for: item, width: width, context: context, in: &row, report: report))
    }

    /// Places a drawn view cell's payload in its row: at the column's start,
    /// past the selection gutter and every column and gap before it. Asked
    /// only of a cell that carries something, so the gutter and the walk are
    /// never paid by a row that has nothing to place.
    func absorbPayload(
        of buffer: FrameBuffer, column index: Int, columnWidths: [Int], context: RenderContext,
        into payload: inout _TableRowPayload
    ) {
        guard !buffer.hitTestRegions.isEmpty || !buffer.overlays.isEmpty else { return }
        var x = selectionGutter(context.environment)
        for previous in 0..<index { x += columnWidths[previous] + columnSpacing }
        payload.absorb(
            buffer, atColumn: x, width: columnWidths[index], lines: columns[index].lineLimit,
            alignment: columns[index].alignment)
    }

    private func renderRowUncached(
        cells: [String],
        paint: RowPaint,
        columnWidths: [Int],
        isFocused: Bool,
        isSelected: Bool,
        isReturningHome: Bool = false,
        context: RenderContext,
        palette: any Palette,
    ) -> (
        line: String, visibleWidth: Int, pulseFrames: [String]?, pulseTiming: IndicatorCycleTiming?,
        claims: [OpacityRegion]
    ) {
        let (row, ramp, rowWidth) = (paint.row, paint.ramp, paint.width)
        // A row whose picture is still walking back to it keeps its space and
        // draws nothing in it — see ``ItemListHandler/returningRows``, and
        // `_ListCore.renderRow`, which does the same for the same reason.
        // Nothing animates: a run would paint over the blank on its next tick.
        guard !isReturningHome else {
            let width = max(0, rowWidth)
            return (String.spaces(width), width, nil, nil, [])
        }
        let visualState = rowVisualState(
            isFocused: isFocused,
            isSelected: isSelected,
            rowBackground: paint.background,
            stripe: paint.stripe,
            context: context,
            palette: palette
        )

        let gutter = selectionGutter(context.environment)

        // Every cell of every row is coloured the same, so derive its SGR
        // introducer ONCE rather than rebuilding an identical `TextStyle` and
        // re-joining its codes per cell (`ANSIRenderer.render` was 18.1%
        // inclusive of a `tables-scroll` frame, `buildStyleCodes` 6.8%) — and
        // state it once per run of plain cells, not per cell (`TableRowInk`).
        // A ramp that varies ALONG the row cannot have one introducer for the
        // whole row, so that case paints cell by cell instead — through the
        // same walk `Text` uses, so the two cannot disagree about where a
        // colour changes. Every other case, ramp or not, keeps the single
        // introducer this comment is about.
        let bandsAcrossRow = ramp?.variesAcrossRow ?? false
        let cellInk = cellColour(row: row, ramp: ramp, context: context, palette: palette)
        var cellStyle = TextStyle()
        // Opaque on both arms. A banded row's cells take their colour from the ramp
        // rather than from this style, so what is spelled here only reaches the
        // single-introducer arm — but a `TextStyle` carrying a translucent colour into
        // `band` at all is the shape §18.3 warns about, and the answer is the same
        // either way now that both arms claim (§36).
        cellStyle.foregroundColor = cellInk.opaqueSpelling
        // The cells are text: a tier heavier under a bold legibility weight.
        let boldCells = context.environment.legibilityWeight.drawsPlainBold
        if boldCells { cellStyle.isBold = true }
        let cellSequence = bandsAcrossRow ? nil : ANSIRenderer.styleSequence(for: cellStyle)
        var rampSequences: [String?] = []
        var ink = TableRowInk(
            introducer: cellSequence, under: visualState.background, bandsAcrossRow: bandsAcrossRow,
            insideListRow: context.environment.listRowEditRestrictions != nil, bold: boldCells)

        // One buffer for the whole row. The previous form built a `[String]` of
        // styled cells, `joined` them, and concatenated the indicator and the
        // padding — an array plus a fresh String per cell and per join, thrown
        // away immediately. Table rendering was spending **26% of the frame
        // inside the allocator** (`tiny_free_*` / `tiny_malloc_*`), and rows
        // are the bulk of it. Spacing and padding come from the shared
        // `Substring.spaces` run, so neither allocates either.
        let spacing = Substring.spaces(columnSpacing)
        var content = ""
        content.reserveCapacity(rowWidth * 2)
        // The mark is only drawn into a gutter, so only spelled where there is
        // one: a table without a selection, or whose marks are hidden, has none
        // (`selectionGutter`).
        if gutter > 0 {
            ink.appendMark(visualState.indicator, in: visualState.indicatorColor.opaqueSpelling, into: &content)
            content += " "
        }

        let cellCount = min(columns.count, columnWidths.count)
        // Where the cells start, for a ramp that varies along the row: the
        // indicator and the gap after it, or column zero when there is neither.
        var cellColumn = gutter
        for index in 0..<cellCount {
            if index > 0 {
                content.append(contentsOf: spacing)
                cellColumn += columnSpacing
            }
            let column = columns[index]
            let cellWidth = columnWidths[index]
            // Asked for once, by `rowCells(for:count:context:)`, before this
            // loop — so the column's value closure still runs exactly once and
            // in the same order whichever branch below draws it.
            let cellText = cells[index]
            if let ramp, bandsAcrossRow {
                var walked = cellColumn
                PaintRenderer.band(
                    alignText(
                        cellText, width: cellWidth, alignment: column.alignment,
                        truncationMode: column.truncationMode),
                    column: &walked, row: row, style: cellStyle,
                    sampler: ramp, sequences: &rampSequences, into: &content)
            } else {
                ink.open(before: cellText, into: &content)
                appendAligned(
                    cellText, width: cellWidth, alignment: column.alignment,
                    truncationMode: column.truncationMode, into: &content)
                ink.close(after: cellText, into: &content)
            }
            cellColumn += cellWidth
        }
        ink.finish(into: &content)

        // The background is applied to the FINISHED line, so a pulse is one
        // recolouring of it per step rather than one render of the row per step
        // — the same trick the menu row's bar uses. It works only because the
        // row itself paints no background of its own: an inner one would beat
        // the outer paint for the cells it covers.
        /// What this row's line owes, from the one derivation `_ListCore` also calls.
        ///
        /// The cells' rectangle stops at `cellColumn`, which the loop above has walked
        /// to the end of the last column — not at `rowWidth`, because the padding past
        /// it is bare and an ink claim on a cell with no ink of its own lets what is
        /// behind it through.
        func claims(fill: Color?) -> [OpacityRegion] {
            var stated = SelectableRowClaims.claims(
                line: 0, width: rowWidth, cells: gutter..<cellColumn,
                ink: bandsAcrossRow ? nil : cellInk,
                mark: gutter > 0 ? visualState.indicatorColor : nil, fill: fill)
            if let ramp, bandsAcrossRow {
                stated += ramp.alphaClaims(
                    row: row, line: 0, columns: gutter..<cellColumn)
            }
            return stated
        }
        // A row that refuses selection draws faint, under whatever background
        // it wears — as a `List` row does, italic too where faint doesn't show.
        if selectionDisabledRows.contains(row) {
            content = ANSIRenderer.applyPersistentDisabled(content)
        }
        guard case .none = visualState.background else {
            // `cellColumn` IS this line's visible width, so nothing rescans it:
            // the loop above walked it from `gutter` through every spacing and
            // every column, `appendAligned` puts exactly `cellWidth` cells in
            // each, and the mark is one cell by ``RowSelectionIndicator``'s
            // documented invariant (a mark of another width would move the
            // row's content, which is why it has one). A `strippedLength` here
            // was a second walk of the whole assembled row — escapes and all,
            // so the general path rather than the byte one — for every
            // selected, striped or focused row of every frame.
            let fill = visualState.background.claimableFill
            // A still background — a selected row's tint, a stripe — pads the
            // line inside its paint rather than in a copy of the line first.
            let paddedWidth = max(rowWidth, cellColumn)
            guard let paints = visualState.background.framePaints else {
                return (
                    visualState.background.painting(content, padding: rowWidth - cellColumn), paddedWidth,
                    nil, nil, claims(fill: fill))
            }
            content.append(contentsOf: Substring.spaces(rowWidth - cellColumn))
            let frames = paints.map { $0.painting(content) }
            // The pulse's own frames need no spelling and earn no fill claim: both
            // ends of `accentFillPulse` spend a translucent tint's alpha against the
            // page, so every frame states a concrete colour (§29). The INK claim
            // still applies — the run repaints the field, not the glyphs, and
            // `resolvingOpacity` re-blends every frame through it.
            return (
                frames[visualState.background.stepNow], paddedWidth, frames,
                visualState.background.pulseTiming, claims(fill: nil))
        }
        // A bare line, not a one-element array: a table renders every visible
        // row every frame, and the allocator is where its time goes (see the
        // one-SGR-introducer notes above). The multi-line and slot paths do
        // produce several lines, and say so with `RenderedRow`.
        return (content, cellColumn, nil, nil, claims(fill: nil))
    }

    /// A breathing line and every frame of it, at its position among the lines being
    /// assembled, with the frame duration and clock its cycle is laid out on.
    typealias PulseRun = (y: Int, frames: [String], timing: IndicatorCycleTiming)

    /// A row's rendered lines, plus — when its background breathes — every frame
    /// of each line, ready to become an ``AnimatedCellRun`` once the caller
    /// knows where among the content lines it ended up.
    ///
    /// The twin of `_ListCore.RenderedRow`, for the same reason and with the
    /// same contract: `pulseFrames[line][step]`, index-aligned with `lines`, so
    /// whatever clipping the caller applies to one it applies to the other.
    struct RenderedRow {
        var lines: [String]
        var pulseFrames: [[String]]?

        /// The frame duration and clock `pulseFrames` step on: the cycle's, carried
        /// to where the runs are built rather than assumed there.
        var pulseTiming: IndicatorCycleTiming?

        /// The cells this row's lines owe a blend, with `offsetY` an index into
        /// ``lines`` — the same frame `pulseFrames` is indexed in, so whatever
        /// clipping the caller applies to one it applies to all three.
        var claims: [OpacityRegion] = []

        /// What the row's view cells registered, `offsetY` an index into
        /// ``lines`` like the claims', and clipped with them.
        var payload = _TableRowPayload()

        /// This row between section headers' lines: `above` before its own lines
        /// and `below` after them, with `pulseFrames` and `claims` moved past the
        /// lines above. Callers that attach section headers (`_TableCore+SectionHeaders.swift`)
        /// shift `payload` by `above.count` before calling this, so `payload` is
        /// left as given here. A header line draws no background and never breathes.
        ///
        /// Each header line is padded to `width`, the row's: a header draws
        /// its own width (a `Text("Fruits")` six cells), and nothing after
        /// this pads it, so a bar merged in beside the rows was drawn straight
        /// after the header's text, one cell past it, on every header line.
        func within(above: [String], below: [String], width: Int) -> Self {
            guard !above.isEmpty || !below.isEmpty else { return self }
            func padded(_ line: String) -> String {
                let short = width - line.strippedLength
                return short > 0 ? line + String.spaces(short) : line
            }
            var row = self
            row.lines = above.map(padded) + lines + below.map(padded)
            row.pulseFrames = pulseFrames.map {
                Array(repeating: [], count: above.count) + $0 + Array(repeating: [], count: below.count)
            }
            row.claims = claims.map { $0.shifted(byX: 0, y: above.count) }
            return row
        }

        /// This row with its first `count` lines taken off: what a top clip
        /// leaves of it. Everything indexed by line goes with them — the
        /// frames, so `pulseFrames[i]` stays the frames of `lines[i]`, and the
        /// claims and the cells' payload, whose lines taken off the FRONT move
        /// every survivor's index down by as many.
        func droppingFirst(_ count: Int) -> Self {
            guard count > 0 else { return self }
            var row = self
            row.lines.removeFirst(count)
            row.pulseFrames?.removeFirst(count)
            row.claims = claims.compactMap { claim in
                guard claim.offsetY >= count else { return nil }
                return claim.shifted(byX: 0, y: -count)
            }
            row.payload = payload.shifted(byX: 0, y: -count).clipped(toRows: 0..<row.lines.count)
            return row
        }

        /// This row cut to its first `count` lines: what the line budget leaves
        /// of a row leaving the bottom of the viewport.
        func keepingFirst(_ count: Int) -> Self {
            guard lines.count > count else { return self }
            var row = self
            let dropped = lines.count - count
            row.lines.removeLast(dropped)
            row.pulseFrames?.removeLast(dropped)
            row.claims = claims.filter { $0.offsetY < count }
            row.payload = payload.clipped(toRows: 0..<count)
            return row
        }
    }

    /// A multi-line row laid out: each cell's wrapped lines, the row's height
    /// (its tallest cell), and what its view cells registered.
    struct MultiLineRowLayout {
        let cells: [[String]]
        /// The row's whole height: its section headers' lines and its cells'.
        var height: Int
        var payload = _TableRowPayload()
        /// The colour the row's cells asked for with `.listRowBackground(_:)`,
        /// or `nil` for none (``ListRowBackgroundReceiver``).
        var rowBackground: Color?
        /// The lines of the section headers drawn above the row.
        var above: [String] = []
        /// The lines of the section headers drawn below it — the last row's.
        var below: [String] = []

        /// The lines the row's cells take.
        var cellHeight: Int { height - above.count - below.count }
    }

    /// How many frames a row's travel is cut into.
    ///
    /// The flights ask for 30 fps and run for 120 ms (out) and 200 ms (back),
    /// so eight frames is more than either can show — which is the right side
    /// to err on: a frame nobody draws costs one string, and a step nobody
    /// interpolates is a visible jump.
    static var previewMorphSteps: Int { 8 }

    /// One row's picture on its way from the GRID to the HAND: `steps` lines,
    /// the first laid out as the table draws the row and the last as a carried
    /// row is drawn. One step asks for the hand layout alone.
    ///
    /// Not `renderRow`. What makes a grid row as wide as the table is not the
    /// spacing between columns — it is that every cell is padded out to its
    /// layout width, and a `.flexible` column's width is all the room left
    /// over. A row in your hand is not a slice of the grid, so it takes each
    /// value clipped to its column (a pathological value still cannot out-grow
    /// the row it came from) and joins them with two cells, with no padding and
    /// no per-column alignment — there is no column to align within.
    ///
    /// The two layouts place the SAME clipped text and differ only in where.
    /// Interpolating the x of each cell's text between them is the whole
    /// animation — the difference used to happen between two frames, so the
    /// cells appeared to jump.
    ///
    /// Each cell is placed no further left than the end of the one before it,
    /// which cannot bind for any spacing the table allows but costs one
    /// comparison to guarantee — two cells overlapping would corrupt the line
    /// rather than merely look wrong.
    func previewMorphLines(
        item: Value,
        row: Int,
        columnWidths: [Int],
        steps: Int,
        context: RenderContext,
        palette: any Palette
    ) -> [String] {
        // The morph is a transient animation of ONE row, so it takes that row's
        // colour from the ramp and does not band along itself — the cells are
        // sliding, and a colour that moved with them would read as a second
        // animation.
        let foregroundColor = cellColour(
            row: row, ramp: cellRamp(rowWidth: columnWidths.reduce(0, +), context: context),
            context: context, palette: palette)
        let count = min(columns.count, columnWidths.count)
        // The row in the hand keeps whatever gutter the grid gave it, so the
        // grab point — measured from the row line's first cell — still lands in
        // the column it was taken from.
        let gutter = selectionGutter(context.environment)
        let pad = String.spaces(gutter)
        guard count > 0, steps > 0 else { return Array(repeating: pad, count: max(0, steps)) }

        // The picture is of the row's FIRST line, as the hand carries it, and
        // it is a picture: measured, never drawn as live cells.
        let clipped = (0..<count).map {
            let value = cellValue(columns[$0], for: item, width: columnWidths[$0],
                context: Self.probing(context))
            let firstLine =
                value.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
                .first.map(String.init) ?? ""
            return firstLine.truncatedToWidth(columnWidths[$0], mode: columns[$0].truncationMode)
        }
        let widths = clipped.map(\.strippedLength)
        // The cells are text: a tier heavier under a bold legibility weight, as
        // the rows they are a picture of are.
        let bold = context.environment.legibilityWeight.drawsPlainBold

        var gridX: [Int] = []
        var cursor = gutter
        for index in 0..<count {
            gridX.append(
                cursor
                    + columns[index].alignment.childOffset(
                        childWidth: widths[index], in: columnWidths[index]))
            cursor += columnWidths[index] + columnSpacing
        }
        var handX: [Int] = []
        cursor = gutter
        for index in 0..<count {
            handX.append(cursor)
            cursor += widths[index] + Self.previewColumnSpacing
        }

        return (0..<steps).map { (step: Int) -> String in
            // A single step IS the hand layout — that is how `previewRow` asks
            // for the steady picture.
            let phase: Double = steps > 1 ? Double(step) / Double(steps - 1) : 1
            var line = pad
            var column = gutter
            for index in 0..<count {
                let travel: Double = Double(handX[index] - gridX[index]) * phase
                let target = gridX[index] + Int(cells: travel.rounded())
                let start = max(column, target)
                line += String.spaces(start - column)
                line += ANSIRenderer.colorize(clipped[index], foreground: foregroundColor, bold: bold)
                column = start + widths[index]
            }
            return line
        }
    }

    /// Determines indicator symbol, indicator colour, and background for a table row.
    /// Everything a row renderer needs in order to colour its cells: which row
    /// it is, the ramp running down the table, and how wide the row is.
    ///
    /// One value rather than three parameters because they are one question —
    /// "what colour is this row, and where does it change?" — and because the
    /// renderers were already at the limit of what a signature should carry.
    struct RowPaint {
        /// The row's ordinal in `data`.
        let row: Int

        /// The ramp, or `nil` to paint flat. See ``Table/cellRamp(rowWidth:context:)``.
        let ramp: RampSampler?

        /// The row's full width in cells — what the ramp was measured across.
        let width: Int

        // Probe: `Tools/SwiftUIProbes/List pinned headers and row stripes/phase.swift`.
        /// The stripe this row wears, or `nil` for none: the frame's stripe
        /// (`frameStripe(context:palette:)`) on every other row, counting from
        /// the first however far the table has scrolled, so the stripes stay on
        /// their rows.
        ///
        /// The SECOND row and every other after it, the first left plain — the
        /// phase a macOS table draws (measured on macOS 15.8 by sampling each
        /// row's background in an offscreen `NSHostingView`, under `.automatic`,
        /// `.inset` and `.bordered` alike: rows 1, 3 and 5 tinted, 0, 2 and 4 the
        /// base).
        let stripe: Color?

        /// - Parameter frameStripe: What this frame's striped rows wear, or `nil`
        ///   where nothing stripes — see `frameStripe(context:palette:)`.
        /// The colour the row's own cells asked for with `.listRowBackground(_:)`
        /// (``ListRowBackgroundReceiver``), or `nil` for none: known once the
        /// cells have run, so set by ``withBackground(_:)``.
        private(set) var background: Color?

        init(row: Int, ramp: RampSampler?, stripe frameStripe: Color?, width: Int) {
            self.row = row
            self.ramp = ramp
            self.width = width
            self.stripe = row.isMultiple(of: 2) ? nil : frameStripe
        }

        /// This paint with the row's own colour, `background`.
        func withBackground(_ background: Color?) -> Self {
            var painted = self
            painted.background = background
            return painted
        }
    }

    /// The laid-out cells of the rows a multi-line render is about to draw, and the
    /// column widths they were laid into.
    ///
    /// One value rather than two parameters for the reason ``RowPaint`` is one: the
    /// widths and the cells wrapped to them are a single fact — a row's cells and
    /// the widths they were measured against must never come from different frames —
    /// and `composeMultiLineRows` was already at the parameter count a signature
    /// should carry.
    struct MultiLineRowLayouts {
        /// The resolved width of each column, in cells.
        let columnWidths: [Int]

        /// The wrapped cells and height of the row at an index, memoised for the
        /// whole render — see `buildMultiLineContent`.
        let layout: (Int) -> MultiLineRowLayout
    }

    /// The ramp the cells are painted with, or `nil` when the paint is a plain
    /// colour — which is the ordinary case, and the one that keeps a table's
    /// row at a single SGR introducer.
    ///
    /// A table's unit is the ROW: the ramp steps once per row, so row *i* sits
    /// at *i* of `data.count`. Nothing inside a row can disagree with that,
    /// because a table paints its own cells rather than hosting views — which
    /// is what makes the ordinal safe here and not in a `List`, where a row's
    /// content offsets itself by lines. A row that wraps to several lines is
    /// therefore one step of the ramp.
    ///
    /// Built once per frame rather than once per row: the sampler does the
    /// divisions in its initialiser and answers per cell.
    ///
    /// - Parameters:
    ///   - rowWidth: The width the ramp runs across, for a horizontal one.
    ///   - context: The render context.
    /// - Returns: The sampler, or `nil` to paint flat.
    func cellRamp(rowWidth: Int, context: RenderContext) -> RampSampler? {
        guard let paint = context.environment.foregroundStyle else { return nil }
        let extent =
            context.gradientContentFrame(width: rowWidth, height: max(1, data.count))
            ?? GradientFrame(width: rowWidth, height: max(1, data.count))
        return RampSampler(
            paint: paint, extent: extent, depth: ColorDepth.current,
            cellAspect: context.environment.imageCellAspect)
    }

    /// The colour a row's cells take: the ramp's answer at that row, or the
    /// flat foreground. Never asks the ramp when it varies ALONG the row —
    /// that case paints per cell, through ``PaintRenderer/band(_:column:row:style:sampler:sequences:into:)``.
    func cellColour(
        row: Int, ramp: RampSampler?, context: RenderContext, palette: any Palette
    ) -> Color {
        guard let ramp else {
            return context.environment.foregroundStyle?.representative ?? palette.foreground
        }
        return ramp.colour(row: row).resolve(with: palette)
    }

    /// - Parameter rowBackground: The colour the row's cells asked for with
    ///   `.listRowBackground(_:)` (``ListRowBackgroundReceiver``): under the
    ///   selection and the focus, and over the stripe.
    func rowVisualState(
        isFocused: Bool,
        isSelected: Bool,
        rowBackground: Color?,
        stripe: Color?,
        context: RenderContext,
        palette: any Palette
    ) -> (indicator: String, indicatorColor: Color, background: RowBackground) {
        // The glyph is ``RowSelectionIndicator``'s answer, not a fourth copy of
        // the rules: `_ListCore` asks the same thing for the same gutter.
        let indicator = RowSelectionIndicator.forRow(
            isFocused: isFocused, isSelected: isSelected, context: context, palette: palette)
        let background: RowBackground =
            if isFocused && isSelected {
                // The cursor row of a focused table breathes. As a CYCLE, not a
                // live phase: the phase read marks the frame as having consulted
                // the clock, so the whole page was re-rendered on every tick to
                // recolour one row. The caller turns the cycle into
                // ``AnimatedCellRun``s over the row's own lines. Same colour
                // pair as `_ListCore`'s cursor row, from the same place.
                .focusedSelection(in: context, palette: palette)
            } else if isFocused {
                // The cursor on a row the selection does not include breathes too,
                // in the neutral focus wash rather than the accent. A reversal where
                // the wash cannot be measured — the same answer `_ListCore` takes for
                // the same row, from the same place.
                .focused(in: context, palette: palette)
            } else if isSelected && context.environment.unfocusedSelectionVisibility != .hidden {
                // A selected row the cursor is not on: the still tint of the accent a
                // `List` gives it, from the same place, and nothing where that tint
                // cannot be measured (``RowBackground/tint(_:)``) — the ● beside it
                // says it is selected. A table used to draw no fill here, so under
                // `.rowSelectionIndicator(.hidden)` its selected rows showed nothing
                // at all. `unfocusedSelectionVisibility(.hidden)` suppresses it, as it
                // does the List's.
                .tint(palette.selectedRowFill())
            } else if let rowBackground {
                // The row's own colour, from its cells, across the whole row as
                // the stripe is, and in its place.
                .fixed(rowBackground)
            } else if let stripe {
                // Every other row, under `.alternatingRowBackgrounds()` — the
                // tint a striped `List` draws, from the same place
                // (``RowPaint/stripe``).
                .fixed(stripe)
            } else {
                .none
            }
        return (indicator.glyph, indicator.color, background)
    }

    // Decisions A29.
    /// What this frame's striped rows paint behind themselves: the stripe over
    /// the surface the table sits on (``RowBackground/alternatingStripe(palette:over:)``'s
    /// colour), or `nil` where no row stripes — under
    /// `.alternatingRowBackgrounds(.disabled)`, or at a depth that draws none. A
    /// table stripes by default, as a macOS `Table` does under every style
    /// (measured).
    ///
    /// Derived ONCE per frame, by each path that composes rows, and handed to
    /// every row in its ``RowPaint`` and to the row memo's frame key — one
    /// derivation for both, which the key needs, since it has to change
    /// whenever this does. Not per striped row: the derivation reads the
    /// environment and the palette and weighs the stripe's contrast, the same
    /// answer for every row of the frame, and asking it per row was 18 calls a
    /// frame where 1 does on a 35-row table drawn cold. Not at all where
    /// nothing stripes.
    static func frameStripe(context: RenderContext, palette: any Palette) -> Color? {
        guard context.environment.alternatingRowBackgrounds.stripes(byDefault: true) else { return nil }
        return palette.stripeFill(over: context.environment.enclosingSurface)
    }
}
