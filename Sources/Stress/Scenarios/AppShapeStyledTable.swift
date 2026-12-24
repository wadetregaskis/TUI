//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapeStyledTable.swift
//
//  A process list: a table whose every cell is a `Text` in a style of its own,
//  some of them views, and whose rows' ids are an enum's. The values change at
//  every frame, so every row on screen is drawn again: the price of a row's cells,
//  each of which is a view to render rather than a string to lay out.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

/// A line of the list, whose figures change with the tick.
private struct StyledRow: Identifiable {
    /// A process, or a group of them: an id that spells itself by reflection.
    enum ID: Hashable {
        case process(Int32)
        case group(name: String)
    }

    let id: ID
    let number: Int
    let name: String
    let load: Int
}

/// The page: 40 rows of eight columns, all but the first two changing each frame.
struct StyledTableApp: View {
    let seed: UInt64

    var body: some View {
        TimelineView(.animation) { timeline in
            let tick = Int(timeline.date.timeIntervalSinceReferenceDate * 60)
            Table(rows(tick)) {
                TableColumn("PID") { (row: StyledRow) in Text(verbatim: "\(row.number)").foregroundStyle(.secondary) }
                TableColumn("Name") { (row: StyledRow) in
                    HStack(spacing: 1) {
                        Text(verbatim: row.load > 60 ? "!" : " ").foregroundStyle(.red)
                        Text(verbatim: row.name).bold()
                    }
                }
                TableColumn("CPU") { (row: StyledRow) in Text(verbatim: "\(row.load)%").foregroundStyle(row.load > 60 ? .red : .green) }
                TableColumn("Memory") { (row: StyledRow) in Text(verbatim: "\(row.load * 7) MB").foregroundStyle(.blue) }
                TableColumn("Threads") { (row: StyledRow) in Text(verbatim: "\(row.load / 3)").foregroundStyle(.secondary) }
                TableColumn("Read") { (row: StyledRow) in Text(verbatim: "\(row.load * 3) KB").foregroundStyle(.secondary) }
                TableColumn("Written") { (row: StyledRow) in Text(verbatim: "\(row.load * 5) KB").foregroundStyle(.secondary) }
                TableColumn("State") { (row: StyledRow) in Text(verbatim: row.load > 30 ? "running" : "idle").foregroundStyle(.cyan) }
            }
        }
    }

    private func rows(_ tick: Int) -> [StyledRow] {
        (0..<40).map { index in
            let name = String(Synth.sentence(mix(seed, index), words: 2).prefix(18))
            return StyledRow(
                id: index.isMultiple(of: 5) ? .group(name: name + String(index)) : .process(Int32(index)), number: 100 + index * 37,
                name: name, load: Int(mix(seed, index &+ tick) % 100))
        }
    }
}
