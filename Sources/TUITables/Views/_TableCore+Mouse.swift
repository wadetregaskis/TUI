//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+Mouse.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Mouse handler wiring

    /// Registers the table's container-wide mouse handler and
    /// emits its hit-test region. Same shape as _ListCore — scroll-
    /// wheel scrolls, click on a data row selects + focuses,
    /// click anywhere else focuses without changing selection.
    ///
    /// Buffer layout from the container wrap, bordered (`.inset` has no
    /// border lines, and everything below moves up one):
    /// ```
    ///   y=0           top border
    ///   y=1           column header line
    ///   y=2           top scroll indicator (only when hasContentAbove)
    ///   y=2 + offset  first data row (offset = 1 when scroll indicator present)
    ///   …             data rows, one per line
    ///   y=N           bottom scroll indicator / bottom border
    /// ```
    /// The scrollbar's own mouse handler, registered BEFORE the container's so
    /// the container's later `insert(at: 0)` pushes this one to a higher index —
    /// hit-tested ahead of the container (reverse iteration) for its single
    /// column, while the container still wins everywhere else. The bar is the
    /// rightmost interior column (availableWidth − 3: border + padding each
    /// side, minus the bar) over the content rows; it is row-exact (one cell per
    /// row) for the single-line path.
    func attachScrollbarMouseHandler(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        state: PopulatedRenderState,
        firstRowY: Int
    ) {
        guard state.hasScrollbar else { return }
        let barHeight = max(1, context.availableHeight - chromeLines(context.environment))
        // A bar drawn over the rows stands where they put it, past the border
        // and the padding before them; one beside them is the last interior column.
        let barX =
            (state.overlaidScrollbarColumn ?? state.besideScrollbarColumn)
            .map { borderWidth(context.environment) + Self.containerPadding.leading + $0 }
            ?? context.availableWidth - borderWidth(context.environment)
            - trailingPadding(context.environment, showsBar: true) - context.environment.scrollbarWidth
        ScrollbarRenderer.attach(
            ScrollbarPlacement(
                .vertical, x: max(0, barX), y: firstRowY, length: barHeight,
                thickness: context.environment.scrollbarWidth, hitOrder: .behind),
            to: &buffer, scrolling: state.handler, focusing: state.focusID,
            repeatToken: "table-scrollbar-repeat-\(context.identity.path)",
            reportingChangesTo: { [handler = state.handler] in handler.drawnPosition }, context: context)
    }

    /// Makes the header take the pointer: a click on a sortable column's title
    /// re-sorts; and on a table bound to a ``TableColumnCustomization``,
    /// dragging a title moves its column, and a secondary click opens the
    /// column menu. Returns the frame's header gesture — `nil` for a table
    /// with no header — which the table's own handler takes the gaps between
    /// the titles with (``headerGapEvent(_:gesture:handler:)``).
    ///
    /// One region per title rather than one for the whole header line: which
    /// column was pressed is the entire content of the gesture, and a single
    /// region would have to re-derive it from an x the dispatcher already
    /// knows how to route. A title that nothing can be done to registers
    /// nothing, so clicks there fall through to the table's own handler and
    /// simply focus it — a header that cannot sort or be customised stays as
    /// inert as it looks.
    ///
    /// The header line is `y = 1` under a bordered style — the container's top
    /// border is `y = 0` and the rows start below it (see the layout sketch
    /// above) — and `y = 0` under `.inset`, which has no border.
    @MainActor
    func attachHeaderHandlers(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        state: PopulatedRenderState,
        mouseDispatcher: MouseEventDispatcher,
        focusManager: FocusManager?
    ) -> _TableHeaderGesture? {
        let customizes = columnCustomization != nil
        // The column menu: a customization's, or the app's items and Copy alone.
        let hasMenu = customizes || addsMenuItems(context.environment)
        // Every table with a header: a column's edge resizes it whether or not
        // anything records the width (decisions B-D4T-7).
        guard headerLines(context.environment) > 0 else { return nil }
        let headerY = borderWidth(context.environment)
        guard !state.columnWidths.isEmpty else {
            attachEmptyHeaderMenu(to: &buffer, y: headerY, context: context, mouseDispatcher: mouseDispatcher)
            return nil
        }
        let originX = borderWidth(context.environment) + Self.containerPadding.leading
        let ranges = headerColumnRanges(
            columnWidths: state.columnWidths, originX: originX,
            gutter: selectionGutter(context.environment))
        // Where the columns are on THIS frame, for a header drag that started
        // on an earlier one: a live reorder moves them under the pointer.
        if !context.isMeasuring {
            if let horizontalWindow {
                publishHeaderColumns(
                    Self.placingEveryColumn(drawn: ranges, in: horizontalWindow, spacing: columnSpacing),
                    of: allColumns, to: state.handler)
            } else {
                publishHeaderColumns(ranges, of: columns, to: state.handler)
            }
            state.handler.headerColumnsWidest = max(1, state.rowContentWidth)
        }
        let gesture = _TableHeaderGesture(
            focusManager: focusManager, focusID: state.focusID, line: headerY,
            titlesX: originX + selectionGutter(context.environment), columnWidths: state.columnWidths,
            widest: max(1, state.rowContentWidth),
            openMenu: hasMenu ? columnMenuOpener(context: context, dispatcher: mouseDispatcher) : nil)
        fileGapPointerShapes(
            ranges, y: headerY, widest: max(1, state.rowContentWidth), into: &buffer, context: context,
            mouseDispatcher: mouseDispatcher)
        // A title takes the pointer only to sort or to open a menu, so a
        // table that does neither walks its titles not at all.
        guard sortModel != nil || hasMenu else { return gesture }
        for (index, xRange) in ranges where index < columns.count {
            let sortable = sortModel != nil && columns[index].sortComparator != nil
            guard sortable || hasMenu else { continue }
            let column = columns[index]
            let handlerID = mouseDispatcher.register(in: context) { event in
                headerTitleEvent(
                    event, column: column, at: xRange.lowerBound, y: headerY, sortable: sortable,
                    handler: state.handler, gesture: gesture)
            }
            buffer.hitTestRegions.insert(
                HitTestRegion(
                    offsetX: xRange.lowerBound, offsetY: headerY,
                    width: xRange.count, height: 1, handlerID: handlerID),
                at: 0
            )
        }
        return gesture
    }

    /// Whether the customization hides every column the table declares, so
    /// that it shows none, and has a column a person may show again.
    ///
    /// The column menu will not hide the last column shown, but the state is
    /// still reached: the app stops declaring the one that was left, or a
    /// later version of it drops a column a saved customization relied on.
    ///
    /// Asked only where it matters (a frame that drew no column, a column key
    /// that found none to pick, an open menu on no column), never on every
    /// frame of every table.
    var customizationHidesEveryColumn: Bool {
        columnCustomization.map { Self.hidesEveryColumn($0.wrappedValue, declared: declaredColumns) } ?? false
    }

    /// ``customizationHidesEveryColumn``, of `customization` as it stands
    /// when asked.
    static func hidesEveryColumn(
        _ customization: TableColumnCustomization<Value>, declared: [_TableColumnSpec<Value>]
    ) -> Bool {
        customization.shownColumns(declared).isEmpty
            && declared.contains { $0.customizationID != nil && $0.allows(.visibility) }
    }

    /// The header line of a table showing no column, which has no title to
    /// click: a secondary click anywhere on the line opens the column menu, on
    /// no column, where every column is listed to be shown again. (The
    /// keyboard's way there is the column key: `columnEditing(_:context:)`.)
    @MainActor
    private func attachEmptyHeaderMenu(
        to buffer: inout FrameBuffer, y: Int, context: RenderContext, mouseDispatcher: MouseEventDispatcher
    ) {
        let inset = borderWidth(context.environment)
        guard customizationHidesEveryColumn, y < buffer.height, buffer.width > 2 * inset,
            let openMenu = columnMenuOpener(context: context, dispatcher: mouseDispatcher)
        else { return }
        let handlerID = mouseDispatcher.register(in: context) { event in
            guard RowContextMenuHost.isSecondary(event) else { return false }
            // The rest of the gesture is the menu's, as on a title.
            if event.phase == .pressed { openMenu(nil, inset + event.x, y + 1) }
            return true
        }
        buffer.hitTestRegions.insert(
            HitTestRegion(offsetX: inset, offsetY: y, width: buffer.width - 2 * inset, height: 1, handlerID: handlerID),
            at: 0)
    }

    // am 14: a column's help (`TableColumnContent.help(_:)`).
    /// Each column title with help shows it as a tooltip under the pointer
    /// (`HelpRegion`, as `help(_:)` does for a view), and the column the
    /// keyboard has picked claims its help for the help key, as a focused
    /// control claims its own: a title takes no focus, so the table claims it
    /// for it. After the table has claimed the focus and its own help
    /// (`buildPopulatedContent`), so the picked column's wins; and for a
    /// disabled table too, whose titles still explain its columns, as a
    /// disabled control's help still shows.
    func attachColumnHelp(
        to buffer: inout FrameBuffer, state: PopulatedRenderState, context: RenderContext
    ) {
        let environment = context.environment
        guard !context.isMeasuring, columns.contains(where: { $0.help != nil }), !state.columnWidths.isEmpty,
            headerLines(environment) > 0
        else { return }
        let ranges = headerColumnRanges(
            columnWidths: state.columnWidths, originX: borderWidth(environment) + Self.containerPadding.leading,
            gutter: selectionGutter(environment))
        let y = borderWidth(environment)
        let picked = state.handler.columnFocus
        for (index, xRange) in ranges where index < columns.count {
            let column = columns[index]
            guard let help = column.help else { continue }
            let text = help.resolved(in: context)
            let owner = "\(context.identity.path)#column-\(column.columnKey)"
            if column.columnKey == picked {
                FocusRegistration.publishHelpText(text, owner: owner, context: context, focusID: state.focusID)
            }
            HelpRegion.attach(
                text, owner: owner, region: CellRect(x: xRange.lowerBound, y: y, width: xRange.count, height: 1),
                to: &buffer, context: context)
        }
    }

    /// Answers for the texts the table cuts to its columns, whose tooltips
    /// show the whole of them (`CutText.swift`): the cells of strings and
    /// `Text`s, and the titles of the columns with no help. A view cell's
    /// `Text`s answer for themselves.
    ///
    /// One region for the table, whose cut cells are found when a tooltip
    /// wants them, from the rows and columns this frame drew: a table can cut
    /// hundreds of cells a frame, and serves most of its rows as it drew them
    /// before.
    func fileCutTexts(in buffer: inout FrameBuffer, state: PopulatedRenderState, context: RenderContext) {
        guard !context.isMeasuring, !state.columnWidths.isEmpty,
            let dispatcher = context.environment.mouseEventDispatcher,
            let region = dispatcher.registerCutTexts(
                { cutTexts(touching: $0, state: state, context: context) },
                over: CellRect(x: 0, y: 0, width: buffer.width, height: buffer.height), in: context)
        else { return }
        buffer.hitTestRegions.insert(region, at: 0)
    }

    /// The titles and cells `state` drew cut that touch `part`, in the
    /// table's own cells, a line at a time.
    private func cutTexts(
        touching part: CellRect, state: PopulatedRenderState, context: RenderContext
    ) -> [(text: String, frame: CellRect)] {
        let environment = context.environment
        let titlesY = borderWidth(environment)
        let rowsY = titlesY + headerLines(environment)
        let lines = part.y..<(part.y + part.height)
        let touched = headerColumnRanges(
            columnWidths: state.columnWidths, originX: titlesY + Self.containerPadding.leading,
            gutter: selectionGutter(environment)
        ).filter { $0.0 < columns.count && $0.1.overlaps(part.x..<(part.x + part.width)) }
        var cuts: [(text: String, frame: CellRect)] = []
        if rowsY > titlesY, lines.contains(titlesY) {
            for (index, x) in touched where columns[index].help == nil {
                let title = columns[index].title
                // A table that sorts nothing leaves the cutting to the cell.
                let drawn = headerTitle(for: columns[index], fittingWidth: x.count)
                guard drawn.strippedLength > x.count || !drawn.hasPrefix(title) else { continue }
                cuts.append((title, CellRect(x: x.lowerBound, y: titlesY, width: x.count, height: 1)))
            }
        }
        let probe = Self.probing(context)
        for band in state.drawnBands {
            guard case .row(let row) = band.entry, data.indices.contains(row), band.height > 0,
                lines.overlaps((rowsY + band.yStart)..<(rowsY + band.yStart + band.height))
            else { continue }
            for (index, x) in touched {
                guard let whole = cutCell(row: row, column: index, width: x.count, probe: probe) else { continue }
                cuts.append(
                    (whole, CellRect(x: x.lowerBound, y: rowsY + band.yStart, width: x.count, height: band.height)))
            }
        }
        return cuts
    }

    /// The whole of a cell's text, as Copy reads it, where the column cuts
    /// it; `nil` where it is shown whole, and for a view cell.
    private func cutCell(row: Int, column index: Int, width: Int, probe: RenderContext) -> String? {
        let (column, item) = (columns[index], data[row])
        let text: Text
        switch column.cell {
        case .string(let extract): text = Text(verbatim: extract(item))
        case .text(let make): text = make(item, probe)
        case .view: return nil
        }
        var place: RenderContext?
        guard text.isCut(in: cellContext(column, for: item, width: width, context: probe, in: &place)) else { return nil }
        let first = (uncompactedColumns ?? allColumns).first?.declarationIndex
        return copiedCell(
            of: item, rowIndex: row, in: column, isOutlineColumn: column.declarationIndex == first, probe: probe,
            width: width)
    }

    // Decisions O12, B-O12-6 (controls set their own pointer shapes);
    // decisions LISTSPERF, B-LISTSPERF-1 (the table's handler takes the press).
    /// A column's resize arrow over the gap after it, where TUI's controls
    /// set their own shapes: the gaps a drag resizes — a gap there is, after
    /// a column that is not the last and may be resized. They take no events
    /// of their own (the table's handler takes a press on one), so each is a
    /// shape
    /// alone, filed as `.pointerStyle(_:)` files one; nothing at all where the
    /// host's own pointer is not trusted to come back.
    private func fileGapPointerShapes(
        _ ranges: [(Int, Range<Int>)], y: Int, widest: Int, into buffer: inout FrameBuffer, context: RenderContext,
        mouseDispatcher: MouseEventDispatcher
    ) {
        guard context.environment.terminalFeatures.controlPointerShapes, !context.isMeasuring, columnSpacing > 0
        else { return }
        // The arrow follows the pointer as it moves, which only motion
        // reporting tells (as `.pointerStyle(_:)` asks for it).
        mouseDispatcher.requestFeature(.motion, in: context)
        for (position, (index, xRange)) in ranges.enumerated()
        where index < columns.count && position < ranges.count - 1 && columns[index].resizeBounds(upTo: widest) != nil {
            let gap = context.withChildIdentity(erasedType: PointerShape.self, index: index)
            let styleID = mouseDispatcher.registerPointerStyle(.columnResize, over: [], in: gap)
            buffer.hitTestRegions.insert(
                HitTestRegion(offsetX: xRange.upperBound, offsetY: y, width: columnSpacing, height: 1, handlerID: styleID),
                at: 0)
        }
    }

    /// Hands `handler` where this frame's header put each column, out of
    /// `ranges`, which index into `columns` (``ItemListHandler/headerColumns``)
    /// — unless it holds that already, as it does on every frame the columns
    /// hold still: compared where it would have been built again, on every
    /// frame of every table with a header.
    private func publishHeaderColumns(
        _ ranges: [(Int, Range<Int>)], of columns: [_TableColumnSpec<Value>], to handler: ItemListHandler<Value.ID>
    ) {
        let drawn = handler.headerColumns
        var position = 0
        var unchanged = true
        for (index, x) in ranges where index < columns.count {
            guard position < drawn.count, drawn[position].x == x,
                drawn[position].declaration == columns[index].declarationIndex,
                drawn[position].id == columns[index].customizationID
            else {
                unchanged = false
                break
            }
            position += 1
        }
        guard !unchanged || position != drawn.count else { return }
        var placed: [(id: String?, declaration: Int, x: Range<Int>)] = []
        placed.reserveCapacity(ranges.count)
        for (index, x) in ranges where index < columns.count {
            placed.append((columns[index].customizationID, columns[index].declarationIndex, x))
        }
        handler.headerColumns = placed
    }

    /// Where a table that scrolls sideways puts every one of its columns, as
    /// `(index among them all, cells)`: the ones `drawn` (indexed among the
    /// window's) where they were drawn, and the ones off screen where they
    /// would be, at their widths in `window`, before and after — so a header
    /// drag lays every column out from where it is, as on a table whose
    /// columns fit (`liveHeaderColumns`), the window's first being no longer
    /// the first.
    private static func placingEveryColumn(
        drawn: [(Int, Range<Int>)], in window: TableHorizontalWindow, spacing: Int
    ) -> [(Int, Range<Int>)] {
        let count = window.minimums.count
        guard let firstDrawn = drawn.first?.1, let lastDrawn = drawn.last?.1, window.first < count else { return drawn }
        var placed: [(Int, Range<Int>)] = []
        placed.reserveCapacity(count)
        var start = firstDrawn.lowerBound
        for index in 0..<window.first { start -= window.minimums[index] + spacing }
        for index in 0..<window.first {
            placed.append((index, start..<(start + window.minimums[index])))
            start += window.minimums[index] + spacing
        }
        for (index, x) in drawn where window.first + index < count { placed.append((window.first + index, x)) }
        start = lastDrawn.upperBound + spacing
        for index in min(count, window.first + drawn.count)..<count {
            placed.append((index, start..<(start + window.minimums[index])))
            start += window.minimums[index] + spacing
        }
        return placed
    }

    /// A press on a column's title: a click sorts by it, a drag moves it, a
    /// secondary click opens the column menu on it. See
    /// ``attachHeaderHandlers(to:context:state:mouseDispatcher:focusManager:)``.
    @MainActor
    private func headerTitleEvent(
        _ event: MouseEvent, column: _TableColumnSpec<Value>, at originX: Int, y: Int, sortable: Bool,
        handler: ItemListHandler<Value.ID>, gesture: _TableHeaderGesture
    ) -> Bool {
        let x = originX + event.x
        // A secondary click is the column menu's — on a table that has one.
        // Without one, Ctrl-click is a click and sorts, as it did before
        // there was a menu; a right-click goes on to whatever is around.
        if RowContextMenuHost.isSecondary(event), let openMenu = gesture.openMenu {
            // The rest of the gesture is the menu's, as `.contextMenu`'s is.
            if event.phase == .pressed { openMenu(column.customizationID, x, y + 1) }
            return true
        }
        guard event.button == .left else { return false }
        switch event.phase {
        case .pressed:
            gesture.moved = false
            return true
        case .dragged:
            // Past the titles' ends, as at them: a column dragged off the
            // table's edge goes as far as that edge.
            let band = gesture.titlesBand(spacing: columnSpacing)
            let held = min(max(x, band.lowerBound), band.upperBound - 1)
            let target = reorderTarget(for: column, atX: held, handler: handler)
            if let target, let id = column.customizationID, let binding = columnCustomization {
                binding.wrappedValue.move(
                    id, toPlaceOf: target, declared: declaredColumns.compactMap(\.customizationID))
                gesture.moved = true
            } else if target == nil, columnCustomization != nil, column.allows(.reorder),
                let edge = held == band.upperBound - 1 ? 1 : held == band.lowerBound ? -1 : nil,
                handler.stepColumns(by: edge)
            {
                // At an edge of a table that scrolls sideways, with nothing
                // there to take the column's place: the next column that way
                // scrolls into sight, for the next report to move it past. A
                // column a report, not on a clock: what the drag already
                // hears, where a pointer held still hears nothing more.
                gesture.moved = true
            }
            return true
        case .released:
            // A press that moved a column was a drag, not a click: it sorts
            // nothing. Any other release sorts, wherever it lands — the press
            // captured the gesture, and like a `Button`'s, this click does not
            // cancel for sliding off before letting go.
            if !gesture.moved, sortable { toggleSort(column: column) }
            gesture.moved = false
            gesture.focus()
            return true
        default:
            return false
        }
    }

    // Owner ruling B-D4X-7-17 (2026-10-23): a cell's scope stays in its cell;
    // it had reached the whole row, so a click on another column's text
    // selected nothing. B-D4X-7: a scope around the table spans the row.
    /// Inside an enabled `textSelection(_:)`, a press on a row's text is the
    /// text's (`PressRole.rows`), as in `_ListCore`. Filed only where one is in
    /// force: around the table, or inside its cells — `Text(name).textSelection(.enabled)`
    /// in a column — which `scopesBefore`, the dispatcher's count of enabled
    /// scopes before the table drew them, tells. A table in an app with no
    /// enabled scope pays one read.
    ///
    /// A cell's scope makes that cell's text selectable, kept to the cell: a
    /// press on it is under the scope's own region (the table carries a view
    /// cell's regions up, ``_TableRowPayload``), and the selection keeps to
    /// that region. A press on the row's other text is under no scope, and is
    /// the row's click. An enabled scope around the table still makes the
    /// whole row's text selectable, kept to the row and crossing its columns.
    @MainActor
    func fileSelectableRows(
        for id: HitTestRegion.HandlerID, state: PopulatedRenderState, dispatcher: MouseEventDispatcher,
        interiorTopY: Int, contentColumns: Range<Int>, scopesBefore: Int, context: RenderContext
    ) {
        let cellsSelectText = dispatcher.enabledSelectionScopeCount > scopesBefore
        guard context.environment.textSelectionAllowed == true || cellsSelectText else { return }
        dispatcher.filePressRole(
            .rows(
                rowArea: { [handler = state.handler] localY in
                    handler.contentRowLines(atContentY: localY - interiorTopY).map {
                        (contentColumns, ($0.lowerBound + interiorTopY)..<($0.upperBound + interiorTopY))
                    }
                }),
            for: id, in: context)
    }

    /// The column a header dragged to `x` takes the place of, or `nil` while
    /// it stays where it is — over itself, over a column that may not move,
    /// or short of the point past which the swap would put the pointer back
    /// over the column it just passed, which would swap them back on the next
    /// report.
    private func reorderTarget(
        for column: _TableColumnSpec<Value>, atX x: Int, handler: ItemListHandler<Value.ID>
    ) -> String? {
        guard columnCustomization != nil, column.allows(.reorder), let id = column.customizationID
        else { return nil }
        let shown = liveHeaderColumns(handler)
        // A group's columns share an identifier and move as one, so each of the
        // two is as wide as all of its columns that stand together.
        func block(around index: Int) -> Range<Int> {
            func isOther(_ column: (id: String?, x: Range<Int>)) -> Bool { column.id != shown[index].id }
            let first = shown[..<index].lastIndex(where: isOther).map { $0 + 1 } ?? 0
            let end = shown[index...].firstIndex(where: isOther) ?? shown.count
            return shown[first].x.lowerBound..<shown[end - 1].x.upperBound
        }
        guard let own = shown.firstIndex(where: { $0.id == id }).map(block(around:)),
            !own.contains(x),
            let overIndex = shown.firstIndex(where: { $0.x.contains(x) }),
            let target = shown[overIndex].id, target != id,
            declaredColumns.first(where: { $0.customizationID == target })?.allows(.reorder) == true
        else { return nil }
        let over = block(around: overIndex)
        // After the swap the dragged column starts where the target started
        // (moving left) or ends where it ended (moving right).
        let movingRight = over.lowerBound > own.lowerBound
        let swapped = movingRight ? (over.upperBound - own.count)..<over.upperBound : over.lowerBound..<(over.lowerBound + own.count)
        return swapped.contains(x) ? target : nil
    }

    /// Where the shown columns' titles are now: laid out from where the last
    /// frame drew the first, in the order and at the widths the customisation
    /// holds at this moment.
    ///
    /// Input is read between frames, a batch at a time (`App` drains up to 128
    /// events a frame), so a move or a resize earlier in the batch has changed
    /// the customisation and not the frame's geometry
    /// (``ItemListHandler/headerColumns``). Read from the frame, a second drag
    /// report in the batch found the dragged column back where it started and
    /// swapped it back — whether a move survived came down to how many reports
    /// a frame happened to carry.
    ///
    /// A width the user set is the width drawn — a resized column is laid out
    /// at it, fixed — and any other is the last frame's. A column shown since
    /// that frame has no width to go by and takes one cell until the next.
    ///
    /// Shifted by however far the window has scrolled sideways since that
    /// frame (``TableHorizontalScroll/framedStart``), in a table that does.
    private func liveHeaderColumns(_ handler: ItemListHandler<Value.ID>) -> [(id: String?, x: Range<Int>)] {
        let drawn = handler.headerColumns
        let shift = handler.horizontalScroll.map { $0.framedStart - $0.drawnStart } ?? 0
        guard let binding = columnCustomization, let first = drawn.first else {
            return drawn.map { ($0.id, ($0.x.lowerBound + shift)..<($0.x.upperBound + shift)) }
        }
        let widths = Dictionary(drawn.map { ($0.declaration, $0.x.count) }, uniquingKeysWith: { first, _ in first })
        var laidOut: [(id: String?, x: Range<Int>)] = []
        var x = first.x.lowerBound + shift
        // Less the columns a compact table dropped, which the customization
        // still shows: laid out here at a cell each, one stood between two
        // drawn titles and moved every title after it, so a press that slipped
        // a cell changed places with a column no one could see.
        let shown = Self.shownColumns(of: binding.wrappedValue, declared: declaredColumns, kept: compactlyKeptColumnKeys)
        for column in shown {
            let width = column.resizedWidth ?? widths[column.declarationIndex] ?? 1
            laidOut.append((column.customizationID, x..<(x + width)))
            x += width + columnSpacing
        }
        return laidOut
    }

    /// The keys of the columns a compact table kept (``compactlyFitted(_:)``),
    /// or `nil` for a table that is not compact, which draws every column its
    /// customisation shows.
    var compactlyKeptColumnKeys: Set<String>? {
        fitsCompactly ? Set(allColumns.map(\.columnKey)) : nil
    }

    /// The columns `customization` shows now, in its order, less those a
    /// compact table dropped (`kept`, ``compactlyKeptColumnKeys``): what the
    /// column keys pick among and what a header drag is measured against.
    ///
    /// Asked of the customisation as it stands at the event, not of the
    /// frame's columns, so that a second key or drag report in one batch
    /// sees what the first did.
    static func shownColumns(
        of customization: TableColumnCustomization<Value>, declared: [_TableColumnSpec<Value>], kept: Set<String>?
    ) -> [_TableColumnSpec<Value>] {
        let shown = customization.shownColumns(declared)
        guard let kept else { return shown }
        return shown.filter { kept.contains($0.columnKey) }
    }

    // Decisions B-D4T-7.
    /// Where `column`'s width goes when a user resizes it within `bounds`: the
    /// customisation, for a column with an identifier in a table bound to
    /// one; the table's own state otherwise
    /// (``ItemListHandler/transientColumnWidths``).
    private static func columnResizer(
        for column: _TableColumnSpec<Value>, bounds: ClosedRange<Int>,
        customization: Binding<TableColumnCustomization<Value>>?, handler: ItemListHandler<Value.ID>
    ) -> _TableColumnResizer {
        if let customization, let id = column.customizationID {
            return _TableColumnResizer(
                bounds: bounds, width: { customization.wrappedValue[width: id] },
                set: { customization.wrappedValue[width: id] = $0 })
        }
        let key = column.columnKey
        return _TableColumnResizer(
            bounds: bounds, width: { [weak handler] in handler?.transientColumnWidths[key] },
            set: { [weak handler] in handler?.transientColumnWidths[key] = $0 })
    }

    // Decisions B-D4T-7: every table with a header resizes its columns. Per-gap
    // regions replayed every frame: lane LISTSPERF.
    /// A press on the gap after a column's title — its right edge — and the
    /// drag it starts, which resizes the column, within its bounds, the width
    /// going where ``columnResizer(for:bounds:customization:handler:)`` says:
    /// on every table with a header, where there is a gap, and the column may
    /// be resized. `true` for an event of that gesture;
    /// `nil` for any other, which goes on to the rest of the table's handler.
    ///
    /// Run by the table's own handler (``containerMouseHandler(state:context:focusManager:dispatcher:contentColumns:contentLines:rowContentLeft:previewLine:)``),
    /// whose region covers the header line and hears `event` in the table's
    /// own cells — nothing is between it and a gap — with the header as the
    /// frame drew it (`gesture`). A region and a handler of each gap's own,
    /// as there were, were a registration and a region per column of every
    /// table with a header on every frame, which on a table a memo serves
    /// were replayed and moved on every frame too. The gaps
    /// are found at the press instead.
    @MainActor
    func headerGapEvent(
        _ event: MouseEvent, gesture: _TableHeaderGesture, handler: ItemListHandler<Value.ID>
    ) -> Bool? {
        guard event.button == .left, !event.ctrl else { return nil }
        let x = event.x
        switch event.phase {
        case .pressed:
            gesture.resizing = nil
            guard event.y == gesture.line, columnSpacing > 0 else { return nil }
            let ranges = headerColumnRanges(columnWidths: gesture.columnWidths, originX: gesture.titlesX, gutter: 0)
            guard
                let (index, title) = ranges.dropLast().first(where: { _, title in
                    (title.upperBound..<(title.upperBound + columnSpacing)).contains(x)
                }),
                index < columns.count, let bounds = columns[index].resizeBounds(upTo: gesture.widest)
            else { return nil }
            gesture.pressX = x
            gesture.startWidth = title.count
            gesture.resizing = Self.columnResizer(
                for: columns[index], bounds: bounds, customization: columnCustomization, handler: handler)
            return true
        case .dragged:
            guard let resize = gesture.resizing else { return nil }
            let wanted = min(
                resize.bounds.upperBound, max(resize.bounds.lowerBound, gesture.startWidth + x - gesture.pressX))
            if wanted != gesture.startWidth || resize.width() != nil, resize.width() != wanted {
                resize.set(wanted)
            }
            return true
        case .released:
            guard gesture.resizing != nil else { return nil }
            gesture.resizing = nil
            gesture.focus()
            return true
        default:
            return nil
        }
    }
}
