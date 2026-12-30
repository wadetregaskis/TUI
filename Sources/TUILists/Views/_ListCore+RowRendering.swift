//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+RowRendering.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

extension _ListCore {
    // MARK: - Row Rendering

    /// What this frame knows about one row that changes how it is drawn.
    ///
    /// Three booleans travelling together rather than three parameters: they
    /// are all "the state of THIS row right now", they are all read from the
    /// handler at the same moment, and both assembly paths have to ask for the
    /// same three or drift.
    struct RowDrawState {
        let isFocused: Bool
        let isSelected: Bool
        /// The row's picture is still walking home to it, so it keeps its space
        /// and draws nothing in it — see ``ItemListHandler/returningRows``.
        let isReturningHome: Bool
        /// Where the rows report the colour they ask to be filled with
        /// (``ItemListHandler/rowBackgroundReports``).
        let reports: RowEditRestrictions?

        /// Whether the row is painted in the focus or the selection fill.
        var isHighlighted: Bool { isFocused || isSelected }

        /// The state of the row at `index` this frame, as the window's two
        /// assembly paths ask it.
        static func of(
            row index: Int, in handler: ItemListHandler<SelectionValue>, listHasFocus: Bool
        ) -> Self {
            Self(
                isFocused: handler.isCursorRow(index) && listHasFocus, isSelected: handler.isSelected(at: index),
                isReturningHome: handler.returningRows.contains(index), reports: handler.rowBackgroundReports)
        }

        // Q18 (a), owner, 2026-12-13: the list paints the colour, under its highlights.
        /// The colour `row`, list row `index`, asks to be filled with by
        /// `.listRowBackground(_:)`, which it reports as it renders, so it is
        /// rendered first: it draws no fill of its own
        /// (`ListRowBackgroundReporter`).
        @MainActor
        func tint(of row: SelectableListRow<SelectionValue>, at index: Int) -> Color? {
            guard let reports else { return nil }
            _ = row.buffer
            return reports.rowBackgrounds[index]
        }
    }

    // Decisions A-D6L-2: the hairline next to a highlight is a look call left to the owner.
    /// The hairline `row`, just drawn, leaves along the top of the row drawn
    /// after it: its separator, where that is a hairline and the terminal
    /// draws one. None from a row painted in the focus or selection fill, nor
    /// into one (at the call): a line across a highlight reads as a seam in
    /// it. Whether macOS draws one there is unmeasured, so this is TUI's own
    /// choice. None where the list may draw no picture either
    /// (`EnvironmentValues.canDrawListHairlines`).
    static func hairline(
        below row: SelectableListRow<SelectionValue>, isHighlighted: Bool, in environment: EnvironmentValues
    ) -> ListRowSeparatorLine? {
        guard environment.canDrawListHairlines, !isHighlighted,
            let line = row.content.separatorLine, line.isHairline
        else { return nil }
        return line
    }

    /// A row's `lines` with the first one's cells marked for `hairline`, the
    /// separator of the row above (`HairlineMarker`): across the content the
    /// rule would have run across, for the writer to place the line on.
    private static func marking(
        _ lines: [String], for hairline: ListRowSeparatorLine?, rowWidth: Int, palette: any Palette,
        surface: Color
    ) -> [String] {
        guard let hairline, !lines.isEmpty else { return lines }
        var marked = lines
        marked[0] = hairline.markingHairline(
            on: lines[0], offset: Self.rowGutter / 2, width: max(0, rowWidth - Self.rowGutter), palette: palette,
            surface: surface)
        return marked
    }

    /// The background `row`, list row `index`, is drawn on: its own, where it
    /// names one (the reorder slot), else the one its type, its state and its
    /// colour ask for.
    private func background(
        of row: SelectableListRow<SelectionValue>, at index: Int, state: RowDrawState, contentRowIndex: Int,
        style: any ListStyle, context: RenderContext, palette: any Palette
    ) -> RowBackground {
        guard case .none = row.backgroundOverride else { return row.backgroundOverride }
        return rowBackground(
            rowType: row.type, isFocused: state.isFocused, isSelected: state.isSelected,
            tint: state.tint(of: row, at: index),
            contentRowIndex: contentRowIndex, style: style, context: context, palette: palette)
    }

    /// The line `offset` lines into `row`'s lines on the list's own ground,
    /// with the width of what it draws: the separator's rule first, where it
    /// takes a line, then the blank gap before the next row
    /// (`listRowSpacing(_:)`, `listSectionSpacing(_:)`).
    ///
    /// On the list's own ground, whatever the row's fill: a separator and a gap
    /// are between rows, not part of one. Painted in the row's fill, a selected
    /// or focused row's highlight ran on over the rule under it, and read as a
    /// row a line taller than its content.
    private func groundLine(
        _ offset: Int, of row: SelectableListRow<SelectionValue>, rowWidth: Int, context: RenderContext
    ) -> (line: String, width: Int) {
        guard offset == 0, let separator = row.content.separatorLine, separator.takesRow else {
            return (renderPlainLine(line: "", lineLength: 0, rowWidth: rowWidth, backgroundColor: nil, gutter: " "), 0)
        }
        let rule = separator.drawn(
            width: max(0, rowWidth - Self.rowGutter), palette: context.environment.palette,
            surface: context.environment.enclosingSurface)
        let line = renderPlainLine(
            line: rule, lineLength: rule.strippedLength, rowWidth: rowWidth, backgroundColor: nil, gutter: " ")
        return (line, rule.strippedLength)
    }

    func renderRow(
        row: SelectableListRow<SelectionValue>,
        at rowIndex: Int,
        state: RowDrawState,
        rowWidth: Int,
        contentRowIndex: Int,
        style: any ListStyle,
        context: RenderContext,
        palette: any Palette,
        hairlineAbove: ListRowSeparatorLine? = nil,
        redraw: RedrawForecast = .none
    ) -> RenderedRow {
        let background = background(
            of: row, at: rowIndex, state: state, contentRowIndex: contentRowIndex, style: style, context: context, palette: palette)

        // The mark for the one-cell gutter every row already reserves — the
        // same answer the `Table` puts in its own, from the same place, because
        // an empty gutter beside a filled one was the whole of the
        // inconsistency. On the FIRST line only, as the badge is: a tall row is
        // one entry in the list, and one entry earns one mark.
        let indicator =
            row.isSelectable
            ? RowSelectionIndicator.forRow(
                isFocused: state.isFocused, isSelected: state.isSelected,
                context: context, palette: palette)
            : RowSelectionIndicator(glyph: " ", color: palette.foregroundTertiary)
        let gutter =
            indicator.isBlank
            ? " " : ANSIRenderer.colorize(indicator.glyph, foreground: indicator.color.opaqueSpelling)

        // Check for badge on the row (only for content rows, on first line only)
        let (badge, badgeInk) = drawnBadge(of: row, context: context, palette: palette)
        // Where its glyphs land, worked out once: the claim below and the bytes in
        // `renderLineWithBadge` have to name the same cells, and a badge is the one
        // text a list row draws ITSELF rather than taking from its content buffer.
        let badgeColumns =
            if let badge, !badgeInk.isOpaque {
                badgePlacement(line: row.buffer.lines.first ?? "", badge: badge, rowWidth: rowWidth, gutterCells: 1)
                    .columns
            } else {
                0..<0
            }

        // Opacity as composition §96.1: a list row's own fill.
        /// The row's content, with its fades spent against the fill the row paints
        /// under it: once for a still fill, per colour for a breath.
        let content = ListRowContent(row.buffer, background: background, palette: palette)
        /// Where the lines on the list's own ground start: the separator's
        /// rule, if it takes one, then the gap before the next row.
        let groundStart = row.buffer.lines.count - row.content.groundLines
        var builder = RowLineBuilder(
            row: row, rowWidth: rowWidth, indicator: indicator, badge: badge, badgeColumns: badgeColumns,
            badgeInk: badgeInk, gutter: gutter, content: content, groundStart: groundStart,
            hairlineAbove: hairlineAbove, context: context, palette: palette)

        // Opacity as composition §69.4: where a dropped run degrades.
        /// The row content's own runs, moved past the leading pad this renderer
        /// adds, as far as the row keeps the cells they were drawn over:
        ///
        /// - **Short of the row's width.** A run that would extend beyond the cells
        ///   the row occupies paints over the scrollbar or the border.
        /// - **Short of the badge, on a badged line**, whose content is truncated to
        ///   make room — after which a column no longer means what the child said
        ///   it meant.
        ///
        /// What is cut off is dropped, and a dropped run is a FROZEN animation: a
        /// producer that leaves a run behind stops asking to be re-rendered. What it
        /// said about ALPHA is left behind.
        ///
        /// The badged line is fitted only for a row with a run on it: the fit is a
        /// second derivation beside the one the line is drawn through, and nearly no
        /// badged row carries a run.
        let carried = Self.carriedChildRuns(
            of: content.drawn, rowWidth: rowWidth,
            badgedLine: badge.map { badge in
                { badgedLineFit(content.drawn.lines.first ?? "", badge: badge, rowWidth: rowWidth) }
            })
        let childRuns = carried.runs
        // A run cut short of an ellipsis its frames move asks for a render at each of
        // its steps, which draws the ellipsis where that frame puts it. Under a token of
        // the row's own: the context is the list's, and a wake is kept per token, so one
        // token for the list kept only the last row's steps, and a row stepping apart
        // from it held its ellipsis between them.
        if !carried.stepping.isEmpty {
            context.requestWake(
                token: "list-truncated-run-\(context.identity.path)-\(rowIndex)",
                forNextStepOf: carried.stepping.map { ($0.clock, $0.frameTicks) })
        }
        let droppedRunClaims = cutToBadgedContent(
            carried.droppedClaims, of: row, badge: badge, rowWidth: rowWidth)

        // A row whose picture is still walking back to it keeps its space and
        // draws nothing in it — see ``ItemListHandler/returningRows``. Blanked
        // from the FINISHED lines rather than short-circuited above, so the
        // blank is exactly as wide as the row it stands in for, gutter and
        // badge column included, whatever this renderer did to get there.
        // Nothing animates: a run would paint over the blank on its next tick.
        guard !state.isReturningHome else {
            return RenderedRow(
                lines: builder.lines(over: nil, in: self).map { String.spaces($0.strippedLength) },
                pulseFrames: nil, childRuns: [])
        }
        if let pulsed = pulseRenderedRow(
            builder: &builder, background: background, carried: carried,
            droppedRunClaims: droppedRunClaims, redraw: redraw, context: context)
        {
            return pulsed
        }
        // Two equal ends are a still row, however many frames the cycle has — see
        // `RowBackground.pulseColors`.
        let fill = background.claimableFill
        // A reversal states its own pair and closes itself, so its lines are painted
        // rather than handed a colour to persist under their resets; everything else
        // takes the colour (``RowBackground/stillLines(_:)``).
        return spentOnReversal(
            RenderedRow(
                lines: background.stillLines { builder.lines(over: $0, in: self) },
                pulseFrames: nil, childRuns: Self.grounding(childRuns, on: background),
                claims: Self.cuttingTranslucentFill(builder.claims(over: fill), fill: fill, rowWidth: rowWidth) {
                    builder.lines(over: nil, in: self)
                },
                // After the lines, which set the widest; a badged line is laid out apart.
                contentClaims: content.claims(leaving: droppedRunClaims),
                lineWidth: badge == nil && builder.widestContent <= rowWidth - 2 ? rowWidth : nil),
            of: background, row: row, badge: badge, rowWidth: rowWidth, palette: palette)
    }

    /// Holds the per-row state captured by ``renderRow``'s line, claim, and
    /// pulse-frame builders.
    @MainActor private struct RowLineBuilder {
        let row: SelectableListRow<SelectionValue>
        let rowWidth: Int
        let indicator: RowSelectionIndicator
        let badge: DrawnBadge?
        let badgeColumns: Range<Int>
        let badgeInk: Color
        let gutter: String
        let content: ListRowContent
        let groundStart: Int
        let hairlineAbove: ListRowSeparatorLine?
        let context: RenderContext
        let palette: any Palette
        /// The widest content line laid in this row, read as the lines are made:
        /// where it leaves the gutter and a cell of padding, every line is the
        /// row's width exactly (``RenderedRow/lineWidth``).
        var widestContent = 0

        /// The mark, the badge and the fill this row owes, per line (``rowClaims(over:lines:rowWidth:indicator:badgeColumns:badgeInk:)``).
        /// Over every line but a separator's and the gap's after it, which are
        /// drawn on the list's own ground (below).
        func claims(over backgroundColor: Color?) -> [OpacityRegion] {
            _ListCore.rowClaims(
                over: backgroundColor, lines: row.buffer.lines.count - row.content.groundLines,
                rowWidth: rowWidth, indicator: indicator, badgeColumns: badgeColumns, badgeInk: badgeInk)
        }

        /// The row's lines over a given background — the ONE description of what
        /// this row looks like, called once for the frame on screen and once per
        /// point of a pulse for the runs that replay it.
        mutating func lines(over backgroundColor: Color?, in core: _ListCore) -> [String] {
            let drawn = content.lines(over: backgroundColor).enumerated().map { lineIndex, line in
                if lineIndex >= groundStart {
                    let ground = core.groundLine(lineIndex - groundStart, of: row, rowWidth: rowWidth, context: context)
                    widestContent = max(widestContent, ground.width)
                    return ground.line
                }
                if let badge, lineIndex == 0 {
                    return core.renderLineWithBadge(
                        line: line, badge: badge, rowWidth: rowWidth, backgroundColor: backgroundColor,
                        ink: badgeInk, gutter: gutter, bold: context.environment.legibilityWeight.drawsPlainBold)
                } else {
                    // Its width from the content's buffer, which mostly knows it:
                    // `line` is that buffer's row, or the same cells spent on a fill.
                    let lineLength = row.buffer.knownWidth(ofRow: lineIndex, line: line)
                    widestContent = max(widestContent, lineLength)
                    return core.renderPlainLine(
                        line: line, lineLength: lineLength, rowWidth: rowWidth, backgroundColor: backgroundColor,
                        gutter: lineIndex == 0 ? gutter : " ")
                }
            }
            // The hairline of the row above, along this row's top — here, in
            // the one description of the row, so every point of a pulse
            // carries the mark the frame on screen does; a drag's copy is
            // drawn from the row's own buffer and carries none.
            return _ListCore.marking(drawn, for: hairlineAbove, rowWidth: rowWidth, palette: palette, surface: context.environment.enclosingSurface)
        }

        /// One frame of the breath, over its fill, or reversed (a 16-colour breath's
        /// other end, or without colour, by weight) with the content's fades spent
        /// against it.
        mutating func frame(_ paint: RowBackground.Paint, in core: _ListCore) -> [String] {
            core.spentOnReversedFrame(
                paint.lines { lines(over: $0, in: core) }, of: paint, row: row, badge: badge, rowWidth: rowWidth,
                palette: palette)
        }
    }

    /// Builds the breathing row's ``RenderedRow`` when `background` pulses, or
    /// returns `nil` for a still row.
    private func pulseRenderedRow(
        builder: inout RowLineBuilder,
        background: RowBackground,
        carried: (runs: [RowRun], droppedClaims: [OpacityRegion], stepping: [AnimatedCellRun]),
        droppedRunClaims: [OpacityRegion],
        redraw: RedrawForecast,
        context: RenderContext
    ) -> RenderedRow? {
        guard let paints = background.framePaints, let timing = background.pulseTiming else { return nil }
        let childRuns = carried.runs
        // A breathing row repaints its WHOLE line every tick, so a narrower run
        // on the same line would be overwritten by it — two animations claiming
        // one cell, and the wider one wins. The row's own runs are dropped for
        // the duration, which is the cursor row only.
        //
        // And then something has to move them, because a producer that left a
        // run behind is no longer asking to be re-rendered — that is the whole
        // point of leaving one. So the list takes over the asking on the
        // dropped runs' behalf: one render at the soonest of their next steps,
        // each on the clock it would have advanced on, and the frame that render
        // produces asks for the step after. A spinner on the cursor row costs a
        // render per step it takes, and only while the cursor is on its row.
        //
        // It used to ask for a 20 Hz grid instead: a whole-screen render twenty
        // times a second for a 7-tick spinner that changes under nine times, on a phase
        // anchored at whichever frame first asked rather than at the run's steps.
        context.requestWake(
            token: "list-dropped-run-\(context.identity.path)",
            forNextStepOf: childRuns.map { ($0.clock, $0.frameTicks) })
        let step = background.stepNow % max(1, paints.count)
        // A list drawn again before the breath next steps would never have one of
        // its runs replayed: that render draws the row afresh, at whatever step the
        // breath has reached by then (`RedrawForecast`). So only the frame on screen
        // is built, and the row is that frame with no run — the lines and the claims
        // exactly as the breathing row's. A row with a live preview in it draws its
        // list every tick, and the breath's other fifteen frames, each its lines
        // rebuilt and its content's fades spent again, were a tenth of such a list's
        // frame (`app-shapes/timeline-list`).
        //
        // Not for a row whose content animates — a spinner, any run of its own, kept
        // or cut short of an ellipsis. Its runs are dropped under the breath, and the
        // breath's run is what carries their line between renders. And the wake the
        // row asks for them would satisfy the forecast by itself, so the row would
        // leave no run at all on the strength of its own spinner's steps rather than
        // of anything else drawing the list. Such a row builds its breath whole, as
        // it did before the forecast.
        if !paints.isEmpty, childRuns.isEmpty, carried.stepping.isEmpty,
            redraw.outruns(nextStepOf: [(timing.clock, timing.frameTicks)], in: context)
        {
            return RenderedRow(
                lines: builder.frame(paints[step], in: self), pulseFrames: nil, claims: builder.claims(over: nil),
                contentClaims: builder.content.claims(leaving: droppedRunClaims))
        }
        // Each paint drawn once (``drawingEachPaintOnce(_:_:)``). Transposed to
        // line-major below, because that is how the runs are asked for: one run per
        // LINE, carrying that line at every point of the cycle.
        let perStep = Self.drawingEachPaintOnce(paints) { builder.frame($0, in: self) }
        // A breathing fill claims nothing and needs to: `accentFillPulse` spends a
        // translucent tint's alpha against the page at both ends (§29), so every
        // frame states a concrete colour. The MARK still claims — it is drawn into
        // the line the run replaces, and `resolvingOpacity` re-blends a covered run's
        // frames through the claim.
        //
        // And the runs it drops leave what they said about alpha, as a run dropped on
        // geometry does (§69.4). A run stating its alpha per frame — a
        // `.border(AnimatedColor)` at several alphas — is the only statement about its
        // cells, and these lines are its drawn frame at the opaque spelling: without
        // this the cursor row's border drew at full strength while every other row's
        // faded.
        return RenderedRow(
            lines: perStep[step],
            pulseFrames: (0..<builder.row.buffer.lines.count).map { line in perStep.map { $0[line] } },
            pulseTiming: timing,
            claims: builder.claims(over: nil),
            contentClaims: builder.content.claims(leaving: droppedRunClaims + childRuns.flatMap(\.leftBehind)))
    }

    /// `frame` of each of a breath's `paints`, in cycle order, drawn once a paint.
    ///
    /// A breath comes back down through the colours it went up through, so about
    /// half its frames repeat one before them; every step showing a paint shares the
    /// lines drawn for it, as the content's fades are spent once a colour
    /// (`ListRowContent`). A pulse between ends a 256-colour terminal rounds together
    /// repeats more.
    private static func drawingEachPaintOnce(
        _ paints: [RowBackground.Paint], _ frame: (RowBackground.Paint) -> [String]
    ) -> [[String]] {
        var drawn: [(paint: RowBackground.Paint, lines: [String])] = []
        return paints.map { paint in
            if let known = drawn.first(where: { $0.paint == paint }) { return known.lines }
            let lines = frame(paint)
            drawn.append((paint, lines))
            return lines
        }
    }

    /// A row's rendered lines, plus — when its background breathes — every frame
    /// of each line, ready to become an ``AnimatedCellRun`` once the caller
    /// knows where on screen the line ended up.
    struct RenderedRow {
        let lines: [String]
        /// `pulseFrames[line][step]`, or `nil` for a row that does not animate.
        let pulseFrames: [[String]]?
        /// The frame duration and clock `pulseFrames` step on: the cycle's, carried
        /// to where the runs are built rather than assumed there.
        var pulseTiming: IndicatorCycleTiming?
        /// Runs the row's OWN content left behind — a spinner, a blinking
        /// cursor, a pulsing badge — with `line` an index into ``lines`` and `x`
        /// already past the row's leading pad. Empty for the overwhelming
        /// majority of rows.
        var childRuns: [RowRun] = []

        /// What the LIST itself painted on these lines and owes a blend for: the
        /// selection mark, and a still background. `offsetY` indexes ``lines``.
        ///
        /// Not the row's content — that is a child buffer with its own regions, which
        /// the attach already carries up (``contentClaims``). These are the two things the list
        /// draws around it, from the same derivation `Table` calls.
        var claims: [OpacityRegion] = []

        // Opacity as composition §69.4: where a dropped run degrades.
        /// What the row's CONTENT owes in opacity, in the ROW BUFFER's coordinates,
        /// where that is not simply its buffer's own regions — `nil` for nearly every
        /// row, which is exactly those. Attached in their place: today, the buffer's
        /// own followed by what its child runs said about ALPHA for the ones this row
        /// kept the lines of and dropped, the order the resolver needs.
        var contentClaims: [OpacityRegion]?

        /// The visible width of every line in ``lines`` and every frame of
        /// ``pulseFrames``, where the row knows them all to be one — so the list
        /// need not measure each again to fit it to its column — or `nil`.
        var lineWidth: Int?
    }

    // A run that did not fit was dropped whole until 2026-09-26.
    // Opacity as composition §69.4: where a dropped run degrades.
    /// One animated run positioned within the lines being assembled: `y` is the
    /// index of the line it sits on, and everything else is what the run will
    /// carry once that line's final position is known.
    ///
    /// Both kinds of run travel as this — a whole-line pulse (`x == 0`, `width`
    /// the row's width) and a row's own narrow run — because every clip, the
    /// reorder overrun and the overscroll slide all key on `y` alone. One
    /// pipeline rather than two that have to be kept in step.
    /// A child buffer's runs as this row can carry them, and what the parts it cannot
    /// leave behind.
    ///
    /// A run is dropped for two different reasons and they want different answers. Not
    /// ANIMATING is the same filter `RenderLoop` applies before keeping a frame's runs:
    /// a still run holds the animation clock open forever to repaint a picture that
    /// cannot change, and it has nothing to leave. Not FITTING is geometry — past the
    /// row's width, or past what a badged row's first line keeps of the content — and
    /// there the run is CUT to the cells that fit, as a clipping container cuts one: the
    /// columns it keeps mean what the child said they meant. Dropped whole, a spinner
    /// on a badged row would freeze at the glyph it was drawn with,
    /// since a producer that leaves a run stops asking to be rendered.
    ///
    /// The row's lines are carried through where the cut-off cells' runs are not, so a
    /// run stating its alpha per frame would take the only statement about those cells
    /// with it, and they would render at full strength. That part degrades to what a
    /// static claim would have said: right at the frame the render drew, frozen
    /// after. A badged line's regions leave here whole, and `renderRow` cuts them to the
    /// content the badge kept, being the only one that knows where that ends.
    ///
    /// A truncated badged line ends in an ellipsis the child never drew, in the state
    /// its cut leaves open, after the trailing blanks the cut drops. A run whose cells
    /// are at the cut can move it from frame to frame: its ink, where the cut falls
    /// inside the run, and its column, where a frame leaves a blank there. So each run
    /// that reaches the cut is asked what each of its frames makes of the ellipsis, the
    /// line cut as the row cuts it with that frame in it
    /// (``BadgedLineFit/ellipsis(following:)``). Where the ellipsis only changes its
    /// state, the run is carried over it too, each frame ending in its own; cut short
    /// of it, the run moved and the ellipsis kept the drawn frame's ink. Where it
    /// changes its column, no run can draw it, and the run is cut short of the
    /// leftmost and asks for a render at each of its steps (`stepping`), which draws
    /// the ellipsis where that frame puts it.
    ///
    /// - Parameter badgedLine: How a badged first line is fitted, asked for the first
    ///   time a run sits on it; `nil` for a row with no badge.
    private static func carriedChildRuns(
        of buffer: FrameBuffer, rowWidth: Int, badgedLine: (() -> BadgedLineFit)?
    ) -> (runs: [RowRun], droppedClaims: [OpacityRegion], stepping: [AnimatedCellRun]) {
        var runs: [RowRun] = []
        var droppedClaims: [OpacityRegion] = []
        var stepping: [AnimatedCellRun] = []
        // Fitted the first time a run sits on the badged line, and only then.
        var fitted: BadgedLineFit?
        for run in buffer.animatedCells where run.offsetY < buffer.lines.count {
            guard run.isAnimating else { continue }
            // Short of the row's edge past its one-cell gutter, and on a badged line
            // short of what the badge keeps.
            var fits = max(0, rowWidth - 1)
            var carried = run
            if run.offsetY == 0, let badgedLine {
                let line = fitted ?? badgedLine()
                fitted = line
                fits = min(fits, line.kept)
                switch line.ellipsis(following: run) {
                case .still:
                    break
                case .restyled(let frames, let ellipsis):
                    // Over the ellipsis too, each frame ending in its own.
                    if let upTo = run.clipped(toColumns: 0..<(ellipsis + 1)) {
                        fits = ellipsis + 1
                        carried = upTo.replacingFrames(frames, alpha: upTo.alpha)
                    }
                case .moved(let leftmost):
                    fits = min(fits, leftmost)
                    stepping.append(run)
                }
            }
            let end = run.offsetX + run.width
            guard run.width > 0, end > fits else {
                if run.width > 0 { runs.append(.placed(carried, pastTheGutter: 1)) }
                continue
            }
            // The part that fits, where it still animates; what is cut off leaves what
            // it said about its cells' alpha. A run with no part that fits leaves it all.
            let kept = carried.clipped(toColumns: 0..<fits).flatMap { $0.isAnimating ? $0 : nil }
            if let kept { runs.append(.placed(kept, pastTheGutter: 1)) }
            if let cutOff = kept == nil ? run : run.clipped(toColumns: fits..<end), let alpha = cutOff.alpha {
                droppedClaims += alpha.drawnRegions(forRunAt: cutOff.offsetX, offsetY: cutOff.offsetY)
            }
        }
        return (runs, droppedClaims, stepping)
    }

    /// A badged first line as the row fits it beside the badge (`badgePlacement`), for
    /// the runs on it.
    private struct BadgedLineFit {
        /// The content's line, as the row draws it.
        let line: String
        /// The line fitted beside the badge: truncated to `budget`, or as it is.
        let fitted: String
        /// The width a line too wide for the row is truncated to: the columns it keeps
        /// before the ellipsis, and the ellipsis.
        let budget: Int

        /// What a run's frames make of the ellipsis a truncated line ends in.
        enum Ellipsis {
            /// Nothing: every frame leaves it where and as the line draws it.
            case still
            /// Its state, in the column `ellipsis`: each frame of the run, from its first
            /// cell up to and including the ellipsis, as the line is cut with it in.
            case restyled(frames: [String], ellipsis: Int)
            /// Its column: a frame ends on a blank the cut drops, and the ellipsis moves
            /// left over it, as far as `leftmost`.
            case moved(leftmost: Int)
        }

        /// The column of the ellipsis a truncated line ends in, or `nil` where the line
        /// fits whole.
        var ellipsis: Int? { fitted == line ? nil : max(0, fitted.strippedLength - 1) }

        /// How many of the line's columns keep the cells the child drew there: the
        /// content fitted, short of the ellipsis, which the child never drew.
        var kept: Int { ellipsis ?? fitted.strippedLength }

        /// What `run`'s frames make of the ellipsis. Asked only of a run at the cut: one
        /// that ends before the ellipsis the line draws has a cell of the line's own
        /// after it, which no frame moves, and one that starts past the ellipsis's
        /// column has nothing of its own kept. One that starts IN that column has none
        /// of its cells kept, but the cut keeps every escape before the cell it stops
        /// at, the frame's opening one among them, and the ellipsis is drawn in the
        /// state they leave: taken for a run the cut leaves alone, it was dropped, and
        /// the ellipsis held the drawn frame's colour while a render gave it each
        /// frame's.
        ///
        /// A run the cut falls inside is cut as the line is, with each frame in it —
        /// verbatim, since the cut is inside the frame's own bytes — and its frames say
        /// the ellipsis's state, or its column where one leaves a blank at the cut. A
        /// run that ENDS inside what the cut keeps moves the ellipsis only where a frame
        /// ends on a blank with nothing after it, which the cut drops with whatever
        /// blanks the line has before it; how far depends on bytes past the frame that
        /// a splice of it restates, so every such run is taken to move it. A frame that
        /// ends in an escape after its blank — every styled one, closed by its reset —
        /// keeps the blank: the cut keeps the escape, and the escape shields it.
        func ellipsis(following run: AnimatedCellRun) -> Ellipsis {
            let end = run.offsetX + run.width
            guard let ellipsis, run.offsetX < budget, end >= ellipsis else { return .still }
            guard end > budget - 1 else {
                return run.frames.contains { $0.last == " " } ? .moved(leftmost: run.offsetX) : .still
            }
            var cuts: [String] = []
            cuts.reserveCapacity(run.frames.count)
            var leftmost = ellipsis
            for frame in run.frames {
                let cut = FrameBuffer.splicing(frame, into: line, atColumn: run.offsetX).truncatedToWidth(max(1, budget))
                leftmost = min(leftmost, max(0, cut.strippedLength - 1))
                cuts.append(cut)
            }
            guard leftmost == ellipsis, cuts.allSatisfy({ $0.strippedLength == ellipsis + 1 }) else {
                return .moved(leftmost: leftmost)
            }
            let cells = ellipsis + 1 - run.offsetX
            return .restyled(
                frames: cuts.map { $0.ansiAwareSlice(visibleStart: run.offsetX, visibleCount: cells) },
                ellipsis: ellipsis)
        }
    }

    // Decisions B72: the badge's prominence, as measured.
    /// The badge `row` draws on its first line, in its capsule (``ListBadgeCapsule``),
    /// and the ink its text is drawn in — `nil` for a row with none to show (only a
    /// content row draws one). Both by the prominence written around the row's own
    /// `.badge(_:)`, else the one in the list's environment — the environment the
    /// badge is written in, as measured: the claim and the bytes both
    /// draw in it.
    private func drawnBadge(
        of row: SelectableListRow<SelectionValue>, context: RenderContext, palette: any Palette
    ) -> (badge: DrawnBadge?, ink: Color) {
        guard let value = row.badge, !value.isHidden, row.isSelectable else {
            return (nil, context.environment.badgeProminence.badgeInk(in: palette))
        }
        let prominence = row.badgeProminence ?? context.environment.badgeProminence
        let capsule = ListBadgeCapsule(prominence: prominence, environment: context.environment)
        return (
            DrawnBadge(
                value: value.spelled(as: context.textSpelling, keepingEscapes: context.environment.textKeepsEscapeSequences), capsule: capsule,
                isIncreased: prominence == .increased),
            capsule.textInk(prominence.badgeInk(in: palette))
        )
    }

    /// How a badged first line, `line`, is fitted beside `badge`, for its runs: by the
    /// derivation the line is drawn through (`badgePlacement`).
    private func badgedLineFit(_ line: String, badge: DrawnBadge, rowWidth: Int) -> BadgedLineFit {
        let placement = badgePlacement(line: line, badge: badge, rowWidth: rowWidth, gutterCells: 1)
        return BadgedLineFit(line: line, fitted: placement.fitted, budget: placement.budget)
    }

    // The hole in the cursor row: `Opacity as composition.md` §86.1.
    /// `rendered` — a still row, drawn — with its content's fades spent against the
    /// row's REVERSAL where the row reverses (`FrameBuffer.resolvingOpacity(onReversal:
    /// palette:)`), over the finished lines and the runs grounded on them, and so
    /// claiming nothing more for its content; any other row as it is.
    ///
    /// The reversal is behind every fade inside the row, and it is spent after the
    /// row is drawn because the row restates its reversal after every reset of every
    /// line it paints: spent before the painting, the row would reverse the spent
    /// cells a second time. Carried up past it instead, a label faded below one half
    /// met the reversal's field at the root as its own and lost it to the page — a
    /// hole in the cursor row.
    private func spentOnReversal(
        _ rendered: RenderedRow, of background: RowBackground, row: SelectableListRow<SelectionValue>,
        badge: DrawnBadge?, rowWidth: Int, palette: any Palette
    ) -> RenderedRow {
        // The content's claims as the attach would carry them: its own, then what its
        // dropped runs left. Asked first, so a reversed row with nothing fading in it —
        // nearly every one — builds nothing.
        let claims = rendered.contentClaims ?? row.buffer.opacityRegions
        guard case .reversed(let ink, _) = background,
            FrameBuffer.fadesOnWhatIsBehind(claims, runAlphas: rendered.childRuns.lazy.map { $0.alpha })
        else { return rendered }
        // Past the gutter every row line opens with.
        var painted = FrameBuffer(lines: rendered.lines)
        painted.opacityRegions = cutToBadgedContent(claims, of: row, badge: badge, rowWidth: rowWidth)
            .map { $0.shifted(byX: 1, y: 0) }
        painted.animatedCells = rendered.childRuns.map { $0.cellRun }
        let spent = painted.resolvingOpacity(onReversal: ink.opaqueSpelling, palette: palette)
        return RenderedRow(
            lines: spent.lines, pulseFrames: nil, childRuns: spent.animatedCells.map { .placed($0) },
            claims: rendered.claims, contentClaims: [])
    }

    /// `drawn`, a frame of a breathing row, with the content's fades spent against it
    /// where it is reversed, as ``spentOnReversal(_:of:row:badge:rowWidth:palette:)``
    /// spends a still reversal's; a filled frame as it is, the content having spent
    /// its fades over the fill itself.
    ///
    /// The row's OWN claims, not the content's: the content spent its fades against
    /// the fill of the frame drawn now and kept none, and a reversed frame drops the
    /// colours they were spent into anyway — the claims are all it needs.
    private func spentOnReversedFrame(
        _ drawn: [String], of paint: RowBackground.Paint, row: SelectableListRow<SelectionValue>, badge: DrawnBadge?,
        rowWidth: Int, palette: any Palette
    ) -> [String] {
        guard case .reversed(let ink, _, _) = paint else { return drawn }
        let claims = row.buffer.opacityRegions
        guard FrameBuffer.fadesOnWhatIsBehind(claims, runAlphas: []) else { return drawn }
        var painted = FrameBuffer(lines: drawn)
        painted.opacityRegions = cutToBadgedContent(claims, of: row, badge: badge, rowWidth: rowWidth)
            .map { $0.shifted(byX: 1, y: 0) }
        return painted.resolvingOpacity(onReversal: ink.opaqueSpelling, palette: palette).lines
    }

    /// The mark, the badge and the fill a row of `lines` lines owes, per line, from the
    /// one derivation `Table` also calls. `badgeColumns` is the BADGE's columns and
    /// nothing else: the rest of a list row's content is a child buffer that claims for
    /// itself, and the attach carries those up (`PopulatedRenderState.contentClaims`).
    /// `badgeInk` is what the badge is drawn in (``BadgeProminence``).
    static func rowClaims(
        over backgroundColor: Color?, lines: Int, rowWidth: Int, indicator: RowSelectionIndicator,
        badgeColumns: Range<Int>, badgeInk: Color
    ) -> [OpacityRegion] {
        // Asked before the walk, so a row with nothing translucent — every row of
        // nearly every list — allocates nothing at all. The `flatMap` below built
        // an empty array per row per frame without this, which `megalist` is
        // precisely the shape to notice.
        guard (!indicator.isBlank && !indicator.color.isOpaque)
            || backgroundColor?.isOpaque == false
            || !badgeColumns.isEmpty
        else { return [] }
        return (0..<lines).flatMap { line -> [OpacityRegion] in
            // Named and typed one at a time, not written inline as arguments.
            // Inline, three ternaries whose arms are `0..<0` and `nil` left
            // Swift 6.2's type checker to solve them together, and it gave up
            // ("unable to type-check this expression in reasonable time"). 6.3
            // manages it, but the package has to build on 6.2.
            let isFirst = line == 0
            let cells: Range<Int> = isFirst ? badgeColumns : 0..<0
            let ink: Color? = isFirst && !badgeColumns.isEmpty ? badgeInk : nil
            let mark: Color? = isFirst && !indicator.isBlank ? indicator.color : nil
            return SelectableRowClaims.claims(
                line: line, width: rowWidth, cells: cells, ink: ink, mark: mark,
                fill: backgroundColor)
        }
    }

    // `Opacity as composition.md` §105.
    /// `claims` — a still row's own, from ``SelectableRowClaims`` — with those it owes
    /// for a TRANSLUCENT `fill` said of the fill alone, cell by cell, over the row's
    /// lines as it paints them (`unpainted`, asked only for such a fill): the fill the
    /// cell shows where the row leaves it the field, beneath the content's own field
    /// where it states one. One claim over both, the
    /// row's fill — attached before its content's claims — gave a label faded in the
    /// row its own layer, full strength, and faded a field the content stated.
    private static func cuttingTranslucentFill(
        _ claims: [OpacityRegion], fill: Color?, rowWidth: Int, unpainted: () -> [String]
    ) -> [OpacityRegion] {
        guard let fill, !fill.isOpaque else { return claims }
        let lines = unpainted()
        // The fill's own, as the one derivation made them among the rest.
        let fills = lines.indices.flatMap { line in
            SelectableRowClaims.claims(line: line, width: rowWidth, cells: 0..<0, ink: nil, mark: nil, fill: fill)
        }
        return claims.filter { !fills.contains($0) }
            + FrameBuffer(lines: lines).claimingPainterField(
                fills, spelled: ANSIRenderer.backgroundCode(for: fill.opaqueSpelling))
    }

    /// `runs`, the row's own content's, with their grounds painted as a still row
    /// painted the line under them.
    ///
    /// The row's fill is under those runs' cells too, wherever their frames leave a
    /// cell bare, and a replay has no line to read it off (``AnimatedCellRun/ground``).
    /// ``RowBackground/painting(_:)`` is ``RowBackground/stillLines(_:)``'s own paint,
    /// less the closing reset `terminatedBackground` adds after the last cell; a row
    /// with no background paints nothing, and its runs keep what they had.
    @MainActor
    private static func grounding(_ runs: [RowRun], on background: RowBackground) -> [RowRun] {
        if case .none = background { return runs }
        return runs.map { run in run.paintingGround { background.painting($0) } }
    }

    struct RowRun {
        var y: Int
        var x: Int
        var width: Int
        var frames: [String]
        /// The rate the run asked for, and the clock it asked on.
        ///
        /// Carried rather than assumed. Rebuilding a child's run with the
        /// defaults silently retimed it: a spinner that asks for more than 0.05 s
        /// a frame (`.dots` then asked for 0.110 s) got the clock's own 0.05 s, so
        /// a spinner inside a List ran 2.2x too fast — and looked, in a
        /// screenshot, exactly right.
        var frameTicks: Int
        var clock: AnimationClock

        /// What the run's cells owe per frame, carried for the same reason
        /// `frameTicks` is: rebuilding a child's run without it silently drops the
        /// alpha, so a `TextField`'s caret over a faded well inside a List row would
        /// render at full strength while the same field outside one did not.
        var alpha: AnimatedRunAlpha?

        /// What the row's content painted beneath the run's cells, carried for the
        /// reason `alpha` is — and then painted with the row's own fill, which
        /// is beneath them too (``AnimatedCellRun/ground``).
        var ground: String?

        /// The same, under a cell whose frame states the terminal's own field
        /// (``AnimatedCellRun/groundUnderStatedDefault``).
        var groundUnderStatedDefault: String?

        /// `run`, placed as the row's lines have it — `pastTheGutter` columns right of
        /// where its own buffer has it.
        static func placed(_ run: AnimatedCellRun, pastTheGutter gutter: Int = 0) -> Self {
            Self(
                y: run.offsetY, x: gutter + run.offsetX, width: run.width, frames: run.frames,
                frameTicks: run.frameTicks, clock: run.clock, alpha: run.alpha, ground: run.ground,
                groundUnderStatedDefault: run.groundUnderStatedDefault)
        }

        /// This run as a buffer carries it, for a pass over the row's own lines.
        var cellRun: AnimatedCellRun {
            var run = AnimatedCellRun(
                offsetX: x, offsetY: y, width: width, frames: frames, frameTicks: frameTicks, clock: clock,
                alpha: alpha)
            run.ground = ground
            run.groundUnderStatedDefault = groundUnderStatedDefault
            return run
        }

        /// The same run with both records painted by `paint`, as the row painted
        /// the line under it.
        func paintingGround(_ paint: (String) -> String) -> Self {
            var copy = self
            (copy.ground, copy.groundUnderStatedDefault) = AnimatedCellRun.painted(
                (ground, groundUnderStatedDefault), width: width, by: paint)
            return copy
        }

        /// What this run said about ALPHA at its drawn frame, in the ROW BUFFER's
        /// coordinates — for a run the row carried this far and then drops. `x` counts
        /// the one-cell selection gutter `carriedChildRuns` moves every run past; the
        /// content's own regions do not.
        var leftBehind: [OpacityRegion] {
            alpha?.drawnRegions(forRunAt: x - 1, offsetY: y) ?? []
        }

        /// The same run on line `y`. Every clip and slide moves runs vertically
        /// and nothing else, so this is the only motion any of them needs.
        func moved(to y: Int) -> Self {
            var copy = self
            copy.y = y
            return copy
        }
    }

    /// The background a row shows for its type and visual state — a fixed
    /// colour, or (for the cursor row of a focused list) a whole pulse.
    ///
    /// - Parameter tint: The colour the row asks to be filled with
    ///   (`.listRowBackground(_:)`), or `nil` for none: under the selection and
    ///   the focus, and over the stripe, as a table's row's colour is
    ///   (`Table.rowVisualState`).
    private func rowBackground(
        rowType: ListRowType<SelectionValue>,
        isFocused: Bool,
        isSelected: Bool,
        tint: Color?,
        contentRowIndex: Int,
        style: any ListStyle,
        context: RenderContext,
        palette: any Palette
    ) -> RowBackground {
        switch rowType {
        case .header where tint == nil && style is SurfaceListStyle:
            // A section header under `.listStyle(.surface)` sits on the header
            // tone, as the list's title does (``CollectionSurface``), which the
            // list's own context carries.
            guard let header = context.environment.collectionHeaderSurface else { return .none }
            return .fixed(header)
        case .header, .footer, .unselectable:
            // Never highlighted: the row's own colour, where it asks for one.
            return tint.map(RowBackground.fixed) ?? .none

        case .content:
            if isFocused && isSelected {
                // The cursor row on a focused list breathes. As a CYCLE, not a
                // live phase: the phase read marks the frame as having consulted
                // the clock, so the whole page was re-rendered on every tick to
                // recolour one row. The caller turns the cycle into
                // ``AnimatedCellRun``s over the row's own lines.
                return .focusedSelection(in: context, palette: palette)
            } else if isFocused {
                // The cursor on a row the selection does not include breathes too,
                // in the neutral focus wash rather than the accent: a list that has
                // the keys says where they go wherever its cursor is. A reversal
                // where the wash cannot be measured — the same answer `Table` takes
                // for the same row, from the same place.
                return .focused(in: context, palette: palette)
            } else if isSelected {
                // Selected row while the list itself doesn't have
                // focus. Controlled by the
                // `unfocusedSelectionVisibility` environment value
                // (default `.automatic` → visible). Setting
                // `.hidden` suppresses the desaturated highlight
                // and falls through to the alternating-row /
                // no-background path — useful for transient lists
                // (pop-up pickers, quick-pick palettes) where the
                // ambient highlight is more noise than signal.
                if context.environment.unfocusedSelectionVisibility == .hidden {
                    // The row's own colour where it asks for one, as an
                    // unselected row shows it.
                    return tint.map(RowBackground.fixed)
                        ?? alternatingBackgroundIfAny(
                            contentRowIndex: contentRowIndex,
                            style: style,
                            context: context,
                            palette: palette)
                }
                // A tint of the accent, and nothing at all where that tint cannot be
                // measured: the ● beside the row says it is selected. `Table` asks the
                // same for the same row.
                return .tint(palette.selectedRowFill())
            } else if let tint {
                // The row's own colour, across the whole row as the stripe is,
                // and in its place.
                return .fixed(tint)
            } else {
                return alternatingBackgroundIfAny(
                    contentRowIndex: contentRowIndex,
                    style: style,
                    context: context,
                    palette: palette)
            }
        }
    }

    /// Returns the alternating-row tint when this row qualifies
    /// for it, and `.none` otherwise. Extracted so the unfocused-
    /// selection-hidden path and the unselected-row path can both
    /// fall back to it without duplicating the condition.
    ///
    /// Nothing, too, where the tint cannot be measured: a band of
    /// reverse video down every other row would read as a screen
    /// full of cursors (``RowBackground/tint(_:)``).
    ///
    /// The second row and every other after it, the first left plain — a macOS
    /// list's phase, as a table's (the `stripe` of ``Table``'s `RowPaint`, in
    /// Table.swift, says where it was measured).
    private func alternatingBackgroundIfAny(
        contentRowIndex: Int,
        style: any ListStyle,
        context: RenderContext,
        palette: any Palette
    ) -> RowBackground {
        guard stripesRows(style: style, environment: context.environment),
            !contentRowIndex.isMultiple(of: 2)
        else { return .none }
        return .alternatingStripe(palette: palette, over: context.environment.enclosingSurface)
    }

    // Decisions A45; probe: Tools/SwiftUIProbes/List pinned headers and row stripes/pin.swift.
    /// Whether a list in `style` pins its section headers over the top of its
    /// rows as they scroll: every style but `.sidebar`, as on
    /// macOS, where the table view under `.automatic`, `.plain`, `.inset` and
    /// `.bordered` floats its group rows and under `.sidebar` does not
    /// (measured, macOS 15.8: `NSTableView.floatsGroupRows`).
    /// Footers pin under none.
    static func pinsSectionHeaders(_ style: any ListStyle) -> Bool {
        !(style is SidebarListStyle)
    }

    /// Whether this list stripes its rows: as `.alternatingRowBackgrounds(_:)`
    /// says, and as the style says when that is `.automatic`.
    func stripesRows(style: any ListStyle, environment: EnvironmentValues) -> Bool {
        environment.alternatingRowBackgrounds.stripes(byDefault: style.alternatingRowColors)
    }

    /// How a badged line is laid out: the content fitted to leave room, the fill
    /// between them, and the columns the badge itself occupies.
    ///
    /// One derivation because two things need it — the bytes, and the claim the
    /// badge's colour owes when a palette fades `foregroundTertiary`. Deriving the
    /// columns a second time beside the claim is the shape that keeps going wrong
    /// here: `max(1, …)` on the fill means a row too narrow for both does NOT put
    /// the badge where `rowWidth − badgeWidth − 1` says it is.
    ///
    /// `columns` are the badge's TEXT, inside its capsule (``ListBadgeCapsule``):
    /// the capsule's own cells are opaque and owe nothing.
    private func badgePlacement(
        line: String, badge: DrawnBadge, rowWidth: Int, gutterCells: Int
    ) -> (fitted: String, fillPadding: Int, columns: Range<Int>, budget: Int) {
        let badgeWidth = badge.width
        // When the row is too narrow for both, the CONTENT truncates and the
        // badge survives (as in SwiftUI, where the label truncates first) —
        // overflowing instead put the badge in the cells the container
        // clips, silently hiding it.
        let contentBudget = rowWidth - badgeWidth - 3
        let fitted =
            line.strippedLength > contentBudget
            ? line.truncatedToWidth(max(1, contentBudget)) : line
        let usedWidth = gutterCells + fitted.strippedLength + badgeWidth + 1
        let fillPadding = max(1, rowWidth - usedWidth)
        let start = gutterCells + fitted.strippedLength + fillPadding + badge.capsule.cells / 2
        return (fitted, fillPadding, start..<(start + badge.value.displayText.strippedLength), contentBudget)
    }

    /// `claims` — what a row's dropped child runs left behind, in the row buffer's
    /// coordinates — with the ones on a badged first line cut to the content the badge
    /// kept.
    ///
    /// That line keeps the child's drawn bytes only as far as `badgePlacement` let it;
    /// past them are the fill and the badge, which the child never drew, so a region
    /// reaching them would fade cells it says nothing about. Cut by the same derivation
    /// `renderLineWithBadge` draws through, so the claim and the bytes cannot disagree
    /// about where the content ends — the ellipsis of a truncated line included, which
    /// the cut body's still-open SGR draws in the run's own colour. Answered before any
    /// work for the two overwhelming cases, no badge and nothing dropped.
    private func cutToBadgedContent(
        _ claims: [OpacityRegion], of row: SelectableListRow<SelectionValue>, badge: DrawnBadge?,
        rowWidth: Int
    ) -> [OpacityRegion] {
        guard let badge, !claims.isEmpty else { return claims }
        let kept = badgePlacement(
            line: row.buffer.lines.first ?? "", badge: badge, rowWidth: rowWidth, gutterCells: 1
        ).fitted.strippedLength
        return claims.compactMap { region -> OpacityRegion? in
            guard region.offsetY == 0 else { return region }
            return region.clipped(toColumns: 0..<kept, rows: 0..<1)
        }
    }

    /// Renders a line with a right-aligned badge, in `ink` (``BadgeProminence``),
    /// in its capsule (``ListBadgeCapsule``).
    /// Layout: [1 pad][content][fill padding][badge][1 pad]
    private func renderLineWithBadge(
        line: String,
        badge: DrawnBadge,
        rowWidth: Int,
        backgroundColor: Color?,
        ink: Color,
        gutter: String,
        bold: Bool
    ) -> String {
        let placement = badgePlacement(
            line: line, badge: badge, rowWidth: rowWidth, gutterCells: 1)
        // Opaque bytes: a faded `foregroundTertiary` reached the emitter here and
        // trapped (§68.2). Its alpha is claimed by `renderRow`, over the columns
        // `placement` names, so both come from the one arithmetic.
        // `bold` under a bold legibility weight: the badge is text, a tier
        // heavier as the row's own is. An increased badge is always: a terminal
        // has no fill to give it that the standard one lacks.
        let styledBadge = badge.capsule.drawn(badge.value.displayText, ink: ink, bold: bold || badge.isIncreased)
        let paddedLine =
            gutter + placement.fitted
            + String.spaces(placement.fillPadding) + styledBadge + " "

        return terminatedBackground(paddedLine, backgroundColor)
    }

    /// Renders a plain line without badge.
    /// Layout: [1 pad][content][right padding]
    ///
    /// `lineLength` is `line`'s visible width, which the caller knows.
    private func renderPlainLine(
        line: String,
        lineLength: Int,
        rowWidth: Int,
        backgroundColor: Color?,
        gutter: String
    ) -> String {
        let usedWidth = 1 + lineLength
        let rightPadding = max(1, rowWidth - usedWidth)
        let paddedLine = gutter + line + String.spaces(rightPadding)

        return terminatedBackground(paddedLine, backgroundColor)
    }

    /// Applies `backgroundColor` as a persistent row background and TERMINATES
    /// it with a reset at the row's right edge.
    ///
    /// The reset matters: `withPersistentBackground` leaves the background
    /// active at the end of the string, and a borderless list has no right
    /// border to cap it — so a selected row's highlight bled rightward into
    /// whatever was composited beside the list (in the styles demo, across
    /// the whole screen / into the neighbouring list's border). A bordered
    /// list's own right border happened to reset it, masking the bug there.
    /// Matches the self-contained pattern `BackgroundModifier` already uses.
    private func terminatedBackground(_ line: String, _ backgroundColor: Color?) -> String {
        guard backgroundColor != nil else { return line }
        return line.withPersistentBackground(backgroundColor) + ANSIRenderer.reset
    }
}
