//  🖥️ TUI — A Terminal UI framework for Swift
//  GridNegativeSpacingTests.swift
//
//  A negative spacing in a grid: rows pulled up over the rows before them, the
//  later row on top, as a column's children are; columns held apart (hunt
//  H-20, SCROLL-16).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIGrid
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("Negative spacing in a grid")
struct GridNegativeSpacingTests {
    private func context() -> RenderContext {
        makeBareRenderContext(width: 20, height: 10).isolatingRenderCache()
    }

    @Test("Rows pulled up are drawn over the rows above, measured as drawn, and clicked where drawn")
    func pulledRows() {
        let grid = Grid(alignment: .leading, verticalSpacing: -1) {
            GridRow { Text("a\na") }
            GridRow { Button("b") {} }
            GridRow { Button("c") {} }
        }
        let measured = measureChild(grid, proposal: .unspecified, context: context())
        let buffer = renderToBuffer(grid, context: context())
        let rows = buffer.lines.map(\.stripped)
        #expect(measured.height == 2)
        #expect(rows.count == 2, "\(rows)")
        #expect(rows.first?.hasPrefix("a") == true, "\(rows)")
        #expect(rows.last?.contains("c") == true, "the last row on top: \(rows)")
        // The buttons', and the shield the later one puts over the earlier.
        #expect(buffer.hitTestRegions.count == 3)
        #expect(
            buffer.hitTestRegions.allSatisfy { $0.offsetY == 1 }, "each region on the row its button is drawn on")
    }

    /// As SwiftUI's (`Tools/SwiftUIProbes/Overlapping children in a stack
    /// (OVERLAP-CLEAR)/overlapclear.out`).
    @Test("A row pulled up covers the row above only where it draws")
    func pulledRowsShowThrough() {
        let grid = Grid(alignment: .leading, verticalSpacing: -1) {
            GridRow { Text("abcdef") }
            GridRow { Text("X  Y") }
        }
        #expect(renderToBuffer(grid, context: context()).lines.map(\.stripped) == ["XbcYef"])
    }

    @Test("A negative column spacing is held at zero: the columns never go below nothing")
    func columnsHeldApart() {
        let grid = Grid(horizontalSpacing: -5) {
            GridRow {
                Text("ab")
                Text("cd")
            }
        }
        let measured = measureChild(grid, proposal: .unspecified, context: context())
        let buffer = renderToBuffer(grid, context: context())
        #expect(measured.width == 4)
        #expect(buffer.lines.map(\.stripped) == ["abcd"])
    }

    @Test("A lazy grid's lines pulled past the content never make it shorter than nothing")
    func lazyGridAlong() {
        let grid = LazyVGrid(columns: [GridItem(.fixed(2))], spacing: -3) {
            Text("a")
            Text("b")
        }
        let measured = measureChild(grid, proposal: .unspecified, context: context())
        #expect(measured.height == 1)
    }

    @Test("A lazy grid's negative track spacing never reports a negative size or collapses to zero")
    func lazyGridNegativeTrackSpacingNeverGoesNegativeOrVanishes() {
        let grid = LazyVGrid(columns: [GridItem(.fixed(2), spacing: -5), GridItem(.fixed(2))]) {
            Text("ab")
            Text("cd")
        }
        let unconstrained = measureChild(grid, proposal: .unspecified, context: context())
        let constrained = measureChild(grid, proposal: ProposedViewSize(width: 20, height: 10), context: context())
        let buffer = renderToBuffer(grid, context: context())
        #expect(unconstrained.width == 2 && unconstrained.height == 1, "unconstrained: \(unconstrained)")
        #expect(constrained.width == 2 && constrained.height == 1, "constrained: \(constrained)")
        #expect(buffer.lines.map(\.stripped).first?.hasPrefix("cd") == true, "\(buffer.lines.map(\.stripped))")

        // Also check when an earlier line/track is taller/wider than a later overlapped one.
        let tallerFirst = LazyVGrid(columns: [GridItem(.fixed(2))], spacing: -5) {
            Text("a\nb\nc\nd")
            Text("x")
        }
        let tallSize = measureChild(tallerFirst, proposal: .unspecified, context: context())
        #expect(tallSize.height == 4, "earlier 4-row line still spans 4 rows: \(tallSize)")
    }

    @Test("GridLattice.totalHeight with negative spacing keeps the tallest row's bottom edge")
    func gridLatticeNegativeSpacingDoesNotClipEarlierTallerRow() {
        let rows = [10, 1].map { height in
            GridLattice.Row(
                cells: [
                    GridLattice.Cell(
                        span: 1, size: ViewSize(width: 4, height: height),
                        columnAlignment: nil, unsizedAxes: [])
                ],
                spansFullWidth: false)
        }
        let lattice = GridLattice(rows: rows, horizontalSpacing: 0)
        #expect(lattice.totalHeight(spacing: -5) == 10)
    }
}
