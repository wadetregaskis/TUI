//  🖥️ TUI — A Terminal UI framework for Swift
//  ListHandlerEdgeCaseTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUIView

@MainActor
private final class StubOutlineActivation: OutlineRowActivating {
    func setRowExpanded(_ id: AnyHashable, to target: Bool?, includingDescendants: Bool) -> Bool { false }
    func parentRowID(of id: AnyHashable) -> AnyHashable? { nil }
}

@MainActor
@Suite("ItemListHandler swipe, outline, cursor, selection, and empty-table column keys", .serialized)
struct ListHandlerEdgeCaseTests {

    @Test("Horizontal swipe wheel on a different row dismisses revealed swipe without firing full-swipe")
    func swipeWheelRequiresMatchingRowForFullSwipe() {
        let handler = ItemListHandler<Int>(focusID: "list", itemCount: 5, viewportHeight: 5, selectionMode: .single)
        handler.swipeEdges = [0: [HorizontalEdge.trailing: true], 3: [HorizontalEdge.trailing: true]]
        var fullSwipes = 0
        handler.swipeFullSwipe = { fullSwipes += 1 }
        handler.revealedSwipe = (row: 0, edge: HorizontalEdge.trailing)

        let event = MouseEvent(button: .scrollRight, phase: .scrolled, x: 0, y: 3)
        let handled = handler.handleSwipeWheel(event, row: 3, now: 1_000_000_000)

        #expect(handled)
        #expect(fullSwipes == 0, "swiping on row 3 must not fire row 0's full-swipe action")
        #expect(handler.revealedSwipe == nil)
    }

    @Test("moveFocusOutOfSubtree lands on first landable row instead of non-landable row 0")
    func moveFocusOutOfSubtreeLandsOnFirstLandableRow() {
        let handler = ItemListHandler<Int>(focusID: "list", itemCount: 4, viewportHeight: 4, selectionMode: .single)
        handler.itemIDs = [0, 1, 2, 3]
        handler.selectionDisabledRows = [0]
        handler.outlineActivation = StubOutlineActivation()
        handler.focusedIndex = 2
        handler.isFocusEngaged = true

        let moved = handler.handleKeyEvent(KeyEvent(key: .left))
        #expect(moved)
        #expect(handler.focusedIndex == 1)
    }

    @Test("settleChosenPosition does not jump scroll offset back to row 0 when cursorIsUnplaced")
    func settleChosenPositionDoesNotRevealUnplacedCursor() {
        let handler = ItemListHandler<Int>(focusID: "list", itemCount: 50, viewportHeight: 5, selectionMode: .single)
        handler.focusedIndex = 0
        handler.selectionFollowsCursor = true
        handler.cursorIsPlaced = false
        handler.isFocusEngaged = true
        handler.scrollOffset = 20

        handler.settleChosenPosition(revealingFocus: true)
        #expect(handler.scrollOffset == 20)
    }

    @Test("Clicking a .selectionDisabled(true) row does not overwrite selectionAnchor")
    func clickOnSelectionDisabledRowDoesNotMutateSelectionAnchor() {
        let handler = ItemListHandler<Int>(focusID: "list", itemCount: 4, viewportHeight: 4, selectionMode: .multi)
        handler.itemIDs = [0, 1, 2, 3]
        var selected: Set<Int> = [1]
        handler.multiSelection = Binding(get: { selected }, set: { selected = $0 })
        handler.selectionAnchor = 1
        handler.selectionDisabledRows = [2]

        let click = MouseEvent(button: .left, phase: .released, x: 0, y: 2)
        handler.handleClickSelection(at: 2, event: click)
        #expect(handler.selectionAnchor == 1)
    }

    @Test("Empty table still handles column editing keys")
    func emptyTableStillHandlesColumnKeys() {
        let handler = ItemListHandler<Int>(focusID: "table", itemCount: 0, viewportHeight: 5, selectionMode: .single)
        handler.columnEditing = TableColumnEditing(
            currentColumns: { ["a", "b"] },
            move: { _, _ in },
            resize: { _, _ in },
            openMenu: { _ in },
            menuIsOpen: { false })

        handler.columnFocus = "a"
        let handled = handler.handleKeyEvent(KeyEvent(key: .right))
        #expect(handled)
        #expect(handler.columnFocus == "b")
    }

    @Test("extendSelection on an empty list does not latch a stale selectionAnchor")
    func extendSelectionOnEmptyListLeavesAnchorNil() {
        let handler = ItemListHandler<Int>(focusID: "list", itemCount: 0, viewportHeight: 5, selectionMode: .multi)
        var selected: Set<Int> = []
        handler.multiSelection = Binding(get: { selected }, set: { selected = $0 })

        handler.extendSelection(movingBy: 1)
        #expect(handler.selectionAnchor == nil)
        #expect(selected.isEmpty)

        handler.extendSelection(to: 5)
        #expect(handler.selectionAnchor == nil)
        #expect(selected.isEmpty)
    }

    @Test("extendSelection on a single-row list clamps cleanly to row 0")
    func extendSelectionOnSingleRowClampsToZero() {
        let handler = ItemListHandler<Int>(focusID: "list", itemCount: 1, viewportHeight: 5, selectionMode: .multi)
        handler.itemIDs = [42]
        var selected: Set<Int> = []
        handler.multiSelection = Binding(get: { selected }, set: { selected = $0 })

        handler.extendSelection(to: 10)
        #expect(handler.focusedIndex == 0)
        #expect(handler.selectionAnchor == 0)
        #expect(selected == [42])
    }
}
