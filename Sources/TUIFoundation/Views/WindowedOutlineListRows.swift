//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowedOutlineListRows.swift
//
//  Rows as a `List` reads them, windowed: how many, what each is called, and a
//  row's box made only when the list walks to it. Here rather than beside
//  `OutlineGroup` so that a `Section` holding an outline can hand its rows to
//  the list windowed, as the outline alone does, and one holding a loop too.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - The rows, windowed

/// An outline's rows, or a section's loop's, as a `List` reads them: how many,
/// what each is called, and a row's box, made only when asked for.
///
/// What ``WindowedListRowExtractor`` is to a `ForEach` that is a list's whole
/// content, for rows that need a context to answer: an outline's depend on
/// which of its branches are open, which is state at its identity, and a
/// section's loop's on where among the list's rows the section stands.
package struct WindowedListRows<RowID: Hashable> {
    /// The rows that show.
    package let count: Int

    /// The id the list knows row `index` by, or `nil` where neither the node's
    /// id nor the index can be one.
    package let rowID: (Int) -> RowID?

    /// Row `index`'s box, made on the call.
    package let make: (Int) -> LazyListRowContent

    /// Version signature of the rows when they can be compared across passes.
    package let signature: AnyEquatableBox?

    /// Row `index`'s own identity, independent of the list's `RowID`.
    package let ownIDAt: ((Int) -> AnyHashable)?

    /// Row `index`'s scroll key, matching `ownIDAt`.
    package let ownKeyAt: ((Int) -> String)?

    /// The concrete type of the ids returned by `ownIDAt`.
    package let ownIDType: Any.Type?

    /// O(1) lookup of the first row index matching an `ownIDType` id.
    package let firstRowWithOwnID: ((AnyHashable) -> Int?)?

    package init(
        count: Int,
        rowID: @escaping (Int) -> RowID?,
        make: @escaping (Int) -> LazyListRowContent,
        signature: AnyEquatableBox? = nil,
        ownIDAt: ((Int) -> AnyHashable)? = nil,
        ownKeyAt: ((Int) -> String)? = nil,
        ownIDType: Any.Type? = nil,
        firstRowWithOwnID: ((AnyHashable) -> Int?)? = nil
    ) {
        self.count = count
        self.rowID = rowID
        self.make = make
        self.signature = signature
        self.ownIDAt = ownIDAt
        self.ownKeyAt = ownKeyAt
        self.ownIDType = ownIDType
        self.firstRowWithOwnID = firstRowWithOwnID
    }

    /// Every row, each with its box, in order: what the eager rows are. A row
    /// whose id the list cannot name is kept, unselectable, as a `ForEach`'s
    /// is: it draws, and selects nothing.
    @MainActor
    package var all: [ListRow<RowID>] {
        (0..<count).map { index in ListRow(id: rowID(index), content: make(index)) }
    }

    /// These rows, each drawn through `transform`.
    @MainActor
    package func mappingBuffers(_ transform: @escaping (FrameBuffer) -> FrameBuffer) -> Self {
        let make = make
        return Self(
            count: count, rowID: rowID, make: { make($0).mapped(transform) },
            signature: signature, ownIDAt: ownIDAt, ownKeyAt: ownKeyAt,
            ownIDType: ownIDType, firstRowWithOwnID: firstRowWithOwnID)
    }
}

/// A view whose list rows are windowed but need a context to count:
/// `OutlineGroup`.
@MainActor
package protocol WindowedOutlineListRows {
    /// The rows, or `nil` when the outline's windowing is off and the eager
    /// path takes them instead. Rows the list's ids cannot name are rows all
    /// the same, drawn and unselectable (``WindowedListRows/rowID``).
    func windowedListRows<RowID: Hashable>(context: RenderContext) -> WindowedListRows<RowID>?

    /// The type the nodes are identified by, when a list whose selection holds
    /// `RowID` can name none of them, by a node's id or by its index; `nil`
    /// where it can, or where there are no nodes. Asked of the type and the
    /// first node alone, so it builds and installs nothing: what a debug build
    /// names in its warning (`_ListCore.warnSelectionNamesNoRow`).
    func listRowIDTypeNamingNone<RowID: Hashable>(_: RowID.Type) -> Any.Type?
}
