//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitViewBoxEdgeTests.swift
//
//  A split view's divider drawn into the edge of a box a pane draws, costing
//  no cell of its own: dragged, focused and moved from the keyboard as a rule
//  is, joined into one line where both panes draw boxes, and a rule again
//  wherever the box does not reach.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUI
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
@testable import TUITestSupport

/// A pane that fills its place with a box round its name. A function, not a
/// view of its own: the split sees a box written at the pane, as a sheet sees
/// its content's, not one inside a view's body.
@MainActor
private func boxed(_ name: String) -> some View {
    Text(name).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).border(style: .rounded)
}

/// A pane that fills its place with its name at the top leading corner.
@MainActor
private func plain(_ name: String) -> some View {
    Text(name).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
}

@MainActor
@Suite("Split view box edges", .rendersEnglishUI)
struct SplitViewBoxEdgeTests {
    private func rows(_ buffer: FrameBuffer) -> [[Character]] { buffer.lines.map { Array($0.stripped) } }

    @Test("A box before the divider gives its right edge to it: no rule of its own, and the next pane a cell more")
    func edgeBefore() throws {
        let harness = InputChainHarness(width: 20, height: 7)
        let split = { HSplitView { boxed("a"); plain("b") } }
        harness.frame(split())
        let drawn = rows(harness.frame(split()))
        // An even split of all 20 columns: the box 10 wide, its right edge
        // the divider, the plain pane from column 10.
        #expect(drawn[0][9] == "╮" && drawn[6][9] == "╯", "\(drawn.map { String($0) })")
        #expect(drawn[1][8] == " " && drawn[1][9] == "│", "one edge, not an edge and a rule")
        #expect(drawn[0][10] == "b")
        // The box's grip at the middle of the edge, as a resizable box's.
        #expect(drawn[3][9] == "║")
    }

    @Test("The box's edge is a focus stop that the arrows move, as the rule is")
    func keyboard() throws {
        let harness = InputChainHarness(width: 20, height: 7)
        let split = { HSplitView { boxed("a"); plain("b") } }
        harness.play([KeyEvent(key: .right, shift: true)]) { split() }
        let drawn = rows(harness.frame(split()))
        #expect(drawn[0][14] == "╮" && drawn[0][15] == "b", "\(drawn.map { String($0) })")
    }

    @Test("A drag on the box's edge moves it")
    func drag() throws {
        let harness = InputChainHarness(width: 20, height: 7)
        let split = { HSplitView { boxed("a"); plain("b") } }
        harness.frame(split())
        harness.frame(split())
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 9, y: 2))
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 12, y: 2))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 12, y: 2))
        let drawn = rows(harness.frame(split()))
        #expect(drawn[0][12] == "╮" && drawn[0][13] == "b", "\(drawn.map { String($0) })")
    }

    @Test("Two boxes share one line, joined at its ends as a table's column rule is")
    func shared() throws {
        let harness = InputChainHarness(width: 20, height: 5)
        let split = { HSplitView { boxed("a"); boxed("b") } }
        harness.frame(split())
        let drawn = rows(harness.frame(split()))
        // 21 cells of panes in 20 columns: the boxes overlap in column 9.
        #expect(drawn[0][9] == "┬" && drawn[4][9] == "┴", "\(drawn.map { String($0) })")
        #expect(drawn[1][1] == "a" && drawn[1][10] == "b", "each box's content beside the shared line")
        #expect(drawn[0][0] == "╭" && drawn[0][19] == "╮")
    }

    @Test("A box's top edge is a vertical split's divider, Up and Down moving it")
    func edgeAfterStacked() throws {
        let harness = InputChainHarness(width: 20, height: 10)
        let split = { VSplitView { plain("a"); boxed("b") } }
        harness.frame(split())
        var drawn = rows(harness.frame(split()))
        // Ten rows shared evenly: the box's top edge is row 5.
        #expect(drawn[5][0] == "╭" && drawn[5][19] == "╮", "\(drawn.map { String($0) })")
        #expect(drawn[5].contains("═"), "the grip in the edge")
        harness.play([KeyEvent(key: .up)]) { split() }
        drawn = rows(harness.frame(split()))
        #expect(drawn[4][0] == "╭", "\(drawn.map { String($0) })")
    }

    @Test("Where a box does not reach the divider, the divider draws its rule there")
    func boxNarrowerThanItsPane() throws {
        let harness = InputChainHarness(width: 20, height: 5)
        let split = {
            HSplitView {
                Text("a").border(style: .rounded).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                plain("b")
            }
        }
        harness.frame(split())
        let drawn = rows(harness.frame(split()))
        #expect((0..<5).allSatisfy { drawn[$0][9] == "│" || drawn[$0][9] == "◦" }, "\(drawn.map { String($0) })")
        #expect(drawn[0][10] == "b")
    }

    @Test("A box shorter than its pane meets the rule below it in a tee")
    func boxShorterThanItsPane() throws {
        let harness = InputChainHarness(width: 20, height: 8)
        let split = {
            HSplitView {
                plain("a")
                Text("b").frame(maxWidth: .infinity, alignment: .leading).border(style: .rounded)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        harness.frame(split())
        let drawn = rows(harness.frame(split()))
        #expect(drawn[0][10] == "╭" && drawn[2][10] == "├", "\(drawn.map { String($0) })")
        #expect(drawn[7][10] == "│")
    }

    @Test("An inspector whose content draws a box has its arrow in the box's edge")
    func inspectorArrow() throws {
        let harness = InputChainHarness(width: 50, height: 7)
        let shown = Binding<Bool>.constant(true)
        let page = { plain("content").inspector(isPresented: shown) { boxed("traits") } }
        harness.frame(page())
        let drawn = rows(harness.frame(page()))
        let column = try #require(drawn[0].firstIndex(of: "╭"), "\(drawn.map { String($0) })")
        #expect(drawn[1][column + 1] == "t", "\(drawn.map { String($0) })")
        #expect(drawn[3][column] == "▶")
        #expect(!drawn[1][..<column].contains("│"), "no rule beside the box")
    }
}
