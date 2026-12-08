//  🖥️ TUI — A Terminal UI framework for Swift
//  GridLattice+Guides.swift
//
//  Where a grid's cells sit in their boxes when some of them set an explicit
//  alignment guide: the cells of a column on one line, and those of a row.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Guide Seats

/// Where the cells a guide places sit in their boxes, by row and by the cell's
/// place in its row: an x within its column's box, a y within its row's.
/// `nil` for a cell its alignment's default places, which is every cell of a
/// column (or row) where no cell sets the guide it aligns on.
struct GridGuideSeats {
    var x: [[Int?]]
    var y: [[Int?]]
}

extension GridLattice {
    /// One cell as the guide arithmetic needs it.
    struct GuideCell {
        /// Whether its type can hold a guide at all (`ChildView/providesAlignmentGuide`).
        let providesGuide: Bool
        /// Whether a ``View/gridCellAnchor(_:)`` places it, which beats a guide.
        let isAnchored: Bool
        /// Its size at its box, as it is drawn.
        let size: ViewSize
    }

    /// The furthest a guide moves a cell from its box: as far as a stack's
    /// run is allowed to push a view (`AlignmentGuideRun.maximumPush`'s
    /// default), past which a grid's canvas draws nothing of it anyway.
    static let guideReach = 1 << 20

    // Probe: Tools/SwiftUIProbes/Grid narrower than its columns/h76.out, case C.
    /// Where each cell sits when some cell in its column (or row) sets an
    /// explicit value for the guide that column (or row) aligns on — `nil`
    /// when no cell can hold a guide, so a grid without one pays a `Bool` read
    /// a cell.
    ///
    /// SwiftUI's grid, measured: a column's cells are put with their guides
    /// on one line, as a `VStack`'s children are, and that run as a whole sits
    /// in the column's box where the alignment puts a view of the run's width
    /// — its leading edge on the box's for `.leading`, its trailing edge on
    /// the box's for `.trailing` (and for a custom guide whose default is
    /// trailing), its middle on the box's for `.center` — even where the run
    /// is wider than the box. The guides do not widen the column: a cell they
    /// push out of its box is drawn over the gap and the next column, or past
    /// the grid's edge, outside the grid, as SwiftUI's is
    /// (`FrameBuffer.compositeGuidedCell(_:at:inWidth:height:isMeasuring:)`). A
    /// row's cells do the same down the row's height. Leading guides 0, 2 and
    /// -1 on cells 3, 5 and 4 wide put them at 2, 0 and 3 in a column of 5.
    /// A cell's ``View/gridCellAnchor(_:)`` beats the guides, as it beats
    /// every other alignment; a cell spanning columns, or a child spanning the
    /// grid, is in no column's run.
    ///
    /// - Parameters:
    ///   - spans: Each row's cells' spans.
    ///   - spansFullWidth: Whether each row is one child spanning the grid.
    ///   - rowAlignments: Each row's own vertical alignment, if any.
    ///   - gridAlignment: The grid's alignment.
    ///   - cell: A cell as the guide arithmetic needs it.
    ///   - horizontalGuide: A cell's value for a horizontal guide at its size,
    ///     and whether the cell set it.
    ///   - verticalGuide: The same for a vertical guide.
    func guideSeats(
        spans: [[Int]], spansFullWidth: [Bool], rowAlignments: [VerticalAlignment?], gridAlignment: Alignment,
        cell: (CellIndex) -> GuideCell,
        horizontalGuide: (CellIndex, HorizontalAlignment, ViewSize) -> (value: Double, isExplicit: Bool),
        verticalGuide: (CellIndex, VerticalAlignment, ViewSize) -> (value: Double, isExplicit: Bool)
    ) -> GridGuideSeats? {
        var cells: [[GuideCell]] = []
        cells.reserveCapacity(spans.count)
        var anyGuide = false
        for (rowIndex, row) in spans.enumerated() {
            cells.append(row.indices.map { cell(CellIndex(row: rowIndex, cell: $0)) })
            anyGuide = anyGuide || cells[rowIndex].contains(where: \.providesGuide)
        }
        guard anyGuide else { return nil }
        var seats = GridGuideSeats(
            x: spans.map { [Int?](repeating: nil, count: $0.count) },
            y: spans.map { [Int?](repeating: nil, count: $0.count) })

        // Each column's run: its single-column cells, unanchored.
        var members = [[CellIndex]](repeating: [], count: columns.count)
        for (rowIndex, row) in spans.enumerated() where !spansFullWidth[rowIndex] {
            var column = 0
            for (cellIndex, span) in row.enumerated() {
                defer { column += span }
                guard span == 1, column < columns.count, !cells[rowIndex][cellIndex].isAnchored else { continue }
                members[column].append(CellIndex(row: rowIndex, cell: cellIndex))
            }
        }
        for (column, run) in members.enumerated() where run.contains(where: { cells[$0.row][$0.cell].providesGuide }) {
            let alignment = columnAlignment[column] ?? gridAlignment.horizontal
            let guides = run.map { horizontalGuide($0, alignment, cells[$0.row][$0.cell].size) }
            guard guides.contains(where: \.isExplicit) else { continue }
            let offsets = Self.guideRunOffsets(
                guides: guides.map(\.value), sizes: run.map { cells[$0.row][$0.cell].size.width },
                extent: columns[column]
            ) { alignment.defaultPosition(inWidth: $0) }
            for (index, offset) in zip(run, offsets) { seats.x[index.row][index.cell] = offset }
        }

        // Each row's run: all its cells, unanchored.
        for (rowIndex, row) in cells.enumerated() where row.contains(where: \.providesGuide) {
            let alignment = rowAlignments[rowIndex] ?? gridAlignment.vertical
            let run = row.indices.filter { !row[$0].isAnchored }.map { CellIndex(row: rowIndex, cell: $0) }
            let guides = run.map { verticalGuide($0, alignment, row[$0.cell].size) }
            guard guides.contains(where: \.isExplicit) else { continue }
            let offsets = Self.guideRunOffsets(
                guides: guides.map(\.value), sizes: run.map { row[$0.cell].size.height },
                extent: max(1, heights[rowIndex])
            ) { alignment.defaultPosition(inHeight: $0) }
            for (index, offset) in zip(run, offsets) { seats.y[index.row][index.cell] = offset }
        }
        return seats
    }

    /// Each view's offset in a box `extent` long when the views' `guides`
    /// (finite, each within its own view of the matching size) are put on one
    /// line and the run they make is placed in the box by `defaultGuide`, the
    /// alignment's default value for a length: the run's at the run's extent
    /// meets the box's at `extent`. Floored once, held to ``guideReach``.
    static func guideRunOffsets(
        guides: [Double], sizes: [Int], extent: Int, defaultGuide: (Int) -> Double
    ) -> [Int] {
        let reach = Double(guideReach)
        // Past the reach a guide is a runaway, taken as its view's origin, as
        // a stack's run takes it.
        let positions = guides.map { abs($0) <= reach ? $0 : 0 }
        let line = positions.max() ?? 0
        var runExtent = 0.0
        for (position, size) in zip(positions, sizes) { runExtent = max(runExtent, line - position + Double(size)) }
        let start = defaultGuide(extent) - defaultGuide(Int(cells: runExtent.rounded(.up)))
        return positions.map { position in
            let offset = (start + line - position).rounded(.down)
            return Int(cells: min(max(offset.isFinite ? offset : 0, -reach), reach))
        }
    }
}
