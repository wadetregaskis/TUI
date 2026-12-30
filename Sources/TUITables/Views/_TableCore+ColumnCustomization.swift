//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+ColumnCustomization.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Column customization

    /// The column menu's state, at this table's identity.
    private func columnMenuBox(_ context: RenderContext) -> StateBox<RowMenuState>? {
        RowContextMenuHost.stateBox(context, propertyIndex: StateIndex.columnMenu)
    }

    /// Opens the column menu at a header press, on the column pressed — `nil`
    /// for a press on no column — anchored at the press.
    func columnMenuOpener(
        context: RenderContext, dispatcher: MouseEventDispatcher
    ) -> ((String?, Int, Int) -> Void)? {
        guard let box = columnMenuBox(context) else { return nil }
        let onOpen = context.environment.menuOpenAction
        return { id, x, y in
            RowContextMenuHost.openByPointer(
                box, target: id.map { .row(AnyHashable($0)) } ?? .selection([]), x: x, y: y,
                dispatcher: dispatcher, onOpen: onOpen)
        }
    }

    /// The column the keyboard has picked (``ItemListHandler/columnFocus``),
    /// by its place among the shown columns, or `nil` when none is.
    func pickedColumn(_ handler: ItemListHandler<Value.ID>) -> Int? {
        handler.columnFocus.flatMap { key in columns.firstIndex { $0.columnKey == key } }
    }

    // Decisions B-D4T-7. The 3.1% measured in lane LISTSPERF.
    /// What the column keys reach (``TableColumnEditing``) — `nil` for a table
    /// with no header; one that lists no column for a table with no column a
    /// user may do anything to. Without a customisation binding the keys pick
    /// a column and resize it, and move nothing, as the pointer resizes there;
    /// Return opens the menu only on a table that adds items to it
    /// (``addsMenuItems(_:)``), whose menu then holds those alone.
    ///
    /// Made on every pass of every table with a header, and asked only when a
    /// column key arrives, so it works nothing out ahead: its closures hold
    /// this pass's columns, and find the column a key names when it is
    /// pressed. Worked out as it was made — the keys listed, the columns
    /// filed by key — it was 3.1% of a frame of the `table` scenario, which
    /// has no binding and no key pressed.
    func columnEditing(
        _ handler: ItemListHandler<Value.ID>, context: RenderContext
    ) -> TableColumnEditing? {
        guard headerLines(context.environment) > 0 else { return nil }
        // A customisation's keys where a shown column is identified, or none
        // is shown and one that is identified could be: the column key then
        // opens the menu that shows it (`openMenuOnNoColumn`).
        guard let binding = columnCustomization,
            allColumns.contains(where: { $0.customizationID != nil })
                || (allColumns.isEmpty && declaredColumns.contains { $0.customizationID != nil })
        else {
            return resizingColumnEditing(handler, context: context)
        }
        // Each key asks the customization as it stands, not this frame's
        // columns: a key earlier in the same batch may have moved, resized or
        // hidden one (see ``liveHeaderColumns(_:)``). Two `>` in one batch
        // cancelled out, and `++` grew a column by one.
        let declaredColumns = declaredColumns
        let addsItems = addsMenuItems(context.environment)
        let box = columnMenuBox(context)
        let onOpen = context.environment.menuOpenAction
        // A compact table's keys pick among the columns it kept
        // (``compactlyFitted(_:)``): the customization still shows those that
        // gave way, and a key that picked one moved or widened a column no one
        // could see.
        let kept = compactlyKeptColumnKeys
        func shown() -> [_TableColumnSpec<Value>] {
            Self.shownColumns(of: binding.wrappedValue, declared: declaredColumns, kept: kept)
        }
        // With every column hidden there is none to pick, and the column key
        // opens the menu itself, under the header line, for one to be shown
        // again: the keyboard's twin of a secondary click on that line.
        var editing = makeColumnEditing(
            binding: binding, shown: shown, addsItems: addsItems, handler: handler, box: box, onOpen: onOpen)
        editing.openMenuOnNoColumn = {
            guard let box, Self.hidesEveryColumn(binding.wrappedValue, declared: declaredColumns) else { return false }
            RowContextMenuHost.openByKeyboard(box, target: .selection([]), onOpen: onOpen)
            return true
        }
        return editing
    }

    /// ``columnEditing(_:context:)``'s record for a table with a
    /// customisation: its keys, over the columns `shown` lists when asked.
    private func makeColumnEditing(
        binding: Binding<TableColumnCustomization<Value>>, shown: @escaping () -> [_TableColumnSpec<Value>],
        addsItems: Bool, handler: ItemListHandler<Value.ID>, box: StateBox<RowMenuState>?, onOpen: MenuOpenAction?
    ) -> TableColumnEditing {
        let declaredColumns = declaredColumns
        return TableColumnEditing(
            // What the keys pick: the identified columns, those without an
            // identifier that may be resized (decisions B-D4T-7), and every
            // column where the table adds items to its header menu.
            // Each key once: a group's columns share an identifier, and are
            // picked, moved and resized as one.
            currentColumns: {
                Self.eachOnce(shown().filter { $0.customizationID != nil || $0.isResizable || addsItems }.map(\.columnKey))
            },
            move: { id, delta in
                let ids = Self.eachOnce(shown().compactMap(\.customizationID))
                guard let position = ids.firstIndex(of: id), ids.indices.contains(position + delta),
                    declaredColumns.first(where: { $0.customizationID == id })?.allows(.reorder) == true,
                    declaredColumns.first(where: { $0.customizationID == ids[position + delta] })?
                        .allows(.reorder) == true
                else { return }
                binding.wrappedValue.move(
                    id, toPlaceOf: ids[position + delta], declared: declaredColumns.compactMap(\.customizationID))
            },
            resize: { [weak handler] id, delta in
                guard let handler else { return }
                if let kept = declaredColumns.first(where: {
                    $0.customizationID == nil && $0.isResizable && $0.columnKey == id
                }) {
                    Self.resizeKeptWidth(of: kept, by: delta, in: handler)
                    return
                }
                // A width the user set is the width drawn; any other, the last
                // frame's.
                guard let bounds = declaredColumns.first(where: { $0.customizationID == id })?
                    .resizeBounds(upTo: max(1, handler.headerColumnsWidest))
                else { return }
                let current =
                    binding.wrappedValue[width: id]
                    ?? handler.headerColumns.first(where: { $0.id == id })?.x.count
                    ?? bounds.lowerBound
                // The width drawn is one within the bounds, whatever was saved.
                let held = min(bounds.upperBound, max(bounds.lowerBound, current))
                binding.wrappedValue[width: id] = min(bounds.upperBound, max(bounds.lowerBound, held + delta))
            },
            openMenu: { id in
                guard let box else { return }
                RowContextMenuHost.openByKeyboard(box, target: .row(AnyHashable(id)), onOpen: onOpen)
            },
            menuIsOpen: { box?.value.menu.isOpen ?? false })
    }

    /// `keys` without those that come again, in the order each first comes.
    private static func eachOnce(_ keys: [String]) -> [String] {
        var seen: Set<String> = []
        return keys.filter { seen.insert($0).inserted }
    }

    /// The column keys of a table with no customisation binding: every shown
    /// column a user may resize, by its key, resized into the table's own
    /// state; nothing moves, and the menu opens only where the table adds items
    /// to it (``addsMenuItems(_:)``), on every column then. Lists no
    /// column when none may be resized and there is no menu.
    private func resizingColumnEditing(
        _ handler: ItemListHandler<Value.ID>, context: RenderContext
    ) -> TableColumnEditing {
        let columns = allColumns
        let box = addsMenuItems(context.environment) ? columnMenuBox(context) : nil
        let onOpen = context.environment.menuOpenAction
        return TableColumnEditing(
            currentColumns: { (box == nil ? columns.filter(\.isResizable) : columns).map(\.columnKey) },
            move: { _, _ in },
            resize: { [weak handler] key, delta in
                guard let handler, let column = columns.first(where: { $0.isResizable && $0.columnKey == key })
                else { return }
                Self.resizeKeptWidth(of: column, by: delta, in: handler)
            },
            openMenu: { id in
                guard let box else { return }
                RowContextMenuHost.openByKeyboard(box, target: .row(AnyHashable(id)), onOpen: onOpen)
            },
            menuIsOpen: { box?.value.menu.isOpen ?? false })
    }

    /// Resizes `column`, whose width the table keeps rather than a
    /// customisation (``ItemListHandler/transientColumnWidths``), by `delta`
    /// cells within its bounds: from the width a user gave it, else the one
    /// the last frame drew.
    private static func resizeKeptWidth(
        of column: _TableColumnSpec<Value>, by delta: Int, in handler: ItemListHandler<Value.ID>
    ) {
        let key = column.columnKey
        guard let bounds = column.resizeBounds(upTo: max(1, handler.headerColumnsWidest)) else { return }
        let current =
            handler.transientColumnWidths[key]
            ?? handler.headerColumns.first(where: { $0.declaration == column.declarationIndex })?.x.count
            ?? bounds.lowerBound
        handler.transientColumnWidths[key] = min(bounds.upperBound, max(bounds.lowerBound, current + delta))
    }

    /// Draws the open column menu over the table — anchored at the press, or
    /// under the picked column's header when the keyboard opened it — or tears
    /// down the section a closed one left.
    func presentColumnMenu(
        over buffer: inout FrameBuffer, state: PopulatedRenderState, context: RenderContext
    ) {
        guard !context.isMeasuring else { return }
        let copies = copies(context.environment)
        // One name to open and to close it by: a section closed by another stays.
        let sectionID = "tablecolumns-\(context.identity.path)"
        guard columnCustomization != nil || addsMenuItems(context.environment), let box = columnMenuBox(context)
        else {
            RowContextMenuHost.tearDownExisting(
                context, propertyIndex: StateIndex.columnMenu, sectionID: sectionID)
            return
        }
        let target: String? =
            if case .row(let id) = box.value.target { id.base as? String } else { nil }
        let headerY = borderWidth(context.environment)
        let anchor = target
            .flatMap { id in
                state.handler.headerColumns.first { $0.id == id }
                    ?? allColumns.first { $0.columnKey == id }.flatMap { column in
                        state.handler.headerColumns.first { $0.declaration == column.declarationIndex }
                    }
            }
            .map { (x: $0.x.lowerBound, y: headerY, height: 1) }
            // Opened on no column by the column key, in a table showing none:
            // under the start of its header line.
            ?? (box.value.menu.isOpen && customizationHidesEveryColumn
                ? (x: borderWidth(context.environment) + Self.containerPadding.leading, y: headerY, height: 1) : nil)
        RowContextMenuHost.present(
            items: AnyView(
                columnMenu(
                    on: target, binding: columnCustomization,
                    added: appColumnMenu(context.environment)?
                        .items(for: [], column: columnIdentifier(ofKey: target), context: context),
                    copy: copies ? copyMenuItems(rows: selectedRows(state.handler), context: context) : nil,
                    context: context)),
            over: &buffer, stateBox: box,
            sectionID: sectionID, keyboardAnchor: anchor, context: context)
    }

    /// The column menu, as macOS draws a table's (measured on macOS 15.8):
    /// "Hide" for the column it was opened on, then every column in the order
    /// shown, marked when it is visible — a column with no identifier, or one
    /// whose visibility may not change, listed but disabled. The last column
    /// shown cannot be hidden. (A table can still come to show none, when the
    /// app stops declaring the last one shown: its header line then takes the
    /// secondary click, and the column key, and this menu lists every column:
    /// `attachEmptyHeaderMenu(to:y:context:mouseDispatcher:)`.) The app's items for the column, `added`, stand
    /// between Hide and the columns; Copy and Copy As follow, where `copy` gives
    /// them. A table with no customisation binding lists those two alone. Where the app's items replace the list
    /// (`tableColumnMenu(forSelectionType:replacesColumnList:menu:)`) the columns are left out, unless none is shown,
    /// when the list is the way to get one back.
    ///
    /// Each column is named as `context` reads its title, the header's own
    /// reading (``titleRead(of:in:token:measuring:)``), under a wake token of
    /// the menu's: the header's is the header's.
    func columnMenu(
        on target: String?, binding: Binding<TableColumnCustomization<Value>>?, added: AnyView?,
        copy: _TableCopyMenuItems?, context: RenderContext
    ) -> _TableColumnMenu {
        guard let binding else { return _TableColumnMenu(hide: nil, added: added, entries: [], copy: copy) }
        func title(_ column: _TableColumnSpec<Value>) -> String {
            Self.titleRead(
                of: column, in: context,
                token: "table-column-menu-\(context.identity.path)-\(column.declarationIndex)", measuring: false)
                ?? column.title
        }
        // Every column the table shows, on screen or not: in a table scrolled
        // sideways ``columns`` is the window's alone, and the columns past it
        // were listed as hidden — choosing one "showed" it, a no-op — with
        // Hide and every toggle off once the window held one column.
        let shown = Set((uncompactedColumns ?? allColumns).map(\.declarationIndex))
        // Every declared column, in the order shown: the customization with
        // every identified column made visible lays them out.
        var everything = binding.wrappedValue
        for id in declaredColumns.compactMap(\.customizationID) { everything[visibility: id] = .visible }
        let ordered = everything.shownColumns(declaredColumns)
        // Hiding by an identifier hides every column that has it.
        func canHide(_ column: _TableColumnSpec<Value>) -> Bool {
            declaredColumns.contains {
                shown.contains($0.declarationIndex) && $0.customizationID != column.customizationID
            }
        }
        let isReplaced = added != nil && !shown.isEmpty && appColumnMenu(context.environment)?.replacesColumnList == true
        let entries = (isReplaced ? [] : ordered).map { column -> _TableColumnMenu.Entry in
            let isShown = shown.contains(column.declarationIndex)
            let toggles = column.allows(.visibility) && (!isShown || canHide(column))
            let id = column.customizationID
            return _TableColumnMenu.Entry(
                title: title(column), isShown: isShown,
                toggle: toggles
                    ? { id.map { binding.wrappedValue[visibility: $0] = isShown ? .hidden : .visible } }
                    : nil)
        }
        let hideFormat = LocalizationService.shared.frameworkReading(
            LocalizationKey.Label.hideColumn.rawValue, in: context.environment.stringLanguage
        ).text
        let hide = target.flatMap { id in declaredColumns.first { $0.customizationID == id } }.map { column in
            _TableColumnMenu.Hide(
                title: hideFormat.replacingOccurrences(of: "%@", with: title(column)),
                action: column.allows(.visibility) && canHide(column) && shown.contains(column.declarationIndex)
                    ? { binding.wrappedValue[visibility: column.customizationID ?? ""] = .hidden } : nil)
        }
        return _TableColumnMenu(hide: hide, added: added, entries: entries, copy: copy)
    }

    func attachMouseHandlers(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        state: PopulatedRenderState,
        scopesBefore: Int
    ) {
        // The Copy key, whatever the mouse: here, before the row drags below
        // offer a draggable row's Copy, since the key asks the latest
        // registration first, and that one is the cursor row's own.
        registerCopyKey(state: state, context: context)
        attachColumnHelp(to: &buffer, state: state, context: context)
        fileCutTexts(in: &buffer, state: state, context: context)
        guard !isDisabled(in: context), !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        else { return }
        let focusManager = context.environment.focusManager
        // The table's interior: past the top border (when the style draws one)
        // and the column header (when it is drawn) — nothing else sits between
        // it and the content.
        //
        // THIS is the origin the drag geometry works in, matching `_ListCore`'s
        // `topInset`: `DrawnBand.yStart` counts from the first CONTENT line, so
        // the "N more above" indicator's line is inside the band space rather
        // than subtracted out before it. Anything that hit-tests a BAND —
        // `ReorderHost.topInset`, the drop destination, the session-less
        // `dragContentY` — measures from here.
        let interiorTopY = borderWidth(context.environment) + headerLines(context.environment)
        // …and the first ROW line, which is one lower when an indicator is
        // drawn. Only the scrollbar wants this now: its cells are one per ROW,
        // so the bar's region has to start where the rows do. Everything that
        // hit-tests a LINE — the click map, the cursor marker, the drag —
        // works in the band space above instead.
        let firstRowY = interiorTopY + state.scrollOffsetAbove

        // The scrollbar's own handler goes in first so the container's later
        // insert(at: 0) pushes it to a higher index — hit-tested ahead of the
        // container (reverse iteration) for its single column, while the container
        // still wins everywhere else. The bar is the rightmost interior column
        // (availableWidth − 3: border + padding each side, minus the bar) over the
        // content rows; it is row-exact (one cell per row) for the single-line path.
        attachScrollbarMouseHandler(to: &buffer, context: context, state: state, firstRowY: firstRowY)

        // The header's titles, for the same reason and by the same trick as
        // the scrollbar above: registered first so the container's later
        // `insert(at: 0)` leaves these at a higher index, where the reverse
        // hit-test finds them before the table's own catch-all, which takes
        // the gaps between them.
        var state = state
        state.headerGesture = attachHeaderHandlers(
            to: &buffer, context: context, state: state, mouseDispatcher: mouseDispatcher, focusManager: focusManager)

        // The border columns are chrome: a click there (however row-aligned its
        // y) must not select — see the x-guard in the handler. Tables always
        // render inside a bordered container, so one column each side. (The
        // List sibling got this guard in a6ba424d; this is its Table mirror.)
        let border = borderWidth(context.environment)
        let contentColumns = border..<max(border, buffer.width - border)
        // The row, rendered as its own object: no selection background, no
        // padding out to the grid's interior. Built on demand — only a drag
        // that actually starts pays for it.
        let palette = context.environment.palette
        let columnWidths = state.columnWidths
        let previewLine: @MainActor (Int) -> [String]? = { index in
            guard data.indices.contains(index), !columnWidths.isEmpty else { return nil }
            return previewMorphLines(
                item: data[index], row: index, columnWidths: columnWidths,
                steps: Self.previewMorphSteps, context: context, palette: palette)
        }
        // Where a ROW LINE's first cell sits in the buffer: past the border and
        // past the container's own padding. Not the same as the first clickable
        // column — the padding column is clickable but belongs to no row — and
        // measuring the reorder grab point from the wrong one of the two put
        // the floating row a cell off the pointer. `_ListCore` passes the
        // equivalent `rowContentLeft`.
        let rowContentLeft = contentColumns.lowerBound + Self.containerPadding.leading
        // The wheel scrolls a table that does not hold the focus: reported, as
        // in `_ListCore`, or the row around it is served unscrolled.
        let mouseHandlerID = mouseDispatcher.register(
            in: context,
            reportingChangesTo: { [handler = state.handler] in
                [handler.drawnPosition] + (handler.horizontalScroll.map { [DrawnScrollPosition($0.axis)] } ?? [])
            },
            containerMouseHandler(
                state: state,
                context: context,
                focusManager: focusManager,
                dispatcher: mouseDispatcher,
                contentColumns: contentColumns,
                // The rows' lines: below the header, above the bottom border.
                contentLines: interiorTopY..<max(interiorTopY, buffer.height - border),
                rowContentLeft: rowContentLeft,
                previewLine: previewLine
            )
        )
        fileSelectableRows(
            for: mouseHandlerID, state: state, dispatcher: mouseDispatcher, interiorTopY: interiorTopY,
            contentColumns: contentColumns, scopesBefore: scopesBefore, context: context)
        // Insert at the back so interactive children inside a
        // row still win the dispatcher's reverse-iteration
        // match. See the parallel comment in _ListCore.
        // The table's focusID rides on this region: it is how an enclosing
        // ScrollView locates the focused table to scroll it into view
        // (`snapViewportToFocusedControl` scans regions by focusID).
        buffer.hitTestRegions.insert(
            HitTestRegion(
                offsetX: 0, offsetY: 0,
                width: buffer.width, height: buffer.height,
                handlerID: mouseHandlerID,
                focusID: state.focusID
            ),
            at: 0
        )
        // While the focus follows the pointer, the cursor row follows it too,
        // as a `List`'s does (`ItemListHandler.followPointer(toRow:drawing:)`):
        // a row's content columns, never its header or border.
        if context.environment.focusFollowsPointer == true {
            let drawing = HandlerDrawing(context)
            let handler = state.handler
            let bands = state.drawnBands
            mouseDispatcher.filePointerFocusFollower(for: mouseHandlerID, in: context) { event in
                let row = contentColumns.contains(event.x)
                    ? Self.drawnRow(atLine: event.y, interiorTopY: interiorTopY, bands: bands) : nil
                return handler.followPointer(toRow: row, drawing: drawing)
            }
        }

        registerDragTargets(
            handlerID: mouseHandlerID, state: state, context: context, interiorTopY: interiorTopY,
            contentColumns: contentColumns)

        registerRowHoverObservers(
            to: &buffer, state: state, context: context, mouseDispatcher: mouseDispatcher,
            interiorTopY: interiorTopY, contentColumns: contentColumns)
        if let rowTraits {
            _TableRowDragRegions.register(
                to: &buffer,
                rows: state.drawnBands.compactMap { band in
                    guard case .row(let index) = band.entry else { return nil }
                    return _TableRowDragRegions.DrawnRow(
                        index: index, y: interiorTopY + band.yStart, height: band.height)
                },
                traits: rowTraits, handler: state.handler, columns: contentColumns, context: context,
                preview: previewLine)
        } else {
            state.handler.offerRowDrags([:], context: context)
        }

        // A one-row region at the keyboard cursor's on-screen line, ahead of
        // the whole-table region so an enclosing ScrollView follows the
        // cursor row — not just the table's top — through a table taller than
        // the outer viewport. Mirrors the marker in _ListCore, and now takes
        // its rectangle the same way: straight off the band the row was drawn
        // as. The band already carries the indicator's offset and the
        // overscroll slide, so there is nothing left to re-derive — the sum of
        // per-row heights, and the excursion correction that used to follow it,
        // were both this arithmetic done a second time.
        let cursor = state.handler.focusedIndex
        if let band = state.drawnBands.first(where: {
            if case .row(let index) = $0.entry { return index == cursor }
            return false
        }) {
            buffer.hitTestRegions.insert(
                HitTestRegion(
                    offsetX: 0, offsetY: interiorTopY + band.yStart,
                    width: buffer.width, height: max(1, band.height),
                    handlerID: mouseHandlerID,
                    focusID: state.focusID
                ),
                at: 0
            )
        }
    }

    /// A hover observer over each drawn row an `.onHover(perform:)` reached,
    /// telling its actions when the pointer comes onto the row's lines and
    /// leaves them.
    ///
    /// Observers, not ordinary regions, so the clicks and the wheel still
    /// reach the table beneath them — see
    /// `MouseEventDispatcher.registerHoverObserver(in:_:)`.
    private func registerRowHoverObservers(
        to buffer: inout FrameBuffer, state: PopulatedRenderState, context: RenderContext,
        mouseDispatcher: MouseEventDispatcher, interiorTopY: Int, contentColumns: Range<Int>
    ) {
        guard let rowTraits, context.environment.isEnabled else { return }
        var askedForMotion = false
        for band in state.drawnBands {
            guard case .row(let index) = band.entry, rowTraits.indices.contains(index) else {
                continue
            }
            let actions = rowTraits[index].hoverActions
            guard !actions.isEmpty else { continue }
            if !askedForMotion {
                mouseDispatcher.requestFeature(.motion, in: context)
                askedForMotion = true
            }
            let handlerID = mouseDispatcher.registerHoverObserver(in: context) { event in
                switch event.phase {
                case .entered:
                    for action in actions { action(true) }
                    return true
                case .exited:
                    for action in actions { action(false) }
                    return true
                default:
                    return false
                }
            }
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: contentColumns.lowerBound, offsetY: interiorTopY + band.yStart,
                    width: contentColumns.count, height: max(1, band.height),
                    handlerID: handlerID))
        }
    }

    /// Registers the table's own rectangle — the region `mouseHandlerID`
    /// names — with the drag-and-drop session: a landing place for a reorder
    /// of its rows, a destination for a drop from elsewhere, and a zone a drag
    /// near its edges scrolls.
    private func registerDragTargets(
        handlerID mouseHandlerID: HitTestRegion.HandlerID, state: PopulatedRenderState, context: RenderContext,
        interiorTopY: Int, contentColumns: Range<Int>
    ) {
        // A landing place for a reorder of its own rows, on the container's
        // rectangle. Registered unconditionally (not under `isScrollEnabled`,
        // as the auto-scroll zone below is): a drop is not a scroll, and a
        // table that did not register is one a gesture cannot land in.
        if state.handler.onMove != nil {
            context.environment.dragAndDropSession?.registerReorderHost(
                DragAndDropSession.ReorderHost(
                    focusID: state.focusID,
                    handlerID: mouseHandlerID,
                    // The INTERIOR top, not the first row line: the session
                    // resolves a drag through `DragAndDropSession.contentY`
                    // (`event.y - localOriginY - topInset`) and hit-tests the
                    // published bands with it, so this has to name the same
                    // origin the bands do. `_ListCore` passes its content
                    // `topInset` here for exactly that reason.
                    topInset: interiorTopY,
                    contentColumns: contentColumns,
                    handler: state.handler),
                in: context)
        }

        // The external drop destination is registered unconditionally too, for
        // the same reason as the reorder host above: a drop is not a scroll,
        // and a pinned `.scrollDisabled` staging table must still take drops —
        // as the List twin already does (`_ListCore.registerRowTargets`, which
        // gates only its auto-scroll zone). This sat inside the
        // `isScrollEnabled` gate below, so a non-scrolling table silently
        // refused every external drag: no slot opened, and release flew home.
        registerRowDropDestination(
            zoneID: mouseHandlerID, state: state, context: context,
            interiorTopY: interiorTopY)

        // Register the table as a drag auto-scroll zone (sharing the container
        // region id): a drag hovering near its top/bottom edge scrolls the rows
        // to reveal an off-screen drop target. Auto-scroll is a gesture, so
        // `.scrollDisabled` withholds the zone entirely.
        if context.environment.isScrollEnabled {
            context.environment.dragAndDropSession?.registerAutoScrollZone(
                DragAndDropSession.AutoScrollZone(
                    handlerID: mouseHandlerID,
                    vertical: state.handler,
                    horizontal: nil,
                    delayNanos: context.environment.dragAutoScrollDelay.clampedNanoseconds,
                    // The column header is not part of the scrollable band. Left
                    // in, it ate the whole upward hot margin: the border and the
                    // header were the two hot rows, so the "▲ N more above" line
                    // — the one place a user aims to scroll up — was inert.
                    topInset: headerLines(context.environment),
                    shiftStep: context.environment.shiftStepMultiplier),
                in: context)
        }
    }

    /// The data row drawn on the table's line `y`, out of a frame's `bands`
    /// — `nil` for a line no row is on.
    ///
    /// One lookup for both layouts. It used to walk `visibleRange`
    /// (single-line) or a per-row height array (multi-line) from a
    /// `firstRowY` recomputed on every event, undoing the overscroll
    /// slide by hand on the way. Every one of those terms is already
    /// in the band, and re-deriving them is how the click map came
    /// to disagree with the drawing: its "is an indicator drawn?"
    /// test was `hasContentAbove`, while the multi-line path draws
    /// by `showAbove`, which is also true for a line-granularity
    /// clip inside row 0. Scrolled one line into the first row, the
    /// indicator was on screen and every click landed a row low.
    private static func drawnRow(
        atLine y: Int, interiorTopY: Int, bands: [ItemListHandler<Value.ID>.DrawnBand]
    ) -> Int? {
        let contentY = y - interiorTopY
        for band in bands where contentY >= band.yStart && contentY < band.yStart + band.height {
            if case .row(let rowIndex) = band.entry { return rowIndex }
            return nil
        }
        return nil
    }

    /// The closure invoked by the container-wide hit-test
    /// region. Routes wheel to the handler's scroll position
    /// (never the selection), left-release to row hit-testing
    /// + focus, and rejects everything else.
    private func containerMouseHandler(
        state: PopulatedRenderState,
        context: RenderContext,
        focusManager: FocusManager?,
        dispatcher: MouseEventDispatcher,
        contentColumns: Range<Int>,
        contentLines: Range<Int>,
        rowContentLeft: Int,
        previewLine: @escaping @MainActor (Int) -> [String]?
    ) -> @MainActor (MouseEvent) -> Bool {
        // The rows start on the interior's first line, below the header.
        let interiorTopY = contentLines.lowerBound
        let headerGesture = state.headerGesture
        let captureHandler = state.handler
        let captureFocusID = state.focusID
        // The press frame's geometry, captured: a press and its release
        // describe one unchanging layout, and it is the CLICK path that needs
        // it. The reorder path deliberately reads the handler's freshly
        // published bands instead — `.live` feedback moves the rows out from
        // under this copy as the drag goes. Same split as `_ListCore`.
        let drawnBands = state.drawnBands
        // The lines a tree's triangles are on, where rows have several.
        let firstCellLines = state.firstCellLines
        // `data` itself, not `data.map(\.id)`: this closure is rebuilt every
        // render pass, and materialising every row's id each time cost O(rows)
        // per frame for a lookup that is made once per click.
        let rows = data
        // The row menu, when there is one to open — `nil` leaves a secondary
        // click to whatever is around the table. A press that opens it takes
        // the focus for the table, so the keyboard reaches the menu's rows.
        let menu = pointerMenu(
            handler: captureHandler, context: context, dispatcher: dispatcher,
            contentColumns: contentColumns, contentLines: contentLines,
            firstColumnLeft: rowContentLeft + selectionGutter(context.environment), columnWidths: state.columnWidths,
            opened: { focusManager?.focus(id: captureFocusID) })
        let triangleHit = outlineTriangleHit(
            columnWidths: state.columnWidths,
            firstColumnLeft: rowContentLeft + selectionGutter(context.environment),
            context: context)
        let dragSession = context.environment.dragAndDropSession
        // Where inside the grabbed row the press landed — the cell a `.cursor`
        // drag keeps under the pointer. Held in the closure because the closure
        // IS the gesture (see RowReorderGrabPoint).
        let grab = RowReorderGrabPoint()
        /// The clicked line's data row, from the press frame's bands.
        func rowAt(y: Int) -> Int? { Self.drawnRow(atLine: y, interiorTopY: interiorTopY, bands: drawnBands) }
        return { event in
            // A gap between the header's titles first, as a region of its own
            // in front of this one would have it.
            //
            // Wheel scrolls the viewport, never the selection — see the
            // matching comment in _ListCore for the model, routed through the
            // shared ScrollableOffsetState helper so the math lives in one
            // place. A secondary click opens the row menu: on the row under
            // it, or on none for the table's empty space (the border and the
            // column header are neither); a right press with nothing to open
            // goes on to a menu around the table, and a Ctrl-click with
            // nothing to open is still a click.
            let spent = headerGesture.flatMap { headerGapEvent(event, gesture: $0, handler: captureHandler) }
                ?? RowContextMenuHost.preflight(
                    event,
                    // Sideways first: Shift turns the vertical wheel sideways.
                    wheel: { captureHandler.handleHorizontalWheel($0) ?? captureHandler.handleWheelEvent($0) },
                    menu: menu, row: { rowAt(y: event.y) })
            if let spent { return spent }

            if event.button == .left {
                /// The drag's position in the handler's band space — lines from
                /// the interior's first CONTENT line, the same origin
                /// ``ItemListHandler/DrawnBand/yStart`` counts from — or `nil`
                /// once the cursor leaves the rows, in either axis. The session
                /// path asks the same two questions of the same shared rule,
                /// having localised the cursor itself.
                var dragContentY: Int? {
                    captureHandler.rowSpaceContentY(
                        x: event.x, y: event.y, contentColumns: contentColumns,
                        topInset: interiorTopY)
                }

                switch event.phase {
                case .pressed:
                    // Pick up the row for a possible reorder (only when the table
                    // is reorderable). Claim the press either way so the matching
                    // drag / release routes back here.
                    RowReorderGesture.pressed(
                        handler: captureHandler, focusID: captureFocusID, session: dragSession,
                        focusManager: focusManager, grab: grab,
                        // Relative to the ROW LINE, which is what the preview
                        // is — not to the first clickable column.
                        grabX: max(0, event.x - rowContentLeft),
                        reorderableRow: { contentColumns.contains(event.x) ? rowAt(y: event.y) : nil },
                        grabLine: { _ in 0 })  // one line per row on every reorderable path
                    return true

                case .dragged:
                    // What a reorder looks like is the feedback mode's business
                    // — and `.cursor`'s reaches outside the table: its row rides
                    // the pointer above every other view, which only the drag
                    // session can draw.
                    RowReorderGesture.dragged(
                        handler: captureHandler, session: dragSession, dispatcher: dispatcher,
                        contentY: { dragContentY },
                        float: { current, wasActive in
                            floatCarriedRows(
                                session: dragSession, handler: current,
                                wasActive: wasActive, grabX: grab.x, previewLine: previewLine)
                        })
                    return true

                case .released:
                    if RowReorderGesture.released(
                        handler: captureHandler, focusID: captureFocusID, session: dragSession,
                        focusManager: focusManager, contentY: { dragContentY })
                    {
                        return true
                    }

                default:
                    return false
                }

                // Border columns are chrome: a click there shares a row's y but
                // nobody clicking the frame means "select that row" — focus the
                // table (below) and stop. Mirrors _ListCore's x-guard.
                guard contentColumns.contains(event.x) else {
                    focusManager?.focus(id: captureFocusID)
                    return true
                }
                // The triangle is on the first line of its row's cells: the
                // blank under it, in a row of several lines, is the row's.
                let onTriangleLine = firstCellLines?.contains(event.y - interiorTopY) ?? true
                if onTriangleLine, let index = rowAt(y: event.y), let triangleHit, triangleHit(index, event.x) {
                    // The triangle discloses, and moves the cursor to its row
                    // without selecting it — the selection is the text's.
                    captureHandler.focusedIndex = index
                } else if let index = rowAt(y: event.y) {
                    // A double-click fires the row's primary action ("open");
                    // a single click selects with macOS semantics (plain =
                    // sole selection, shift = range, ctrl/option = toggle) —
                    // see ItemListHandler.handleClickSelection.
                    let isMultiClick = captureHandler.completesMultiClick(on: index, clickCount: event.clickCount)
                    if isMultiClick, let action = captureHandler.primaryAction, index >= 0, index < rows.count {
                        // Shared with the list: see `activateByMultiClick`.
                        captureHandler.activateByMultiClick(
                            at: index, id: rows[index].id, dispatcher: dispatcher, action: action)
                    } else {
                        captureHandler.handleClickSelection(at: index, event: event, continuesMultiClick: isMultiClick)
                    }
                }
                focusManager?.focus(id: captureFocusID)
                return true
            }
            return false
        }
    }

    /// Whether a click at column `x` of row `index` lands on that row's
    /// disclosure triangle — and when it does, opens or closes the branch.
    /// `nil` for a table that is not a tree.
    ///
    /// The triangle sits where the first column's cell put it: at the cell's
    /// leading edge, or wherever its alignment moved the cell's text.
    private func outlineTriangleHit(
        columnWidths: [Int], firstColumnLeft: Int, context: RenderContext
    ) -> (@MainActor (Int, Int) -> Bool)? {
        // Scrolled sideways past the first column, the triangle with it.
        guard let outline, horizontalWindow?.first ?? 0 == 0, let column = columns.first,
            let width = columnWidths.first
        else {
            return nil
        }
        let rows = data
        // Measured when the click comes, after the frame that made this
        // closure has ended: nothing memoised. The frame's render cache has
        // moved on to another pass by then, and measuring through it against
        // the frame's environment crossed the two (a debug assertion that the
        // pass's volatile-read tracker is the cache's; the owner, 2026-10-28,
        // clicking a folder in a file panel's list view).
        var probe = Self.probing(context)
        probe.renderCache = nil
        probe.environment.renderCache = nil
        return { index, x in
            guard rows.indices.contains(index),
                let triangle = outline.triangleColumns(atRow: index)
            else { return false }
            let firstLine =
                cellValue(column, for: rows[index], width: width, context: probe)
                .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
                .first.map(String.init) ?? ""
            let start =
                firstColumnLeft
                + column.alignment.childOffset(
                    childWidth: min(width, firstLine.strippedLength), in: width)
            guard (start + triangle.lowerBound..<start + triangle.upperBound).contains(x) else {
                return false
            }
            return outline.setExpanded(
                AnyHashable(rows[index].id), to: nil, includingDescendants: false)
        }
    }
}
