//  🖥️ TUI — A Terminal UI framework for Swift
//  InspectorCollapseTests.swift
//
//  The view an inspector is on, collapsed by the inspector's divider and opened
//  again, and across launches.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
import TUIPresentation
import TUITesting
@testable import TUITestSupport
import TUIView

/// Whether the inspector shows and the view it is on is collapsed, by reference
/// so a frame's bindings reach them.
@MainActor
private final class Panes {
    var showsInspector = true
    var hidesList = false
    var inspector: Binding<Bool> { Binding(get: { self.showsInspector }, set: { self.showsInspector = $0 }) }
    var list: Binding<Bool> { Binding(get: { self.hidesList }, set: { self.hidesList = $0 }) }
}

/// A list that can collapse beside an inspector, as an app writes it.
private struct Processes: View {
    @State private var showsInspector = true
    @State private var hidesList = false

    var body: some View {
        Button {
        } label: {
            Text(verbatim: "list \(showsInspector) \(hidesList)")
        }
            .frame(minWidth: 24, maxWidth: .infinity, alignment: .leading)
            .splitViewPaneCollapsed($hidesList)
            .inspector(isPresented: $showsInspector) {
                Text(verbatim: "details \(hidesList)").inspectorColumnWidth(min: 20, ideal: 50)
            }
    }
}

@MainActor
@Suite("Inspector collapse", .rendersEnglishUI)
struct InspectorCollapseTests {
    /// The row and column of the first `text` in `buffer`.
    private func position(of text: String, in buffer: FrameBuffer) -> (row: Int, column: Int)? {
        for (row, line) in buffer.lines.map(\.stripped).enumerated() {
            if let range = line.range(of: text) {
                return (row, line.distance(from: line.startIndex, to: range.lowerBound))
            }
        }
        return nil
    }

    private func drag(
        _ harness: InputChainHarness, _ path: [(x: Int, y: Int)], release: Bool = true, _ build: () -> some View
    ) {
        for (index, point) in path.enumerated() {
            harness.mouse(
                MouseEvent(button: .left, phase: index == 0 ? .pressed : .dragged, x: point.x, y: point.y))
            harness.frame(build())
        }
        if release, let last = path.last {
            harness.mouse(MouseEvent(button: .left, phase: .released, x: last.x, y: last.y))
            harness.frame(build())
        }
    }

    @Test("Dragged to the left edge, the list goes, its minimum honoured on the way; the edge's arrow opens it")
    func listCollapses() {
        let app = TestApp(width: 100, height: 8) { Processes() }
        app.drag(from: CellPoint(x: 49, y: 1), to: CellPoint(x: 14, y: 1))
        #expect(app.screen.location(of: "details")?.x == 25, "the list's minimum")
        app.drag(from: CellPoint(x: 24, y: 1), to: CellPoint(x: 0, y: 1))
        #expect(app.screen.location(of: "details true")?.x == 1, "\(app.screen)")
        app.click(at: CellPoint(x: 0, y: 4))
        #expect(app.screen.location(of: "details false")?.x == 25)
    }

    // MARK: Across launches

    /// A launch of an app that keeps its view state in `store`.
    private func launch(_ store: MockStorageBackend) -> InputChainHarness {
        InputChainHarness(width: 100, height: 6) { environment in
            environment.keepsViewState = true
            environment.defaultAppStorage = DefaultAppStorage(store)
        }
    }

    @Test("A list collapsed in one launch opens in the next at the size it had")
    func relaunchCollapsed() {
        let store = MockStorageBackend()
        let panes = Panes()
        let view = { page(panes, list: panes.list) }
        let first = launch(store)
        first.frame(view())
        first.frame(view())
        drag(first, [(49, 1), (59, 1)], view)
        drag(first, [(59, 1), (0, 1)], view)
        #expect(panes.hidesList)
        let second = launch(store)
        second.frame(view())
        #expect(position(of: "details", in: second.frame(view()))?.column == 1)
        panes.hidesList = false
        #expect(position(of: "details", in: second.frame(view()))?.column == 60)
    }

    /// A list that can collapse, and an inspector that starts 50 columns wide.
    private func page(_ panes: Panes, list: Binding<Bool>) -> some View {
        Text("list").splitViewPaneCollapsed(list).inspector(isPresented: panes.inspector) {
            Text("details").inspectorColumnWidth(min: 20, ideal: 50)
        }
    }
}
