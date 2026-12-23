//  🖥️ TUI — A Terminal UI framework for Swift
//  HeldRowFollowsRowsTests.swift
//
//  The rows in hand (⌃R, or a drag) were remembered by their places alone. A
//  row arriving above them, or leaving, from the app's own data — a queue, a
//  feed, a list synced in the background — left the places where they were,
//  on other rows, and the drop moved those. The rows in hand are followed by
//  their ids, as the cursor is, and a move whose row has gone is abandoned.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUIListsTestSupport
import TUITesting

@Observable
@MainActor
private final class Rows {
    var items = ["a", "b", "c", "d"]
    var selection: Set<String> = []
    @ObservationIgnored var moves = 0
}

@MainActor
@Suite("The rows in hand stay in hand when the rows change under them")
struct HeldRowFollowsRowsTests {
    /// A list of `rows` that can be moved.
    private func list(_ rows: Rows) -> TestApp {
        TestApp(width: 30, height: 12) {
            List(selection: Binding(get: { rows.selection }, set: { rows.selection = $0 })) {
                ForEach(rows.items, id: \.self) { Text($0) }
                    .onMove { offsets, destination in
                        rows.moves += 1
                        rows.items.move(fromOffsets: offsets, toOffset: destination)
                    }
            }
        }
    }

    /// A list of `rows`, "c" picked up and its slot moved to the end.
    private func holdingC(_ rows: Rows) -> TestApp {
        let app = list(rows)
        app.press(.tab)
        app.press(.down, times: 2)
        app.press(.character("r"), modifiers: .control)
        app.press(.down)
        return app
    }

    @Test("A row arriving above the row in hand leaves that row in hand")
    func insertAbove() {
        let rows = Rows()
        let app = holdingC(rows)
        rows.items.insert("n", at: 0)
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(rows.items == ["n", "a", "b", "d", "c"] as [String], "\(app.screen)")
    }

    @Test("A row leaving above the row in hand leaves that row in hand")
    func removeAbove() {
        let rows = Rows()
        let app = holdingC(rows)
        rows.items.removeFirst()
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(rows.items == ["b", "d", "c"] as [String], "\(app.screen)")
    }

    @Test("A row arriving below the slot leaves the slot where it was shown")
    func insertBelow() {
        let rows = Rows()
        let app = holdingC(rows)
        rows.items.append("z")
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(rows.items == ["a", "b", "d", "c", "z"] as [String], "\(app.screen)")
    }

    @Test("The row in hand removed, the move is abandoned and Return moves nothing")
    func heldRowRemoved() {
        let rows = Rows()
        let app = holdingC(rows)
        rows.items.remove(at: 2)
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(rows.moves == 0, "\(rows.items)")
        #expect(rows.items == ["a", "b", "d"] as [String])
        // The list is out of its mode. Return was the key it is with nothing
        // in hand, and selected the cursor's row, the one now where "c" was;
        // Up moves the cursor again, and Space selects the row it comes to.
        #expect(rows.selection == ["d"], "\(app.screen)")
        app.press(.up)
        app.press(.space)
        #expect(rows.selection == ["b", "d"], "\(app.screen)")
    }

    @Test("Two rows in hand both follow a row arriving above them")
    func blockFollows() throws {
        let rows = Rows()
        let app = list(rows)
        // "b" and "c" selected, the cursor on "c", and both picked up.
        app.press(.tab)
        app.press(.down)
        app.press(.space)
        app.press(.down)
        app.press(.space)
        try #require(rows.selection == ["b", "c"], "\(app.screen)")
        app.press(.character("r"), modifiers: .control)
        app.press(.down)
        rows.items.insert("n", at: 0)
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(rows.items == ["n", "a", "d", "b", "c"] as [String], "\(app.screen)")
    }

    /// A live drag moves the data at each step, so its rows are where the
    /// last step sent them: a row arriving above them between two steps left
    /// the next step moving the row that came to their place.
    @Test("A live drag's row stays in hand when a row arrives above it between two steps")
    func liveDragFollows() {
        let fixture = ListReorderFixture(items: ["a", "b", "c", "d", "e", "f"], feedback: .live)
        var buffer = fixture.render()
        fixture.dispatcher.dispatch(
            MouseEvent(button: .left, phase: .pressed, x: 2, y: fixture.rowY(buffer, "c")))
        buffer = fixture.render()
        fixture.dispatcher.dispatch(
            MouseEvent(button: .left, phase: .dragged, x: 2, y: fixture.rowY(buffer, "d")))
        #expect(fixture.items == ["a", "b", "d", "c", "e", "f"] as [String])
        fixture.render()
        fixture.items.insert("n", at: 0)
        buffer = fixture.render()
        fixture.dispatcher.dispatch(
            MouseEvent(button: .left, phase: .dragged, x: 2, y: fixture.rowY(buffer, "e")))
        #expect(fixture.items == ["n", "a", "b", "d", "e", "c", "f"] as [String])
        // And a cancel puts it back between the rows it came from.
        fixture.render()
        fixture.handler?.cancelReorder()
        #expect(fixture.items == ["n", "a", "b", "c", "d", "e", "f"] as [String])
    }
}
