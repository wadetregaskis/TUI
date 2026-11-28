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
import TUIGrid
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
}
