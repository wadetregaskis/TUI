//  🖥️ TUI — A Terminal UI framework for Swift
//  OffWindowSelectionDisabledNavigationTests.swift
//
//  The cursor keys never land on a `.selectionDisabled()` row, drawn or not
//  (owner ruling 2026-12-06, lifting O-04's exemption for navigation). A
//  `List` knew a row refused only once a frame had drawn it, so with a run of
//  disabled rows past the window, or wheeled out of it, Down and Page Down
//  put the cursor on one. The keys now build a row no frame has drawn as a
//  measure to ask it, remembering the answer, and walk on past it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("Cursor keys and selection-disabled rows outside the drawn window")
struct OffWindowSelectionDisabledNavigationTests {

    private struct Row: Identifiable, Equatable {
        let id: Int
        var locked: Bool
    }

    @MainActor
    private final class Fixture {
        var rows: [Row]
        var selection = Set<Int>()
        /// How many times the rows' `ForEach` has built a row.
        var builds = 0
        let tui = TUIContext()
        var env = EnvironmentValues()

        init(count: Int, locked: Set<Int>) {
            rows = (0..<count).map { Row(id: $0, locked: locked.contains($0)) }
            env.focusManager = FocusManager()
            env.applyRuntimeServices(from: tui)
            tui.mouseEventDispatcher.setActiveSupport(.full)
        }

        var handler: ItemListHandler<Int>? {
            env.focusManager?.currentFocused as? ItemListHandler<Int>
        }

        var view: some View {
            List(selection: Binding(get: { self.selection }, set: { self.selection = $0 })) {
                ForEach(rows) { row in
                    // A result builder takes no bare statement: `let _` counts the build.
                    // swiftlint:disable:next redundant_discardable_let
                    let _ = self.builds += 1
                    Text("row \(row.id)").selectionDisabled(row.locked)
                }
            }
            .frame(height: 10)
        }

        func render() {
            tui.stateStorage.beginRenderPass()
            env.focusManager?.beginRenderPass()
            let context = RenderContext(
                availableWidth: 24, availableHeight: 12, environment: env, tuiContext: tui)
            _ = renderToBuffer(view, context: context)
            env.focusManager?.endRenderPass()
            tui.stateStorage.endRenderPass()
        }

        /// Turns the wheel `ticks` times and draws the frame that follows.
        func wheel(down: Bool, _ ticks: Int) throws {
            let handler = try #require(handler)
            for _ in 0..<ticks {
                _ = handler.handleWheelEvent(
                    MouseEvent(button: down ? .scrollDown : .scrollUp, phase: .scrolled, x: 0, y: 0))
            }
            render()
        }

        /// Presses `key` and says how many rows the press built.
        func press(_ key: Key, shift: Bool = false) throws -> Int {
            let handler = try #require(handler)
            let before = builds
            _ = handler.handleKeyEvent(KeyEvent(key: key, shift: shift))
            return builds - before
        }
    }

    @Test("Down passes a run of disabled rows below the window that no frame has drawn")
    func downPassesUndrawnRunBelow() throws {
        let fixture = Fixture(count: 60, locked: Set(1...30))
        fixture.render()
        let handler = try #require(fixture.handler)
        #expect(!handler.selectionDisabledRows.contains(20), "row 20 has not been drawn")

        _ = try fixture.press(.down)
        #expect(handler.focusedIndex == 31, "\(handler.focusedIndex)")
    }

    @Test("Down passes a disabled run the wheel scrolled out of the window")
    func downPassesWheeledAwayRun() throws {
        let fixture = Fixture(count: 60, locked: Set(1...20))
        fixture.render()
        let handler = try #require(fixture.handler)
        try fixture.wheel(down: true, 12)
        #expect(handler.drawnOffset > 20, "the run is above the window (offset \(handler.drawnOffset))")
        #expect(handler.focusedIndex == 0)

        _ = try fixture.press(.down)
        #expect(handler.focusedIndex == 21, "\(handler.focusedIndex)")
    }

    @Test("Up passes a disabled run above the window that no frame has drawn")
    func upPassesUndrawnRunAbove() throws {
        let fixture = Fixture(count: 51, locked: Set(5...49))
        fixture.render()
        let handler = try #require(fixture.handler)
        _ = try fixture.press(.end)
        fixture.render()
        #expect(handler.focusedIndex == 50)
        try fixture.wheel(down: false, 30)
        #expect(handler.drawnOffset == 0, "the window is back at the top (offset \(handler.drawnOffset))")

        _ = try fixture.press(.up)
        #expect(handler.focusedIndex == 4, "\(handler.focusedIndex)")
    }

    @Test("Page Down walks on past the undrawn disabled row it lands on")
    func pageDownWalksOn() throws {
        let fixture = Fixture(count: 60, locked: Set(5...24))
        fixture.render()
        let handler = try #require(fixture.handler)
        _ = try fixture.press(.down)
        _ = try fixture.press(.down)
        #expect(handler.focusedIndex == 2)

        _ = try fixture.press(.pageDown)
        #expect(handler.focusedIndex == 25, "\(handler.focusedIndex)")
    }

    @Test("Down with only disabled rows to the end leaves the cursor, and the second press builds nothing")
    func disabledTailKeepsCursorAndRemembers() throws {
        let fixture = Fixture(count: 40, locked: Set(1...39))
        fixture.render()
        let handler = try #require(fixture.handler)
        #expect(handler.focusedIndex == 0)

        let first = try fixture.press(.pageDown)
        #expect(handler.focusedIndex == 0, "\(handler.focusedIndex)")
        #expect(first > 0, "the undrawn rows were asked")
        #expect(handler.selectionDisabledRows == Set(1...39), "\(handler.selectionDisabledRows.sorted())")

        #expect(try fixture.press(.pageDown) == 0, "the answers are kept")
        #expect(try fixture.press(.down) == 0)
        #expect(handler.focusedIndex == 0, "\(handler.focusedIndex)")
    }

    @Test("A press whose row is drawn builds nothing")
    func drawnRowBuildsNothing() throws {
        let fixture = Fixture(count: 60, locked: [])
        fixture.render()
        let handler = try #require(fixture.handler)
        #expect(try fixture.press(.down) == 0)
        #expect(handler.focusedIndex == 1)
    }
}
