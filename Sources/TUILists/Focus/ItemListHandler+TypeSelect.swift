//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+TypeSelect.swift
//
//  Type select: typing a row's first characters moves a focused list's or
//  table's cursor to it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

extension ItemListHandler: TypeSelectingFocusHandler {
    /// Always, while it holds the focus, as a focused macOS table does —
    /// unless `.typeSelectDisabled()` turned type select off.
    package var takesTypedCharacters: Bool { typeSelected.isEnabled }
}

extension ItemListHandler {
    /// Takes a typed character for type select: adds it to the prefix (or
    /// starts a new one after a pause) and leaves the prefix for the next
    /// render, which knows the rows' text, to find a row for.
    ///
    /// Every printable character but Space, with no Control, Option or ⌘
    /// held, is taken while the control has the focus — as a focused macOS
    /// table takes them, whether or not a row matches. No bare-key binding
    /// hears one meanwhile, TUI's own `q`, `t`, `a` and help key included
    /// (``TypeSelectingFocusHandler``). The row shortcuts are never bare keys,
    /// so none of them is lost to it. Where `.typeSelectDisabled()` turned it
    /// off, nothing is taken, and the key goes on to the next handler.
    ///
    /// - Returns: Whether the key was taken.
    func typeSelect(_ event: KeyEvent) -> Bool {
        guard typeSelected.take(event) else { return false }
        pendingTypeSelect = typeSelected.prefix
        return true
    }

    /// The row `prefix` names: the first, starting at the cursor for a prefix
    /// of more than one character (still typing the same name) and after it
    /// for a first character (the next match), wrapping round, whose text
    /// answers to the prefix (`TypeSelectBuffer.answers(_:to:)`); from the
    /// first row when the cursor is on none (``cursorIsUnplaced``), so the
    /// first row's own letter finds it, as on macOS. `nil` when none does.
    ///
    /// - Parameter text: A row's type-select text, or `nil` for a row type
    ///   select passes over.
    func typeSelectMatch(_ prefix: String, text: (Int) -> String?) -> Int? {
        typeSelectMatch(prefix, columns: 1) { row, _ in text(row) }
    }

    /// ``typeSelectMatch(_:text:)`` over rows of `columns` texts each, a
    /// table's cells: a row answers where any of its cells does, the cells of
    /// a row read in column order before the next row's
    /// (`TypeSelectBuffer.match(_:count:current:columns:text:)`).
    func typeSelectMatch(_ prefix: String, columns: Int, text: (_ row: Int, _ column: Int) -> String?) -> Int? {
        let rows = itemCount
        return TypeSelectBuffer.match(prefix, count: rows, current: cursorBeforeKey, columns: columns) { index, column in
            isLandable(index) ? text(index, column) : nil
        }
    }

    /// Resolves a typed prefix, if one is waiting: moves the cursor to the row
    /// it names and brings that row into view. Called by the render, with the
    /// rows' text; a measure pass leaves the prefix for the render.
    package func resolvePendingTypeSelect(measuring: Bool, text: (Int) -> String?) {
        resolvePendingTypeSelect(measuring: measuring, columns: 1) { row, _ in text(row) }
    }

    /// ``resolvePendingTypeSelect(measuring:text:)`` for rows of `columns`
    /// texts each, a table's cells, any of which a row answers by
    /// (``typeSelectMatch(_:columns:text:)``).
    package func resolvePendingTypeSelect(
        measuring: Bool, columns: Int, text: (_ row: Int, _ column: Int) -> String?
    ) {
        guard !measuring, let prefix = pendingTypeSelect else { return }
        pendingTypeSelect = nil
        guard let match = typeSelectMatch(prefix, columns: columns, text: text) else { return }
        let cursor = cursorBeforeKey
        focusedIndex = match
        ensureFocusedItemVisible()
        followCursor(from: cursor)
    }
}
