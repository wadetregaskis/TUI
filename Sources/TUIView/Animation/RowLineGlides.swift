//  🖥️ TUI — A Terminal UI framework for Swift
//  RowLineGlides.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The rows of a container that composes them as lines (a `List`, a `Table`)
/// moved where their glides have got to (``WindowedRowFade/lineGlides(of:)``):
/// each gliding row's lines drawn its glide's lines off its own, over the
/// lines of the rows there, its own lines left blank, all of it cut to the
/// lines the rows are drawn in — as a lazy stack leaves a gliding row's slot
/// blank and draws its picture where the glide has got to. Empty, nearly
/// always.
package struct RowLineGlides {
    /// The lines the rows are drawn in, which a gliding row is cut to: not
    /// the "N more" lines around them. It may reach past the rows' last
    /// line, where a container has room below its rows for one gliding up
    /// into them from below.
    private let area: Range<Int>
    /// Each gliding row's lines, and how many lines below them it is drawn.
    private var bands: [(lines: Range<Int>, by: Int)] = []

    package init(area: Range<Int>) {
        self.area = area
    }

    package var isEmpty: Bool { bands.isEmpty }

    /// Notes the row whose lines are `lines` drawn `by` lines below them.
    package mutating func add(_ lines: Range<Int>, by: Int) {
        guard by != 0, !lines.isEmpty else { return }
        bands.append((lines, by))
    }

    /// `lines` with the gliding rows moved, their own lines `blank`, and
    /// `blank` lines added below where a row is drawn past the last of them.
    /// Where `columns` is given only a line's first `columns` cells move, and
    /// the rest — a scroll bar beside the rows — stays.
    package func moving(_ lines: [String], blank: String, columns: Int? = nil) -> [String] {
        var moved = lines
        func put(_ text: String, on y: Int) {
            while moved.count <= y { moved.append(blank) }
            guard let columns else {
                moved[y] = text
                return
            }
            moved[y] = text.ansiAwarePrefix(visibleCount: columns) + moved[y].ansiAwareSuffix(droppingVisible: columns)
        }
        for band in bands {
            for y in band.lines where area.contains(y) && lines.indices.contains(y) { put(blank, on: y) }
        }
        for band in bands {
            for y in band.lines where lines.indices.contains(y) {
                let to = y + band.by
                if area.contains(to) { put(lines[y], on: to) }
            }
        }
        return moved
    }

    /// Where what was drawn on line `y` is drawn now: moved with its row's
    /// glide; `nil` where that left the rows' lines, or where a gliding row
    /// is drawn over it.
    package func line(_ y: Int) -> Int? {
        if let band = bands.first(where: { $0.lines.contains(y) }) {
            let moved = y + band.by
            return area.contains(moved) ? moved : nil
        }
        if bands.contains(where: { $0.lines.contains(y - $0.by) }) { return nil }
        return y
    }

    /// The lines of the row whose lines were `lines`, as drawn, and how many
    /// of its first lines its glide cut off at the top: `nil` where none of
    /// it is drawn.
    package func lines(of lines: Range<Int>) -> (lines: Range<Int>, cutAbove: Int)? {
        guard let band = bands.first(where: { $0.lines == lines }) else { return (lines, 0) }
        let top = lines.lowerBound + band.by
        let first = max(area.lowerBound, top)
        let end = min(area.upperBound, top + lines.count)
        return first < end ? (first..<end, first - top) : nil
    }

    /// `runs`, each moved as its first line is (``line(_:)``).
    package func moving(_ runs: [AnimatedCellRun]) -> [AnimatedCellRun] {
        runs.compactMap { run in line(run.offsetY).map { run.shifted(byX: 0, y: $0 - run.offsetY) } }
    }

    /// `regions`, each moved as its first line is (``line(_:)``), a moved one
    /// cut to the rows' lines.
    package func moving(_ regions: [OpacityRegion]) -> [OpacityRegion] {
        regions.compactMap { region in
            guard let y = line(region.offsetY) else { return nil }
            guard y != region.offsetY else { return region }
            return region.shifted(byX: 0, y: y - region.offsetY).clipped(
                toColumns: region.offsetX..<(region.offsetX + region.width), rows: area)
        }
    }
}
