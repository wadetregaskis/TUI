//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollView+Scrollbars.swift
//
//  The ScrollView's two scrollbars: attaching their mouse handlers (arrows,
//  track, thumb drag, auto-repeat) and drawing them onto the windowed viewport,
//  and the cell they add to the view's ideal size. Split out of
//  `ScrollView.swift` purely for file length.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension _ScrollViewCore {
    /// The size this scroll view answers along an axis it was offered no extent
    /// on: its content's, plus the bar the render will draw across it.
    ///
    /// A bar is chrome the content knows nothing about — the vertical one takes
    /// a column out of the viewport, the horizontal one a row — so whenever one
    /// is drawn, the content's ideal size is a cell short of the scroll view's.
    /// Answered with the content's alone, a parent that sizes to the answer
    /// handed exactly the content's size back, and the bar took its cell out of
    /// the content on every frame: a `TabView` panel squeezed six-cell rows into
    /// five, and a lazy stack's row cut a horizontal strip's bar off.
    ///
    /// Whether a bar is drawn is asked of the viewport this view gets if the
    /// parent takes the answer: the proposal where there is one, else the
    /// content's extent with room for a bar that could be drawn at all, capped
    /// at what is available. Only `.automatic` has to find out; `.visible`,
    /// `.hidden` and the `.text` style, which takes lines rather than a column,
    /// are read off the environment.
    ///
    /// A proposed extent is never grown: the bar comes out of it, as it always
    /// has. Nor is an answer grown past the available extent — a parent clamps
    /// it there, and content that already fills it gives the bar a cell of its
    /// own, as it does under a proposal — so an axis the content fills is
    /// answered without asking at all.
    ///
    /// A view that also scrolls horizontally asks
    /// ``resolveScrollbars(viewportWidth:viewportHeight:horizontal:knownHorizontalBar:textLines:lastContentHeight:context:)``,
    /// the render's own fixpoint, since there each bar can tip the other. A
    /// vertical one has only the one bar, which leaves its content exactly as
    /// wide either way (the column is what the answer adds), so the question is
    /// only whether the content overflows — and what that costs is the point,
    /// because an eager stack answers it by walking every row. Asked with no
    /// height proposed, which is how a stack and a `TabView` ask, the content is
    /// measured ONCE, as it always was, but offered one row more than is
    /// available: content that comes back past the available height is taller
    /// than any viewport this view can be given, and content that comes back
    /// within it reported the height it chose. So the one measure answers the
    /// size and the bar together. Asked a stated height, the content's answer is
    /// shaped by that height and cannot say, and
    /// ``contentOverflowsVertically(viewportHeight:reported:context:measuringIn:)`` asks
    /// again, only when the content reached it.
    ///
    /// A second measure for the bar every time (the first version of this) was
    /// a whole extra walk of the content wherever the answer is not taken —
    /// which is most places, since a `VStack` lays this view out across its
    /// width whatever width it answers: `scrolleager` (400 eager rows under a
    /// heading) +22.6% per frame, `scrollfollow` +7.2%.
    ///
    /// - Parameters:
    ///   - canvas: The context to measure the content in, in place of
    ///     ``idealContentContext(_:)`` — a hugging view's canvas
    ///     (``huggedViewportWidth(maxWidth:viewportHeight:context:)``).
    ///   - overflowBudget: The height the content is offered where the one
    ///     measure also asks whether it overflows, in place of one row more
    ///     than is available: a hugging view's natural-extent rung.
    func idealSize(
        proposal: ProposedViewSize, context: RenderContext, measuringIn canvas: RenderContext? = nil,
        overflowBudget: Int? = nil
    ) -> (width: Int, height: Int) {
        let wantsHorizontal = axes.contains(.horizontal)
        let environment = context.environment
        // Asked at `overflowing: true`: could a bar be drawn at all? That needs
        // no measure, and a view that can draw neither — the common vertical
        // view offered a width — is answered without one.
        let mayDrawVerticalBar = environment.verticalScrollIndicators(overflowing: true).bar
        let mayDrawHorizontalBar =
            wantsHorizontal && environment.showsHorizontalScrollbar(overflowing: true)
        // Whether the content's own measure also asks whether it overflows (see
        // above): a vertical view asked its width with no height stated, whose
        // bar comes and goes with overflow.
        let probesOverflow =
            !wantsHorizontal && proposal.width == nil && proposal.height == nil
            && mayDrawVerticalBar && environment.verticalScrollIndicatorVisibility == .automatic
            && context.availableHeight < Int.max
        var contentContext = canvas ?? idealContentContext(context)
        if probesOverflow { contentContext.availableHeight = overflowBudget ?? contentContext.availableHeight + 1 }
        let measured = ChildView(content).measure(proposal: proposal, context: contentContext)
        let overflows = probesOverflow && measured.height > context.availableHeight
        // The size is the one the available height alone gives: the extra row
        // asked a question, it is not room the content may take. A report of
        // exactly the offer is what a clamp at the extra row looks like, so it
        // is the clamp at the available height; a report past the offer was
        // never clamped, and stands.
        var content = (
            width: measured.width,
            height: overflows && measured.height == contentContext.availableHeight
                ? context.availableHeight : measured.height)
        // The "N more" pair, where it is reserved at every offset whatever the
        // content (`.visible`), is two lines of this view's own height: a parent
        // that sizes to it (a `Dialog`, a `TabView`, `.fixedSize()`) otherwise
        // gives the rows two lines too few, and they scroll. Under a scroll
        // target behaviour it is reserved only for content that overflows the
        // view, which takes all the height it is offered anyway.
        if proposal.height == nil,
            TextIndicatorLines(environment, landsScrollTargets: { false }, overflows: { false })
                .fitted(viewportHeight: content.height + 2, horizontalBar: false).reserved
        {
            content.height = min(content.height + 2, context.availableHeight)
        }
        let widens =
            proposal.width == nil && mayDrawVerticalBar && content.width < context.availableWidth
        let heightens =
            proposal.height == nil && mayDrawHorizontalBar && content.height < context.availableHeight
        guard widens || heightens else { return content }
        // A bar's indicator margin across its axis is part of what it adds.
        let indicatorMargins = indicatorMargins(context)
        let viewportWidth =
            proposal.width
            ?? min(
                content.width
                    + (mayDrawVerticalBar ? environment.scrollbarWidth + indicatorMargins.trailing : 0),
                context.availableWidth)
        let viewportHeight =
            proposal.height
            ?? min(
                content.height + (mayDrawHorizontalBar ? 1 + indicatorMargins.bottom : 0),
                context.availableHeight)
        let bars: (vertical: Bool, horizontal: Bool)
        if wantsHorizontal {
            let resolved = resolveScrollbars(
                viewportWidth: viewportWidth, viewportHeight: viewportHeight,
                horizontal: true,
                textLines: textIndicatorLines(
                    context, viewport: CellSize(width: max(0, viewportWidth), height: viewportHeight),
                    horizontalBar: wantsHorizontal && environment.horizontalScrollIndicatorVisibility == .visible),
                context: context)
            bars = (resolved.vertical, resolved.horizontal)
        } else {
            // Only `widens` reaches here, so the content is `content.width`
            // wide with the bar and without it.
            let vertical = environment.verticalScrollIndicators(
                overflowing: probesOverflow
                    ? overflows
                    : contentOverflowsVertically(
                        viewportHeight: viewportHeight, reported: content.height, context: context,
                        measuringIn: canvas)
            ).bar
            bars = (vertical, false)
        }
        return (
            width: widens && bars.vertical ? viewportWidth : content.width,
            height: heightens && bars.horizontal ? viewportHeight : content.height)
    }

    /// The context the ideal-size questions measure the content in.
    ///
    /// A windowed stack's width means every row exactly when the view it is
    /// laid out in scrolls horizontally (`asksWholeContentWidth`), which is how
    /// `contentExtents` asks it. A vertical view inside a horizontal one
    /// inherited the outer view's mark here, so its stack answered the
    /// whole-content question — its rows' content, 11 cells — where
    /// `contentExtents` asked the prefix question, 59: one measure key, two
    /// answers, and the pass's memo served the first to the second. So the
    /// inherited mark is cleared on a view that does not scroll horizontally.
    ///
    /// It is NOT set on one that does. There a lazy stack answers the
    /// whole-content question only from a kept width record, and before one is
    /// filed it answers the prefix — so the view's ideal width would depend on
    /// what earlier frames drew, and a horizontally scrolling list of filling
    /// rows shrank to its prefix's width from its third frame.
    func idealContentContext(_ context: RenderContext) -> RenderContext {
        var contentContext = contentContext(context)
        if !axes.contains(.horizontal) && contentContext.environment.asksWholeContentWidth {
            contentContext.environment.asksWholeContentWidth = false
        }
        return contentContext
    }

    /// Whether the content, which reported `reported` under a stated height, is
    /// taller than `viewportHeight` — the question ``idealSize(proposal:context:measuringIn:overflowBudget:)``
    /// answers from its own measure when no height is stated.
    ///
    /// A report below the viewport is a height the content chose, so it fits,
    /// and nothing is measured. A report that reaches it is what a clamp looks
    /// like, and the content is asked once more, offered one row past the
    /// viewport — and UNPROPOSED along the height, as the render lays it out
    /// (``contentExtents(contentWidth:viewportHeight:horizontal:context:)``): a
    /// view that fills a stated height, `.frame(maxHeight: .infinity)`, would
    /// fill a stated `viewportHeight + 1` too and read as overflowing, where the
    /// render sees it report its content. The width is asked as the first
    /// measure asked it, so rows this pass has measured are served from the
    /// memo.
    ///
    /// That is not the render's question in one respect: the render measures
    /// against the natural-extent ladder, thousands of rows, where this offers
    /// one row more than the viewport. The two agree for content whose layout
    /// does not depend on how much height it is offered, and a lazy stack keeps
    /// them agreeing by reporting the budget when it runs past it. Content that
    /// chooses a different layout for a larger budget — `ViewThatFits(in:
    /// .vertical)` — can be judged by a layout the render does not draw.
    ///
    /// `canvas`, when given, is the context to measure in, as
    /// ``idealSize(proposal:context:measuringIn:overflowBudget:)`` was given it.
    func contentOverflowsVertically(
        viewportHeight: Int, reported: Int, context: RenderContext, measuringIn canvas: RenderContext? = nil
    ) -> Bool {
        guard reported >= viewportHeight, viewportHeight < Int.max else { return false }
        var probe = canvas ?? idealContentContext(context)
        probe.availableHeight = viewportHeight + 1
        return ChildView(content).measure(
            proposal: ProposedViewSize(width: nil, height: nil), context: probe
        ).height > viewportHeight
    }

    /// Registers a mouse handler over the scrollbar's single column so the arrows
    /// step by one, a track click pages or jumps, and the thumb drags. Inserted at
    /// the front of the regions array *before* the viewport handler's own
    /// `insert(at: 0)` pushes it back one, so the bar is hit-tested ahead of the
    /// viewport for its column (the viewport still wins everywhere else).
    @MainActor
    func attachScrollbarMouseHandler(
        to buffer: inout FrameBuffer, contentWidth: Int, margins: EdgeInsets = EdgeInsets(),
        handler: ScrollViewHandler, focusID persistedFocusID: String, context: RenderContext
    ) {
        guard !context.isMeasuring,
              let mouseDispatcher = context.environment.mouseEventDispatcher,
              !isDisabled(in: context)
        else { return }
        // The bar's arrows and thumb answer the pointer, which needs motion.
        mouseDispatcher.requestFeature(.motion, in: context)
        // The bar's own rows: the column less its indicator margins.
        let span = verticalBarSpan(rows: buffer.height, margins: margins)
        let barHandler = ScrollbarRenderer.verticalMouseHandler(
            for: handler, length: span.length,
            arrows: context.environment.scrollbarArrows,
            proportional: context.environment.scrollbarProportionalThumb,
            behavior: context.environment.scrollbarClickBehavior)
        let barHandlerID = mouseDispatcher.register(
            in: context, reportingChangesTo: { handler.drawnPositions },
            ScrollbarRenderer.focusing(
                barHandler, focusID: persistedFocusID,
                focusManager: context.environment.focusManager))
        buffer.hitTestRegions.insert(
            HitTestRegion(
                offsetX: contentWidth, offsetY: span.top, width: context.environment.scrollbarWidth,
                height: span.length,
                handlerID: barHandlerID),
            at: 0
        )
        // Keep a held arrow / page-track repeating (the press set the repeat; this
        // wakes the loop and ticks it until release clears it).
        ScrollbarRenderer.driveAutoRepeat(
            state: handler, token: "scrollbar-repeat-\(context.identity.path)", context: context)
    }

    /// Puts the ScrollView's own hit region over each "N more above / below"
    /// line it drew, APPENDED so it wins the cells (the dispatcher's contract
    /// is last-registered = innermost): the indicator overwrites a content
    /// row's CELLS but used to leave that row's hit regions in place, so a
    /// click on the chrome pressed whatever control was scrolled exactly
    /// under it — invisible, and still clickable. The indicator is scroll
    /// chrome, so its click PAGES in its direction, the same move the
    /// scrollbar track answers with; the wheel is not consumed and falls
    /// through to the viewport handler as everywhere else.
    @MainActor
    func attachIndicatorMouseHandlers(
        to buffer: inout FrameBuffer, contentWidth: Int,
        handler: ScrollViewHandler, context: RenderContext
    ) {
        guard !context.isMeasuring,
              let mouseDispatcher = context.environment.mouseEventDispatcher,
              !isDisabled(in: context)
        else { return }
        let scroller = handler
        func shield(paging delta: Int, atY y: Int) {
            let pager: (MouseEvent) -> Bool = { event in
                guard event.button == .left else { return false }
                switch event.phase {
                case .pressed:
                    _ = scroller.userScrollFine(by: scroller.pageDelta(delta))
                    return true
                case .released:
                    return true
                default:
                    return false
                }
            }
            // A page is a scroll that focuses nothing: reported, as the wheel's.
            let handlerID = mouseDispatcher.register(
                in: context, reportingChangesTo: { scroller.drawnPositions }, pager)
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: 0, offsetY: y, width: contentWidth, height: 1,
                    handlerID: handlerID))
        }
        let page = scroller.pageDistance
        if handler.hasContentAbove { shield(paging: -page, atY: 0) }
        if handler.hasContentBelow { shield(paging: page, atY: buffer.height - 1) }
    }

    /// Like ``attachScrollbarMouseHandler`` but for the bottom horizontal bar: a
    /// one-row hit region over the bar's track drives the *horizontal* axis (arrows
    /// step, track pages/jumps, thumb drags). The region spans `contentWidth` only,
    /// so the bottom-right corner cell (when the vertical bar is also present) stays
    /// inert. A distinct repeat token lets both axes auto-repeat independently.
    @MainActor
    func attachHorizontalScrollbarMouseHandler(
        to buffer: inout FrameBuffer, contentWidth: Int, margins: EdgeInsets = EdgeInsets(),
        handler: ScrollViewHandler, focusID persistedFocusID: String, context: RenderContext
    ) {
        guard !context.isMeasuring,
              let mouseDispatcher = context.environment.mouseEventDispatcher,
              !isDisabled(in: context)
        else { return }
        mouseDispatcher.requestFeature(.motion, in: context)
        // The bar's own columns, and its row: above the bottom margin.
        let span = horizontalBarSpan(contentWidth: contentWidth, margins: margins)
        let barHandler = ScrollbarRenderer.horizontalMouseHandler(
            for: handler.horizontal, length: span.length,
            arrows: context.environment.scrollbarArrows,
            proportional: context.environment.scrollbarProportionalThumb,
            behavior: context.environment.scrollbarClickBehavior)
        let barHandlerID = mouseDispatcher.register(
            in: context, reportingChangesTo: { handler.drawnPositions },
            ScrollbarRenderer.focusing(
                barHandler, focusID: persistedFocusID,
                focusManager: context.environment.focusManager))
        buffer.hitTestRegions.insert(
            HitTestRegion(
                offsetX: span.leading, offsetY: max(0, buffer.height - 1 - margins.bottom),
                width: span.length, height: 1, handlerID: barHandlerID),
            at: 0
        )
        ScrollbarRenderer.driveAutoRepeat(
            state: handler.horizontal, token: "scrollbar-h-repeat-\(context.identity.path)",
            context: context)
    }

    /// Appends the trailing vertical scrollbar column to the windowed viewport.
    /// The content keeps its `contentWidth`; the bar occupies the last column,
    /// reflecting the handler's scroll position at sub-cell precision. The
    /// content's hit-test regions sit at `x < contentWidth`, so the appended
    /// column never disturbs them.
    ///
    /// `flash` is how strongly a `scrollIndicatorsFlash` lights the bar this
    /// frame, or `nil`; a flashing bar is drawn still, without the focus
    /// breath's runs, which would paint the flash over from their first tick.
    func appendVerticalScrollbar(
        to buffer: FrameBuffer, contentWidth: Int, margins: EdgeInsets = EdgeInsets(),
        handler: ScrollViewHandler, isFocused: Bool, flash: Double? = nil, context: RenderContext
    ) -> FrameBuffer {
        let rows = buffer.height
        guard rows > 0 else { return buffer }
        // Under indicator margins the bar is shorter than the column it sits
        // in, and starts below the top margin; the rows either side of it and
        // the trailing margin's columns are blank.
        let span = verticalBarSpan(rows: rows, margins: margins)
        let height = span.length
        let palette = context.environment.palette
        // Kept on the handler with everything it is drawn from
        // (`ScrollbarMemo.vertical`): drawn afresh every frame, a focused
        // bar's runs were 15.6% of a live `dashboard` frame.
        let memo = ScrollbarMemo.vertical(
            remembered: &handler.verticalScrollbarMemo, hits: &handler.verticalScrollbarMemoHits,
            length: height, extent: handler.contentHeight, viewport: handler.viewportHeight,
            offset: handler.scrollOffset, arrows: context.environment.scrollbarArrows,
            proportional: context.environment.scrollbarProportionalThumb,
            isFocused: isFocused, hoveredCell: handler.hoveredBarCell, flash: flash, context: context)
        var bar = memo.bar
        // A cell on every line: plain track below a bar shorter than the viewport.
        bar.fit(toCount: height, field: ScrollbarColors.track(in: palette))
        var lines = buffer.lines
        // The pad is what the buffer already knows about its lines where it
        // knows it; a scan of every line for the width it was just rendered
        // at is the fallback, not the rule.
        let uniformPad = buffer.linesAreUniformWidth ? max(0, contentWidth - buffer.width) : nil
        let lineWidths = buffer.lineWidths
        for index in 0..<rows {
            let content = index < lines.count ? lines[index] : ""
            let known: Int? =
                index < lines.count
                ? (uniformPad ?? lineWidths.map { max(0, contentWidth - $0[index]) })
                : contentWidth
            let pad = known ?? max(0, contentWidth - content.strippedLength)
            let barRow = index - span.top
            let cell = barRow >= 0 && barRow < height ? bar.lines[barRow] : " "
            // One string, sized once, as `FrameBuffer` joins its lines: a chain
            // of `+` copied the line again at every link, and the trailing
            // margin — nearly always none — was a link of its own.
            var line = ""
            line.reserveCapacity(content.utf8.count + pad + cell.utf8.count + margins.trailing)
            line += content
            line += asciiSpaces(pad)
            line += cell
            line += asciiSpaces(margins.trailing)
            lines[index] = line
        }
        var result = buffer.replacingLines(
            lines, width: contentWidth + bar.width + margins.trailing, uniformWidth: true)
        result.opacityRegions += bar.claims(atColumn: contentWidth, row: span.top)
        // The bar's own cells, handed to the run loop. Its column is the last
        // one — the content was padded out to `contentWidth` above — and only
        // the rows that actually change earn a run, so a tall bar does not
        // repaint its whole length to move a two-cell thumb. A still bar
        // (no focus, or a flash) has none.
        if !context.isMeasuring {
            result.animatedCells += memo.runs.map { $0.shifted(byX: contentWidth, y: span.top) }
        }
        return result
    }

    /// Appends the bottom horizontal scrollbar over a reserved row. When the
    /// vertical bar is also present, a track-styled corner cell fills the
    /// bottom-right where the two meet.
    func appendHorizontalScrollbar(
        to buffer: FrameBuffer, contentWidth: Int, margins: EdgeInsets = EdgeInsets(),
        hasVerticalBar: Bool, handler: ScrollViewHandler, isFocused: Bool, flash: Double? = nil,
        context: RenderContext
    ) -> FrameBuffer {
        let palette = context.environment.palette
        let axis = handler.horizontal
        // Under indicator margins the bar is shorter than the row it sits in,
        // and the row is lifted above the bottom margin's blank rows.
        let span = horizontalBarSpan(contentWidth: contentWidth, margins: margins)
        let length = span.length
        // Kept as the vertical bar is kept, and for its reason: a focused bar
        // pulses, and the run that pulses it is one bar render per frame of the
        // pulse cycle. Drawn afresh every frame, the horizontal bar was 35.6% of
        // a keystroke in a two-axis editor (`Stress --session editor`).
        // Still while it flashes, as the vertical bar is.
        let pulse =
            flash == nil
            ? ScrollbarColors.focusPulse(
                isFocused: isFocused, hoveredCell: axis.hoveredBarCell, context: context) : nil
        // Keyed by the breath's frames, not its clock, as the vertical bar is
        // (`ScrollbarMemo.Key.cycle`).
        let shown = ScrollbarMemo<ClaimingRow>.cycleKey(isFocused: isFocused, breathes: pulse != nil, context: context)
        let key = ScrollbarMemo<ClaimingRow>.Key(
            length: length, extent: axis.extent, viewport: axis.viewportHeight,
            offset: axis.scrollOffset, arrows: context.environment.scrollbarArrows,
            proportional: context.environment.scrollbarProportionalThumb,
            isFocused: isFocused, isScrollEnabled: context.environment.isScrollEnabled,
            isEnabled: context.environment.isEnabled, hoveredCell: axis.hoveredBarCell, palette: ComparablePalette(palette),
            depth: ColorDepth.current, terminalColors: TerminalColors.current,
            cycle: shown.cycle, frame: shown.frame, flash: flash)
        let step = pulse?.cycle.step ?? 0
        let memo: ScrollbarMemo<ClaimingRow>
        if let remembered = handler.horizontalScrollbarMemo, remembered.key == key {
            handler.horizontalScrollbarMemoHits &+= 1
            memo = remembered.showing(step: step)
        } else {
            func drawn(_ colors: ScrollbarColors) -> ClaimingRow {
                ScrollbarRenderer.horizontalScrollbar(
                    width: length,
                    extent: axis.extent,
                    viewport: axis.viewportHeight,
                    offset: axis.scrollOffset,
                    arrows: context.environment.scrollbarArrows,
                    proportional: context.environment.scrollbarProportionalThumb,
                    colors: colors)
            }
            if let pulse {
                // The frame of its breath the clock is on, as the vertical bar.
                let frames = pulse.frames.map(drawn)
                let run = ScrollbarRenderer.horizontalScrollbarRun(frames: frames, pulse: pulse)
                memo = ScrollbarMemo(
                    key: key, bar: frames[step % frames.count], frames: frames, runs: run.map { [$0] } ?? [])
            } else {
                let colors = ScrollbarColors.focusIndicating(
                    isFocused: isFocused, hoveredCell: axis.hoveredBarCell, context: context)
                memo = ScrollbarMemo(key: key, bar: drawn(flash.map { colors.flashing($0, in: palette) } ?? colors), runs: [])
            }
            handler.horizontalScrollbarMemo = memo
        }
        var row = ClaimingRow()
        row.skip(cells: span.leading)
        row.append(contentsOf: memo.bar)
        row.skip(cells: contentWidth - span.leading - length)
        if hasVerticalBar {
            // As wide as the vertical bar above it.
            let corner = context.environment.scrollbarWidth
            row.append(String.spaces(corner), cells: corner, ink: nil, field: ScrollbarColors.track(in: palette))
            row.skip(cells: margins.trailing)
        }
        let width = row.cells
        var lines = buffer.lines
        lines.append(row.text)
        let barRow = lines.count - 1
        lines.append(contentsOf: repeatElement(String.spaces(width), count: margins.bottom))
        var result = buffer.replacingLines(lines, width: width, uniformWidth: true)
        result.opacityRegions += row.claims.map { $0.shifted(byX: 0, y: barRow) }
        // The bar occupies the row just appended, from its leading margin.
        if !context.isMeasuring, pulse != nil {
            result.animatedCells += memo.runs.map { $0.shifted(byX: span.leading, y: barRow) }
        }
        return result
    }

    /// Where a vertical bar sits in a column of `rows` under `margins`: below
    /// the top margin and above the bottom one, but never shorter than a row —
    /// margins that leave no room give up rows of their own, as padding's do,
    /// rather than take away the bar.
    func verticalBarSpan(rows: Int, margins: EdgeInsets) -> (top: Int, length: Int) {
        let top = min(margins.top, max(0, rows - 1))
        return (top, max(min(1, rows), rows - top - margins.bottom))
    }

    /// Where a horizontal bar sits in a row of `contentWidth` under `margins`,
    /// by the same rule.
    func horizontalBarSpan(contentWidth: Int, margins: EdgeInsets) -> (leading: Int, length: Int) {
        let leading = min(margins.leading, max(0, contentWidth - 1))
        return (leading, max(min(1, contentWidth), contentWidth - leading - margins.trailing))
    }

    /// Resolves which scrollbars to reserve this frame, from the CURRENT content's
    /// measured extents, to a monotonic fixpoint.
    ///
    /// Each bar steals one cell (vertical → trailing column, horizontal → bottom
    /// row), shrinking the area the content lays into — which, for a `.viewport`-fit
    /// image, resizes the image and can tip the OTHER axis over — so we re-measure
    /// after each reservation. Bars are only ever ADDED within the pass, never
    /// dropped because the content then fits the reduced area: dropping is exactly
    /// what oscillates (bar → fits → no bar → overflows → bar → …). Measuring is
    /// side-effect-free (`measureChild`), so this never double-fires the content's
    /// effects; the content is rendered once, afterwards, at the resolved size.
    /// `.visible` forces that axis's bar on, `.hidden`/`.never` force it off.
    ///
    /// Also returns the extents it settled on, when they were measured against
    /// the dimensions the reservation finally chose. That is the same question
    /// `renderedContent` asks next, at the same numbers, and answering it is a
    /// walk of ``measureNaturalExtent``'s budget ladder over the whole content
    /// — the single most expensive thing a scrolling page does. `nil` when the
    /// loop ran out of rounds with the flags still moving (its extents then
    /// describe dimensions that are no longer the answer), and on the
    /// non-`.automatic` path, which measures nothing.
    ///
    /// The first round's extents are read only when the content fits. When it
    /// overflows, the vertical bar takes a column and the next round measures
    /// again, narrower; the first round's width is then drawn nowhere, and its
    /// ladder climbed for nothing — for a lazy stack past the windowing
    /// threshold, one asking of its sampled rows per rung, and a rung per factor
    /// of eight past 4,096 lines. So on a view that scrolls only vertically, a
    /// round that can only ADD the vertical bar asks first whether the content
    /// overflows at all, at the ladder's first rung and no further
    /// (``contentOverflowsCanvas(contentWidth:viewportHeight:context:)``): a
    /// yes reserves the bar and moves on; a no measures the ladder as before,
    /// and its answer decides. Content that is, by its type, an eager column
    /// is asked the same question with the overflow mark, and stops measuring
    /// its rows a line past the viewport (see there). Not on a view that also scrolls
    /// horizontally, whose horizontal bar reads the round's measured WIDTH. And only when the
    /// content overflowed as the handler last recorded it (`lastContentHeight`)
    /// — at the latest render of this view. That is the previous frame's last
    /// draw, unless another render of this view came after that draw: a
    /// measuring one, or a frame's walk redone at a corrected header height
    /// (`RenderLoop` walks a frame again when the app header's height differs
    /// from its estimate, and the walk it throws away writes the hint too).
    /// Then it is that render's. For content that fits, the question is the
    /// ladder's first rung asked twice, and the second ask is served the first
    /// only where the pass's memo keeps it — not for content that reads the
    /// viewport, as an image fitted to it does, nor anywhere else the memo
    /// declines to keep a measure. Asked on every frame, such content was
    /// measured twice at that width where it had been once, for an answer that
    /// is almost always the last pass's.
    ///
    /// - Parameter textLines: The "N more" pair's claim on the height, so each
    ///   round measures at the content window the render will publish — the
    ///   viewport less the bar's row AND the two lines `.visible` reserves.
    /// - Parameter lastContentHeight: The content's height as
    ///   `ScrollViewHandler/contentHeight` holds it — NOT a record of what was
    ///   last drawn: every render of this view writes it, a measuring render
    ///   (`context.isMeasuring`) as well as the drawn one, so it is what the
    ///   view's latest render found, at whatever size that render was offered.
    ///   That is the previous frame's last draw, unless another render of
    ///   this view came after that draw — a measuring one, or a frame's walk
    ///   redone at a corrected header height, whose thrown-away walk writes it
    ///   too — and then it is that render's. It decides which question the
    ///   first round asks first, never the answer; `0`, the default and what
    ///   the ideal-size ask passes, never asks the shortcut.
    ///
    /// Internal rather than private for ``idealSize(proposal:context:measuringIn:overflowBudget:)``,
    /// which asks a horizontally scrolling view the same question on the
    /// measure side.
    func resolveScrollbars(
        viewportWidth: Int, viewportHeight: Int, horizontal: Bool, knownHorizontalBar: Bool = false,
        textLines: TextIndicatorLines, lastContentHeight: Int = 0, context: RenderContext
    ) -> (vertical: Bool, horizontal: Bool, settled: (width: Int, height: Int)?) {
        // Drawn over the content for the pointer, the bars take no room, and
        // nothing is measured to decide them: the content is laid out once.
        guard !context.environment.scrollIndicatorsOverlayContent else { return (false, false, nil) }
        let verticalPolicy = context.environment.verticalScrollIndicatorVisibility
        let horizontalPolicy = context.environment.horizontalScrollIndicatorVisibility
        // Only the scrollbar style reserves a COLUMN on the vertical axis; the
        // text indicators take lines, not a column — written over the edge lines
        // and decided after the render from what is actually hidden, or under
        // `.visible` reserved, which `textLines` answers for in the probe below.
        // The horizontal axis has no text form, so its bar stands whatever the
        // style says.
        let verticalBar = context.environment.scrollIndicatorStyle == .scrollbar
        var wantsScrollbar = verticalBar && verticalPolicy == .visible
        // A bar known before the content's container was published — a
        // pager's `.automatic` one decided by a measure of its own
        // (`horizontalBarDecidedFirst`) — stands from the first round, as a
        // `.visible` one does: its row is already off the container.
        var wantsHorizontalBar = horizontal && (horizontalPolicy == .visible || knownHorizontalBar)
        // Only an axis that asked to be told whether it overflows is worth
        // measuring for, and measuring is the expensive part — so a view with
        // `.visible` down one side and nothing on the other still measures
        // nothing at all, and neither does one whose bars are hidden or whose
        // vertical indicator is the text form.
        let measuresVertical = verticalBar && verticalPolicy == .automatic
        let measuresHorizontal = horizontal && horizontalPolicy == .automatic
        guard measuresVertical || measuresHorizontal else {
            return (wantsScrollbar, wantsHorizontalBar, nil)
        }
        var settled: (width: Int, height: Int)?
        let indicatorMargins = indicatorMargins(context)
        // ≤2 reservations (one per axis) ⇒ converges in ≤3 measure rounds.
        for _ in 0..<3 {
            let probeWidth = max(
                1, viewportWidth - (wantsScrollbar ? context.environment.scrollbarWidth + indicatorMargins.trailing : 0))
            // What `resolveChrome` will leave the content at these bars, and not
            // just the bar's row: a round that changes nothing hands its extents
            // to the render, which fills them.
            let probeHeight = textLines.fitted(
                viewportHeight: viewportHeight - (wantsHorizontalBar ? indicatorMargins.bottom : 0),
                horizontalBar: wantsHorizontalBar
            ).contentHeight
            // Does the content overflow at all? A yes needs no climb (see
            // above). Not on a view that also scrolls horizontally: its
            // horizontal bar reads this round's measured WIDTH. Nor for content
            // that fitted at the last render of this view, for which the
            // question can be a second measure.
            if measuresVertical, !wantsScrollbar, !horizontal, lastContentHeight > probeHeight,
                contentOverflowsCanvas(contentWidth: probeWidth, viewportHeight: probeHeight, context: context)
            {
                wantsScrollbar = true
                continue
            }
            let extents = contentExtents(
                contentWidth: probeWidth, viewportHeight: probeHeight,
                horizontal: horizontal, context: context)
            var changed = false
            if measuresVertical, !wantsScrollbar, extents.height > probeHeight {
                wantsScrollbar = true
                changed = true
            }
            if measuresHorizontal, !wantsHorizontalBar, extents.width > probeWidth {
                wantsHorizontalBar = true
                changed = true
            }
            // Only a round that changed nothing measured the dimensions the
            // caller is about to render at.
            if !changed {
                settled = extents
                break
            }
        }
        return (wantsScrollbar, wantsHorizontalBar, settled)
    }
}
