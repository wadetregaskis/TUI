//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+Cells.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    /// One column's value for one row, counted.
    ///
    /// Every `column.value(for:)` in this file goes through here so that the
    /// number of times a `Table` calls into an APP's own closures is reportable
    /// — it is the app's code, not the framework's, and it is what a per-row
    /// memo would exist to stop repeating. `RenderCache.rowWork` is where it
    /// lands, beside the cache statistics a harness already reads.
    ///
    /// A view cell is rendered here, at `width` and the column's line limit,
    /// and its lines come back joined by newlines: the rest of the table reads
    /// every cell as a string, and a column that ``_TableColumnSpec/laysOutItsOwnLines``
    /// is split on those newlines instead of being wrapped. Only a cell that
    /// is DRAWN may be rendered under the caller's own context — a measure, a
    /// fit scan or an off-screen row's height must pass a measuring one, or a
    /// control in the cell would register for focus from a row nobody sees.
    func cellValue(
        _ column: _TableColumnSpec<Value>, for item: Value, width: Int, context: RenderContext
    ) -> String {
        var row: RenderContext?
        return cellValue(column, for: item, width: width, context: context, in: &row)
    }

    /// ``cellValue(_:for:width:context:)`` for one cell of several of a row, which
    /// share `row` (``cellContext(_:for:width:context:in:report:)``).
    func cellValue(
        _ column: _TableColumnSpec<Value>, for item: Value, width: Int, context: RenderContext,
        in row: inout RenderContext?
    ) -> String {
        context.renderCache?.rowWork.cellValues &+= 1
        if let text = cascadedTextCell(column, for: item, context: context) {
            return renderedCell(text, column, for: item, width: width, context: context, in: &row)
        }
        switch column.cell {
        // A plain string is spelled in ASCII here where the context says so
        // (`TUI_PLAIN_TEXT=transliterate`), as a `Text` cell spells itself.
        case .string(let extract):
            return context.spelled(extract(item))
        case .text(let make):
            return textCell(make(item, context), column, for: item, width: width, context: context, in: &row)
        case .view(let render):
            return Self.cellLines(
                render(
                    item,
                    cellContext(column, for: item, width: width, context: context, in: &row)),
                limit: column.lineLimit)
        }
    }

    /// A `Text` cell's value where the cascade is silent: its string spelled
    /// as a `Text` spells it where it is plain, and else the `Text` rendered.
    /// Shared by ``cellValue(_:for:width:context:in:)`` and the tree's first
    /// column (`outlineFirstCell`),
    /// so both sanitise, transliterate and wrap alike.
    private func textCell(
        _ text: Text, _ column: _TableColumnSpec<Value>, for item: Value, width: Int,
        context: RenderContext, in row: inout RenderContext?
    ) -> String {
        let spelling = context.textSpelling
        // The one-line case without the array: this is the single-line
        // table's every cell.
        if column.lineLimit == 1, text.drawsAsPlainString {
            return TextTransliteration.spelled(
                text.content, as: spelling, keepingEscapes: context.environment.textKeepsEscapeSequences)
        }
        if let lines = Self.plainLines(
            of: text, in: column, width: width, spelling: spelling,
            keepingEscapes: context.environment.textKeepsEscapeSequences)
        {
            return lines.joined(separator: "\n")
        }
        return renderedCell(text, column, for: item, width: width, context: context, in: &row)
    }

    /// A tree's first cell built from the column as it was declared and the
    /// row's prefix by its place (``_TableOutline/prefix(atRow:)``), which
    /// saves the disclosing column's lookup of the row by its id. `nil` where
    /// the disclosing column must draw it: a view cell, and any cell the
    /// style cascade speaks to (``cascadedTextCell(_:for:context:)``).
    ///
    /// The prefix joins the words before they are spelled, and the result goes
    /// through the same steps ``cellValue(_:for:width:context:in:)`` takes, so
    /// this gives exactly what the disclosing column gives: text from data is
    /// sanitised and transliterated, and a plain `Text` wraps at the column's
    /// line limit.
    func outlineFirstCell(
        _ raw: _TableColumnSpec<Value>, of outline: _TableOutline<Value>, for item: Value, rowIndex: Int,
        as column: _TableColumnSpec<Value>, width: Int, context: RenderContext, in row: inout RenderContext?
    ) -> String? {
        guard !(cascadesCellText ?? (Self.cellTextAttributes(context.environment) != StyleAttributes())) else {
            return nil
        }
        let prefix = outline.prefix(atRow: rowIndex)
        switch raw.cell {
        case .string(let extract):
            context.renderCache?.rowWork.cellValues &+= 1
            return context.spelled(prefix + extract(item))
        case .text(let make):
            context.renderCache?.rowWork.cellValues &+= 1
            let text = make(item, context)
            // A plain text stays plain, as the disclosing column keeps it.
            let prefixed =
                text.drawsAsPlainString ? Text(verbatim: prefix + text.content) : text.prefixed(with: prefix)
            return textCell(prefixed, column, for: item, width: width, context: context, in: &row)
        case .view:
            return nil
        }
    }

    /// One drawn row's single-line composition, and what its cells' controls
    /// registered (``_TableRowPayload``).
    typealias DrawnSingleLineRow = (
        line: String, visibleWidth: Int, pulseFrames: [String]?, pulseTiming: IndicatorCycleTiming?,
        claims: [OpacityRegion], payload: _TableRowPayload
    )

    /// A plain `Text` cell's lines, or `nil` for a text that must be rendered.
    ///
    /// A plain `Text` says exactly what a `String` key path's value says, and
    /// is drawn the same way — which keeps the commonest content closure on
    /// the string path, and keeps its bytes identical to the key-path column it
    /// most often replaces. On one line that is its string (a line break makes
    /// it two, so it is rendered); on several, its string laid out as `Text`
    /// lays itself out — `TextWrapping.fit` at the cell's width and the
    /// column's limit and truncation. Rendering it as a view instead drew the
    /// same lines at about a third of the frame (table-multiline,
    /// table-churn-wrapped: −29% and −31% without it).
    ///
    /// Its string spelled as `spelling` says first, as the `Text` would spell
    /// it (``RenderContext/textSpelling``).
    static func plainLines(
        of text: Text, in column: _TableColumnSpec<Value>, width: Int, spelling: TextSpelling,
        keepingEscapes: @autoclosure () -> Bool
    ) -> [String]? {
        let content = TextTransliteration.spelled(text.content, as: spelling, keepingEscapes: keepingEscapes())
        if column.lineLimit == 1 {
            return text.drawsAsPlainString ? [content] : nil
        }
        guard text.isUnstyled else { return nil }
        return TextWrapping.fit(
            content, width: max(1, width), maxLines: column.lineLimit, mode: column.truncationMode)
    }

    // The 0.2% measured in lane LISTSPERF.
    /// A `String` or plain `Text` cell as the `Text` it would be, when the
    /// style cascade has something to say to a cell's text — `.bold()` or
    /// `.textCase(_:)` on the table, `.style(.control(.table))`: drawn as that
    /// `Text` it takes the cascade as any `Text` does, where the string path,
    /// which draws the characters in the table's own ink, took none of it.
    /// `nil` for a view cell, which renders its own `Text`s, and wherever the
    /// cascade is silent to a cell's text — every table without such a
    /// modifier above it, and every one whose cascade speaks only to other
    /// scopes (a theme's `.control(.button)` styles), which pays a stored
    /// flag's read per cell for the question, ahead of anything else: the
    /// pass answers it once (``cascadesCellText``). The cell's kind is asked
    /// after it, as it is a generic enum's case, which this unspecialised
    /// type asks of the runtime. A copy of the table no pass prepared asks
    /// the cascade itself.
    ///
    /// Every reader of a cell's characters asks this — the fit scan, a row's
    /// height and its drawing alike — so a cascaded `textCase` that turns "ß"
    /// into "SS" is measured as it is drawn.
    ///
    /// `@inline(__always)`: asked of every cell, and on almost every table
    /// answered by the flag alone, which was cheaper than the call made to
    /// read it (0.2% of a frame of the `table` scenario).
    @inline(__always)
    func cascadedTextCell(
        _ column: _TableColumnSpec<Value>, for item: Value, context: RenderContext
    ) -> Text? {
        guard cascadesCellText ?? (Self.cellTextAttributes(context.environment) != StyleAttributes()) else {
            return nil
        }
        switch column.cell {
        case .string(let extract): return Text(verbatim: extract(item))
        case .text(let make): return make(item, context)
        case .view: return nil
        }
    }

    /// Claims the table's text in `context` for `.control(.table)`: a
    /// `.style(.control(.table)) { … }` entry names the text of the table's
    /// cells, as `.control(.toggle)` names a toggle's label — unless the table
    /// sits inside a control that has claimed its text already (a `Picker`),
    /// whose kind it keeps. One environment write per table per pass, made
    /// in place: the entry points' context usually holds its environment
    /// alone, ``RowSelectionIndicator/resolvingForTable(_:)`` having just
    /// written to it, where a copy of the context to write to copied the
    /// environment's storage every time.
    static func claimCellText(in context: inout RenderContext) {
        guard context.environment.controlKind == nil else { return }
        context.environment.controlKind = .table
    }

    /// What the style cascade gives a string cell's text: what a `Text` in the
    /// cell resolves, but for the scopes a string has no part in — a font, a
    /// semantic colour, a chrome role. Empty, without resolving anything,
    /// where the cascade is empty.
    static func cellTextAttributes(_ environment: EnvironmentValues) -> StyleAttributes {
        let cascade = environment.styleCascade
        guard !cascade.isEmpty else { return StyleAttributes() }
        var scopes: Set<StyleScope> = [.all, .text]
        if let kind = environment.controlKind { scopes.insert(.control(kind)) }
        return cascade.resolve(for: scopes)
    }

    /// A `Text` cell rendered as the view it is, its lines joined by newlines.
    func renderedCell(
        _ text: Text, _ column: _TableColumnSpec<Value>, for item: Value, width: Int,
        context: RenderContext, in row: inout RenderContext?
    ) -> String {
        Self.cellLines(
            TUIView.renderToBuffer(
                text, context: cellContext(column, for: item, width: width, context: context, in: &row)),
            limit: column.lineLimit)
    }

    /// Notes which rows this walk drew (`drawn`), for a live sheet docked
    /// over the page to ask whether its presenter was left out
    /// (`StateStorage.noteWindowedRows`) — its row found among the rows'
    /// identities (``rowIdentity(of:context:)``).
    /// And for the `.fit` records' challenge, which reads them again
    /// (``_TableFitRecords/drawn``).
    func noteDrawnRows(_ drawn: Range<Int>, stateStorage: StateStorage, context: RenderContext) {
        guard !context.isMeasuring else { return }
        let fitKey = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.fitRecords)
        (stateStorage.existingStorage(for: fitKey) as StateBox<_TableFitRecords>?)?.value.drawn = drawn
        guard stateStorage.notesWindowedRows else { return }
        let data = data
        stateStorage.noteWindowedRows(
            WindowedRows(
                root: context.identity, count: data.count,
                identity: { rowIdentity(of: data[$0], context: context) },
                isDrawn: { drawn.contains($0) }))
    }

    // Owner ruling WINDOWED-GLIDE b, 2026-12-06.
    /// Fades in the rows of `state` an animated change put in, over `widths.row`
    /// cells of their lines (``arrivingAndGlidingRows(_:width:room:context:)``),
    /// and moves the rows it moved among the others where their glides have
    /// got to: each drawn off its
    /// band, over the rows there, its own lines `widths.content` cells of
    /// blank, and its runs, claims, cells' regions and band moved with it — so
    /// a click lands on the row under the pointer. Only a line's content cells
    /// move: a bar `besideBar` the rows stays. Below the last row a row may
    /// glide in from as far as the lines a table given its height has for
    /// its rows.
    func fadeAndGlideRows(
        _ state: inout PopulatedRenderState?, lines: inout [String], runs: inout [AnimatedCellRun],
        claims: inout [OpacityRegion], payload: inout _TableRowPayload,
        widths: (row: Int, content: Int, besideBar: Bool), context: RenderContext
    ) {
        guard let drawn = state else { return }
        // The lines a table given its height has for its rows, as `drawn(context:)` deals them.
        let room = context.hasExplicitHeight ? max(1, context.availableHeight - chromeLines(context.environment)) : 0
        let rows = arrivingAndGlidingRows(drawn, width: widths.row, room: room, context: context)
        claims += rows.claims
        guard let glides = rows.glides else { return }
        lines = glides.moving(lines, blank: .spaces(widths.content), columns: widths.besideBar ? widths.content : nil)
        runs = glides.moving(runs)
        claims = glides.moving(claims)
        payload = payload.moving(by: glides)
        state?.drawnBands = drawn.drawnBands.compactMap { band in
            guard case .row = band.entry else { return band }
            // A row its glide has carried off the rows' lines takes no clicks.
            guard let moved = glides.lines(of: band.yStart..<(band.yStart + band.height)) else { return nil }
            var placed = band
            placed.yStart = moved.lines.lowerBound
            placed.height = moved.lines.count
            return placed
        }
    }

    /// The claims that fade in the rows of `state`'s bands an animated change
    /// put in, over `width` cells of their lines, as an eager stack fades its
    /// children in (`WindowedRowFade`): a row the window reaches by
    /// scrolling, or because rows above it went, was a row already and is
    /// drawn as it is. A row is found among the data by its key, asked only of
    /// one an animated change may have put in. A removal is not played here:
    /// the rows are composed as lines, past where a picture could be drawn
    /// over them.
    ///
    /// And the rows the change moved among the others, which glide there
    /// (``WindowedRowFade/lineGlides(of:)``): `nil` where none does. Each row
    /// is placed by its first line among the rows' lines, the lines scrolled
    /// off above the first counted, which a scroll moves for every row alike.
    private func arrivingAndGlidingRows(
        _ state: PopulatedRenderState, width: Int, room: Int, context: RenderContext
    ) -> (claims: [OpacityRegion], glides: RowLineGlides?) {
        guard var fade = WindowedRowFade(context: context) else { return ([], nil) }
        let data = data
        let rowsTop = state.scrollOffsetAbove
        var claims: [OpacityRegion] = []
        var rows: [(identity: ViewIdentity, top: Int)] = []
        var rowsEnd = rowsTop
        for band in state.drawnBands {
            rowsEnd = max(rowsEnd, band.yStart + band.height)
            guard case .row(let index) = band.entry, index >= 0, index < data.count else { continue }
            let item = data[index]
            let row = WindowedRow(
                identity: rowIdentity(of: item, context: context), key: nil, type: nil, ordinal: index)
            let cut = index == state.visibleRange.lowerBound ? state.handler.scrollTopClipLines : 0
            rows.append((row.identity, band.yStart - rowsTop - cut))
            guard
                let presence = fade.presence(
                    of: row, x: 0, y: band.yStart, drawsSomething: band.height > 0, key: identityKey(item.id))
            else { continue }
            claims.append(
                OpacityRegion(offsetX: 0, offsetY: band.yStart, width: width, height: band.height, opacity: presence))
        }
        let offsets = fade.lineGlides(of: rows)
        _ = fade.finish { row in row.isKeyed(amongCount: data.count) { identityKey(data[$0].id) } }
        guard let offsets else { return (claims, nil) }
        // Past the last row only where nothing is drawn below it: no "N more"
        // line, no row beyond the window.
        if state.visibleRange.upperBound >= data.count { rowsEnd = max(rowsEnd, room) }
        var glides = RowLineGlides(area: rowsTop..<rowsEnd)
        var next = 0
        for band in state.drawnBands {
            guard case .row(let index) = band.entry, index >= 0, index < data.count else { continue }
            glides.add(band.yStart..<(band.yStart + band.height), by: offsets[next])
            next += 1
        }
        return (claims, glides.isEmpty ? nil : glides)
    }

    /// The identity `item`'s row renders at, below this table's (`context`'s):
    /// every view cell of the row renders below it (``cellContext(_:for:width:context:in:report:)``).
    private func rowIdentity(of item: Value, context: RenderContext) -> ViewIdentity {
        rowContext(of: item, context: context).identity
    }

    /// `context` one identity step in, at `item`'s row.
    private func rowContext(of item: Value, context: RenderContext) -> RenderContext {
        context.withChildIdentity(erasedType: _TableColumnSpec<Value>.self, key: identityKey(item.id))
    }

    // Decisions D5G, B-D5G-2: a cell's markers come up with its regions.
    /// The context a view cell renders under: its own identity — the row's,
    /// then the column's — so a view with `@State` in a cell keeps it per row
    /// and per column; the cell's rectangle as the space on offer; and the
    /// column's line limit and truncation as the environment's, so a `Text`
    /// cell clips and wraps as the column says.
    ///
    /// And no carried geometry origin. The cell is composed as text, and the
    /// markers it drew come up with its regions (``_TableRowPayload``), so the
    /// frame's owners find a view in it where the row draws it: a reader
    /// there predicts the origin and is corrected on its
    /// first frame, then reads what was found. Carried, the table's own
    /// origin reached every cell — no row or column placed — and every
    /// container in a cell worked out placements no better than the origin.
    /// A space declared inside the cell starts an origin of its own, and is
    /// answered exactly.
    ///
    /// And a shadowed foreground style without its shadows: the rows cast them
    /// from their glyphs, a view cell's among them, all at once
    /// (`_TableContentView`), so a cell's views cast none of their own — one
    /// shadow a glyph, as a text column's has.
    ///
    /// And `.listRowBackground(_:)` taken from the cell to the row
    /// (``ListRowBackgroundReceiver``): into `report` for a cell of a row
    /// being drawn, and nowhere for one measured, but never drawn in the cell.
    ///
    /// `row` is the row's own context, made by its first cell that needs it and
    /// used by the rest: spelling the row's id for its identity is the dearest part of
    /// this. Pass `nil` for a new row, or for another `context`.
    func cellContext(
        _ column: _TableColumnSpec<Value>, for item: Value, width: Int, context: RenderContext,
        in row: inout RenderContext?, report: ListRowBackgroundReport? = nil
    ) -> RenderContext {
        let place = row ?? rowContext(of: item, context: context)
        row = place
        var cellContext =
            place
            .withChildIdentity(erasedType: _TableColumnSpec<Value>.self, key: column.place)
            .withAvailableSize(width: max(1, width), height: column.lineLimit)
        cellContext.environment = cellEnvironment(of: column, context: context)
        if let report { cellContext.environment.listRowBackgroundReceiver = .collecting(report) }
        if cellContext.carriesGeometryOrigin { cellContext.geometryOrigin = nil }
        Self.castingNoShadows(&cellContext)
        return cellContext
    }

    // Profiled (Stress session/case:styled-table, release): a cell's context was 33% of a frame, 28% of it
    // spelling the row's id again (now once a row) and 4% the rest, these writes among it.
    /// The environment of `column`'s cells, but for a view cell's report and the
    /// shadows taken off: one for the cells of a pass whose columns limit their
    /// lines alike, where each cell's writes copied the table's whole environment.
    private func cellEnvironment(of column: _TableColumnSpec<Value>, context: RenderContext) -> EnvironmentValues {
        func write(_ environment: inout EnvironmentValues) {
            environment.lineLimitPolicy = .lines(column.lineLimit)
            environment.truncationMode = column.truncationMode
            environment.listRowBackgroundReceiver = .ignoring
            RowContextMenuHost.yieldSecondaryClicks(in: &environment, rowsIdentifiedBy: Value.ID.self)
            if environment.tableColumnMenu != nil { environment.tableColumnMenu = nil }
            // The table's focus placed its own indicators (`placingScrollIndicators`),
            // not a scroll view's in a cell.
            environment.restoreStatedScrollIndicatorPlacement()
        }
        guard let derivations = context.renderCache?.revalidation.derivedEnvironments else {
            var environment = context.environment
            write(&environment)
            return environment
        }
        // What the writes say, spelled whole: they read nothing else but the environment and
        // the table's type, which is the key.
        let mode: UInt64 =
            switch column.truncationMode {
            case .tail: 0
            case .head: 1
            case .middle: 2
            }
        return derivations.deriving(
            from: context.environment, key: ObjectIdentifier(Self.self),
            tag: UInt64(column.lineLimit) << 2 | mode, write: write)
    }

    /// `context` as the table reads it for its indicators: under
    /// `.scrollIndicatorPlacement(.overContent)`, beside the rows while the
    /// table holds the focus (`RenderContext.placingScrollIndicators`). Asked
    /// at the top of the measure and the render, before the bar is decided,
    /// and given back to the cells (``cellContext(_:for:width:context:in:report:)``).
    static func placingScrollIndicators(_ context: RenderContext, focusID: String?) -> RenderContext {
        context.placingScrollIndicators(explicitFocusID: focusID, focusIDIndex: StateIndex.focusID)
    }

    /// `context` with a shadowed foreground style's shadows taken off: what a
    /// view drawn among the rows renders under, the rows casting the shadows
    /// from every glyph they hold at once (`_TableContentView`).
    static func castingNoShadows(_ context: inout RenderContext) {
        if let paint = context.environment.foregroundStyle, paint.castsAnything {
            context = context.settingNotedEnvironment(\.foregroundStyle, to: paint.unshadowed, paint: true)
        }
    }

    /// Raises the background prominence of the focused, selected row — the row
    /// under the cursor while the table has the focus, when it is selected — and
    /// returns its index, or `nil` when no row is raised.
    ///
    /// The same rule as `_ListCore.raiseBackgroundProminence`, for the same
    /// reason: the raise reaches the row's view cells through their
    /// environment, which no memo below the row compares, so the frame the
    /// raised row changes clears both rows' cached renders — the row's
    /// identity, which every cell of it renders below (``cellContext(_:for:width:context:in:report:)``).
    @discardableResult
    func raiseBackgroundProminence(
        handler: ItemListHandler<Value.ID>, tableHasFocus: Bool, context: RenderContext
    ) -> Int? {
        let index = handler.focusedIndex
        let raised =
            tableHasFocus && index < data.count && handler.isCursorRow(index)
                && handler.isSelected(at: index)
            ? index : nil
        let identity = raised.map { rowIdentity(of: data[$0], context: context) }
        guard !context.isMeasuring, identity != handler.raisedProminenceRow else { return raised }
        if let cache = context.renderCache {
            for row in [handler.raisedProminenceRow, identity].compactMap(\.self) {
                cache.clearAffected(by: row)
            }
        }
        handler.raisedProminenceRow = identity
        return raised
    }

    /// What both handler resolutions do first each frame: the row count, the
    /// drawing inputs, and — before anything is drawn from the cursor — the
    /// row a prefix typed since the last frame names.
    func refresh(_ handler: ItemListHandler<Value.ID>, context: RenderContext) {
        handler.itemCount = data.count
        handler.drawing = HandlerDrawing(context)
        // The probing context is made once for the scan, when a prefix is
        // waiting, rather than once per row it scans: a copy of the context
        // with an environment write, which was about a third of a key-path
        // table's scan (``typeSelectText(of:probe:width:)``).
        var probe: RenderContext?
        let width = max(1, context.availableWidth)
        // Every column the table shows, in its order, whichever are on screen:
        // a row answers to any of its cells (owner ruling TABLE-ANYCOL (b),
        // 2026-12-01).
        let columns = allColumns
        func text(_ index: Int, _ column: Int) -> String? {
            guard columns[column].answersTypeSelect else { return nil }
            if probe == nil {
                var made = Self.probing(context)
                made.environment.isTypeSelectProbe = true
                probe = made
            }
            return probe.flatMap {
                typeSelectText(
                    of: data[index], rowIndex: index, in: columns[column], isOutlineColumn: column == 0, probe: $0,
                    width: width)
            }
        }
        // A cell's text is its whole text (`TypeSelectReading.whole`), kept
        // for the burst's next key while the rows and columns are the same
        // (`TypeSelectMemo`).
        handler.resolvePendingTypeSelect(
            measuring: context.isMeasuring, columns: columns.map(\.place),
            rows: Self.rowsSignature(of: data), context: context,
            reading: { .whole(text($0, $1)) }, whole: text)
    }

    // Owner ruling TABLE-ANYCOL (b), 2026-12-01; measured with
    // `Tools/SwiftUIProbes/Type select by a row's text (HUNT-TYPESELECT)/typeselect.swift`.
    // Until then only the first column's cell was read.
    /// The text a typed prefix matches a row's cell in `column` by: the value
    /// of a key-path column, the text a view cell states with
    /// `typeSelectEquivalent(_:)` (an empty one takes that cell alone out),
    /// or else the view cell's first line drawn as a measure, which registers
    /// nothing (the row may be far out of sight).
    ///
    /// A row answers to any of its cells, read in column order, row by row,
    /// as a macOS table's does (measured).
    ///
    /// - Parameters:
    ///   - probe: The table's context as a measure, asking view cells for the
    ///     text they state (`isTypeSelectProbe`).
    ///   - width: The width a view cell is drawn at.
    private func typeSelectText(
        of item: Value, rowIndex: Int, in column: _TableColumnSpec<Value>, isOutlineColumn: Bool,
        probe: RenderContext, width: Int
    ) -> String? {
        let activeColumn: _TableColumnSpec<Value>
        let stripPrefix: Bool
        if isOutlineColumn, let raw = undisclosedFirstColumn {
            switch raw.cell {
            case .string, .text:
                activeColumn = raw
                stripPrefix = false
            case .view:
                activeColumn = column
                stripPrefix = true
            }
        } else {
            activeColumn = column
            stripPrefix = isOutlineColumn
        }
        let value = cellValue(activeColumn, for: item, width: width, context: probe)
        // The cell's first line, found by its byte, not by splitting the cell
        // into an array of lines; its escapes stripped only where it has one;
        // and its spaces trimmed by hand, not by Foundation's
        // `trimmingCharacters(in:)`. Done for every cell of every row a search
        // with no match reads, the three were about a third of its time
        // (TABLE-ANYCOL).
        var line = value[..<(value.utf8.firstIndex(of: UInt8(ascii: "\n")) ?? value.endIndex)]
        if line.utf8.contains(0x1B) { line = Substring(String(line).stripped) }
        // A tree's first column begins with the row's indent and triangle
        // (`_TableOutline.prefix(for:)`), which are not its words: "▶ Postcards"
        // answered to no prefix but "▶", so typing could reach a leaf
        // and never a row with children — a file in a file panel, never a
        // folder (found filming the Document clip, 2026-10-28).
        if stripPrefix, let prefix = outline?.prefix(atRow: rowIndex), line.hasPrefix(prefix) {
            line.removeFirst(prefix.count)
        }
        line = line.drop { $0.isWhitespace }
        while let last = line.last, last.isWhitespace { line.removeLast() }
        return String(line)
    }

    /// `context` over a raised background: what the focused, selected row's
    /// cells render under (``BackgroundProminence``).
    static func raised(_ context: RenderContext) -> RenderContext {
        var raised = context
        raised.environment.backgroundProminence = .increased
        return raised
    }

    /// A rendered cell's lines, at most `limit` of them, as one string.
    static func cellLines(_ buffer: FrameBuffer, limit: Int) -> String {
        guard buffer.height > 1 else { return buffer.lines.first ?? "" }
        return buffer.lines.prefix(limit).joined(separator: "\n")
    }

    /// `context` as a measure pass: what a cell drawn under it may not do —
    /// register a control for focus, publish a hit region — it does not do.
    static func probing(_ context: RenderContext) -> RenderContext {
        var probe = context
        probe.isMeasuring = true
        return probe
    }

    // The compiler bug is reduced and pinned in
    // `Tools/CompilerBugs/ArrayEquatableCastWarning`.
    /// The rows boxed for comparison, when the row type can be compared —
    /// `nil` when it cannot, which is what makes the memo below decline rather
    /// than guess. The same question, and the same answer, as
    /// `ForEach.listRowsSignature`.
    ///
    /// Takes the rows as ONE opaque generic parameter rather than reading
    /// `data` — or taking `[Row]` — because of a compiler bug, not a design
    /// choice. Wherever `Foundation` is imported, 6.2.4 warns "conditional cast
    /// from `[T]` to `any Equatable` always succeeds" for any array type; it
    /// does not always succeed, and at runtime it correctly fails for an
    /// element type that is not `Equatable`. The behaviour the memo depends
    /// on is pinned by `TableFitColumnMemoTests`, which
    /// renders a table of un-comparable rows and counts the scans.
    static func rowsSignature<Rows>(of rows: Rows) -> AnyEquatableBox? {
        (rows as? any Equatable).map { AnyEquatableBox($0) }
    }
    // MARK: - Text Alignment

    /// A cell's text clipped and padded into its column, written straight into
    /// the row buffer the caller is already assembling.
    ///
    /// This is the whole rule; `alignText` below is a wrapper for the two
    /// callers that need the cell as a value. It runs once per CELL per drawn
    /// line per frame — 1,040 times a frame on the `tables-scroll` shape (8
    /// tables x 25 rows x 5 columns, plus the headers) — and the previous form
    /// built two pad strings and a third for the `+`-chain result, only for the
    /// caller to copy that result into `content` and drop it. Appending instead
    /// reuses the two pieces every other pad site in the framework uses: the
    /// borrowed `Substring.spaces` run, and a buffer that was already reserved. Same
    /// reason the row itself stopped building a `[String]` of cells (see the
    /// one-buffer note in `renderRow`): a table's time goes to the allocator.
    func appendAligned(
        _ text: String,
        width: Int,
        alignment: HorizontalAlignment,
        truncationMode: TruncationMode,
        into content: inout String
    ) {
        // Clip the value to the column width *first*: a cell that is wider
        // than its column would otherwise shove every column to its right
        // out of alignment. An over-long value is shown truncated with an
        // ellipsis so the loss of content is visible.
        let clipped = text.truncatedToWidth(width, mode: truncationMode)
        let visibleLength = clipped.strippedLength
        let padding = max(0, width - visibleLength)

        // Guide arithmetic, same as every other placement: the cell's visible
        // text is a `visibleLength`-wide child inside a `width`-wide column.
        let leftPad = alignment.childOffset(childWidth: visibleLength, in: width)
        let rightPad = padding - leftPad
        // Not a `String(repeating:)` pair. `childOffset(childWidth:in:)` clamps
        // its answer to `0...max(0, width - visibleLength)`, so both pads are
        // non-negative and both runs are plain ASCII U+0020 — byte-for-byte what
        // the `+` chain produced, minus the three temporaries.
        content += Substring.spaces(leftPad)
        content += clipped
        content += Substring.spaces(rightPad)
    }

    /// `appendAligned` as a value, for the two callers that cannot append.
    ///
    /// A banded cell goes to
    /// ``PaintRenderer/band(_:column:row:style:sampler:sequences:into:)`` whole
    /// — that call emits one SGR introducer per ramp entry across its argument,
    /// so splitting the cell into pad/text/pad would restart the run at each
    /// piece and change the bytes. The header wraps its cell in
    /// `ANSIRenderer.colorize`. Both share the body above rather than keeping a
    /// second copy of the clip-and-pad rule.
    ///
    /// Deliberately no `reserveCapacity`: reserving on an empty String forces
    /// native heap storage, and a header title or a narrow cell padded to its
    /// column usually fits the 15-byte small-string form, which the appends
    /// below keep. Reserving here would make this wrapper allocate where the
    /// `+` chain it replaces did not.
    func alignText(
        _ text: String,
        width: Int,
        alignment: HorizontalAlignment,
        truncationMode: TruncationMode
    ) -> String {
        var aligned = ""
        appendAligned(
            text, width: width, alignment: alignment, truncationMode: truncationMode,
            into: &aligned)
        return aligned
    }
}
