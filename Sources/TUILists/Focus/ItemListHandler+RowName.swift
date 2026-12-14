//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+RowName.swift
//
//  What a `List` or `Table` knows a row by from frame to frame: its id, or in
//  a `List` with no selection, the id the row says it is. Such a list is
//  keyed by `Int` (`_ListCore+Selectionless.swift`), so the id its selection names a `ForEach` row over
//  strings or UUIDs by is the row's place, which a row inserted above changes:
//  the cursor, the top row and a `.row` anchor that followed their rows by it
//  stayed where they were, on whichever row came to their places
//  (PLAIN-LIST-IDS, 2026-11-30).
//
//  Created by Wade Tregaskis
//  License: MIT

extension ItemListHandler {
    /// What a row is known by from frame to frame: what the cursor
    /// (``followCursorRow(from:ownMovePending:)``), the top row
    /// (``holdTopRow()``) and a `.row` anchor (``applyRowAnchorHold()``) find
    /// their rows by when the rows change.
    enum RowName: Hashable {
        /// The row's id (``id(at:)``): in a list or table with a selection,
        /// and for a row of a list with none that says no id of its own.
        case id(SelectionValue)

        /// The id the row says it is (``rowOwnIDAt``), in a list with no
        /// selection.
        case own(AnyHashable)
    }

    /// The name of the row at `index`, or `nil` for a row with none (a
    /// section's header) and past the rows. One id read in a list with a
    /// selection; in one without, a read of the row's box, and of its id only
    /// for a row that says none.
    func rowName(at index: Int) -> RowName? {
        if let rowOwnIDAt, index >= 0, index < itemCount, let own = rowOwnIDAt(index) { return .own(own) }
        return id(at: index).map(RowName.id)
    }

    /// The index of the row named `name`, looked for outward from `origin`
    /// first and then everywhere, as ``index(of:near:)`` looks for an id —
    /// which answers for an id in a list that knows its rows by their ids.
    /// `nil` when no row has it.
    func index(ofName name: RowName, near origin: Int) -> Int? {
        if rowOwnIDAt == nil, case .id(let id) = name { return index(of: id, near: origin) }
        for distance in 0...64 {
            for candidate in distance == 0 ? [origin] : [origin - distance, origin + distance]
            where rowName(at: candidate) == name {
                return candidate
            }
        }
        return (0..<itemCount).first { rowName(at: $0) == name }
    }
}
