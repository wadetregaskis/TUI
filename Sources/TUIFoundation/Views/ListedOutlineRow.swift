//  🖥️ TUI — A Terminal UI framework for Swift
//  ListedOutlineRow.swift
//
//  An `OutlineGroup`'s row among a container's flattened children, and what a
//  list's walk asks of one it took apart among its other rows: its node's id,
//  how deep it sits, and to open or close its branch (OUTLINE-MIXED,
//  2026-12-01). The outline itself is in TUILists; the walks that meet its
//  rows, a list's and a section's, see them only through this.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

/// What an `OutlineGroup`'s flattened row is, whatever it outlines.
@MainActor
package protocol OutlineRowMarking {
    /// Whether the row is one of a list's own rows: its outline was taken
    /// apart by a list's walk, among the list's other rows, and the list's
    /// cursor is its focus. `false` for a row a stack, or any other container,
    /// took apart, which keeps the hand-written rule (``FlattenedRowIDs``).
    var isListedOutlineRow: Bool { get }

    /// The row's node's id, as a `T`, or `nil` where it is not one: what a
    /// list names a listed row by, as it names an outline's rows where the
    /// outline is its whole content.
    func outlineNodeID<T>(as type: T.Type) -> T?

    /// How deep the row's node sits: 0 for a root.
    var outlineDepth: Int { get }

    /// Opens (`true`), closes (`false`) or toggles (`nil`) the row's branch,
    /// and with `includingDescendants` every branch beneath it. Whether
    /// anything moved: `false` for a leaf, and for a branch already so.
    func setOutlineRowExpanded(_ target: Bool?, includingDescendants: Bool) -> Bool

    /// The row's label, without the triangle and indent the outline draws
    /// before it: what a list's Copy reads of the row.
    var outlineLabel: any View { get }
}

extension View {
    /// The label of this row, where it is an outline's row at its outside or inside
    /// single-content wrappers (``OutlineRowMarking/outlineLabel``): what a list's
    /// Copy draws of it. `nil` for any other row, which is copied as it draws.
    package var copiedOutlineLabel: (any View)? {
        throughWrappers(self, as: (any OutlineRowMarking).self)?.outlineLabel
    }
}

extension ChildView {
    /// This child, where it is a row a list's walk took an outline apart into
    /// (``OutlineRowMarking/isListedOutlineRow``), seen through the wrappers the
    /// splice puts round a modified provider's members; `nil` for any other child.
    /// Asked only of a keyed child: an outline's rows are keyed by their nodes, so
    /// a hand-written row costs one test.
    package var listedOutlineRow: (any OutlineRowMarking)? {
        guard identityChildKey != nil, let row = throughWrappers(wrappedView, as: (any OutlineRowMarking).self),
            row.isListedOutlineRow
        else { return nil }
        return row
    }
}

/// A row a list's walk took an outline apart into, among its other rows:
/// where it stands among the walk's rows, the row, and the id the list names
/// it by, asked when a key wants it.
@MainActor
package struct ListedOutlineRow<ID: Hashable> {
    /// Its place among the rows of the walk that found it.
    package let place: Int
    package let row: any OutlineRowMarking
    package let id: AskedRowID<ID>

    package init(place: Int, row: any OutlineRowMarking, id: AskedRowID<ID>) {
        self.place = place
        self.row = row
        self.id = id
    }
}
