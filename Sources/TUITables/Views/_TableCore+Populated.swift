//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+Populated.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Populated content

    /// Renders the populated data rows + scroll indicators and
    /// captures the state the mouse handler needs.
    func buildPopulatedContent(
        context: RenderContext,
        stateStorage: StateStorage,
        palette: any Palette,
        columnWidths: [Int],
        showsScrollbar: Bool = false,
        innerWidth: Int
    ) -> (
        lines: [String], runs: [AnimatedCellRun], claims: [OpacityRegion],
        payload: _TableRowPayload, state: PopulatedRenderState
    ) {
        // Multi-line cells (any column with a line limit above 1) take a separate,
        // height-aware layout path. Single-line tables keep the original
        // row-per-line path below completely untouched.
        if usesMultiLineLayout {
            return buildMultiLineContent(
                context: context, stateStorage: stateStorage, palette: palette,
                columnWidths: columnWidths, showsScrollbar: showsScrollbar,
                innerWidth: innerWidth)
        }

        // The fixed chrome is 3 lines: the top border, the bottom
        // border, and the column-header line — less the header under
        // `tableColumnHeaders(.hidden)`, and the borders under
        // `.tableStyle(.inset)`. What's left is the scrollable content
        // area, shared between the visible rows and whichever scroll
        // indicators are present.
        let availableHeight = context.availableHeight
        let chromeRows = chromeLines(context.environment)
        let contentHeight = max(1, availableHeight - chromeRows)

        let persistedFocusID = persistedFocusID(context)
        let (handler, overflowing) = resolveHandler(
            persistedFocusID: persistedFocusID,
            stateStorage: stateStorage,
            context: context,
            contentHeight: contentHeight,
            overflows: { data.count + $0 > contentHeight }
        )
        // Drawing only — see `RenderContext.indicatesFocus(_:)`. `engageFocus`
        // still runs with the true answer: it publishes the Escape claim and
        // the status bar's Return verb, and sets `isFocusEngaged`, none of
        // which are focus EFFECTS.
        let tableHasFocus = context.indicatesFocus(
            handler.engageFocus(context: context, focusID: persistedFocusID))
        raiseBackgroundProminence(handler: handler, tableHasFocus: tableHasFocus, context: context)

        // Also when nothing overflows but `.scrollIndicators(.visible)` asked for
        // the lines anyway: they come out of the rows' budget there too, and this
        // is what publishes that. Skipped only where no line is spent at all.
        // `(false, false)` when the branch is not taken, which is the whole of
        // what "this frame reserved nothing" means — and it is stated here rather
        // than left to whatever a previous frame published.
        var drawnIndicators = (above: false, below: false)
        if overflowing || handler.alwaysReservesIndicatorLines {
            // The landing slot is drawn among the rows and takes one of their
            // lines, so the rows are budgeted the content area minus it.
            let reserved = reserveIndicatorLines(
                handler: handler,
                contentHeight: contentHeight - handler.dropSlotLines,
                context: context)
            drawnIndicators = (reserved.above, reserved.below)
        }

        let composed = composeRowLines(
            handler: handler,
            tableHasFocus: tableHasFocus,
            indicators: drawnIndicators,
            columnWidths: columnWidths,
            innerWidth: innerWidth,
            context: context,
            palette: palette
        )
        // Over the rows, for the pointer (`Table+OverlaidIndicators.swift`).
        var drawn = _TableDrawnRows(
            lines: composed.lines, runs: composed.runs, claims: composed.claims, payload: composed.payload)
        let overlaidBar = handler.overlayIndicators(
            on: &drawn,
            width: tableContentWidth(columnWidths, within: innerWidth, gutter: selectionGutter(context.environment)),
            hidden: (handler.drawnOffset, max(0, handler.itemCount - handler.drawnVisibleRange.upperBound)),
            isFocused: tableHasFocus, context: context
        ) { singleLineScrollbarCells(handler: handler, offset: handler.drawnOffset, contentHeight: contentHeight, context: context) }

        return (
            lines: drawn.lines,
            runs: drawn.runs,
            claims: drawn.claims,
            payload: drawn.payload,
            state: PopulatedRenderState(
                handler: handler,
                focusID: persistedFocusID,
                // As DRAWN — the origin after the single-line absorb — so the
                // click map subscripts the rows actually on screen.
                visibleRange: handler.drawnVisibleRange,
                // Same predicate as the click map above and as the drawing
                // condition, rather than `hasContentAbove` alone — the
                // multi-line twin already spells it out. Its consumer is the
                // ScrollView cursor-follow marker, which was aiming one line
                // low in the same configuration.
                scrollOffsetAbove: drawnIndicators.above ? 1 : 0,
                drawnBands: composed.bands,
                hasScrollbar: overlaidBar != nil,
                overlaidScrollbarColumn: overlaidBar,
                columnWidths: columnWidths,
                rowContentWidth: innerWidth
            )
        )
    }

    // MARK: - Scrollbar content (single-line)

    /// Pads a single-line scrollbar row to `contentInnerWidth`, tracking the widest drawn row.
    /// When `knownWidth` is supplied, skips re-measuring `line.strippedLength` (checked in memo-verify mode).
    @inline(__always)
    private static func padScrollbarRow(
        _ line: String, knownWidth: Int? = nil, contentInnerWidth: Int, widest: inout Int
    ) -> String {
        let width: Int
        if let knownWidth {
            if RenderCache.verifiesRenderMemo {
                assert(
                    line.strippedLength == knownWidth,
                    "Table row visibleWidth \(knownWidth) != strippedLength \(line.strippedLength)")
            }
            width = knownWidth
        } else {
            width = line.strippedLength
        }
        widest = max(widest, width)
        let short = contentInnerWidth - width
        return short > 0 ? line + String.spaces(short) : line
    }

    /// The render path for a single-line table that shows a scrollbar. The bar
    /// supersedes the "N more" text indicators, so the whole row area is the
    /// viewport (no indicator reservation); each visible row is built one column
    /// narrower and the styled scrollbar cell is appended to its right, with the
    /// area below the last row left blank behind the bar.
    func buildScrollbarContent(
        context: RenderContext,
        stateStorage: StateStorage,
        palette: any Palette,
        columnWidths: [Int],
        contentInnerWidth: Int
    ) -> (
        lines: [String], runs: [AnimatedCellRun], claims: [OpacityRegion],
        payload: _TableRowPayload, state: PopulatedRenderState
    ) {
        let contentHeight = max(1, context.availableHeight - chromeLines(context.environment))
        let persistedFocusID = persistedFocusID(context)
        let (handler, _) = resolveHandler(
            persistedFocusID: persistedFocusID, stateStorage: stateStorage, context: context,
            contentHeight: contentHeight, overflows: { data.count + $0 > contentHeight },
            showsScrollbar: true)
        // The whole row area is visible — the bar, not a text indicator, marks the
        // off-screen rows — so the viewport is the full content height, less the
        // line a hovering drag's landing slot takes from the rows.
        if !context.isMeasuring {
            // Render only, for the reason `reserveIndicatorLines` gives at
            // length: a measure pass is offered a different height and would
            // leave a later clamp reading another proposal's viewport.
            handler.viewportHeight = max(1, contentHeight - handler.dropSlotLines)
            // A bar spends no indicator line, so this path absorbs nothing: the
            // rows are drawn from the offset itself. Published anyway, so a
            // frame that took another path cannot leave a stale origin behind.
            handler.drawnOffset = handler.scrollOffset
            handler.clampScrollOffset()
        }
        // Drawing only — see `RenderContext.indicatesFocus(_:)`. `engageFocus`
        // still runs with the true answer: it publishes the Escape claim and
        // the status bar's Return verb, and sets `isFocusEngaged`, none of
        // which are focus EFFECTS.
        let tableHasFocus = context.indicatesFocus(
            handler.engageFocus(context: context, focusID: persistedFocusID))
        raiseBackgroundProminence(handler: handler, tableHasFocus: tableHasFocus, context: context)

        // The handler's accessor, not a raw `scrollOffset..<min(…)`: the
        // persisted offset can exceed a freshly-shrunk `data.count` during a
        // measure pass (the clamp above is render-gated), and the raw form
        // would construct an inverted range (e.g. `1300..<2`) and trap.
        let visibleRange = handler.visibleRange
        var bar = singleLineScrollbarCells(
            handler: handler, offset: visibleRange.lowerBound, contentHeight: contentHeight, context: context)

        // Content-only row lines; the bar cell is merged in at the END, keyed by
        // absolute line index, so an overscroll slide moves the rows and leaves
        // the bar exactly where it is (§1.5).
        //
        // Drawn in reorder order (the dragged row out, a slot where it would
        // land) — see `composeRowLines` for the same two lines of it.
        let drawn = handler.reorderDrawnRows(visibleRange)
        // The widest row drawn: no wider than the content, and every line,
        // padded to it and given the bar's cell, is one width.
        var widest = 0
        var rowLines: [String] = []
        // Heights, not entries: the slot stands for every row in hand, so it can
        // be several lines tall and the entries no longer map one-to-one onto
        // lines. Same shape as `composeRowLines`.
        var drawnHeights: [(entry: ItemListHandler<Value.ID>.DrawnRow, height: Int)] = []
        /// The breathing rows' lines and every frame of each, at their position
        /// among `rowLines` — turned into runs once the clip and the slide have
        /// settled where those lines actually ended up.
        var pulseRuns: [PulseRun] = []
        /// The rows' claims, at their position among `rowLines` — moved by the same
        /// slide the runs are, once the clip has settled where the lines landed.
        var rowOpacity: [OpacityRegion] = []
        /// The rows' cell payloads, at their position among `rowLines`.
        var rowPayload = _TableRowPayload()
        rowLines.reserveCapacity(contentHeight)
        // One sampler for the frame, not one per row: building it quantises the
        // ramp, which is an array a row must not allocate.
        let rowRamp = cellRamp(rowWidth: contentInnerWidth, context: context)
        let rowStripe = Self.frameStripe(context: context, palette: palette)
        beginRowMemo(
            handler: handler, columnWidths: columnWidths,
            gutter: selectionGutter(context.environment), rowWidth: contentInnerWidth,
            stripe: rowStripe, context: context, palette: palette)
        for entry in drawn {
            switch entry {
            case .row(let rowIndex):
                let row = renderRow(
                    item: data[rowIndex],
                    paint: RowPaint(row: rowIndex, ramp: rowRamp, stripe: rowStripe, width: contentInnerWidth),
                    columnWidths: columnWidths,
                    isFocused: handler.isCursorRow(rowIndex) && tableHasFocus,
                    isSelected: handler.drawsSelected(at: rowIndex),
                    isReturningHome: handler.returningRows.contains(rowIndex),
                    context: context, palette: palette, memo: handler)
                if !row.payload.isEmpty {
                    rowPayload.append(row.payload.shifted(byX: 0, y: rowLines.count))
                }
                collect(
                    line: row.line, frames: row.pulseFrames, timing: row.pulseTiming, claims: row.claims,
                    into: &rowLines, runs: &pulseRuns, claims: &rowOpacity,
                    transform: {
                        Self.padScrollbarRow(
                            $0, knownWidth: row.visibleWidth,
                            contentInnerWidth: contentInnerWidth, widest: &widest)
                    })
                drawnHeights.append((entry, 1))
            case .slot:
                let slot = reorderSlotLines(
                    handler: handler, columnWidths: columnWidths, rowWidth: contentInnerWidth,
                    context: context, palette: palette)
                collect(
                    slot, into: &rowLines, runs: &pulseRuns, claims: &rowOpacity,
                    transform: {
                        Self.padScrollbarRow($0, contentInnerWidth: contentInnerWidth, widest: &widest)
                    })
                drawnHeights.append((entry, slot.lines.count))
            }
        }
        // See `composeRowLines`: clipped away from the slot, never through it.
        // The excursion term is NEGATED: `slid()` draws unslid line y at
        // y − excursion (both signs), so the bands must move the same way —
        // `+ excursion` sent them in the OPPOSITE direction, 2×excursion away
        // from the drawn rows. `ScrollOverscrollState.slidRange` (the List's
        // path) subtracts for the same reason.
        let slide =
            clipOverrun(&rowLines, to: contentHeight, drawn: drawnHeights)
            - handler.overscrollState.excursion
        // The scrollbar path draws no "N more above" line at all — the bar is
        // the indicator — so nothing sits between the header and the first row.
        let bands = publishRowBands(
            handler: handler, drawn: drawnHeights, slide: slide,
            indicatorLines: 0, lineCount: contentHeight)
        let blankRow = String.spaces(max(0, contentInnerWidth))
        while rowLines.count < contentHeight { rowLines.append(blankRow) }
        let slid = handler.overscrollState.slid(rowLines, blank: blankRow)
        // A bar cell on every line — plain track below a bar shorter than the lines.
        bar.fit(toCount: slid.count, field: ScrollbarColors.track(in: palette))
        let lines = zip(slid, bar.lines).map { $0 + $1 }
        var state = PopulatedRenderState(
            handler: handler, focusID: persistedFocusID, visibleRange: visibleRange,
            scrollOffsetAbove: 0, drawnBands: bands, hasScrollbar: true,
            besideScrollbarColumn: max(widest, contentInnerWidth),
            columnWidths: columnWidths, rowContentWidth: contentInnerWidth)
        // Every row padded to the content's width, and every blank line that
        // wide, with the bar's cell after each: one width, unless a row drew
        // wider than its content (then each line is measured, as before).
        if widest <= contentInnerWidth { state.uniformLineWidth = contentInnerWidth + bar.width }

        return (
            lines,
            // The runs travel exactly as the hit bands do — same slide, no
            // indicator line on this path — so a run and the band it belongs to
            // can never end up on different rows.
            rowRuns(pulseRuns, slide: slide, topOffset: 0, lineCount: lines.count),
            // The bar's claims are NOT slid: the bar stays put while the rows move.
            rowClaims(rowOpacity, slide: slide, topOffset: 0, lineCount: lines.count)
                + bar.claims(atColumn: contentInnerWidth),
            rowPayloads(rowPayload, slide: slide, topOffset: 0, lineCount: lines.count),
            state)
    }

    /// The vertical scrollbar cells for a single-line table — one styled cell
    /// per content line, metered in rows (one line each).
    ///
    /// - Parameters:
    ///   - handler: The table's handler, whose flash the bar shows, and the
    ///     cell the pointer is over.
    ///   - offset: The first row drawn.
    ///   - contentHeight: The lines the rows are drawn in, and the bar's height.
    ///   - context: The table's context.
    private func singleLineScrollbarCells(
        handler: ItemListHandler<Value.ID>, offset: Int, contentHeight: Int, context: RenderContext
    ) -> ClaimingColumn {
        ScrollbarRenderer.verticalScrollbar(
            height: contentHeight, extent: data.count, viewport: contentHeight, offset: offset,
            arrows: context.environment.scrollbarArrows,
            proportional: context.environment.scrollbarProportionalThumb,
            colors: .resting(
                in: context.environment.palette, flash: handler.indicatorFlash.strength(context: context),
                hoveredCell: handler.liftedBarCell
            ).spelled(context.textSpelling),
            width: context.environment.scrollbarWidth, cornerTriangles: context.environment.cornerTrianglesFillTheCell)
    }
}
