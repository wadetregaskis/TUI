//  🖥️ TUI — A Terminal UI framework for Swift
//  GridNarrowTests.swift
//
//  A grid offered less width than its columns ask for shares it among them, as
//  an HStack shares a row among its children: SwiftUI's, measured
//  (`Tools/SwiftUIProbes/Grid narrower than its columns/grid.out`). Columns
//  were never squeezed, so the grid was drawn at its full width and clipped:
//  at 5 cells only the first column showed.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
import TUIGrid
@testable import TUITestSupport

/// The probe's grids, in TUI's cells.
@MainActor
@Suite("A grid narrower than its columns")
struct GridNarrowTests {

    private func lines(_ view: some View, width: Int, height: Int = 30) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: height))
            .lines.map { $0.stripped.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
    }

    /// Three columns of text: short words, a sentence that wraps, short words.
    private var threeText: some View {
        Grid(alignment: .topLeading) {
            GridRow { Text("Name"); Text("Description"); Text("Size") }
            GridRow { Text("README"); Text("A longer line of text"); Text("2048 KB") }
        }
    }

    /// Four columns: the third rigid, the fourth filling, its text at its
    /// trailing edge so the column's width shows.
    private var fourColumns: some View {
        Grid(alignment: .topLeading) {
            GridRow {
                Text("Name"); Text("Description"); Text("Size").fixedSize()
                Text("Flex").frame(maxWidth: .infinity, alignment: .trailing)
            }
            GridRow {
                Text("README"); Text("A longer line of text"); Text("2048 KB").fixedSize()
                Text("Wide").frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    @Test("At its ideal width the grid is unchanged")
    func idealWidth() {
        #expect(lines(threeText, width: 36) == ["Name   Description           Size", "README A longer line of text 2048 KB"] as [String])
    }

    /// 20 cells less 2 gaps: the first column, least flexible, is offered 6
    /// and keeps its 6; the third is offered 6 and wraps to 4; the sentence
    /// takes the 8 left. SwiftUI: 6, 7, 5 (its wrapped text counts a trailing
    /// space), and every column shown.
    @Test("Squeezed, every column stays, its text wrapping, as an HStack shares a row")
    func squeezedColumnsWrap() {
        #expect(
            lines(threeText, width: 20) == [
                "Name   Descript Size",
                "       ion",
                "README A longer 2048",
                "       line of  KB",
                "       text",
            ])
    }

    @Test("At 5 cells each column gets one, rather than only the first showing")
    func fiveCells() {
        let drawn = lines(threeText, width: 5)
        #expect(drawn.first == "N D S", "\(drawn)")
    }

    @Test("Under lineLimit(1) a squeezed column truncates and the grid stays two lines")
    func squeezedColumnsTruncate() throws {
        let drawn = lines(threeText.lineLimit(1), width: 20)
        try #require(drawn.count == 2, "\(drawn)")
        #expect(drawn[0].hasPrefix("Name"), "\(drawn)")
        #expect(drawn[0].hasSuffix("Size"), "\(drawn)")
        #expect(drawn[1].contains("…"), "\(drawn)")
    }

    /// The rigid column is dealt first and keeps its 7; the filling column is
    /// dealt last and takes what the others leave. SwiftUI at 40: 6, 11, 7, 13.
    @Test("A rigid column keeps its width, and a filling one takes what is left")
    func rigidAndFilling() {
        #expect(
            lines(fourColumns, width: 40) == [
                "Name   Description  Size            Flex",
                "README A longer     2048 KB         Wide",
                "       line of text",
            ])
        // At 10 the rigid column is all there is room for.
        #expect(lines(fourColumns, width: 10).first?.contains("Size") == true, "\(lines(fourColumns, width: 10))")
    }

    @Test("Wider than its columns, a filling column takes the rest, as SwiftUI's does (23 at 60)")
    func fillingColumnGrows() {
        let drawn = lines(fourColumns, width: 60)
        #expect(drawn[0].count == 60, "\(drawn)")
        #expect(drawn[0].hasSuffix("Flex"), "\(drawn)")
    }

    @Test("The size a squeezed grid reports is the size it draws")
    func measureMatchesRender() {
        for width in [5, 10, 15, 20, 26, 34] {
            let measured = measureChild(
                threeText, proposal: ProposedViewSize(width: width, height: nil),
                context: makeRenderContext(width: 60, height: 30))
            let drawn = renderToBuffer(threeText, context: makeRenderContext(width: width, height: 30))
            #expect(measured.width == drawn.width, "at \(width)")
            #expect(measured.height == drawn.lines.count, "at \(width)")
        }
    }

    // MARK: - Spans (hunt 11-20, SCROLL-5)

    /// The hunt's grid: a 36-character description spanning the last two
    /// columns grows them from 1 and 1 to 18 and 17, so the grid is 40 wide.
    private var spanning: some View {
        Grid(alignment: .leading) {
            GridRow { Text("Key"); Text("A description that spans two columns").gridCellColumns(2) }
            GridRow { Text("a"); Text("b"); Text("c") }
        }
    }

    /// The same description as a child in no row, which spans every column.
    private var fullWidth: some View {
        Grid(alignment: .leading) {
            Text("A description that spans two columns")
            GridRow { Text("Key"); Text("b"); Text("c") }
        }
    }

    /// Under its natural width, the last column was dealt what its one
    /// single-column cell needs, 1, so the grid was 7 wide and the description
    /// wrapped in a box of 3, 14 lines. The span is now asked what it needs at
    /// the width its columns get: offered a box of 26 at 30, it wraps to 24
    /// and 2 lines. SwiftUI's grid offers a span only its columns' equal
    /// shares, 19⅔ at 30, and leaves its offer unused (23 by 3; `h45.out`,
    /// case E); TUI's hands the span what the key column leaves.
    @Test("Squeezed, a column a spanning cell widened is dealt what the cell needs", arguments: [39, 30, 20])
    func squeezedSpan(width: Int) {
        let drawn = renderToBuffer(spanning, context: makeRenderContext(width: width, height: 30))
        #expect(drawn.width <= width, "\(lines(spanning, width: width))")
        #expect(drawn.lines.count <= (width < 30 ? 4 : 3), "\(lines(spanning, width: width))")
    }

    @Test("At 30 the hunt's grid wraps its description once")
    func squeezedSpanText() {
        #expect(lines(spanning, width: 30) == ["Key A description that spans", "    two columns", "a   b" + String(repeating: " ", count: 12) + "c"])
    }

    /// Not a plant: a wrapping full-width child answers the width it wraps to
    /// in the grid's offer, so it was never squeezed. A guard that it stays
    /// so, as SwiftUI's is no wider than its offer (`h45.out`, case E).
    @Test("A wrapping full-width child keeps the grid within its offer", arguments: [35, 30, 20])
    func squeezedFullWidthChild(width: Int) {
        let drawn = renderToBuffer(fullWidth, context: makeRenderContext(width: width, height: 30))
        #expect(drawn.width <= width, "\(lines(fullWidth, width: width))")
        #expect(drawn.lines.count <= 3, "\(lines(fullWidth, width: width))")
    }

    /// A rigid span keeps its width and the column beside it is dealt what is
    /// left: 36 in 39 leaves the key column 2, so "Key" wraps (SwiftUI's
    /// squeezes it to 1 and is 38 wide; `h45.out`, case E). Before, the span
    /// was drawn in a box of 3.
    @Test("Squeezed, a rigid span keeps its width")
    func squeezedRigidSpan() {
        let grid = Grid(alignment: .leading) {
            GridRow { Text("Key"); Color.red.frame(width: 36, height: 1).gridCellColumns(2) }
            GridRow { Text("a"); Text("b"); Text("c") }
        }
        let drawn = renderToBuffer(grid, context: makeRenderContext(width: 39, height: 30))
        #expect(drawn.width == 39, "\(lines(grid, width: 39))")
        #expect(drawn.lines.count == 3, "\(lines(grid, width: 39))")
    }

    @Test("The size a squeezed grid with a span reports is the size it draws")
    func spanMeasureMatchesRender() {
        for view in [AnyView(spanning), AnyView(fullWidth)] {
            for width in [5, 10, 20, 30, 39] {
                let measured = measureChild(
                    view, proposal: ProposedViewSize(width: width, height: nil),
                    context: makeRenderContext(width: 60, height: 30))
                let drawn = renderToBuffer(view, context: makeRenderContext(width: width, height: 30))
                #expect(measured.width == drawn.width, "at \(width)")
                #expect(measured.height == drawn.lines.count, "at \(width)")
            }
        }
    }

    // MARK: - A span's growth (hunt 11-20, H-45's follow-up)

    /// SwiftUI spreads what a span needs past its columns equally over the
    /// columns it covers (`h45.out`, case E: 3, 17½ and 17½ at its ideal
    /// width; a full-width child's over every column, 12⅔, 10⅔ and 10⅔), where
    /// TUI's grid gave all of it to the last, [3, 1, 34]. In whole cells the
    /// cell a division leaves goes to the first columns, as a lazy grid's
    /// track shares do: [3, 18, 17], and [13, 11, 10].
    @Test("A span's growth is spread equally over the columns it covers")
    func spanGrowthSpreads() {
        let gap = { (count: Int) in String(repeating: " ", count: count) }
        #expect(lines(spanning, width: 60) == ["Key A description that spans two columns", "a   b" + gap(18) + "c"])
        #expect(lines(fullWidth, width: 60) == ["A description that spans two columns", "Key" + gap(11) + "b" + gap(11) + "c"])
    }

    /// Squeezed, SwiftUI spreads the span's answer over its columns too
    /// (`h45.out`, case E: 12 and 12 at 39). TUI's grid still hands the span
    /// what the key column leaves (a ruling on that is open, H45-SPAN), and
    /// spreads it the same way: the description wraps to 29 in the box of 35
    /// it is offered, so its columns are 14 and 13, where they were 1 and 27.
    @Test("Squeezed, a span's width is spread over the columns it covers")
    func squeezedSpanSpreads() {
        let drawn = lines(spanning, width: 39)
        let expected: String = "a   b" + String(repeating: " ", count: 14) + "c"
        #expect(drawn.last == expected, "\(drawn)")
    }

    /// A grid of nothing but a rigid full-width child has a column no
    /// single-column cell sized; squeezed, its width is spread over it.
    @Test("Squeezed, a grid of only a rigid full-width child draws it")
    func squeezedLoneFullWidthChild() {
        let grid = Grid { Color.red.frame(width: 36, height: 1) }
        #expect(renderToBuffer(grid, context: makeRenderContext(width: 20, height: 4)).width <= 20)
    }

    // MARK: - Columns of no width (hunt 11-20, SCROLL-15)

    /// The deal reserved gaps only beside columns of some width, the lattice
    /// charges one between every pair: at 21, [10, 0, 10] kept its 22 and
    /// lost a "b"; at 20 it was dealt [10, 0, 9] and drew 21. SwiftUI charges
    /// every gap, beside a column of no width and a phantom one alike
    /// (`h45.out`, case F: 9 and 9 at 21 and 20; and `grid.out`).
    @Test("Squeezed, a grid charges the gaps beside a column of no width", arguments: [21, 20, 15])
    func zeroWidthColumnGaps(width: Int) {
        let grid = Grid(alignment: .leading) {
            GridRow {
                Text("aaaaaaaaaa")
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                Text("bbbbbbbbbb")
            }
        }
        let drawn = renderToBuffer(grid, context: makeRenderContext(width: width, height: 30))
        let text = lines(grid, width: width).joined()
        #expect(drawn.width <= width, "\(lines(grid, width: width))")
        #expect(text.count { $0 == "a" } == 10, "\(lines(grid, width: width))")
        #expect(text.count { $0 == "b" } == 10, "\(lines(grid, width: width))")
    }

    /// Two phantom columns, made by a span of 4 over a row of 2, charge their
    /// gaps too (SwiftUI's two columns of 10 and two phantom ones are 23;
    /// `h45.out`, case F). A filling column was dealt the gaps they cost, so
    /// the lattice was 2 wider than its offer and the column ran to the grid's
    /// edge, where SwiftUI's stops 2 short of it.
    @Test("A filling column leaves room for the gaps beside phantom columns", arguments: [20, 30])
    func phantomColumnGaps(width: Int) {
        let grid = Grid(alignment: .leading) {
            GridRow { Text("a"); Text("END").frame(maxWidth: .infinity, alignment: .trailing) }
            GridRow { Text("cc").gridCellColumns(4) }
        }
        let drawn = lines(grid, width: width)
        #expect(drawn.first?.hasSuffix("END") == true, "\(drawn)")
        #expect(drawn.first?.count == width - 2, "\(drawn)")
    }

    @Test("GridLayout shares a short width as Grid does")
    func gridLayoutAgrees() {
        let layout = GridLayout(alignment: .topLeading) {
            GridRow { Text("Name"); Text("Description"); Text("Size") }
            GridRow { Text("README"); Text("A longer line of text"); Text("2048 KB") }
        }
        #expect(lines(layout, width: 20) == lines(threeText, width: 20))
    }
}
