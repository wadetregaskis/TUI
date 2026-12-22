//  🖥️ TUI — A Terminal UI framework for Swift
//  HeldRowKeyTests.swift
//
//  With a row picked up by ⌃R the cursor is parked beside the row's slot, so
//  that an enclosing scroller follows the slot: a neighbour of the faint copy
//  the list shows as in hand. The keys that act on the cursor row went on
//  acting on it. Delete deleted the neighbour and left the rows in hand
//  numbered as before the delete, so Return then moved another row again;
//  Space selected the neighbour; a typed letter walked the cursor away.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("A row in hand keeps the keys that act on the cursor row off its neighbours", .rendersEnglishUI)
struct HeldRowKeyTests {
    /// The rows, and what the list's actions did to them.
    @MainActor
    private final class Rows {
        var items = ["a", "b", "c", "d", "e"]
        var selected: [String] = []
    }

    /// A handler over five rows that can be moved and deleted, its cursor on "c".
    private func makeHandler(_ rows: Rows) -> ItemListHandler<String> {
        let handler = ItemListHandler<String>(
            focusID: "list", itemCount: rows.items.count, viewportHeight: 5, selectionMode: .single)
        handler.canFloatDraggedRow = true
        handler.onMove = { offsets, destination in
            rows.items.move(fromOffsets: offsets, toOffset: destination)
            handler.itemCount = rows.items.count
        }
        handler.deletableRowSpan = { _ in 0..<rows.items.count }
        handler.onDelete = { offsets in
            rows.items.remove(atOffsets: offsets)
            handler.itemCount = rows.items.count
        }
        handler.focusedIndex = 2
        return handler
    }

    @discardableResult
    private func press(_ handler: ItemListHandler<String>, _ key: Key, ctrl: Bool = false) -> Bool {
        handler.handleKeyEvent(KeyEvent(key: key, ctrl: ctrl))
    }

    private func pickUp(_ handler: ItemListHandler<String>) -> Bool {
        press(handler, .character("r"), ctrl: true)
    }

    @Test("Delete with the slot moved down deletes no row")
    func deleteBelowTheSlot() {
        let rows = Rows()
        let handler = makeHandler(rows)
        #expect(pickUp(handler))
        #expect(press(handler, .down))
        #expect(press(handler, .delete), "Delete is the list's while a row is in hand")
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String])
        #expect(handler.isKeyboardMove, "and the row stays in hand")
    }

    @Test("Delete with the slot moved up deletes no row, and Return then lands the row that was picked up")
    func deleteAboveTheSlotThenPlace() {
        let rows = Rows()
        let handler = makeHandler(rows)
        #expect(pickUp(handler))
        #expect(press(handler, .up))
        press(handler, .backspace)
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String])
        #expect(press(handler, .enter))
        #expect(rows.items == ["a", "c", "b", "d", "e"] as [String])
        #expect(!handler.isKeyboardMove)
    }

    @Test("A typed letter leaves the cursor beside the slot")
    func typedLetterDoesNotTypeSelect() {
        let rows = Rows()
        let handler = makeHandler(rows)
        #expect(pickUp(handler))
        #expect(press(handler, .down))
        let cursor = handler.focusedIndex
        #expect(press(handler, .character("a")), "a letter is taken, as type select takes it")
        #expect(handler.pendingTypeSelect == nil, "and names no row to find")
        #expect(handler.focusedIndex == cursor)
        #expect(handler.isKeyboardMove)
    }

    @Test("Tab still goes on to the next control, and Escape still puts the row back")
    func otherKeysKeepTheirMeaning() {
        let rows = Rows()
        let handler = makeHandler(rows)
        #expect(pickUp(handler))
        #expect(press(handler, .down))
        #expect(!press(handler, .tab))
        #expect(handler.isKeyboardMove)
        #expect(press(handler, .escape))
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String])
        #expect(handler.focusedIndex == 2)
    }

    @Test("With no row in hand Delete deletes the cursor row, as ever")
    func deleteWithNothingInHand() {
        let rows = Rows()
        let handler = makeHandler(rows)
        #expect(press(handler, .delete))
        #expect(rows.items == ["a", "b", "d", "e"] as [String])
    }
}
