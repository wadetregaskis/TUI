//  🖥️ TUI — A Terminal UI framework for Swift
//  Table+Compact.swift
//
//  The columns a table shows: those its customization shows, and in a
//  horizontally compact size class, where they do not all fit, as many as do.
//
//  SwiftUI's compact table, on iPhone, shows its first column alone and no
//  headers (decisions B3). TUI's keeps its header and as many columns as fit,
//  the sort column first and then by the app's priority, the first column cut
//  before any other gives way (owner ruling COMPACT-TABLE-1, Q8 (b),
//  2026-12-09). It generalises the file panel's fit (IF1-FIX), whose count
//  this is too (`FilePanelColumns.shown(inWidth:)`).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension Table {
    /// The columns the table shows: those its customisation shows — an empty
    /// customisation still hides the columns whose default visibility is
    /// `.hidden`, as SwiftUI's table does with no binding at all.
    ///
    /// A compact table that has no room for all of them keeps fewer when it is
    /// drawn, where its width is known (`TableColumnFit`).
    var shownColumns: [_TableColumnSpec<Value>] {
        if let customization = columnCustomization?.wrappedValue {
            customization.shownColumns(columns)
        } else if columns.contains(where: { $0.defaultVisibility == .hidden }) {
            columns.filter { $0.defaultVisibility != .hidden }
        } else {
            columns
        }
    }
}

/// How a table too narrow for all of its columns chooses the ones it keeps.
///
/// The first column always stays, and keeps ``firstColumnRoom`` cells, or the
/// room it states, before a column beside it gives way. Beside it, as many of
/// the others as fit, in the order they stay: a table's sort column first,
/// then by their priority (``TableColumnContent/compactPriority(_:)``), then
/// from the left. With room for none of them, the first column stays alone.
package enum TableColumnFit {
    /// The cells a first column that states no ideal width keeps before a
    /// column beside it gives way: room for a name to be told by. A file
    /// panel's names keep as many (`FilePanelColumns.nameRoom`).
    static let firstColumnRoom = 20

    /// How many of the columns beside a first column — `widths` wide, in the
    /// order they stay — fit in `room` cells beside it at `firstRoom` cells,
    /// `spacing` cells apart: the first of them that does not fit, and every
    /// one after it, gives way.
    package static func count(of widths: [Int], beside firstRoom: Int, spacing: Int, in room: Int) -> Int {
        var used = firstRoom
        var count = 0
        for width in widths {
            used += spacing + width
            guard used <= room else { break }
            count += 1
        }
        return count
    }

    /// The columns kept, by their index among `widths`, in their order: the
    /// first always, at `firstRoom`, and as many of the others at their
    /// `widths` as ``count(of:beside:spacing:in:)`` fits — `sortColumn` first,
    /// then the highest of `priorities`, then the leftmost.
    static func kept(
        widths: [Int], firstRoom: Int, priorities: [Double], sortColumn: Int?, spacing: Int, room: Int
    ) -> [Int] {
        guard widths.count > 1 else { return Array(widths.indices) }
        let others = widths.indices.dropFirst().sorted { lhs, rhs in
            if (lhs == sortColumn) != (rhs == sortColumn) { return lhs == sortColumn }
            let lhsPriority = priorities[lhs].isNaN ? 0 : priorities[lhs]
            let rhsPriority = priorities[rhs].isNaN ? 0 : priorities[rhs]
            if lhsPriority != rhsPriority { return lhsPriority > rhsPriority }
            return lhs < rhs
        }
        let count = count(of: others.map { widths[$0] }, beside: firstRoom, spacing: spacing, in: room)
        return [0] + others.prefix(count).sorted()
    }

    /// The cells a first column keeps before a column beside it gives way,
    /// out of `minimum`, the narrowest it is drawn without being cut: a
    /// flexible column's ideal, or ``firstColumnRoom`` where it states none,
    /// within its bounds; any other's width up to ``firstColumnRoom``.
    static func firstRoom(of width: _TableColumnWidth, minimum: Int) -> Int {
        guard case .flexible(_, let ideal, let maximum) = width else {
            return min(minimum, firstColumnRoom)
        }
        return max(minimum, min(ideal ?? firstColumnRoom, maximum ?? .max))
    }
}
