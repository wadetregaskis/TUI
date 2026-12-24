//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyboardLiveBlockMoveTests.swift
//
//  A table of multi-line rows moves the rows themselves under ⌃R, having no
//  slot to draw a faint copy in (`keyboardMoveIsLive`). With several rows
//  selected the slot was numbered for all of them and one row was moved: the
//  first Down moved the cursor's row UP, the others stayed where they were,
//  and the last places could not be reached.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUIListsTestSupport
@testable import TUITestSupport

@MainActor
@Suite("Several rows in hand move as one block where the keyboard moves the rows themselves")
struct KeyboardLiveBlockMoveTests {
    @MainActor
    private final class Rows {
        var items = ["a", "b", "c", "d", "e", "f", "g", "h"]
        var selection: Set<String> = ["c", "e", "f"]
        var binding: Binding<Set<String>> { Binding(get: { self.selection }, set: { self.selection = $0 }) }
    }

    /// Eight rows, "c", "e" and "f" selected, the cursor on "f": a handler as
    /// a multi-line table's is, moving the rows at every step.
    private func makeHandler(_ rows: Rows) -> ItemListHandler<String> {
        let handler = ItemListHandler<String>(
            focusID: "table", itemCount: rows.items.count, viewportHeight: 8, selectionMode: .multi)
        handler.multiSelection = rows.binding
        handler.itemIDs = rows.items
        handler.keyboardMoveIsLive = true
        handler.onMove = { offsets, destination in
            rows.items.move(fromOffsets: offsets, toOffset: destination)
            handler.itemIDs = rows.items
        }
        handler.focusedIndex = 5
        return handler
    }

    @discardableResult
    private func press(_ handler: ItemListHandler<String>, _ key: Key, ctrl: Bool = false) -> Bool {
        handler.handleKeyEvent(KeyEvent(key: key, ctrl: ctrl))
    }

    @Test("Down moves the whole selection down a place, gathered, the cursor on its row")
    func downMovesTheBlock() {
        let rows = Rows()
        let handler = makeHandler(rows)
        #expect(press(handler, .character("r"), ctrl: true))
        #expect(press(handler, .down))
        #expect(rows.items == ["a", "b", "d", "g", "c", "e", "f", "h"] as [String])
        #expect(handler.focusedIndex == 6, "the cursor stays on \"f\"")
    }

    @Test("End takes the block to the last places, and Return leaves it there")
    func endReachesTheLastPlaces() {
        let rows = Rows()
        let handler = makeHandler(rows)
        press(handler, .character("r"), ctrl: true)
        #expect(press(handler, .end))
        #expect(rows.items == ["a", "b", "d", "g", "h", "c", "e", "f"] as [String])
        #expect(press(handler, .enter))
        #expect(rows.items == ["a", "b", "d", "g", "h", "c", "e", "f"] as [String])
        #expect(handler.focusedIndex == 7)
    }

    @Test("Up, then Home, move the block up, in its order")
    func upAndHome() {
        let rows = Rows()
        let handler = makeHandler(rows)
        press(handler, .character("r"), ctrl: true)
        #expect(press(handler, .up))
        #expect(rows.items == ["a", "b", "c", "e", "f", "d", "g", "h"] as [String])
        #expect(press(handler, .home))
        #expect(rows.items == ["c", "e", "f", "a", "b", "d", "g", "h"] as [String])
        #expect(handler.focusedIndex == 2)
    }

    @Test("Escape puts a block that was together back where it was picked up")
    func escapePutsABlockBack() {
        let rows = Rows()
        rows.selection = ["d", "e", "f"]
        let handler = makeHandler(rows)
        press(handler, .character("r"), ctrl: true)
        press(handler, .down)
        press(handler, .down)
        #expect(rows.items == ["a", "b", "c", "g", "h", "d", "e", "f"] as [String])
        #expect(press(handler, .escape))
        #expect(rows.items == ["a", "b", "c", "d", "e", "f", "g", "h"] as [String])
        #expect(handler.focusedIndex == 5, "the cursor back on \"f\"")
    }

    @Test("One row in hand moves as it did")
    func oneRow() {
        let rows = Rows()
        rows.selection = []
        let handler = makeHandler(rows)
        press(handler, .character("r"), ctrl: true)
        press(handler, .down)
        #expect(rows.items == ["a", "b", "c", "d", "e", "g", "f", "h"] as [String])
        press(handler, .escape)
        #expect(rows.items == ["a", "b", "c", "d", "e", "f", "g", "h"] as [String])
    }

    @Test("A live drag of a block grabbed by its last row, cancelled, puts the block back where it was")
    func cancelledLiveDragOfABlock() {
        let fixture = ListReorderFixture(items: ["a", "b", "c", "d", "e", "f", "g", "h"], feedback: .live)
        // Over the content: beside it, the "N more" line takes the row "g" is on, and there's nowhere to drag to.
        fixture.env.scrollIndicatorPlacement = .overContent
        fixture.selection = ["d", "e", "f"]
        let buffer = fixture.render()
        let from = fixture.rowY(buffer, "f")
        fixture.dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 2, y: from))
        fixture.dispatcher.dispatch(MouseEvent(button: .left, phase: .dragged, x: 2, y: fixture.rowY(buffer, "g")))
        #expect(fixture.items == ["a", "b", "c", "g", "d", "e", "f", "h"] as [String])
        fixture.render()
        fixture.handler?.cancelReorder()
        #expect(fixture.items == ["a", "b", "c", "d", "e", "f", "g", "h"] as [String])
    }
}
