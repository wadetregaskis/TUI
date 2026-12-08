//  🖥️ TUI — A Terminal UI framework for Swift
//  GridCore+Guides.swift
//
//  A `Grid`'s cells placed by the explicit alignment guides they set
//  (``GridLattice/guideSeats(spans:spansFullWidth:rowAlignments:gridAlignment:cell:horizontalGuide:verticalGuide:)``).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

@MainActor extension _GridCore {
    /// Where the guides some of these cells set put each cell in its box, each
    /// measured at its box as it is drawn; `nil` when no cell can hold a
    /// guide, which costs a `Bool` read a cell.
    func guideSeats(_ rows: [Row], lattice: GridLattice, context: RenderContext) -> GridGuideSeats? {
        guard rows.contains(where: { $0.cells.contains(where: \.providesAlignmentGuide) }) else { return nil }
        let width = lattice.totalWidth
        let sizes: [[ViewSize]] = rows.enumerated().map { rowIndex, row in
            var column = 0
            return zip(row.cells, row.spans).map { cell, span in
                defer { column += span }
                let boxWidth = max(0, row.spansFullWidth ? width : lattice.boxWidth(fromColumn: column, span: span))
                return cell.measure(
                    proposal: ProposedViewSize(width: boxWidth, height: max(1, lattice.heights[rowIndex])),
                    context: context)
            }
        }
        return lattice.guideSeats(
            spans: rows.map(\.spans), spansFullWidth: rows.map(\.spansFullWidth), rowAlignments: rows.map(\.alignment),
            gridAlignment: alignment,
            cell: { index in
                let cell = rows[index.row].cells[index.cell]
                return GridLattice.GuideCell(
                    providesGuide: cell.providesAlignmentGuide, isAnchored: cell.gridCellAnchor != nil,
                    size: sizes[index.row][index.cell])
            },
            horizontalGuide: { index, guide, size in
                rows[index.row].cells[index.cell].guide(guide, width: size.width, height: size.height, context: context)
            },
            verticalGuide: { index, guide, size in
                rows[index.row].cells[index.cell].guide(guide, width: size.width, height: size.height, context: context)
            })
    }

    /// Whether the guides put each cell, in the order the cells are drawn
    /// (row by row), where its alignment's default would not; empty when
    /// nothing is guided.
    func guidedCells(_ seats: GridGuideSeats?) -> [Bool] {
        guard let seats else { return [] }
        return zip(seats.x, seats.y).flatMap { x, y in zip(x, y).map { $0 != nil || $1 != nil } }
    }
}

// MARK: - Drawing a Guided Cell's Overhang

extension FrameBuffer {
    // Decisions B-GUIDE-1 (a stack draws a run of guides past its edge). Probe:
    // Tools/SwiftUIProbes/Grid narrower than its columns/h76.out, case C. Owner's ruling H76-OVERHANG (a),
    // 2026-11-28: a guided cell overhangs the grid, as SwiftUI's does.
    /// `cell` composited at `seat` on a grid's canvas `width` by `height`,
    /// where a guide placed it: what lies past the canvas is drawn past it, at
    /// the cell's place in the stacking order (``splitPlacing(at:inWidth:height:)``),
    /// as a stack draws a run of guides wider than it
    /// (`placedHorizontallyDrawingOverhang(inWidth:offset:isMeasuring:)`),
    /// rather than cut at the grid's edge. A measure pass draws nothing past
    /// the canvas: it keeps the part inside.
    ///
    /// SwiftUI's grid draws such a cell outside its frame (measured), and TUI's
    /// matches it. A `.clipped()` on the grid still cuts it there, as it cuts
    /// a stack's.
    mutating func compositeGuidedCell(
        _ cell: FrameBuffer, at seat: (x: Int, y: Int), inWidth width: Int, height: Int, isMeasuring: Bool
    ) {
        guard !cell.fits(at: seat, inWidth: width, height: height) else {
            composite(with: cell, at: seat)
            return
        }
        let placement = cell.splitPlacing(at: seat, inWidth: width, height: height)
        composite(
            with: isMeasuring ? placement.inside : placement.insideCarryingOverflow, at: placement.insideOrigin)
    }
}
