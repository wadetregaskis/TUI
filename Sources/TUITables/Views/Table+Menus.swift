//  🖥️ TUI — A Terminal UI framework for Swift
//  Table+Menus.swift
//
//  What a table's two menus hold: the column menu, opened from the header,
//  and the row menu, where the table adds items to it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIView

/// A table's column menu: "Hide" for the column it was opened on, then every
/// column with a mark while it is shown, then Copy and Copy As where the table
/// offers them.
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

    let entries: [Entry]

    /// Copy and Copy As, or `nil` where the table does not offer them.
    let copy: _TableCopyMenuItems?

    var body: some View {
        if let hide {
            Button(hide.title) { hide.action?() }
                .disabled(hide.action == nil)
            Divider()
        }
        ForEach(entries.indices, id: \.self) { index in
            let entry = entries[index]
            Toggle(entry.title, isOn: Binding(get: { entry.isShown }, set: { _ in entry.toggle?() }))
                .disabled(entry.toggle == nil)
        }
        if let copy {
            if !entries.isEmpty { Divider() }
            copy
        }
    }
}

/// A table's row menu where the table offers Copy: the menu of the row or the
/// selection, when there is one, then Copy and Copy As.
struct _TableRowMenu: View {
    /// The selection menu's items or the row's own, or `nil` for neither.
    let own: AnyView?

    let copy: _TableCopyMenuItems

    var body: some View {
        if let own {
            own
            Divider()
        }
        copy
    }
}
