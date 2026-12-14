//  🖥️ TUI — A Terminal UI framework for Swift
//  GridProbeParityTests.swift
//
//  `Grid` against what SwiftUI's does in the cases hunt H-76 probed
//  (`Tools/SwiftUIProbes/Grid narrower than its columns/h76.swift`, its output
//  `h76.out`), one point of the probe standing for one cell here.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUIGrid
@testable import TUITestSupport

@MainActor
@Suite("Grid against the H-76 probe")
struct GridProbeParityTests {

    private func lines(_ view: some View, width: Int, height: Int = 20) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: height))
            .lines.map { $0.stripped.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
    }

    // MARK: A cell unsized horizontally (h76.out, case A)

    /// The probe's grid in text: "a long cell" sizes no column, so its column
    /// is "aa"'s 2.
    private var unsizedWideCell: some View {
        Grid(alignment: .leading) {
            GridRow { Text("aa"); Text("b") }
            GridRow { Text("a long cell").gridCellUnsizedAxes(.horizontal); Text("b") }
        }
    }

    /// SwiftUI at 600 points: the cell is drawn 2 characters by 5 lines, its
    /// row 5 lines tall, and the "b" beside it centred in that row. TUI drew
    /// the cell 2 by 1, "a" alone, unless the grid was squeezed.
    @Test("A cell unsized horizontally and wider than its column wraps, and its row grows to hold it")
    func unsizedCellRowGrows() {
        let drawn = lines(unsizedWideCell, width: 30)
        #expect(drawn == ["aa b", "a", "lo", "ng b", "ce", "ll"], "\(drawn)")
    }

    @Test("The height such a grid reports is the height it draws")
    func unsizedCellMeasureMatchesRender() {
        let context = makeRenderContext(width: 30, height: 20)
        for proposal in [ProposedViewSize.unspecified, ProposedViewSize(width: 30, height: nil)] {
            let measured = measureChild(unsizedWideCell, proposal: proposal, context: context)
            #expect(measured.height == 6, "\(proposal)")
        }
        #expect(renderToBuffer(unsizedWideCell, context: context).lines.count == 6)
    }

    // MARK: A grid with a filling column beside a sibling (h76.out, case B)

    private func filling() -> some View {
        Grid(alignment: .leading) {
            GridRow { Text("Name"); Text("x").frame(maxWidth: .infinity, alignment: .leading) }
        }
    }

    /// SwiftUI at 40 points: the grid is 37 wide and "END" at 37; a rigid
    /// grid is its 6 and "END" at 6. (TUI drew this already, the row
    /// squeezing a grid it took to be 40 wide and rigid; kept as the picture
    /// the flag must not change.)
    @Test("A grid with a filling column is flexible to the row it stands in")
    func fillingGridTakesTheRow() {
        let row = HStack(spacing: 0) { filling(); Text("END") }
        let drawn = lines(row, width: 40)
        #expect(drawn.first?.count == 40, "\(drawn)")
        #expect(drawn.first?.hasSuffix("END") == true, "\(drawn)")
        let rigid = HStack(spacing: 0) {
            Grid(alignment: .leading) { GridRow { Text("Name"); Text("x") } }
            Text("END")
        }
        #expect(lines(rigid, width: 40) == ["Name xEND"])
    }

    /// SwiftUI: beside another filling view the two share the row, 20 each
    /// (drawn already, as above).
    @Test("A filling grid shares a row with another filling view")
    func fillingGridSharesTheRow() {
        let row = HStack(spacing: 0) { filling(); Text("y").frame(maxWidth: .infinity, alignment: .leading) }
        let drawn = lines(row, width: 40)
        let column = drawn.first.flatMap { Array($0).firstIndex(of: "y") }
        #expect(column == 20, "\(drawn)")
    }

    /// SwiftUI's answers: the filling grid is 6 offered nothing or none and
    /// whatever it is offered past that; the rigid one 6 at every offer. (TUI
    /// answers the filling grid's unspecified question with the width there
    /// is, as `.frame(maxWidth: .infinity)` answers it in any container; the
    /// flag is what was missing: it said the grid was rigid at that width.)
    @Test("A grid says it is flexible when, and only when, a column fills")
    func flexibilityReported() {
        let context = makeRenderContext(width: 40, height: 10)
        let fills = measureChild(filling(), proposal: .unspecified, context: context)
        #expect(fills.isWidthFlexible, "\(fills)")
        let rigid = measureChild(
            Grid(alignment: .leading) { GridRow { Text("Name"); Text("x") } }, proposal: .unspecified, context: context)
        #expect(rigid.width == 6 && !rigid.isWidthFlexible, "\(rigid)")
        let layout = measureChild(
            GridLayout(alignment: .leading) {
                GridRow { Text("Name"); Text("x").frame(maxWidth: .infinity, alignment: .leading) }
            }, proposal: .unspecified, context: context)
        #expect(layout.isWidthFlexible, "GridLayout as Grid")
    }

    // MARK: A cell's own alignment guide (h76.out, case C)

    /// SwiftUI: leading guides 0, 2 and -1 on cells 3, 5 and 4 wide put them
    /// at 2, 0 and 3, in a column that stays 5 wide (its neighbour at 6), as a
    /// `VStack(alignment: .leading)` of them is drawn. TUI put all three at 0.
    @Test("A column's cells put their leading guides on one line, and the column keeps its width")
    func leadingGuidesShareALine() {
        let grid = Grid(alignment: .leading) {
            GridRow { Text("aaa").alignmentGuide(.leading) { _ in 0 }; Text("n") }
            GridRow { Text("bbbbb").alignmentGuide(.leading) { _ in 2 }; Text("n") }
            GridRow { Text("cccc").alignmentGuide(.leading) { _ in -1 } }
        }
        #expect(lines(grid, width: 30) == ["  aaa n", "bbbbb n", "   cccc"])
        let layout = GridLayout(alignment: .leading) {
            GridRow { Text("aaa").alignmentGuide(.leading) { _ in 0 }; Text("n") }
            GridRow { Text("bbbbb").alignmentGuide(.leading) { _ in 2 }; Text("n") }
            GridRow { Text("cccc").alignmentGuide(.leading) { _ in -1 } }
        }
        #expect(lines(layout, width: 30) == ["  aaa n", "bbbbb n", "   cccc"], "GridLayout as Grid")
    }

    /// The hunt's case: prices on their decimal point, a custom guide whose
    /// default is the trailing edge. SwiftUI puts the run's trailing edge on
    /// the column's and the points in one column, "100.0" over the gap.
    @Test("A custom guide lines a column up on it: prices on their decimal point")
    func decimalColumn() {
        let grid = Grid(alignment: .leading) {
            GridRow { Text("a"); Text("1.5").alignmentGuide(.decimalPoint) { _ in 1 }.gridColumnAlignment(.decimalPoint) }
            GridRow { Text("b"); Text("12.25").alignmentGuide(.decimalPoint) { _ in 2 } }
            GridRow { Text("c"); Text("100.0").alignmentGuide(.decimalPoint) { _ in 3 } }
        }
        let drawn = lines(grid, width: 30)
        #expect(drawn == ["a  1.5", "b 12.25", "c100.0"], "\(drawn)")
    }

    /// SwiftUI, a centred column: a 3-wide cell whose centre guide is 0 over a
    /// 9-wide one whose centre guide is 2 is at 2 and 0; and a run wider than
    /// its column with trailing guides sits with its trailing edge on the
    /// column's, the widest cell 2 before the grid's leading edge.
    @Test("A centred or trailing column places the run of its cells, not each cell, in its box")
    func centreAndTrailingRuns() {
        let centred = Grid(alignment: .center) {
            GridRow { Text("aaa").alignmentGuide(HorizontalAlignment.center) { _ in 0 } }
            GridRow { Text("bbbbbbbbb").alignmentGuide(HorizontalAlignment.center) { _ in 2 } }
        }
        #expect(lines(centred, width: 30) == ["  aaa", "bbbbbbbbb"])
        let trailing = Grid(alignment: .trailing) {
            GridRow { Text("aaa").alignmentGuide(.trailing) { _ in 1 } }
            GridRow { Text("bbbbbbbbb") }
            GridRow { Text("cccc").alignmentGuide(.trailing) { _ in 6 } }
        }
        #expect(lines(trailing, width: 30) == ["      aaa", "bbbbbbb", " cccc"])
    }

    /// SwiftUI: in a row aligned `.top`, a cell whose top guide is -1 is a
    /// line down, beside a 3-line cell that sets the row's height.
    @Test("A row's cells put their vertical guides on one line")
    func rowGuides() {
        let grid = Grid(alignment: .topLeading) {
            GridRow { Text("a\nb\nc"); Text("x").alignmentGuide(.top) { _ in -1 }; Text("y") }
        }
        #expect(lines(grid, width: 30) == ["a   y", "b x", "c"])
    }

    /// SwiftUI: a cell's `gridCellAnchor` beats its guide.
    @Test("A cell's anchor beats its guide")
    func anchorBeatsGuide() {
        let grid = Grid(alignment: .leading) {
            GridRow { Text("aaa").alignmentGuide(.leading) { _ in 2 }.gridCellAnchor(.trailing) }
            GridRow { Text("bbbbbbbbb") }
        }
        #expect(lines(grid, width: 30) == ["      aaa", "bbbbbbbbb"])
    }

    /// What a grid draws in a region `width` wide, the layers drawn past
    /// its parts included, as the screen root draws them.
    private func picture(_ view: some View, width: Int, height: Int = 6) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: height)).withLayersDrawn()
            .lines.map { $0.stripped.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
    }

    /// A cell a leading guide of -4 pushes 4 along a column of 3, past the
    /// grid's trailing edge.
    private var pushedPastTheEnd: some View {
        Grid(alignment: .leading) {
            GridRow { Text("aaa").alignmentGuide(.leading) { _ in -4 } }
            GridRow { Text("bbb") }
        }
    }

    /// SwiftUI draws a cell a guide pushes past the grid's edges outside the
    /// grid, the grid keeping its size (h76.out, case C); TUI cut it at the
    /// edge. The owner's ruling H76-OVERHANG (a), 2026-11-28: draw it, as
    /// TUI's stacks draw a guided child's overhang.
    @Test("A cell a guide pushes past the grid's trailing edge is drawn past it")
    func overhangPastTheTrailingEdge() {
        #expect(picture(pushedPastTheEnd.padding(.trailing, 10), width: 20) == ["    aaa", "bbb"])
        let measured = measureChild(pushedPastTheEnd, proposal: .unspecified, context: makeRenderContext(width: 20, height: 6))
        #expect(measured.width == 3, "the grid keeps its size: \(measured)")
    }

    /// The trailing run of `centreAndTrailingRuns`, whose widest cell sits 2
    /// before the grid's leading edge: drawn there, in the padding.
    @Test("A cell a guide pushes before the grid's leading edge is drawn there")
    func overhangBeforeTheLeadingEdge() {
        let trailing = Grid(alignment: .trailing) {
            GridRow { Text("aaa").alignmentGuide(.trailing) { _ in 1 } }
            GridRow { Text("bbbbbbbbb") }
            GridRow { Text("cccc").alignmentGuide(.trailing) { _ in 6 } }
        }
        #expect(picture(trailing.padding(.leading, 4), width: 30) == ["          aaa", "  bbbbbbbbb", "     cccc"])
    }

    /// A row's cell a top guide pushes below the grid's last row is drawn
    /// below the grid, which stays the one line it reports: the row's canvas
    /// grew to hold the cell, so the grid drew 3 lines where it said 1.
    @Test("A cell a guide pushes below the grid's bottom edge is drawn there")
    func overhangBelowTheBottomEdge() {
        let grid = Grid(alignment: .topLeading) {
            GridRow { Text("a"); Text("x").alignmentGuide(.top) { _ in -2 } }
        }
        #expect(Array(picture(grid.padding(.bottom, 3), width: 10).prefix(3)) == ["a", "", "  x"] as [String])
        #expect(renderToBuffer(grid, context: makeRenderContext(width: 10, height: 6)).lines.count == 1)
    }

    /// `GridLayout` draws it as `Grid` does. Not a plant: a `Layout`'s
    /// subviews were never cut at its bounds; a guard that the two agree.
    @Test("GridLayout draws a guided cell's overhang as Grid does")
    func gridLayoutOverhang() {
        let layout = GridLayout(alignment: .leading) {
            GridRow { Text("aaa").alignmentGuide(.leading) { _ in -4 } }
            GridRow { Text("bbb") }
        }
        #expect(picture(layout.padding(.trailing, 10), width: 20) == ["    aaa", "bbb"])
    }

    /// `.clipped()` on the grid still cuts what a guide pushes past it.
    @Test("A clipped grid still cuts a guided cell's overhang")
    func clippedGridCutsTheOverhang() {
        #expect(picture(pushedPastTheEnd.clipped().padding(.trailing, 10), width: 20) == ["", "bbb"])
    }

    // MARK: Flexible and adaptive tracks (h76.out, case D)

    private func extents(_ items: [GridItem], _ available: Int) -> [Int] {
        GridItem.resolve(items, available: available).map(\.extent)
    }

    /// SwiftUI's `[.flexible(minimum: 200), .flexible()]`, gaps of 0: 200
    /// and 100 at 300, 250 and 250 at 500. TUI gave 250 and 50, then 350
    /// and 150: the minimum was a head start on the share.
    @Test("Flexible tracks with different minimums take equal shares, each held to its range")
    func flexibleSharesInOrder() {
        let items = [GridItem(.flexible(minimum: 200), spacing: 0), GridItem(.flexible(), spacing: 0)]
        #expect(extents(items, 300) == [200, 100])
        #expect(extents(items, 500) == [250, 250])
        // The hunt's case, a gap of 1 at 61: SwiftUI's 30 and 30, where TUI gave 40 and 20.
        #expect(extents([GridItem(.flexible(minimum: 20)), GridItem(.flexible())], 61) == [30, 30])
    }

    /// SwiftUI: `[.flexible(), .flexible(maximum: 20)]` at 300 is 150 and 20,
    /// the tracks centred in the rest; and `[.flexible(maximum: 20),
    /// .flexible(maximum: 30), .flexible()]` at 150 is 20, 30 and 100.
    @Test("What a capped track leaves goes to the tracks after it, never back to those before")
    func cappedShareIsNotHandedBack() {
        #expect(extents([GridItem(.flexible(), spacing: 0), GridItem(.flexible(maximum: 20), spacing: 0)], 300) == [150, 20])
        let three = [
            GridItem(.flexible(maximum: 20), spacing: 0), GridItem(.flexible(maximum: 30), spacing: 0),
            GridItem(.flexible(), spacing: 0),
        ]
        #expect(extents(three, 150) == [20, 30, 100])
    }

    /// SwiftUI: a fixed track comes off the top wherever it is, so
    /// `[.fixed(50), .flexible(minimum: 20), .flexible()]` and the same with
    /// the fixed one second are 50, 125 and 125 at 300 either way.
    @Test("Fixed tracks come off the top wherever they stand")
    func fixedComesOffTheTop() {
        let first = [GridItem(.fixed(50), spacing: 0), GridItem(.flexible(minimum: 20), spacing: 0), GridItem(.flexible(), spacing: 0)]
        let second = [first[1], first[0], first[2]]
        #expect(extents(first, 300) == [50, 125, 125])
        #expect(extents(second, 300) == [125, 50, 125])
    }

    /// SwiftUI: `[.flexible(minimum: 60), .adaptive(minimum: 30)]` at 150 is
    /// 75 and two repeats of 37.5, at 300 is 150 and five of 30; with the
    /// adaptive item first, it is offered the first half. TUI offered the
    /// adaptive item all the flexible track's minimum left, and the flexible
    /// track the rest.
    @Test("An adaptive item repeats within its own share")
    func adaptiveTakesItsShare() {
        let flexibleFirst = [GridItem(.flexible(minimum: 60), spacing: 0), GridItem(.adaptive(minimum: 30), spacing: 0)]
        #expect(extents(flexibleFirst, 150) == [75, 38, 37])
        #expect(extents(flexibleFirst, 300) == [150, 30, 30, 30, 30, 30])
        let adaptiveFirst = [GridItem(.adaptive(minimum: 30), spacing: 0), GridItem(.flexible(minimum: 60), spacing: 0)]
        #expect(extents(adaptiveFirst, 150) == [38, 37, 75])
        // Its own gap of 8 between its repeats and after them: 142 left, 71
        // offered, two repeats of 31.5 in SwiftUI, and 71 for the last track.
        let spaced = [GridItem(.adaptive(minimum: 30), spacing: 8), GridItem(.flexible(), spacing: 0)]
        #expect(extents(spaced, 150) == [32, 31, 71])
    }
}

/// A guide on a price's decimal point, at its trailing edge by default, as the
/// probe's custom guide is.
private extension HorizontalAlignment {
    enum DecimalPoint: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> Double { dimensions[HorizontalAlignment.trailing] }
    }
    static let decimalPoint = HorizontalAlignment(DecimalPoint.self)
}
