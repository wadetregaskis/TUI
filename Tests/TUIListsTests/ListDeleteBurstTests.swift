//  🖥️ TUI — A Terminal UI framework for Swift
//  ListDeleteBurstTests.swift
//
//  Several Deletes read before one frame: key repeat over a slow frame, or a
//  pasted burst. Each acted on the rows as the last frame numbered them, when
//  the first had already changed the app's data: a row marked
//  `.deleteDisabled()` was deleted from the place the deleted row left, and
//  `onDelete` was handed an offset past the end of what remained.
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
@Suite("A second Delete waits for the frame that draws the first")
struct ListDeleteBurstTests {
    /// The app's rows, and every set of offsets `onDelete` was handed.
    @MainActor
    private final class Rows {
        var items = ["a", "b", "c"]
        var deletes: [[Int]] = []
    }

    /// A handler over three rows as a frame left it, its cursor on `cursor`.
    /// Nothing here refreshes its numbers when a row goes: only a frame does.
    private func makeHandler(_ rows: Rows, cursor: Int, locked: Set<Int> = []) -> ItemListHandler<String> {
        let handler = ItemListHandler<String>(
            focusID: "list", itemCount: rows.items.count, viewportHeight: 5, selectionMode: .single)
        let count = rows.items.count
        handler.deletableRowSpan = { _ in 0..<count }
        handler.deleteDisabledRows = locked
        handler.onDelete = { offsets in
            rows.deletes.append(Array(offsets))
            rows.items.remove(atOffsets: offsets)
        }
        handler.focusedIndex = cursor
        return handler
    }

    @discardableResult
    private func press(_ handler: ItemListHandler<String>, _ key: Key) -> Bool {
        handler.handleKeyEvent(KeyEvent(key: key))
    }

    /// What a frame does for the handler's numbers, as far as these tests ask.
    private func frame(_ handler: ItemListHandler<String>, _ rows: Rows, locked: Set<Int> = []) {
        handler.itemCount = rows.items.count
        let count = rows.items.count
        handler.deletableRowSpan = { _ in 0..<count }
        handler.deleteDisabledRows = locked
        handler.syncFrameInputs(
            environment: EnvironmentValues(), reorderFeedback: .dimmed, keyboardMoveIsLive: false, rowHeight: nil)
    }

    @Test("Two Deletes before a frame leave a locked row that slid into the cursor's place")
    func lockedRowIsKept() {
        let rows = Rows()
        let handler = makeHandler(rows, cursor: 0, locked: [1])
        #expect(press(handler, .delete))
        #expect(press(handler, .delete), "the second is the list's, and does nothing yet")
        #expect(rows.items == ["b", "c"] as [String], "\"b\" is locked")
    }

    @Test("Three Deletes before a frame hand onDelete no offset past the rows left")
    func noOffsetPastTheEnd() {
        let rows = Rows()
        let handler = makeHandler(rows, cursor: 1)
        press(handler, .delete)
        press(handler, .delete)
        press(handler, .delete)
        #expect(rows.deletes == [[1]] as [[Int]], "\(rows.deletes)")
        #expect(rows.items == ["a", "c"] as [String])
    }

    @Test("After the frame, Delete deletes again")
    func deletesAgainAfterAFrame() {
        let rows = Rows()
        let handler = makeHandler(rows, cursor: 0)
        press(handler, .delete)
        frame(handler, rows)
        #expect(press(handler, .delete))
        #expect(rows.items == ["c"] as [String])
    }

    /// A list emptied by a delete has nothing left to delete, so once that
    /// frame has drawn the key is not the list's: the hold is on a second
    /// Delete before the frame, not on the key for good.
    @Test("An emptied list gives Delete back once it has drawn")
    func emptiedListLetsDeleteThrough() {
        let items = MainActorBox(["only"])
        let fixture = ListSectionEditingFixture()
        func render() {
            fixture.render(
                List(selection: .constant(String?.none)) {
                    ForEach(items.value, id: \.self) { Text($0) }
                        .onDelete { items.value.remove(atOffsets: $0) }
                }
                .frame(height: 6))
        }
        render()
        #expect(fixture.pressDelete(onRow: 0, named: "only"))
        #expect(items.value.isEmpty)
        #expect(fixture.handler?.handleKeyEvent(KeyEvent(key: .delete)) == true, "held until the frame")
        render()
        #expect(fixture.handler?.handleKeyEvent(KeyEvent(key: .delete)) == false, "the key falls through")
    }
}
