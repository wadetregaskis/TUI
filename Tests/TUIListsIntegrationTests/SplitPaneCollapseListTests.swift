//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitPaneCollapseListTests.swift
//
//  A split view's collapsed panes beside lists and tables: a list keeps its
//  scroll position while its pane is collapsed, and a table's header row, the
//  divider above it, collapses the pane it is dragged up over.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUILists
@testable import TUINavigation
import TUITables
import TUITesting
@testable import TUITestSupport
import TUIView

private struct Row: Identifiable, Equatable {
    let id: Int
    var name: String { "row\(id)" }
}

private let rows = (1...40).map { Row(id: $0) }

/// Whether the pane is collapsed, by reference.
@MainActor
private final class Flag {
    var value = false
    var binding: Binding<Bool> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

/// A list beside a detail; C collapses the list and brings it back.
private struct ListAndDetail: View {
    @State private var isCollapsed = false

    var body: some View {
        HSplitView {
            List(rows) { Text($0.name) }.frame(minWidth: 12).splitViewPaneCollapsed($isCollapsed)
            Text(verbatim: "detail \(isCollapsed)").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

@MainActor
@Suite("Split pane collapse beside lists", .rendersEnglishUI)
struct SplitPaneCollapseListTests {
    @Test("A list collapsed by its divider and opened again is scrolled where it was")
    func listKeepsItsScroll() throws {
        let app = TestApp(width: 60, height: 10) { ListAndDetail() }
        app.scroll(.down, by: 6, at: CellPoint(x: 4, y: 4))
        let before = app.screen.text
        #expect(!app.screen.contains("row1 "), "\(app.screen)")
        let divider = try #require(app.screen.location(of: "╮"), "\(app.screen)").x
        app.drag(from: CellPoint(x: divider, y: 1), to: CellPoint(x: 0, y: 1))
        #expect(app.screen.contains("detail true") && !app.screen.contains("row"), "\(app.screen)")
        app.press(.enter)
        #expect(app.screen.text == before)
    }

    @Test("A table's header dragged up over the pane above collapses it, and down again opens it")
    func headerDrag() {
        let harness = InputChainHarness(width: 24, height: 12)
        let flag = Flag()
        let view = {
            VSplitView {
                Text("top").frame(minHeight: 4, maxHeight: .infinity, alignment: .top)
                    .splitViewPaneCollapsed(flag.binding)
                Table(Array(rows.prefix(6))) { TableColumn("Name", value: \Row.name) }.tableStyle(.inset)
            }
        }
        func lines() -> [String] { harness.frame(view()).lines.map(\.stripped) }
        harness.frame(view())
        let start = lines()
        let header = start.firstIndex { $0.contains("Name") } ?? -1
        #expect(header == 5, "\(start)")
        func mouse(_ phase: MousePhase, _ y: Int) {
            harness.mouse(MouseEvent(button: .left, phase: phase, x: 3, y: y))
            harness.frame(view())
        }
        mouse(.pressed, header)
        mouse(.dragged, 3)
        #expect(!flag.value && lines().firstIndex { $0.contains("Name") } == 4, "\(lines())")
        mouse(.dragged, 1)
        #expect(flag.value)
        var drawn = lines()
        #expect(drawn[0].contains("Name"), "the header is still the divider while it is dragged: \(drawn)")
        mouse(.dragged, 0)
        mouse(.dragged, 6)
        #expect(!flag.value)
        drawn = lines()
        #expect(drawn.firstIndex { $0.contains("Name") } == 6, "\(drawn)")
        mouse(.dragged, 0)
        mouse(.released, 0)
        #expect(flag.value)
        drawn = lines()
        #expect(drawn[0].contains("▼") && drawn[1].contains("Name"), "\(drawn)")
        harness.play([KeyEvent(key: .enter)]) { view() }
        #expect(!flag.value)
        #expect(lines().firstIndex { $0.contains("Name") } == header, "\(lines())")
    }
}
