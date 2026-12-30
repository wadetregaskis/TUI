//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+Layout.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    /// Sizes the table analytically rather than by rendering it to measure.
    ///
    /// Being `Renderable`-only, `_TableCore` previously fell through `measureChild`
    /// to the fallback, which rendered the table to measure it — at the time TWICE
    /// per measure (a second render at `naturalWidth + 8` probed width-flexibility,
    /// since retired) — on top of the real render. On a 20k-row table that was
    /// ~72% of the frame (`measureChild`).
    ///
    /// The probe is unnecessary here: a table grows with the available width iff a
    /// column is `.flexible`/`.ratio` (those scale the content, which makes the
    /// hugging container fill; all-`.fixed` columns give a fixed-width content the
    /// container hugs). So flexibility is derived analytically and only the natural
    /// render remains — a single render whose context mirrors the fallback's first
    /// render exactly (`isMeasuring`, cleared `hasExplicitWidth`, proposed size),
    /// so the reported size is identical to what the fallback produced.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // In a navigation stack's covered root, no rows: what it takes building
        // none (A-NAVHIDDEN-1 (b)).
        if context.drawsNoLazyRows() { return context.coveredCollectionSize(proposal: proposal) }
        // A `scrollTo` searching the rows of a column above (SCROLL-FIT)
        // asks only whether a row here carries its key.
        if let search = ScrollKeyLocate.search(in: context),
            !search.marksTarget
        {
            let rows = isPrepared ? data : (flattenedOutline(context)?.values ?? data)
            if rows.contains(where: { identityKey($0.id) == search.key }) { search.found = true }
            return .zero
        }
        if isPrepared {
            return measuredSizeThatFits(proposal: proposal, context: context)
        }
        return RenderObservation.observingBodyClosure(of: Self.self, context: context, observesWhenMeasuring: true) {
            measuredSizeThatFits(proposal: proposal, context: context)
        }
    }

    private func measuredSizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // Filling a horizontal scroll view's height (`horizontalCanvasHeight`):
        // the height it is offered, flexibly, as a `List` answers there, and
        // as wide as it is drawn at the viewport's height.
        if let viewportHeight = horizontalCanvasHeight(proposal: proposal, context: context) {
            var drawn = context
            drawn.availableHeight = viewportHeight
            let size = measuredSizeThatFits(proposal: proposal, context: drawn)
            return ViewSize(
                width: size.width, height: context.availableHeight,
                isWidthFlexible: size.isWidthFlexible, isHeightFlexible: true)
        }
        var context = RowSelectionIndicator.resolvingForTable(context)
        Self.claimCellText(in: &context)
        if let style = customStyle(context.environment) {
            return style.measureBody(
                configuration: TableStyleConfiguration(table: AnyView(self)), proposal: proposal,
                context: context)
        }
        if let prepared = prepared(context, measuring: true) {
            return prepared.sizeThatFits(proposal: proposal, context: context)
        }
        // As the render places them (`renderToBuffer(context:)`), or the two
        // disagree about the bar's column while the table holds the focus.
        context = Self.placingScrollIndicators(context, focusID: focusID)
        var measureContext = context
        measureContext.isMeasuring = true
        // Match the fallback: report the natural (minimum) size, not an expanded one.
        measureContext.hasExplicitWidth = false
        if let width = proposal.width {
            measureContext.availableWidth = width
        }
        if let height = proposal.height {
            measureContext.availableHeight = height
        }
        // Compact, the columns it keeps at this width, measured as drawn.
        if let fitted = compactlyFitted(measureContext) {
            return fitted.measuredSizeThatFits(proposal: proposal, context: context)
        }
        // Pulled (``renderPulled(context:)``), its rows' height, held: measured
        // at that, its rows all fit, and it draws no bar of its own.
        let pulled = pulledHeight(context: measureContext)
        if let pulled {
            measureContext.availableHeight = pulled
            // Rows of varying height: as wide as its columns, measured
            // without a row, where the analytic measure would sum every row.
            if usesMultiLineLayout, let width = pulledWidth(context: measureContext) {
                return ViewSize(
                    width: width, height: pulled,
                    isWidthFlexible: columns.contains { $0.effectiveWidth.growsWithAvailableWidth },
                    isHeightFlexible: false)
            }
        }

        // A table's dimensions are arithmetic, not something to be discovered
        // by building the thing and measuring the result. Rendering the whole
        // table — styled cells, ANSI-aware padding, scrollbar, chrome — just to
        // read its buffer's size back off it dominated the measure pass of
        // large tables, and the sizing passes ask far more often than the
        // render does. Single-line tables are answered outright; multi-line
        // ones in every shape but one (see `analyticMultiLineSize`).
        let size: (width: Int, height: Int)
        // Both analytic paths answer "the rows, and the indicator lines an
        // OVERFLOWING table draws". Under
        // ``EnvironmentValues/alwaysShowsVerticalTextIndicators`` the two lines
        // are drawn whether or not anything is hidden, so a table whose rows fit
        // measured two lines shorter than it drew — and a container that
        // believed the measurement then handed it a viewport two lines too
        // short, in which the reservation ate two of the three rows it exists to
        // protect. The render is the authority on what the render does; a mode
        // this rare does not earn a third copy of the reservation arithmetic
        // (which is what the first two copies disagreeing about it cost).
        // The style question too: `.visible` with a SCROLLBAR spends a column,
        // not a line, and both analytic paths already handle that shape.
        do {
            if measureContext.environment.alwaysShowsVerticalTextIndicators,
                measureContext.environment.scrollIndicatorStyle == .text
            {
                let buffer = renderToBuffer(context: measureContext)
                size = (buffer.width, buffer.height)
            } else if usesMultiLineLayout {
                size =
                    try analyticMultiLineSize(context: measureContext)
                    ?? {
                        let buffer = renderToBuffer(context: measureContext)
                        return (buffer.width, buffer.height)
                    }()
            } else {
                size = try analyticSingleLineSize(context: measureContext)
            }
        } catch {
            // Columns that do not fit: measured as drawn, the window's columns
            // over the rows and the horizontal scrollbar's line under them.
            let laidOut = overflowingLayout(measureContext)
            let barLines = laidOut.table.horizontalWindow?.barLines ?? 0
            var size = laidOut.table.measuredSizeThatFits(
                proposal: ProposedViewSize(width: proposal.width, height: proposal.height.map { $0 - barLines }),
                context: laidOut.context)
            // Pulled, its rows' height and the bar's line under them
            // (`pulledBarLines`, which its lines leave out when measured) —
            // and filed again as a view that bands its rows, which the
            // window's measure, not itself pulled, withdrew.
            if let pulled {
                context.notePulledBand(true)
                size.height = pulled + (measureContext.environment.showsHorizontalScrollbar(overflowing: true) ? 1 : 0)
            } else {
                size.height += barLines
            }
            return size
        }

        // `.fit` is content-sized (a fixed width derived from the data), so
        // like `.fixed` it does not grow with the available width. The height is
        // flexible where the table was given one (`hasExplicitHeight`: a frame,
        // a window, a sheet), as a `List`'s is and SwiftUI's table's: a table
        // takes the height it is offered and scrolls what does not fit, so a
        // stack deals it a share rather than measuring it at one (decisions
        // A-LAYOUT-1). Given none — in a vertical scroll view, which offers its
        // content no height — it fills nothing (`filled(_:toRows:knownWidth:)`),
        // so it is its rows' height, and a column keeps that whole (decisions
        // TABLE-IN-SCROLL-HEIGHT). Flexible there, three tables in a scroll
        // view's column were each dealt a third of their rows' total.
        //
        // In scroll content it was capped at the scroll view's viewport until
        // SCROLL-FIT P7 (TABLE-IN-SCROLL-HEIGHT's `scrollViewportCap`), so that
        // a tall table scrolled its own rows and built only those on screen;
        // it is now its rows' height, and pulled where a column pulls it
        // (``pulledHeight(context:)``), which builds only the rows on screen.
        // Where nothing pulls it (below a container that draws its children
        // whole) it is drawn whole, as the design rules for such a leaf.
        let fillsWidth = columns.contains { $0.effectiveWidth.growsWithAvailableWidth }
        return ViewSize(
            width: size.width, height: pulled ?? size.height,
            isWidthFlexible: fillsWidth, isHeightFlexible: context.hasExplicitHeight)
    }

    // A-SCROLLFIT-2, SCROLL-FIT design 2a: a horizontal scroll view proposes
    // its own height to its content.
    /// The viewport's height, when this table stands in a horizontal scroll
    /// view's content, given a height, and is asked how tall it would be with
    /// nothing to stop it (no height proposed, offered the natural-extent
    /// ladder's budget); `nil` anywhere else.
    ///
    /// A horizontal scroll view proposes its own height to its content,
    /// so a table there is that height
    /// and scrolls its own rows, as in SwiftUI. It answers the budget,
    /// flexibly, so the ladder reads it as filling what it is offered, as a
    /// `List` answers (`_ListCore.sizeThatFits`), and is measured at the
    /// viewport's height, which it is drawn at: its columns are as wide as the
    /// rows that show there. Measured at the budget instead, a table of fewer
    /// rows than the budget's lines said its rows' height and was drawn whole
    /// at it, scrolled by the view (63 lines at 60 rows), and a taller one
    /// built every row the budget reached for the width the view asks first
    /// (4,156 at 10,000 rows) and then drew 21.
    ///
    /// `asksWholeContentWidth` is set only on a horizontal scroll view's canvas,
    /// and a two-axis view's content is given no height, so the viewport read
    /// (which tells the memos above not to keep what read it) is made only
    /// there.
    private func horizontalCanvasHeight(proposal: ProposedViewSize, context: RenderContext) -> Int? {
        guard proposal.height == nil, context.hasExplicitHeight, NaturalExtent.isBudget(context.availableHeight),
            context.environment.asksWholeContentWidth, let viewport = context.environment.scrollViewportSize
        else { return nil }
        return max(1, viewport.height)
    }

    /// The single-line table's rendered size, computed without building its
    /// rows: the header and column arithmetic are O(columns), the content
    /// block is a fixed-size stand-in reporting the exact line count and
    /// width the real rows would occupy, and the shared ``ContainerView``
    /// chrome is *measured* for real so padding/border/fill semantics stay
    /// exactly the render path's. Mirrors the corresponding line/width
    /// choices in `renderToBuffer` / `buildScrollbarContent` /
    /// `buildPopulatedContent` — TableAnalyticMeasureTests holds the two
    /// paths equal across the configuration matrix.
    ///
    /// Throws where the columns do not fit beside one another, as the width
    /// pass finds (``plainColumnWidths(availableWidth:spacing:gutter:context:)``).
    private func analyticSingleLineSize(
        context: RenderContext
    ) throws(TableColumnsOverflow) -> (width: Int, height: Int) {
        let palette = context.environment.palette
        let gutter = selectionGutter(context.environment)
        let rowArea = max(1, context.availableHeight - chromeLines(context.environment))
        // As the window decided it, where the columns scroll sideways.
        let wantsScrollbar =
            horizontalWindow?.showsVerticalBar
            ?? (!data.isEmpty
                && context.environment.verticalScrollIndicators(
                    overflowing: data.count > rowArea
                ).bar)
        let innerWidth = innerWidth(context.availableWidth, context.environment, showsBar: wantsScrollbar)
        let contentInnerWidth = max(1, innerWidth - (wantsScrollbar ? context.environment.scrollbarWidth : 0))
        // The columns stop short of the bar by the spacing; the rows' fills do
        // not (`View.scrollbarSpacing(_:)`).
        let columnsWidth = max(1, contentInnerWidth - context.environment.rowScrollbarSpacing(showsBar: wantsScrollbar))
        let columnWidths = try plainColumnWidths(
            availableWidth: columnsWidth, spacing: columnSpacing, gutter: gutter,
            context: context)
        var headerLine = renderHeader(
            columnWidths: columnWidths, gutter: gutter, palette: palette, context: context
        ).text
        if wantsScrollbar {
            headerLine += String(
                repeating: " ", count: max(0, innerWidth - headerLine.strippedLength))
        }

        let contentSize: (width: Int, height: Int)
        if data.isEmpty {
            // As `emptyContent` draws it: wrapped where it is too long.
            let lines = placeholderLines(innerWidth: innerWidth, rowArea: rowArea, gutter: gutter, context: context)
            contentSize = (gutter + lines.map(\.strippedLength).max()!, lines.count)
        } else if wantsScrollbar {
            // The scrollbar path fills the whole content area: every line is
            // the row content padded to `contentInnerWidth` plus the bar's
            // cells — two of them under `.scrollbarWidth(2)`, which a `+ 1`
            // measured one short wherever no header line set the width.
            contentSize = (contentInnerWidth + context.environment.scrollbarWidth, rowArea)
        } else {
            // The plain path emits the visible rows plus indicator lines,
            // filling the content area exactly when overflowing; rows are
            // padded to the table's content width, but an indicator line can
            // exceed it ("▼ N more below" on narrow tables), so the ones the
            // render pass would draw at the current scroll state are built
            // (O(1) each) and folded into the width.
            let contentWidth = tableContentWidth(columnWidths, within: innerWidth, gutter: gutter)
            var widest = contentWidth
            if data.count > rowArea {
                let persistedFocusID = persistedFocusID(context)
                let (handler, _) = resolveHandler(
                    persistedFocusID: persistedFocusID,
                    stateStorage: context.requiredStateStorage,
                    context: context, contentHeight: rowArea, overflows: { _ in true })
                let window = reserveIndicatorLines(
                    handler: handler, contentHeight: rowArea, context: context)
                // Measure with the SAME locale the display path uses, or a
                // grouped "12,000" would be measured as "12000" and the column
                // sized one cell short.
                let measureLocale = context.environment.locale
                // From the pair just computed, NOT from the handler: this is a
                // measure pass and it no longer publishes them there.
                let rowsAbove = window.origin
                let rowsBelow = max(0, data.count - (window.origin + window.viewport))
                if rowsAbove > 0 {
                    widest = max(
                        widest,
                        scrollIndicatorWidth(
                            direction: .up, count: rowsAbove,
                            unit: .rows,
                            width: contentWidth, locale: measureLocale))
                }
                if rowsBelow > 0 {
                    widest = max(
                        widest,
                        scrollIndicatorWidth(
                            direction: .down, count: rowsBelow,
                            unit: .rows,
                            width: contentWidth, locale: measureLocale))
                }
            }
            contentSize = (widest, min(data.count, rowArea))
        }

        return analyticSize(headerLine: headerLine, content: contentSize, showsBar: wantsScrollbar, context: context)
    }

    /// A multi-line table's size, computed rather than rendered — or `nil` for
    /// the one shape that cannot be, which falls back to the render.
    ///
    /// Two of the three shapes are pure arithmetic:
    ///
    /// * **A bar is drawn.** The bar costs a column, not a line, and
    ///   ``composeMultiLineRows`` pads its output to the content area before
    ///   merging the bar in as the rightmost cell. The block is therefore the
    ///   content area exactly, whatever the rows do — not one row need be
    ///   wrapped to know the size.
    /// * **The rows fit.** No indicator, no clip, so the block is the sum of
    ///   their heights. Bounded work: rows that fit are at most a viewport's
    ///   worth.
    ///
    /// The third — overflowing with no bar — has the content area for a height
    /// but a *width* that a "▼ N more rows below" line can exceed on a narrow
    /// table, and that N comes from the scroll window. Reimplementing the
    /// window here would put a second copy of that arithmetic in this file, the
    /// mistake that keeps `List` and `Table` drifting apart, so it renders.
    ///
    /// This matters because the *sizing* passes ask far more often than the
    /// render does: `NaturalExtent.measure` walks a ladder of ever-larger height
    /// budgets looking for the content's natural extent (see the ScrollView
    /// extent ladder), and every rung was building the whole table to read
    /// `buffer.height` back off it.
    ///
    /// `TableAnalyticMeasureTests` holds this equal to the rendered size across
    /// the multi-line configuration matrix, including the ladder's tall budgets.
    ///
    /// Throws where the columns do not fit beside one another, as the width
    /// pass finds (``plainColumnWidths(availableWidth:spacing:gutter:context:)``).
    private func analyticMultiLineSize(
        context: RenderContext
    ) throws(TableColumnsOverflow) -> (width: Int, height: Int)? {
        // Empty is a placeholder line, not rows — the render's business.
        guard !data.isEmpty else { return nil }
        let palette = context.environment.palette
        let gutter = selectionGutter(context.environment)
        let rowArea = max(1, context.availableHeight - chromeLines(context.environment))
        // Decide the bar exactly as `renderToBuffer` does — at the width a bar
        // WOULD leave, where rows wrap taller and so overflow soonest.
        let overflows = multiLineOverflows(
                rowArea: rowArea,
                innerWidth: innerWidth(context.availableWidth, context.environment, showsBar: true)
                    - context.environment.scrollbarWidth,
                gutter: gutter, context: context)
        let wantsScrollbar =
            horizontalWindow?.showsVerticalBar
            ?? context.environment.verticalScrollIndicators(overflowing: overflows).bar
        let innerWidth = innerWidth(context.availableWidth, context.environment, showsBar: wantsScrollbar)
        let contentInnerWidth = max(1, innerWidth - (wantsScrollbar ? context.environment.scrollbarWidth : 0))
        // The columns stop short of the bar by the spacing; the rows' fills do
        // not (`View.scrollbarSpacing(_:)`).
        let columnsWidth = max(1, contentInnerWidth - context.environment.rowScrollbarSpacing(showsBar: wantsScrollbar))
        let columnWidths = try plainColumnWidths(
            availableWidth: columnsWidth, spacing: columnSpacing, gutter: gutter,
            context: context)
        let contentWidth = tableContentWidth(columnWidths, within: innerWidth, gutter: gutter)

        let content: (width: Int, height: Int)
        if wantsScrollbar {
            // A bar costs columns, not a line, and ``composeMultiLineRows``
            // pads its output to the content area before merging the bar in as
            // the rightmost cells. So the block is the area, exactly, whatever
            // the rows do — no row need be wrapped at all to know this. Its
            // width is the composer's (``multiLineRowWidth(tableContentWidth:innerWidth:barWidth:environment:)``):
            // the rows run on past the columns by the spacing kept clear of
            // the bar, and the bar is as wide as it is drawn. A `+ 1` here
            // measured neither, hidden while a header line set the width.
            let barWidth = context.environment.scrollbarWidth
            content = (
                Self.multiLineRowWidth(
                    tableContentWidth: contentWidth, innerWidth: innerWidth, barWidth: barWidth,
                    environment: context.environment) + barWidth,
                rowArea
            )
        } else if !overflows {
            // Rows that fit draw no indicator and take no clip, so the block is
            // exactly their lines, each padded to the row content width.
            var totalLines = 0
            let headers = sectionHeaderHeights(columnWidths: columnWidths, context: context)
            for index in data.indices {
                totalLines += entryHeight(index, columnWidths: columnWidths, context: context, headers: headers)
            }
            content = (contentWidth, totalLines)
        } else {
            // Overflowing without a bar: the height is the content area, but a
            // "▼ N more rows below" line can be WIDER than the rows on a narrow
            // table, and that N comes from the scroll window. Declined rather
            // than reimplemented — see above.
            return nil
        }
        // The chrome is then *measured* for real, exactly as the single-line
        // analytic does, so border/padding semantics stay the render path's
        // rather than being duplicated as arithmetic here.
        var headerLine = renderHeader(
            columnWidths: columnWidths, gutter: gutter, palette: palette, context: context
        ).text
        if wantsScrollbar {
            headerLine += String(
                repeating: " ", count: max(0, innerWidth - headerLine.strippedLength))
        }
        return analyticSize(headerLine: headerLine, content: content, showsBar: wantsScrollbar, context: context)
    }

    /// The table's outer size, given the header line and the content block's
    /// dimensions: the shared ``ContainerView`` chrome measured around a
    /// fixed-size stand-in for the rows. Both analytic paths end here so
    /// neither can drift from the container `renderToBuffer` builds.
    func analyticSize(
        headerLine: String, content: (width: Int, height: Int), showsBar: Bool, context: RenderContext
    ) -> (width: Int, height: Int) {
        let container = ContainerView(
            title: nil,
            style: containerStyle(context.environment),
            padding: drawnPadding
        ) {
            VStack(alignment: .leading, spacing: 0) {
                // The header's SIZE, not its line: what `_TableHeaderView` draws,
                // the line with its leading inset cell and the trailing ones, on
                // one line or none. The line is a string built afresh for every
                // ask, and the pass's measure memo keys this container by a hash
                // that reads its buffer's address, which, since the memo keeps
                // every value it stored to the pass's end, is a new one each time:
                // every ask of a table measured more than once in a pass measured
                // its chrome again (`TableChromeMeasureMemoTests`). Sizes alone
                // hash the same whenever they are the same.
                _TableSizeStub(
                    width: headerLines(context.environment) > 0
                        ? headerLine.strippedLength + 1 + trailingPadding(context.environment, showsBar: showsBar) : 0,
                    height: headerLines(context.environment) > 0 ? 1 : 0)
                // The rows' lines with the inset cells each draws (`TableRowInset`,
                // `TableTrailingInset`).
                _TableSizeStub(
                    width: content.height > 0
                        ? content.width + 1 + trailingPadding(context.environment, showsBar: showsBar) : content.width,
                    height: content.height)
            }
        }
        let measured = measureChild(
            container,
            proposal: ProposedViewSize(
                width: context.availableWidth, height: context.availableHeight),
            context: context)
        return (measured.width, measured.height)
    }
}
