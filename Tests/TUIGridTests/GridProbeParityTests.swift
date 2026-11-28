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
}
