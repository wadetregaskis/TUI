//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+RowMenu.swift
//
//  A `List`'s half of the row menu: the selection menu of an enclosing
//  `contextMenu(forSelectionType:menu:primaryAction:)`, and Copy where the
//  list offers it (`listCopyCommands(_:)`), opened on a secondary click or
//  Shift+F10 through the host `Table` shares.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

extension _ListCore {
    /// The selection menu around this list, when it is this list's — never for
    /// a list with no selection binding. Measured on macOS 15.8: SwiftUI's
    /// such list opens no selection menu on a right-click, on a row or off
    /// one, and runs no primary action on a double-click, whatever type the
    /// menu names. (A table with no binding does take both; that is the
    /// table's, measured too.) It is also what keeps the menu honest here: a
    /// list without a binding knows its rows by `Int` — their ids where those
    /// are `Int`, their positions where they are not — so a menu naming the
    /// rows' own id type (a `UUID`, say) never matched, and one naming `Int`
    /// was handed positions as though they were ids.
    func selectionMenu(_ environment: EnvironmentValues) -> SelectionContextMenu? {
        guard hasSelectionBinding else { return nil }
        return RowContextMenuHost.selectionMenu(in: environment, rowsIdentifiedBy: SelectionValue.self)
    }

    /// Whether the list was given a selection binding, of either kind.
    private var hasSelectionBinding: Bool { singleSelection != nil || multiSelection != nil }

    /// The rows' environment under a selection menu — see
    /// ``RowContextMenuHost/yieldSecondaryClicks(in:rowsIdentifiedBy:takesMenu:)``:
    /// they yield their secondary clicks only to a menu this list takes.
    func yieldRowSecondaryClicks(in environment: inout EnvironmentValues) {
        RowContextMenuHost.yieldSecondaryClicks(
            in: &environment, rowsIdentifiedBy: SelectionValue.self, takesMenu: hasSelectionBinding)
    }

    /// The row menu's state, at this list's identity.
    func rowMenuBox(_ context: RenderContext) -> StateBox<RowMenuState>? {
        RowContextMenuHost.stateBox(context, propertyIndex: Self.rowMenuStateIndex)
    }

    /// What a menu opened on row `index` acts on: the rows a selection menu's
    /// rule gives (``RowContextMenuHost/targets(ofRow:in:)``). `nil` — no
    /// menu — where the list has no selection menu and offers Copy, and the
    /// rule gives no row: Copy alone, and disabled, is nothing to open.
    private static func rowMenuTarget(
        ofRow index: Int?, handler: ItemListHandler<SelectionValue>, hasSelectionMenu: Bool
    ) -> RowMenuTarget? {
        let targets = RowContextMenuHost.targets(ofRow: index, in: handler)
        return hasSelectionMenu || !targets.isEmpty ? .selection(targets) : nil
    }

    /// Shift+F10's half: opens a menu on the cursor row, and answers whether
    /// one opened.
    ///
    /// A selection menu, where the list has one, is the list's, and the rows
    /// yield to it. Otherwise the row's own `.contextMenu` comes first; then
    /// the list's own menu where it offers Copy, with Copy Image after it for
    /// a row holding one picture; and otherwise that picture's own menu. Read
    /// when the key comes, so the menus and pictures drawn on screen are the
    /// ones it finds (``ItemListHandler/rowMenus``,
    /// ``ItemListHandler/rowPictures``). The cursor stays on the row while a
    /// row's own menu is up.
    func keyboardMenuOpener(
        _ handler: ItemListHandler<SelectionValue>, context: RenderContext
    ) -> (_ onlyAsking: Bool) -> Bool {
        let hasSelectionMenu = selectionMenu(context.environment) != nil
        let box = hasSelectionMenu || copies(context.environment) ? rowMenuBox(context) : nil
        let onOpen = context.environment.menuOpenAction
        return { [weak handler] onlyAsking in
            guard let handler else { return false }
            let row = handler.focusedIndex
            let picture = handler.rowPictures[row]
            if !hasSelectionMenu, let open = handler.rowMenus[row] ?? (box == nil ? picture?.open : nil) {
                if onlyAsking { return true }
                handler.focusLeavesForRowMenu = true
                open()
                return true
            }
            guard let box,
                let target = Self.rowMenuTarget(ofRow: row, handler: handler, hasSelectionMenu: hasSelectionMenu)
            else { return false }
            if onlyAsking { return true }
            box.value.copyImage = picture?.copy
            RowContextMenuHost.openByKeyboard(box, target: target, onOpen: onOpen)
            return true
        }
    }

    /// The pointer's half: opens the row menu on a row (or on none) at a
    /// press. `nil` for a list with no selection menu that offers no Copy.
    func pointerMenu(
        handler: ItemListHandler<SelectionValue>, context: RenderContext,
        dispatcher: MouseEventDispatcher, contentColumns: Range<Int>,
        opened: @escaping @MainActor () -> Void
    ) -> RowContextMenuHost.PointerMenu? {
        let hasSelectionMenu = selectionMenu(context.environment) != nil
        guard hasSelectionMenu || copies(context.environment), let box = rowMenuBox(context) else {
            return nil
        }
        let onOpen = context.environment.menuOpenAction
        return RowContextMenuHost.PointerMenu(
            open: { index, x, y in
                guard let target = Self.rowMenuTarget(ofRow: index, handler: handler, hasSelectionMenu: hasSelectionMenu)
                else { return false }
                box.value.copyImage = index.flatMap { handler.rowPictures[$0]?.copy }
                RowContextMenuHost.openByPointer(
                    box, target: target, x: x, y: y, dispatcher: dispatcher, onOpen: onOpen)
                return true
            },
            isOpen: { box.value.menu.isOpen }, contentColumns: contentColumns, opened: opened)
    }

    /// Draws the open row menu over the list — anchored at the press, or
    /// under the cursor row when the keyboard opened it — or tears down the
    /// section a closed one left.
    ///
    /// - Parameters:
    ///   - cursorRow: Where the cursor row is drawn in the list's buffer — its
    ///     top line and height — or `nil` when it is not. Asked only of an open
    ///     menu the keyboard opened, which is the one it hangs: it walks the
    ///     drawn rows, and every list renders through here.
    ///   - source: This frame's rows, which Copy reads.
    func presentRowMenu(
        over buffer: inout FrameBuffer, cursorRow: () -> (y: Int, height: Int)?,
        handler: ItemListHandler<SelectionValue>, source: RowSource<SelectionValue>, context: RenderContext
    ) {
        let sectionID = "listmenu-\(context.identity.path)"
        guard !context.isMeasuring else { return }
        let selection = selectionMenu(context.environment)
        let copies = copies(context.environment)
        guard selection != nil || copies, let box = rowMenuBox(context) else {
            RowContextMenuHost.tearDownExisting(context, propertyIndex: Self.rowMenuStateIndex, sectionID: sectionID)
            return
        }
        let style = context.environment.listStyle
        // Where a row's own content starts — the column the container's mouse
        // handler measures a grab from too.
        let rowLeft = (style.showsBorder ? 1 : 0) + style.rowPadding.leading + 1
        let menu = box.value.menu
        let anchor =
            menu.isOpen && menu.openedByKeyboard
            ? cursorRow().map { (x: rowLeft, y: $0.y, height: max(1, $0.height)) } : nil
        // Built by `present` only while the menu is open, as Table's is: a
        // closed menu's frame neither runs the app's closure nor observes what
        // it reads (H-92).
        RowContextMenuHost.present(
            items: rowMenuItems(
                selection, target: box.value.target, copyFrom: copies ? (handler, source) : nil,
                copyImage: box.value.copyImage, context: context),
            over: &buffer, stateBox: box,
            sectionID: sectionID, keyboardAnchor: anchor, context: context)
    }

    /// The menu `target` opens to, built now — `nil` for a target that is not
    /// the selection's: the selection menu's items, then Copy where `copyFrom`
    /// gives the rows to copy from (``copyItem(ids:handler:source:context:)``),
    /// and Copy Image after it where the row the menu opened on holds one
    /// picture.
    ///
    /// Observed as a body is (Table's is, under its draw's scope): the closure
    /// builds the menu here, in the core, so a write to what it read would
    /// otherwise ask for no frame while the menu is open.
    private func rowMenuItems(
        _ selection: SelectionContextMenu?, target: RowMenuTarget,
        copyFrom: (handler: ItemListHandler<SelectionValue>, source: RowSource<SelectionValue>)?,
        copyImage: (@MainActor () -> Void)?, context: RenderContext
    ) -> AnyView? {
        guard case .selection(let ids) = target else { return nil }
        let own = selection.flatMap { selection in
            observingBodyClosure(of: Self.self, context: context) { selection.menu(for: ids) }
        }
        guard let copyFrom else { return own }
        return AnyView(
            _ListRowMenu(
                own: own, copy: copyItem(ids: ids, handler: copyFrom.handler, source: copyFrom.source, context: context),
                copyImage: copyImage))
    }
}
