//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewThatFitsInAColumnShareTests.swift
//
//  A column past its height measured each child in the whole height and drew
//  it in the share it dealt it. A `ViewThatFits` picks its candidate by the
//  height it is given, so one at the end of a sidebar picked its wide
//  candidate when measured and its narrow one when drawn in the row the lines
//  above left it. A row beside the sidebar then gave it the wide width and got
//  back the narrow one, and the frame centring the row moved everything a
//  column. SwiftUI's column proposes each child its share; TUI's now asks a
//  `ViewThatFits` again in its share, as it does a fitted aspect ratio.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// `rows` lines of text, then a panel that shows only where it fits below them.
private struct Sidebar: View {
    let rows: Int
    let hasPanel: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<rows, id: \.self) { Text("line \($0)") }
            }
            .frame(width: 24, alignment: .leading)
            .layoutPriority(1)
            if hasPanel {
                ViewThatFits(in: [.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("High scores")
                        Text("None yet")
                    }
                    .frame(width: 27, alignment: .leading)
                    Color.clear.frame(width: 0, height: 0)
                }
            }
        }
    }
}

/// A board that takes what the sidebar leaves.
private struct BoardAndSidebar: View {
    let rows: Int
    let hasPanel: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            Color.clear.frame(minWidth: 20, maxWidth: .infinity, maxHeight: .infinity).border(Color.gray)
            Sidebar(rows: rows, hasPanel: hasPanel)
        }
        .padding(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
@Suite("A column measures a ViewThatFits in the share it draws it in")
struct ViewThatFitsInAColumnShareTests {

    /// The columns of the board's left and right edges on its third line.
    private func boardEdges(rows: Int, hasPanel: Bool) -> (left: Int, right: Int) {
        let app = TestApp(width: 80, height: 24) { BoardAndSidebar(rows: rows, hasPanel: hasPanel) }
        app.advance(by: .milliseconds(50))
        let line = Array(app.screen.text.split(separator: "\n", omittingEmptySubsequences: false)[2])
        return (line.firstIndex(of: "│") ?? -1, line.lastIndex(of: "│") ?? -1)
    }

    @Test("A column past its height measures the candidate it draws", arguments: [17, 20])
    func columnMeasuresTheCandidateItDraws(rows: Int) {
        let context = makeBareRenderContext(width: 78, height: 22)
        let sidebar = Sidebar(rows: rows, hasPanel: true)
        let measured = measureChild(sidebar, proposal: ProposedViewSize(width: nil, height: 22), context: context)
        let drawn = renderToBuffer(sidebar, context: context)
        // 17 lines, a gap and the panel's 2 rows fit the 22: the panel's 27
        // cells. 20 lines and a gap leave the panel one row: the text's 24.
        #expect(drawn.width == (rows == 17 ? 27 : 24), "drawn \(drawn.width)")
        #expect(measured.width == drawn.width, "measured \(measured), drawn \(drawn.width)")
    }

    @Test("A panel that fits below the sidebar narrows the board to its width")
    func panelThatFitsNarrowsTheBoard() {
        let edges = boardEdges(rows: 17, hasPanel: true)
        #expect(edges.left == 1 && edges.right == 49, "\(edges)")
    }

    @Test("A panel that does not fit leaves the board where no panel does")
    func panelThatDoesNotFitLeavesTheBoardWhereItWas() {
        let withPanel = boardEdges(rows: 20, hasPanel: true)
        let withoutPanel = boardEdges(rows: 20, hasPanel: false)
        #expect(withoutPanel.left == 1 && withoutPanel.right == 52, "\(withoutPanel)")
        #expect(withPanel.left == withoutPanel.left && withPanel.right == withoutPanel.right, "\(withPanel)")
    }
}
