//  🖥️ TUI — A Terminal UI framework for Swift
//  ListElementDropIndexTests.swift
//
//  `ForEach.dropDestination(for:action:)` over a loop whose elements draw
//  several rows each. The index the action is given is an offset into the
//  loop's collection, as `.onDelete`'s and `.onMove`'s are; the list handed
//  it the row the drop landed before. Two elements of two rows gave 4 for a
//  drop past the last row, where the `insert(contentsOf:at:)` the modifier is
//  documented with traps, and 2 for a drop between the two elements.
//
//  One row per element, where the two are one number, is
//  `ListRowDropDestinationTests`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIDragAndDrop
@testable import TUIFoundation
import TUILists
@testable import TUITestSupport

@MainActor
@Suite("A drop among elements of several rows lands at an element's offset", .serialized)
struct ListElementDropIndexTests {
    /// What the rows of a list are made of.
    private enum Rows {
        /// Two views from every element.
        case pairs
        /// Two views from every element but "b", which makes one.
        case varying
    }

    /// A list of `names`, each a title row and (as `rows` says) a detail row,
    /// with the drops it was handed.
    @MainActor
    private final class Stage {
        let tui = TUIContext()
        let names: [String]
        let rows: Rows
        var inserted: [Int] = []
        private let context: RenderContext

        init(_ names: [String], rows: Rows) {
            self.names = names
            self.rows = rows
            var environment = EnvironmentValues()
            environment.focusManager = FocusManager()
            environment.applyRuntimeServices(from: tui)
            tui.mouseEventDispatcher.setActiveSupport(.full)
            var context = RenderContext(
                availableWidth: 24, availableHeight: 14, environment: environment, tuiContext: tui)
            context.hasExplicitHeight = true
            self.context = context
        }

        @discardableResult
        func render() -> [String] {
            tui.mouseEventDispatcher.beginRenderPass()
            tui.dragAndDropSession.beginFrame()
            let varying = rows == .varying
            let view = List {
                ForEach(names, id: \.self) { name in
                    Text("title " + name)
                    if !varying || name != "b" { Text("detail " + name) }
                }
                .dropDestination(for: String.self) { [self] _, index in inserted.append(index) }
            }
            .frame(height: 12)
            let buffer = renderToBuffer(view, context: context)
            tui.mouseEventDispatcher.setRegions(buffer.hitTestRegions)
            return buffer.lines.map(\.stripped)
        }

        /// The line `text` is drawn on.
        func line(of text: String) -> Int? {
            render().firstIndex { $0.contains(text) }
        }

        /// Drags a payload from elsewhere to `line`, lets the gap settle under
        /// the still pointer, and drops.
        func drop(atLine line: Int) {
            tui.dragAndDropSession.lastAbsoluteEvent = MouseEvent(button: .left, phase: .dragged, x: 3, y: line)
            tui.dragAndDropSession.begin(payload: "new", preview: FrameBuffer(text: "new"))
            render()
            tui.dragAndDropSession.dragMoved()
            render()
            _ = tui.dragAndDropSession.performDrop()
        }
    }

    @Test("Past the last row, the index is the number of elements")
    func pastTheLastRow() throws {
        let stage = Stage(["a", "b"], rows: .pairs)
        let last = try #require(stage.line(of: "detail b"))
        stage.drop(atLine: last + 1)
        #expect(stage.inserted == [2], "two elements, four rows: \(stage.inserted)")
    }

    @Test("On an element's first row, the index is that element's")
    func betweenTwoElements() throws {
        let stage = Stage(["a", "b"], rows: .pairs)
        stage.drop(atLine: try #require(stage.line(of: "title b")))
        #expect(stage.inserted == [1], "\(stage.inserted)")
    }

    @Test("On an element's second row, the drop lands before that element, and the gap opens above it")
    func insideAnElement() throws {
        let stage = Stage(["a", "b", "c"], rows: .pairs)
        let title = try #require(stage.line(of: "title b"))
        stage.tui.dragAndDropSession.lastAbsoluteEvent = MouseEvent(
            button: .left, phase: .dragged, x: 3, y: title + 1)
        stage.tui.dragAndDropSession.begin(payload: "new", preview: FrameBuffer(text: "new"))
        let hovering = stage.render()
        #expect(
            hovering.firstIndex { $0.contains("title b") } == title + 1,
            "the gap opens above the element, not between its rows: \(hovering)")
        #expect(hovering.firstIndex { $0.contains("detail b") } == title + 2, "\(hovering)")
        _ = stage.tui.dragAndDropSession.performDrop()
        #expect(stage.inserted == [1], "\(stage.inserted)")
    }

    @Test("Where elements draw different numbers of rows, the index still counts elements")
    func elementsOfVaryingRows() throws {
        let stage = Stage(["a", "b", "c"], rows: .varying)
        stage.drop(atLine: try #require(stage.line(of: "title c")))
        #expect(stage.inserted == [2], "a's two rows and b's one come before it: \(stage.inserted)")

        let end = Stage(["a", "b", "c"], rows: .varying)
        let last = try #require(end.line(of: "detail c"))
        end.drop(atLine: last + 1)
        #expect(end.inserted == [3], "three elements, five rows: \(end.inserted)")
    }
}
