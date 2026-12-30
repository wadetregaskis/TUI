//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+PopulatedHandler.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

extension _ListCore {
    func resolvePopulatedHandler(
        source: RowSource<SelectionValue>,
        persistedFocusID: String,
        stateStorage: StateStorage,
        context: RenderContext,
        contentHeight: Int,
        pulled: ListPulledRows? = nil,
        editRestrictions: RowEditRestrictions? = nil
    ) -> (handler: ItemListHandler<SelectionValue>, showsScrollbar: Bool) {
        let handlerKey = StateStorage.StateKey(
            identity: context.identity, propertyIndex: StateIndex.handler)
        let handlerBox: StateBox<ItemListHandler<SelectionValue>> = stateStorage.storage(
            for: handlerKey,
            default: ItemListHandler(
                focusID: persistedFocusID,
                itemCount: source.count,
                // Provisional twice over: replaced below once the real overflow
                // answer exists, and again by the window walk. A freshly created
                // list has no drag hovering it, so this can never be the value
                // anything decides on.
                viewportHeight: contentHeight,
                selectionMode: selectionMode,
                canBeFocused: !isDisabled(in: context)
            )
        )
        let handler = handlerBox.value
        handler.itemCount = source.count
        handler.drawing = HandlerDrawing(context)
        // A drag from elsewhere draws its landing slot as an extra line —
        // nothing left this list to make room for it — so while one is hovering
        // the list has that much content more than it has rows.
        handler.dropSlotLines = borrowedDropLines(source, handler: handler, context: context)
        handler.syncReturningRows(with: context.environment.dragAndDropSession)
        // BEFORE the rows are composed: the slot's position is decided down
        // there, and under auto-scroll the answer it would otherwise use was
        // resolved against the previous frame's rows.
        handler.carryReorderTargetThroughAutoScroll()
        // The row the raise will settle on, raised before the walk below can
        // draw it at the prominence it is not drawn at (see
        // `raiseProvisionally`).
        raiseProvisionally(source: source, handler: handler, focusID: persistedFocusID, context: context)
        // A list only scrolls (and shows indicators) when its rows — plus that
        // borrowed line — don't all fit in the content area.
        let overflowing = rowsOverflow(
            source, targetContentHeight: contentHeight,
            plusLines: handler.dropSlotLines)
        // Which indicator this list draws, if any: a bar down the trailing
        // edge (the default), the "N more" text lines, or — when the visibility
        // says so — nothing at all. Decided before the offset-1 snap below,
        // which only saves an indicator line a bar doesn't have.
        // `.fitting(contentHeight:)`: below three lines the "N more" pair would
        // take the whole content area and the rows would be unreachable at any
        // offset. Applied HERE, at the one point the list resolves them, so
        // every consumer downstream — the window origin, the row budget, the
        // max offset, the overscroll settle, the composers — agrees.
        let indicators = Self.indicators(overflowing: overflowing, contentHeight: contentHeight, pulled: pulled, context)
        let showsScrollbar = indicators.bar
        handler.showsScrollbarBesideContent =
            pulled == nil && context.environment.verticalScrollIndicatorsBesideContent(overflowing: overflowing).bar
        // Clamp the offset against the largest possible visible-row
        // count (one indicator, at an end); the exact viewport is
        // finalised by `ScrollRowWindow` once the offset is known.
        let provisionalViewport =
            overflowing ? max(1, contentHeight - 1) : contentHeight
        handler.contentHeight = contentHeight
        // A scrollbar draws no "N more" indicator line, so the scroll-bound
        // arithmetic must not reserve one (else the bottom over-scrolls, leaving
        // a blank row-height remainder).
        handler.showsScrollbar = showsScrollbar
        // …and neither does a list whose indicators are hidden outright, which
        // is why this is the resolved answer rather than `!showsScrollbar`.
        //
        // AND neither does a list whose rows all fit: the property means "this
        // frame's render spends content lines on the indicators", and a list with
        // nothing hidden draws none. `.automatic` visibility already folds
        // `overflowing` in — `ScrollIndicatorVisibility.showsIndicator` returns it
        // — but `.visible` does not, so an app that asked for the indicators
        // outright had this reading true on a list that reserved nothing. `Table`
        // has always folded it in on both its paths; this is the line that makes
        // the two views mean the same thing by the same flag.
        // `.visible` asks for the affordance, not for a hint: both lines are drawn
        // even where the rows all fit, so the overflow test does not gate them.
        handler.alwaysReservesIndicatorLines =
            indicators.text && context.environment.alwaysShowsVerticalTextIndicators
        handler.drawsScrollIndicators =
            indicators.text && (overflowing || handler.alwaysReservesIndicatorLines)
        handler.viewportHeight = provisionalViewport
        handler.canBeFocused = !isDisabled(in: context)
        // Everything the handler's EVENTS will read out of the environment, in
        // one shared call — see `ItemListHandler.syncFrameInputs`, which exists
        // because this block used to be hand-copied here and in Table's two
        // composers, and a capture added to one of the three was silently dead
        // on the other two.
        //
        // `keyboardMoveIsLive: false` — a List's composer draws a drop slot, so
        // the faint copy at it is the preview. Stated rather than left to the
        // default, which is what makes this the same statement Table's two paths
        // make and therefore comparable with them.
        //
        // `rowHeight` — List rows can be any height (the renderer already windows
        // by real line heights), so the focus-reveal AND offset-clamp arithmetic
        // must accumulate the same heights; otherwise a Down past the fold leaves
        // the focused multi-line row off screen ("selection disappears") and the
        // tail rows are unreachable. Set before the clamp below, so this frame's
        // clamp uses this frame's rows. Lazy and memoised: only a viewport's
        // worth is ever queried, so single-line lists pay nothing new and
        // windowed lists stay O(visible).
        handler.syncFrameInputs(
            environment: context.environment,
            reorderFeedback: context.environment.rowReorderFeedback,
            keyboardMoveIsLive: false,
            rowHeight: { source.content(at: $0).buffer.height })
        // The header pinned over a row, and its height: what the reveal keeps the
        // cursor below (`ItemListHandler.pinnedSectionHeader`) — by the rule the
        // draw pins by, asked when the key arrives. Every frame, nil included —
        // the handler persists across a style change. Weak, as the handler holds
        // the closure. None over a pulled list's rows, which pin none.
        let pinStyle = context.environment.listStyle
        handler.pinnedSectionHeader =
            pulled == nil && Self.pinsSectionHeaders(pinStyle)
            ? { [weak handler] index in
                handler.flatMap { Self.pinnedHeader(over: index, source: source, handler: $0, style: pinStyle) }
            }
            : nil
        // §1.5: how far past its edges this view may be pushed, re-resolved
        // every frame (a `.viewport`-relative allowance moves with the
        // terminal) and pulling any existing excursion back inside it.
        handler.resolveOverscroll(context: context, contentHeight: contentHeight)
        Self.handOverRowAnswers(of: source, to: handler)
        // `ScrollViewProxy.scrollTo` reaches a list as it does a scroll view:
        // registered each render with the reader around it, and the request it
        // parks placed against this frame's rows before the offset settles.
        // Not a pulled list's: the scroll view around it finds the row, and
        // hands the list the seek with its request.
        if !context.isMeasuring, pulled == nil {
            context.environment.scrollToRegistry?.register(
                handler: handler, identity: context.identity, renderCache: context.renderCache)
            // A glide in flight, then the request, then a bound position —
            // each gliding when made inside an animation.
            handler.resolveScrollRequests(
                rowIndex: { source.index(of: $0) }, rowKey: { source.scrollKey(at: $0) },
                context: context)
        }
        // Clamp, snap off the resting duplicate, apply the anchor — one sequence,
        // shared with `Table`'s two paths, along with the render-pass guard that
        // has to wrap it. The id wiring above is here rather than below because
        // the anchor step reads the resolver; nothing in the clamp does. See
        // `settleScrollPosition`.
        handler.settleScrollPosition(
            measuring: context.isMeasuring, overflowing: overflowing,
            drawsTextIndicators: indicators.text,
            firstRowHeight: source.content(at: 0).buffer.height, viewportWidth: context.availableWidth)
        if let pulled { pulled.pin(handler) }
        handler.reportScrollPosition(rowID: { source.scrollID(at: $0) }, context: context)
        handler.adoptSelectionMode(selectionMode)
        handler.singleSelection = singleSelection
        handler.multiSelection = multiSelection
        // Once the binding and the rows' ids are this frame's, as `Table`'s.
        if !context.isMeasuring { handler.followWrittenSelection() }
        handler.compactColumnAdvance = context.environment.compactColumnAdvance
        handler.rowForwardAction = context.environment.listRowForwardAction
        // A hierarchical list's rows come from an `OutlineGroup`, which is what
        // knows how to open one — reached the same way `.onMove` / `.onDelete`
        // are, by asking the view the rows were extracted from, so through the
        // same `Group`s and `if`/`else`s the rows came through.
        // A section's outline is reached through the section's own rows'
        // content (``RowSource/sectionOutlines``).
        let outline = source.rowsContent as? any OutlineRowActivating ?? SectionOutlines.make(source.sectionOutlines)
        handler.outlineActivation = outline
        handler.takesReadlineArrows = !context.environment.keyboardReporting.disambiguatesKeys
        // Return ACTIVATES the focused row, and for a branch with no other
        // action the activation is to disclose it. An app's own primary action
        // (`contextMenu(forSelectionType:menu:primaryAction:)`) still wins —
        // Left / Right keep the tree reachable when it does. A leaf has nothing
        // to disclose, so Return chooses it, as it does a flat list's row.
        handler.primaryAction =
            RowContextMenuHost.activation(for: handler, selection: selectionMenu(context.environment))
            ?? outline.map { activating in
                { [weak handler] id in
                    if !activating.setRowExpanded(AnyHashable(id), to: nil, includingDescendants: false) {
                        handler?.chooseFocusedRow()
                    }
                }
            }
        handler.openContextMenu = keyboardMenuOpener(handler, context: context)
        wireRowEditing(handler: handler, source: source, undoManager: context.environment.undoManager)
        // A prefix typed since the last frame moves the cursor to the row it
        // names — once the rows' landing set is known, and before the window is
        // chosen, so the window follows it. Where the selection follows, the
        // row it lands on is asked what it refuses by this frame's probe.
        if let editRestrictions, !context.isMeasuring {
            Self.installRefusalProbe(editRestrictions, source: source, to: handler)
        }
        handler.resolvePendingTypeSelect(
            measuring: context.isMeasuring, columns: [""], rows: source.signature, context: context,
            reading: { row, _ in source.typeSelectContent(at: row).typeSelectReading },
            whole: { row, _ in source.typeSelectContent(at: row).typeSelectText })
        // Drawn over the rows for the pointer, the bar reserves nothing above:
        // only the drawing below learns of it.
        handler.resolveOverlaidIndicators(
            overflowing: overflowing && pulled == nil, contentHeight: contentHeight, environment: context.environment)
        return (handler, showsScrollbar)
    }

    /// The `.dropDestination(for:action:)` insertion action of the `ForEach`
    /// that is the rows' whole content, when every row is its — `nil`
    /// otherwise.
    ///
    /// The cast first: only a `ForEach` carries one, and asking the source's
    /// `allContent` of a mixed container's rows first would ask every row its
    /// type, a build per tagged looped row, for an answer the cast then throws
    /// away.
    ///
    /// The index it performs with is an offset into the loop's collection, as
    /// `.onDelete`'s and `.onMove`'s are, and the slot the list hands it is a
    /// row. They are one number where every element draws one row. Where an
    /// element draws several (``dropOwner(of:)``) the row was handed on as it
    /// was: two elements of two rows each gave 4 for a drop past the last row,
    /// and the `insert(contentsOf:at:)` the modifier is documented with
    /// trapped.
    static func dropInsertionAction(
        of source: RowSource<SelectionValue>
    ) -> (accepts: (Any) -> Bool, perform: (Int, [Any]) -> Void)? {
        guard let actions = source.rowsContent as? any DynamicViewContentActions,
            source.allContent,
            let insertion = actions.dropInsertionAction
        else { return nil }
        guard let owner = dropOwner(of: source) else { return insertion }
        return (
            accepts: insertion.accepts,
            perform: { slot, items in insertion.perform(owner.elementInsertionOffset(beforeRow: slot), items) }
        )
    }

    /// The record of the loop that is `source`'s whole content and takes drops
    /// between its rows, where its elements do not each draw one row: what
    /// turns the row a drop lands before into the element it lands before.
    /// `nil` where a row's number is its element's offset already.
    private static func dropOwner(of source: RowSource<SelectionValue>) -> ListRowEditOwner? {
        source.editOwners.first {
            !$0.isOneRowPerElement && $0.rows == 0..<source.count && $0.actions.dropInsertionAction != nil
        }
    }

    /// Hands `handler` this frame's row ids and the rows its cursor can land
    /// on, as `source` can answer them.
    private static func handOverRowAnswers(
        of source: RowSource<SelectionValue>, to handler: ItemListHandler<SelectionValue>
    ) {
        // Wire up id resolution + the selectable-index set. For an all-content
        // windowed list (the hot path) both are O(1): ids resolve lazily per
        // visible row through `idAt`, and an empty `selectableIndices` already
        // means "every row is selectable" (see ItemListHandler) — so we never
        // materialise a 50k-entry id array or a 50k-index Set per frame. The id
        // reads that remain are O(visible).
        //
        // Every other source hands both answers over UNSETTLED: the ids, and
        // where a key may land, are asked a row at a time through `idAt`, as
        // the windowed path's are, and the whole set only when select-all or
        // a direct read of either map wants it. That is a source with rows
        // that are not content — a section's header and footer name nothing,
        // nor does a row whose id the selection cannot hold — where the maps
        // held every row of every section, an array and a set of them made on
        // every pass; and one that does not yet know, with a flattened row
        // whose type is still to be asked (`EagerListRow`), where making them
        // would ask every looped row its loop's rule, a build per tagged row,
        // for the handful the frame draws.
        let idAt: (Int) -> SelectionValue? = { index in
            if case .content(let id) = source.type(at: index) { return id }
            return nil
        }
        switch source.allContentIfKnown {
        case true?:
            handler.idAt = idAt
            handler.answerRows(([], []))
        case false?, nil:
            handler.answerRowsWhenAsked(idAt: idAt) {
                source.allContent ? ([], []) : Self.rowAnswers(of: source)
            }
        }
        // What a list with no selection knows its rows by (`RowName`).
        handler.rowOwnIDAt = source.namesRowsByOwnID ? { source.ownID(at: $0) } : nil
    }

    /// Every row's id (`nil` for a row the selection cannot name) and the rows
    /// the cursor can land on — the handler's explicit maps, for a source whose
    /// rows are not all content, made when something reads them.
    private static func rowAnswers(
        of source: RowSource<SelectionValue>
    ) -> ItemListHandler<SelectionValue>.RowAnswers {
        var selectableIndices = Set<Int>()
        var itemIDs: [SelectionValue?] = []
        itemIDs.reserveCapacity(source.count)
        for index in 0..<source.count {
            if case .content(let id) = source.type(at: index) {
                itemIDs.append(id)
                selectableIndices.insert(index)
            } else {
                itemIDs.append(nil)
            }
        }
        return (itemIDs, selectableIndices)
    }

    /// Hands the handler this frame's row-mutation actions.
    ///
    /// An editable `ForEach` (`.onDelete`) makes the focused row deletable via
    /// the Delete / Backspace key; `.onMove` makes a row draggable to reorder.
    ///
    /// A delete belongs to the `ForEach` that produced the ROW — SwiftUI's rule
    /// — and the offsets it takes are indices into THAT `ForEach`'s collection,
    /// which inside a `Section` is not the row's number: the header and every
    /// earlier section's rows sit in between. ``RowSource/editOwners`` is that
    /// mapping, and the subtraction happens at the one moment an action is
    /// called.
    private func wireRowEditing(
        handler: ItemListHandler<SelectionValue>,
        source: RowSource<SelectionValue>,
        undoManager: UndoManager?
    ) {
        let editOwners = source.editOwners
        handler.deletableRowSpan = { row in
            guard let owner = editOwners.first(where: { $0.rows.contains(row) }),
                owner.actions.deleteAction != nil
            else { return nil }
            return owner.rows
        }
        handler.onDelete =
            editOwners.contains(where: { $0.actions.deleteAction != nil })
            ? { rows in
                // One row per press, and a span is one `ForEach`'s rows, so the
                // first row names whose collection this addresses; anything
                // outside that span would be an offset into the wrong array and
                // is dropped rather than translated.
                guard let first = rows.first,
                    let owner = editOwners.first(where: { $0.rows.contains(first) }),
                    let delete = owner.actions.deleteAction
                else { return }
                // By element: a row of a loop whose rows are several views each
                // deletes the element it draws, every one of its rows with it.
                RowEditUndo.withScope(manager: undoManager) {
                    delete(owner.elementOffsets(ofRows: rows))
                }
            } : nil
        handler.movableRowSpan = { row in
            guard let owner = editOwners.first(where: { $0.rows.contains(row) }),
                owner.actions.moveAction != nil
            else { return nil }
            return owner.rows
        }
        // An element of several rows moves as one: the handler picks all of
        // them up and lands them only between elements.
        handler.reorderGroupSpan =
            editOwners.contains(where: { !$0.isOneRowPerElement })
            ? { row in
                guard let owner = editOwners.first(where: { $0.rows.contains(row) }) else {
                    return row..<(row + 1)
                }
                return owner.rowsOfElement(drawnAt: row)
            } : nil
        // A drop from another view lands between two elements too, before the
        // one the pointer is on: the gap opens there, and the index the app is
        // given is that element's (``dropInsertionAction(of:)``).
        handler.externalDropSettles = Self.dropOwner(of: source).map { owner in
            { slot in owner.rows.contains(slot) ? owner.rowsOfElement(drawnAt: slot).lowerBound : slot }
        }
        handler.onMove =
            editOwners.contains(where: { $0.actions.moveAction != nil })
            ? { [weak handler] rows, destination in
                // The rows in hand are one `ForEach`'s — `heldRows(grabbing:)`
                // gathers only from the grabbed row's span — so the first names
                // whose collection this addresses.
                guard let first = rows.first,
                    let owner = editOwners.first(where: { $0.rows.contains(first) }),
                    let move = owner.actions.moveAction
                else { return }
                // `toOffset` is measured against the collection BEFORE the
                // move, so one past the last element is the legal "append"
                // answer and anything beyond it is not: `reorderInsertionOffset`
                // answers with the list's row count when a slot runs off the
                // end, which for a section is well past its own last element.
                // By element: the rows in hand are whole elements, and the slot
                // is between two (`ItemListHandler.reorderGroupSpan`).
                RowEditUndo.withScope(manager: undoManager, liveDragMark: handler?.activeLiveReorderUndoMark) {
                    move(owner.elementOffsets(ofRows: rows), owner.elementInsertionOffset(beforeRow: destination))
                }
            } : nil
    }

    // Decisions A45 (pinned headers); SCROLL-FIT P6b (a pulled list's).
    /// `rows`, with the header of the section the window opens in ahead of them
    /// where it pins over their top. The composers draw it
    /// first and take the lines it drew from the top of the rows below
    /// (``PinnedHeaderCover``), so it is paired with a range like any row, its
    /// payloads land where it is drawn, and the lines it covers stop being the
    /// covered row's to click. Where it pins is ``pinnedHeader(over:source:handler:style:)``'s
    /// to say, which the reveal asks too.
    ///
    /// A pulled list's window opens where its band does, not at its own top,
    /// and the header pinned to the scroll view is pinned chrome's: the header
    /// its band placed (``PulledListHeader``), drawn ahead of the rows covering
    /// none of them (`WindowOrigin.headerAbove`), for the scroll view to pin,
    /// or none.
    func pinningSectionHeader(
        over rows: [(index: Int, row: SelectableListRow<SelectionValue>)], source: RowSource<SelectionValue>,
        origin: Int, handler: ItemListHandler<SelectionValue>, style: any ListStyle, pulled: ListPulledRows?
    ) -> [(index: Int, row: SelectableListRow<SelectionValue>)] {
        if let pulled {
            guard let header = pulled.variable?.pinnedHeader else { return rows }
            return [(index: header.index, row: source.row(at: header.index))] + rows
        }
        guard let header = Self.pinnedHeader(over: origin, source: source, handler: handler, style: style)
        else { return rows }
        return [(index: header.index, row: source.row(at: header.index))] + rows
    }

    // Decisions A45: pinned section headers.
    /// The header pinned over the rows when the window opens at `origin`, and
    /// its height in lines — what the draw puts ahead of the
    /// window and what the keyboard reveal keeps the cursor below, one rule for
    /// both. `nil` where none pins:
    ///
    /// - under `.sidebar` (``pinsSectionHeaders(_:)``);
    /// - during a reorder HOLD, whose slot-aware clip owns the lines — a hold,
    ///   not a press: every press on a row of a reorderable list arms a
    ///   reorder that stays inactive until the pointer moves, and unpinning on
    ///   that unpinned the header for every click;
    /// - where the header would take every line the rows get, leaving nothing
    ///   of them — the cursor's row included — to see.
    static func pinnedHeader(
        over origin: Int, source: RowSource<SelectionValue>, handler: ItemListHandler<SelectionValue>,
        style: any ListStyle
    ) -> (index: Int, height: Int)? {
        guard pinsSectionHeaders(style), handler.reorder?.active != true,
            let header = source.pinnedHeader(over: origin)
        else { return nil }
        let height = source.content(at: header).buffer.height
        return height < handler.rowLineBudget ? (header, height) : nil
    }
}
