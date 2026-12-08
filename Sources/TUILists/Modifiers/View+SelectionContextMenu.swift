//  🖥️ TUI — A Terminal UI framework for Swift
//  View+SelectionContextMenu.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIView

// MARK: - The modifier

/// The view `contextMenu(forSelectionType:menu:primaryAction:)` returns: its
/// content, with the menu in the environment for the list or table inside.
struct _SelectionContextMenuModifier<Content: View, Item: Hashable, Menu: View> {
    let content: Content
    let menu: (Set<Item>) -> Menu
    let primaryAction: ((Set<Item>) -> Void)?

    /// The menu the container reads, kept across bodies so it keeps one
    /// identity. A class held in `@State`, refreshed in place: the same shape
    /// `.searchable` gives `\.dismissSearch`.
    @State private var reference = SelectionContextMenu()

    @MainActor var body: some View {
        reference.refresh(menu: menu, primaryAction: primaryAction)
        return content.environment(
            \.selectionContextMenu,
            SelectionContextMenuReference(menu: reference, hasPrimaryAction: primaryAction != nil))
    }
}
extension _SelectionContextMenuModifier: View {}

extension View {
    /// Adds an item-based context menu to a view: one menu for the rows of the
    /// `List` or ``Table`` it wraps, built from the rows it acts on.
    ///
    /// ```swift
    /// List(items, selection: $selection) { Text($0.name) }
    ///     .contextMenu(forSelectionType: Item.ID.self) { ids in
    ///         if ids.isEmpty {
    ///             Button("New Item") { … }
    ///         } else {
    ///             Button("Delete \(ids.count)", role: .destructive) { … }
    ///         }
    ///     } primaryAction: { ids in
    ///         open(ids)
    ///     }
    /// ```
    ///
    /// The set the closures receive, as measured on macOS:
    ///
    /// - a secondary click on a **selected** row: the whole selection;
    /// - on a row that is **not** selected: that row alone, the selection
    ///   untouched;
    /// - on the container's **empty** space: no rows, whatever is selected.
    ///   A table's column header is not its empty space: a right-click there
    ///   goes on to a menu around the table, as on macOS.
    ///
    /// A secondary click is a right-click, or a Ctrl-click where the terminal
    /// takes the right button for itself (iTerm2 does by default) — on a list
    /// or table with a menu, Ctrl-click is the menu's, as on macOS; Option-click
    /// still toggles a row's selection. From the keyboard, **Shift+F10** (or
    /// the Menu key, where the terminal reports it) opens the menu on the
    /// cursor row by the same rule. A menu that builds nothing
    /// for a set does not open, and the click that asked for it is spent all
    /// the same — its release selects nothing.
    ///
    /// While the container has this menu, it answers every secondary click on
    /// its rows: a `.contextMenu` on a row's view, or a `TableRow`'s own,
    /// does not open — as on macOS, where the selection menu wins.
    ///
    /// `primaryAction` runs on a double-click on a row and on Return with the
    /// container focused, with the set the same rule gives for that row — the
    /// row double-clicked (its first click having selected it), or the cursor
    /// row. With a primary action, Return activates and Space still selects.
    /// A container whose rows are not identified by `I`, and a `List` with no
    /// selection binding (measured on macOS), take neither the menu nor the
    /// action, and leave their rows' own menus be.
    ///
    /// The cursor row is where the arrows went, which by default in TUI is not
    /// the selection: TUI keeps a keyboard cursor apart from the selection,
    /// and the arrows move only the cursor. So from the keyboard the closures
    /// get the cursor row alone, or the whole selection where the cursor row
    /// is selected, while an action that
    /// reads the selection binding itself, such as an `onDeleteCommand`'s,
    /// acts on the selection. Add ``View/selectionFollowsCursor(_:)`` for the
    /// arrows to select as they move, as on macOS, where the cursor is the
    /// selection.
    ///
    /// - Parameters:
    ///   - itemType: The identifier type of the rows; it must match the
    ///     container's selection type.
    ///   - menu: Builds the menu for the set of rows it acts on — empty for
    ///     a click on no row. Return nothing to show no menu.
    ///   - primaryAction: Performed on the rows a double-click or Return
    ///     acts on.
    /// - Returns: A view whose list or table shows the menu.
    nonisolated public func contextMenu<I: Hashable, M: View>(
        forSelectionType itemType: I.Type = I.self,
        @ViewBuilder menu: @escaping (Set<I>) -> M,
        primaryAction: ((Set<I>) -> Void)? = nil
    ) -> some View {
        _SelectionContextMenuModifier(content: self, menu: menu, primaryAction: primaryAction)
    }
}

// MARK: - Each Member of a Group

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// SwiftUI puts a modifier written on a group round each of its members, so
/// the container round the group still lays out, lists or lays out as form
/// rows each member, this modifier on each.
@MainActor extension _SelectionContextMenuModifier: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _SelectionContextMenuModifier<V, Item, Menu>(content: view, menu: menu, primaryAction: primaryAction)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _SelectionContextMenuModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _SelectionContextMenuModifier: GridRowProviding where Content: GridRowProviding {}
