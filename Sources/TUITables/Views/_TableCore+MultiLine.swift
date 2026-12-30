//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+MultiLine.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Multi-line content (variable row heights)

    /// The render path for a table with multi-line cells. Rows can be taller than
    /// one line, so the visible window, the scroll bounds, focus-reveal, and the
    /// click mapping are all line-aware (driven by per-row heights). The
    /// single-line path (`_TableCore+Populated.swift`) is left completely untouched.
    ///
    /// Marks the rows it can't show with a scrollbar when `showsScrollbar`, "N
    /// more above/below" indicator lines otherwise — the same choice every other
    /// scrollable makes. The bar costs a column instead of a line, so the rows
    /// get the whole content area, and nothing here reserves an indicator line
    /// (which is what lets the table reach its true last screenful).
    func buildMultiLineContent(
        context: RenderContext,
        stateStorage: StateStorage,
        palette: any Palette,
        columnWidths: [Int],
        showsScrollbar: Bool,
        innerWidth: Int
    ) -> (
        lines: [String], runs: [AnimatedCellRun], claims: [OpacityRegion],
        payload: _TableRowPayload, state: PopulatedRenderState
    ) {
        let gutter = selectionGutter(context.environment)
        // The chrome: top border + column header + bottom border, as the
        // style and the header visibility leave them.
        let contentHeight = max(1, context.availableHeight - chromeLines(context.environment))

        // Row heights are answered lazily. The scroll arithmetic below touches only
        // a viewport's worth of rows — the visible window, plus the bottom suffix
        // that fixes the furthest scroll — so a tall table needn't wrap every
        // off-screen row (the optimisation a scrollbar's *absence* permits: nothing
        // exposes the total extent).
        //
        // TWO memos, not one, because the rows fall into two kinds and only one of
        // them is worth remembering the CELLS of. A row that will be DRAWN is laid
        // out once, cells and all, and `composeMultiLineRows` draws from that same
        // answer — it used to call `cellLayout` again, so every visible cell's value
        // String was built twice a frame and hashed into `TextWrapping`'s fit memo
        // twice. A row that is only MEASURED — the bottom suffix `maxScrollOffset`
        // walks, the rows `ScrollExtentEstimator` samples — keeps `rowHeight`'s
        // height-only path, which is the whole reason that function exists: one
        // shared memo carrying cells would retain a `[[String]]` per measured row
        // too, and under ``ScrollExtentPrecision/exact`` (or for any table at or
        // below its 256-row limit) the estimator measures every row — turning an
        // O(1)-cells walk into an O(rows)-cells one.
        //
        // What the split gives up, since this is where the single memo's own note
        // used to claim it: scrolled near the end the window and the suffix overlap,
        // and an overlapping row is now measured height-only by the suffix walk AND
        // laid out by the window walk — a height pass plus a layout per drawn row,
        // which is exactly what it cost before, so nothing is lost there and nothing
        // is saved either. The saving is the whole window at every offset where the
        // two don't overlap. Routing the suffix through `layoutOf` as well would
        // recover the end of the table and pay for it everywhere else, allocating
        // cells for a screenful of rows nothing draws.
        var layoutCache: [Int: MultiLineRowLayout] = [:]
        var heightCache: [Int: Int] = [:]
        /// The lines each section header takes, when there are any.
        let headers = sectionHeaderHeights(columnWidths: columnWidths, context: context)
        /// The focused, selected row, laid out over a raised background once the
        /// focus is known (``raiseBackgroundProminence(handler:tableHasFocus:context:)``)
        /// — before the window walk, which is the first to lay a row out.
        var raisedRow: Int?
        /// The wrapped cells and the height of a row that is about to be drawn.
        func layoutOf(_ index: Int) -> MultiLineRowLayout {
            if let cached = layoutCache[index] { return cached }
            let layout = entryLayout(
                index, columnWidths: columnWidths, raised: index == raisedRow, context: context,
                headers: headers)
            layoutCache[index] = layout
            return layout
        }
        /// The height of a row that may only be measured. The layout memo is asked
        /// first because most callers ask about rows that are IN the window: by the
        /// time the scrollbar's extent estimator and `onScreenRowHeights` run, every
        /// window row is already laid out.
        func heightOf(_ index: Int) -> Int {
            if let cached = layoutCache[index] { return cached.height }
            if let cached = heightCache[index] { return cached }
            let height = entryHeight(index, columnWidths: columnWidths, context: context, headers: headers)
            heightCache[index] = height
            return height
        }

        let persistedFocusID = persistedFocusID(context)
        let (handler, tableHasFocus, newRaisedRow) = prepareMultiLineHandler(
            persistedFocusID: persistedFocusID, contentHeight: contentHeight,
            showsScrollbar: showsScrollbar, stateStorage: stateStorage, context: context, heightOf: heightOf)
        raisedRow = newRaisedRow

        let window = resolveMultiLineWindow(
            handler: handler, contentHeight: contentHeight, context: context, layoutOf: layoutOf)
        let (bar, composed) = composeMultiLineWindow(
            handler: handler, window: window, tableHasFocus: tableHasFocus,
            layout: (columnWidths, headers, innerWidth, contentHeight),
            showsScrollbar: showsScrollbar,
            callbacks: (layoutOf, heightOf),
            render: (context, palette))
        return publishAndBuildMultiLineState(
            window: window, composed: composed, bar: bar, handler: handler,
            persistedFocusID: persistedFocusID,
            geometry: (columnWidths, innerWidth, gutter, showsScrollbar),
            layoutOf: layoutOf, context: context)
    }

    /// Fetches and configures the handler, settles scroll position, binds
    /// selection, engages focus, and decides which row (if any) draws raised.
    private func prepareMultiLineHandler(
        persistedFocusID: String,
        contentHeight: Int,
        showsScrollbar: Bool,
        stateStorage: StateStorage,
        context: RenderContext,
        heightOf: @escaping (Int) -> Int
    ) -> (handler: ItemListHandler<Value.ID>, tableHasFocus: Bool, raisedRow: Int?) {
        // As on the single-line path (`fetchedHandler`): a hovering drag's
        // landing slot is a line nothing left to make room for, so the rows
        // are budgeted the content area minus it and
        // ``ItemListHandler/extent`` gains the row that lets the viewport
        // reach past the last one.
        let handler = fetchedHandler(
            persistedFocusID: persistedFocusID, stateStorage: stateStorage, context: context,
            initialViewportHeight: 1)
        let rowArea = max(1, contentHeight - handler.dropSlotLines)
        // The FULL area, not `rowArea`: `dropSlotLines` is already set above,
        // and every reader inside the handler that has to account for the slot
        // subtracts it itself (``rowLineBudget``). Passing the reduced figure
        // charges for the slot twice — see the twin at the single-line path,
        // which passes `contentHeight` for the same reason.
        handler.contentHeight = contentHeight
        handler.canBeFocused = !isDisabled(in: context)
        syncRowActions(handler, context: context)
        // BEFORE the rows are composed — see the List's twin call site.
        handler.carryReorderTargetThroughAutoScroll()
        // As on the single-line path, in one shared call — see
        // `ItemListHandler.syncFrameInputs`.
        //
        // `reorderFeedback: .live` — multi-line rows reorder live only: a drop
        // slot would have to take part in the line-budget arithmetic below that
        // lets a tall row be partially clipped, and moving the rows themselves
        // needs no slot. Stated in ``Table/onMove(_:)``.
        //
        // `keyboardMoveIsLive: true` — for the same reason. The handler
        // otherwise previews a keyboard move `.dimmed`, at a slot this composer
        // never draws, so Ctrl-R moved nothing visible and parked the cursor on
        // the slot's neighbour.
        //
        // `rowHeight` — the reveal-on-focus arithmetic runs between renders, on
        // key events, and answers heights lazily from this frame's data and
        // column widths: from the rows this frame lays out where it asks
        // about one of them (`heightOf`), which the cursor's row and the one
        // an arrow moves it to mostly are. An arrow asks about both, to
        // scroll within a row taller than the table, and measured afresh
        // each cost a read of every cell in the row.
        handler.syncFrameInputs(
            environment: context.environment, reorderFeedback: .live, keyboardMoveIsLive: true,
            rowHeight: { heightOf($0) })
        handler.idAt = { data[$0].id }
        handler.itemIDs = []
        // `viewportHeight` is set once the window is cut, below. It used to be
        // set HERE to the row count of the tail screenful — an
        // offset-independent number that once calibrated the handler's
        // row-based maxOffset, a job the height walk in `resolvedMaxOffset`
        // has done since `rowHeight` and `contentHeight` are both set on this
        // path — and that made PageDown, Shift+Page and the row-move page step
        // travel by the wrong count wherever the rows at the end are taller or
        // shorter than the rows on screen.
        let furthest = syncIndicatorChrome(
            handler, showsScrollbar: showsScrollbar, rowArea: rowArea,
            contentHeight: contentHeight, context: context, heightOf: heightOf)
        // §1.5, in LINES — not against `viewportHeight`, which on this path is
        // a ROW count (set from the window further down). Resolving against
        // that made `.viewport(minus:)` mean "rows visible − n" lines here
        // while the List twin meant "viewport lines − n"; and being a frame
        // stale, the first blocked tick resolved against a fresh handler's
        // default of 1.
        handler.resolveOverscroll(context: context, contentHeight: contentHeight)
        resolveScrollTo(handler, rows: data, context: context)
        // Clamp, snap off the resting duplicate, apply the anchor — the sequence
        // `_ListCore` and the single-line path below run too, and the render-pass
        // guard that has to wrap it. See `settleScrollPosition`.
        handler.settleScrollPosition(
            measuring: context.isMeasuring, overflowing: furthest > 0,
            drawsTextIndicators: handler.drawsScrollIndicators,
            firstRowHeight: heightOf(0), viewportWidth: context.availableWidth)
        pinPulled(handler)
        handler.reportScrollPosition(rowID: { AnyHashable(data[$0].id) }, context: context)
        bindSelection(handler, context: context)

        // Drawing only — see `RenderContext.indicatesFocus(_:)`. `engageFocus`
        // still runs with the true answer: it publishes the Escape claim and
        // the status bar's Return verb, and sets `isFocusEngaged`, none of
        // which are focus EFFECTS.
        let tableHasFocus = context.indicatesFocus(handler.engageFocus(context: context, focusID: persistedFocusID))
        let raisedRow = raiseBackgroundProminence(handler: handler, tableHasFocus: tableHasFocus, context: context)
        return (handler, tableHasFocus, raisedRow)
    }

    /// Resolves and publishes the visible row window clipped to `contentHeight`.
    private func resolveMultiLineWindow(
        handler: ItemListHandler<Value.ID>,
        contentHeight: Int,
        context: RenderContext,
        layoutOf: (Int) -> MultiLineRowLayout
    ) -> ScrollRowWindow {
        let window = ScrollRowWindow.resolve(
            scrollOffset: handler.scrollOffset, count: data.count,
            contentHeight: contentHeight, topClip: handler.scrollTopClipLines,
            drawsTextIndicators: handler.drawsScrollIndicators,
            alwaysDrawsIndicators: context.environment.alwaysShowsVerticalTextIndicators,
            // `layoutOf`, not `heightOf`: every row this walk asks about is a row it
            // then puts IN the window (the one straddling the budget included — see
            // `ScrollRowWindow.fill`), so laying it out here with its cells is what
            // `composeMultiLineRows` draws instead of laying it out a second time.
            height: { layoutOf($0).height })
        // The window may have absorbed a top clip (or a whole first row) that
        // an indicator would otherwise have announced — the rows are drawn
        // from ITS position, so the mouse mapping must measure from it too.
        publishMultiLineWindow(handler: handler, range: window.range, context: context)
        return window
    }

    /// Builds the scrollbar column (when shown or overlaid) and composes the
    /// visible multi-line rows.
    private func composeMultiLineWindow(
        handler: ItemListHandler<Value.ID>,
        window: ScrollRowWindow,
        tableHasFocus: Bool,
        layout: (columnWidths: [Int], headers: [Int], innerWidth: Int, contentHeight: Int),
        showsScrollbar: Bool,
        callbacks: (layoutOf: (Int) -> MultiLineRowLayout, heightOf: (Int) -> Int),
        render: (context: RenderContext, palette: any Palette)
    ) -> (
        bar: ClaimingColumn,
        composed: (
            lines: [String], runs: [AnimatedCellRun], claims: [OpacityRegion],
            payload: _TableRowPayload, rowsEnd: Int, bars: (overlaid: Int?, beside: Int?)
        )
    ) {
        // The bar is metered in LINES, like the `List`'s over multi-line rows:
        // its extent is the whole wrapped height and its offset the lines
        // above the window. That total is the one thing this path otherwise
        // never needs (see `heightOf`), so it is summed only when a bar is
        // actually drawn — the same discipline `_ListCore.listScrollbarCells`
        // keeps.
        let bar =
            showsScrollbar || handler.overlaysScrollbar
            ? multiLineScrollbarCells(
                window: window, contentHeight: layout.contentHeight,
                height: callbacks.heightOf, handler: handler, columnWidths: layout.columnWidths,
                headers: layout.headers, context: render.context, palette: render.palette)
            : ClaimingColumn()
        let composed = composeMultiLineRows(
            window: window, handler: handler, tableHasFocus: tableHasFocus,
            rows: MultiLineRowLayouts(columnWidths: layout.columnWidths, layout: callbacks.layoutOf),
            innerWidth: layout.innerWidth,
            contentHeight: layout.contentHeight, bar: bar, context: render.context)
        return (bar, composed)
    }

    /// Publishes drawn row bands on render passes and packages the multi-line
    /// render result and state.
    private func publishAndBuildMultiLineState(
        window: ScrollRowWindow,
        composed: (
            lines: [String], runs: [AnimatedCellRun], claims: [OpacityRegion],
            payload: _TableRowPayload, rowsEnd: Int, bars: (overlaid: Int?, beside: Int?)
        ),
        bar: ClaimingColumn,
        handler: ItemListHandler<Value.ID>,
        persistedFocusID: String,
        geometry: (columnWidths: [Int], innerWidth: Int, gutter: Int, showsScrollbar: Bool),
        layoutOf: (Int) -> MultiLineRowLayout,
        context: RenderContext
    ) -> (
        lines: [String], runs: [AnimatedCellRun], claims: [OpacityRegion],
        payload: _TableRowPayload, state: PopulatedRenderState
    ) {
        // ONE answer, named once, for everything that has to agree with what
        // `composeMultiLineRows` just drew — `window.showsAbove` rather than the
        // handler's `hasContentAbove`, which is false for a top clip inside
        // row 0 while the indicator is on screen.
        let indicatorLines = window.reservesAbove ? 1 : 0
        let bands = multiLineRowBands(
            handler: handler,
            parts: onScreenRowParts(window.range, layout: layoutOf, topClip: window.topClip),
            // The row block's DRAWN end, not the content area's. The heights are
            // whole rows below the top clip, and the row straddling the budget is
            // drawn short — `ScrollRowWindow.fill` admits it so the viewport fills
            // exactly — so a band trimmed only at `contentHeight` ran on over the
            // "▼ N more rows below" line: a click there selected the cut row, and
            // with `.onMove` a press grabbed it for a `.live` reorder. A push past
            // the top did the same with the rows' slid-off tail. A ceiling rather
            // than per-row drawn heights, because a cut at the bottom moves no row
            // below it; and the ceiling `_ListCore` (`slidRows.count`) and the
            // single-line path (`lines.count + rowLines.count`) already pass.
            indicatorLines: indicatorLines, lineCount: composed.rowsEnd)
        // Built either way — the render state below carries them, and a measure
        // pass's state is thrown away — but PUBLISHED only by the render, for
        // the reason the gate above gives and one more: publishing runs
        // ``ItemListHandler/retargetForAutoScroll()`` in a `defer`, which for a
        // `.live` reorder calls `onMove` — the APP's data, moved from a measure
        // pass, and moved to wherever the parent's proposal happened to put the
        // rows. Two publishes a frame meant two crossings a tick, so an
        // auto-scrolling drag inside a stack invoked `onMove` about twice as
        // often as it moved a row.
        if !context.isMeasuring { handler.publishRowBands(bands) }
        return (
            lines: composed.lines, runs: composed.runs, claims: composed.claims, payload: composed.payload,
            state: PopulatedRenderState(
                handler: handler, focusID: persistedFocusID, visibleRange: window.range,
                scrollOffsetAbove: indicatorLines, drawnBands: bands,
                hasScrollbar: geometry.showsScrollbar || composed.bars.overlaid != nil,
                overlaidScrollbarColumn: composed.bars.overlaid, besideScrollbarColumn: composed.bars.beside,
                columnWidths: geometry.columnWidths,
                rowContentWidth: tableContentWidth(geometry.columnWidths, within: geometry.innerWidth, gutter: geometry.gutter),
                uniformLineWidth: multiLineUniformWidth(
                    geometry.columnWidths, innerWidth: geometry.innerWidth, window: window,
                    barWidth: bar.isEmpty || handler.overlaysScrollbar ? nil : bar.width, context: context),
                firstCellLines: firstCellLines(window, layout: layoutOf, handler: handler, lineCount: composed.rowsEnd, context: context)
            )
        )
    }

    /// Every line's width where ``composeMultiLineRows`` drew them all one
    /// width, as the single-line path states its own: beside a bar, when the
    /// cells fit the row width, every row is padded to it, a section header's
    /// lines too (`RenderedRow.within(above:below:width:)`), every blank is
    /// that wide, no "N more" line is drawn, and the bar's cells follow.
    /// `nil` otherwise, and each line is measured.
    private func multiLineUniformWidth(
        _ columnWidths: [Int], innerWidth: Int, window: ScrollRowWindow, barWidth: Int?, context: RenderContext
    ) -> Int? {
        guard let barWidth, !window.reservesAbove, !window.reservesBelow else { return nil }
        let cellsWidth = tableContentWidth(
            columnWidths, within: innerWidth, gutter: selectionGutter(context.environment))
        let rowWidth = Self.multiLineRowWidth(
            tableContentWidth: cellsWidth, innerWidth: innerWidth, barWidth: barWidth,
            environment: context.environment)
        return cellsWidth <= rowWidth ? rowWidth + barWidth : nil
    }

    /// The vertical scrollbar cells for a multi-line table — one styled cell per
    /// content line, metered in LINES so the thumb tracks fine wheel steps
    /// through tall rows exactly as the `List`'s does.
    ///
    /// This is the one place that needs the table's TOTAL wrapped height, which
    /// is why it is reached only when a bar is drawn: everything else here works
    /// from a screenful of memoised heights.
    ///
    /// And it doesn't need that total *exactly*. The off-screen rows reach the
    /// screen only as a thumb position and a thumb size, so under the default
    /// ``ScrollExtentPrecision/approximate`` they are sampled rather than
    /// wrapped — the shared ``ScrollExtentEstimator`` does the arithmetic for
    /// both twins, and pins both ends of the travel either way.
    private func multiLineScrollbarCells(
        window: ScrollRowWindow,
        contentHeight: Int,
        height: (Int) -> Int,
        handler: ItemListHandler<Value.ID>,
        columnWidths: [Int],
        headers: [Int],
        context: RenderContext,
        palette: any Palette
    ) -> ClaimingColumn {
        // Everything that shapes a row's wrapped height, so a stale mean
        // cannot outlive the layout that produced it (see `extentProfileCache`)
        // — the section headers' heights too, which are lines of the rows
        // carrying them: a header that changed height and not number left the
        // kept extent stale.
        var hasher = Hasher()
        hasher.combine(data.count)
        hasher.combine(headers)
        hasher.combine(context.environment.scrollExtentPrecision)
        for (column, width) in zip(columns, columnWidths) {
            hasher.combine(width)
            hasher.combine(column.lineLimit)
        }
        let signature = hasher.finalize()
        // Where every row's height is kept, the rows themselves too: an
        // off-screen row that grew moves none of the above. Boxed without
        // copying, and compared by `==`, which an array the table was handed
        // again answers from its buffer; built only on that branch.
        let precision = context.environment.scrollExtentPrecision
        let rows =
            ScrollExtentEstimator.keepsEveryHeight(count: data.count, precision: precision)
            ? Self.rowsSignature(of: data) : nil
        let cachedProfile: ScrollExtentProfile?
        let unchangedRow: ((Int) -> Bool)?
        if let held = handler.extentProfileCache, held.signature == signature {
            if held.rows == rows {
                cachedProfile = held.profile
                unchangedRow = nil
            } else if let oldRows = held.rows, let newRows = rows,
                let eq = oldRows.elementEquality(with: newRows, count: data.count)
            {
                cachedProfile = held.profile
                unchangedRow = eq
            } else {
                cachedProfile = nil
                unchangedRow = nil
            }
        } else {
            cachedProfile = nil
            unchangedRow = nil
        }
        let metrics = ScrollExtentEstimator.lineMetrics(
            visible: window.range, count: data.count, topClip: window.topClip,
            precision: precision,
            cached: cachedProfile, unchangedRow: unchangedRow, height: height)
        if !context.isMeasuring, let profile = metrics.profile {
            handler.extentProfileCache = (signature: signature, rows: rows, profile: profile)
        }
        return ScrollbarRenderer.verticalScrollbar(
            height: contentHeight, extent: metrics.extent, viewport: contentHeight,
            offset: metrics.offset,
            arrows: context.environment.scrollbarArrows,
            proportional: context.environment.scrollbarProportionalThumb,
            colors: .resting(
                in: palette, flash: handler.indicatorFlash.strength(context: context), hoveredCell: handler.liftedBarCell
            ).spelled(context.textSpelling),
            width: context.environment.scrollbarWidth, cornerTriangles: context.environment.cornerTrianglesFillTheCell)
    }

    /// The wrapped lines of each cell of a row plus the row's height (its tallest
    /// cell). Each cell is laid out into its column with `TextWrapping`, so an
    /// embedded newline or an over-long value expands within the column up to the
    /// column's line limit and then clips — the same model `Text` uses.
    ///
    /// A row about to be drawn is laid out under the live context, so its view
    /// cells' controls register here, and what they registered comes back as
    /// the layout's payload (``_TableRowPayload``).
    func cellLayout(
        for item: Value, columnWidths: [Int], context: RenderContext
    ) -> MultiLineRowLayout {
        var cells: [[String]] = []
        cells.reserveCapacity(columns.count)
        var height = 1
        var payload = _TableRowPayload()
        // See `rowCells`: made for the row's first view cell.
        var report: ListRowBackgroundReport?
        var row: RenderContext?
        for (index, (column, width)) in zip(columns, columnWidths).enumerated() {
            let wrapped: [String]
            if case .view = column.cell, !context.isMeasuring {
                let rowReport = report ?? ListRowBackgroundReport()
                report = rowReport
                let buffer = viewCell(column, for: item, width: width, context: context, in: &row, report: rowReport)
                wrapped = Self.cellLines(buffer, limit: column.lineLimit)
                    .split(separator: "\n", omittingEmptySubsequences: false)
                    .prefix(column.lineLimit).map(String.init)
                absorbPayload(
                    of: buffer, column: index, columnWidths: columnWidths, context: context,
                    into: &payload)
            } else {
                wrapped = cellLines(column, for: item, width: width, context: context, in: &row)
            }
            height = max(height, wrapped.count)
            cells.append(wrapped)
        }
        return MultiLineRowLayout(cells: cells, height: height, payload: payload, rowBackground: report?.color)
    }

    /// One cell's lines on a multi-line row: a string wrapped into its column
    /// with `TextWrapping`, or a view's own lines, clipped to the column.
    func cellLines(
        _ column: _TableColumnSpec<Value>, for item: Value, width: Int, context: RenderContext,
        in row: inout RenderContext?
    ) -> [String] {
        // A plain `Text`'s lines go straight to the row: through
        // ``cellValue(_:for:width:context:)`` they were joined into one string
        // only to be split here again, which on table-multiline was most of
        // what that path cost.
        if let text = cascadedTextCell(column, for: item, context: context) {
            context.renderCache?.rowWork.cellValues &+= 1
            return renderedCell(text, column, for: item, width: width, context: context, in: &row)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .prefix(column.lineLimit).map(String.init)
        }
        if case .text(let make) = column.cell {
            context.renderCache?.rowWork.cellValues &+= 1
            let text = make(item, context)
            if let lines = Self.plainLines(
                of: text, in: column, width: width, spelling: context.textSpelling, keepingEscapes: context.environment.textKeepsEscapeSequences)
            {
                return lines
            }
            return renderedCell(text, column, for: item, width: width, context: context, in: &row)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .prefix(column.lineLimit).map(String.init)
        }
        let value = cellValue(column, for: item, width: width, context: context, in: &row)
        guard column.laysOutItsOwnLines else {
            return TextWrapping.fit(
                value, width: max(1, width), maxLines: column.lineLimit,
                mode: column.truncationMode)
        }
        return value.split(separator: "\n", omittingEmptySubsequences: false)
            .prefix(column.lineLimit).map(String.init)
    }
}
