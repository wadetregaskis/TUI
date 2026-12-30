//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+Copy.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Copy

    // TABLE-COPY (items B5 and C4 of the owner's batch for am), 2026-12-09.
    /// Whether this table offers Copy and Copy As: only where
    /// ``View/tableCopyCommands(_:)`` makes them visible, since a SwiftUI table
    /// copies nothing of its own.
    func copies(_ environment: EnvironmentValues) -> Bool {
        environment.tableCopyCommands == .visible
    }

    /// The selected rows' indices, in the order the table shows them.
    func selectedRows(_ handler: ItemListHandler<Value.ID>) -> [Int] {
        data.indices.filter { handler.isSelected(at: $0) }
    }

    /// Copy and Copy As for a menu acting on `rows`: Copy for those rows, and
    /// disabled where there are none; Copy As for those rows, or every row
    /// where there are none. The text is made when an item is chosen.
    func copyMenuItems(rows: [Int], context: RenderContext) -> _TableCopyMenuItems {
        let copyToClipboard = context.environment.copyToClipboard
        return _TableCopyMenuItems(
            copy: rows.isEmpty
                ? nil : { copyToClipboard(copyText(rows: rows, context: context).text(as: .tabSeparated)) },
            copyAs: { format in
                let chosen = rows.isEmpty ? Array(data.indices) : rows
                copyToClipboard(copyText(rows: chosen, context: context).text(as: format))
            })
    }

    /// The Copy key (⌘C, through ``EnvironmentValues/commandKey``) while the
    /// table has the focus: the selected rows as tab-separated text. Declined
    /// with nothing selected, so the key goes on to whatever is around the
    /// table.
    func registerCopyKey(state: PopulatedRenderState, context: RenderContext) {
        guard copies(context.environment), !context.isMeasuring, !isDisabled(in: context) else { return }
        let handler = state.handler
        TransferKeys.register("c", focusIDs: [state.focusID], context: context) { [weak handler] _, clipboard in
            guard let handler else { return false }
            let rows = selectedRows(handler)
            guard !rows.isEmpty else { return false }
            clipboard.write(copyText(rows: rows, context: context).text(as: .tabSeparated))
            return true
        }
    }

    /// The rows at `indices` as Copy puts them: every column the table shows,
    /// in its order, whether or not it is on screen — scrolled out of sight,
    /// or given way in a compact table — each cell's text read as a measure
    /// reads it, so that nothing registers.
    private func copyText(rows indices: [Int], context: RenderContext) -> _TableCopyText {
        let probe = Self.probing(context)
        let width = max(1, context.availableWidth)
        let columns = uncompactedColumns ?? allColumns
        return _TableCopyText(
            columns: columns.map { _TableCopyText.Column(title: $0.title, alignment: $0.alignment) },
            rows: indices.map { index in
                columns.enumerated().map { colIndex, column in
                    copiedCell(
                        of: data[index], rowIndex: index, in: column, isOutlineColumn: colIndex == 0, probe: probe,
                        width: width)
                }
            })
    }

    /// The text a cell's copy holds: in full, not cut to its column. A key
    /// path's value and a `Text`'s words are read as they are shown
    /// (``Text/copiedCharacters(in:)``); a view is drawn at the table's width,
    /// as type select draws one, and gives its lines. A tree's first column
    /// loses the indent and triangle the table puts before its words
    /// (``_TableOutline/prefix(for:)``), as type select's reading does.
    func copiedCell(
        of item: Value, rowIndex: Int, in column: _TableColumnSpec<Value>, isOutlineColumn: Bool,
        probe: RenderContext, width: Int
    ) -> String {
        if isOutlineColumn, let raw = undisclosedFirstColumn {
            switch raw.cell {
            case .string(let extract):
                return Text(verbatim: extract(item)).copiedCharacters(in: probe)
            case .text(let make):
                return make(item, probe).copiedCharacters(in: probe)
            case .view:
                break
            }
        }
        let prefix = isOutlineColumn ? outline?.prefix(atRow: rowIndex) : nil
        var cell: String
        switch column.cell {
        case .string(let extract):
            cell = Text(verbatim: extract(item)).copiedCharacters(in: probe)
        case .text(let make):
            cell = make(item, probe).copiedCharacters(in: probe)
        case .view(let render):
            var row: RenderContext?
            var lines = render(item, cellContext(column, for: item, width: width, context: probe, in: &row)).lines
                .prefix(column.lineLimit).map { Substring($0.stripped) }
            // The tree's prefix starts a view cell's first line, and as many
            // blanks start each line after it.
            if let prefix, let first = lines.first, first.hasPrefix(prefix) {
                let indent = prefix.strippedLength
                lines = lines.enumerated().map { line, text in
                    line == 0
                        ? text.dropFirst(prefix.count) : text.dropFirst(min(indent, text.prefix { $0 == " " }.count))
                }
            }
            return lines.map { line in
                var line = line
                while let last = line.last, last.isWhitespace { line.removeLast() }
                return String(line)
            }.joined(separator: "\n")
        }
        if let prefix, cell.hasPrefix(prefix) { cell.removeFirst(prefix.count) }
        return cell
    }

    /// The table's persisted focus id: the one spelling of it, for every path
    /// that needs the handler (a second prefix would give the table two ids).
    func persistedFocusID(_ context: RenderContext) -> String {
        FocusRegistration.persistFocusID(
            context: context, explicitFocusID: focusID, defaultPrefix: "table",
            propertyIndex: StateIndex.focusID)
    }

    /// The table's persistent ``ItemListHandler``, made on first use, with
    /// what both composers tell it first: the rows as they are now, the lines
    /// a landing slot takes, and the rows walking home.
    ///
    /// Shared by the single-line path (``resolveHandler(persistedFocusID:stateStorage:context:contentHeight:overflows:showsScrollbar:)``)
    /// and the multi-line one (`buildMultiLineContent`): a table whose columns
    /// change `lineLimit` moves between the two with this one handler, so what
    /// one path set here and the other did not would be stale on the next
    /// frame. What follows differs by path, and stays with each.
    ///
    /// - Parameter initialViewportHeight: The viewport a NEW handler is made
    ///   with, which each path replaces before the frame is done.
    func fetchedHandler(
        persistedFocusID: String, stateStorage: StateStorage, context: RenderContext, initialViewportHeight: Int
    ) -> ItemListHandler<Value.ID> {
        let handlerKey = StateStorage.StateKey(
            identity: context.identity, propertyIndex: StateIndex.handler)
        let handlerBox: StateBox<ItemListHandler<Value.ID>> = stateStorage.storage(
            for: handlerKey,
            default: ItemListHandler(
                focusID: persistedFocusID, itemCount: data.count, viewportHeight: initialViewportHeight,
                selectionMode: selectionMode, canBeFocused: !isDisabled(in: context)))
        let handler = handlerBox.value
        refresh(handler, context: context)
        // A drag from elsewhere draws its landing slot as an extra line —
        // nothing left this table to make room for it. `Table` has no
        // same-table case to exclude: its rows are built from `data`, so they
        // cannot be `.draggable`.
        // A landing slot occupies a line whoever opened it. A drag of this
        // control's OWN rows pays for it with the lines those rows gave up —
        // but only while those rows are still in the window, which is the
        // question ``ItemListHandler/reorderSlotNeedsALine`` answers.
        handler.dropSlotLines = handler.externalDropSlot != nil
            ? handler.externalDropSlotLines : handler.reorderSlotNeedsALine ? 1 : 0
        handler.syncReturningRows(with: context.environment.dragAndDropSession)
        return handler
    }

    /// Fetches (or creates) the persistent ``ItemListHandler``
    /// and syncs its per-frame inputs.
    /// - Parameter overflows: Whether the rows overflow `contentHeight`, given
    ///   the extra lines they must share it with — 1 while a hovering drag is
    ///   drawing a landing slot, 0 otherwise. A closure rather than a `Bool`
    ///   because the answer depends on ``ItemListHandler/dropSlotLines``,
    ///   which is a question about the handler this call is still resolving.
    /// - Returns: The handler and the overflow answer, which the caller needs
    ///   for its indicator reservation and cannot compute itself.
    func resolveHandler(
        persistedFocusID: String,
        stateStorage: StateStorage,
        context: RenderContext,
        contentHeight: Int,
        overflows: (Int) -> Bool,
        showsScrollbar: Bool = false
    ) -> (handler: ItemListHandler<Value.ID>, overflowing: Bool) {
        // Provisional, the viewport a new handler is made with: replaced below
        // once the overflow answer exists, and again by the caller once the
        // offset is known.
        let handler = fetchedHandler(
            persistedFocusID: persistedFocusID, stateStorage: stateStorage, context: context,
            initialViewportHeight: contentHeight)
        let overflowing = overflows(handler.dropSlotLines)
        // Clamp against the largest possible visible-row count (one
        // indicator, at an end); the exact viewport is finalised by
        // the caller once the offset is known.
        //
        // ROWS, like the exact one — minus the landing slot's line, which the
        // content height still contains. Without that subtraction the two
        // writes to `viewportHeight` mean different things (this one an entry
        // capacity, `reserveIndicatorLines`' a row count) and the bound taken
        // from this one is a row too TIGHT: `clampScrollOffset` then ejected
        // the offset auto-scroll had just reached, every frame, and the drag
        // stopped one row short of the end for ever.
        let provisionalViewport =
            max(1, (overflowing ? contentHeight - 1 : contentHeight)
                - handler.dropSlotLines)
        handler.contentHeight = contentHeight
        // A scrollbar reserves no indicator line, so the focus-reveal / offset
        // arithmetic must claim the full content height (matches the List path).
        handler.showsScrollbar = showsScrollbar
        // …and neither does a table whose indicators are hidden. The bar path
        // passes `showsScrollbar: true` and composes its own rows, so this is
        // the "N more" answer for both.
        let drawsText =
            pulledOffset == nil && drawsTextIndicators(showsScrollbar, context, contentHeight: contentHeight)
        // `.visible` asks for the affordance, not for a hint that appears when it
        // has something to say — so the overflow test does not gate it.
        handler.alwaysReservesIndicatorLines =
            drawsText && !showsScrollbar
            && context.environment.alwaysShowsVerticalTextIndicators
        handler.drawsScrollIndicators =
            drawsText && (overflowing || handler.alwaysReservesIndicatorLines)
        // Provisional, and RENDER-ONLY for the reason `reserveIndicatorLines`
        // spells out: a measure pass is handed a height the frame may not get,
        // and this value outlives the pass that wrote it.
        if !context.isMeasuring { handler.viewportHeight = provisionalViewport }
        handler.canBeFocused = !isDisabled(in: context)
        syncRowActions(handler, context: context)
        // BEFORE the rows are composed — see the List's twin call site.
        handler.carryReorderTargetThroughAutoScroll()
        // Everything the handler's EVENTS will read out of the environment, in
        // one shared call — see `ItemListHandler.syncFrameInputs`, which exists
        // because this block used to be hand-copied here, in
        // `buildMultiLineContent` and in `_ListCore`, and a capture added to one
        // of the three was silently dead on the other two.
        //
        // `rowHeight: nil` — uniform single-line rows, so the scroll arithmetic
        // counts rows and the granularity is moot (it is still captured, and any
        // stale clip zeroed below, in case a table's rows switch between this
        // path and the multi-line one across frames).
        //
        // `keyboardMoveIsLive: false` — this path's composer DOES draw a reorder
        // slot, so the faint copy at it is the preview. Stated rather than left
        // alone because the handler persists at one identity: a table whose
        // columns stop reporting `lineLimit > 1` arrives here still carrying the
        // other path's `true`.
        handler.syncFrameInputs(
            environment: context.environment,
            reorderFeedback: context.environment.rowReorderFeedback,
            keyboardMoveIsLive: false,
            rowHeight: nil)
        handler.resolveOverscroll(context: context, contentHeight: contentHeight)
        // Resolve row ids lazily: the selection handler only ever asks for the
        // visible window + the focused row (O(1) each via `data[index].id`), so
        // materialising a full id array here was O(total) waste — and `_TableCore`
        // is render-to-measure, so it ran in *both* the measure and render passes
        // every frame (~30% of the 20k-row frame). All Table rows are content, so
        // an empty `selectableIndices` already means "all selectable". Mirrors the
        // windowed List path (_ListCore.resolvePopulatedHandler).
        handler.idAt = { data[$0].id }
        handler.itemIDs = []
        resolveScrollTo(handler, rows: data, context: context)
        // As the multi-line path — see `settleScrollPosition`. Rows here are one
        // line each, so the snap's line-granularity exception can never apply.
        handler.settleScrollPosition(
            measuring: context.isMeasuring, overflowing: overflowing,
            drawsTextIndicators: handler.drawsScrollIndicators,
            firstRowHeight: 1, viewportWidth: context.availableWidth)
        pinPulled(handler)
        handler.reportScrollPosition(rowID: { AnyHashable(data[$0].id) }, context: context)
        bindSelection(handler, context: context)
        // Drawn over the rows for the pointer, the indicators reserve nothing
        // above: only the drawing learns of them.
        handler.resolveOverlaidIndicators(
            overflowing: overflowing, contentHeight: contentHeight, environment: context.environment,
            horizontalOverflow: horizontalWindow.map { _ in true })
        return (handler, overflowing)
    }

    /// Hands the handler the selection it writes, and a collapsed split's way
    /// to its next column where the table is in the column on top of one — the
    /// same on both of the table's paths.
    func bindSelection(_ handler: ItemListHandler<Value.ID>, context: RenderContext) {
        // A table rebuilt at the same identity from the selectionless
        // initializer to a `Set` one keeps its handler (hunt item LISTS-3).
        handler.adoptSelectionMode(selectionMode)
        handler.singleSelection = singleSelection
        handler.multiSelection = multiSelection
        handler.compactColumnAdvance = context.environment.compactColumnAdvance
        handler.rowForwardAction = context.environment.listRowForwardAction
        // Once the binding and the rows' ids are this frame's.
        if !context.isMeasuring { handler.followWrittenSelection() }
    }

    /// `ScrollViewProxy.scrollTo` reaching the table, as it reaches a `List`:
    /// the handler registered each render with the reader around it, and the
    /// request it parks placed against this frame's rows, found by their ids,
    /// before the offset settles.
    func resolveScrollTo(_ handler: ItemListHandler<Value.ID>, rows: [Value], context: RenderContext) {
        // Not a pulled table's: the scroll view around it finds the row, and
        // hands the table the seek with its request.
        guard !context.isMeasuring, pulledOffset == nil else { return }
        context.environment.scrollToRegistry?.register(
            handler: handler, identity: context.identity, renderCache: context.renderCache)
        // A glide in flight, then the request, then a bound position — each
        // gliding when made inside an animation, as a `List`'s.
        handler.resolveScrollRequests(
            rowIndex: { rowIndex(of: $0, in: rows, handler: handler) },
            rowKey: { rows.indices.contains($0) ? identityKey(rows[$0].id) : nil }, context: context)
    }

    // tablo's report: ~1.1 s a `scrollTo` at a million rows (debug).
    /// The first of `rows` a scroll request names. Where the request was made
    /// with an id of the rows' own id type, the ids are resolved via
    /// ``ItemListHandler/findRowIndex(of:count:idAt:)`` (O(1) cached/integer
    /// probes, O(log n) binary search for monotonic `Comparable` ids, linear
    /// fallback); otherwise each row's key is compared with the request's.
    func rowIndex(
        of request: ScrollToRequest, in rows: [Value], handler: ItemListHandler<Value.ID>? = nil
    ) -> Int? {
        if let wanted = request.id?.value.base, type(of: wanted) == Value.ID.self, let id = wanted as? Value.ID {
            if let handler {
                return handler.findRowIndex(of: id, count: rows.count) { rows[$0].id }
            }
            return ItemListHandler<Value.ID>.findRowIndex(of: id, count: rows.count) { rows[$0].id }
        }
        return rows.firstIndex { identityKey($0.id) == request.key }
    }

    /// The table's content width: the selection gutter plus the columns and their
    /// spacing, clamped to the interior. Focused-row backgrounds and indicators are
    /// padded to *this*, not the full interior, so every line is the same width and
    /// the table neither jumps wider on focus nor centres its header over a lone
    /// full-width row. A `.flexible` column already fills the interior, so there the
    /// two widths coincide and nothing changes.
    func tableContentWidth(
        _ columnWidths: [Int], within innerWidth: Int, gutter: Int
    ) -> Int {
        let spacing = columnSpacing * max(0, columnWidths.count - 1)
        return min(innerWidth, gutter + columnWidths.reduce(0, +) + spacing)
    }

    /// Reserves a line for each scroll indicator actually present at this
    /// offset so the rows plus indicators fill the content area exactly — no
    /// wasted blank line at the ends (which used to push the "N more below"
    /// indicator one row too high), no overflow in the middle. Mirrors
    /// _ListCore. Shared by the render pass and the analytic measure (both
    /// must agree on which indicators show).
    @discardableResult
    func reserveIndicatorLines(
        handler: ItemListHandler<Value.ID>, contentHeight: Int, context: RenderContext
    ) -> (viewport: Int, origin: Int, above: Bool, below: Bool) {
        // Nothing is set aside when the "N more" lines are not what this table
        // draws — hidden indicators cost nothing, and the bar path never calls
        // this at all.
        // The shared rule, at uniform height — the same one the multi-line path
        // and `_ListCore` ask, which is what stops the three drifting. Every row
        // is one line here, so what it works out in lines this path reads as a
        // count. It absorbs the top clip too (at offset 1 a "▲ 1 more" line would
        // hide exactly the one row it stands for, so the window draws from row 0
        // instead — the resting settle normally snaps 1 → 0 before render, but
        // deliberately not while steering, which is when offset 1 survives here).
        let window = ScrollRowWindow.resolve(
            scrollOffset: handler.scrollOffset, count: data.count,
            contentHeight: contentHeight, topClip: 0,
            drawsTextIndicators: handler.drawsScrollIndicators,
            alwaysDrawsIndicators: context.environment.alwaysShowsVerticalTextIndicators,
            height: { _ in 1 })
        let origin = window.range.lowerBound
        let viewport = max(1, window.range.count)
        // A MEASURE pass must not publish either of these. It is offered a
        // different height than the frame is finally drawn into — the analytic
        // path measures at the full row area while the render subtracts the
        // landing slot's line — so a measure that wrote `viewportHeight` left
        // the NEXT render's `clampScrollOffset` (which asks `maxOffset`, which
        // asks the viewport) working from a viewport belonging to another
        // proposal. Symptom: auto-scroll advanced a row per tick and the very
        // next frame pulled it straight back, so a drag stopped one row short
        // of the end for ever. It is the measure-side-effect class, and it was
        // invisible until the borrowed slot line made the two viewports differ.
        if !context.isMeasuring {
            handler.viewportHeight = viewport
            // Published for the same reason the scrollbar path does — and the
            // indicators and the row window below count from it.
            handler.drawnOffset = origin
        }
        // Which lines the viewport gave up is RETURNED, not published: the
        // composer needs the answer for THIS pass, and the handler is the wrong
        // place to keep it. Latched there it had two failure modes, and both
        // shipped. A measure pass does not publish (see above), so the composer
        // read `(false, false)` and drew no indicator lines — a table measured
        // two lines shorter than it drew, and a container that believed the
        // measurement gave it a viewport two lines too short. And a frame that
        // skips the reservation entirely — the table stopped overflowing, and
        // `scrollOffset` did not change, so its didSet did not clear the latch —
        // read the PREVIOUS frame's answer and drew "▼ 0 more rows below" under
        // a table with nothing below it.
        return (viewport, origin, window.reservesAbove, window.reservesBelow)
    }

    /// The interaction state of a table with no rows: a real handler (its
    /// `itemCount` freshly zeroed, so the count from its last populated frame
    /// cannot leak into a later index), an empty visible range, no rows.
    ///
    /// It registers focus exactly as the populated path does — an empty table is
    /// still a Tab stop, and an enclosing `ScrollView` still has to be able to
    /// find it to reveal it.
    func emptyRenderState(
        context: RenderContext,
        stateStorage: StateStorage,
        contentHeight: Int
    ) -> PopulatedRenderState {
        let persistedFocusID = persistedFocusID(context)
        let (handler, _) = resolveHandler(
            persistedFocusID: persistedFocusID,
            stateStorage: stateStorage,
            context: context,
            contentHeight: contentHeight,
            overflows: { _ in false }
        )
        // The empty path used to be the one that forgot `isFocusEngaged`, so an
        // emptied table kept whatever its last populated frame left. It cannot
        // now: the four statements are one call.
        handler.engageFocus(context: context, focusID: persistedFocusID)
        // Clears the bands the last populated frame left behind, so nothing
        // hit-tests against rows that are no longer drawn.
        handler.publishRowBands([])
        return PopulatedRenderState(
            handler: handler,
            focusID: persistedFocusID,
            visibleRange: 0..<0,
            scrollOffsetAbove: 0,
            drawnBands: []
        )
    }

    /// Stitches scroll indicators around the visible data rows.
    func composeRowLines(
        handler: ItemListHandler<Value.ID>,
        tableHasFocus: Bool,
        /// Which indicator lines this pass's window set aside — see
        /// `reserveIndicatorLines`, which is the only thing that can answer it.
        indicators: (above: Bool, below: Bool),
        columnWidths: [Int],
        innerWidth: Int,
        context: RenderContext,
        palette: any Palette
    ) -> (
        lines: [String], rowLines: [String], runs: [AnimatedCellRun],
        claims: [OpacityRegion], payload: _TableRowPayload,
        bands: [ItemListHandler<Value.ID>.DrawnBand]
    ) {
        let gutter = selectionGutter(context.environment)
        let contentWidth = tableContentWidth(columnWidths, within: innerWidth, gutter: gutter)
        // Resolve the emphasis ONLY when an indicator will actually be drawn:
        // resolving consults the cursor clock, and that read is what tells the
        // demand-driven loop the frame consumed it. Asking before knowing
        // whether anything will be painted re-renders the whole page ~20 times
        // a second to draw nothing. Same class as the Stepper's ungated
        // `pulsePhase` read (8ebc3385).
        // …and only when they are this table's indicator at all: hidden ones
        // draw nothing, and the bar has its own compose path.
        let drawnAbove = handler.drawnOffset
        let drawnBelow = max(0, handler.itemCount - handler.drawnVisibleRange.upperBound)

        let indicatorCycle =
            indicators.above || indicators.below
            ? ScrollIndicatorLine.cycle(isFocused: tableHasFocus, context: context) : nil
        // A flash (`scrollIndicatorsFlash`), asked only when a line is drawn.
        let indicatorFlash =
            indicators.above || indicators.below ? handler.indicatorFlash.strength(context: context) : nil
        let numberLocale = context.environment.locale
        let indicatorSurface = context.environment.enclosingSurface
        // The "N more" indicators are chrome — they describe where the content
        // sits — so the rows are collected separately and only they slide (§1.5).
        var lines: [String] = []
        var rowLines: [String] = []
        /// The indicators' own runs, at the assembled lines they were appended
        /// to — the rows slide past them, so those positions are final.
        var chromeRuns: [AnimatedCellRun] = []
        // Opacity as composition §53: the text scroll indicators claim what they paint.
        /// …and their claims, placed the same way.
        var chromeClaims: [OpacityRegion] = []
        if indicators.above {
            let indicator = ScrollIndicatorLine.render(
                direction: .up, count: drawnAbove, unit: .rows, width: contentWidth,
                palette: palette, cycle: indicatorCycle, flash: indicatorFlash, over: indicatorSurface,
                locale: numberLocale)
            appendIndicator(indicator, to: &lines, runs: &chromeRuns, claims: &chromeClaims)
        }
        let visibleRange = handler.drawnVisibleRange
        // A reorder drag takes the dragged row out and opens a slot where it
        // would land, so what is DRAWN is the order a drop would produce. The
        // sequence (and the arithmetic behind it) is the handler's, shared with
        // `List`; outside a drag it is just the visible range.
        let drawn = handler.reorderDrawnRows(visibleRange)
        // Heights, not entries, drive the bands: the slot stands for every row
        // in hand, so a multi-row drag opens a gap several lines tall and the
        // rows after it are no longer one line per entry.
        var drawnHeights: [(entry: ItemListHandler<Value.ID>.DrawnRow, height: Int)] = []
        /// The breathing rows' lines and every frame of each, at their position
        /// among `rowLines` — see `collect`.
        var pulseRuns: [PulseRun] = []
        var rowOpacity: [OpacityRegion] = []
        /// The rows' cell payloads, at their position among `rowLines`.
        var rowPayload = _TableRowPayload()
        // One sampler for the frame — see the twin in the single-line path.
        let rowRamp = cellRamp(rowWidth: contentWidth, context: context)
        let rowStripe = Self.frameStripe(context: context, palette: palette)
        beginRowMemo(
            handler: handler, columnWidths: columnWidths,
            gutter: selectionGutter(context.environment), rowWidth: contentWidth,
            stripe: rowStripe, context: context, palette: palette)
        for entry in drawn {
            switch entry {
            case .row(let rowIndex):
                let row = renderRow(
                    item: data[rowIndex],
                    paint: RowPaint(row: rowIndex, ramp: rowRamp, stripe: rowStripe, width: contentWidth),
                    columnWidths: columnWidths,
                    isFocused: handler.isCursorRow(rowIndex) && tableHasFocus,
                    isSelected: handler.drawsSelected(at: rowIndex),
                    isReturningHome: handler.returningRows.contains(rowIndex),
                    context: context,
                    palette: palette,
                    memo: handler
                )
                if !row.payload.isEmpty {
                    rowPayload.append(row.payload.shifted(byX: 0, y: rowLines.count))
                }
                collect(
                    line: row.line, frames: row.pulseFrames, timing: row.pulseTiming, claims: row.claims,
                    into: &rowLines, runs: &pulseRuns, claims: &rowOpacity)
                drawnHeights.append((entry, 1))
            case .slot:
                let slot = reorderSlotLines(
                    handler: handler, columnWidths: columnWidths, rowWidth: contentWidth,
                    context: context, palette: palette)
                collect(slot, into: &rowLines, runs: &pulseRuns, claims: &rowOpacity)
                drawnHeights.append((entry, slot.lines.count))
            }
        }
        // A drag never changes how much is on screen, so an overrun is clipped —
        // but never the SLOT. It overruns when rows in hand have scrolled out of
        // the visible range, and when the slot is the last entry (the "move to
        // the end" destination) the tail IS the slot: clipping it took away the
        // only thing on screen saying where the rows would land, which reads as
        // the selection falling off the bottom of the table.
        // Negated excursion for the same reason as the scrollbar path above:
        // bands must travel WITH the slid rows, not mirror them.
        // Rows PLUS the line the slot borrowed (``dropSlotLines``). Clipping
        // to the row count alone dropped a real row instead: the slot is
        // deliberately never the thing clipped, so the overrun came out of the
        // rows — a full table showed the slot and the indicator and no rows at
        // all, while the reserve arithmetic said one should be visible.
        let drawnBudget = visibleRange.count + handler.dropSlotLines
        let slide =
            clipOverrun(&rowLines, to: drawnBudget, drawn: drawnHeights)
            - handler.overscrollState.excursion
        // …and a SHORTFALL is filled, for the same reason the overrun is
        // clipped: a drag never changes how much is on screen. `.cursor` drops
        // its gap the moment the pointer leaves the rows while the rows it is
        // carrying stay out of the drawing, so those frames are a line short —
        // and a table that is one line shorter is a table whose bottom border
        // has stepped up over the last row, which is then not where the user is
        // aiming at it. Dragging below the last row and back onto it therefore
        // released onto the BORDER, and `.cursor` reads a release off the rows
        // as a cancel: the row flew home and the reorder was silently lost.
        // Outside a drag the rows are one line each and this adds nothing.
        // (The scrollbar path fills to its own `contentHeight` already.)
        while rowLines.count < drawnBudget {
            rowLines.append(String.spaces(max(0, contentWidth)))
        }
        let bands = publishRowBands(
            handler: handler, drawn: drawnHeights, slide: slide,
            // Whatever chrome is already in `lines` — which at this point is
            // the "N more above" indicator and nothing else, since the rows go
            // in on the next statement and the "below" indicator after them.
            // Counted rather than re-derived from a predicate so it cannot
            // disagree with what was drawn.
            indicatorLines: lines.count, lineCount: lines.count + rowLines.count)
        // The rows start below whatever "N more above" indicator is already in
        // `lines`; their runs take the same slide the bands just did.
        let rowsTop = lines.count
        lines.append(contentsOf: handler.overscrollState.slid(
            rowLines, blank: String.spaces(max(0, contentWidth))))
        let runs = rowRuns(
            pulseRuns, slide: slide, topOffset: rowsTop, lineCount: rowsTop + rowLines.count)
        let claims = rowClaims(
            rowOpacity, slide: slide, topOffset: rowsTop, lineCount: rowsTop + rowLines.count)
        let payload = rowPayloads(
            rowPayload, slide: slide, topOffset: rowsTop, lineCount: rowsTop + rowLines.count)
        if indicators.below {
            let indicator = ScrollIndicatorLine.render(
                direction: .down, count: drawnBelow, unit: .rows, width: contentWidth,
                palette: palette, cycle: indicatorCycle, flash: indicatorFlash, over: indicatorSurface,
                locale: numberLocale)
            appendIndicator(indicator, to: &lines, runs: &chromeRuns, claims: &chromeClaims)
        }
        // The row lines are handed back separately for a `.cursor` drag's
        // floating preview; the press frame is drawn in plain data order, so
        // indexing them by `visibleRange` offset is exact.
        return (
            lines, handler.onMove == nil ? [] : rowLines, runs + chromeRuns, claims + chromeClaims,
            payload, bands)
    }
}
