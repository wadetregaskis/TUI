//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitViewHeaderEdgeTests.swift
//
//  A vertical split view's divider drawn as the header row of the table below
//  it, costing no row of its own: dragged up and down there, focused and moved
//  from the keyboard as a rule is, while a click on a title still sorts and a
//  drag along the header is still the header's. A bordered table's top border
//  is the divider, as any box's edge is. Either is found inside views of the
//  app's own, but not where anything in the pane is drawn above the table.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
import TUITables
import TUITesting
@testable import TUITestSupport

private struct Row: Identifiable, Equatable {
    let id: Int
    let name: String
}

private let rows = (1...6).map { Row(id: $0, name: "row\($0)") }

/// A sort order the table binds to.
@MainActor
private final class Order {
    var value = [KeyPathComparator(\Row.name)]
    var binding: Binding<[KeyPathComparator<Row>]> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

/// The top pane: its name at the top leading corner, filling its place.
@MainActor
private func top() -> some View {
    Text("top").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
}

/// A split of `top()` above a plain table, 24 × 12: the table its natural
/// seven rows (its header and six), the top pane the rest.
@MainActor
private func split(sortOrder: Binding<[KeyPathComparator<Row>]>? = nil) -> some View {
    VSplitView {
        top()
        if let sortOrder {
            Table(rows, sortOrder: sortOrder) { TableColumn("Name", value: \Row.name) }.tableStyle(.inset)
        } else {
            Table(rows) { TableColumn("Name", value: \Row.name) }.tableStyle(.inset)
        }
    }
}

/// A plain table in a view of the app's own.
private struct NamesTable: View {
    var body: some View {
        Table(rows) { TableColumn("Name", value: \Row.name) }.tableStyle(.inset)
    }
}

/// ``NamesTable`` a level further down, in a view of the app's own round it.
private struct NamesPane: View {
    var body: some View { NamesTable() }
}

/// A bordered table filling a view of the app's own, as a process monitor
/// wraps its table.
private struct BorderedPane: View {
    var body: some View {
        Table(rows) { TableColumn("Name", value: \Row.name) }.tableStyle(.bordered)
            .environment(\.horizontalSizeClass, .regular)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
@Suite("Split view header edges", .rendersEnglishUI)
struct SplitViewHeaderEdgeTests {
    private func lines(_ buffer: FrameBuffer) -> [String] { buffer.lines.map(\.stripped) }

    /// The row the table's header is drawn on.
    private func header(_ drawn: [String]) -> Int? { drawn.firstIndex { $0.contains("Name") } }

    @Test("A plain table's header row is the divider above it: no rule, and the top pane a row more")
    func headerIsTheDivider() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        harness.frame(split())
        let drawn = lines(harness.frame(split()))
        #expect(!drawn.contains { $0.contains("─") || $0.contains("◦") }, "\(drawn)")
        // Twelve rows: the table's seven at the bottom, the top pane's five
        // above, with no row between.
        #expect(header(drawn) == 5, "\(drawn)")
        #expect(drawn[0].hasPrefix("top") && drawn[4].allSatisfy(\.isWhitespace))
    }

    @Test("A drag down or up on the header row moves the divider")
    func dragMoves() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        harness.frame(split())
        harness.frame(split())
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 3, y: 5))
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 3, y: 4))
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 3, y: 2))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 3, y: 2))
        var drawn = lines(harness.frame(split()))
        #expect(header(drawn) == 2, "\(drawn)")
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 3, y: 2))
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 3, y: 3))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 3, y: 3))
        drawn = lines(harness.frame(split()))
        #expect(header(drawn) == 3, "\(drawn)")
    }

    @Test("The divider is still a focus stop that Up and Down move, the header row its place")
    func keyboardMoves() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        // The divider is the first focus stop, before the table.
        harness.play([KeyEvent(key: .up), KeyEvent(key: .up)]) { split() }
        let buffer = harness.frame(split())
        let drawn = lines(buffer)
        #expect(header(drawn) == 3, "\(drawn)")
        #expect(!drawn.contains { $0.contains("─") }, "\(drawn)")
        // Focused, the header row breathes in the divider's place.
        #expect(buffer.animatedCells.contains { $0.offsetY == 3 }, "\(buffer.animatedCells)")
    }

    @Test("A click on a title still sorts by its column, and moves nothing")
    func clickSorts() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        let order = Order()
        harness.frame(split(sortOrder: order.binding))
        harness.frame(split(sortOrder: order.binding))
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 3, y: 5))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 3, y: 5))
        let drawn = lines(harness.frame(split(sortOrder: order.binding)))
        #expect(order.value.first?.order == .reverse)
        #expect(header(drawn) == 5, "\(drawn)")
    }

    @Test("A drag along the header is the header's, and moves no divider")
    func dragAlongIsTheHeaders() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        let order = Order()
        harness.frame(split(sortOrder: order.binding))
        harness.frame(split(sortOrder: order.binding))
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 3, y: 5))
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 5, y: 5))
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 5, y: 3))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 5, y: 3))
        let drawn = lines(harness.frame(split(sortOrder: order.binding)))
        #expect(header(drawn) == 5, "\(drawn)")
        // A press that the title took, released off it, still sorts, as a
        // title's click does wherever it is let go (`headerTitleEvent`).
        #expect(order.value.first?.order == .reverse)
    }

    @Test("The header row gives the pointer the divider's arrow")
    func pointerShape() throws {
        let harness = PointerShapeHarness(controlShapes: true, width: 24, height: 12)
        harness.frame(split())
        let buffer = harness.frame(split())
        let name = try #require(harness.cell(of: "Name", in: buffer))
        #expect(harness.shape(atX: name.x, y: name.y) == .rowResize)
        #expect(harness.shape(atX: name.x, y: name.y + 1) != .rowResize)
    }

    @Test("A table whose headers are hidden, or padded away from the divider, keeps the rule")
    func ruleKept() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        let hidden = {
            VSplitView {
                top()
                Table(rows) { TableColumn("Name", value: \Row.name) }.tableStyle(.inset)
                    .tableColumnHeaders(.hidden)
            }
        }
        harness.frame(hidden())
        #expect(lines(harness.frame(hidden())).contains { $0.contains("◦◦◦") })
        let padded = {
            VSplitView {
                top()
                Table(rows) { TableColumn("Name", value: \Row.name) }.tableStyle(.inset).padding(.top, 1)
            }
        }
        harness.frame(padded())
        #expect(lines(harness.frame(padded())).contains { $0.contains("◦◦◦") })
    }

    @Test("A bordered table's top border is the divider, as a box's edge is")
    func borderedTable() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        let bordered = { VSplitView { top(); Table(rows) { TableColumn("Name", value: \Row.name) } } }
        harness.frame(bordered())
        let drawn = lines(harness.frame(bordered()))
        // Nine rows of table under three of the top pane: its border, header,
        // six rows and border; no rule between.
        #expect(drawn[3].hasPrefix("╭") && drawn[3].hasSuffix("╮"), "\(drawn)")
        #expect(drawn[3].contains("═"), "the grip in the border")
        #expect(header(drawn) == 4)
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 5, y: 3))
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 5, y: 1))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 5, y: 1))
        #expect(lines(harness.frame(bordered()))[1].hasPrefix("╭"))
    }

    @Test("A bordered table beside an HSplitView's divider gives it its side")
    func borderedTableBeside() throws {
        let harness = InputChainHarness(width: 30, height: 10)
        let beside = {
            HSplitView {
                Table(rows) { TableColumn("Name", value: \Row.name) }
                Text("b").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        harness.frame(beside())
        let drawn = lines(harness.frame(beside())).map { Array($0) }
        // The table's right border is the divider: its corner, then the
        // other pane straight after it, with no rule between.
        let corner = try #require(drawn[0].firstIndex(of: "╮"), "\(drawn.map { String($0) })")
        #expect(drawn[0][corner + 1] == "b", "\(drawn.map { String($0) })")
        #expect(drawn.contains { $0[corner] == "║" }, "the grip in the side")
    }

    @Test("A table two views of the app's own down still has its header row for the divider")
    func throughAppViews() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        let wrapped = { VSplitView { top(); NamesPane() } }
        harness.frame(wrapped())
        let drawn = lines(harness.frame(wrapped()))
        #expect(!drawn.contains { $0.contains("◦") }, "\(drawn)")
        #expect(header(drawn) == 5, "\(drawn)")
        // And the row is the divider's: a drag on it moves the divider.
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 3, y: 5))
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 3, y: 3))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 3, y: 3))
        #expect(header(lines(harness.frame(wrapped()))) == 3)
    }

    @Test("Modifiers that draw nothing above the table, and a group, leave its header row the divider")
    func throughModifiers() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        let modified = {
            VSplitView {
                top()
                Group { NamesPane().environment(\.horizontalSizeClass, .regular).foregroundStyle(.red) }
            }
        }
        harness.frame(modified())
        let drawn = lines(harness.frame(modified()))
        #expect(!drawn.contains { $0.contains("◦") }, "\(drawn)")
        #expect(header(drawn) == 5, "\(drawn)")
    }

    @Test("A bordered table in a view of the app's own gives the divider its border")
    func borderedThroughAppViews() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        let wrapped = { VSplitView { top(); BorderedPane() } }
        harness.frame(wrapped())
        let drawn = lines(harness.frame(wrapped()))
        // The table fills the place its frame gives it, its top border the
        // divider, with its grip, and no rule above it.
        let border = try #require(drawn.firstIndex { $0.hasPrefix("╭") }, "\(drawn)")
        #expect(drawn[border].contains("═"), "\(drawn)")
        #expect(drawn[border - 1].allSatisfy { $0.isWhitespace }, "\(drawn)")
        #expect(drawn.last?.hasPrefix("╰") == true, "\(drawn)")
    }

    @Test("A table wrapped below a padding, or below a view in a stack, keeps the rule")
    func ruleKeptThroughAppViews() throws {
        let harness = InputChainHarness(width: 24, height: 12)
        let padded = { VSplitView { top(); NamesPane().padding(.top, 1) } }
        harness.frame(padded())
        #expect(lines(harness.frame(padded())).contains { $0.contains("◦◦◦") })
        let stacked = {
            VSplitView {
                top()
                VStack(alignment: .leading, spacing: 0) { Text("above"); NamesPane() }
            }
        }
        harness.frame(stacked())
        let drawn = lines(harness.frame(stacked()))
        #expect(drawn.contains { $0.contains("◦◦◦") }, "\(drawn)")
        let rule = try #require(drawn.firstIndex { $0.contains("◦◦◦") })
        #expect(drawn[rule + 1].hasPrefix("above"), "\(drawn)")
    }
}
