//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+Mouse.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

extension _ListCore {
    // MARK: - Mouse handler wiring

    /// Registers the list's container-wide mouse handler and
    /// emits its hit-test region (inserted at the front of the
    /// regions array so interactive children inside rows still
    /// win their clicks — this region is the fallback).
    ///
    /// - Returns: whether it registered anything — see
    ///   ``attachRowPayloads(to:context:state:topInset:mergesHitRegions:)``,
    ///   which carries the ROWS' own regions up and needs to know.
    func attachMouseHandlers(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        state: PopulatedRenderState,
        topInset: Int,
        rowsHeight: Int
    ) -> Bool {
        guard !isDisabled(in: context), !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        else { return false }
        let focusManager = context.environment.focusManager
        // `topInset` is the buffer row of content line 0 — border, borderless
        // title and top padding, settled once in `renderToBuffer`. The captured
        // row y-ranges are already relative to the content (they include the
        // scroll-indicator's own row when present), so this inset is the entire
        // translation needed. (Hardcoding `1` here once shifted every borderless
        // click up a row — clicking row 2 selected row 1 — and leaving out a
        // borderless title shifted every titled one down a row.)

        publishRowBands(state: state)

        // The scrollbar's own handler goes in first so the container's later
        // insert(at: 0) pushes it to a higher index — hit-tested ahead of the
        // container (reverse iteration) for its single column. The bar's metrics
        // are in lines while its offset is in rows, so dragging is exact for
        // uniform 1-line rows and proportional for taller rows (arrows/track stay
        // exact). Its own repeat token lets it auto-repeat independently.
        let showsBorder = context.environment.listStyle.showsBorder
        if let barColumn = state.scrollbarColumn, state.scrollbarHeight > 0 {
            // A bordered list's bar sits against the right border: widen the
            // bar's region over that border column too — a click there is
            // almost certainly aimed at the bar, not at "select whatever row
            // shares this y" (the handler only reads y, so the extra column
            // costs nothing).
            ScrollbarRenderer.attach(
                ScrollbarPlacement(
                    .vertical, x: barColumn, y: topInset, length: state.scrollbarHeight,
                    thickness: context.environment.scrollbarWidth + (showsBorder ? 1 : 0), hitOrder: .behind),
                to: &buffer, scrolling: state.handler, focusing: state.focusID,
                repeatToken: "list-scrollbar-repeat-\(context.identity.path)",
                reportingChangesTo: { [handler = state.handler] in handler.drawnPosition }, context: context)
        }

        // Selection needs a click on the CONTENT columns: the border is
        // chrome, and a click there (however row-aligned its y) must not
        // select — see the x-guard in the handler. Clamped: a degenerate
        // (sub-2-column) list still yields a valid, empty range.
        let borderInset = showsBorder ? 1 : 0
        let contentColumns = borderInset..<max(borderInset, buffer.width - borderInset)
        // The wheel scrolls a list that does not hold the focus, and nothing
        // about that is a `@State` write: reported, or the row around it is
        // served unscrolled.
        let mouseHandlerID = mouseDispatcher.register(
            in: context, reportingChangesTo: { [handler = state.handler] in handler.drawnPosition },
            containerMouseHandler(
                state: state,
                context: context,
                focusManager: focusManager,
                dispatcher: mouseDispatcher,
                topInset: topInset,
                // Where a row's own content starts: past the border, the style's
                // leading padding, and `renderPlainLine`'s 1-cell gutter — the
                // same column the row's hit regions are translated by. A
                // `.cursor` drag measures its grab point from here, so the row
                // rides the cursor on the exact cell that was pressed.
                rowContentLeft: borderInset + context.environment.listStyle.rowPadding.leading + 1,
                contentColumns: contentColumns
            )
        )
        // Inside an enabled `textSelection(_:)`, a press on a row's text is the
        // text's (`PressRole.rows`). Filed only where one is in force: around
        // the list, or inside its rows — `Text(name).textSelection(.enabled)`,
        // whose scope its row filed while the rows were drawn above, and
        // whose environment never reaches the list. Which scope a press is
        // under is the dispatcher's to decide; a list in an app with no
        // enabled scope pays one read.
        if context.environment.textSelectionAllowed == true || mouseDispatcher.hasEnabledSelectionScope {
            mouseDispatcher.filePressRole(
                .rows(
                    rowArea: { [handler = state.handler] localY in
                        handler.contentRowLines(atContentY: localY - topInset).map {
                            (contentColumns, ($0.lowerBound + topInset)..<($0.upperBound + topInset))
                        }
                    }),
                for: mouseHandlerID, in: context)
        }
        observeSectionHover(over: &buffer, handler: state.handler, dispatcher: mouseDispatcher, topInset: topInset, context: context)
        // The rows are a landing place for drags from elsewhere. It borrows the
        // container's region: same rectangle, and the drop target only needs
        // the geometry — clicks still go to the container's own closure.
        registerRowTargets(
            zoneID: mouseHandlerID, state: state, context: context,
            topInset: topInset, linesBelowRows: buffer.height - topInset - rowsHeight,
            contentColumns: contentColumns, insertion: state.dropInsertion)
        // Insert at index 0 so any interactive child inside a
        // row (Button, TextField, Stepper) still wins the
        // dispatcher's reverse-iteration match. This region is
        // the fallback — it fires only when nothing more
        // specific matched.
        // The list's focusID rides on this region: it is how an enclosing
        // ScrollView locates the focused list to scroll it into view
        // (`snapViewportToFocusedControl` scans regions by focusID).
        buffer.hitTestRegions.insert(
            HitTestRegion(
                offsetX: 0,
                offsetY: 0,
                width: buffer.width,
                height: buffer.height,
                handlerID: mouseHandlerID,
                focusID: state.focusID
            ),
            at: 0
        )
        followPointerWithCursor(
            for: mouseHandlerID, handler: state.handler, dispatcher: mouseDispatcher,
            rowAt: Self.rowLookup(state.visibleRowYRanges, topInset: topInset, contentColumns: contentColumns),
            context: context)

        // A one-row region at the keyboard cursor's on-screen line, stamped
        // with the SAME focusID and inserted ahead of the container region:
        // `snapViewportToFocusedControl` takes the FIRST region matching the
        // focused ID, so an enclosing ScrollView follows the cursor row — not
        // the list's top — as the selection moves through a list taller than
        // the outer viewport, and its indicator-aware fire condition keeps
        // the row from resting hidden under "▲ N more above". At index 0 the
        // dispatcher's reverse iteration never routes a click here before the
        // container region, so reusing its handler is inert.
        if let (position, _) = zip(state.visibleRowYRanges, state.visibleRows)
            .first(where: { $0.1.index == state.handler.focusedIndex })
        {
            buffer.hitTestRegions.insert(
                HitTestRegion(
                    offsetX: 0,
                    offsetY: topInset + position.yStart,
                    width: buffer.width,
                    height: max(1, position.height),
                    handlerID: mouseHandlerID,
                    focusID: state.focusID
                ),
                at: 0
            )
        }

        return true
    }

    /// While the focus follows the pointer, the list's cursor row follows it
    /// too: a move onto another cell of a content row, with the list holding
    /// the focus after it, puts the cursor on that row
    /// (``ItemListHandler/followPointer(toRow:drawing:)``). A section's header
    /// or footer is no content row, and moves nothing.
    ///
    /// Only a move of the pointer counts — the dispatcher offers nothing when
    /// the rows move under a pointer at rest, as the wheel moves them — so the
    /// keys and the wheel keep the cursor until the pointer moves again.
    private func followPointerWithCursor(
        for id: HitTestRegion.HandlerID, handler: ItemListHandler<SelectionValue>, dispatcher: MouseEventDispatcher,
        rowAt: @escaping (_ x: Int, _ y: Int) -> (rowIndex: Int, type: ListRowType<SelectionValue>)?,
        context: RenderContext
    ) {
        guard context.environment.focusFollowsPointer == true else { return }
        let drawing = HandlerDrawing(context)
        dispatcher.filePointerFocusFollower(for: id, in: context) { [handler] event in
            handler.followPointer(toRow: Self.contentRow(rowAt(event.x, event.y)), drawing: drawing)
        }
    }

    // Owner's ruling B78-VISIBILITY: section actions shown under the pointer.
    /// A hover observer over the list, where a section has actions: they are
    /// drawn while the pointer is over their section, as macOS shows them. A move asks for a frame only when
    /// it crosses into another section. An observer, not an ordinary region,
    /// so the clicks and the wheel still reach the list and the rows beneath
    /// it (`MouseEventDispatcher.registerHoverObserver(in:_:)`). A list with
    /// no section actions registers nothing, and asks for no motion.
    private func observeSectionHover(
        over buffer: inout FrameBuffer, handler: ItemListHandler<SelectionValue>,
        dispatcher: MouseEventDispatcher, topInset: Int, context: RenderContext
    ) {
        guard !handler.sectionActionSpans.isEmpty else { return }
        dispatcher.requestFeature(.motion, in: context)
        let drawing = HandlerDrawing(context)
        let observerID = dispatcher.registerHoverObserver(in: context) { [handler] event in
            let line: Int?
            switch event.phase {
            case .entered, .moved: line = event.y - topInset
            case .exited: line = nil
            default: return false
            }
            guard handler.hoverSections(atContentY: line) else { return false }
            drawing.changed()
            return true
        }
        buffer.hitTestRegions.append(
            HitTestRegion(offsetX: 0, offsetY: 0, width: buffer.width, height: buffer.height, handlerID: observerID))
    }

    // The 11.3% of a `megalist` frame was blamed leaf-by-leaf on 2026-09-22.
    /// One walk over the drawn rows, carrying up everything a row's own buffer
    /// owes the list: its hit-test regions, its overlay layers, its opacity
    /// regions.
    ///
    /// Three walks until now, one per payload — each re-reading the list style
    /// out of the environment, re-deriving the same content column, and
    /// re-copying the same row out of the same two arrays. On a `megalist`
    /// frame, whose plain `Text` rows have none of the three, they were 11.3%
    /// of the frame between them to walk 36
    /// rows three times and find nothing each time. The per-payload bodies
    /// below are unchanged and still carry their own reasoning; only the walk
    /// is shared.
    ///
    /// Order survives the merge exactly, because the three payloads append to
    /// three DIFFERENT arrays: interleaving them cannot change the order within
    /// any one of them. The hit regions' relationship to the container's
    /// `insert(at: 0)` is unchanged too — that insert has already happened, in
    /// ``attachMouseHandlers``, before this is called.
    ///
    /// - Parameter mergesHitRegions: whether ``attachMouseHandlers`` registered
    ///   anything this frame. It declines for a disabled list, a measure pass
    ///   and a frame with no mouse dispatcher, and a row's regions would then
    ///   name a handler that does not exist. Compositing is not click handling
    ///   though — `List { row.sheet(…) }.disabled(true)` must still show its
    ///   sheet — so the other two payloads run regardless, which is why this is
    ///   a parameter rather than another guard.
    func attachRowPayloads(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        state: PopulatedRenderState,
        topInset: Int,
        mergesHitRegions: Bool
    ) {
        guard !context.isMeasuring else { return }
        let style = context.environment.listStyle
        // Border column (when drawn) + the leading space `renderPlainLine`
        // prefixes to every row line.
        let rowContentX = (style.showsBorder ? 1 : 0) + style.rowPadding.leading + 1
        let bounds = (width: buffer.width, height: buffer.height)
        // By index rather than `zip`, which pairs the same two arrays: the zip
        // iterator is generic over a tuple element and was instantiating type
        // metadata on every step (1.5% of the frame, in a walk that mostly
        // finds nothing to do). `min` is what zip's own truncation did.
        let paired = min(state.visibleRowYRanges.count, state.visibleRows.count)
        for index in 0..<paired {
            let position = state.visibleRowYRanges[index]
            let visible = state.visibleRows[index]
            // Line granularity: the top row's first `clip` lines are scrolled
            // off above the viewport, so its row-local coordinates shift up
            // by that much. Every other row has no clip. Measured from the
            // RESOLVED origin — the same one the rows were drawn from.
            let clip =
                (visible.index == state.origin.offset ? state.origin.topClip : 0)
                + position.linesCutAbove

            // Rows render into standalone (per-frame memoised) buffers, so their
            // own hit-test regions — per-row `.onMouseEvent`, Buttons and other
            // interactive children — must be carried into the list's buffer
            // explicitly, translated to each row's on-screen position. Without
            // this merge the container fallback is the ONLY region that ever
            // sees a click, and the "children win" contract is vacuously false.
            // Rows re-render every frame (the row memo lives on the per-frame
            // RowSource), so the handler ids are current. Appended after the
            // container's insert(at: 0) — higher indices, which the dispatcher's
            // reverse iteration matches first.
            //
            // A list that registered nothing still merges its rows' geometry
            // markers and text frames: they name no handler, and a disabled
            // row is still drawn where it is (`HitTestRegion.geometryMarker(_:)`,
            // `HitTestRegion.HandlerID.textFrame`). And their cut texts, which
            // can be read there too (`HitTestRegion.cutText`).
            if !visible.row.buffer.hitTestRegions.isEmpty {
                for region in visible.row.buffer.hitTestRegions
                where mergesHitRegions || region.isGeometryMarker || region.isTextFrame || region.isCutText {
                    // Rows can be partially visible — the top row clipped above
                    // (line granularity), the last row clipped below: intersect
                    // each region with the row-local window of lines actually
                    // shown, [clip, clip + position.height).
                    //
                    // Through the SHARED trim, because a clip is not merely an
                    // absence: `clipped(toColumns:rows:)` RECORDS the lines it cut
                    // away in `topClip`, and the dispatcher measures a handler's
                    // local coordinates from `localOriginY` — the region's top
                    // moved back up past the cut. Rebuilt by hand here, every
                    // merged region claimed `topClip: 0`, so a click inside a
                    // control spanning a clipped top row arrived short by the clip:
                    // on a 5-line row scrolled 3 lines up, a click on its last
                    // visible line reached the control as its line 1 instead of its
                    // line 4. `leftClip` and the reveal outsets went the same way,
                    // for the same reason — the plain initializer takes neither.
                    //
                    // Only the Y axis is trimmed: the column range spans the region
                    // and so cuts nothing. A row's HORIZONTAL clip is applied to its
                    // drawing (`fitted`), and whether the regions should follow it
                    // is a separate question this merge has never answered.
                    //
                    // Clip THEN shift: a translation records nothing, so the two
                    // orders agree on both clips — see `HitTestRegion.shifted(byX:y:)`.
                    let columns = region.offsetX..<(region.offsetX + region.width)
                    let visibleLines = clip..<(clip + position.height)
                    guard let trimmed = region.clipped(toColumns: columns, rows: visibleLines)
                    else { continue }
                    buffer.hitTestRegions.append(
                        trimmed.shifted(byX: rowContentX, y: topInset + position.yStart - clip))
                }
            }

            for layer in visible.row.buffer.shiftedOverlays(
                byX: rowContentX, y: topInset + position.yStart - clip)
            {
                // `centered` as well as `isOpaque`, though today every centred
                // layer is a modal and so opaque: a centred layer's offset is a
                // post-centre delta rather than a position, so clipping one
                // against these bounds would be arithmetic on the wrong number.
                guard !layer.isOpaque, !layer.centered else {
                    buffer.overlays.append(layer)
                    continue
                }
                // What a placement drew past its region (`OverlayLayer.isOverflow`:
                // a view a guide put outside its frame, a transition's overshoot)
                // stays inside the list's border, which it would otherwise
                // overwrite: the list keeps its content inside its box, as a
                // scroll view does, and draws a row's overflow over the rows
                // beside it within that box, as it always has.
                if layer.isOverflow {
                    let border = style.showsBorder ? 1 : 0
                    if let kept = layer.cropped(
                        x: border, y: border, width: bounds.width - 2 * border, height: bounds.height - 2 * border)
                    {
                        buffer.overlays.append(kept)
                    }
                } else if let clipped = layer.clipped(toWidth: bounds.width, height: bounds.height) {
                    buffer.overlays.append(clipped)
                }
            }

            /// The shared trim, so this is not a third spelling of it: the rows the
            /// window kept of this row, and the columns the row has. (The ScrollView
            /// copy was the one that drifted, clipping rows and letting columns run
            /// past the scrollbar.)
            func attach(_ region: OpacityRegion) {
                guard
                    let clipped = region.clipped(
                        toColumns: 0..<state.rowContentWidth,
                        rows: clip..<(clip + position.height))
                else { return }
                buffer.opacityRegions.append(
                    clipped.shifted(byX: rowContentX, y: topInset + position.yStart - clip))
            }
            // The row's content's regions, or what the row said its content owes in
            // their place: its own, then what its dropped runs left behind — and only
            // then, because the resolver takes a cell's LAYER from the first region
            // over it, so an `.opacity(_:)` inside the row must already be down (§69.4).
            for region in state.contentClaims[visible.index] ?? visible.row.buffer.opacityRegions {
                attach(region)
            }
        }
        // The rows after the paired ones were rendered but drew nothing (see
        // `putDrawnRowsFirst(_:pairedWith:)`). NOT skipped with the rest of their
        // payload: an anchored layer has no line left to hang from, but a centred
        // one never needed one, and dropping it would leave its dialog holding the
        // keyboard unseen. Empty unless the frame dropped a row it had rendered.
        for visible in state.visibleRows.dropFirst(state.visibleRowYRanges.count) {
            for layer in visible.row.buffer.overlays where layer.centered {
                buffer.overlays.append(layer)
            }
        }
    }

    /// Rewrites the visible rows for an in-flight `.dimmed` / `.cursor` reorder.
    ///
    /// The dragged row LEAVES its place: the list closes up behind it and a slot
    /// opens where it would land, holding a faint copy of it under `.dimmed` and
    /// nothing at all under `.cursor`. So the list keeps its length, and what is
    /// on screen is exactly the order a drop would produce — the preview IS the
    /// result, rather than the result plus a leftover.
    ///
    /// What "no slot" means differs by mode, and that is what the two guards
    /// below say. `.dimmed` draws the row only at the slot, so with nowhere to
    /// drop it there is nothing to draw and the list is left untouched.
    /// `.cursor` has the row on the pointer for the whole drag, so it must be
    /// out of the list for the whole drag too — drawn in both places at once it
    /// would read as a duplicate — and the missing gap is what says releasing
    /// here would put it back.
    ///
    /// The slot is typed as a footer, not as content: it carries no id, so
    /// selection ignores it, and it is not a row the keyboard cursor can sit on.
    /// It IS a drop target though — `publishRowBands` gives it a `dropIndex` —
    /// because after every step of the drag the pointer is resting on it.
    func decorateForReorder(
        _ visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        handler: ItemListHandler<SelectionValue>,
        context: RenderContext,
        palette: any Palette
    ) -> [(index: Int, row: SelectableListRow<SelectionValue>)] {
        // The overwhelmingly common frame has nothing in hand and no external
        // drag hovering: the decoration is the identity, and building the
        // by-index dictionary plus the drawn-rows walk just to reproduce the
        // input was ~11% of a plain List frame's render (session-list.trace,
        // 2026-07-31). Bail before any of it.
        guard !handler.reorderRemovedRows.isEmpty || handler.externalDropSlot != nil else {
            return visibleRows
        }
        // EVERY row in hand, stacked: they land as one block, so the slot is
        // one gap the size of all of them. Showing only the grabbed row made a
        // multi-row drag look like the rest had been deleted. A drag from
        // elsewhere has none of ours in hand, and its slot is as tall as what it
        // carries (``ItemListHandler/externalDropSlotLines``).
        let byIndex = Dictionary(
            visibleRows.map { ($0.index, $0.row) }, uniquingKeysWith: { first, _ in first })
        let held = handler.reorderRemovedRows.compactMap { index in
            byIndex[index].map { (index: index, buffer: $0.buffer) }
        }
        // Within a block, the row the cursor is on stays at full strength while
        // its travelling companions go faint — otherwise the slot's pulse is on
        // every one of them and marks none. See `reorderPrimaryHeldRow`; `nil`
        // for one row and for every mouse drag, which keep the old rendering.
        let primary = handler.reorderPrimaryHeldRow
        var body: FrameBuffer
        switch handler.effectiveReorderFeedback {
        case .dimmed:
            body =
                stacked(held.map { $0.index == primary ? $0.buffer : dimmed($0.buffer) })
                ?? blankRow(like: nil)
        case .cursor, .live: body = blankRow(like: stacked(held.map(\.buffer)))
        }
        // Held rows that have scrolled out of the window were never rendered,
        // so there is no buffer to show for them — but the slot must still be
        // the size of the whole block (the drop moves ALL of it; a Table
        // renders its lines straight from `data` and never has this gap, a
        // List row is an arbitrary view that only exists rendered inside the
        // window). Pad with one blank line per unseen row — their true height
        // is unknowable unrendered, and single-line is the overwhelming case.
        let removedCount = handler.reorderRemovedRows.count
        let slotLines = removedCount > 0 ? removedCount : handler.externalDropSlotLines
        if body.height < slotLines {
            let width = max(1, body.width)
            // The pad goes BELOW the rows that were rendered, so their claims still
            // name their own cells and come across unchanged.
            let claims = body.opacityRegions
            body = FrameBuffer(
                lines: body.lines
                    + Array(
                        repeating: String.spaces(width),
                        count: slotLines - body.height))
            body.opacityRegions = claims
        }
        // A keyboard move has no pointer to say where the row is, so the slot
        // says it: the row you are steering is emphasised, not a gap. Carried as
        // a background the ROW renderer paints — baked into the buffer it began
        // one cell late, because the selection gutter is added around the
        // buffer, leaving the slot's first cell at the terminal default.
        let heldBackground = heldSlotBackground(
            handler: handler, context: context, palette: palette)
        // Which rows to draw, and where the slot goes among them, is the shared
        // arithmetic — `Table` asks the same question of the same handler.
        return handler.reorderDrawnRows(
            visibleRows.map(\.index), excluding: carriedRows(visibleRows, context: context)
        ).compactMap { drawn in
            switch drawn {
            case .row(let index):
                return byIndex[index].map { (index: index, row: $0) }
            case .slot:
                var slot = SelectableListRow<SelectionValue>(type: .footer, buffer: body)
                slot.backgroundOverride = heldBackground
                return (Self.reorderSlotRowIndex, slot)
            }
        }
    }

    /// The visible rows a `.draggable` drag took out of THIS list: the one it
    /// started in and the rest of a selection it carries. None when the drag
    /// started anywhere else.
    ///
    /// Such a row is in the user's hand: `DraggableModifier` already renders it
    /// blank, because a view that is floating at the cursor must not also be
    /// sitting in place. That is right for a chip in a plain container, and one
    /// line too many in a list that is ALSO opening a landing slot for the same
    /// drag — the blank and the gap are both "where the row would go". So the
    /// rows are dropped from the drawing entirely and the slot is the only gap,
    /// exactly as `.onMove`'s own reorder has always drawn it.
    ///
    /// Matched by IDENTITY rather than by the rendered path: the drag names the
    /// `.draggable` view, which lives INSIDE the row, so the row is an ancestor
    /// of it — and comparing path strings by prefix would let row 1 answer for
    /// row 11.
    private func carriedRows(
        _ visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        context: RenderContext
    ) -> IndexSet {
        guard let session = context.environment.dragAndDropSession else { return IndexSet() }
        var carried = IndexSet()
        for entry in visibleRows {
            if let identity = entry.row.rowIdentity, session.isDragSource(within: identity) {
                carried.insert(entry.index)
            }
        }
        return carried
    }

    /// The colour that marks the slot as the row you are steering — the same
    /// pulse a focused, selected row uses, so "in hand" reads as emphasis
    /// rather than as a hole in the list. Only for a keyboard move: a mouse
    /// drag has the pointer itself to say where the row is.
    private func heldSlotBackground(
        handler: ItemListHandler<SelectionValue>, context: RenderContext, palette: any Palette
    ) -> RowBackground {
        guard handler.isKeyboardMove else { return .none }
        // Literally the same pulse, from the same place: the sentence above is
        // a claim the code now cannot break.
        return .focusedSelection(in: context, palette: palette)
    }

    /// The same buffer with every line drawn faint — `.dimmed`'s preview of the
    /// row, shown at the slot it would land in.
    ///
    /// Persistent, not a bare wrapper: a row of several styled runs carries a
    /// reset per run, and each one would otherwise end the dim early.
    /// What the rows are told about being a list's: each written only where it
    /// changes.
    func describeRows(in environment: inout EnvironmentValues, isSidebar: Bool) {
        // A sidebar list draws its rows' label icons in the list item tint
        // (`SidebarListStyle`). So a list nested in a sidebar's row does not
        // pass the sidebar on to its own rows.
        if environment.isSidebarListRow != isSidebar {
            environment.isSidebarListRow = isSidebar
        }
        // A `LabeledContent` in a row spreads across it, as SwiftUI's does in a
        // list of any style: the label leading, a fixed value trailing.
        if environment.labeledContentPlacement != .listRow {
            environment.labeledContentPlacement = .listRow
        }
        Self.claimRowText(in: &environment)
    }

    /// Claims the rows' text for `.control(.list)`: a `.style(.control(.list))
    /// { … }` entry names the text of the list's rows, as `.control(.toggle)`
    /// names a toggle's label — unless the list sits inside a control that has
    /// claimed its text already (a `Picker`), whose kind it keeps. For the hug
    /// measure too, so a cascaded `textCase` is measured as it is drawn.
    static func claimRowText(in environment: inout EnvironmentValues) {
        if environment.controlKind == nil { environment.controlKind = .list }
    }

    /// Tells the rows whether this list hugs them
    /// (``EnvironmentValues/listRowsHug``) — a list nested in a hugging list's
    /// row fills, and says so — written only where it changes.
    static func tellRows(hugging hugs: Bool, in environment: inout EnvironmentValues) {
        if environment.listRowsHug != hugs { environment.listRowsHug = hugs }
    }

    private func dimmed(_ buffer: FrameBuffer) -> FrameBuffer {
        var faint = FrameBuffer(lines: buffer.lines.map { ANSIRenderer.applyPersistentDim($0) })
        // The claims come too, and nothing else does. The dim moves no cell, so a
        // claim still names the cells it named; dropped, a translucent row showed at
        // its opaque spelling for as long as it was held (§52). NOT the runs:
        // replaying the undimmed frames would un-dim the copy on the first tick. Nor
        // the hit regions, which would make a row in hand clickable, nor the
        // overlays, whose drawing the dim never reached.
        faint.opacityRegions = buffer.opacityRegions
        // What the runs said about ALPHA does come, as regions, after the claims. The
        // runs are the only statement a several-alpha border makes about its cells
        // (§69.3), so leaving them behind whole drew a held row's border at full
        // strength for as long as it was held (§69.4).
        faint.opacityRegions += buffer.animatedCells.flatMap(\.alphaLeftBehind)
        return faint
    }

    /// The rows in hand as one buffer, in data order — what travels together,
    /// and so what the slot has to make room for. `nil` for no rows at all (an
    /// external drag hovering, which has no rows of ours to show).
    private func stacked(_ buffers: [FrameBuffer]) -> FrameBuffer? {
        guard !buffers.isEmpty else { return nil }
        var block = FrameBuffer(lines: buffers.flatMap(\.lines))
        // Each row's claims, moved down past the rows stacked above it — and only
        // its claims, for `dimmed(_:)`'s reasons. The row the cursor is on is not
        // dimmed, so this is the only place its claims survive. Asked per row:
        // nearly every row is opaque and has none.
        var top = 0
        for buffer in buffers {
            if !buffer.opacityRegions.isEmpty {
                block.opacityRegions += buffer.opacityRegions.map { $0.shifted(byX: 0, y: top) }
            }
            // And, after them, what its runs said about alpha — for `dimmed(_:)`'s
            // reasons. A dimmed buffer has no runs left, so nothing is counted twice.
            if !buffer.animatedCells.isEmpty {
                block.opacityRegions += buffer.animatedCells.flatMap(\.alphaLeftBehind)
                    .map { $0.shifted(byX: 0, y: top) }
            }
            top += buffer.lines.count
        }
        return block
    }

    /// A gap the size of the dragged rows — `.cursor`'s "they land here".
    private func blankRow(like buffer: FrameBuffer?) -> FrameBuffer {
        let height = max(1, buffer?.height ?? 1)
        let width = max(1, buffer?.width ?? 1)
        return FrameBuffer(
            lines: Array(repeating: String.spaces(width), count: height))
    }

    /// Hands this frame's row geometry to the handler for the reorder drag to
    /// hit-test against.
    ///
    /// It has to come from the handler rather than the mouse closure's captured
    /// copy: a ``RowReorderFeedback/live`` drag reorders the rows underneath the
    /// cursor, so press-frame bands would describe an order that no longer
    /// exists (and a wheel tick can scroll them out from under any mode).
    private func publishRowBands(state: PopulatedRenderState) {
        typealias Handler = ItemListHandler<SelectionValue>
        state.handler.publishRowBands(state.visibleRowYRanges.map { range in
            let entry: Handler.DrawnBand.Content
            if case .content = range.type {
                entry = .row(range.rowIndex)
            } else if range.rowIndex == Self.reorderSlotRowIndex {
                entry = .slot
            } else {
                entry = .chrome(rowIndex: range.rowIndex)
            }
            return Handler.DrawnBand(entry: entry, yStart: range.yStart, height: range.height)
        })
    }

    /// The sentinel row index the reorder drop slot is decorated with — it has
    /// no data behind it, so it cannot carry a real offset. Shared with `Table`.
    static var reorderSlotRowIndex: Int {
        ItemListHandler<SelectionValue>.reorderSlotRowIndex
    }

    /// Registers everything this frame's rows can receive: a reorder of their
    /// own, and a drop from elsewhere.
    ///
    /// Both borrow the container's region — same rectangle, and both only need
    /// the geometry; clicks still go to the container's own closure. Neither is
    /// conditional on `isScrollEnabled` (the auto-scroll zone is): a drop is not
    /// a scroll, and a list that did not register is one a gesture cannot land
    /// in.
    ///
    /// The drop destination reports WHERE — the
    /// `ForEach.dropDestination(for:action:)` half of the drag-and-drop story.
    /// While a compatible drag hovers, the pointer's row becomes a landing slot
    /// (the same gap a `.cursor` reorder opens, drawn by the same code). On
    /// release the app is told the index it was pointing at.
    private func registerRowTargets(
        zoneID: HitTestRegion.HandlerID,
        state: PopulatedRenderState,
        context: RenderContext,
        topInset: Int,
        linesBelowRows: Int,
        contentColumns: Range<Int>,
        insertion: (accepts: (Any) -> Bool, perform: (Int, [Any]) -> Void)?
    ) {
        let handler = state.handler
        // A drag hovering near an edge scrolls the rows to reveal an off-screen
        // drop target. Auto-scroll IS a scroll, so `.scrollDisabled` withholds
        // this one — unlike the two registrations below it.
        if context.environment.isScrollEnabled {
            context.environment.dragAndDropSession?.registerAutoScrollZone(
                DragAndDropSession.AutoScrollZone(
                    handlerID: zoneID, vertical: handler, horizontal: nil,
                    delayNanos: context.environment.dragAutoScrollDelay.clampedNanoseconds,
                    // A title sits above the rows, and a footer (with its
                    // separator) below them — chrome the rows never occupy. Left
                    // in, they eat the hot margin at that edge: a footered list
                    // only scrolled downward once the cursor was over the footer,
                    // the same defect a Table's header caused at the top.
                    //
                    // The footer's lines as the box holds them, not a rule and
                    // one line: a footer that wraps, or a column of two views,
                    // is taller, and counted as two lines it put the last row
                    // outside the margin again. All that is under the rows but
                    // the border, which a list with no footer keeps in its
                    // margin too.
                    topInset: title != nil ? 1 : 0,
                    bottomInset: footer != nil
                        ? max(0, linesBelowRows - (context.environment.listStyle.showsBorder ? 1 : 0)) : 0,
                    shiftStep: context.environment.shiftStepMultiplier),
                in: context)
        }
        if handler.onMove != nil {
            context.environment.dragAndDropSession?.registerReorderHost(
                DragAndDropSession.ReorderHost(
                    focusID: state.focusID, handlerID: zoneID, topInset: topInset,
                    contentColumns: contentColumns, handler: handler),
                in: context)
        }
        guard let insertion, let session = context.environment.dragAndDropSession else {
            handler.externalDropSlot = nil
            return
        }
        // The gap is drawn from the handler's slot, which the drag moves from
        // outside this render: every move of it is reported, or the row around
        // a list that does not hold the focus is served with no gap in it.
        let drawing = HandlerDrawing(context)
        let slot = { handler.externalDropSlot }
        session.registerTarget(
            DragAndDropSession.Target(
                handlerID: zoneID,
                accepts: insertion.accepts,
                perform: { payload, _ in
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
                    // BEFORE; past the last row it appends. Through the handler
                    // so the line is remembered — an auto-scroll tick has to ask
                    // the same question again with no pointer event to go on.
                    drawing.reportingChanges(to: slot) {
                        handler.hoverExternalDrop(atContentY: y - topInset)
                    }
                },
                landingPosition: slot,
                identity: context.identity),
            in: context)
    }
    /// What a click on a row DOES: activate it, disclose it, or select it.
    ///
    /// Extracted from the mouse closure because the closure had grown past what
    /// the lint budget allows — and because the three-way choice reads better with
    /// a name than as the tail of a gesture state machine.
    ///
    /// - Parameters:
    ///   - handler: The list's handler.
    ///   - rowIndex: The row the click landed on.
    ///   - id: That row's selection id.
    ///   - event: The release event, for its click count and modifiers.
    ///   - dispatcher: The mouse dispatcher, to spend a completed multi-click.
    ///   - primaryAction: The app's primary action, if it has one — not the
    ///     outline's disclosure, which a double-click does not perform.
    ///   - clickDiscloses: Whether this list has no selection binding, so a plain
    ///     click has nothing to select and an outline row can disclose instead.
    private static func resolveRowClick(
        handler: ItemListHandler<SelectionValue>,
        rowIndex: Int,
        id: SelectionValue,
        event: MouseEvent,
        dispatcher: MouseEventDispatcher,
        primaryAction: ((SelectionValue) -> Void)?,
        clickDiscloses: Bool
    ) {
        // A double-click fires the row's activation ("open"); a single click
        // selects with macOS semantics (plain = sole selection, shift = range,
        // ctrl/option = toggle).
        let continuesMultiClick = handler.completesMultiClick(on: rowIndex, clickCount: event.clickCount)
        if continuesMultiClick, let primaryAction {
            handler.activateByMultiClick(at: rowIndex, id: id, dispatcher: dispatcher, action: primaryAction)
            return
        }
        // No selection to make, so a single click on an outline row does what the
        // row's only other verb is: open or close it. A leaf answers `false`, and
        // the click is a flat list's row's: it follows the leaf's link, which
        // the row draws as its label (owner ruling OUTLINE-LINKFACE (a),
        // 2026-12-01). Before, a leaf's click was spent on focus alone.
        //
        // A child view with a click handler of its own still wins — its hit region
        // is registered inside the row and is found first — so a row carrying a
        // Button behaves as it always did. That is why this is on the LIST's
        // fall-through handler rather than on the row.
        if clickDiscloses, let outline = handler.outlineActivation {
            handler.focusedIndex = rowIndex
            if outline.setRowExpanded(AnyHashable(id), to: nil, includingDescendants: false) { return }
        }
        handler.handleClickSelection(at: rowIndex, event: event, continuesMultiClick: continuesMultiClick)
    }

    /// The row at a cell (content columns only), from the press-frame bands.
    ///
    /// Those are exact for the CLICK path — a press and its release describe
    /// one unchanging layout — and it is the only path that needs a row's type,
    /// and so its selection id. The reorder path deliberately reads the
    /// handler's freshly published bands instead: `.live` feedback moves the
    /// rows out from under this captured copy as the drag goes.
    private static func rowLookup(
        _ rowRanges: [VisibleRowRange], topInset: Int, contentColumns: Range<Int>
    ) -> (_ x: Int, _ y: Int) -> (rowIndex: Int, type: ListRowType<SelectionValue>)? {
        { x, y in
            let yInLines = y - topInset
            guard contentColumns.contains(x),
                let hit = rowRanges.first(where: {
                    yInLines >= $0.yStart && yInLines < $0.yStart + $0.height
                })
            else { return nil }
            return (hit.rowIndex, hit.type)
        }
    }

    /// The CONTENT row of a hit, for the selection menu: a section header or
    /// footer is the list's empty space.
    private static func contentRow(
        _ hit: (rowIndex: Int, type: ListRowType<SelectionValue>)?
    ) -> Int? {
        guard let hit, case .content = hit.type else { return nil }
        return hit.rowIndex
    }

    // Census D-13: a block of rows held a line high.
    /// The line of row `rowIndex` that a press at `lineY` (a line of the
    /// list's content) holds the row by: the press's offset into the row's
    /// band, kept to the row's content lines. A row's separator is its last
    /// line, and the floating copy carries no rule, so a press on the rule
    /// holds the row by its last line of content. Measured past it, a block of
    /// several rows — whose preview is tall enough for the point to stay in
    /// it — hung a line high.
    private static func grabLine(
        of rowIndex: Int, pressedAt lineY: Int, in handler: ItemListHandler<SelectionValue>,
        rows: [(index: Int, row: SelectableListRow<SelectionValue>)]
    ) -> Int {
        let band = handler.visibleRowBands.first { $0.rowIndex == rowIndex }
        let contentLines = rows.first { $0.index == rowIndex }?.row.content.bufferWithoutSeparator.height
        return min(max(0, lineY - (band?.yStart ?? 0)), max(1, contentLines ?? .max) - 1)
    }

    /// Starts the floating picture of the rows a `.cursor` drag carries on its
    /// first movement, or advances it on every movement after that.
    private static func floatCarriedRows(
        of current: any RowReorderHosting, wasActive: Bool, session dragSession: DragAndDropSession?,
        rows capturedRows: [(index: Int, row: SelectableListRow<SelectionValue>)], grab: RowReorderGrabPoint
    ) {
        let floating = current.reorderFloatingRows
        guard let dragSession, !floating.isEmpty else { return }
        // Without their separators' lines: a floating copy has no
        // row below it to be separated from.
        let carried = floating.compactMap { index in
            capturedRows.first { $0.index == index }?.row.content.bufferWithoutSeparator
        }
        if !wasActive, !carried.isEmpty {
            // Hand the rows' own buffers to the session, which
            // floats them at the cursor above everything else —
            // what they draw, their fades included: the lines
            // alone lifted a faded label at full strength (§106).
            // Their hit regions go — a copy of a row riding the
            // pointer must not also be clickable — and so do their
            // layers and runs, which a floating copy does not
            // replay; what a run said about alpha stays behind
            // (§69.4).
            var preview = carried.reduce(into: FrameBuffer()) { $0.appendVertically($1) }
            preview.opacityRegions += preview.animatedCells.flatMap(\.alphaLeftBehind)
            preview.animatedCells = []
            preview.overlays = []
            preview.hitTestRegions = []
            // The whole block travels, so the grab point moves
            // down it by however much of the block was above the
            // row the pointer took hold of — otherwise a block
            // grabbed by its last row hangs from its first.
            let above = current.reorderHeldRowsAboveGrab.reduce(0) { sum, index in
                sum + (capturedRows.first { $0.index == index }?.row.content.bufferWithoutSeparator.height ?? 1)
            }
            // `begin` trims the preview's padding and clamps
            // the grab point into what survives, so a press
            // past the end of a short row still anchors the
            // floating copy under the pointer.
            dragSession.begin(
                payload: RowReorderPayload(), preview: preview,
                grabX: grab.x, grabY: grab.y + above, allowedOperations: [.move])
        } else {
            // …and advance it on every later movement. `begin`
            // samples the cursor once; only `dragMoved` tracks
            // it, and a reorder drag reaches this closure rather
            // than the `.draggable` modifier that normally calls
            // it — which is why the row once sat at the position
            // the drag began for the whole gesture.
            dragSession.dragMoved()
        }
    }

    /// Builds the closure that the container-wide hit-test
    /// region invokes. Routes wheel to the handler's scroll
    /// position (never the selection), left-release to row hit-
    /// testing + focus, and rejects everything else.
    private func containerMouseHandler(
        state: PopulatedRenderState,
        context: RenderContext,
        focusManager: FocusManager?,
        dispatcher: MouseEventDispatcher,
        topInset: Int,
        rowContentLeft: Int,
        contentColumns: Range<Int>
    ) -> @MainActor (MouseEvent) -> Bool {
        let captureHandler = state.handler
        let captureFocusID = state.focusID
        let rowRanges = state.visibleRowYRanges
        let dragSession = context.environment.dragAndDropSession
        // The app's primary action alone: a double-click does not disclose an
        // outline row the way Return does.
        let capturedPrimaryAction = RowContextMenuHost.activation(
            for: captureHandler, selection: selectionMenu(context.environment))
        // The selection menu, when there is one — `nil` leaves a secondary
        // click to the rows and to whatever is around the list. A press that
        // opens it takes the focus for the list.
        let menu = pointerMenu(
            handler: captureHandler, context: context, dispatcher: dispatcher,
            contentColumns: contentColumns, opened: { focusManager?.focus(id: captureFocusID) })
        // A list with no selection binding has nothing for a row click to do, and
        // an outline row is the one case where there IS something: disclose it.
        // Captured rather than asked of the handler inside the closure, because
        // "does this list select" is a property of the VIEW and does not change
        // between the press and the release.
        let clickDiscloses = singleSelection == nil && multiSelection == nil
        let capturedRows = state.visibleRows
        // Where inside the grabbed row the press landed — the cell a `.cursor`
        // drag keeps under the pointer. Held in the closure because the closure
        // IS the gesture: the dispatcher captures it at press and routes the
        // whole drag back here, however many renders intervene.
        let grab = RowReorderGrabPoint()
        let rowAt = Self.rowLookup(rowRanges, topInset: topInset, contentColumns: contentColumns)
        return { event in
            // Wheel scrolling moves the viewport, NEVER the selection — same
            // model as Finder / Explorer / VS Code; arrow keys handle
            // selection — through the shared ScrollableOffsetState helper so
            // the math lives in one place. A secondary click opens the
            // selection menu: on the content row under it, or on none for the
            // list's empty space and its section headers (the border is
            // neither). The rest of the gesture is the menu's.
            let spent = RowContextMenuHost.preflight(
                event, wheel: Self.wheel(captureHandler, row: Self.contentRow(rowAt(event.x, event.y)), dispatcher),
                menu: menu, row: { Self.contentRow(rowAt(event.x, event.y)) })
            if let spent { return spent }

            if event.button == .left {
                /// The drag's position in the handler's content-line space, or
                /// `nil` once the cursor leaves the rows, in either axis. The
                /// session path asks the same two questions of the same shared
                /// rule, having localised the cursor itself.
                var dragContentY: Int? {
                    captureHandler.rowSpaceContentY(
                        x: event.x, y: event.y, contentColumns: contentColumns,
                        topInset: topInset)
                }

                switch event.phase {
                case .pressed:
                    // Pick up the row for a possible reorder (only when the
                    // ForEach is reorderable). Claim the press either way so the
                    // matching drag / release routes back here.
                    RowReorderGesture.pressed(
                        handler: captureHandler, focusID: captureFocusID, session: dragSession,
                        focusManager: focusManager, grab: grab, grabX: max(0, event.x - rowContentLeft),
                        reorderableRow: {
                            guard let hit = rowAt(event.x, event.y), case .content = hit.type else { return nil }
                            return hit.rowIndex
                        },
                        grabLine: {
                            Self.grabLine(of: $0, pressedAt: event.y - topInset, in: captureHandler, rows: capturedRows)
                        })
                    return true

                case .dragged:
                    // What a reorder looks like is the feedback mode's business
                    // — and `.cursor`'s business reaches outside the list: its
                    // row is carried on the pointer, above every other view,
                    // which only the drag session can draw.
                    RowReorderGesture.dragged(
                        handler: captureHandler, session: dragSession, dispatcher: dispatcher,
                        contentY: { dragContentY },
                        float: { current, wasActive in
                            Self.floatCarriedRows(
                                of: current, wasActive: wasActive, session: dragSession, rows: capturedRows, grab: grab)
                        })
                    return true

                case .released:
                    if RowReorderGesture.released(
                        handler: captureHandler, focusID: captureFocusID, session: dragSession,
                        focusManager: focusManager, contentY: { dragContentY })
                    {
                        return true
                    }

                    // Not a reorder — the original click / selection path.
                    // Translate event.y → row index by walking the captured
                    // y-ranges. Clicks on a row's CONTENT columns select it and
                    // focus the list; clicks on chrome — the border columns,
                    // empty area — just focus (the border shares a y with some
                    // row, but nobody clicking a frame means "select that row").
                    if let hit = rowAt(event.x, event.y), case .content(let id) = hit.type {
                        Self.resolveRowClick(
                            handler: captureHandler, rowIndex: hit.rowIndex, id: id,
                            event: event, dispatcher: dispatcher,
                            primaryAction: capturedPrimaryAction,
                            clickDiscloses: clickDiscloses)
                    }
                    focusManager?.focus(id: captureFocusID)
                    return true

                default:
                    return false
                }
            }
            return false
        }
    }
}
