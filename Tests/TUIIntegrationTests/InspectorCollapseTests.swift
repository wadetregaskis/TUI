//  🖥️ TUI — A Terminal UI framework for Swift
//  InspectorCollapseTests.swift
//
//  An inspector collapsed by its divider, through `isPresented`, and the view
//  it is on collapsed by the same divider: from the pointer and the keyboard, at
//  every edge, and across launches.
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

/// The report's scenario, as an app writes it: `s` shows the inspector.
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
            .onKeyPress("s") {
                showsInspector = true
                return .handled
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

    /// A list and an inspector that starts 50 columns wide and is never under 20.
    private func page(_ panes: Panes) -> some View {
        Text("list").inspector(isPresented: panes.inspector) {
            Text("details").inspectorColumnWidth(min: 20, ideal: 50)
        }
    }

    @Test("Dragged to the right edge in a running app, the inspector goes; shown again, it is as wide as before")
    func reportedScenario() {
        let app = TestApp(width: 100, height: 8) { Processes() }
        #expect(app.screen.location(of: "details")?.x == 50)
        app.drag(from: CellPoint(x: 49, y: 1), to: CellPoint(x: 99, y: 1))
        #expect(app.screen.contains("list false false"), "\(app.screen)")
        #expect(app.screen.location(of: "details") == nil)
        app.press(.character("s"))
        #expect(app.screen.location(of: "details")?.x == 50)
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

    @Test("The inspector collapses past half its minimum, and back in the same drag opens, focus and all")
    func thresholdAndBack() {
        let harness = InputChainHarness(width: 100, height: 6)
        let panes = Panes()
        let view = { page(panes) }
        harness.frame(view())
        harness.frame(view())
        drag(harness, [(49, 1), (85, 1), (89, 1)], release: false, view)
        #expect(panes.showsInspector)
        #expect(position(of: "details", in: harness.frame(view()))?.column == 80)
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 90, y: 1))
        #expect(!panes.showsInspector)
        let hidden = harness.frame(view())
        #expect(position(of: "details", in: hidden) == nil)
        #expect(!hidden.lines.map(\.stripped).contains { $0.contains("│") || $0.contains("▶") })
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 99, y: 1))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 60, y: 1))
        #expect(panes.showsInspector)
        #expect(position(of: "details", in: harness.frame(view()))?.column == 61)
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 60, y: 1))
        harness.frame(view())
        #expect(harness.focusManager.currentFocusedID?.hasPrefix("split-divider-0") == true)
        harness.press(KeyEvent(key: .left))
        #expect(position(of: "details", in: harness.frame(view()))?.column == 60)
    }

    @Test("End takes the divider to the minimum, and End or Right there collapses the inspector", arguments: [Key.end, .right])
    func keyboard(last: Key) {
        let harness = InputChainHarness(width: 100, height: 6)
        let panes = Panes()
        let view = { page(panes) }
        harness.play([KeyEvent(key: .end)]) { view() }
        #expect(panes.showsInspector)
        #expect(position(of: "details", in: harness.frame(view()))?.column == 80)
        harness.play([KeyEvent(key: last)]) { view() }
        #expect(!panes.showsInspector)
        panes.showsInspector = true
        harness.frame(view())
        #expect(position(of: "details", in: harness.frame(view()))?.column == 50)
    }

    @Test("With no minimum named, the inspector goes at the window's edge and comes back whole")
    func noMinimum() {
        let harness = InputChainHarness(width: 100, height: 6)
        let panes = Panes()
        let view = { Text("list").inspector(isPresented: panes.inspector) { Text("details") } }
        harness.frame(view())
        harness.frame(view())
        drag(harness, [(69, 1), (98, 1)], view)
        #expect(panes.showsInspector)
        drag(harness, [(98, 1), (99, 1)], view)
        #expect(!panes.showsInspector)
        panes.showsInspector = true
        harness.frame(view())
        #expect(position(of: "details", in: harness.frame(view()))?.column == 70, "not the cell it had left")
    }

    @Test("interactiveDismissDisabled on its content keeps the inspector up, and so does a constant binding")
    func kept() {
        let panes = Panes()
        let disabled = {
            Text("list").inspector(isPresented: panes.inspector) {
                Text("details").inspectorColumnWidth(min: 20, ideal: 50).interactiveDismissDisabled()
            }
        }
        let constant = {
            Text("list").inspector(isPresented: .constant(true)) {
                Text("details").inspectorColumnWidth(min: 20, ideal: 50)
            }
        }
        for view in [{ AnyView(disabled()) }, { AnyView(constant()) }] {
            let harness = InputChainHarness(width: 100, height: 6)
            harness.frame(view())
            harness.frame(view())
            drag(harness, [(49, 1), (99, 1)], view)
            harness.play([KeyEvent(key: .end), KeyEvent(key: .right)]) { view() }
            #expect(panes.showsInspector)
            #expect(position(of: "details", in: harness.frame(view()))?.column == 80)
        }
    }

    /// Where the divider starts, the far cell beyond the inspector and the one
    /// beyond the view, for an inspector at `edge` of 60 × 30.
    private static let edges: [(edge: Edge, divider: (x: Int, y: Int), out: (x: Int, y: Int), over: (x: Int, y: Int))] = [
        (.trailing, (29, 1), (59, 1), (0, 1)), (.leading, (30, 1), (0, 1), (59, 1)),
        (.top, (1, 10), (1, 0), (1, 29)), (.bottom, (1, 19), (1, 29), (1, 0)),
    ]

    @Test("At every edge, the divider collapses the inspector one way and the view the other", arguments: 0..<4)
    func everyEdge(index: Int) {
        let (edge, divider, out, over) = Self.edges[index]
        let harness = InputChainHarness(width: 60, height: 30)
        let panes = Panes()
        let view = {
            Text("list").splitViewPaneCollapsed(panes.list)
                .inspector(isPresented: panes.inspector) { Text("details").inspectorColumnWidth(30) }
                .inspectorPlacement(edge)
        }
        harness.frame(view())
        let start = harness.frame(view()).lines.map(\.stripped)
        drag(harness, [divider, out], view)
        #expect(!panes.showsInspector && !panes.hidesList)
        panes.showsInspector = true
        harness.frame(view())
        #expect(harness.frame(view()).lines.map(\.stripped) == start)
        drag(harness, [divider, over], view)
        #expect(panes.showsInspector && panes.hidesList)
        #expect(position(of: "list", in: harness.frame(view())) == nil)
        // The inspector put away too, the view shows: a window is never empty.
        panes.showsInspector = false
        harness.frame(view())
        #expect(position(of: "list", in: harness.frame(view())) != nil)
        panes.showsInspector = true
        harness.frame(view())
        #expect(position(of: "list", in: harness.frame(view())) == nil)
        panes.hidesList = false
        harness.frame(view())
        #expect(harness.frame(view()).lines.map(\.stripped) == start)
    }

    @Test("Windows of no columns to three draw, collapse and show the inspector without a crash", arguments: 0...3)
    func tinyWindows(width: Int) {
        let harness = InputChainHarness(width: width, height: 3)
        let panes = Panes()
        let view = {
            Text("list").frame(minWidth: 10).splitViewPaneCollapsed(panes.list)
                .inspector(isPresented: panes.inspector) { Text("details").inspectorColumnWidth(min: 5, ideal: 9) }
        }
        for key in [Key.end, .end, .home, .home, .enter, .enter] {
            harness.play([KeyEvent(key: key)]) { view() }
            panes.showsInspector = true
        }
        for x in 0..<max(1, width) {
            drag(harness, [(x, 1), (3, 1), (0, 1), (x, 1)], view)
            panes.showsInspector = true
            harness.frame(view())
        }
        #expect(harness.frame(view()).height == 3)
    }

    // MARK: Across launches

    /// A launch of an app that keeps its view state in `store`.
    private func launch(_ store: MockStorageBackend) -> InputChainHarness {
        InputChainHarness(width: 100, height: 6) { environment in
            environment.keepsViewState = true
            environment.defaultAppStorage = DefaultAppStorage(store)
        }
    }

    @Test("Collapsed on a drag, the inspector keeps the width chosen before it for the next launch")
    func relaunch() {
        let store = MockStorageBackend()
        let panes = Panes()
        let view = { page(panes) }
        let first = launch(store)
        first.frame(view())
        first.frame(view())
        drag(first, [(49, 1), (99, 1)], view)
        #expect(!panes.showsInspector)
        panes.showsInspector = true
        let second = launch(store)
        second.frame(view())
        #expect(position(of: "details", in: second.frame(view()))?.column == 50, "nothing was chosen")
        drag(second, [(49, 1), (39, 1)], view)
        drag(second, [(39, 1), (99, 1)], view)
        #expect(!panes.showsInspector)
        panes.showsInspector = true
        let third = launch(store)
        third.frame(view())
        #expect(position(of: "details", in: third.frame(view()))?.column == 40, "the width chosen, not a sliver")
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

    /// ``page(_:)``, the list able to collapse.
    private func page(_ panes: Panes, list: Binding<Bool>) -> some View {
        Text("list").splitViewPaneCollapsed(list).inspector(isPresented: panes.inspector) {
            Text("details").inspectorColumnWidth(min: 20, ideal: 50)
        }
    }
}
