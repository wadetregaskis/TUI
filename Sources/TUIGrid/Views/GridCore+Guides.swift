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
}
