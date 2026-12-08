//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+LandingAsk.swift
//
//  The cursor keys asking a row no frame has drawn whether it refuses
//  selection before they land on it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

/// What one cursor key has asked the rows of a `List` so far: the rows it had
/// built to learn whether they refuse selection, and how many it builds the
/// next time it has to ask.
///
/// A key walks past `.selectionDisabled()` rows until one takes the cursor.
/// A row a frame drew reported as it drew, and a refusing row is kept by
/// ``RowRefusalMemory``; any other row is asked by building it as a measure,
/// which draws nothing (``ItemListHandler/learnRefusals(of:evenIfKept:)``).
/// Each ask republishes what the list knows, which costs as much as the rows
/// it keeps, so a long run of refusing rows is asked a stretch at a time, one
/// row first and twice as many each time after, to at most
/// ``LandingAsk/longestStretch``: a run of ten thousand refusing rows costs
/// about a hundred and sixty republishes, not ten thousand.
struct LandingAsk {
    /// The most rows one ask builds. Past the row the cursor lands on, the
    /// stretch may have built up to one fewer than this that the key did not
    /// need; they are rows next to the cursor, which the next frame draws or
    /// the next key asks.
    static let longestStretch = 64

    /// The rows this key has asked already: none of them is asked twice.
    private(set) var asked = IndexSet()

    /// How many rows the next ask builds.
    private var stretch = 1

    /// The rows to ask next for a walk standing on `index` and moving by
    /// `step`: `index` and the rows after it in the walk's direction, up to the
    /// stretch, that this key has not asked, among `count` rows. Empty when
    /// `index` was asked already.
    mutating func nextStretch(at index: Int, step: Int, count: Int) -> IndexSet {
        guard !asked.contains(index) else { return [] }
        var rows = IndexSet()
        var row = index
        while rows.count < stretch, (0..<count).contains(row), !asked.contains(row) {
            rows.insert(row)
            row += step
        }
        asked.formUnion(rows)
        stretch = min(stretch * 2, Self.longestStretch)
        return rows
    }
}

extension ItemListHandler {
    /// Whether the cursor keys ask a row no frame has drawn before landing on
    /// it: in a `List`, which installs a probe over its rows. A `Table` knows
    /// every row's refusals as it builds them, and needs none.
    var asksUndrawnRowsBeforeLanding: Bool { refusalProbe != nil }

    // Owner's ruling (2026-12-06): a key never lands on a selection-disabled row.
    /// Whether the cursor may land on `index`, as ``isLandable(_:)`` answers,
    /// asking the row first where no frame has drawn it and nothing is kept
    /// about it: a key never lands on a
    /// `.selectionDisabled()` row, drawn or not. `step` is the direction the
    /// key's walk goes on in if this row refuses, so the rows asked with it are
    /// the ones the walk reaches next.
    func isLandable(_ index: Int, asking ask: inout LandingAsk, step: Int) -> Bool {
        guard isInLandingSet(index) else { return false }
        if asksUndrawnRowsBeforeLanding {
            let rows = ask.nextStretch(at: index, step: step, count: itemCount)
            learnRefusals(of: rows)
        }
        return !selectionDisabledRows.contains(index)
    }
}
