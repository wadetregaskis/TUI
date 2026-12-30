//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+PopulatedCompose.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

extension _ListCore {
    /// Stitches together the row content with top / bottom
    /// scroll indicators and returns both the rendered lines
    /// and the y-ranges each visible row occupies inside that
    /// list (used by the click hit-test to find the row index
    /// for a given click position).
    func composeRowLines(
        handler: ItemListHandler<SelectionValue>,
        origin: WindowOrigin,
        firstContentRowIndex: Int,
        visibleRows: [(Int, SelectableListRow<SelectionValue>)],
        listHasFocus: Bool,
        rowWidth: Int,
        contentHeight: Int,
        context: RenderContext,
        redraw: RedrawForecast = .none,
        glide: RowGlide? = nil
    ) -> (
        lines: [String], ranges: [VisibleRowRange], runs: [AnimatedCellRun],
        claims: [OpacityRegion], contentClaims: [Int: [OpacityRegion]]
    ) {
        let palette = context.environment.palette
        // Read here rather than passed in: a ninth parameter trips
        // function_parameter_count, and this is the same style `renderToBuffer`
        // read from the same context.
        let style = context.environment.listStyle
        // The indicator lines are chrome — they describe where the content sits —
        // so the rows are collected separately and an overscroll slide moves only
        // them (§1.5). `lines` is assembled from the three parts at the end.
        var rowLines: [String] = []
        var ranges: [VisibleRowRange] = []
        /// Every animated run among `rowLines` — the breathing rows' whole-line
        /// pulses and the rows' own narrower runs alike. Turned into
        /// ``AnimatedCellRun``s at the end, once the reorder clip and the
        /// overscroll slide have had their say about where those lines actually
        /// ended up.
        var pulseRuns: [RowRun] = []
        /// What the list itself painted on the rows and owes a blend for — the
        /// selection marks and the still backgrounds — travelling beside the runs
        /// because both are positioned by LINE and both take the same slide.
        var rowClaims: [OpacityRegion] = []
        /// What each row's content owes where it is not its buffer's own regions, by
        /// row index — NOT positioned among the lines, because the attach places them
        /// as it places the content's. See `PopulatedRenderState.contentClaims`.
        var contentClaims: [Int: [OpacityRegion]] = [:]
        var topIndicator: ScrollIndicatorLine?
        var bottomIndicator: ScrollIndicatorLine?

        // A focused list with no scrollbar pulses its "N more" indicators as
        // its focus cue (in addition to the pulsing cursor row) — the
        // scrollbar-less counterpart to the bar's own pulse.
        //
        // A CYCLE, not this tick's colour: the indicator hands its own cells to
        // the run loop and reads no clock, the way `ScrollView`'s already does.
        // Built ONLY when an indicator will actually be drawn — a list whose
        // indicators are hidden draws none of it, and this path also serves
        // `.scrollIndicators(.hidden)`, which reaches it precisely BECAUSE
        // there is no bar to send it down the other one.
        let drawsIndicator =
            handler.drawsScrollIndicators
            && (origin.offset > 0 || origin.topClip > 0 || handler.hasContentBelow)
        let indicatorCycle =
            drawsIndicator
            ? ScrollIndicatorLine.cycle(isFocused: listHasFocus, context: context) : nil
        // A flash (`scrollIndicatorsFlash`), asked only when a line is drawn.
        let indicatorFlash = drawsIndicator ? handler.indicatorFlash.strength(context: context) : nil
        let numberLocale = context.environment.locale
        let indicatorSurface = context.environment.enclosingSurface

        // Drawn iff a line was RESERVED for it — one answer, so the rows' budget
        // and the chrome cannot disagree. Under
        // `alwaysShowsVerticalTextIndicators` that is true at the top too, and
        // the count is then legitimately 0 ("0 more rows above").
        if origin.reservesAbove {
            // At least one whenever anything IS hidden: a top clip hides part of
            // row 0, so the whole-row count is 0 while a row is genuinely off
            // screen. Exactly 0 only where nothing is hidden at all, which is the
            // `always` case.
            topIndicator = ScrollIndicatorLine.render(
                direction: .up, count: (origin.offset > 0 || origin.topClip > 0) ? max(1, origin.offset) : 0,
                unit: .rows, width: rowWidth, palette: palette, cycle: indicatorCycle, flash: indicatorFlash,
                over: indicatorSurface, locale: numberLocale)
        }

        // The content area fills EXACTLY, under either granularity: the bottom
        // row may be partially clipped (as the top row already can be, via
        // `scrollTopClipLines`), so the list's height never changes with which
        // rows happen to be visible.
        let indicatorLines =
            (origin.reservesAbove ? 1 : 0) + (origin.reservesBelow ? 1 : 0)
        let rowLineBudget = max(1, contentHeight - indicatorLines)
        var rowLinesEmitted = 0

        // Seeded with the content rows scrolled away above the window, NOT 0.
        // `visibleRows` starts at the drawn origin, so a count started at 0
        // numbered rows by their place in the window, and every odd offset moved
        // `alternatingRowColors`' stripes onto the neighbouring rows. The seed is
        // taken at the DRAWN origin (`origin.offset`), not `scrollOffset`, for the
        // reason every other consumer of the origin does. See
        // `RowSource.contentRowIndex(at:)`.
        var contentRowIndex = firstContentRowIndex
        var pin = PinnedHeaderCover(origin: origin.offset, first: visibleRows.first, coversRows: !origin.headerAbove)
        // The hairline the row drawn last leaves along the top of the next.
        var hairlineAbove: ListRowSeparatorLine?
        for (rowIndex, row) in visibleRows {
            // The stripes count on across the sections, as a macOS list's do
            // (decisions B-D6L-4): a header starts no new count.
            let state = RowDrawState.of(row: rowIndex, in: handler, listHasFocus: listHasFocus)
            let rendered = renderRow(
                row: row, at: rowIndex, state: state,
                rowWidth: rowWidth, contentRowIndex: contentRowIndex,
                style: style, context: context, palette: palette,
                hairlineAbove: state.isHighlighted ? nil : hairlineAbove, redraw: redraw)
            hairlineAbove = Self.hairline(below: row, isHighlighted: state.isHighlighted, in: context.environment)
            let scrollClip = rowIndex == origin.offset ? origin.topClip : 0
            let endsInRule = row.content.separatorLine?.takesRow == true && row.content.gapBelow == 0
            guard let covered = pin.cover(rowIndex, lines: rendered.lines.count - scrollClip, endsInRule: endsInRule) else {
                // Wholly under the pinned header: nothing of it is drawn, and it
                // has no range to be clicked through.
                if row.type.countsAsStripedRow { contentRowIndex += 1 }
                hairlineAbove = nil
                continue
            }
            if let claims = rendered.contentClaims {
                contentClaims[rowIndex] = claims
            }
            // The top visible row enters partially, its first `clip` lines
            // scrolled off above the viewport (clipped by the RESOLVED origin,
            // which is also what the window walk, the indicators, the bands and
            // the click mapping measure from), and the bottom row leaves
            // partially, clipped at the budget.
            //
            // During a reorder hold the budget clip is deferred to
            // `clipReorderOverrun` below, which knows not to clip THROUGH the
            // slot — a blind mid-loop clip took away the only thing on screen
            // saying where the rows would land when the slot was last.
            var budget: Int?
            if handler.reorder == nil {
                let remaining = rowLineBudget - rowLinesEmitted
                if remaining <= 0 { break }
                budget = remaining
            }
            let (styledLines, pulseFrames, childRuns, rowRegions) = clipRow(
                rendered, topClip: scrollClip + covered, budget: budget)
            pin.drew(rowIndex, lines: styledLines.count, endsInRule: endsInRule)
            let yStart = rowLines.count
            rowLines.append(contentsOf: styledLines)
            if let pulseFrames, let timing = rendered.pulseTiming {
                pulseRuns += pulseFrames.enumerated().map {
                    RowRun(
                        y: yStart + $0.offset, x: 0, width: rowWidth, frames: $0.element,
                        frameTicks: timing.frameTicks, clock: timing.clock)
                }
            }
            pulseRuns += childRuns.map { $0.moved(to: yStart + $0.y) }
            if !rowRegions.isEmpty {
                rowClaims += rowRegions.map { $0.shifted(byX: 0, y: yStart) }
            }
            rowLinesEmitted += styledLines.count
            ranges.append((
                rowIndex: rowIndex, yStart: yStart, height: styledLines.count,
                linesCutAbove: covered, type: row.type))
            if row.type.countsAsStripedRow { contentRowIndex += 1 }
        }

        // A drag never changes how much is on screen, so a reorder frame's
        // overrun is clipped here, slot-aware: the per-row clip above stands
        // down for a hold, and the window fit before the slot was added, so
        // held rows scrolled out of it overflow the content area by the slot's
        // height.
        if handler.reorder != nil {
            clipReorderOverrun(
                lines: &rowLines, ranges: &ranges, pulseRuns: &pulseRuns,
                claims: &rowClaims, budget: rowLineBudget)
        }

        if origin.reservesBelow {
            bottomIndicator = ScrollIndicatorLine.render(
                direction: .down, count: handler.rowsBelow, unit: .rows, width: rowWidth, palette: palette,
                cycle: indicatorCycle, flash: indicatorFlash, over: indicatorSurface, locale: numberLocale)
        }

        glide?(&rowLines, &ranges, &pulseRuns, &rowClaims, rowLineBudget)
        let wrapped = slideAndWrap(
            rowLines: rowLines, ranges: ranges, pulseRuns: pulseRuns, rowClaims: rowClaims,
            topIndicator: topIndicator, bottomIndicator: bottomIndicator,
            handler: handler, rowWidth: rowWidth)
        // Written over the rows' first and last lines for the pointer, as the bar
        // is drawn over their last column (`OverlaidScrollIndicators.swift`).
        var overlaid = (lines: wrapped.lines, runs: wrapped.runs, claims: wrapped.claims)
        if handler.overlaysTextIndicators {
            overlaid = OverlaidScrollIndicators.overlayingLines(
                overlaid, hidden: (origin.offset > 0 || origin.topClip > 0 ? max(1, origin.offset) : 0,
                                   handler.hasContentBelow ? max(1, handler.rowsBelow) : 0),
                width: rowWidth, isFocused: listHasFocus, context: context)
        }
        return (overlaid.lines, wrapped.ranges, overlaid.runs, overlaid.claims, contentClaims)
    }

    /// Applies the overscroll slide to the rows, then wraps the (unmoved) "N
    /// more" indicators back around them.
    ///
    /// The rows' bands and their animated runs are relative to the assembled
    /// lines, so both take the slide AND the top indicator's offset. A row —
    /// or a run — slid off screen is dropped rather than left claiming cells
    /// that are no longer its own.
    private func slideAndWrap(
        rowLines: [String], ranges: [VisibleRowRange],
        pulseRuns: [RowRun], rowClaims: [OpacityRegion],
        topIndicator: ScrollIndicatorLine?,
        bottomIndicator: ScrollIndicatorLine?,
        handler: ItemListHandler<SelectionValue>, rowWidth: Int
    ) -> (
        lines: [String], ranges: [VisibleRowRange], runs: [AnimatedCellRun],
        claims: [OpacityRegion]
    ) {
        let blank = String.spaces(max(0, rowWidth))
        let slidRows = handler.overscrollState.slid(rowLines, blank: blank)
        let topOffset = topIndicator == nil ? 0 : 1
        let assembled = [topIndicator?.text].compactMap { $0 } + slidRows
            + [bottomIndicator?.text].compactMap { $0 }
        let moved = slidRanges(ranges, handler: handler, lineCount: slidRows.count)
            .map {
                (rowIndex: $0.rowIndex, yStart: $0.yStart + topOffset, height: $0.height,
                 linesCutAbove: $0.linesCutAbove, type: $0.type)
            }
        var runs = slidRuns(
            pulseRuns, handler: handler, lineCount: slidRows.count, topOffset: topOffset)
        // The indicators are chrome, not rows: the slide moves the rows past
        // them and leaves them where they are, so their runs sit at the first
        // and last assembled lines whatever the rows did.
        if let top = topIndicator?.animation { runs.append(top.shifted(byX: 0, y: 0)) }
        if let bottom = bottomIndicator?.animation {
            runs.append(bottom.shifted(byX: 0, y: assembled.count - 1))
        }
        var claims = slidClaims(
            rowClaims, handler: handler, lineCount: slidRows.count, topOffset: topOffset)
        // …and so do their claims: added after the slide, not fed through it (§43.3).
        if let top = topIndicator { claims += top.claims(atRow: 0) }
        if let bottom = bottomIndicator { claims += bottom.claims(atRow: assembled.count - 1) }
        return (assembled, moved, runs, claims)
    }

    /// The rows' own claims, moved exactly as ``slidRuns(_:handler:lineCount:topOffset:)``
    /// moves the runs — same slide, same indicator offset, same drop for a line that
    /// slid off screen. Beside that function rather than a second spelling of the
    /// arithmetic: a claim and the run on its own row disagreeing about where they are
    /// fades the wrong line, every frame.
    private func slidClaims(
        _ claims: [OpacityRegion], handler: ItemListHandler<SelectionValue>,
        lineCount: Int, topOffset: Int
    ) -> [OpacityRegion] {
        guard !claims.isEmpty else { return [] }
        return claims.compactMap { claim in
            var y = claim.offsetY
            if handler.overscrollState.excursion != 0 {
                guard let moved = handler.overscrollState.slidRange(
                    yStart: y, height: 1, lineCount: lineCount)
                else { return nil }
                y = moved.yStart
            }
            return claim.shifted(byX: 0, y: y + topOffset - claim.offsetY)
        }
    }

    /// One run per breathing line, moved by the overscroll slide the way
    /// ``slidRanges`` moves the row bands, and offset past the top indicator.
    private func slidRuns(
        _ pulseRuns: [RowRun], handler: ItemListHandler<SelectionValue>,
        lineCount: Int, topOffset: Int
    ) -> [AnimatedCellRun] {
        pulseRuns.compactMap { run in
            var y = run.y
            if handler.overscrollState.excursion != 0 {
                guard let moved = handler.overscrollState.slidRange(
                    yStart: y, height: 1, lineCount: lineCount)
                else { return nil }
                y = moved.yStart
            }
            guard !run.frames.isEmpty else { return nil }
            var placed = AnimatedCellRun(
                offsetX: run.x, offsetY: y + topOffset, width: run.width,
                frames: run.frames, frameTicks: run.frameTicks, clock: run.clock,
                alpha: run.alpha)
            placed.ground = run.ground
            placed.groundUnderStatedDefault = run.groundUnderStatedDefault
            return placed
        }
    }

    /// The vertical scrollbar cells for a list, one styled single-cell string per
    /// content line. Metrics are in *lines* (the user's spec — a five-line row
    /// scrolls as five units).
    ///
    /// Cost discipline: when every visible row is one line (the common case, and
    /// every windowed mega-list), line == row, so the extent is just the row count
    /// and nothing extra is materialised. Only a list actually showing a taller
    /// row sums the true line heights — and only because a bar is displayed; a
    /// `.hidden` list (the default) never reaches here at all.
    func listScrollbarCells(
        source: RowSource<SelectionValue>,
        origin: WindowOrigin,
        visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        contentHeight: Int,
        handler: ItemListHandler<SelectionValue>,
        context: RenderContext,
        palette: any Palette
    ) -> ClaimingColumn {
        let extentLines: Int
        let offsetLines: Int
        // The WINDOW's rows: every entry at or past the origin. Not the header
        // pinned over them (decisions A45), drawn ahead of the window under its
        // own index above the origin — taken for the window's first row, it put
        // the thumb's offset at the header, so the thumb sat still through a
        // section and jumped at the next, and the extent walk rendered every
        // row between the header and the window on every frame. Nor a reorder's
        // landing slot, whose sentinel index is below every row's.
        if visibleRows.allSatisfy({ $0.index < origin.offset || $0.row.buffer.height == 1 }) {
            extentLines = source.count
            offsetLines = origin.offset
        } else {
            // Reading an off-screen row's height means MATERIALISING and
            // rendering it — far dearer than the Table twin's wrap, and needed
            // only to place a thumb. So the visible rows (already rendered,
            // free to read) are exact and the rest follow
            // ``ScrollExtentPrecision``, each asked its height alone
            // (``LazyListRowContent/heightAlone``): one taller than the list
            // is not drawn a second time, at its own height, to be counted. A
            // line-granularity top clip adds its hidden lines to the offset,
            // so the thumb tracks fine wheel steps exactly at the top of the
            // travel.
            // DATA rows of the window only. A reorder decorates the window with a
            // landing slot carrying the sentinel index −1, and when that slot is
            // the last entry the upper bound came out `-1 + 1 == 0` against a
            // lower bound past it — an inverted Range, which traps. `Table`'s
            // twin takes its range from the handler for exactly this reason. And
            // a pinned header's index is above the window's (see above).
            let dataRows = visibleRows.filter { $0.index >= origin.offset }
            var onScreen: [Int: Int] = [:]
            onScreen.reserveCapacity(dataRows.count)
            for entry in dataRows { onScreen[entry.index] = entry.row.buffer.height }
            let visible =
                (dataRows.first?.index ?? origin.offset)
                ..< ((dataRows.last?.index).map { $0 + 1 } ?? origin.offset)
            // Everything that shapes an off-screen row's rendered height, so a
            // stale mean cannot outlive the layout that produced it (see
            // `extentProfileCache`). Content edits under an unchanged signature
            // are the documented estimate trade.
            var hasher = Hasher()
            hasher.combine(source.count)
            hasher.combine(context.availableWidth)
            hasher.combine(context.environment.scrollExtentPrecision)
            let signature = hasher.finalize()
            // Where every row's height is kept, the rows' data too (the
            // source's signature, already built): an off-screen row that grew
            // moves none of the above. An eager source has none, and keeps the
            // trade above.
            let precision = context.environment.scrollExtentPrecision
            let rows =
                ScrollExtentEstimator.keepsEveryHeight(count: source.count, precision: precision)
                ? source.signature : nil
            let cachedProfile: ScrollExtentProfile?
            let unchangedRow: ((Int) -> Bool)?
            if let held = handler.extentProfileCache, held.signature == signature {
                if held.rows == rows {
                    cachedProfile = held.profile
                    unchangedRow = nil
                } else if let oldRows = held.rows, let newRows = rows,
                    let eq = oldRows.elementEquality(with: newRows, count: source.count)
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
                visible: visible, count: source.count, topClip: origin.topClip,
                precision: precision,
                cached: cachedProfile, unchangedRow: unchangedRow,
                height: { onScreen[$0] ?? source.content(at: $0).heightAlone })
            if !context.isMeasuring, let profile = metrics.profile {
                handler.extentProfileCache = (signature: signature, rows: rows, profile: profile)
            }
            (extentLines, offsetLines) = (metrics.extent, metrics.offset)
        }

        // Kept on the handler with everything the cells are a function of, as
        // `ScrollViewHandler.verticalScrollbarMemo` keeps a scroll view's: each cell
        // is a full SGR spelling, and the inputs rarely move between frames. The
        // colours are all the palette's (compared by value where it can be) and
        // the bytes the depth's and the terminal report's; a list's bar never
        // pulses, so that input is a constant. Its arrow lifts under the pointer.
        let arrows = context.environment.scrollbarArrows
        let proportional = context.environment.scrollbarProportionalThumb
        // A flash (`scrollIndicatorsFlash`) lights the resting colours.
        let flash = handler.indicatorFlash.strength(context: context)
        let hoveredCell = handler.liftedBarCell
        let key = ScrollbarMemo<ClaimingColumn>.Key(
            length: contentHeight, extent: extentLines, viewport: contentHeight, offset: offsetLines,
            arrows: arrows, proportional: proportional,
            isFocused: false, isScrollEnabled: true, hoveredCell: hoveredCell,
            palette: ComparablePalette(palette), depth: ColorDepth.current,
            terminalColors: TerminalColors.current, cycle: nil, flash: flash,
            width: context.environment.scrollbarWidth, cornerTriangles: context.environment.cornerTrianglesFillTheCell)
        if let remembered = handler.verticalScrollbarMemo, remembered.key == key {
            handler.verticalScrollbarMemoHits &+= 1
            return remembered.bar
        }
        let bar = ScrollbarRenderer.verticalScrollbar(
            height: contentHeight, extent: extentLines, viewport: contentHeight, offset: offsetLines,
            arrows: arrows, proportional: proportional,
            colors: .resting(in: palette, flash: flash, hoveredCell: hoveredCell).spelled(context.textSpelling),
            width: context.environment.scrollbarWidth,
            cornerTriangles: context.environment.cornerTrianglesFillTheCell)
        handler.verticalScrollbarMemo = ScrollbarMemo(key: key, bar: bar, runs: [])
        return bar
    }

    /// Like ``composeRowLines`` but draws a vertical scrollbar (`bar`, one styled
    /// cell per content line) in the rightmost column instead of the "N more" text
    /// indicators. Each rendered line gets its own bar cell, so a tall row covers
    /// as many bar cells as it is lines tall.
    func composeScrollbarRowLines(
        visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        handler: ItemListHandler<SelectionValue>,
        origin: WindowOrigin,
        firstContentRowIndex: Int,
        listHasFocus: Bool,
        widths: (content: Int, rowLayout: Int),
        bar: ClaimingColumn,
        context: RenderContext,
        redraw: RedrawForecast = .none,
        glide: RowGlide? = nil
    ) -> (
        lines: [String], ranges: [VisibleRowRange], runs: [AnimatedCellRun],
        claims: [OpacityRegion], contentClaims: [Int: [OpacityRegion]]
    ) {
        let palette = context.environment.palette
        let style = context.environment.listStyle
        let contentHeight = bar.count
        let (contentRowWidth, rowLayoutWidth) = widths

        // Content-only row lines. The bar cell is merged in at the END, keyed by
        // absolute line index, so an overscroll slide moves the rows and leaves
        // the bar where it is.
        var lines: [String] = []
        var ranges: [VisibleRowRange] = []
        /// The breathing rows' lines and every frame of each, at their position
        /// among `lines` — turned into runs at the end, after the reorder clip
        /// and the overscroll slide (see composeRowLines).
        var pulseRuns: [RowRun] = []
        /// What the list itself painted on the rows and owes a blend for — the
        /// selection marks and the still backgrounds — travelling beside the runs
        /// because both are positioned by LINE and both take the same slide.
        var rowClaims: [OpacityRegion] = []
        /// By row index, placed by the attach — see `composeRowLines`.
        var contentClaims: [Int: [OpacityRegion]] = [:]
        // Seeded, not 0, or the stripes follow the window instead of the rows —
        // see `composeRowLines`.
        var contentRowIndex = firstContentRowIndex
        // A pinned header and the lines it covers — see `composeRowLines`.
        var pin = PinnedHeaderCover(origin: origin.offset, first: visibleRows.first, coversRows: !origin.headerAbove)
        // The hairline the row drawn last leaves — see `composeRowLines`.
        var hairlineAbove: ListRowSeparatorLine?
        for (rowIndex, row) in visibleRows {
            let state = RowDrawState.of(row: rowIndex, in: handler, listHasFocus: listHasFocus)
            let rendered = renderRow(
                row: row,
                at: rowIndex,
                state: state,
                rowWidth: rowLayoutWidth,
                contentRowIndex: contentRowIndex,
                style: style,
                context: context,
                palette: palette,
                hairlineAbove: state.isHighlighted ? nil : hairlineAbove,
                redraw: redraw
            )
            hairlineAbove = Self.hairline(below: row, isHighlighted: state.isHighlighted, in: context.environment)
            let scrollClip = rowIndex == origin.offset ? origin.topClip : 0
            let endsInRule = row.content.separatorLine?.takesRow == true && row.content.gapBelow == 0
            guard let covered = pin.cover(rowIndex, lines: rendered.lines.count - scrollClip, endsInRule: endsInRule) else {
                if row.type.countsAsStripedRow { contentRowIndex += 1 }
                hairlineAbove = nil
                continue
            }
            if let claims = rendered.contentClaims {
                contentClaims[rowIndex] = claims
            }
            // The top visible row enters partially and the bottom leaves
            // partially — see `clipRow`, which both paths share. The bar area's
            // height is a hard budget here whatever the granularity, because a
            // bar spends no line on indicators (the same `showsBar ||` shape the
            // Table uses); during a reorder hold it defers to the slot-aware
            // `clipReorderOverrun`, as `composeRowLines` does.
            var budget: Int?
            if handler.reorder == nil {
                let remaining = contentHeight - lines.count
                if remaining <= 0 { break }
                budget = remaining
            }
            let (styledLines, pulseFrames, childRuns, rowRegions) = clipRow(
                rendered, topClip: scrollClip + covered, budget: budget)
            pin.drew(rowIndex, lines: styledLines.count, endsInRule: endsInRule)
            let yStart = lines.count
            // An intrinsically over-wide row must not push the bar cell past
            // the interior (where the container clamp would cut the bar off);
            // hard-clip it to the content column, matching the container's
            // own clipping of over-wide rows on the bar-less path. A run's
            // frames go through the same fit, or the run would claim more
            // cells than its line occupies and paint over the bar.
            // Each line's width, where the row knows it (a still row's lines
            // are all the row's width; ``RenderedRow/lineWidth``), checked
            // against the measure it saves in debug builds — every test.
            let knownWidth = rendered.lineWidth
            func fitted(_ rowLine: String) -> String {
                assert(knownWidth == nil || knownWidth == rowLine.strippedLength, "a row line is not \(knownWidth ?? 0) wide")
                let width = knownWidth ?? rowLine.strippedLength
                guard width > contentRowWidth else {
                    return rowLine + String.spaces(contentRowWidth - width)
                }
                let (cut, cutWidth) = rowLine.ansiAwarePrefixWithWidth(
                    visibleCount: contentRowWidth, knownVisibleWidth: width)
                return cut + String.spaces(max(0, contentRowWidth - cutWidth))
            }
            for (offset, rowLine) in styledLines.enumerated() {
                lines.append(fitted(rowLine))
                if let frames = pulseFrames?[offset], let timing = rendered.pulseTiming {
                    pulseRuns.append(
                        RowRun(
                            y: yStart + offset, x: 0, width: contentRowWidth,
                            frames: frames.map(fitted),
                            frameTicks: timing.frameTicks, clock: timing.clock))
                }
            }
            // The row's own runs need no `fitted` pass — they were already
            // rejected in `renderRow` if they reached past the content column,
            // which is the same boundary the hard clip above enforces.
            pulseRuns += childRuns.map { $0.moved(to: yStart + $0.y) }
            if !rowRegions.isEmpty {
                rowClaims += rowRegions.map { $0.shifted(byX: 0, y: yStart) }
            }
            ranges.append((
                rowIndex: rowIndex, yStart: yStart, height: styledLines.count,
                linesCutAbove: covered, type: row.type))
            if row.type.countsAsStripedRow { contentRowIndex += 1 }
        }
        // Slot-aware overrun clip for a reorder hold (see composeRowLines).
        if handler.reorder != nil {
            clipReorderOverrun(
                lines: &lines, ranges: &ranges, pulseRuns: &pulseRuns,
                claims: &rowClaims, budget: contentHeight)
        }

        // Fill the area below the last row so the bar spans the full height.
        let blank = String.spaces(contentRowWidth)
        while lines.count < contentHeight { lines.append(blank) }
        glide?(&lines, &ranges, &pulseRuns, &rowClaims, contentHeight)

        // §1.5: slide the rows within the bar's span, then pair each with its
        // bar cell by absolute line index — the bar itself never moves, and
        // neither do its claims. Plain track below a bar shorter than the lines.
        let slid = handler.overscrollState.slid(lines, blank: blank)
        var bar = bar
        bar.fit(toCount: slid.count, field: ScrollbarColors.track(in: palette))
        return (
            zip(slid, bar.lines).map { $0 + $1 },
            slidRanges(ranges, handler: handler, lineCount: slid.count),
            slidRuns(pulseRuns, handler: handler, lineCount: slid.count, topOffset: 0),
            slidClaims(rowClaims, handler: handler, lineCount: slid.count, topOffset: 0)
                + bar.claims(atColumn: contentRowWidth),
            contentClaims)
    }

    /// A row's lines, its pulse frames and its own runs, clipped TOGETHER.
    ///
    /// The three have to move as one: a run is spliced over cells by position,
    /// so `pulseFrames[i]` must stay the frames of `lines[i]` and a run whose
    /// line was scrolled away must go with it. An off-by-one here repaints the
    /// row above or below, every tick, forever — which is why both assembly
    /// paths call this rather than each doing it, and drifting.
    ///
    /// - Parameters:
    ///   - topClip: Lines scrolled off above the viewport (the top visible row
    ///     only). Never the whole row: one line always survives.
    ///   - budget: Lines still available below, or `nil` when the caller clips
    ///     elsewhere (a reorder hold defers to `clipReorderOverrun`, which knows
    ///     not to clip through the slot).
    private func clipRow(
        _ rendered: RenderedRow, topClip: Int, budget: Int?
    ) -> (
        lines: [String], pulseFrames: [[String]]?, childRuns: [RowRun], claims: [OpacityRegion]
    ) {
        var lines = rendered.lines
        var pulseFrames = rendered.pulseFrames
        var childRuns = rendered.childRuns
        // Clipped with the lines, by the same arithmetic: a claim names a line by
        // index, so lines taken off the FRONT move every survivor down by as many.
        var claims = rendered.claims
        if topClip > 0 {
            // `max(0, …)` for totality, not because a zero-line row reaches here:
            // `clampTopClip()` runs on every render pass with THIS frame's row heights,
            // before the window resolves, and holds the stored clip inside the origin
            // row's height — which is zero for a row that renders nothing, so the clip
            // goes with the lines it was measured against. Left as `lines.count - 1`
            // alone, such a row would call `removeFirst(-1)`, which traps in release as
            // well, so this is what keeps a future reordering of those two steps from
            // being a crash rather than a misdraw.
            let clipped = min(topClip, max(0, lines.count - 1))
            lines.removeFirst(clipped)
            pulseFrames?.removeFirst(clipped)
            childRuns = childRuns.compactMap {
                $0.y >= clipped ? $0.moved(to: $0.y - clipped) : nil
            }
            if !claims.isEmpty {
                claims = claims.compactMap {
                    $0.offsetY >= clipped ? $0.shifted(byX: 0, y: -clipped) : nil
                }
            }
        }
        if let budget, lines.count > budget {
            let dropped = lines.count - budget
            lines.removeLast(dropped)
            pulseFrames?.removeLast(dropped)
        }
        // `filter` on the claims only when there are any: this runs per row per
        // frame, and the overwhelming majority of rows have none.
        return (
            lines, pulseFrames, childRuns.filter { $0.y < lines.count },
            claims.isEmpty ? claims : claims.filter { $0.offsetY < lines.count })
    }

    // Opacity as composition §54: a back clip left the list's own claims past the rows.
    /// Clips a reorder frame's overrun — away from the SLOT, never through it.
    ///
    /// WHICH end gives way, and by how much, is
    /// ``ItemListHandler/reorderOverrun(lineCount:budget:endsWithSlot:)``,
    /// shared with `Table.clipOverrun`; see it for the rule and for why the
    /// `max(1, budget)` floor this used to carry is gone. What is left here is
    /// the application, which is the List's own: its ranges, pulse runs and
    /// claims travel with the lines they describe, and one clipped away above
    /// the viewport goes with it.
    ///
    /// The claims were the one that did not. A cursor row the clip cut through
    /// left the claims its fill had on the lines cut past the rows — on the "N
    /// more below" line and the border — because `slidClaims` drops nothing when
    /// nothing is overscrolled.
    private func clipReorderOverrun(
        lines: inout [String], ranges: inout [VisibleRowRange],
        pulseRuns: inout [RowRun], claims: inout [OpacityRegion], budget: Int
    ) {
        let clip = ItemListHandler<SelectionValue>.reorderOverrun(
            lineCount: lines.count, budget: budget,
            endsWithSlot: ranges.last?.rowIndex == Self.reorderSlotRowIndex)
        let overrun = max(clip.front, clip.back)
        guard overrun > 0 else { return }
        if clip.front > 0 {
            lines.removeFirst(overrun)
            // The runs move with the lines they describe, and one clipped away
            // above the viewport goes with it.
            pulseRuns = pulseRuns.compactMap {
                $0.y >= overrun ? $0.moved(to: $0.y - overrun) : nil
            }
            // So do the claims: moved up with their lines, and cut where one spanned
            // the lines clipped away. Asked first — nearly every hold has none.
            if !claims.isEmpty {
                claims = claims.compactMap {
                    $0.shifted(byX: 0, y: -overrun)
                        .clipped(toColumns: 0..<Int.max, rows: 0..<lines.count)
                }
            }
            ranges = ranges.compactMap { range in
                let end = range.yStart + range.height - overrun
                guard end > 0 else { return nil }
                let moved = range.yStart - overrun
                let start = max(0, moved)
                // The first survivor is cut THROUGH: `start` is 0 where `moved` is
                // negative, and the difference is its own lines gone from its top —
                // which its payload must move by as well (§67).
                return (
                    rowIndex: range.rowIndex, yStart: start, height: end - start,
                    linesCutAbove: range.linesCutAbove + (start - moved), type: range.type)
            }
        } else {
            lines.removeLast(overrun)
            let cap = lines.count
            pulseRuns = pulseRuns.filter { $0.y < cap }
            if !claims.isEmpty {
                claims = claims.compactMap { $0.clipped(toColumns: 0..<Int.max, rows: 0..<cap) }
            }
            ranges = ranges.compactMap { range in
                guard range.yStart < cap else { return nil }
                return (
                    rowIndex: range.rowIndex, yStart: range.yStart,
                    height: min(range.height, cap - range.yStart),
                    linesCutAbove: range.linesCutAbove, type: range.type)
            }
        }
    }

    /// The row ranges after an overscroll slide, dropping any pushed off screen.
    private func slidRanges(
        _ ranges: [VisibleRowRange], handler: ItemListHandler<SelectionValue>, lineCount: Int
    ) -> [VisibleRowRange] {
        guard handler.overscrollState.excursion != 0 else { return ranges }
        return ranges.compactMap { range in
            guard
                let moved = handler.overscrollState.slidRange(
                    yStart: range.yStart, height: range.height, lineCount: lineCount)
            else { return nil }
            return (
                rowIndex: range.rowIndex, yStart: moved.yStart, height: moved.height,
                linesCutAbove: range.linesCutAbove + moved.cutAbove, type: range.type)
        }
    }

    /// Moves the rows the frame DREW to the front of `rows`, in the order of
    /// `ranges`, so that `rows[i]` is the row `ranges[i]` was drawn from: the
    /// pairing every `zip` over ``PopulatedRenderState`` reads.
    ///
    /// NOT "both come from one window walk, so they already line up". Both do,
    /// one range per row, but the composers then drop ranges and keep the rows,
    /// and two of them drop off the FRONT: a reorder hold's overrun when the slot
    /// is last (``clipReorderOverrun(lines:ranges:pulseRuns:claims:budget:)``), and a
    /// push past the bottom (``slidRanges(_:handler:lineCount:)``). Zipped by
    /// position after either, each surviving row carried the hit regions,
    /// overlays and opacity claims of a row further up, and the last rows' went
    /// nowhere. A drop off the END misplaced nothing, because `zip` stops at the
    /// shorter array — a budget `break`, a pull past the top, the overrun's back
    /// trim — though it did lose those rows' dialogs (below).
    ///
    /// Leans on what every producer KEEPS rather than on what it drops, because a
    /// slide also drops a zero-line row's range from the MIDDLE. The ranges are an
    /// in-order subsequence of the rows — appended walking them, and from then on
    /// only `map`ped and `compactMap`ped — and an index names one row: the window
    /// is a `Range`, and the slot's -1 goes in once.
    ///
    /// The rows no range was kept for are KEPT, after the drawn ones, not trimmed.
    /// Each was rendered, so a dialog it presents has already taken the keyboard,
    /// and `attachRowOverlays` still owes it a place on screen: the positional
    /// pairing gave the rows dropped off the front one by accident, and never gave
    /// those dropped off the end one at all.
    ///
    /// In place, and allocation-free on every path: the rare frame that has to
    /// move anything swaps elements, and the common one compares two integers.
    static func putDrawnRowsFirst(
        _ rows: inout [(index: Int, row: SelectableListRow<SelectionValue>)],
        pairedWith ranges: [VisibleRowRange]
    ) {
        // Debug builds check the whole pairing on every frame, so a producer that
        // one day reorders or invents a range fails the List suites instead of
        // quietly misplacing a row's payload. `assert` is not evaluated in release.
        defer {
            assert(
                rows.count >= ranges.count
                    && zip(ranges, rows).allSatisfy { $0.rowIndex == $1.index },
                "a row range is not beside the row it was drawn from")
        }
        // NOT a spot check that trusts the rest. The ranges are a subsequence of
        // the rows, so if the last range's row already sits at the last range's
        // position, they are the prefix and every row is beside its range. That is
        // every frame that dropped nothing ahead of a drawn row — one cut short at
        // the END included — and a frame with no range at all.
        guard let last = ranges.indices.last, last < rows.count,
            rows[last].index != ranges[last].rowIndex
        else { return }
        // NOT a stable partition: `swapAt` needs no scratch array, and all it gives
        // up is the order of the undrawn rows among themselves. The walk never
        // looks back — the next range's row can only lie after the last one matched.
        var drawn = 0
        for next in rows.indices where drawn < ranges.count && rows[next].index == ranges[drawn].rowIndex {
            rows.swapAt(next, drawn)
            drawn += 1
        }
    }
}
