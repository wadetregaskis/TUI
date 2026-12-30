//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+Populated.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

extension _ListCore {
    // MARK: - Populated content

    /// Renders the populated-state content lines and captures
    /// the state the mouse handler needs (the handler itself,
    /// the persisted focus ID, and the per-row y-ranges so
    /// clicks can be translated back to a row index).
    func buildPopulatedContent(
        source: RowSource<SelectionValue>,
        /// Where the rows report the edits they refuse. Filled as they render,
        /// so it is only meaningful after the visible window is materialised.
        editRestrictions: RowEditRestrictions,
        context: RenderContext,
        stateStorage: StateStorage,
        style: any ListStyle,
        targetContentHeight: Int,
        predictedBar: Bool,
        pulled: ListPulledRows?,
        redraw: RedrawForecast = .none
    ) -> (
        lines: [String], lineWidth: Int?, runs: [AnimatedCellRun], claims: [OpacityRegion],
        state: PopulatedRenderState
    ) {
        let palette = context.environment.palette
        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "list",
            propertyIndex: StateIndex.focusID
        )
        // Whether the rows overflow — and so whether a scrollbar or an
        // indicator line is wanted — cannot be settled before the handler is in
        // hand: a drag hovering this list borrows a row's worth of content for
        // its landing slot, and only the handler knows a drag is hovering.
        let (handler, wantsScrollbar) = resolvePopulatedHandler(
            source: source, persistedFocusID: persistedFocusID, stateStorage: stateStorage,
            context: context, contentHeight: targetContentHeight, pulled: pulled, editRestrictions: editRestrictions)
        settleScrollbarPrediction(predictedBar, wantsScrollbar, context: context)
        let hugBar = settleHugBar(handler.showsScrollbarBesideContent, context: context)
        // The slot is drawn among the rows and takes a line of the same content
        // area, so the rows get one less to walk. Reserved HERE, once, rather
        // than inside each window rule: the two rules disagree about indicator
        // lines but not about this.
        let rowBudget = max(1, targetContentHeight - handler.dropSlotLines)
        // Drawing only — see `RenderContext.indicatesFocus(_:)`. `engageFocus`
        // still runs with the true answer: it publishes the Escape claim and
        // the status bar's Return verb, and sets `isFocusEngaged`, none of
        // which are focus EFFECTS.
        let listHasFocus = context.indicatesFocus(handler.engageFocus(context: context, focusID: persistedFocusID))
        raiseBackgroundProminence(source: source, handler: handler, listHasFocus: listHasFocus, context: context)
        settleSwipeReveal(source: source, editRestrictions: editRestrictions, handler: handler, context: context)

        // Which rows are on screen — the shared rule, so this cannot drift from
        // the two `Table` composers again (`ScrollRowWindow`). It reserves a line
        // for each indicator actually present at this offset, so the rows plus
        // indicators fill the content area exactly: no wasted blank line at the
        // ends (which used to push the "N more below" indicator one row too high)
        // and no overflow in the middle.
        //
        // `handler.drawsScrollIndicators` is exactly what the rule's
        // `drawsTextIndicators` means — "does a line come out of the content
        // area" — on this view and on both of `Table`'s, which is what lets one
        // rule serve all three.
        let window = ScrollRowWindow.resolve(
            scrollOffset: handler.scrollOffset, count: source.count,
            contentHeight: rowBudget, topClip: handler.scrollTopClipLines,
            drawsTextIndicators: handler.drawsScrollIndicators,
            alwaysDrawsIndicators: context.environment.alwaysShowsVerticalTextIndicators,
            height: { source.content(at: $0).buffer.height })
        // Where this frame is DRAWN from: the window may have absorbed a top clip
        // (or a whole first row) an indicator would have cost more to announce
        // than it hides. Threaded through every consumer — the indicators, the
        // row clip, the published bands, the click mapping — because a renderer
        // drawing from the absorbed origin while the hit test measures from the
        // raw one puts every row a line off its band (exactly how the `Table`
        // broke before it did the same).
        let origin: WindowOrigin = (
            window.range.lowerBound, window.topClip, window.reservesAbove, window.reservesBelow,
            pulled?.variable?.pinnedHeader != nil)
        // Materialised from the range the rule settled. `source.row(at:)` builds
        // and renders the content box on demand and MEMOISES it, so the rows the
        // walk already touched cost a dictionary hit here.
        var visibleRows = window.range.map { (index: $0, row: source.row(at: $0)) }
        noteDrawnRows(window.range, of: source, stateStorage: stateStorage, context: context)
        // The rows a change moved glide (`RowGlide`), moved by the composers
        // before the overscroll slide, which moves all of them.
        let (glide, finishFade) = fadeAndGlideRows(
            visibleRows, of: source, origin: origin, gliding: handler.reorder == nil, context: context)
        // Sync the viewport to the DATA rows this window covers — BEFORE the
        // reorder decoration rewrites them. The dragged row and the drop slot
        // are drawing, not data: a row in the user's hand is still counted by
        // `itemCount` and is not hidden below, and a slot has no data behind it
        // at all. Counting either makes the indicator predicates disagree with
        // the extent and invent a "1 more row below".
        handler.viewportHeight = max(1, visibleRows.count)
        // …and the offset they were drawn FROM, which is the resolved origin,
        // not `scrollOffset`. See ``ItemListHandler/drawnOffset``.
        handler.drawnOffset = origin.offset
        // A `.dimmed` / `.cursor` drag rewrites the rows here, AFTER the
        // window walk: the drag shows an extra row that is not in the data, so
        // it must not take part in choosing which data rows are visible.
        // Not from a measure, whose rows report nothing: it would forget
        // what the drawn rows refused.
        if !context.isMeasuring { applyRowReports(editRestrictions, source: source, to: handler) }
        // This walk's, measured or not: a measure's rows report no colour, and
        // so draw none.
        handler.rowBackgroundReports = editRestrictions
        // The list's own Copy, where it offers it, ahead of the rows' drags
        // below: the key asks the latest registration first, so a draggable
        // cursor row's Copy wins, as in a table.
        registerCopyKey(handler: handler, source: source, context: context)
        // The rows' `.draggable`s, for the keyboard: Copy and the pick-up
        // chord on the cursor row (A53-KEYBOARD-DRAG).
        handler.offerRowDrags(editRestrictions.rowDrags, context: context)
        // After the viewport sync, which counts DATA rows: the header pinned over
        // the window's top, ahead of its rows (see `pinningSectionHeader`).
        visibleRows = decorateForReorder(visibleRows, handler: handler, context: context, palette: palette)
        visibleRows = pinningSectionHeader(
            over: visibleRows, source: source, origin: origin.offset, handler: handler, style: style, pulled: pulled)

        let rowWidth = rowWidth(
            source: source, visibleRows: visibleRows, style: style,
            hugsBar: hugBar ?? handler.showsScrollbarBesideContent, context: context)

        let lines: [String]
        let visibleRowYRanges: [VisibleRowRange]
        let animatedRuns: [AnimatedCellRun]
        /// The rows' own claims — the selection marks and the still backgrounds the
        /// LIST paints, as distinct from the rows' content, whose regions the attach
        /// carries up from each child buffer (`PopulatedRenderState.contentClaims`).
        let listRowClaims: [OpacityRegion]
        let contentClaims: [Int: [OpacityRegion]]
        var scrollbarColumn: Int?
        var scrollbarHeight = 0
        var rowContentWidth = 0
        /// Every line's width, where the composer made them all one: the bar
        /// path fits each row to the content column and adds the bar's cells.
        var lineWidth: Int?
        // Where the first drawn row stands among the list's content rows —
        // which only a striped list reads (`RowSource.contentRowIndex(at:)`).
        let firstContentRowIndex =
            stripesRows(style: style, environment: context.environment) ? source.contentRowIndex(at: origin.offset) : 0
        if wantsScrollbar || handler.overlaysScrollbar {
            let bar = listScrollbarCells(
                source: source,
                origin: origin,
                visibleRows: visibleRows,
                contentHeight: targetContentHeight,
                handler: handler,
                context: context,
                palette: palette
            )
            let contentRowWidth = max(1, rowWidth - bar.width)
            (lines, visibleRowYRanges, animatedRuns, listRowClaims, contentClaims) = composeScrollbarRowLines(
                visibleRows: visibleRows, handler: handler, origin: origin,
                firstContentRowIndex: firstContentRowIndex, listHasFocus: listHasFocus,
                // Over the rows, they are laid out at the whole width the
                // layout gave them, and the bar covers their last column.
                widths: (contentRowWidth, wantsScrollbar ? contentRowWidth : rowWidth), bar: bar, context: context,
                redraw: redraw, glide: glide)
            // The bar is the last interior column: the border's cell when the
            // style draws one — a `.plain` list has none, and a constant 1 here
            // registered the bar's hit region one column PAST the drawn bar, off
            // the buffer's edge — then the left padding, the content, and the bar
            // cell. Matches the content inset used for click mapping (see
            // attachMouseHandlers).
            scrollbarColumn = (style.showsBorder ? 1 : 0) + style.rowPadding.leading + contentRowWidth
            scrollbarHeight = bar.count
            rowContentWidth = max(0, contentRowWidth - 1)
            lineWidth = contentRowWidth + bar.width
        } else {
            (lines, visibleRowYRanges, animatedRuns, listRowClaims, contentClaims) = composeRowLines(
                handler: handler, origin: origin, firstContentRowIndex: firstContentRowIndex,
                visibleRows: visibleRows, listHasFocus: listHasFocus, rowWidth: rowWidth,
                contentHeight: targetContentHeight, context: context, redraw: redraw, glide: glide)
            rowContentWidth = max(0, rowWidth - 1)
        }
        finishFade()
        // Before anything pairs them: the composers can drop ranges ahead of rows
        // they still hold. See `putDrawnRowsFirst(_:pairedWith:)`.
        Self.putDrawnRowsFirst(&visibleRows, pairedWith: visibleRowYRanges)

        return (
            lines: lines,
            lineWidth: lineWidth,
            runs: animatedRuns,
            claims: listRowClaims,
            state: PopulatedRenderState(
                handler: handler,
                focusID: persistedFocusID,
                origin: origin,
                visibleRowYRanges: visibleRowYRanges,
                visibleRows: visibleRows,
                dropInsertion: Self.dropInsertionAction(of: source),
                scrollbarColumn: scrollbarColumn,
                scrollbarHeight: scrollbarHeight,
                rowContentWidth: rowContentWidth,
                contentClaims: contentClaims,
                // The rows' lines are composed one cell wider than their content.
                overflow: overflowRows(source, origin, visibleRowYRanges, handler, listHasFocus, rowContentWidth + 1, context)
            )
        )
    }

    // Decisions B-D2S-4: a band around the window, as a lazy stack draws.
    /// The lines a list that does not clip (`scrollClipDisabled`) draws past
    /// its frame: the row before the window's first and the one after its
    /// last, as a lazy stack draws a band around its viewport — each with the
    /// lines of the window's edge row the window cut, so the rows run on from
    /// the frame without a gap. Composed as the
    /// window's rows are, at `rowWidth`, the cursor's and the selection's
    /// looks included. `nil` where the list clips, which is nearly always, on
    /// a measure, and while a reorder is in hand.
    private func overflowRows(
        _ source: RowSource<SelectionValue>, _ origin: WindowOrigin, _ drawn: [VisibleRowRange],
        _ handler: ItemListHandler<SelectionValue>, _ listHasFocus: Bool, _ rowWidth: Int, _ context: RenderContext
    ) -> (above: [String], below: [String])? {
        guard context.environment.scrollClipDisabled, !context.isMeasuring, handler.reorder == nil else { return nil }
        let rows = drawn.filter { $0.rowIndex >= 0 }
        guard let first = rows.first, let last = rows.last else { return nil }
        let style = context.environment.listStyle
        let stripes = stripesRows(style: style, environment: context.environment)
        func lines(_ index: Int) -> [String] {
            guard index >= 0, index < source.count else { return [] }
            return renderRow(
                row: source.row(at: index), at: index,
                state: RowDrawState(
                    isFocused: handler.isCursorRow(index) && listHasFocus, isSelected: handler.isSelected(at: index),
                    isReturningHome: false, reports: handler.rowBackgroundReports),
                rowWidth: rowWidth, contentRowIndex: stripes ? source.contentRowIndex(at: index) : 0,
                style: style, context: context, palette: context.environment.palette
            ).lines
        }
        // The first row's lines scrolled off above the frame, and the last's cut
        // off below it.
        let topCut = first.linesCutAbove + (first.rowIndex == origin.offset ? origin.topClip : 0)
        // Not from a header pinned over the rows: it is drawn first, under its
        // own index, which is above the window's, so the row before it was
        // drawn above the frame, however far into its section the window
        // was. The row scrolled off just above is the one before the origin's
        // (the row the header covers whole is not among the drawn at all).
        let above =
            first.rowIndex < origin.offset
            ? lines(origin.offset - 1) + lines(origin.offset).prefix(origin.topClip)
            : lines(first.rowIndex - 1) + lines(first.rowIndex).prefix(topCut)
        let lastLines = lines(last.rowIndex)
        let lastShown = last.linesCutAbove + (last.rowIndex == origin.offset ? origin.topClip : 0) + last.height
        let below = Array(lastLines.dropFirst(lastShown)) + lines(last.rowIndex + 1)
        return (above, below)
    }

    /// The interaction state of a list with no rows: a real handler (its
    /// `itemCount` freshly zeroed, so the stale count from its last populated
    /// frame cannot leak into a drop index), no rows, no bands, and whatever
    /// drop action the content declared.
    ///
    /// Rows are the only thing missing. The bands the last populated frame
    /// published are cleared for us: this state carries no `visibleRowYRanges`,
    /// and the render path both branches share publishes whatever it finds
    /// there — an empty list, here. (`Table` clears them in its own empty
    /// branch instead, its populated paths not sharing one publisher. Both
    /// arrive at the same place; only this one gets it for free.) The drop
    /// destination then resolves index 0 through its own `?? itemCount`
    /// fallback, with no new arithmetic anywhere.
    ///
    /// It registers with the focus system exactly as the populated path does.
    /// An empty list is still a Tab stop, an enclosing `ScrollView` still has
    /// to be able to find it to reveal it — and, the case that bites, a list
    /// the user is *in* when its last row goes away must not take their focus
    /// with it: registration is per frame, so a frame that skips it drops the
    /// control out of the ring and leaves focus nowhere.
    func emptyRenderState(
        source: RowSource<SelectionValue>,
        editRestrictions: RowEditRestrictions,
        context: RenderContext,
        stateStorage: StateStorage,
        targetContentHeight: Int
    ) -> PopulatedRenderState {
        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "list",
            propertyIndex: StateIndex.focusID
        )
        let (handler, _) = resolvePopulatedHandler(
            source: source,
            persistedFocusID: persistedFocusID,
            stateStorage: stateStorage,
            context: context,
            contentHeight: targetContentHeight
        )
        // The empty path needs the registration and the escape claim, not the
        // answer — there are no rows for the focus to be on.
        handler.engageFocus(context: context, focusID: persistedFocusID)
        // A frame has drawn the delete that emptied the list. The populated
        // path says so where it reads the frame's inputs, which this one
        // does not. An empty list takes no Delete either way; this keeps
        // the flag meaning "no frame since the last delete" on both paths.
        handler.deletedSinceFrame = false
        if !context.isMeasuring {
            handler.revealedSwipe = nil
            settleSwipeReveal(source: source, editRestrictions: editRestrictions, handler: handler, context: context)
        }
        return PopulatedRenderState(
            handler: handler,
            focusID: persistedFocusID,
            origin: (0, 0, false, false, false),
            visibleRowYRanges: [],
            visibleRows: [],
            dropInsertion: Self.dropInsertionAction(of: source)
        )
    }

    /// Whether the rows can't all fit in `targetContentHeight` lines — i.e.
    /// whether the list scrolls and shows indicators.
    ///
    /// Exactly the old `totalRowLines > targetContentHeight` test, but it stops
    /// summing the moment the running total exceeds the area instead of first
    /// rendering *every* row. For the common case (rows are at least one line
    /// tall) that short-circuits after ~`targetContentHeight` rows, so a
    /// 2,000-row List in a 40-line area renders ~40 rows here, not 2,000 — and
    /// when the list isn't scrolled those are the very rows about to be shown,
    /// whose buffers ``LazyListRowContent`` memoises (no re-render downstream).
    /// It walks all rows only when their total height genuinely fits the area
    /// (a short list, which is rendered in full anyway).
    /// - Parameter plusLines: Lines the rows must share the area with — the
    ///   landing slot a hovering drag borrows (see
    ///   ``ItemListHandler/dropSlotLines``). Counted here rather than
    ///   subtracted from the height by each caller, so every consumer of
    ///   `overflowing` sees one answer.
    func rowsOverflow(
        _ source: RowSource<SelectionValue>,
        targetContentHeight: Int,
        plusLines: Int = 0
    ) -> Bool {
        // More rows than target lines is overflow by counting alone — every
        // row renders at least its own line. This matters: the walk below
        // touches rows from the HEAD of the list, and touching a row's
        // `buffer` resolves (renders) it — so a deep-scrolled list resolved
        // ~a viewport of rows it wasn't even showing, every frame, just to
        // answer this predicate (~25% of a megalist frame).
        if source.count + plusLines > targetContentHeight { return true }
        var totalRowLines = plusLines
        for index in 0..<source.count {
            // Heights only: the rows' types are no part of the answer.
            totalRowLines += source.content(at: index).buffer.height
            if totalRowLines > targetContentHeight { return true }
        }
        return false
    }

    /// The lines of a landing slot a drag hovering this list is opening that no
    /// row of ours left to make room for — what
    /// ``ItemListHandler/dropSlotLines`` holds.
    ///
    /// Gated on a slot being OPEN here, not merely on a compatible drag being
    /// in flight somewhere. Granting the row for the whole drag would need no
    /// handler at all — and would not have forced the resolver to answer three
    /// things at once — but a list the pointer is nowhere near would then
    /// advertise "▼ 1 more row below" with nothing below it, which is the
    /// phantom indicator this renderer has already been fixed for once.
    func borrowedDropLines(
        _ source: RowSource<SelectionValue>,
        handler: ItemListHandler<SelectionValue>, context: RenderContext
    ) -> Int {
        // A reorder of this list's OWN rows asks the same question about the
        // same line, and answers it the same way — see
        // ``ItemListHandler/reorderSlotNeedsALine``, which is the twin of the
        // paragraph below and is shared with `Table`.
        guard handler.externalDropSlot != nil else { return handler.reorderSlotNeedsALine ? 1 : 0 }
        let lines = handler.externalDropSlotLines
        // A drag that started HERE has already had its rows taken out of the
        // drawing (see `decorateForReorder`), so its slot replaces their lines
        // rather than adding its own.
        guard let session = context.environment.dragAndDropSession,
            session.isDragSource(within: context.identity)
        else { return lines }
        // …but only a row that is ON SCREEN can leave the drawing. `carriedRows`
        // looks for the sources among the VISIBLE rows and finds none once
        // the viewport has moved past them — auto-scrolling toward the end does
        // exactly that — so from there on nothing is freed and the slot needs
        // lines of its own, the same as a foreign drag's. Without this the
        // extent said the rows still fit, and the position after the last row
        // could not be reached: the furthest the pointer could aim was the
        // second-last line.
        return max(0, lines - sourceRowsOnScreen(source, session: session, handler: handler))
    }

    /// Notes which rows this walk draws (`drawn`), for a live sheet docked
    /// over the page to ask whether its presenter was left out
    /// (`StateStorage.noteWindowedRows`) — its row found among the rows'
    /// identities (``LazyListRowContent/rowIdentity``), which a section's
    /// header or footer, handed over already drawn, has none of: it is drawn
    /// whatever the window.
    private func noteDrawnRows(
        _ drawn: Range<Int>, of source: RowSource<SelectionValue>, stateStorage: StateStorage,
        context: RenderContext
    ) {
        guard !context.isMeasuring, stateStorage.notesWindowedRows else { return }
        stateStorage.noteWindowedRows(
            WindowedRows(
                root: context.identity, count: source.count,
                identity: { source.content(at: $0).rowIdentity },
                isDrawn: { drawn.contains($0) }))
    }

    /// Fades in the rows of `drawn` an animated change put in, as an eager
    /// stack fades its children in (`WindowedRowFade`): a row the window
    /// reaches by scrolling, or because rows above it went, was a row already
    /// and is drawn as it is. A row is found among the rows by its key, at
    /// its own index first (``WindowedRow/isKeyed(amongCount:keyAt:)``),
    /// asked only of one an animated change may have put in. A removal is
    /// not played here: the rows are composed as lines, past where a picture
    /// could be drawn over them.
    ///
    /// Answers what moves the rows a change moved among the others where
    /// their glides have got to (`RowGlide`, `nil` where nothing can glide —
    /// a measure, or unless `gliding`), for the composers to call, and what
    /// finishes the frame's fade once they have.
    private func fadeAndGlideRows(
        _ drawn: [(index: Int, row: SelectableListRow<SelectionValue>)], of source: RowSource<SelectionValue>,
        origin: WindowOrigin, gliding: Bool, context: RenderContext
    ) -> (glide: RowGlide?, finish: () -> Void) {
        guard var fade = WindowedRowFade(context: context) else { return (nil, {}) }
        for (index, row) in drawn {
            let content = row.content
            guard let identity = content.rowIdentity else { continue }
            // Its key only where it is asked: a tagged row builds itself to say.
            guard
                let presence = fade.presence(
                    of: WindowedRow(identity: identity, key: nil, type: nil, ordinal: index), x: 0, y: 0,
                    drawsSomething: content.buffer.height > 0, key: source.scrollKey(at: index))
            else { continue }
            content.transformRender { DefaultTransition.faded($0, by: presence) }
        }
        // Both close over the one fade: the glides move it on, the finish
        // ends its frame.
        let glide: RowGlide? =
            gliding
            ? { Self.glidingRows(&$0, &$1, &$2, &$3, room: $4, drawn: drawn, origin: origin, fade: &fade)
            } : nil
        return (glide, { _ = fade.finish { $0.isKeyed(amongCount: source.count, keyAt: source.scrollKey(at:)) } })
    }

    /// What moves the rows' lines, bands, runs and claims where their glides
    /// have got to (``glidingRows(_:_:_:_:room:drawn:origin:fade:)``), handed
    /// to the composers to call before the overscroll slide, with the lines
    /// the rows may take. `nil` where nothing glides this frame: a measure, or
    /// a reorder in hand.
    typealias RowGlide = (
        inout [String], inout [VisibleRowRange], inout [RowRun], inout [OpacityRegion], Int
    ) -> Void

    // Owner's ruling WINDOWED-GLIDE b (2026-12-06): a list's rows glide as a lazy stack's do.
    /// Moves the rows an animated change moved among the others where their
    /// glides have got to, as a lazy stack's rows glide
    /// (``WindowedRowFade/lineGlides(of:)``):
    /// each one's lines drawn off its band, over the rows there, its band left
    /// blank, and its band, runs and claims moved with it — so a click lands
    /// on the row drawn under the pointer. Each row is placed by its first
    /// line among `lines`, the composed rows, the lines scrolled off above it
    /// counted, which a scroll moves for every row alike; a row may be drawn
    /// down to the `room` the rows may take, past the last of them.
    private static func glidingRows(
        _ lines: inout [String], _ ranges: inout [VisibleRowRange], _ runs: inout [RowRun],
        _ claims: inout [OpacityRegion], room: Int, drawn: [(index: Int, row: SelectableListRow<SelectionValue>)],
        origin: WindowOrigin, fade: inout WindowedRowFade
    ) {
        // The drawn rows are the window's, one per index from its first.
        func identity(of range: VisibleRowRange) -> ViewIdentity? {
            guard let first = drawn.first?.index else { return nil }
            let slot = range.rowIndex - first
            guard drawn.indices.contains(slot), drawn[slot].index == range.rowIndex else { return nil }
            return drawn[slot].row.rowIdentity
        }
        var rows: [(identity: ViewIdentity, top: Int)] = []
        rows.reserveCapacity(ranges.count)
        for range in ranges {
            guard let identity = identity(of: range) else { continue }
            let cut = range.linesCutAbove + (range.rowIndex == origin.offset ? origin.topClip : 0)
            rows.append((identity, range.yStart - cut))
        }
        guard let offsets = fade.lineGlides(of: rows) else { return }
        var glides = RowLineGlides(area: 0..<max(lines.count, room))
        var next = 0
        for range in ranges where identity(of: range) != nil {
            glides.add(range.yStart..<(range.yStart + range.height), by: offsets[next])
            next += 1
        }
        guard !glides.isEmpty, let first = lines.first else { return }
        lines = glides.moving(lines, blank: .spaces(first.strippedLength))
        ranges = ranges.compactMap { range in
            guard let moved = glides.lines(of: range.yStart..<(range.yStart + range.height)) else { return nil }
            return (
                rowIndex: range.rowIndex, yStart: moved.lines.lowerBound, height: moved.lines.count,
                linesCutAbove: range.linesCutAbove + moved.cutAbove, type: range.type)
        }
        runs = runs.compactMap { run in glides.line(run.y).map { run.moved(to: $0) } }
        claims = glides.moving(claims)
    }

    /// How many of the rows the in-flight drag came from are inside the window
    /// this frame will draw — the condition under which one leaves the drawing.
    ///
    /// Asked of ``ItemListHandler/visibleRange`` rather than the resolved
    /// window, because the answer feeds the row budget the window is computed
    /// from. The two agree except at the boundary, where being one row out
    /// costs one reserved line — a state the overflow machinery already
    /// expresses. Reading `rowIdentity` forces no row to render, and the walk
    /// covers a viewport's worth at most.
    private func sourceRowsOnScreen(
        _ source: RowSource<SelectionValue>,
        session: DragAndDropSession,
        handler: ItemListHandler<SelectionValue>
    ) -> Int {
        var count = 0
        for index in handler.visibleRange where index < source.count {
            if let identity = source.content(at: index).rowIdentity,
                session.isDragSource(within: identity)
            {
                count += 1
            }
        }
        return count
    }

    // It used to return `overflowing` as well. Commit f55a9f92 gave that answer its
    // one true home on the handler (`drawsScrollIndicators`, the conjunction with the
    // indicator style), which left the flag returned and read by nobody.
    /// Fetches (or creates) the persistent ``ItemListHandler``
    /// and syncs its per-frame inputs to match the current
    /// rows, selection bindings, focus state, and disabled
    /// state.
    ///
    /// Intentionally does NOT call
    /// ``ItemListHandler/ensureFocusedItemVisible()`` — wheel
    /// scrolling is independent of the focused row (matches
    /// Finder / Explorer / VS Code), and the focus-changing
    /// paths inside the handler already call it themselves.
    /// Also decides `showsScrollbar` — and, on the handler,
    /// `drawsScrollIndicators` — which it cannot be handed: both depend on
    /// ``ItemListHandler/dropSlotLines``, a question about the handler's own
    /// drag state. That ordering — box, row count, borrowed drop row, and only
    /// then "do the rows fit" — is the whole reason this returns more than the
    /// handler.
    /// Hands the handler what the rows reported as they rendered.
    private func applyRowReports(
        _ editRestrictions: RowEditRestrictions, source: RowSource<SelectionValue>,
        to handler: ItemListHandler<SelectionValue>
    ) {
        // The rows have rendered by now, so whatever the drawn ones refused is
        // known. Kept with what earlier frames' rows refused, by row id (owner
        // ruling O-04, 2026-11-21): the cursor row need not be on screen — the
        // wheel scrolls it away — and nor need the rows a bulk key takes.
        if handler.selectionAnchor == nil { handler.rowRefusalMemory.clearProbedClean() }
        handler.rowRefusalMemory.settle(
            count: source.count, reports: editRestrictions.reports, keyAt: source.refusalKey(at:),
            hasRendered: source.hasRendered)
        Self.publishRowRefusals(to: handler)
        // What the keys that act on rows no frame has drawn ask them by was
        // installed over this frame's rows before they drew
        // (``installRefusalProbe(_:source:to:)``).
        // The sections whose actions the pointer shows (owner ruling
        // B78-VISIBILITY), as the next pointer move finds them.
        handler.sectionActionSpans = editRestrictions.sectionActionSpans
        // The edges the swipe keys can reveal, as the rows on screen reported
        // them: the cursor row is one of them.
        handler.swipeEdges = editRestrictions.swipeEdges
        handler.swipeFullSwipe = editRestrictions.swipeFullSwipe
        handler.rowLinks = editRestrictions.rowLinks
        handler.rowControls = editRestrictions.rowControls
        if handler.sectionActionSpans.isEmpty { handler.hoveredSectionRow = nil }
        // The rows' own context menus and their pictures, which the cursor
        // row's Shift+F10 opens (``keyboardMenuOpener(_:context:)``).
        handler.rowMenus = editRestrictions.rowMenus
        handler.rowPictures = editRestrictions.rowPictures
    }

    // HUNT-TYPESELECT (2026-11-30): installed before type select moves the cursor.
    /// Installs what the keys that act on rows no frame has drawn ask them by,
    /// over this frame's rows: a probe that draws each as a measure for what it
    /// refuses. Weak on the handler, which holds it.
    ///
    /// Installed as the frame resolves its handler, before type select moves
    /// the cursor. Type select moves it inside
    /// the render, and where the selection follows the cursor the row it lands
    /// on is probed: with the probe the last frame left, that was the last
    /// frame's rows, measured in the last walk's context, under its
    /// volatile-read tracker while the render cache mirrored this walk's (a
    /// trap in a debug build's `measureChild`; sizes kept as safe that nothing
    /// tracked, in a release build). A key between frames probes with the
    /// probe the last frame installed, as it did, over the rows on screen.
    static func installRefusalProbe(
        _ editRestrictions: RowEditRestrictions, source: RowSource<SelectionValue>,
        to handler: ItemListHandler<SelectionValue>
    ) {
        handler.refusalProbe = { [weak handler, source, editRestrictions] rows, evenIfKept in
            guard let handler else { return }
            for row in rows where row < source.count {
                let key = source.refusalKey(at: row)
                if !evenIfKept, !source.hasRendered(row), handler.rowRefusalMemory.isKnown(key, at: row) { continue }
                source.probeRefusals(at: row)
                handler.rowRefusalMemory.learn(editRestrictions.refusals(ofRow: row), key: key, row: row)
            }
            handler.rowRefusalMemory.publish()
            Self.publishRowRefusals(to: handler)
        }
    }

    /// Hands the handler the refusals its memory keeps. Selection is the one
    /// `moveFocus(by:wrap:)` also consults (see `ItemListHandler.isLandable(_:)`),
    /// so a row that reported `.selectionDisabled()` is routed around once it
    /// has drawn — not only refused as a commit target.
    private static func publishRowRefusals(to handler: ItemListHandler<SelectionValue>) {
        let memory = handler.rowRefusalMemory
        handler.deleteDisabledRows = memory.deleteDisabled
        handler.moveDisabledRows = memory.moveDisabled
        handler.selectionDisabledRows = memory.selectionDisabled
    }

    /// The list's rows, extracted as `rowContext` draws them, with the row and
    /// header minimums and the separators they are drawn with — after the
    /// list has reserved its own place in the focus ring
    /// (``registerOwnFocusStop(stateStorage:context:)``).
    func extractRowsAfterOwnPlace(
        rowContext: RenderContext, editRestrictions: RowEditRestrictions, stateStorage: StateStorage,
        context: RenderContext
    ) -> RowSource<SelectionValue> {
        armSelectionGathering(context: context)
        if let (handler, focusID) = registerOwnFocusStop(stateStorage: stateStorage, context: context) {
            armSelectionCopy(handler: handler, context: context)
            editRestrictions.sectionsInUse = (
                cursorRow: FocusRegistration.isFocused(context: context, focusID: focusID)
                    ? handler.focusedIndex : nil,
                hoveredSectionRow: handler.hoveredSectionRow)
            tellRowsTheSwipeReveal(editRestrictions, handler: handler)
        }
        let source = extractRows(from: content, context: rowContext)
        tellLinks(whichRowsAreContent: source, in: editRestrictions)
        (source.minimumRowHeight, source.minimumHeaderHeight) =
            (context.environment.defaultMinListRowHeight, context.environment.defaultMinListHeaderHeight)
        source.separators = (
            context.environment.listSeparatorDefaults, editRestrictions,
            context.environment.listSeparatorsAreHairlines, context.environment.listSeparatorsShowByDefault)
        source.rowSpacing = context.environment.listRowSpacing ?? 0
        return source
    }

    /// What the wheel does over the list, at list row `row`: a sideways burst
    /// over a row with swipe actions reveals them (it scrolls nothing in a
    /// list); the rest scrolls the rows.
    static func wheel(
        _ handler: ItemListHandler<SelectionValue>, row: Int?, _ dispatcher: MouseEventDispatcher
    ) -> (MouseEvent) -> Bool {
        { handler.handleSwipeWheel($0, row: row, now: dispatcher.nowNanos()) || handler.handleWheelEvent($0) }
    }

    /// Tells the rows, before they render, which of them has its swipe actions
    /// revealed and at which edge, and which keys reveal an edge. A reveal is
    /// good only while the cursor stays on its row.
    func tellRowsTheSwipeReveal(_ restrictions: RowEditRestrictions, handler: ItemListHandler<SelectionValue>) {
        restrictions.swipeKeys = { [weak handler] in handler?.swipeEdge(for: $0) }
        guard let revealed = handler.revealedSwipe else {
            restrictions.swipeReveal = nil
            return
        }
        guard revealed.row == handler.focusedIndex else {
            handler.revealedSwipe = nil
            restrictions.swipeReveal = nil
            return
        }
        restrictions.swipeReveal = ListRowSwipeReveal(row: revealed.row, edge: revealed.edge) { [weak handler] in
            handler?.revealedSwipe = nil
        }
    }

    // Decisions B76: the list, not a fold, takes the initial focus.
    /// Reserves the list's own place in the focus ring before its rows are extracted, so it
    /// comes ahead of every control its section headers and eager rows draw as
    /// they are — a `Section(isExpanded:)` fold, a `.sectionActions` button —
    /// and the list, not a fold, takes the initial focus.
    ///
    /// The handler is the one ``resolvePopulatedHandler(source:persistedFocusID:stateStorage:context:contentHeight:)``
    /// goes on to configure, made here when it is new. A reservation
    /// (`FocusRegistration.reservePlace`) files it and nothing more — the
    /// registration `ItemListHandler.engageFocus` makes later in the frame fills
    /// the place, and does the rest — and holds the section's first focus for
    /// it, so a header's control drawn in between does not take it.
    ///
    /// - Returns: The handler and the list's focus id, or `nil` when measuring.
    private func registerOwnFocusStop(
        stateStorage: StateStorage, context: RenderContext
    ) -> (ItemListHandler<SelectionValue>, focusID: String)? {
        guard !context.isMeasuring else { return nil }
        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "list",
            propertyIndex: StateIndex.focusID
        )
        let canBeFocused = !isDisabled(in: context)
        let handler = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.handler),
            default: ItemListHandler<SelectionValue>(
                focusID: persistedFocusID, itemCount: 0, viewportHeight: 1, selectionMode: selectionMode,
                canBeFocused: canBeFocused)
        ).value
        handler.canBeFocused = canBeFocused
        FocusRegistration.reservePlace(context: context, handler: handler, focusID: persistedFocusID)
        return (handler, persistedFocusID)
    }

    /// Whether this frame's rows are laid out for a vertical scrollbar —
    /// asked before the rows are, which is before the list can know whether
    /// they overflow.
    ///
    /// The last frame's answer where there was one, which is this frame's but
    /// where the rows have just come to overflow or to fit; else the
    /// visibility's: a bar for `.visible`, none otherwise. No bar at all under
    /// the text indicators, nor drawn over the rows (`.overContent`, the list
    /// not holding the focus).
    ///
    /// The answer beside the rows (``ItemListHandler/showsScrollbarBesideContent``),
    /// not the one drawn: under `.overContent` the frame the focus arrives on
    /// moves the bar beside the rows, and the last frame, which drew it over
    /// them or not at all, reserved none. Predicted from that, the rows were
    /// laid out a frame late, at the whole width under the bar.
    func predictsScrollbar(stateStorage: StateStorage, context: RenderContext) -> Bool {
        let environment = context.environment
        guard environment.scrollIndicatorStyle == .scrollbar, !environment.scrollIndicatorsOverlayContent
        else { return false }
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.handler)
        let stored: StateBox<ItemListHandler<SelectionValue>>? = stateStorage.existingStorage(for: key)
        if let handler = stored?.value { return handler.showsScrollbarBesideContent }
        return environment.verticalScrollIndicatorVisibility == .visible
    }

    /// The cells a bar takes from the rows' width, past the one cell of
    /// trailing gutter it is drawn in: the spacing kept clear of it
    /// (`View.scrollbarSpacing(_:)`), and the rest of a bar wider than a cell
    /// (`View.scrollbarWidth(_:)`). None without a bar.
    static func cellsForBar(_ showsBar: Bool, in environment: EnvironmentValues) -> Int {
        guard showsBar else { return 0 }
        return environment.rowScrollbarSpacing(showsBar: true) + environment.scrollbarWidth - 1
    }

    /// Asks for the next frame when the rows were laid out for the wrong
    /// answer — for a bar the list then did not draw, or for none where it
    /// drew one — and so a spacing short or over (``predictsScrollbar(stateStorage:context:)``).
    ///
    /// The handler holds this frame's answer by then, so the next frame
    /// predicts it, and lays the rows out to it. It cannot flip back: rows
    /// laid out narrower are no shorter, so a list that overflowed at one
    /// width overflows at a narrower one.
    private func settleScrollbarPrediction(_ predicted: Bool, _ drawn: Bool, context: RenderContext) {
        guard predicted != drawn, !context.isMeasuring,
            Self.cellsForBar(true, in: context.environment) > 0
        else { return }
        context.requestWake(token: "list-scrollbar-\(context.identity.path)", afterSeconds: 0)
    }
}
