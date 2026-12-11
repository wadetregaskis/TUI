//  🖥️ TUI — A Terminal UI framework for Swift
//  GridSpannedFlexibleWidthTests.swift
//
//  Verifies that a multi-column spanned cell with flexible width makes the
//  covered grid columns flexible when none already fills, while respecting any
//  column in the span that already carries a single-column filling cell.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
import TUIGrid
@testable import TUITestSupport

@MainActor
@Suite("Grid spanned cell width flexibility")
struct GridSpannedFlexibleWidthTests {

    @Test("A multi-column spanned width-flexible cell expands its grid to the proposed width")
    func spannedFlexibleCellExpandsGrid() {
        let context = makeRenderContext(width: 30, height: 10)
        let grid = Grid(horizontalSpacing: 1) {
            GridRow {
                Text("Left")
                Text("Right")
            }
            GridRow {
                Text("Span")
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .gridCellColumns(2)
            }
        }

        let measured = measureChild(
            grid,
            proposal: ProposedViewSize(width: 30, height: 10),
            context: context)
        #expect(measured.isWidthFlexible, "spanned flexible cell must make Grid width-flexible")
        #expect(measured.width == 30)

        let lines = renderToBuffer(grid, context: context).lines.map(\.stripped)
        #expect(lines.count >= 2)
        #expect(lines[1].hasSuffix("Span") && lines[1].count == 30, "expected trailing Span at col 30, got |\(lines[1])|")

        // A naturally narrow flexible cell (Spacer / frame(maxWidth: .infinity) from 0) also
        // expands the grid from 10 to 30 when spanning both columns.
        let dividerGrid = Grid(horizontalSpacing: 1) {
            GridRow {
                Text("Left")
                Text("Right")
            }
            GridRow {
                Divider().gridCellColumns(2)
            }
        }
        let dividerMeasured = measureChild(
            dividerGrid,
            proposal: ProposedViewSize(width: 30, height: 10),
            context: context)
        #expect(dividerMeasured.isWidthFlexible)
        #expect(dividerMeasured.width == 30)
        let dividerLines = renderToBuffer(dividerGrid, context: context).lines.map(\.stripped)
        #expect(dividerLines.count >= 2 && dividerLines[1].count == 30, "divider row: |\(dividerLines)|")
    }

    @Test("When a covered column already fills, only that column absorbs extra width under a spanned flexible cell")
    func spannedFlexibleCellPreservesExistingFillingColumn() {
        let context = makeRenderContext(width: 20, height: 10)
        let grid = Grid(horizontalSpacing: 1) {
            GridRow {
                Text("L")
                Text("R").frame(maxWidth: .infinity, alignment: .trailing)
                Text("End")
            }
            GridRow {
                Text("Header").frame(maxWidth: .infinity, alignment: .leading).gridCellColumns(2)
                Text("3")
            }
        }

        let lines = renderToBuffer(grid, context: context).lines.map(\.stripped)
        // Column 0 ("L" width 1) stays at x=0, not stretched past its width because column 1 already fills.
        // Wait: "Header" (len 6) + col2 ("End" len 3) + gaps: col0 + col1 >= 6 -> col0 stays 1 ("L" at 0), gap at 1, col1 expands to fit R right-aligned before "End".
        #expect(lines[0].hasPrefix("L "), "fixed col 0 unexpectedly grew: |\(lines[0])|")
        #expect(lines[0].hasSuffix("R End") && lines[0].count == 20, "row 0: |\(lines[0])|")
    }
}
