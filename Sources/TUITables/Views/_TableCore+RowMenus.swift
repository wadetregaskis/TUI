//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+RowMenus.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Row menus

    /// The selection menu around this table, when it is this table's.
    private func selectionMenu(_ environment: EnvironmentValues) -> SelectionContextMenu? {
        RowContextMenuHost.selectionMenu(in: environment, rowsIdentifiedBy: Value.ID.self)
    }

    /// The row menu's state, at this table's identity.
    private func rowMenuBox(_ context: RenderContext) -> StateBox<RowMenuState>? {
        RowContextMenuHost.stateBox(context, propertyIndex: StateIndex.rowMenu)
    }

    /// What a secondary click on row `index` — or Shift+F10 with the cursor
    /// on it — opens: the selection menu, by its rule, when there is one;
    /// else the row's own menu; else, where the table adds items of its own
    /// (``addsMenuItems(_:)``), those for the rows the selection menu's rule
    /// gives; else nothing, `nil`.
    private func rowMenuTarget(
        ofRow index: Int?, handler: ItemListHandler<Value.ID>, selection: SelectionContextMenu?, addsItems: Bool
    ) -> RowMenuTarget? {
        if selection != nil {
            return .selection(RowContextMenuHost.targets(ofRow: index, in: handler))
        }
        guard let index, let traits = rowTraits, traits.indices.contains(index),
            traits[index].contextMenu != nil, let id = handler.id(at: index)
        else { return addsItems ? .selection(RowContextMenuHost.targets(ofRow: index, in: handler)) : nil }
        return .row(AnyHashable(id))
    }

    /// Whether the table adds items to its two menus, so has them with no
    /// selection menu and no customization: Copy (``copies(_:)``), or the app's
    /// for a column (``appColumnMenu(_:)``).
    func addsMenuItems(_ environment: EnvironmentValues) -> Bool {
        copies(environment) || appColumnMenu(environment) != nil
    }

    /// The `tableColumnMenu(forSelectionType:replacesColumnList:menu:)` around this table, when
    /// it is this table's.
    func appColumnMenu(_ environment: EnvironmentValues) -> TableColumnMenu? {
        TableColumnMenu.around(environment, rowsIdentifiedBy: Value.ID.self)
    }

    /// The identifier of the column whose `columnKey` is `key`, or `nil` for no
    /// key and for a column with no identifier.
    func columnIdentifier(ofKey key: String?) -> String? {
        declaredColumns.contains { $0.customizationID == key } ? key : nil
    }

    /// The menu `target` opens to, built now — `nil` for a row that has gone.
    /// What `tableColumnMenu(forSelectionType:replacesColumnList:menu:)` gives for `column`
    /// follows it, and where the table offers Copy, its items end the menu
    /// (``copyMenuItems(rows:context:)``): both for the rows the target names.
    private func rowMenuItems(
        _ target: RowMenuTarget, column: String?, selection: SelectionContextMenu?, handler: ItemListHandler<Value.ID>,
        context: RenderContext
    ) -> AnyView? {
        let own: AnyView?
        let ids: [AnyHashable]
        switch target {
        case .selection(let targets):
            own = selection?.menu(for: targets)
            ids = targets
        case .row(let id):
            guard let traits = rowTraits,
                let index = data.firstIndex(where: { AnyHashable($0.id) == id }),
                traits.indices.contains(index)
            else { return nil }
            own = traits[index].contextMenu?()
            ids = RowContextMenuHost.targets(ofRow: index, in: handler)
        }
        guard addsMenuItems(context.environment) else { return own }
        var copy: _TableCopyMenuItems?
        if copies(context.environment) {
            let wanted = Set(ids)
            let rows = data.indices.filter { wanted.contains(AnyHashable(data[$0].id)) }
            copy = copyMenuItems(rows: rows, context: context)
        }
        return AnyView(
            _TableRowMenu(
                own: own.flatMap { RowContextMenuHost.drawsAnything($0, context: context) ? $0 : nil },
                added: appColumnMenu(context.environment)?.items(for: ids, column: column, context: context), copy: copy))
    }

    /// What Return and a double-click do to a row — see
    /// ``RowContextMenuHost/activation(for:selection:)``.
    func rowActivation(
        _ handler: ItemListHandler<Value.ID>, context: RenderContext
    ) -> ((Value.ID) -> Void)? {
        RowContextMenuHost.activation(for: handler, selection: selectionMenu(context.environment))
    }

    /// Shift+F10's half: opens the row menu on the cursor row. `nil` for a
    /// table with no menu, so the chord falls through.
    func keyboardMenuOpener(
        _ handler: ItemListHandler<Value.ID>, context: RenderContext
    ) -> ((_ onlyAsking: Bool) -> Bool)? {
        let selection = selectionMenu(context.environment)
        let addsItems = addsMenuItems(context.environment)
        guard selection != nil || hasRowMenus || addsItems, let box = rowMenuBox(context) else { return nil }
        let onOpen = context.environment.menuOpenAction
        return { [weak handler] onlyAsking in
            guard let handler,
                let target = rowMenuTarget(
                    ofRow: handler.focusedIndex, handler: handler, selection: selection, addsItems: addsItems)
            else { return false }
            if onlyAsking { return true }
            // No column was pressed: the one picked with ⌃K, if any.
            box.value.column = columnIdentifier(ofKey: handler.columnFocus)
            RowContextMenuHost.openByKeyboard(box, target: target, onOpen: onOpen)
            return true
        }
    }

    /// The pointer's half: opens the row menu on a row (or on none) at a
    /// press. `nil` for a table with no menu.
    func pointerMenu(
        handler: ItemListHandler<Value.ID>, context: RenderContext,
        dispatcher: MouseEventDispatcher, contentColumns: Range<Int>, contentLines: Range<Int>,
        firstColumnLeft: Int, columnWidths: [Int], opened: @escaping @MainActor () -> Void
    ) -> RowContextMenuHost.PointerMenu? {
        let selection = selectionMenu(context.environment)
        let addsItems = addsMenuItems(context.environment)
        guard selection != nil || hasRowMenus || addsItems, let box = rowMenuBox(context) else { return nil }
        let onOpen = context.environment.menuOpenAction
        return RowContextMenuHost.makePointerMenu(
            box: box, dispatcher: dispatcher, onOpen: onOpen,
            contentColumns: contentColumns, contentLines: contentLines, opened: opened
        ) { index, x, _, state in
            guard let target = rowMenuTarget(ofRow: index, handler: handler, selection: selection, addsItems: addsItems)
            else { return nil }
            state.column = index == nil
                ? nil
                : _TableColumnSpec.identifier(
                    atX: x, among: columns, widths: columnWidths, left: firstColumnLeft, spacing: columnSpacing)
            return target
        }
    }

    /// Draws the open row menu over the table — anchored at the press, or
    /// under the cursor row when the keyboard opened it — or tears down the
    /// section a closed one left.
    func presentRowMenu(
        over buffer: inout FrameBuffer, state: PopulatedRenderState, context: RenderContext
    ) {
        let sectionID = "tablemenu-\(context.identity.path)"
        guard !context.isMeasuring else { return }
        let selection = selectionMenu(context.environment)
        guard selection != nil || hasRowMenus || addsMenuItems(context.environment),
            let box = rowMenuBox(context)
        else {
            RowContextMenuHost.tearDownExisting(context, propertyIndex: StateIndex.rowMenu, sectionID: sectionID)
            return
        }
        let cursor = state.handler.focusedIndex
        let interiorTopY = borderWidth(context.environment) + headerLines(context.environment)
        let rowLeft =
            borderWidth(context.environment) + Self.containerPadding.leading
            + selectionGutter(context.environment)
        let anchor = state.drawnBands.first {
            if case .row(let index) = $0.entry { return index == cursor }
            return false
        }.map { (x: rowLeft, y: interiorTopY + $0.yStart, height: max(1, $0.height)) }
        RowContextMenuHost.present(
            items: rowMenuItems(
                box.value.target, column: box.value.column, selection: selection, handler: state.handler, context: context),
            over: &buffer,
            stateBox: box, sectionID: sectionID, keyboardAnchor: anchor,
            context: context)
    }
}
