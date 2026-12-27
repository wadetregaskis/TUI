//  🖥️ TUI — A Terminal UI framework for Swift
//  Table+Pulled.swift
//
//  SCROLL-FIT's pull for a `Table` inside a scroll view.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUILists
import TUIView

// MARK: - SCROLL-FIT's pull

/// A pulled table's lines (``_TableCore/pulledLines(context:)``): the chrome
/// above its rows, their count, and the chrome below them.
struct PulledTableLines {
    /// The lines above the rows: the top border and the header.
    let top: Int
    /// The rows.
    let count: Int
    /// The lines below the rows: the horizontal scrollbar's and the bottom
    /// border.
    let bottom: Int
    /// The header's lines, the last of ``top``'s.
    let header: Int
    /// The horizontal scrollbar's lines, the first of ``bottom``'s.
    let bar: Int

    /// The lines pinned over the scroll view's viewport while the rows are
    /// under its edges, which a page key does not count.
    var pinned: Int { header + bar }
}

extension _TableCore {
    // SCROLL-FIT designs P3, P4 and P6.
    /// A table's lines as a scroll view's pull reads them: the chrome above
    /// its rows (a border, the header), its rows — one
    /// line each, or of varying height on the multi-line layout (lines above
    /// one, or sections) — and the chrome below (the horizontal scrollbar's
    /// line, `bar`, where its columns do not fit across, and a border); or
    /// `nil` when it is drawn as before: outside scroll
    /// content, given a height, below a container that does not pull, a style
    /// of the app's own, rows of varying height whose columns do not fit
    /// across, or no rows.
    ///
    /// `measuringBar` leaves the bar's line out of a single-line table's lines
    /// for its measure to add (`measuredSizeThatFits`), which finds whether
    /// the columns fit as it measures them: asked here too, every rung of the
    /// scroll view's measuring ladder laid them out again.
    private func pulledLines(context: RenderContext, measuringBar: Bool = false) -> PulledTableLines? {
        let environment = context.environment
        guard context.scrollContentOriginDepth != 0, !context.hasExplicitHeight,
            !data.isEmpty, horizontalWindow == nil, customStyle(environment) == nil,
            context.isPulledWhereItStands, let bar = measuringBar ? 0 : pulledBarLines(context)
        else { return nil }
        let border = borderWidth(environment)
        return PulledTableLines(
            top: border + headerLines(environment), count: data.count, bottom: bar + border, header: headerLines(environment),
            bar: bar)
    }

    /// The line a pulled table keeps under its rows for its horizontal
    /// scrollbar: one where its columns do not fit across and the bar takes a
    /// line of its own (``horizontallyWindowed(_:)``), none where they fit.
    /// `nil` for rows of varying height whose columns do not fit, which are
    /// drawn as before.
    private func pulledBarLines(_ context: RenderContext) -> Int? {
        guard columns.count > 1 else { return 0 }
        var context = RowSelectionIndicator.resolvingForTable(context)
        Self.claimCellText(in: &context)
        context = Self.placingScrollIndicators(context, focusID: focusID)
        let environment = context.environment
        let fits =
            (try? plainColumnWidths(
                availableWidth: columnsWidth(context.availableWidth, environment, showsBar: false),
                spacing: columnSpacing, gutter: selectionGutter(environment), context: context)) != nil
        if fits { return 0 }
        if usesMultiLineLayout { return nil }
        return environment.showsHorizontalScrollbar(overflowing: true) ? 1 : 0
    }

    /// The table's measure when it is pulled: its rows' height, filed as a
    /// view that bands its own lines, so the column above hands it a request.
    /// Withdrawn otherwise. Rows of varying height are priced at the running
    /// pitch of those measured, and before any is drawn at a line each,
    /// building none (sampled in the measure, each rung of the scroll view's
    /// measuring ladder sampled them again: more rows, more rungs, more built).
    func pulledHeight(context: RenderContext) -> Int? {
        let lines = pulledLines(context: context, measuringBar: !usesMultiLineLayout)
        context.notePulledBand(lines != nil)
        guard let lines else { return nil }
        guard usesMultiLineLayout else { return lines.top + lines.count + lines.bottom }
        // Read, never made, by a measure.
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.pulledRows)
        let kept: StateBox<PulledRows>? = context.stateStorage?.existingStorage(for: key)
        guard let rows = kept?.value, rows.hasSamples || rows.reportedRowsHeight != nil else {
            return lines.top + lines.count + lines.bottom
        }
        return lines.top + rows.estimatedRowsHeight(count: lines.count) + lines.bottom
    }

    /// A pulled table of multi-line rows' width: its columns' laid out with no
    /// bar, around its chrome — measured without a row.
    func pulledWidth(context: RenderContext) -> Int? {
        guard let columns = pulledColumns(context: context) else { return nil }
        let contentWidth = tableContentWidth(columns.widths, within: columns.innerWidth, gutter: columns.gutter)
        let headerLine = renderHeader(
            columnWidths: columns.widths, gutter: columns.gutter, palette: columns.context.environment.palette,
            context: columns.context
        ).text
        return analyticSize(
            headerLine: headerLine, content: (contentWidth, 1), showsBar: false, context: columns.context
        ).width
    }

    /// The band of a pulled table (``pulledLines(context:)``): the lines a
    /// request asks for, drawn as the table draws itself framed to the
    /// band's rows from the first of them, cut to the band's lines and
    /// answered back. With no request — the first frame's measuring walk —
    /// the table's top, as far down as the walk goes and no further than a
    /// viewport. `nil` when the table is not pulled.
    func renderPulled(context: RenderContext) -> FrameBuffer? {
        guard let lines = pulledLines(context: context) else { return nil }
        if usesMultiLineLayout { return renderPulledVariable(lines: lines, context: context) }
        let total = lines.top + lines.count + lines.bottom
        let request = context.pulledBandRequest()
        let handler = existingHandler(context)
        let band: PulledBand?
        let lineRange: Range<Int>
        if let request {
            // A row sought is placed clear of the header and the bar pinned
            // over the viewport's edges, as SwiftUI's table, whose header is
            // outside the rows it scrolls, shows it.
            let sought = { (row: Int) -> (y: Int, height: Int) in
                (lines.top + row - lines.header, lines.header + 1 + lines.bar)
            }
            let resolved = request.band(total: total) { seek in
                if seek.focusID != nil { return sought(min(handler?.focusedIndex ?? 0, lines.count - 1)) }
                return rowIndex(of: seek, in: data).map(sought)
            }
            band = resolved
            lineRange = resolved.lines
        } else {
            band = nil
            let reach =
                context.isMeasuring
                ? context.availableHeight : context.environment.scrollViewportSize?.height ?? context.availableHeight
            lineRange = 0..<max(1, min(total, reach))
        }
        // The rows the band holds, never none: a band of chrome alone draws
        // the row next to it, which the cut then leaves out.
        let first = min(max(lineRange.lowerBound - lines.top, 0), lines.count - 1)
        let rows = first..<min(max(lineRange.upperBound - lines.top, first + 1), lines.count)
        var table = self
        table.pulledOffset = rows.lowerBound
        var framed = context
        framed.availableHeight = lines.top + rows.count + lines.bottom
        // A handler a measure made keeps the height that measure was handed
        // as its viewport until a frame draws (`resolveHandler`), and a
        // measuring walk draws the rows it says: under `.fixedSize` at the
        // window's root, the 4,093 rows of the ladder's first rung, for the
        // 20 the walk keeps (SCROLL-FIT P5b). Never more than the band's.
        if let handler, handler.viewportHeight > rows.count { handler.viewportHeight = rows.count }
        let drawn = table.drawn(context: framed)
        // The drawing's lines that hold the band's: its chrome above, its rows
        // from the band's first, its chrome below.
        func drawnLine(_ line: Int) -> Int {
            if line < lines.top { return line }
            if line < lines.top + lines.count { return line - rows.lowerBound }
            return line - lines.count + rows.count
        }
        var buffer = drawn.lines(in: drawnLine(lineRange.lowerBound)..<(drawnLine(lineRange.upperBound - 1) + 1))
        if request != nil, !context.isMeasuring {
            buffer.overlays += pinnedChrome(
                of: drawn, lines: lines, rowLines: lines.count, drawnRowLines: rows.count, bandLines: lineRange)
        }
        if let handler = existingHandler(context), !context.isMeasuring {
            buffer.markPulledControl(
                focusID: handler.focusID, band: lineRange, total: total, cursorLine: lines.top + handler.focusedIndex)
            // Page Up and Page Down move by the scroll view's viewport, not
            // the band's rows (B-SCROLLFIT-5), less the header and bar pinned
            // over it.
            if let request { handler.viewportHeight = max(1, request.viewportHeight - lines.pinned) }
        }
        if let band { request?.answer(band) }
        return buffer
    }

    // SCROLL-FIT design P4.
    /// A pulled table of multi-line rows: the band its rows of
    /// varying height make for the request, walked from the table's anchor
    /// (`PulledRowBand.swift`), drawn as the table draws itself framed to
    /// those rows from the first, its top clipped, and cut to the band.
    private func renderPulledVariable(lines: PulledTableLines, context: RenderContext) -> FrameBuffer? {
        guard let columns = pulledColumns(context: context) else { return nil }
        let rows = pulledRows(context: context)
        rows.noteShape(width: context.availableWidth, count: lines.count)
        let request = context.pulledBandRequest()
        let handler = existingHandler(context)
        let height = { (index: Int) in
            entryHeight(index, columnWidths: columns.widths, context: columns.context, headers: columns.headers)
        }
        var table = self
        var framed = context
        let cut: Range<Int>
        var placed: PulledRowsBand?
        if let request {
            let cursor = min(handler?.focusedIndex ?? 0, lines.count - 1)
            let band = request.band(
                of: rows, count: lines.count, top: lines.top, bottom: lines.bottom, pitch: height,
                key: { identityKey(data[$0].id) }, ordinal: { key in data.firstIndex { identityKey($0.id) == key } },
                seekRow: { seek in seek.focusID != nil ? cursor : rowIndex(of: seek, in: data) },
                seekChrome: (lines.header, lines.bar))
            table.pulledOffset = band.firstRow
            table.pulledClip = band.clip
            framed.availableHeight = band.frameHeight(top: lines.top, bottom: lines.bottom)
            cut = band.drawnLines
            placed = band
        } else {
            let reach =
                context.isMeasuring
                ? context.availableHeight : context.environment.scrollViewportSize?.height ?? context.availableHeight
            let top = rows.top(count: lines.count, top: lines.top, bottom: lines.bottom, reach: reach, pitch: height)
            table.pulledOffset = 0
            framed.availableHeight = lines.top + top.rowLines + lines.bottom
            cut = 0..<top.lines
        }
        let drawn = table.drawn(context: framed)
        var buffer = drawn.lines(in: cut.clamped(to: 0..<max(1, drawn.height)))
        if let placed, let request {
            if !context.isMeasuring {
                buffer.overlays += pinnedChrome(
                    of: drawn, lines: lines, rowLines: placed.band.total - lines.top - lines.bottom,
                    drawnRowLines: placed.rowLines, bandLines: placed.band.lines)
            }
            if let handler = existingHandler(context), !context.isMeasuring {
                let cursor = placed.lines(
                    ofRow: min(handler.focusedIndex, lines.count - 1), viewportHeight: request.viewportHeight)
                // Never above the rows, where a row priced short of its place
                // would land on the header: a reveal reads a region there as
                // the pinned header's, drawn at the viewport's top, and
                // leaves it.
                buffer.markPulledControl(
                    focusID: handler.focusID, band: placed.band.lines, total: placed.band.total,
                    cursorLine: max(lines.top, cursor.top), cursorHeight: cursor.height)
                // Page Up and Page Down move by the scroll view's viewport,
                // in the rows it shows clear of the header and the bar pinned
                // over it (B-SCROLLFIT-5).
                handler.viewportHeight = placed.rowsOnScreen(clearOf: (lines.header, lines.bar))
            }
            request.answer(placed.band)
        }
        return buffer
    }

    /// The columns a pulled table of multi-line rows lays its rows out at:
    /// the whole width, as it draws no bar, worked out as `drawn(context:)`
    /// works them out — and the context its rows are measured in, and the
    /// lines its section headers take. `nil` where the columns do not fit.
    private func pulledColumns(
        context: RenderContext
    ) -> (widths: [Int], headers: [Int], innerWidth: Int, gutter: Int, context: RenderContext)? {
        var context = RowSelectionIndicator.resolvingForTable(context)
        Self.claimCellText(in: &context)
        context = Self.placingScrollIndicators(context, focusID: focusID)
        let gutter = selectionGutter(context.environment)
        let inner = innerWidth(context.availableWidth, context.environment, showsBar: false)
        let columnsWidth = max(1, inner - context.environment.rowScrollbarSpacing(showsBar: false))
        guard
            let widths = try? plainColumnWidths(
                availableWidth: columnsWidth, spacing: columnSpacing, gutter: gutter, context: context)
        else { return nil }
        return (widths, sectionHeaderHeights(columnWidths: widths, context: context), inner, gutter, context)
    }

    /// Puts a pulled table's handler where the band is (``pulledOffset``, its
    /// first row's top clipped by ``pulledClip``), whatever it last scrolled
    /// itself to; and passes the wheel on to the scroll view.
    func pinPulled(_ handler: ItemListHandler<Value.ID>) {
        guard let pulledOffset else { return }
        handler.scrollOffset = pulledOffset
        handler.scrollTopClipLines = pulledClip
        handler.isScrollEnabled = false
    }

    // SCROLL-FIT design 2c, B-SCROLLFIT-9.
    /// A pulled table's header and horizontal scrollbar, pinned to the scroll
    /// view's top and bottom edges while its rows are under them: a copy of each, taken from `drawn` — the table
    /// framed to the band's rows, `drawnRowLines` lines of them — as a section
    /// pins its header and footer (``OverlayLayer/scrollPinned(_:at:edge:travel:)``),
    /// at its place in the band's lines, `bandLines` of the table's: above the
    /// band or below it, where the band leaves it out. Only where the scroll
    /// view could pin it: a header at or above the band's first line (where an
    /// "N more above" line covers the first), a bar at or below its last; a
    /// copy is taken every frame one is pinned.
    ///
    /// The header is the header's lines and the side borders on them, not the
    /// top border; the bar is its line and the side borders on it. Each may
    /// travel the rows' height (`rowLines`), so the header is pushed off by
    /// the last row and the bar stops at the first, and a table below takes
    /// the edge over, as a section's header does.
    private func pinnedChrome(
        of drawn: FrameBuffer, lines: PulledTableLines, rowLines: Int, drawnRowLines: Int, bandLines: Range<Int>
    ) -> [OverlayLayer] {
        var pins: [OverlayLayer] = []
        let headerTop = lines.top - lines.header
        if lines.header > 0, headerTop <= bandLines.lowerBound {
            pins.append(
                .scrollPinned(
                    drawn.copying(lines: headerTop..<lines.top), at: headerTop - bandLines.lowerBound, edge: .top,
                    travel: rowLines, isOpaque: true))
        }
        let barTop = lines.top + rowLines
        if lines.bar > 0, barTop + lines.bar >= bandLines.upperBound {
            let drawnBar = lines.top + drawnRowLines
            pins.append(
                .scrollPinned(
                    drawn.copying(lines: drawnBar..<(drawnBar + lines.bar)), at: barTop - bandLines.lowerBound,
                    edge: .bottom, travel: rowLines, isOpaque: true))
        }
        return pins
    }

    /// What a pulled table of multi-line rows keeps between frames.
    private func pulledRows(context: RenderContext) -> PulledRows {
        guard let storage = context.stateStorage else { return PulledRows() }
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.pulledRows)
        return storage.storage(for: key, default: PulledRows()).value
    }
}
