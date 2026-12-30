//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+Sideways.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Column Width Calculation

    /// How far a `.fit` column's scan need go: single-line cells are CLIPPED
    /// to their column, so once a `.fit` column's widest-so-far already spans
    /// the whole interior, no later row can change anything visible — stop
    /// scanning. Multi-line cells instead WRAP at the column width, so there
    /// the true maximum matters and the scan must run to the end (`nil`).
    private func fitScanCap(contentWidth: Int) -> Int? {
        columns.contains(where: { $0.lineLimit > 1 }) ? nil : contentWidth
    }

    /// A `.ratio` column's width out of `contentWidth`.
    private static func ratioWidth(_ ratio: Double, of contentWidth: Int) -> Int {
        // `.ratio` takes an unvalidated Double from public API, and a ratio is
        // usually computed (`part / whole`) — so NaN and ±infinity arrive in
        // practice, and `Int(Double)` traps on both, as it does on any value
        // past Int's range. Treat a non-finite ratio as zero and clamp the rest
        // to the space actually available: a bad ratio should render a
        // degenerate column, not kill the app. Clamped in Double space, BEFORE
        // the conversion: `Int(_: Double)` traps on NaN, on ±infinity, and on
        // any finite value past Int's range (`1e30` is finite and still traps),
        // so no post-conversion clamp can save it. A column can never be wider
        // than the content area anyway, so bounding to that is both safe and
        // correct.
        let scaled: Double = Double(contentWidth) * ratio
        return scaled.isFinite ? min(contentWidth, max(0, Int(clamping: scaled))) : 0
    }

    // MARK: - Scrolling sideways

    /// This table as it draws when the plain layout's width pass found its
    /// columns do not fit beside one another
    /// (``plainColumnWidths(availableWidth:spacing:gutter:context:)``): the
    /// window of them on screen (``horizontallyWindowed(_:)``) — or, where
    /// at the height and width a window would have there is none to take,
    /// this table squeezed, as it drew before it scrolled sideways, which
    /// does not ask again. A table whose columns fit never comes here, so it
    /// pays for none of it.
    func overflowingLayout(_ context: RenderContext) -> (table: Self, context: RenderContext) {
        if let windowed = horizontallyWindowed(context) { return windowed }
        var squeezed = self
        squeezed.squeezesColumns = true
        return (squeezed, context)
    }

    // Owner ruling COMPACT-TABLE-1 (Q8 (b)), 2026-12-09, generalising the
    // file panel's fit (IF1-FIX): where SwiftUI's compact table on iPhone
    // shows its first column alone, TUI's keeps as many as fit.
    /// This table as a horizontally compact size class draws it, `nil` in a
    /// regular one and on the copy this makes: the first column, which keeps
    /// the room ``TableColumnFit/firstRoom(of:minimum:)`` gives it, and
    /// beside it as many of the others at their minimum widths as fit, the
    /// sort column first, then by their priority, then from the left
    /// (``TableColumnFit``) — the first column alone, across the table, where
    /// not even one other fits. A first column wider than its room is cut to
    /// it before any other gives way. Asked before the columns are laid out,
    /// so a first column of a flexible width never takes less than its room:
    /// a name in four cells, `fil…`, tells no row from another.
    ///
    /// The width is the one the rows have beside a vertical scrollbar, where
    /// one may show, so the columns kept fit whether or not it does. A table
    /// whose kept columns still do not fit scrolls sideways, as a regular one
    /// does.
    func compactlyFitted(_ context: RenderContext) -> Self? {
        let environment = context.environment
        guard environment.horizontalSizeClass == .compact, !fitsCompactly, horizontalWindow == nil, columns.count > 1
        else { return nil }
        let gutter = selectionGutter(environment)
        let barPossible =
            pulledOffset == nil && !data.isEmpty && environment.verticalScrollIndicators(overflowing: true).bar
        let width = columnsWidth(context.availableWidth, environment, showsBar: barPossible)
        let minimums = minimumColumnWidths(columnsWidth: width, gutter: gutter, context: context)
        let firstRoom = TableColumnFit.firstRoom(of: columns[0].effectiveWidth, minimum: minimums[0])
        let room = width - gutter
        let kept = TableColumnFit.kept(
            widths: minimums, firstRoom: firstRoom, priorities: columns.map { $0.compactPriority ?? 0 },
            sortColumn: primarySortColumnIndex, spacing: columnSpacing, room: room)
        var table = self
        table.fitsCompactly = true
        table.uncompactedColumns = columns
        table.columns = kept.map { columns[$0] }
        if kept.count == 1 {
            // Alone, across the table's whole width.
            table.columns[0].width = .flexible(min: nil, ideal: nil, max: nil)
            table.columns[0].resizedWidth = nil
        } else if case .flexible(_, let ideal, let maximum) = columns[0].effectiveWidth {
            table.columns[0].width = .flexible(min: firstRoom, ideal: ideal, max: maximum)
        } else if kept.dropFirst().reduce(minimums[0], { $0 + columnSpacing + minimums[$1] }) > room {
            // Too wide for the others beside it: cut to its room.
            table.columns[0].width = .flexible(min: firstRoom, ideal: nil, max: nil)
            table.columns[0].resizedWidth = nil
        }
        return table
    }

    /// ``compactlyFitted(_:)`` in the context `context` is drawn in, as
    /// ``drawn(context:)`` resolves it: before a pulled table's band is cut
    /// (``renderPulled(context:)``), which then draws the columns kept, as
    /// its measure measured them. `nil` under a custom style, which draws
    /// through its body.
    func compactlyFittedToDraw(_ context: RenderContext) -> Self? {
        guard context.environment.horizontalSizeClass == .compact, !fitsCompactly, columns.count > 1 else { return nil }
        var context = RowSelectionIndicator.resolvingForTable(context)
        Self.claimCellText(in: &context)
        guard customStyle(context.environment) == nil else { return nil }
        return compactlyFitted(Self.placingScrollIndicators(context, focusID: focusID))
    }

    // Decisions TABLE-HSCROLL.
    /// This table as it draws when its columns do not fit beside one another
    /// — the window of them on screen (``horizontalWindow``) — and the context
    /// to draw it in, its height less the horizontal scrollbar's line; `nil`
    /// where they fit at the width the rows have here.
    ///
    /// The columns do not fit when their minimum widths
    /// (``minimumColumnWidths(columnsWidth:gutter:context:)``) do not; the
    /// window then shows them at those widths from the column the user
    /// scrolled to, as SwiftUI's table lays its columns out at their minimums
    /// once they overflow it. Decided at the width the rows will have, so the
    /// vertical scrollbar is decided here too, at the height the horizontal
    /// one leaves, and the window carries the answer to the draw.
    ///
    /// Reads where the user scrolled to off the handler and writes nothing: a
    /// measure asks this too, and the frame that draws publishes the window
    /// (``syncHorizontalScroll(_:context:)``).
    private func horizontallyWindowed(_ context: RenderContext) -> (table: Self, context: RenderContext)? {
        guard horizontalWindow == nil, columns.count > 1 else { return nil }
        let environment = context.environment
        let gutter = selectionGutter(environment)
        let wide = columnsWidth(context.availableWidth, environment, showsBar: false)
        // Pulled (``pulledOffset``), the scroll view around it shows where it
        // is: no vertical bar of its own, and its columns the whole width.
        let barPossible =
            pulledOffset == nil && !data.isEmpty && environment.verticalScrollIndicators(overflowing: true).bar
        let narrow = barPossible ? columnsWidth(context.availableWidth, environment, showsBar: true) : wide
        let wideMinimums = minimumColumnWidths(columnsWidth: wide, gutter: gutter, context: context)

        // A line for the horizontal scrollbar, where the indicators show and
        // the rows keep at least one.
        let barLines =
            context.availableHeight - chromeLines(environment) >= 2
                && environment.showsHorizontalScrollbar(overflowing: true) ? 1 : 0
        var windowedContext = context
        windowedContext.availableHeight = context.availableHeight - barLines
        let rowArea = max(1, windowedContext.availableHeight - chromeLines(environment))
        let handler = existingHandler(context)
        let scroll = handler?.horizontalScroll
        // The column the keyboard has picked, or a sort chord just made
        // primary, scrolled into sight.
        let revealed = (handler?.columnFocus ?? scroll?.pendingReveal).flatMap { key in
            columns.firstIndex { $0.columnKey == key }
        }
        func window(columnsWidth: Int, showsBar: Bool) -> TableHorizontalWindow? {
            let minimums =
                columnsWidth == wide
                ? wideMinimums : minimumColumnWidths(columnsWidth: columnsWidth, gutter: gutter, context: context)
            guard TableHorizontalWindow.overflows(minimums, spacing: columnSpacing, gutter: gutter, columnsWidth: columnsWidth)
            else { return nil }
            let viewport = max(1, columnsWidth - gutter)
            let (stops, extent) = TableHorizontalWindow.stops(of: minimums, spacing: columnSpacing, viewport: viewport)
            let held = heldHorizontalPosition(scroll, minimums: minimums)
            var first = TableHorizontalWindow.snappedStart(
                requested: held.requested, drawn: held.drawn,
                dragging: scroll?.axis.scrollbarDragGrab != nil, stops: stops)
            if let revealed {
                first = TableHorizontalWindow.revealing(
                    column: revealed, from: first, widths: minimums, spacing: columnSpacing, viewport: viewport,
                    stops: stops)
            }
            return TableHorizontalWindow(
                first: first,
                widths: TableHorizontalWindow.shownWidths(
                    from: first, of: minimums, spacing: columnSpacing, viewport: viewport),
                stops: stops, minimums: minimums, extent: extent, viewport: viewport, showsVerticalBar: showsBar,
                barLines: barLines)
        }
        let showsBar: Bool
        if !barPossible {
            showsBar = false
        } else if usesMultiLineLayout {
            // As `drawn` asks it: at the width a bar would leave, where the rows
            // wrap tallest — here, the window's columns at that width.
            guard let barred = window(columnsWidth: narrow, showsBar: true) else { return nil }
            let overflows = windowed(barred).multiLineOverflows(
                rowArea: rowArea,
                innerWidth: innerWidth(context.availableWidth, environment, showsBar: true) - environment.scrollbarWidth,
                gutter: gutter, context: windowedContext)
            showsBar = environment.verticalScrollIndicators(overflowing: overflows).bar
        } else {
            showsBar = environment.verticalScrollIndicators(overflowing: data.count > rowArea).bar
        }
        guard let chosen = window(columnsWidth: showsBar ? narrow : wide, showsBar: showsBar) else { return nil }
        return (windowed(chosen), windowedContext)
    }

    /// Where the sideways window stands (`drawn`) and where the scrollbar or
    /// a key has asked for it since (`requested`), in THIS frame's cells, the
    /// columns `minimums` wide.
    ///
    /// The handler keeps both in the cells of the frame drawn last
    /// (``TableHorizontalScroll``), and the columns' starts are not the same
    /// from frame to frame: a `.fit` column follows its values, a `.ratio`
    /// one the table's width, and a customisation hides and moves columns. So
    /// the place is carried by the column the last frame started at: the stop
    /// the window stood at then, counted in columns from that one, is found
    /// among the columns now, and what was asked for keeps its distance from
    /// it, so a step taken since the last frame is still one step. With that
    /// column gone, no frame yet, or the columns in another order than that
    /// frame's (``TableHorizontalScroll/framedColumns``), the cells are taken
    /// as they are.
    private func heldHorizontalPosition(
        _ scroll: TableHorizontalScroll?, minimums: [Int]
    ) -> (requested: Int, drawn: Int) {
        guard let scroll else { return (0, 0) }
        let requested = scroll.axis.scrollOffset
        let drawn = scroll.drawnStart
        guard let key = scroll.framedFirstColumn,
            let now = columns.firstIndex(where: { $0.columnKey == key }),
            Self.standInOneOrder(scroll.framedColumns, columns.map(\.columnKey)),
            let then = scroll.stops.firstIndex(of: scroll.framedStart),
            let drawnThen = scroll.stops.lastIndex(where: { $0 <= drawn }), !minimums.isEmpty
        else { return (requested, drawn) }
        let moved: Int = drawnThen + now - then
        let index = max(0, min(minimums.count - 1, moved))
        var start = 0
        for width in minimums[..<index] { start += width + columnSpacing }
        let asked: Int = start + requested - drawn
        return (asked, start)
    }

    /// Whether the keys two frames both have are in the same order in each:
    /// columns may have come and gone between them, but none has moved.
    private static func standInOneOrder(_ then: [String], _ now: [String]) -> Bool {
        guard then != now else { return true }
        let before: Set<String> = Set(then)
        let after: Set<String> = Set(now)
        // Typed, and a step each: the one-line comparison of two filters is
        // past what the type checker settles in the time the gate allows.
        let kept: [String] = then.filter { after.contains($0) }
        let standing: [String] = now.filter { before.contains($0) }
        return kept == standing
    }

    /// This table narrowed to `window`'s columns.
    private func windowed(_ window: TableHorizontalWindow) -> Self {
        var table = self
        table.unwindowedColumns = columns
        table.columns = Array(columns[window.first..<min(columns.count, window.first + window.widths.count)])
        table.horizontalWindow = window
        return table
    }

    /// The width the columns lay out in, out of `width` — as `drawn` works it
    /// out: inside the border and its padding, less the vertical scrollbar
    /// and the spacing before it when `showsBar`.
    func columnsWidth(_ width: Int, _ environment: EnvironmentValues, showsBar: Bool) -> Int {
        let inner = innerWidth(width, environment, showsBar: showsBar)
        let content = max(1, inner - (showsBar ? environment.scrollbarWidth : 0))
        return max(1, content - environment.rowScrollbarSpacing(showsBar: showsBar))
    }

    /// The narrowest each column is drawn without being cut, the width it
    /// takes in a table that scrolls sideways: a `.fixed` column's width (or
    /// the one a user dragged it to), a `.fit` column's fitted width and a
    /// `.ratio` column's share, as when the columns fit; and a flexible
    /// column's `min` — or, where it states none, its header's width (its
    /// title and sort arrow), so a column is never narrower than its own
    /// header, which says what the column is (up to its `max`). Under hidden
    /// headers a column that states no minimum has none, but a cell.
    ///
    /// SwiftUI's columns have a minimum width of their own when none is
    /// stated (`NSTableColumn`'s, 10 points); a cell is coarser than a point,
    /// and one cell would show `…` and nothing else.
    private func minimumColumnWidths(columnsWidth: Int, gutter: Int, context: RenderContext) -> [Int] {
        let contentWidth = max(0, columnsWidth - columnSpacing * (columns.count - 1) - gutter)
        let cap = fitScanCap(contentWidth: contentWidth)
        let showsHeader = headerLines(context.environment) > 0
        return columns.map { column in
            let width: Int
            switch column.effectiveWidth {
            case .fixed(let fixed):
                width = fixed
            case .ratio(let ratio):
                width = Self.ratioWidth(ratio, of: contentWidth)
            case .fit:
                width = fitWidth(of: column, cappedAt: cap, context: context)
            case .flexible(let minimum, _, let maximum):
                return Self.flexibleMinimum(
                    minimum: minimum, maximum: maximum,
                    header: showsHeader ? headerTitle(for: column).strippedLength : 0)
            }
            return max(1, width)
        }
    }

    /// A flexible column's minimum width (``minimumColumnWidths(columnsWidth:gutter:context:)``):
    /// its `minimum`, or its header's width up to its `maximum`, and one cell
    /// at least.
    private static func flexibleMinimum(minimum: Int?, maximum: Int?, header: Int) -> Int {
        max(1, minimum ?? 0, min(header, maximum ?? Int.max))
    }

    /// The plain layout's column widths (``calculateColumnWidths(availableWidth:spacing:gutter:context:)``),
    /// or a throw where the columns' minimum widths do not fit in
    /// `availableWidth`: the table scrolls sideways instead (``overflowingLayout(_:)``).
    ///
    /// The question asked in the width pass itself, of the widths it found: a
    /// fixed, ratio or fit column's minimum is the width it was given there,
    /// so only a flexible column's is asked for, and its header measured only
    /// where bounds that cost no measuring do not settle it — a table whose
    /// columns fit pays one walk over its columns and nothing else.
    func plainColumnWidths(
        availableWidth: Int, spacing: Int, gutter: Int, context: RenderContext
    ) throws(TableColumnsOverflow) -> [Int] {
        let widths = calculateColumnWidths(
            availableWidth: availableWidth, spacing: spacing, gutter: gutter, context: context)
        guard horizontalWindow == nil, !squeezesColumns, columns.count > 1 else { return widths }
        // As `TableHorizontalWindow.overflows` asks it, once.
        let room: Int = availableWidth - gutter - spacing * (columns.count - 1)
        var given = 0
        var stated = 0
        var bound = 0
        for (index, column) in columns.enumerated() {
            guard case .flexible(let minimum, _, let maximum) = column.effectiveWidth else {
                given += widths[index]
                continue
            }
            stated += Self.flexibleMinimum(minimum: minimum, maximum: maximum, header: 0)
            // No header is wider than its bytes: no character takes more
            // cells than it has UTF-8 bytes (an escape takes none), and the
            // sort arrow and its space (` ▲`) are four.
            let headerBound: Int = column.title.utf8.count + (column.sortComparator == nil ? 0 : 4)
            bound += Self.flexibleMinimum(minimum: minimum, maximum: maximum, header: headerBound)
        }
        if given + bound <= room { return widths }
        if given + stated > room { throw TableColumnsOverflow() }
        let showsHeader = headerLines(context.environment) > 0
        var exact = given
        for column in columns {
            guard case .flexible(let minimum, _, let maximum) = column.effectiveWidth else { continue }
            exact += Self.flexibleMinimum(
                minimum: minimum, maximum: maximum, header: showsHeader ? headerTitle(for: column).strippedLength : 0)
        }
        if exact > room { throw TableColumnsOverflow() }
        return widths
    }

    /// Hands the handler this frame's window — where the keys and the wheel
    /// step from, and what the horizontal scrollbar measures — or tells it
    /// the columns fit, so the keys go on to whatever else wants them.
    /// Render only: a measure is offered a width the frame may not get.
    func syncHorizontalScroll(_ handler: ItemListHandler<Value.ID>, context: RenderContext) {
        guard !context.isMeasuring else { return }
        guard let window = horizontalWindow else {
            // A table whose columns have always fitted has nothing to clear.
            if handler.horizontalScroll?.scrolls == true || handler.horizontalScroll?.pendingReveal != nil {
                handler.horizontalScroll?.stops = []
                handler.horizontalScroll?.pendingReveal = nil
            }
            return
        }
        var scroll = handler.horizontalScroll ?? TableHorizontalScroll()
        scroll.stops = window.stops
        scroll.drawnStart = window.offset
        scroll.framedStart = window.offset
        // `columns` are the window's here: its first is the one drawn from.
        scroll.framedFirstColumn = columns.first?.columnKey
        scroll.framedColumns = (unwindowedColumns ?? columns).map(\.columnKey)
        scroll.pendingReveal = nil
        scroll.axis.extent = window.extent
        scroll.axis.viewportHeight = window.viewport
        scroll.axis.scrollOffset = window.offset
        // The bar, the wheel and the keys all go by it, as the rows' do by the handler's.
        scroll.axis.isScrollEnabled = context.environment.isScrollEnabled
        handler.horizontalScroll = scroll
    }

    /// Whether `drawn` draws the vertical scrollbar beside rows `rowArea`
    /// lines tall. A single-line table decides a scrollbar cheaply (one line
    /// per row). A multi-line table's overflow is its total WRAPPED height, so
    /// that walk is only run when a bar is in play at all — scrollbars are
    /// opt-in (`.hidden` by default), which is what keeps the default path
    /// free of it (see `multiLineOverflows`). A table that scrolls sideways
    /// decided this with its window, at the height the horizontal scrollbar
    /// leaves (``horizontallyWindowed(_:)``).
    func drawsVerticalScrollbar(rowArea: Int, gutter: Int, context: RenderContext) -> Bool {
        if let decided = horizontalWindow?.showsVerticalBar { return decided }
        // Pulled, the scroll view around it shows where it is.
        guard pulledOffset == nil else { return false }
        guard !data.isEmpty else { return false }
        let environment = context.environment
        return environment.verticalScrollIndicators(
            overflowing: usesMultiLineLayout
                ? multiLineOverflows(
                    rowArea: rowArea,
                    innerWidth: innerWidth(context.availableWidth, environment, showsBar: true)
                        - environment.scrollbarWidth,
                    gutter: gutter, context: context)
                : data.count > rowArea
        ).bar
    }

    /// Where this frame draws the horizontal scrollbar, and its track's
    /// length: on the line the window kept for it under the rows — or over
    /// their last line, under `.overContent` with the pointer over the table
    /// and the focus elsewhere, as the vertical bar is drawn over their last
    /// column then, and as a `ScrollView` draws its own; `nil` where the
    /// columns fit, or no bar is drawn. Over the rows the track stops short
    /// of the vertical bar drawn over them, where there is one; there must
    /// be a line besides the one it covers, as in a `ScrollView`.
    private func horizontalBarPlacement(
        lineCount: Int, gutter: Int, handler: ItemListHandler<Value.ID>?, overlaidBarColumn: Int?,
        context: RenderContext
    ) -> (overRows: Bool, length: Int)? {
        guard let window = horizontalWindow else { return nil }
        if window.barLines > 0 { return (false, window.viewport) }
        guard lineCount > 1, let handler,
            context.environment.overlaidHorizontalScrollbar(overflowing: true, hovered: handler.isPointerOver)
        else { return nil }
        let length = min(window.viewport, (overlaidBarColumn ?? Int.max) - gutter)
        return length > 0 ? (true, length) : nil
    }

    /// The horizontal scrollbar drawn where ``horizontalBarPlacement(lineCount:gutter:handler:overlaidBarColumn:context:)``
    /// says: appended to the rows' lines, on the line the window kept for it,
    /// or over their last line — what was drawn there going, its runs, claims
    /// and cells' regions with it, so a press there reaches the bar. It meets
    /// the vertical bar beside the rows (`besideBar`), or the one drawn over
    /// them, at a corner. Returns the bar's track length, `nil` where none is
    /// drawn.
    func drawHorizontalScrollbar(
        on rows: inout _TableDrawnRows, widths: inout [Int], gutter: Int, besideBarAt besideBar: Int?,
        state: PopulatedRenderState?, context: RenderContext
    ) -> Int? {
        guard let window = horizontalWindow,
            let placement = horizontalBarPlacement(
                lineCount: rows.lines.count, gutter: gutter, handler: state?.handler,
                overlaidBarColumn: state?.overlaidScrollbarColumn, context: context)
        else { return nil }
        let bar = horizontalScrollbarLine(
            window, length: placement.length, gutter: gutter,
            verticalBarAt: besideBar ?? state?.overlaidScrollbarColumn, width: widths.max() ?? 0,
            flash: state?.handler.indicatorFlash.strength(context: context),
            hoveredCell: state?.handler.horizontalScroll?.axis.liftedBarCell, context: context)
        if placement.overRows {
            let last = rows.lines.count - 1
            rows.runs.removeAll { $0.offsetY == last }
            rows.claims = rows.claims.compactMap {
                $0.clipped(toColumns: $0.offsetX..<($0.offsetX + $0.width), rows: 0..<last)
            }
            rows.payload = rows.payload.clipped(toRows: 0..<last)
            rows.lines.removeLast()
            widths.removeLast()
        }
        rows.claims += bar.claims.map { $0.shifted(byX: 0, y: rows.lines.count) }
        rows.lines.append(bar.text)
        widths.append(bar.width)
        return placement.length
    }

    /// The horizontal scrollbar's line, as a row line: blank across the
    /// gutter, the bar under the columns that scroll, blank to the vertical
    /// scrollbar's column — a corner of its track there, when there is one,
    /// as a `ScrollView` draws where its two bars meet — and on to `width`.
    private func horizontalScrollbarLine(
        _ window: TableHorizontalWindow, length: Int, gutter: Int, verticalBarAt barColumn: Int?, width: Int,
        flash: Double?, hoveredCell: Int?, context: RenderContext
    ) -> (text: String, claims: [OpacityRegion], width: Int) {
        let environment = context.environment
        let palette = environment.palette
        var row = ClaimingRow()
        row.skip(cells: gutter)
        row.append(
            contentsOf: ScrollbarRenderer.horizontalScrollbar(
                width: length, extent: window.extent, viewport: window.viewport, offset: window.offset,
                arrows: environment.scrollbarArrows, proportional: environment.scrollbarProportionalThumb,
                colors: .resting(in: palette, flash: flash, hoveredCell: hoveredCell).spelled(context.textSpelling)))
        if let barColumn, barColumn > row.cells {
            row.skip(cells: barColumn - row.cells)
            ScrollbarRenderer.appendCorner(to: &row, in: environment)
        }
        if width > row.cells { row.skip(cells: width - row.cells) }
        return (row.text, row.claims, row.cells)
    }

    /// The horizontal scrollbar's region: its arrows step a column, its track
    /// pages and its thumb drags, through the handler's axis, which the next
    /// frame snaps to a column (``TableHorizontalWindow/snappedStart(requested:drawn:dragging:stops:)``).
    /// Operating it focuses the table, as the vertical bar's does.
    @MainActor
    func attachHorizontalScrollbarHandler(
        to buffer: inout FrameBuffer, length: Int?, gutter: Int, state: PopulatedRenderState, context: RenderContext
    ) {
        guard let length, !isDisabled(in: context), let axis = state.handler.horizontalScroll?.axis else { return }
        // The bar's line is the rows' last, above the bottom border, whether
        // it was kept for the bar or the bar is drawn over it.
        let border = borderWidth(context.environment)
        ScrollbarRenderer.attach(
            ScrollbarPlacement(
                .horizontal, x: border + Self.containerPadding.leading + gutter, y: buffer.height - 1 - border,
                length: length, hitOrder: .inFront),
            to: &buffer, scrolling: axis, focusing: state.focusID,
            repeatToken: "table-hscrollbar-repeat-\(context.identity.path)",
            reportingChangesTo: { DrawnScrollPosition(axis) }, context: context)
    }

    func calculateColumnWidths(
        availableWidth: Int, spacing: Int, gutter: Int, context: RenderContext
    ) -> [Int] {
        guard !columns.isEmpty else { return [] }
        // A window of columns scrolled sideways is drawn at the widths it chose.
        if let horizontalWindow { return horizontalWindow.widths }

        let totalSpacing = spacing * (columns.count - 1)
        let contentWidth = max(0, availableWidth - totalSpacing - gutter)
        let fitScanCap = fitScanCap(contentWidth: contentWidth)

        var widths = [Int](repeating: 0, count: columns.count)
        var usedWidth = 0
        var flexibleIndices: [Int] = []
        var flexibleBounds: [(min: Int?, ideal: Int?, max: Int?)] = []

        for (index, column) in columns.enumerated() {
            switch column.effectiveWidth {
            case .fixed(let fixedWidth):
                widths[index] = fixedWidth
                usedWidth += fixedWidth
            case .ratio(let ratio):
                let ratioWidth = Self.ratioWidth(ratio, of: contentWidth)
                widths[index] = ratioWidth
                usedWidth += ratioWidth
            case .fit:
                let fitted = fitWidth(of: column, cappedAt: fitScanCap, context: context)
                widths[index] = fitted
                usedWidth += fitted
            case .flexible(let minimum, let ideal, let maximum):
                flexibleIndices.append(index)
                flexibleBounds.append((minimum, ideal, maximum))
            }
        }

        if !flexibleIndices.isEmpty {
            let shared = TableFlexibleWidths.widths(
                flexibleBounds, sharing: max(0, contentWidth - usedWidth))
            for (offset, index) in flexibleIndices.enumerated() {
                widths[index] = shared[offset]
            }
        }

        // A table's only column is cut to the table. Columns too wide
        // together throw to the window of columns, which cuts the one it
        // draws (``plainColumnWidths(availableWidth:spacing:gutter:context:)``);
        // one column has nothing to scroll to, and laid out at a fixed or
        // fitted width wider than the table it ran off the edge: its text was
        // clipped with no ellipsis, trailing text was out of sight, and the
        // scrollbar's cell was drawn past the edge after it.
        if widths.count == 1 { widths[0] = min(widths[0], contentWidth) }

        return widths.map { max(1, $0) }
    }
    // 324 µs measured 2026-09-21. PERFCASE-F1: an appended row re-read every
    // row; PERFCASE-F2: so did a switch to a tab whose table had been pruned.
    /// The width a `.fit` column needs: the widest of its header and every one
    /// of its cell values, kept across frames for as long as the rows have not
    /// changed.
    ///
    /// The scan is O(rows) — all of them, not just the visible ones, so the
    /// column does not change width as the table scrolls — and it runs more
    /// than once a frame, because the analytic size and the render each ask.
    /// On five thousand rows that is 324 µs a frame for one column,
    /// whether or not anything about the table moved.
    ///
    /// This is the question `_ListCore.widestRowWidth` asks of a `List`, so it
    /// is answered the same way and with the same four guards, rather than with
    /// a second set of rules: a size entry under the table's own identity,
    /// compared against the rows' DATA (through their version, `fitMemoKey`,
    /// as `List`'s is through `widestRowMemoKey`); the table marks itself
    /// active or the entry dies at the end of the pass it was stored in; a
    /// value read from a per-frame source declines the store; and so does an
    /// environment carrying something that cannot be compared.
    ///
    /// Invalidation comes from the cache's own rules, which is why there is
    /// none here: a `@State` write clears the identity that owns it together
    /// with everything above and below it, so a write anywhere between the app
    /// root and a cell's closure takes this entry with it — including the
    /// `sortOrder` a click on a header writes, which changes the header text
    /// this measures.
    ///
    /// It inherits the row memo's captured-data hole too (see
    /// `foreach-memo-captured-data-hole`): a cell closure whose answer changes
    /// without the data changing and without any write the cache sees is not
    /// noticed. Unchanged data whose *rendering* silently changed is the same
    /// bargain a `ForEach` row already makes.
    ///
    /// Data that cannot be compared — a row type that is not `Equatable` — has
    /// no signature, so it scans every frame exactly as before.
    ///
    /// A miss here is not a walk of every row: it falls back to the column's
    /// record in `@State` (``keptFitWidth(of:cappedAt:signature:context:)``),
    /// which the writes that sweep this entry do not reach. Without it, the
    /// write that appends a row read every row again, and so did every switch
    /// to a tab whose table the hidden frames had pruned from the cache.
    private func fitWidth(
        of column: _TableColumnSpec<Value>, cappedAt cap: Int?, context: RenderContext
    ) -> Int {
        // The cap is in the key: a scan that stopped early answers for the
        // interior it stopped against, and a wider table wants the real width.
        // Uncapped — a table with a multi-line column — the scan lays each cell
        // out at the table's width (`scanForFitWidth`'s `probeWidth`), so that
        // width is the key's instead: filed under "uncapped" alone, a table
        // given more room was served the width its cells wrapped to in the old.
        // The height field carries the column's PLACE (hashed) rather than a
        // height — a fit width has no height to depend on, and one entry per
        // column has to be told from the next. Its place, not its index among
        // the columns built: a condition before it that drops a column moved
        // the next one onto the dropped one's width (``_TableColumnSpec/place``).
        // And with it the property and the format the column names, where it
        // names them: a column switched to another of the rows' properties by
        // a change no swept write announces was served the old one's width.
        let disclosesOutline = outline != nil && column.declarationIndex == allColumns.first?.declarationIndex
        var entry = Hasher()
        entry.combine(column.place)
        entry.combine(_TableFitSource(valueKeyPath: column.valueKeyPath, cellFormat: column.cellFormat))
        let key = RenderCache.SizeKey(
            identityHash: context.identity.structuralHash,
            proposalWidth: cap, proposalHeight: nil,
            availableWidth: cap ?? context.availableWidth, availableHeight: entry.finalize(),
            hasExplicitWidth: disclosesOutline, hasExplicitHeight: false,
            measureGeneration: context.measureGeneration)
        let memo: (cache: RenderCache, signature: AnyEquatableBox)? =
            // A live header's width moves with the clock, which the rows'
            // signature does not see, so its column keeps no fit width.
            if let cache = context.renderCache, column.liveTitle == nil, let signature = Self.rowsSignature(of: data) {
                (cache, signature)
            } else {
                nil
            }
        // Compared by the rows' version rather than the rows: see `fitMemoKey`.
        let memoKey = memo.map { fitMemoKey(rows: $0.signature, context: context) }
        if let memo, let memoKey {
            // The table is not a memoising view, so nothing else marks it.
            memo.cache.markActive(context.identity)
            if let cached = memo.cache.lookupSize(key: key, view: memoKey) {
                guard RenderCache.verifiesMeasureMemo else { return cached.width }
                // Scanned again, on the check's own tracker, and the fresh
                // width is the one laid out: the check the value memo's sizes
                // get, for the size this table keeps in the same store.
                return ValueMemo.verifyServedSize(
                    cached, label: "\(Self.self) column \(column.declarationIndex) fit width",
                    proposal: ProposedViewSize(width: cap, height: nil), context: context
                ) {
                    ViewSize.fixed(
                        scanForFitWidth(of: column, cappedAt: cap, context: $0), 0)
                }.width
            }
        }

        let existingTracker = context.environment.volatileReadTracker
        let tracker = existingTracker ?? VolatileReadTracker()
        let unsafeBefore = tracker.cacheUnsafeCount
        // What the scan observed lives as long as the width it found is kept
        // (see `ObservationLeases`). Cells are `String` closures, and one that
        // reads an `@Observable` is read here and nowhere a body is: observed
        // at the table, so a write drops the width it fitted.
        let leaseMark = context.renderCache?.leases.beginComputation()
        let signature = memo?.signature ?? (context.renderCache == nil ? nil : Self.rowsSignature(of: data))
        let fitted = RenderObservation.observingKeptResult(of: Self.self, kind: .keptMeasure, context: context) {
            keptFitWidth(of: column, cappedAt: cap, signature: signature, context: context)
        }
        let lease = context.renderCache?.leases.endComputation(leaseMark)

        if let memo, let memoKey, tracker.cacheUnsafeCount == unsafeBefore,
            !context.environment.hasUncomparableEnvironmentValue
        {
            memo.cache.storeSize(
                key: key, identity: context.identity, view: memoKey,
                size: ViewSize.fixed(fitted, 0), lease: lease)
        }
        return fitted
    }

    /// What ``fitWidth(of:cappedAt:context:)``'s render-cache entry is
    /// compared by: the version of `rows` the table's ``DataVersion`` hands
    /// out, rather than `rows` themselves, where the table has state to keep
    /// one in.
    ///
    /// Compared by the rows, every ask compared every row whenever the rows
    /// came in a new buffer — which they do every frame from a body that sorts
    /// or filters — and each `.fit` column is asked by the measure and again
    /// by the render: 7% of `Stress`'s 4,000-row `file-browser` frame. The
    /// version compares the rows once against the last ones seen, and any
    /// change to them is a new version, so a stale width still misses.
    private func fitMemoKey(rows: AnyEquatableBox, context: RenderContext) -> AnyEquatableBox {
        guard let storage = context.stateStorage else { return rows }
        let state = storage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.fitRecords),
            default: _TableFitRecords()
        ).value
        return AnyEquatableBox(state.rowsVersion.token(for: rows))
    }

    /// The widest of `column`'s header and cells, stopping at `cap`, walked
    /// from the first row — the scan ``fitWidth(of:at:cappedAt:context:)``
    /// keeps the answer of, and what its verifier checks a kept one against.
    private func scanForFitWidth(
        of column: _TableColumnSpec<Value>, cappedAt cap: Int?, context: RenderContext
    ) -> Int {
        let header = fitHeaderWidth(of: column, context: context)
        var walk = _TableFitWalk()
        walkFitCells(of: column, continuing: &walk, header: header, cappedAt: cap, context: context)
        return max(header, walk.widest)
    }

    /// The width of `column`'s header as it will be DRAWN, sort indicator and
    /// all: measuring the bare title instead fitted the column two cells short
    /// and truncated its own header ("Track…").
    func fitHeaderWidth(of column: _TableColumnSpec<Value>, context: RenderContext) -> Int {
        headerLines(context.environment) > 0 ? headerTitle(for: column).strippedLength : 0
    }

    /// Walks `column`'s cells on from where `walk` stopped, to the end or to
    /// the first row that brings the widest — with the header — to `cap`.
    func walkFitCells(
        of column: _TableColumnSpec<Value>, continuing walk: inout _TableFitWalk, header: Int,
        cappedAt cap: Int?, context: RenderContext
    ) {
        readFitCells(of: column, at: walk.walked..<data.count, cappedAt: cap, context: context) { ordinal, width in
            walk.walked = ordinal + 1
            walk.note(width, at: ordinal)
            return cap.map { max(header, walk.widest) < $0 } ?? true
        }
        walk.stopped = walk.walked < data.count
    }

    /// Reads `column`'s cells in the rows `ordinals`, in order, as the `.fit`
    /// walk reads them, handing each row's width to `take` for as long as it
    /// answers `true`. The context a cell is read under is made once, not per
    /// cell: a `RenderContext` copied per row of a string column, which reads
    /// none of it, cost a walk its retains.
    func readFitCells(
        of column: _TableColumnSpec<Value>, at ordinals: some Sequence<Int>, cappedAt cap: Int?,
        context: RenderContext, _ take: (_ ordinal: Int, _ width: Int) -> Bool
    ) {
        // A view cell is measured at the widest the column could be, under a
        // measuring context: the walk reads rows that are not drawn.
        let probe = column.laysOutItsOwnLines ? Self.probing(context) : context
        let width = cap ?? context.availableWidth
        // A one-line column's cell is one line however it arrived — a view
        // cell keeps its first — so only a taller one has lines to compare.
        let mayHaveLines = column.laysOutItsOwnLines && column.lineLimit > 1
        for ordinal in ordinals {
            let value = cellValue(column, for: data[ordinal], width: width, context: probe)
            guard take(ordinal, Self.widestLine(of: value, laidOut: mayHaveLines)) else { return }
        }
    }
}
