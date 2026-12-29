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

@testable import TUIAppTestSupport
@testable import TUICore
import TUIForms
@testable import TUIFoundation
@testable import TUINavigation
import TUITabs
import TUITesting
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

/// Whether an inspector shows, by reference so its binding reaches it.
@MainActor
private final class ShownInspector {
    var isShown = true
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

    /// The divider's line `length` cells long beside an inspector at `edge`,
    /// first to last along it, and the harness that drew it.
    private func inspectorDivider(
        at edge: Edge, length: Int, shown: Binding<Bool>, @ViewBuilder content: () -> some View
    ) -> (line: [Character], cell: (Int) -> (x: Int, y: Int), harness: InputChainHarness) {
        let isSide = edge == .leading || edge == .trailing
        let harness = InputChainHarness(width: isSide ? 24 : length, height: isSide ? length : 12)
        let content = content()
        let page = {
            plain("list").inspector(isPresented: shown) { content.inspectorColumnWidth(6) }.inspectorPlacement(edge)
        }
        harness.frame(page())
        let drawn = rows(harness.frame(page()))
        let arrows: Set<Character> = ["▶", "◀", "▲", "▼"]
        for (y, row) in drawn.enumerated() {
            guard let x = row.firstIndex(where: arrows.contains) else { continue }
            if isSide { return (drawn.map { $0.indices.contains(x) ? $0[x] : " " }, { (x, $0) }, harness) }
            return (row, { ($0, y) }, harness)
        }
        return ([], { _ in (0, 0) }, harness)
    }

    @Test(
        "The inspector's arrow is the middle cell of the divider's grip, at every length and edge, and works there",
        arguments: [Edge.leading, .trailing, .top, .bottom], ["box", "titled", "short", "rule"])
    func inspectorArrowIsMidGrip(edge: Edge, kind: String) throws {
        let grips: Set<Character> = ["║", "═", "◦", "▶", "◀", "▲", "▼"]
        for length in 1...24 {
            let panes = ShownInspector()
            let shown = Binding(get: { panes.isShown }, set: { panes.isShown = $0 })
            let (line, cell, harness) = inspectorDivider(at: edge, length: length, shown: shown) {
                switch kind {
                case "box": AnyView(boxed("t"))
                case "titled": AnyView(Panel("Hi") { Text("t").frame(maxWidth: .infinity, maxHeight: .infinity) })
                case "short":
                    AnyView(
                        Text("t").border(style: .rounded)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
                default: AnyView(plain("t"))
                }
            }
            let text = String(line)
            let grip = line.indices.filter { grips.contains(line[$0]) }
            let arrow = try #require(
                line.firstIndex { "▶◀▲▼".contains($0) }, "\(edge) \(kind) \(length): \(text)")
            #expect(
                grip == Array(grip[0]...grip[grip.count - 1]) && grip[0] + grip[grip.count - 1] == 2 * arrow,
                "\(edge) \(kind) \(length): \(text)")
            // A still click on the arrow, where it is drawn, hides the inspector.
            let (x, y) = cell(arrow)
            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: x, y: y))
            harness.mouse(MouseEvent(button: .left, phase: .released, x: x, y: y))
            #expect(!panes.isShown, "\(edge) \(kind) \(length): \(text)")
        }
    }

    @Test("Grips on a split's box edge and on .userResizable sit on the enclosing surface")
    func gripsFollowEnclosingSurface() throws {
        let app = TestApp(width: 40, height: 12) {
            TabView(selection: .constant(0)) {
                Tab("One", value: 0) {
                    VStack(spacing: 1) {
                        HSplitView {
                            boxed("a")
                            boxed("b")
                        }
                        .frame(height: 5)
                        Text("r")
                            .frame(width: 12, height: 3)
                            .border(style: .rounded)
                            .userResizable(.vertical)
                    }
                }
            }
        }
        let tabSurface = try #require(app.screen.style(of: "a")?.background)
        #expect(app.screen.style(of: "║")?.background == tabSurface, "split grip punched through TabView surface")
        #expect(app.screen.style(of: "═")?.background == tabSurface, "resize grip punched through TabView surface")
    }

    private struct SurfaceProbe: View {
        @Environment(\.surfaceBackground) private var surfaceBackground
        var body: some View {
            Text(verbatim: surfaceBackground == nil ? "surface=page" : "surface=leaked")
        }
    }

    @Test("A presented sheet or popover leaves its presenter's enclosing surface behind")
    func presentedSurfacesLeaveEnclosingSurface() throws {
        let sheetApp = TestApp(width: 80, height: 24) {
            TabView(selection: .constant(0)) {
                Tab("One", value: 0) {
                    Text("tab-cell")
                        .sheet(isPresented: .constant(true)) {
                            SurfaceProbe()
                                .frame(width: 24, height: 4)
                                .border(style: .rounded)
                                .presentationDetents([.height(6), .large])
                        }
                }
            }
        }
        #expect(sheetApp.screen.text.contains("surface=page"), "\(sheetApp.screen.text)")
        let tabSurface = sheetApp.screen.style(of: "One")?.background
        let grabberBg = try #require(sheetApp.screen.style(of: "═")?.background)
        #expect(grabberBg != tabSurface, "sheet grabber inherited presenter's tab surface")

        let popoverApp = TestApp(width: 50, height: 12) {
            TabView(selection: .constant(0)) {
                Tab("One", value: 0) {
                    Text("anchor")
                        .popover(isPresented: .constant(true)) {
                            SurfaceProbe()
                        }
                }
            }
        }
        #expect(popoverApp.screen.text.contains("surface=page"), "\(popoverApp.screen.text)")
    }

    @Test("Short boxed split dividers still breathe when focused, and a half-boxed divider never mixes ║ and ◦")
    func shortAndHalfBoxedEdgeDividers() {
        let tiny = InputChainHarness(width: 20, height: 2)
        let twoRow = { HSplitView { boxed("a"); boxed("b") } }
        tiny.frame(twoRow())
        let focused = tiny.frame(twoRow())
        #expect(!focused.animatedCells.isEmpty, "2-row focused box-edge divider had no focus animation")
        let tinyRows = rows(focused)
        #expect(tinyRows[0][9] == "┬" && tinyRows[1][9] == "║", "\(tinyRows.map { String($0) })")

        let narrow = InputChainHarness(width: 2, height: 5)
        let twoColumn = { VSplitView { boxed("a"); boxed("b") } }
        narrow.frame(twoColumn())
        let narrowFocused = narrow.frame(twoColumn())
        #expect(!narrowFocused.animatedCells.isEmpty, "2-column focused VSplitView divider had no focus animation")
        let narrowRows = rows(narrowFocused)
        #expect(narrowRows[2] == ["├", "═"], "\(narrowRows.map { String($0) })")

        let singleCol = InputChainHarness(width: 1, height: 5)
        singleCol.frame(twoColumn())
        let singleColFocused = singleCol.frame(twoColumn())
        #expect(!singleColFocused.animatedCells.isEmpty, "1-column tee-only divider had no focus animation")
        #expect(rows(singleColFocused)[2] == ["├"])

        let mixed = InputChainHarness(width: 20, height: 5)
        let halfBox = {
            HSplitView {
                plain("a")
                Text("b").frame(maxWidth: .infinity, alignment: .leading).border(style: .rounded)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        mixed.frame(halfBox())
        let col = rows(mixed.frame(halfBox())).map { $0[10] }
        #expect(col.contains("║") && !col.contains("◦"), "divider mixed ║ and ◦ in one column: \(col)")
    }
}
