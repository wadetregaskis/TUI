//  🖥️ TUI — A Terminal UI framework for Swift
//  Table+Menus.swift
//
//  What a table's two menus hold: the column menu, opened from the header,
//  and the row menu, where the table adds items to it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUILists
import TUIView

/// A table's column menu: "Hide" for the column it was opened on, then the
/// app's own items for it, then every column with a mark while it is shown,
/// then Copy and Copy As where the table offers them. A divider goes between
/// each group and the next, and none round a group that isn't there.
struct _TableColumnMenu: View {
    /// One column's row: its title, whether it is shown, and what choosing it
    /// does — `nil` for a column whose visibility may not change.
    struct Entry {
        let title: String
        let isShown: Bool
        let toggle: (() -> Void)?
    }

    /// The "Hide" row: its action is `nil` when the column may not be hidden.
    /// A struct, not a tuple: Swift 6.4 on Windows crashes on an optional
    /// tuple that holds a closure.
    struct Hide {
        let title: String
        let action: (() -> Void)?
    }

    /// The "Hide" row, when the menu was opened on a column.
    let hide: Hide?

    /// What `tableColumnMenu(forSelectionType:replacesColumnList:menu:)` adds, or `nil` where it
    /// draws nothing.
    let added: AnyView?

    let entries: [Entry]

    /// Copy and Copy As, or `nil` where the table does not offer them.
    let copy: _TableCopyMenuItems?

    var body: some View {
        if let hide {
            Button(hide.title) { hide.action?() }
                .disabled(hide.action == nil)
        }
        if let added {
            if hide != nil { Divider() }
            _RowMenuItems(items: added)
        }
        if !entries.isEmpty, hide != nil || added != nil { Divider() }
        ForEach(entries.indices, id: \.self) { index in
            let entry = entries[index]
            Toggle(entry.title, isOn: Binding(get: { entry.isShown }, set: { _ in entry.toggle?() }))
                .disabled(entry.toggle == nil)
        }
        if let copy {
            if !entries.isEmpty || added != nil { Divider() }
            copy
        }
    }
}

/// A table's row menu where the table adds to it: the menu of the row or the
/// selection, then the app's items for the column, then Copy and Copy As, with
/// a divider between each group and the next.
struct _TableRowMenu: View {
    /// The selection menu's items or the row's own, or `nil` where they draw
    /// nothing.
    let own: AnyView?

    /// What `tableColumnMenu(forSelectionType:replacesColumnList:menu:)` adds, or `nil` where it
    /// draws nothing.
    let added: AnyView?

    /// Copy and Copy As, or `nil` where the table does not offer them.
    let copy: _TableCopyMenuItems?

    var body: some View {
        if let own { _RowMenuItems(items: own) }
        if let added {
            if own != nil { Divider() }
            _RowMenuItems(items: added)
        }
        if let copy {
            if own != nil || added != nil { Divider() }
            copy
        }
    }
}

// MARK: - Which column was clicked

extension _TableColumnSpec {
    // Where a click between two columns goes, and one below the rows or past
    // the columns: as AppKit's `column(at:)` answers, by which `clickedColumn`
    // goes (`Tools/SwiftUIProbes/Table column at a point/`).
    /// The identifier of the column `x` is in, among `columns` as they are
    /// drawn, `widths` wide and `spacing` apart, the first starting at `left`.
    /// The gap between two is the nearer one's, an odd middle cell the left
    /// one's. `nil` before the first column, past the last, and for one with
    /// no identifier.
    static func identifier(
        atX x: Int, among columns: [Self], widths: [Int], left: Int, spacing: Int
    ) -> String? {
        guard x >= left else { return nil }
        let count = min(columns.count, widths.count)
        var end = left
        for index in 0..<count {
            end += widths[index]
            let gapOwned = index < count - 1 ? (spacing + 1) / 2 : 0
            if x < end + gapOwned { return columns[index].customizationID }
            end += spacing
        }
        return nil
    }
}
