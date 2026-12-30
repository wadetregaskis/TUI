//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+Reorder.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Reorder drag

    /// The drop slot's line: a faint copy of the dragged row under
    /// ``RowReorderFeedback/dimmed``, and a gap the row's size under
    /// ``RowReorderFeedback/cursor`` (which has the row itself on the pointer, so
    /// drawing it here too would read as a duplicate).
    func reorderSlotLines(
        handler: ItemListHandler<Value.ID>,
        columnWidths: [Int],
        rowWidth: Int,
        context: RenderContext,
        palette: any Palette
    ) -> RenderedRow {
        // A keyboard move has no pointer to say where the row is, so the slot
        // says it: the row you are steering reads as emphasis, not as a hole.
        // (`isFocused` rather than a bespoke colour — the pulse a focused row
        // already uses is exactly the "this one" cue, and it walks the palette
        // ramp so it survives a 256-colour terminal.)
        let held = handler.isKeyboardMove
        // EVERY row in hand: they land as one block, so the slot is one gap the
        // size of all of them. A blank line each under `.cursor` (which carries
        // them on the pointer, where drawing them here too would read as
        // duplicates); a faint copy each under `.dimmed`.
        let sources = handler.reorderRemovedRows.filter { data.indices.contains($0) }
        let blank = String.spaces(max(0, rowWidth))
        guard handler.effectiveReorderFeedback == .dimmed, !sources.isEmpty else {
            // A keyboard move never takes the `.cursor` path: it resolves that
            // to `.dimmed`, precisely because there is no pointer to carry a row.
            return RenderedRow(lines: Array(repeating: blank, count: max(sources.count, handler.externalDropSlotLines)))
        }
        // The row the cursor is on stays at full strength while the rest of the
        // block goes faint — the slot's pulse covers all of them, so without
        // this a multi-row hold marks no row in particular. `nil` for one row
        // and for every mouse drag: see `reorderPrimaryHeldRow`.
        let primary = handler.reorderPrimaryHeldRow
        let rowRamp = cellRamp(rowWidth: rowWidth, context: context)
        let rowStripe = Self.frameStripe(context: context, palette: palette)
        let rendered = sources.map { source -> (line: String, frames: [String]?, timing: IndicatorCycleTiming?, claims: [OpacityRegion]) in
            let row = renderRow(
                item: data[source],
                paint: RowPaint(row: source, ramp: rowRamp, stripe: rowStripe, width: rowWidth),
                columnWidths: columnWidths,
                isFocused: held, isSelected: held, context: context, palette: palette)
            let line = row.line
            let frames = row.pulseFrames
            guard source != primary else { return (line, frames, row.pulseTiming, row.claims) }
            // ADDITIVE, as it is in `_ListCore`: the emphasis says "you are
            // steering this", the dim says "it is not in the list right now",
            // and both are true at once. Substituting one for the other is why
            // a Table stopped dimming as soon as the move came from the
            // keyboard. Persistent: `renderRow` can reset inside the row —
            // after any cell whose text carries escapes of its own, at the end
            // of its ink where the row has no still fill, and under a reversal
            // after every styled run, starting with the selection mark (see
            // `TableRowInk`) — and a bare wrapper dies at the first reset it
            // meets, as one did at cell one. The dim goes onto every frame of
            // the pulse for the same reason it goes onto the drawn line: a run
            // that replayed the undimmed row would un-dim it on the first tick.
            return (
                ANSIRenderer.applyPersistentDim(line),
                frames.map { $0.map(ANSIRenderer.applyPersistentDim) },
                row.pulseTiming, row.claims)
        }
        return RenderedRow(
            lines: rendered.map(\.line),
            pulseFrames: rendered.contains { $0.frames != nil }
                ? rendered.map { $0.frames ?? [] } : nil,
            // Every copy is held and breathes on the one focus cycle, so any copy's
            // timing is all of theirs.
            pulseTiming: rendered.lazy.compactMap(\.timing).first,
            // Each copy's claims, on its own line of the slot. The dim moves no cell,
            // so they name the cells they did; dropped, a translucent row showed at
            // its opaque spelling for as long as it was held (§52). The claims and
            // not the runs are what the `List` twin's `dimmed(_:)` carries, too.
            claims: rendered.enumerated().flatMap { line, copy in
                copy.claims.map { $0.shifted(byX: 0, y: line) }
            })
    }

    /// Registers the table's rows as a drop destination that reports WHERE —
    /// the ``Table/dropDestination(for:action:)`` half, and the twin of
    /// `_ListCore.registerRowDropDestination`.
    ///
    /// The hovered index goes through the SHARED handler state
    /// (`externalDropSlot`), so the gap it opens is drawn by the same code the
    /// reorder slot uses and lands at the index the drop reports.
    func registerRowDropDestination(
        zoneID: HitTestRegion.HandlerID,
        state: PopulatedRenderState,
        context: RenderContext,
        interiorTopY: Int
    ) {
        let handler = state.handler
        guard let insertion = dropInsertion,
            let session = context.environment.dragAndDropSession
        else {
            handler.externalDropSlot = nil
            handler.externalDropTakes = nil
            handler.externalDropSettles = nil
            return
        }
        // Where not every slot takes what the rows accept — a hierarchical
        // table whose loops are its branches', say — a slot that does not
        // take the drag in hand opens no gap, and a drop there is refused.
        handler.externalDropTakes = insertion.takes.map { takes in
            { [weak session] slot in session?.active.map { takes(slot, $0.payload) } ?? true }
        }
        // Where a loop's elements make several rows each, a slot inside one
        // settles before it: the gap opens between two elements, at the place
        // the loop is then told.
        handler.externalDropSettles = insertion.settles.map { settles in
            { [weak session] slot in session?.active.map { settles(slot, $0.payload) } ?? slot }
        }
        // Every move of the slot is reported, as `_ListCore`'s are: the gap is
        // drawn from it, and the drag moves it from outside this render.
        let drawing = HandlerDrawing(context)
        let slot = { handler.externalDropSlot }
        session.registerTarget(
            DragAndDropSession.Target(
                handlerID: zoneID,
                accepts: insertion.accepts,
                perform: { payload, _ in
                    // No slot open where the rows refuse the one under the
                    // pointer: refused, and the drag flies home.
                    if insertion.takes != nil, handler.externalDropSlot == nil { return false }
                    drawing.reportingChanges(to: slot) {
                        insertion.perform(handler.takeExternalDropSlot(), DragAndDropSession.items(of: payload))
                    }
                    return true
                },
                setTargeted: { targeted in
                    guard !targeted else { return }
                    drawing.reportingChanges(to: slot) { handler.externalDropSlot = nil }
                },
                hovering: { _, y in
                    // The band under the pointer names the row it would land
                    // BEFORE; past the last row it appends. Measured from the
                    // INTERIOR top, which is the space the bands are in — the
                    // same space `_ListCore` publishes and reads in. Through the
                    // handler so the line is remembered for an auto-scroll tick,
                    // which has no pointer event to go on.
                    drawing.reportingChanges(to: slot) {
                        handler.hoverExternalDrop(atContentY: y - interiorTopY)
                    }
                },
                landingPosition: slot,
                identity: context.identity),
            in: context)
    }

    /// Appends a rendered row's lines to `lines`, and its pulse frames to
    /// `runs` at the positions those lines landed in.
    ///
    /// One place, because every path that draws rows has to keep the two in
    /// step: a run is spliced over cells by position, so a line appended
    /// without its frames stops breathing, and frames recorded at the wrong
    /// index repaint the row above or below — every tick, until something else
    /// forces a full render.
    ///
    /// `transform` is whatever the path does to each line on the way in (the
    /// scrollbar path pads them to the content width); it is applied to the
    /// frames too, or the run would claim a different span than its line
    /// occupies.
    func collect(
        line: String, frames: [String]?, timing: IndicatorCycleTiming?,
        claims rowClaims: [OpacityRegion] = [],
        into lines: inout [String], runs: inout [PulseRun],
        claims: inout [OpacityRegion], transform: (String) -> String = { $0 }
    ) {
        if let frames, let timing {
            runs.append((y: lines.count, frames: frames.map(transform), timing: timing))
        }
        // Shifted the way the run's `y` is recorded, and by the same number: a claim
        // at the wrong index fades the row above or below, every frame, exactly as a
        // misrecorded run repaints one. `transform` is not applied — the paths that
        // use it pad on the RIGHT, which adds bare cells a claim does not want.
        //
        // Guarded, because this runs once per drawn row per frame and nearly every
        // row is opaque — the same reason the derivations themselves ask the alphas
        // first.
        if !rowClaims.isEmpty {
            claims += rowClaims.map { $0.shifted(byX: 0, y: lines.count) }
        }
        lines.append(transform(line))
    }

    /// The multi-line form: see the single-line overload above.
    func collect(
        _ rendered: RenderedRow, into lines: inout [String],
        runs: inout [PulseRun], claims: inout [OpacityRegion],
        transform: (String) -> String = { $0 }
    ) {
        let base = lines.count
        lines.append(contentsOf: rendered.lines.map(transform))
        if !rendered.claims.isEmpty {
            claims += rendered.claims.map { $0.shifted(byX: 0, y: base) }
        }
        guard let pulseFrames = rendered.pulseFrames, let timing = rendered.pulseTiming else { return }
        for (offset, frames) in pulseFrames.enumerated() where !frames.isEmpty {
            runs.append((y: base + offset, frames: frames.map(transform), timing: timing))
        }
    }

    /// Appends a "N more" line to `lines`, with its run and its claims moved to the
    /// row it lands on. Chrome, not a row: the rows slide past it, so the line it is
    /// appended as is where it stays. The one spelling of what all four indicator
    /// sites — two paths, two ends — do.
    func appendIndicator(
        _ indicator: ScrollIndicatorLine, to lines: inout [String],
        runs: inout [AnimatedCellRun], claims: inout [OpacityRegion]
    ) {
        if let run = indicator.animation { runs.append(run.shifted(byX: 0, y: lines.count)) }
        claims += indicator.claims(atRow: lines.count)
        lines.append(indicator.text)
    }

    /// The collected pulse frames as runs, moved the way the row bands are
    /// moved: by the overscroll `slide`, then past any "N more above" indicator.
    ///
    /// A run whose line was slid off the top, or clipped off the bottom, is
    /// dropped rather than left claiming cells that are no longer its own.
    /// The collected claims, moved exactly as ``rowRuns(_:slide:topOffset:lineCount:)``
    /// moves the runs — the same slide, the same indicator offset, the same drop for a
    /// line that ended up off the top or past the bottom.
    ///
    /// One function beside that one rather than a second spelling of the arithmetic: a
    /// claim and the run on its own row disagreeing about where they are is the same
    /// class of bug as a run and its hit band disagreeing, and that is what `collect`
    /// exists to prevent one level down.
    func rowClaims(
        _ collected: [OpacityRegion], slide: Int, topOffset: Int, lineCount: Int
    ) -> [OpacityRegion] {
        guard !collected.isEmpty else { return [] }
        return collected.compactMap { claim in
            let y = claim.offsetY + slide + topOffset
            guard y >= topOffset, y < lineCount else { return nil }
            return claim.shifted(byX: 0, y: y - claim.offsetY)
        }
    }

    /// The collected cell payloads, moved exactly as
    /// ``rowClaims(_:slide:topOffset:lineCount:)`` moves the claims: the same
    /// slide, the same indicator offset, and a region trimmed to the lines the
    /// rows still draw — a row slid half off the top answers a click on the
    /// half that is left, as its band does.
    func rowPayloads(
        _ collected: _TableRowPayload, slide: Int, topOffset: Int, lineCount: Int
    ) -> _TableRowPayload {
        guard !collected.isEmpty else { return collected }
        return collected.shifted(byX: 0, y: slide + topOffset)
            .clipped(toRows: topOffset..<max(topOffset, lineCount))
    }

    @MainActor
    func rowRuns(
        _ pulseRuns: [PulseRun], slide: Int, topOffset: Int, lineCount: Int
    ) -> [AnimatedCellRun] {
        pulseRuns.compactMap { run in
            let y = run.y + slide + topOffset
            guard y >= topOffset, y < lineCount, let first = run.frames.first else { return nil }
            return AnimatedCellRun(
                offsetX: 0, offsetY: y, width: first.strippedLength, frames: run.frames,
                frameTicks: run.timing.frameTicks, clock: run.timing.clock)
        }
    }

    /// Trims `lines` to `budget`, taking the overrun off whichever end is NOT
    /// the drop slot, and reports how far the survivors shifted (negative when
    /// the front was dropped) so the published bands move with them.
    ///
    /// A front clip is reported as a NEGATIVE shift, which `drawnBands` trims
    /// the bands against: a row the clip took entirely is dropped, and one it
    /// cut through keeps a band for the lines it still has. It used to drop both,
    /// which left a partly-clipped row answering no click.
    ///
    /// Reunited with its function; see `publishRowBands` on why that is worth a
    /// commit. WHICH end gives way, and by how much, is
    /// ``ItemListHandler/reorderOverrun(lineCount:budget:endsWithSlot:)`` —
    /// shared with `_ListCore.clipReorderOverrun`, which is the twin. This half
    /// is only the application: the lines are Table's to move, and the caller
    /// carries the shift into the bands.
    func clipOverrun(
        _ lines: inout [String], to budget: Int,
        drawn: [(entry: ItemListHandler<Value.ID>.DrawnRow, height: Int)]
    ) -> Int {
        let clip = ItemListHandler<Value.ID>.reorderOverrun(
            lineCount: lines.count, budget: budget, endsWithSlot: drawn.last?.entry == .slot)
        if clip.back > 0 { lines.removeLast(clip.back) }
        if clip.front > 0 { lines.removeFirst(clip.front) }
        return -clip.front
    }

    // Fixed in 5d9fbaf2, which put both views on one band builder.
    /// Hands this frame's drawn row geometry to the shared publisher.
    ///
    /// `yStart` lands in ``ItemListHandler/DrawnBand/yStart``'s space: lines
    /// from the first CONTENT line of the interior, so `indicatorLines` — the
    /// chrome drawn above the rows — and the overscroll `slide` both go in. The
    /// rows are drawn shifted by the slide, so a drag hit-tests the wrong row
    /// without it.
    ///
    /// This comment spent a while attached to `registerRowDropDestination`
    /// instead, three hundred lines above, having been separated from its
    /// function by an edit that left two doc blocks touching. That is not a
    /// tidiness point: the rule it states — bands must include the slide — is
    /// the one `multiLineRowBands` was written without, and it was written that
    /// way while the rule was sitting on someone else's function where nobody
    /// writing a second publisher would read it. (Fixed since, by putting both
    /// views on one band builder; kept here as the reason the rule lives on
    /// the function it governs.)
    @discardableResult
    func publishRowBands(
        handler: ItemListHandler<Value.ID>,
        drawn: [(entry: ItemListHandler<Value.ID>.DrawnRow, height: Int)],
        slide: Int,
        indicatorLines: Int,
        lineCount: Int
    ) -> [ItemListHandler<Value.ID>.DrawnBand] {
        typealias Handler = ItemListHandler<Value.ID>
        let bands = Handler.drawnBands(
            drawn.map { entry, height in
                switch entry {
                case .row(let rowIndex): return (.row(rowIndex), height)
                case .slot: return (.slot, height)
                }
            },
            slide: slide, rowsTop: indicatorLines, lineCount: lineCount)
        handler.publishRowBands(bands)
        // Handed back as well as published: the frame keeps them on its render
        // state so the click map and the cursor marker read the same geometry
        // the drag does, rather than each deriving its own.
        return bands
    }

    /// Starts the floating preview on the first movement of a `.cursor` drag,
    /// or advances it on every movement after that.
    ///
    /// `begin` samples the cursor once; only `dragMoved` tracks it — and a
    /// reorder drag reaches the view's own mouse closure rather than the
    /// `.draggable` modifier that normally calls it.
    @MainActor
    func floatCarriedRows(
        session: DragAndDropSession?,
        handler: any RowReorderHosting,
        wasActive: Bool,
        grabX: Int,
        previewLine: @MainActor (Int) -> [String]?
    ) {
        guard let session, !handler.reorderFloatingRows.isEmpty else { return }
        let carried = handler.reorderFloatingRows.compactMap(previewLine)
        guard !wasActive, !carried.isEmpty else {
            session.dragMoved()
            return
        }
        // The rows' own lines, floated at the cursor. No hit regions to strip:
        // they are plain rendered lines. One line per row here, so the grab
        // point moves down the block by however many of its rows sit above the
        // one the pointer took hold of.
        //
        // Each row hands back its whole travel, grid layout first; the block's
        // frame N is every row's frame N, so a block of rows condenses as one
        // picture rather than as a column of independently-timed ones.
        let steady = FrameBuffer(lines: carried.map { $0.last ?? "" })
        let morph = (0..<Self.previewMorphSteps).map { step in
            FrameBuffer(lines: carried.map { $0[min(step, $0.count - 1)] })
        }
        session.begin(
            payload: RowReorderPayload(), preview: steady, morph: morph,
            grabX: grabX, grabY: handler.reorderHeldRowsAboveGrab.count, allowedOperations: [.move])
    }

    /// The visible rows' bands, in order, with the TOP clip taken off — the
    /// first row's lines are net of the line-granularity top clip, because the
    /// mouse row-mapping walks these from the first visible line and a
    /// full-height first row would put every row below it off its hit band.
    ///
    /// A row in a sectioned table is up to three bands: the section headers
    /// drawn above it, as chrome — a click there selects nothing, and nothing
    /// lands there — then its cells, as the row, then the headers below the
    /// last row, as chrome. The clip eats them from the top.
    ///
    /// NOT net of the bottom clip. The last row keeps its whole height where
    /// `composeMultiLineRows` cut its tail at the line budget; that cut moves no
    /// row below it, so the bands are capped instead, by the row block's drawn
    /// end passed to `multiLineRowBands` as `lineCount`. Read as "as rendered"
    /// all the way down, which it is not there, the last band ran on over the
    /// "▼ N more rows below" line.
    func onScreenRowParts(
        _ range: Range<Int>, layout: (Int) -> MultiLineRowLayout, topClip: Int
    ) -> [(entry: ItemListHandler<Value.ID>.DrawnBand.Content, height: Int)] {
        var clip = topClip
        /// What is left of `height` lines once the clip has taken its share.
        func taking(_ height: Int) -> Int {
            let taken = min(height, clip)
            clip -= taken
            return height - taken
        }
        var parts: [(entry: ItemListHandler<Value.ID>.DrawnBand.Content, height: Int)] = []
        parts.reserveCapacity(range.count)
        for rowIndex in range {
            let rowLayout = layout(rowIndex)
            let above = taking(rowLayout.above.count)
            var cells = taking(rowLayout.cellHeight)
            let below = taking(rowLayout.below.count)
            // A row the clip took entirely still answers on the line it is
            // drawn from — the `max(1, …)` a row of one band has always had.
            if above + cells + below == 0 { cells = 1 }
            if above > 0 { parts.append((.chrome(rowIndex: rowIndex), above)) }
            if cells > 0 { parts.append((.row(rowIndex), cells)) }
            if below > 0 { parts.append((.chrome(rowIndex: rowIndex), below)) }
        }
        return parts
    }

    /// The lines on which the rows of `window` draw the first line of their
    /// cells, in the bands' space (``ItemListHandler/DrawnBand/yStart``): the
    /// one line of a row that holds a tree's disclosure triangle.
    ///
    /// A band says where a row's lines are and not which of them is its
    /// first: the top clip and an overscroll's slide cut lines off a row's
    /// head, and the band starts at the first line left. A click on any line
    /// of a row at the triangle's column opened its branch, the blank under
    /// the triangle included. Counted as the bands are, from the same terms:
    /// the rows' whole heights from the line below the "more above"
    /// indicator, less the clip, moved by the slide; a row whose first cell
    /// line is off the rows' lines (which end at `lineCount`) has none.
    ///
    /// `nil` for a table that is no tree, and in a measuring pass, whose state
    /// no click reads.
    func firstCellLines(
        _ window: ScrollRowWindow, layout: (Int) -> MultiLineRowLayout, handler: ItemListHandler<Value.ID>,
        lineCount: Int, context: RenderContext
    ) -> Set<Int>? {
        guard outline != nil, !context.isMeasuring else { return nil }
        let rowsTop = window.reservesAbove ? 1 : 0
        var lines: Set<Int> = []
        var rowTop: Int = rowsTop - window.topClip - handler.overscrollState.excursion
        for rowIndex in window.range {
            let rowLayout = layout(rowIndex)
            let cellsTop: Int = rowTop + rowLayout.above.count
            if cellsTop >= rowsTop, cellsTop < lineCount { lines.insert(cellsTop) }
            rowTop += rowLayout.height
        }
        return lines
    }

    /// The window the multi-line path just DREW, handed to the persistent
    /// handler — the multi-line twin of `reserveIndicatorLines`' last two
    /// statements, gated the same way and for the same reason.
    ///
    /// A MEASURE pass must not publish either of these, and this is the ONE
    /// path that could, because it is the one that renders itself to measure:
    /// `analyticMultiLineSize` declines for an overflowing table with no bar,
    /// so `sizeThatFits` falls back to `renderToBuffer`. (The single-line paths
    /// are never reached under `isMeasuring` at all, which is why their own
    /// writes read as unguarded neighbours of a guard.)
    ///
    /// A measure pass is offered whatever height the PARENT proposed, not the
    /// height the frame is drawn into: an eager `VStack` measures every child
    /// at the stack's whole height and then renders each into its distributed
    /// share, so a table sharing a stack with any sibling is measured a line
    /// taller than it is drawn, every frame. Ungated, that measure published a
    /// window belonging to a proposal — a `viewportHeight` counting rows
    /// nothing drew, and a `drawnOffset` the indicators then counted from.
    func publishMultiLineWindow(
        handler: ItemListHandler<Value.ID>, range: Range<Int>, context: RenderContext
    ) {
        guard !context.isMeasuring else { return }
        // The window may have absorbed a top clip (or a whole first row) that an
        // indicator would otherwise have announced, so the indicators must count
        // from ITS position. See ``ItemListHandler/drawnOffset``.
        handler.drawnOffset = range.lowerBound
        // The rows actually on screen — what a page moves by, and what the
        // `List` and the single-line path publish. See the note above
        // `syncIndicatorChrome`'s call site for what used to stand here.
        handler.viewportHeight = max(1, range.count)
    }

    /// The multi-line path's bands: rows of different heights, no slot (that
    /// path forces ``RowReorderFeedback/live``, which moves the data instead of
    /// opening a gap).
    ///
    /// Nothing produced these at all until this function existed, which did not
    /// merely disable drag-reorder there — it made the gesture swallow the click
    /// while doing nothing, since `dropTarget` had no bands to hit-test against.
    ///
    /// Builds them; it does NOT publish them, unlike its single-line twin
    /// `publishRowBands`. This is the path that renders itself to measure, and
    /// handing a measure pass's bands to the handler both replaces the drawn
    /// geometry and fires the auto-scroll retarget — so the caller publishes,
    /// under `!context.isMeasuring`.
    ///
    /// `indicatorLines` must be the DRAWING condition `composeMultiLineRows`
    /// uses (`window.showsAbove && drawsText`), not the handler's
    /// `hasContentAbove`: `showAbove` is also true for a line-granularity top
    /// clip inside row 0, where `hasContentAbove` is false.
    func multiLineRowBands(
        handler: ItemListHandler<Value.ID>,
        parts: [(entry: ItemListHandler<Value.ID>.DrawnBand.Content, height: Int)],
        indicatorLines: Int,
        lineCount: Int
    ) -> [ItemListHandler<Value.ID>.DrawnBand] {
        typealias Handler = ItemListHandler<Value.ID>
        return Handler.drawnBands(
            parts,
            // The terms this builder never had. It emitted from `yStart = 0`
            // with neither the indicator line the frame had just drawn nor the
            // overscroll excursion, so a scrolled or overscrolling multi-line
            // table hit-tested a drag against geometry its rows were not drawn
            // at.
            slide: -handler.overscrollState.excursion,
            rowsTop: indicatorLines,
            lineCount: lineCount)
    }
}
