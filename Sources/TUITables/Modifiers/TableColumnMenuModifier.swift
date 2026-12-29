//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnMenuModifier.swift
//
//  `tableColumnMenu(forSelectionType:replacesColumnList:menu:)`: items of the app's own in the
//  menus of the table beneath it, built for the column that was clicked.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUILists
import TUIView

// MARK: - What the table reads

/// A `.tableColumnMenu(forSelectionType:replacesColumnList:menu:)` as the table beneath it reads
/// it: the items for a set of rows and a column, with the item type erased.
///
/// A reference the modifier keeps and refreshes from each body, handed down by
/// identity, as ``SelectionContextMenu`` is and for its reasons: the closure
/// can't be compared, and the table calls it only while a menu is open.
@MainActor
final class TableColumnMenu {
    /// The item type the modifier named, which must identify the table's rows.
    private var itemType: Any.Type = Never.self

    /// Builds the items, or `nil` for a row's id that is not an ``itemType``.
    private var makeMenu: (([AnyHashable], String?) -> AnyView?)?

    /// Whether the items stand in for the list of columns in a title's menu.
    private(set) var replacesColumnList = false

    nonisolated init() {}

    /// Takes what a body just gave the modifier.
    func refresh<Item: Hashable, Menu: View>(
        replacesColumnList: Bool, menu: @escaping (Set<Item>, String?) -> Menu
    ) {
        itemType = Item.self
        self.replacesColumnList = replacesColumnList
        makeMenu = { ids, column in
            var items = Set<Item>()
            for id in ids {
                guard let item = id.base as? Item else { return nil }
                items.insert(item)
            }
            return AnyView(menu(items, column))
        }
    }

    /// The items around a table whose rows are identified by `ID`, when they
    /// are that table's.
    static func around<ID>(
        _ environment: EnvironmentValues, rowsIdentifiedBy type: ID.Type
    ) -> TableColumnMenu? {
        guard let menu = environment.tableColumnMenu?.menu, menu.itemType == ID.self else { return nil }
        return menu
    }

    /// The items for the rows `ids` and the column identified by `column`, or
    /// `nil` where they draw nothing: asked only while a menu is open, since it
    /// builds and measures them.
    func items(for ids: [AnyHashable], column: String?, context: RenderContext) -> AnyView? {
        makeMenu?(ids, column).flatMap { RowContextMenuHost.drawsAnything($0, context: context) ? $0 : nil }
    }
}

/// The items as the environment carries them: compared by identity.
struct TableColumnMenuReference: Equatable, Sendable {
    let menu: TableColumnMenu

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.menu === rhs.menu }
}

extension EnvironmentValues {
    private struct TableColumnMenuKey: EnvironmentKey {
        static let defaultValue: TableColumnMenuReference? = nil
    }

    /// The items a table beneath this point adds to its menus. The table
    /// clears them for its cells, so a table in a cell doesn't take its
    /// parent's.
    var tableColumnMenu: TableColumnMenuReference? {
        get { self[TableColumnMenuKey.self] }
        set { self[TableColumnMenuKey.self] = newValue }
    }
}

// MARK: - The modifier

/// The view `tableColumnMenu(forSelectionType:replacesColumnList:menu:)` returns: its content,
/// with the items in the environment for the table inside.
struct _TableColumnMenuModifier<Content: View, Item: Hashable, Menu: View> {
    let content: Content
    let replacesColumnList: Bool
    let menu: (Set<Item>, String?) -> Menu

    /// The items the table reads, kept across bodies so they keep one identity.
    @State private var reference = TableColumnMenu()

    @MainActor var body: some View {
        reference.refresh(replacesColumnList: replacesColumnList, menu: menu)
        return content.environment(\.tableColumnMenu, TableColumnMenuReference(menu: reference))
    }
}

// Apart from the struct, so that its initializer isn't the main actor's: the
// modifier that calls it is `nonisolated`, as SwiftUI's are.
extension _TableColumnMenuModifier: View {}

extension View {
    /// Adds items of your own to a table's menus, for the column that was
    /// clicked.
    ///
    /// A ``Table`` has two menus: one opens from a column's title, the other
    /// from its rows. Your items go in both. The closure gets the rows the menu
    /// acts on and the `customizationID` of the column it was opened in:
    ///
    /// ```swift
    /// Table(processes, selection: $selection, columnCustomization: $columns) {
    ///     TableColumn("Name", value: \.name)
    ///         .customizationID("name")
    ///     TableColumn("CPU") { Text($0.cpu, format: .percent) }
    ///         .customizationID("cpu")
    /// }
    /// .tableColumnMenu(forSelectionType: Process.ID.self) { rows, column in
    ///     if column == "cpu" {
    ///         Toggle("Percent of One Core", isOn: $perCore)
    ///     }
    ///     if rows.isEmpty {
    ///         Button("Columns…") { showsColumns = true }
    ///     }
    /// }
    /// ```
    ///
    /// - **On a title**, `rows` is empty. Your items follow Hide and come before
    ///   the list of columns. A table with no `columnCustomization` has neither
    ///   of those, so its menu holds your items alone. From the keyboard, ⌃K
    ///   picks a column and Return opens its menu.
    /// - **On a row**, `rows` is what
    ///   ``View/contextMenu(forSelectionType:menu:primaryAction:)`` would give:
    ///   the whole selection when the row is in it, or else that row alone. Your
    ///   items follow that menu's, or the `TableRow`'s own menu, and come before
    ///   Copy where ``View/tableCopyCommands(_:)`` adds it. Without any of those,
    ///   the menu holds your items alone.
    ///
    /// A table with many columns has a long list of them. Pass `true` for
    /// `replacesColumnList` to offer them your own way, in submenus or a sheet:
    /// your items then stand where the list would. The list still comes back
    /// where your closure builds nothing, and in a table whose columns are all
    /// hidden, so there's always a way to get them back.
    ///
    /// TUI draws the dividers between the groups. Where the closure builds
    /// nothing it adds nothing, not even a divider, and a menu left with no
    /// items doesn't open.
    ///
    /// The column is `nil` where there's none to name:
    ///
    /// - for a column with no `customizationID`;
    /// - in the table's margins, and in the space below its rows;
    /// - for a row's menu opened from the keyboard with ⇧F10, unless a column
    ///   is picked with ⌃K.
    ///
    /// The gap between two columns belongs to the nearer one.
    ///
    /// A `.contextMenu` on a cell's own view still opens there instead, unless
    /// the table has a `contextMenu(forSelectionType:menu:primaryAction:)`,
    /// which answers for every cell. A table whose rows aren't identified by `I`
    /// ignores this modifier, and where one is inside another the inner one
    /// wins.
    ///
    /// TUI-specific: SwiftUI can't add to a table's column menu, or say which
    /// column a row's menu was opened in.
    ///
    /// - Parameters:
    ///   - itemType: The type that identifies the table's rows.
    ///   - replacesColumnList: Whether your items take the place of the list
    ///     of columns in a title's menu. `false` by default.
    ///   - menu: Builds the items for the rows the menu acts on and the column
    ///     it was opened in.
    /// - Returns: A view whose tables add the items to their menus.
    nonisolated public func tableColumnMenu<I: Hashable, M: View>(
        forSelectionType itemType: I.Type = I.self,
        replacesColumnList: Bool = false,
        @ViewBuilder menu: @escaping (_ rows: Set<I>, _ column: String?) -> M
    ) -> some View {
        _TableColumnMenuModifier(content: self, replacesColumnList: replacesColumnList, menu: menu)
    }
}

// MARK: - Each member of a group

/// Written on a group, it is round each of the group's members, as
/// `contextMenu(forSelectionType:menu:primaryAction:)` is.
@MainActor extension _TableColumnMenuModifier: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _TableColumnMenuModifier<V, Item, Menu>(
            content: view, replacesColumnList: replacesColumnList, menu: menu)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _TableColumnMenuModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _TableColumnMenuModifier: GridRowProviding where Content: GridRowProviding {}
