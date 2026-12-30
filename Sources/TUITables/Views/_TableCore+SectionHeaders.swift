//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+SectionHeaders.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Section headers

    /// The lines each section header takes across `columnWidths`, measured —
    /// empty for a table without sections, which is what keeps the row walks
    /// below from asking anything of one.
    func sectionHeaderHeights(columnWidths: [Int], context: RenderContext) -> [Int] {
        guard sections != nil, !sectionHeaders.isEmpty else { return [] }
        let width = sectionHeaderWidth(columnWidths)
        let probe = Self.probing(context)
        return sectionHeaders.indices.map { index in
            let size = measureChild(
                sectionHeaders[index].view, proposal: ProposedViewSize(width: width, height: nil),
                context: sectionHeaderContext(
                    index, width: width, height: max(1, context.availableHeight), context: probe))
            // An empty header (a `Text("")`) still holds its row's line, as
            // macOS's group row does: the sections are told apart by it.
            return max(1, size.height)
        }
    }

    /// The width a section header is drawn across: the cells', from the first
    /// column's leading edge to the last's trailing one.
    private func sectionHeaderWidth(_ columnWidths: [Int]) -> Int {
        let total: Int = columnWidths.reduce(0, +)
        return max(1, total + columnSpacing * max(0, columnWidths.count - 1))
    }

    /// The context section header `index` is measured or drawn under: its own
    /// identity, so a collapsible header's control keeps its state; the cells'
    /// span as its width, and `height` lines; and a `List`'s section-header
    /// styling.
    private func sectionHeaderContext(
        _ index: Int, width: Int, height: Int, context: RenderContext
    ) -> RenderContext {
        var header = context
            .withChildIdentity(erasedType: _TableSectionHeader.self, index: index)
            .withAvailableSize(width: width, height: height)
            .withChromeRole(.sectionHeader)
        // Drawn among the rows, which cast a shadowed style's shadows.
        Self.castingNoShadows(&header)
        return header
    }

    /// The placeholder's lines, past a `gutter` in a content area `innerWidth`
    /// cells wide and `rowArea` rows tall: one, where it fits; else wrapped onto
    /// as many rows as it needs, as a `Text` would, the last ending in an
    /// ellipsis if even those are too few. A placeholder can say why a table is
    /// empty (a file panel's "The folder … can't be opened." and the file
    /// system's reason), and cut to one row it lost the why.
    func placeholderLines(
        innerWidth: Int, rowArea: Int, gutter: Int, context: RenderContext
    ) -> [String] {
        let placeholder = context.spelled(
            emptyPlaceholder?.resolved(in: context)
                ?? ViewConstants.localizedEmptyListPlaceholder(in: context.environment.stringLanguage))
        let lineWidth = innerWidth - gutter
        guard placeholder.strippedLength > lineWidth, lineWidth > 0 else { return [placeholder] }
        return TextWrapping.fit(placeholder, width: lineWidth, maxLines: max(1, rowArea))
    }

    /// What a table with no rows draws where the rows would be: its
    /// placeholder — or, for a table of sections with no rows, their headers,
    /// since a collapsed section keeps its header, and the header is the only
    /// control that expands it again.
    ///
    /// The headers go across the cells' span, padded to the rows' width — as
    /// many as the content area holds whole, and the first one clipped to it
    /// when not even that does. With no row to carry them there is nothing to
    /// scroll; a header that does not fit is not drawn, so its control (a
    /// collapsible section's triangle) is not a Tab stop nobody can see.
    func emptyContent(
        columnWidths: [Int], rowArea: Int, innerWidth: Int, context: RenderContext
    ) -> (lines: [String], payload: _TableRowPayload, claims: [OpacityRegion]) {
        guard let indices = sections?.headersAfterLastRow, !indices.isEmpty else {
            // The placeholder stands where a row's first cell would, past the
            // selection gutter, in the secondary ink, as a list's does (owner
            // #18, 2026-10-23); its claim carries a faded palette's alpha.
            let gutter = selectionGutter(context.environment)
            var texts: [String] = []
            var claims: [OpacityRegion] = []
            for (index, line) in placeholderLines(
                innerWidth: innerWidth, rowArea: rowArea, gutter: gutter, context: context
            ).enumerated() {
                var row = ClaimingRow()
                row.skip(cells: gutter)
                row.append(line, cells: line.strippedLength, ink: context.environment.palette.foregroundSecondary)
                texts.append(row.text)
                for var claim in row.claims {
                    claim.offsetY += index
                    claims.append(claim)
                }
            }
            return (texts, _TableRowPayload(), claims)
        }
        let contentWidth = tableContentWidth(
            columnWidths, within: innerWidth, gutter: selectionGutter(context.environment))
        let heights = sectionHeaderHeights(columnWidths: columnWidths, context: context)
        var fitting: [Int] = []
        var used = 0
        for index in indices where heights.indices.contains(index) {
            guard fitting.isEmpty || used + heights[index] <= rowArea else { break }
            fitting.append(index)
            used += heights[index]
        }
        let drawn = renderedSectionHeaders(
            fitting, heights: heights, columnWidths: columnWidths, context: context)
        let lines = drawn.lines.prefix(max(1, rowArea)).map { line in
            line + String.spaces(max(0, contentWidth - line.strippedLength))
        }
        return (lines, drawn.payload.clipped(toRows: 0..<lines.count), [])
    }

    /// The height of row `index` with the section headers drawn with it — its
    /// cells' lines, and the lines of the headers above it (and, for the last
    /// row, below it). `headers` is ``sectionHeaderHeights(columnWidths:context:)``.
    func entryHeight(
        _ index: Int, columnWidths: [Int], context: RenderContext, headers: [Int]
    ) -> Int {
        let cells = rowHeight(of: data[index], columnWidths: columnWidths, context: context)
        guard let sections, !headers.isEmpty else { return cells }
        let above = sections.headers(above: index).reduce(0) { $0 + headers[$1] }
        let below = sections.headers(below: index).reduce(0) { $0 + headers[$1] }
        return above + cells + below
    }

    /// Row `index` laid out to be drawn, with the section headers drawn with
    /// it rendered — under the live context, so a collapsible header's
    /// disclosure control registers and its regions travel in the payload —
    /// at the heights `headers` measured them at
    /// (``sectionHeaderHeights(columnWidths:context:)``).
    ///
    /// `raised` — the focused, selected row — raises the CELLS' background
    /// prominence and nothing else: the headers carried with the row are not
    /// on its fill, and drawn under the raise, one changed colour whenever the
    /// cursor came to rest on its section's first selected row.
    func entryLayout(
        _ index: Int, columnWidths: [Int], raised: Bool, context: RenderContext, headers: [Int]
    ) -> MultiLineRowLayout {
        var layout = cellLayout(
            for: data[index], columnWidths: columnWidths, context: raised ? Self.raised(context) : context)
        guard let sections else { return layout }
        let aboveIndices = sections.headers(above: index)
        let belowIndices = sections.headers(below: index)
        guard !aboveIndices.isEmpty || !belowIndices.isEmpty else { return layout }
        let above = renderedSectionHeaders(
            aboveIndices, heights: headers, columnWidths: columnWidths, context: context)
        let below = renderedSectionHeaders(
            belowIndices, heights: headers, columnWidths: columnWidths, context: context)
        let cellHeight = layout.height
        var payload = above.payload
        payload.append(layout.payload.shifted(byX: 0, y: above.lines.count))
        payload.append(below.payload.shifted(byX: 0, y: above.lines.count + cellHeight))
        layout.payload = payload
        layout.above = above.lines
        layout.below = below.lines
        layout.height = above.lines.count + cellHeight + below.lines.count
        return layout
    }

    /// Section headers drawn: each across the cells' span, past the selection
    /// gutter — in line with the first column, as the row's cells are — under
    /// a `List`'s section-header styling, with what their controls registered
    /// placed on their lines.
    ///
    /// Each is drawn in exactly the lines `heights` measured it at, which is
    /// what the window, the scroll and the hit bands count it as: offered the
    /// table's whole height instead, a header that grows (a `Spacer` under its
    /// title) drew as tall as the table while every count said one line.
    private func renderedSectionHeaders(
        _ indices: [Int], heights: [Int], columnWidths: [Int], context: RenderContext
    ) -> (lines: [String], payload: _TableRowPayload) {
        let width = sectionHeaderWidth(columnWidths)
        let gutter = selectionGutter(context.environment)
        let indent = String.spaces(gutter)
        var lines: [String] = []
        var payload = _TableRowPayload()
        for index in indices {
            let height = heights.indices.contains(index) ? heights[index] : 1
            let buffer = TUIView.renderToBuffer(
                sectionHeaders[index].view,
                context: sectionHeaderContext(index, width: width, height: height, context: context))
            var placed = _TableRowPayload()
            placed.absorb(buffer, atColumn: gutter, width: width, lines: height, alignment: .leading)
            payload.append(placed.shifted(byX: 0, y: lines.count))
            let drawn = buffer.lines.prefix(height)
            lines += drawn.map { indent + $0.truncatedToWidth(width, mode: .tail) }
            lines += Array(repeating: "", count: height - drawn.count)
        }
        return (lines, payload)
    }

    /// The height in lines of one row — its tallest cell wrapped into its column.
    /// Height-only (the wrapped lines are discarded), so the off-screen rows the
    /// scroll arithmetic has to measure are wrapped without also allocating their
    /// cell content; ``cellLayout(for:columnWidths:)`` returns the cells too, for
    /// the rows actually rendered.
    func rowHeight(
        of item: Value, columnWidths: [Int], context: RenderContext
    ) -> Int {
        var height = 1
        // A height is a measurement, asked of rows that are not drawn too.
        let probe = Self.probing(context)
        // The row's place under each of the two.
        var row: RenderContext?
        var probedRow: RenderContext?
        for (column, width) in zip(columns, columnWidths) {
            let lines =
                column.laysOutItsOwnLines
                ? cellLines(column, for: item, width: width, context: probe, in: &probedRow)
                : cellLines(column, for: item, width: width, context: context, in: &row)
            height = max(height, lines.count)
        }
        return height
    }

    // `.scrollIndicators(.visible)` reserves both lines since d1c54212.
    /// Whether the "N more above / below" lines are this table's indicator:
    /// not when a scrollbar marks the hidden rows instead, and not when the
    /// view's indicators are hidden outright.
    ///
    /// Asked at `overflowing: true` because whether the rows DO overflow is
    /// itself decided using this answer (see `maxScrollOffset`), so it cannot
    /// also be an input to it — and under the default `.automatic` a table that
    /// turns out to fit reserves nothing either way, having nothing hidden to
    /// announce. Under `.scrollIndicators(.visible)` it reserves both lines
    /// whatever is hidden, which is a reservation this answer gates
    /// — see `alwaysReservesIndicatorLines` below — but does not decide.
    ///
    /// `contentHeight` is the CONTENT AREA, and it must not be the row area.
    /// The two differ by the drag landing slot, so gating on the row area would
    /// blink the "N more" lines out mid-drag on a three-line table — where the
    /// compose had three lines to spend and never overflowed anything.
    func drawsTextIndicators(
        _ showsScrollbar: Bool, _ context: RenderContext, contentHeight: Int
    ) -> Bool {
        !showsScrollbar
            && context.environment.verticalScrollIndicators(overflowing: true)
                .fitting(contentHeight: contentHeight).text
    }

    // The single-line path's capture notes are 017683fa's.
    /// The multi-line path's indicator chrome, published to the handler, and
    /// the furthest scroll offset the wrapped heights allow — the one number
    /// both flags depend on, handed back for the overscroll settle below.
    ///
    /// Sync both chrome flags in case the rows switch between the single-line
    /// and multi-line paths across frames (the single-line resolve sets them
    /// from ITS chrome; stale values would mis-budget the focus-reveal
    /// arithmetic). Same divergence class as the capture notes on the
    /// single-line path.
    func syncIndicatorChrome(
        _ handler: ItemListHandler<Value.ID>, showsScrollbar: Bool, rowArea: Int,
        contentHeight: Int, context: RenderContext,
        heightOf: @escaping (Int) -> Int
    ) -> Int {
        // `rowArea` budgets the rows; `contentHeight` decides whether the
        // indicators fit at all. See ``drawsTextIndicators(_:_:contentHeight:)``
        // for why the two must not be conflated here.
        // Pulled, nothing of its own to scroll or announce: the scroll view
        // around it does, and the rows at its end are not walked.
        let draws = pulledOffset == nil && drawsTextIndicators(showsScrollbar, context, contentHeight: contentHeight)
        let furthest =
            pulledOffset != nil
            ? 0
            : maxScrollOffset(
                count: data.count, contentHeight: rowArea,
                drawsTextIndicators: draws, height: heightOf)
        handler.showsScrollbar = showsScrollbar
        // Not `!showsScrollbar`: a table whose indicators are hidden draws
        // neither, and the "N more" arithmetic must know that.
        // `.visible` asks for the affordance, not for a hint: the lines are drawn
        // even where the rows all fit, so the overflow test does not gate them.
        handler.alwaysReservesIndicatorLines =
            draws && !showsScrollbar && context.environment.alwaysShowsVerticalTextIndicators
        handler.drawsScrollIndicators =
            draws && (furthest > 0 || handler.alwaysReservesIndicatorLines)
        // As on the single-line path: drawn over the rows for the pointer, the
        // indicators reserve nothing, and only the drawing learns of them.
        handler.resolveOverlaidIndicators(
            overflowing: furthest > 0, contentHeight: contentHeight, environment: context.environment,
            horizontalOverflow: horizontalWindow.map { _ in true })
        return furthest
    }

    /// The furthest the table can scroll: the largest first-visible row such that
    /// the remaining rows still fill the content area (reserving a line for the
    /// "above" indicator that shows whenever the first visible row isn't row 0 —
    /// a table drawing no such line, because it has a bar or no indicator at
    /// all, reserves nothing and can reach its true last screenful).
    private func maxScrollOffset(
        count: Int, contentHeight: Int, drawsTextIndicators: Bool = true,
        height: (Int) -> Int
    ) -> Int {
        var used = 0
        var offset = count
        while offset > 0 {
            let aboveReserve = (drawsTextIndicators && (offset - 1) > 0) ? 1 : 0
            let rowH = height(offset - 1)
            if used + rowH + aboveReserve > contentHeight { break }
            used += rowH
            offset -= 1
        }
        return offset
    }
    /// Whether a multi-line table's wrapped rows are taller than its row area —
    /// stopping the moment they are, so a tall table sums a screenful rather
    /// than all of it, and a table that fits has at most `rowArea` rows to sum.
    /// The same early-exit shape as `_ListCore.rowsOverflow`.
    ///
    /// Measured at the width a bar WOULD leave, where rows wrap taller and so
    /// overflow soonest: if they don't overflow even there they cannot overflow
    /// at the full width either, so answering "no bar" is final and the real
    /// column widths are then computed without the reservation.
    func multiLineOverflows(
        rowArea: Int, innerWidth: Int, gutter: Int, context: RenderContext
    ) -> Bool {
        // A row is a line at least: with more of them than lines there's no need to wrap any, which reads every cell.
        guard data.count <= rowArea else { return true }
        let widths = calculateColumnWidths(
            availableWidth: max(1, innerWidth), spacing: columnSpacing, gutter: gutter,
            context: context)
        var lines = 0
        let headers = sectionHeaderHeights(columnWidths: widths, context: context)
        for index in data.indices {
            lines += entryHeight(index, columnWidths: widths, context: context, headers: headers)
            if lines > rowArea { return true }
        }
        return false
    }

    /// Stitches the visible multi-line rows together with whichever chrome marks
    /// the hidden ones: a scrollbar down the right-hand column when `bar` is
    /// non-empty, "N more above/below" lines when the handler says those are
    /// this table's indicator, and nothing at all when they are hidden. Never
    /// both — the bar says everything the indicators would, and takes no line
    /// to say it.
    ///
    /// `rowsEnd` is where the row block's DRAWN lines stop, in the band space —
    /// the "N more above" line counted in, the "▼ N more below" line and any
    /// padding after it not. It is the ceiling the hit bands are trimmed to; see
    /// its one caller.
    func composeMultiLineRows(
        window: ScrollRowWindow,
        handler: ItemListHandler<Value.ID>,
        tableHasFocus: Bool,
        rows: MultiLineRowLayouts,
        innerWidth: Int,
        contentHeight: Int,
        bar: ClaimingColumn,
        context: RenderContext
    ) -> (
        lines: [String], runs: [AnimatedCellRun], claims: [OpacityRegion],
        payload: _TableRowPayload, rowsEnd: Int, bars: (overlaid: Int?, beside: Int?)
    ) {
        let palette = context.environment.palette
        let gutter = selectionGutter(context.environment)
        // Every line — focused-row backgrounds and indicators included — is padded
        // to the *content* width (the columns), not the full interior, so a focused
        // row or a scroll indicator is never wider than the header and rows; that
        // width mismatch is what made the wrapping VStack centre the header.
        // A bar drawn OVER the rows, for the pointer, is drawn at the end.
        let showsBar = !bar.isEmpty && !handler.overlaysScrollbar
        // …and, before a bar, the cells the rows keep clear of it, which the
        // columns were laid out without (`View.scrollbarSpacing(_:)`).
        let cellsWidth = tableContentWidth(rows.columnWidths, within: innerWidth, gutter: gutter)
        let contentWidth = Self.multiLineRowWidth(
            tableContentWidth: cellsWidth, innerWidth: innerWidth, barWidth: showsBar ? bar.width : nil,
            environment: context.environment)
        // Whether the "N more" lines are this table's indicator — false for a
        // bar AND for hidden indicators, which is why it is the handler's
        // resolved answer rather than `!showsBar`.
        let drawsText = handler.drawsScrollIndicators
        // A focused table with no scrollbar pulses its "N more" indicators.
        // Resolve the emphasis ONLY when an indicator will actually be drawn.
        // Resolving consults the cursor clock, and that read is what tells the
        // demand-driven loop the frame consumed it — so asking before knowing
        // whether anything will be painted re-renders the whole page ~20 times
        // a second to draw nothing. Same class as the Stepper's ungated
        // `pulsePhase` read (8ebc3385).
        let drawsIndicator = drawsText && (window.showsAbove || window.showsBelow)
        let indicatorCycle =
            drawsIndicator
            ? ScrollIndicatorLine.cycle(isFocused: tableHasFocus, context: context) : nil
        // A flash (`scrollIndicatorsFlash`), asked only when a line is drawn.
        let indicatorFlash = drawsIndicator ? handler.indicatorFlash.strength(context: context) : nil
        let numberLocale = context.environment.locale
        let indicatorSurface = context.environment.enclosingSurface
        var lines: [String] = []
        /// The indicators' own runs. They are chrome — the rows slide past them
        /// — so each sits at the assembled line it was appended to, whatever
        /// the rows did.
        var chromeRuns: [AnimatedCellRun] = []
        // Opacity as composition §53: the text scroll indicators claim what they paint.
        /// …and their claims, placed the same way.
        var chromeClaims: [OpacityRegion] = []
        // Drawn iff a line was RESERVED — see `ScrollRowWindow.reservesAbove`. The
        // count is legitimately 0 under `alwaysShowsVerticalTextIndicators`.
        if window.reservesAbove {
            let indicator = ScrollIndicatorLine.render(
                // At least one whenever anything IS hidden — a top clip hides
                // part of the first row, so the whole-row count can be 0 with a
                // row genuinely off screen. See the `List` twin.
                direction: .up,
                count: window.showsAbove ? max(1, window.range.lowerBound) : 0,
                unit: .rows,
                width: contentWidth, palette: palette, cycle: indicatorCycle, flash: indicatorFlash,
                over: indicatorSurface, locale: numberLocale)
            appendIndicator(indicator, to: &lines, runs: &chromeRuns, claims: &chromeClaims)
        }
        // The content area fills EXACTLY: the bottom row may be partially
        // clipped (the top row already can be, via `scrollTopClipLines`), so
        // the table's height never changes with which rows happen to be
        // visible. Under EITHER granularity — a whole-row viewport underfills
        // whenever the visible rows don't sum to the budget, and the blank
        // lines that left at the bottom read as the table truncating itself.
        let rowLineBudget =
            max(1, contentHeight - lines.count - (window.reservesBelow ? 1 : 0))
        var rowLinesEmitted = 0
        // The rows are collected apart from the indicator chrome so that only
        // they take an overscroll slide (§1.5).
        var slidableRows: [String] = []
        /// The breathing row's lines and every frame of each, at their position
        /// among `slidableRows` — see `collect`.
        var pulseRuns: [PulseRun] = []
        var rowOpacity: [OpacityRegion] = []
        /// The rows' cell payloads, at their position among `slidableRows`.
        var rowPayload = _TableRowPayload()
        let rowRamp = cellRamp(rowWidth: contentWidth, context: context)
        let rowStripe = Self.frameStripe(context: context, palette: palette)
        for rowIndex in window.range {
            let rendered = renderMultiLineRow(
                layout: rows.layout(rowIndex),
                paint: RowPaint(row: rowIndex, ramp: rowRamp, stripe: rowStripe, width: contentWidth),
                isFocused: handler.isFocused(at: rowIndex) && tableHasFocus,
                isSelected: handler.drawsSelected(at: rowIndex),
                columnWidths: rows.columnWidths, context: context, palette: palette)
            var row = rendered
            // A top clip means the top row enters partially, its first lines
            // scrolled off above the viewport. Clip by the WINDOW's resolved
            // origin, not the handler's raw state — the window may have
            // absorbed a one-line clip (drawing the line instead of a "▲ 1
            // more" indicator), and clipping it here anyway made that line
            // silently vanish while every row sat one line above its hit band.
            if rowIndex == window.range.lowerBound, window.topClip > 0 {
                // Total by `max(0, …)`: the same guard `_ListCore.clipRow` carries,
                // for the same reason — `clampTopClip()` keeps a zero-line row's clip at
                // zero, and `removeFirst(-1)` would trap if that ever stopped holding.
                row = row.droppingFirst(min(window.topClip, max(0, row.lines.count - 1)))
            }
            // …and the bottom row leaves partially, clipped at the budget.
            let remaining = rowLineBudget - rowLinesEmitted
            if remaining <= 0 { break }
            if row.lines.count > remaining { row = row.keepingFirst(remaining) }
            if !row.payload.isEmpty {
                rowPayload.append(row.payload.shifted(byX: 0, y: slidableRows.count))
            }
            collect(row, into: &slidableRows, runs: &pulseRuns, claims: &rowOpacity)
            rowLinesEmitted += row.lines.count
        }
        // The rows' own coordinates start below whatever indicator lines are
        // already in `lines`; `slid` shifts them by −excursion, exactly as the
        // bands are shifted elsewhere.
        let rowsTop = lines.count
        lines.append(contentsOf: handler.overscrollState.slid(
            slidableRows, blank: String.spaces(max(0, contentWidth))))
        // `slid` keeps the count, so this is the block's end whatever the
        // excursion — short of `contentHeight` by the "▼ N more below" line
        // appended next and by any padding after that.
        let rowsEnd = rowsTop + slidableRows.count
        let runs = rowRuns(
            pulseRuns, slide: -handler.overscrollState.excursion, topOffset: rowsTop,
            lineCount: rowsEnd)
        let claims = rowClaims(
            rowOpacity, slide: -handler.overscrollState.excursion, topOffset: rowsTop,
            lineCount: rowsEnd)
        let payload = rowPayloads(
            rowPayload, slide: -handler.overscrollState.excursion, topOffset: rowsTop,
            lineCount: rowsEnd)
        if window.reservesBelow {
            let indicator = ScrollIndicatorLine.render(
                direction: .down, count: data.count - window.range.upperBound,
                unit: .rows,
                width: contentWidth, palette: palette, cycle: indicatorCycle, flash: indicatorFlash,
                over: indicatorSurface, locale: numberLocale)
            appendIndicator(indicator, to: &lines, runs: &chromeRuns, claims: &chromeClaims)
        }
        // A scrolled/overflowing table fills its content area EXACTLY,
        // whatever the granularity: whole rows can underfill under row
        // granularity, so pad the shortfall — a fixed-height table's frame
        // must not breathe as rows of different heights scroll through.
        // A non-overflowing table keeps its natural, content-sized height, unless
        // it was GIVEN one — which `renderToBuffer` handles for both paths at once.
        if window.showsAbove || window.showsBelow || window.topClip > 0
            || window.reservesAbove || window.reservesBelow
        {
            while lines.count < contentHeight {
                lines.append(String.spaces(contentWidth))
            }
        }
        guard showsBar else {
            // Over the rows, for the pointer (`Table+OverlaidIndicators.swift`).
            var drawn = _TableDrawnRows(lines: lines, runs: runs + chromeRuns, claims: claims + chromeClaims, payload: payload)
            let overlaidBar = handler.overlayIndicators(
                on: &drawn, width: contentWidth, hidden: window.hiddenRows(of: data.count),
                isFocused: tableHasFocus, context: context) { bar }
            return (drawn.lines, drawn.runs, drawn.claims, drawn.payload, rowsEnd, (overlaidBar, nil))
        }
        // The bar is the rightmost interior column, merged in by absolute line
        // index so an overscroll slide moves the rows and leaves it where it
        // is (§1.5) — the same composition the single-line path uses, claims
        // included: plain track below a bar shorter than the lines, and the
        // bar's claims on its own column, unslid.
        while lines.count < contentHeight {
            lines.append(String.spaces(contentWidth))
        }
        var bar = bar
        bar.fit(toCount: lines.count, field: ScrollbarColors.track(in: palette))
        return (
            zip(lines, bar.lines).map { $0 + $1 },
            runs + chromeRuns, claims + chromeClaims + bar.claims(atColumn: contentWidth), payload,
            rowsEnd, (nil, contentWidth))
    }

    /// How wide the multi-line composer draws each row: to the cells' span
    /// (`tableContentWidth`), and before a bar `barWidth` wide on past it by
    /// the cells the rows keep clear of the bar (`View.scrollbarSpacing(_:)`),
    /// short of the bar's own cells. Shared by the composer and the analytic
    /// measure, so the two cannot disagree on it.
    static func multiLineRowWidth(
        tableContentWidth: Int, innerWidth: Int, barWidth: Int?, environment: EnvironmentValues
    ) -> Int {
        min(
            innerWidth - (barWidth ?? 0),
            tableContentWidth + environment.rowScrollbarSpacing(showsBar: barWidth != nil))
    }

    /// Renders one (possibly multi-line) row: the selection indicator on the first
    /// line, each column's wrapped cell lines beneath it, shorter cells padded with
    /// blank lines, and the selection/focus background spanning every line.
    ///
    /// Takes the row's `layout` rather than the row: the caller's window walk had to
    /// wrap the cells to learn the row's HEIGHT before it could decide the row was
    /// visible at all, so wrapping them again here to draw them was the same work a
    /// second time — see `buildMultiLineContent`'s layout memo.
    private func renderMultiLineRow(
        layout: MultiLineRowLayout,
        paint: RowPaint,
        isFocused: Bool,
        isSelected: Bool,
        columnWidths: [Int],
        context: RenderContext,
        palette: any Palette
    ) -> RenderedRow {
        context.renderCache?.rowWork.rendered &+= 1  // see `renderRow`
        let (row, ramp, rowWidth) = (paint.row, paint.ramp, paint.width)
        let gutter = selectionGutter(context.environment)
        let spacing = Substring.spaces(columnSpacing)
        let visual = rowVisualState(
            isFocused: isFocused, isSelected: isSelected,
            rowBackground: layout.rowBackground,
            stripe: paint.stripe,
            context: context, palette: palette)
        // See `renderRow`: one step of the ramp per ROW, so every line of a
        // wrapped row shares its colour, and a ramp that varies along the row
        // paints cell by cell instead.
        let bandsAcrossRow = ramp?.variesAcrossRow ?? false
        let foreground = cellColour(row: row, ramp: ramp, context: context, palette: palette)
        let isDimmed = selectionDisabledRows.contains(row)

        // One SGR introducer for every cell of every line — see ``renderRow``,
        // which this is the multi-line twin of. Here it matters more: the
        // per-cell colorize and the per-line array-plus-join ran once per LINE
        // per row, so `table-multiline` was the one table shape that did not
        // move when `renderRow` was rewritten.
        var cellStyle = TextStyle()
        cellStyle.foregroundColor = foreground.opaqueSpelling
        // The cells are text: a tier heavier under a bold legibility weight.
        let boldCells = context.environment.legibilityWeight.drawsPlainBold
        if boldCells { cellStyle.isBold = true }
        let cellSequence = bandsAcrossRow ? nil : ANSIRenderer.styleSequence(for: cellStyle)
        var rampSequences: [String?] = []
        // Each line states the ink once per run of plain cells (`TableRowInk`),
        // and starts with none in force.
        let rowInk = TableRowInk(
            introducer: cellSequence, under: visual.background, bandsAcrossRow: bandsAcrossRow,
            insideListRow: context.environment.listRowEditRestrictions != nil, bold: boldCells)
        let cellCount = min(columns.count, columnWidths.count)
        var claims: [OpacityRegion] = []

        var lines: [String] = []
        lines.reserveCapacity(layout.cellHeight)
        // Only a breathing row needs its lines kept bare: everything else would
        // be an array built per row per frame and thrown away.
        let framePaints = visual.background.framePaints
        // Hoisted out of the per-line loop: `claimableFill` is a switch, and both the
        // claim and the fill below want the same answer for every line of the row.
        let claimableFill = framePaints == nil ? visual.background.claimableFill : nil
        /// The same lines WITHOUT their background, kept so a pulse can be
        /// applied to each of them per step (see the single-line path).
        var bareLines: [String] = []
        for lineIndex in 0..<layout.cellHeight {
            // The indicator shows only on the first line; continuation lines keep
            // the same gutter so the columns line up beneath it. A table with
            // nothing to mark has no gutter at all, and both are empty.
            var content = ""
            content.reserveCapacity(rowWidth * 2)
            var ink = rowInk
            if gutter > 0, lineIndex == 0 {
                ink.appendMark(visual.indicator, in: visual.indicatorColor.opaqueSpelling, into: &content)
                content += " "
            } else if gutter > 0 {
                content.append(contentsOf: Substring.spaces(gutter))
            }

            var cellColumn = gutter
            for index in 0..<cellCount {
                if index > 0 {
                    content.append(contentsOf: spacing)
                    cellColumn += columnSpacing
                }
                let column = columns[index]
                let cellWidth = columnWidths[index]
                let cellLines = layout.cells[index]
                let text = lineIndex < cellLines.count ? cellLines[lineIndex] : ""
                if let ramp, bandsAcrossRow {
                    var walked = cellColumn
                    PaintRenderer.band(
                        alignText(
                            text, width: cellWidth, alignment: column.alignment,
                            truncationMode: column.truncationMode),
                        column: &walked, row: row, style: cellStyle,
                        sampler: ramp, sequences: &rampSequences, into: &content)
                } else {
                    ink.open(before: text, into: &content)
                    appendAligned(
                        text, width: cellWidth, alignment: column.alignment,
                        truncationMode: column.truncationMode, into: &content)
                    ink.close(after: text, into: &content)
                }
                cellColumn += cellWidth
            }
            ink.finish(into: &content)

            // Row-local, and per LINE: the mark is on the first line only, as the
            // badge is — a tall row is one entry in the list, and one entry earns one
            // mark.
            claims += SelectableRowClaims.claims(
                line: lineIndex, width: rowWidth, cells: gutter..<cellColumn,
                ink: bandsAcrossRow ? nil : foreground,
                mark: gutter > 0 && lineIndex == 0 ? visual.indicatorColor : nil,
                fill: claimableFill)
            // A banded row's ink is not one colour, so it is not one rectangle: the
            // ramp answers per cell and the claim is a run per equal alpha across the
            // span the cells actually occupy. Every line of a tall row shares the
            // ramp's row step (see `bandsAcrossRow` above), so they share the runs too.
            if let ramp, bandsAcrossRow {
                claims += ramp.alphaClaims(
                    row: row, line: lineIndex, columns: gutter..<cellColumn)
            }
            // A row that refuses selection draws faint, under whatever
            // background it wears — as a `List` row does, italic too where
            // faint doesn't show.
            if isDimmed { content = ANSIRenderer.applyPersistentDisabled(content) }
            guard case .none = visual.background else {
                // `cellColumn` IS this line's visible width, as on the single-line
                // path (`renderRowUncached`): the cells loop walked it from the
                // gutter through every spacing and column. Not rescanned — a still
                // background is every other row of a table that stripes — and the
                // padding goes inside the paint, not into a copy of the line.
                assert(cellColumn == content.strippedLength, "a multi-line row's cells drew \(content.strippedLength) cells, not \(cellColumn)")
                let padding = rowWidth - cellColumn
                guard framePaints == nil else {
                    content.append(contentsOf: Substring.spaces(padding))
                    bareLines.append(content)
                    lines.append(visual.background.painting(content))
                    continue
                }
                lines.append(visual.background.painting(content, padding: padding))
                continue
            }
            // To the row's width, which is past its cells before a scrollbar by
            // the spacing kept clear of it (`View.scrollbarSpacing(_:)`).
            if rowWidth > cellColumn { content.append(contentsOf: Substring.spaces(rowWidth - cellColumn)) }
            lines.append(content)
        }
        // Same recolour-the-finished-line trick the single-line path uses: one
        // recolouring per step, not one render of the row per step.
        let rendered = RenderedRow(
            lines: lines,
            pulseFrames: framePaints.map { paints in bareLines.map { bare in paints.map { $0.painting(bare) } } },
            pulseTiming: framePaints == nil ? nil : visual.background.pulseTiming,
            claims: claims, payload: layout.payload)
        return rendered.within(above: layout.above, below: layout.below, width: rowWidth)
    }

    /// Hands the handler this frame's row actions: one call for both layout
    /// paths, so what a row can do cannot differ between them.
    func syncRowActions(_ handler: ItemListHandler<Value.ID>, context: RenderContext) {
        handler.primaryAction = rowActivation(handler, context: context)
        handler.openContextMenu = keyboardMenuOpener(handler, context: context)
        handler.outlineActivation = outline
        handler.takesReadlineArrows = !context.environment.keyboardReporting.disambiguatesKeys
        handler.selectionDisabledRows = selectionDisabledRows
        let undoManager = context.environment.undoManager
        handler.onMove = moveAction.map { action in
            { [weak handler] rows, destination in
                RowEditUndo.withScope(manager: undoManager, liveDragMark: handler?.activeLiveReorderUndoMark) {
                    action(rows, destination)
                }
            }
        }
        handler.onSort = sortKeyAction(revealingIn: handler)
        handler.columnEditing = columnEditing(handler, context: context)
        handler.columnEditing?.helpKey = context.environment.tooltipState?.helpKey
        syncHorizontalScroll(handler, context: context)
        // A picked column that has gone — hidden from its own menu — hands
        // the pick to the first column left, before the header draws it, so
        // the mode the status bar still advertises has a column on screen.
        if !context.isMeasuring, let focus = handler.columnFocus {
            let shown = handler.columnEditing?.columns ?? []
            if !shown.contains(focus) { handler.columnFocus = shown.first }
        }
    }
}
