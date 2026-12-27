//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyboardRowMoveTests.swift
//
//  Reordering rows without a mouse: Ctrl-R picks the focused row up, the
//  movement keys move its landing slot, Return places it and Escape puts it
//  back. The mode exists because the obvious alternative — a modifier with the
//  arrow keys — is dead on Apple Terminal, which strips modifiers from Up/Down.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("Keyboard row move", .rendersEnglishUI)
struct KeyboardRowMoveTests {

    /// A handler over five rows, wired the way a render wires one.
    private func makeHandler(
        _ rows: RowBox, feedback: RowReorderFeedback = .live, reorderable: Bool = true
    ) -> ItemListHandler<String> {
        let handler = ItemListHandler<String>(
            focusID: "list", itemCount: rows.items.count, viewportHeight: 5,
            selectionMode: .single)
        handler.reorderFeedback = feedback
        handler.canFloatDraggedRow = true
        if reorderable {
            handler.onMove = { offsets, destination in
                rows.items.move(fromOffsets: offsets, toOffset: destination)
                handler.itemCount = rows.items.count
            }
        }
        return handler
    }

    /// The rows, in a reference type so `onMove` (which fires later, from a key
    /// event) writes back into the same array the assertions read.
    @MainActor
    private final class RowBox {
        var items = ["a", "b", "c", "d", "e"]
    }

    // MARK: - The gesture

    @Test("Pick up, move down twice, place")
    func moveDown() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        #expect(pickUpListRow(handler))
        #expect(pressListKey(handler, .down))
        #expect(pressListKey(handler, .down))
        #expect(pressListKey(handler, .enter))
        #expect(rows.items == ["b", "c", "a", "d", "e"] as [String])
        #expect(!handler.isKeyboardMove, "and the row is out of hand")
    }

    @Test("Escape puts the row back where it was picked up")
    func escapeRestores() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        handler.focusedIndex = 1
        #expect(pickUpListRow(handler))
        #expect(pressListKey(handler, .down))
        #expect(pressListKey(handler, .down))
        #expect(pressListKey(handler, .escape))
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String])
        #expect(handler.focusedIndex == 1, "…and the cursor goes back with it")
    }

    /// Home/End/Page are what make a long move cheap: pick up, End, Return —
    /// rather than two hundred presses of Down.
    @Test("Home and End move the slot the whole way")
    func homeAndEnd() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        handler.focusedIndex = 2
        #expect(pickUpListRow(handler))
        #expect(pressListKey(handler, .end))
        #expect(pressListKey(handler, .enter))
        #expect(rows.items == ["a", "b", "d", "e", "c"])

        #expect(pickUpListRow(handler))
        #expect(pressListKey(handler, .home))
        #expect(pressListKey(handler, .enter))
        #expect(rows.items.first == "c")
    }

    @Test("Ctrl-R again places the row — the pick-up key is a toggle")
    func pickUpTogglesPlace() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        #expect(pickUpListRow(handler))
        #expect(pressListKey(handler, .down))
        #expect(pickUpListRow(handler))
        #expect(!handler.isKeyboardMove)
        #expect(rows.items == ["b", "a", "c", "d", "e"])
    }

    @Test("A list with no onMove ignores the key entirely")
    func withoutOnMove() {
        let rows = RowBox()
        let handler = makeHandler(rows, reorderable: false)
        #expect(!pickUpListRow(handler), "unhandled, so an app binding on Ctrl-R still works")
        #expect(!handler.isKeyboardMove)
    }

    /// Focus can leave at any time — Tab, a click elsewhere — and the keys that
    /// would place the row go with it.
    @Test("Losing focus abandons the move")
    func focusLossCancels() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        #expect(pickUpListRow(handler))
        #expect(pressListKey(handler, .down))
        handler.onFocusLost()
        #expect(!handler.isKeyboardMove)
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String], "put back, not left half-moved")
    }

    // MARK: - Keys during a mouse drag

    /// While a MOUSE drag is in flight the navigators scroll and leave the
    /// cursor alone. Moving the cursor there is confusing in a specific way:
    /// the next pointer movement snaps it back, because the drag re-points it
    /// at the row under the pointer.
    @Test("Navigators scroll during a mouse drag instead of moving the cursor")
    func navigatorsScrollDuringAMouseDrag() {
        let rows = RowBox()
        let handler = ItemListHandler<String>(
            focusID: "list", itemCount: 40, viewportHeight: 5, selectionMode: .single)
        handler.onMove = { _, _ in }
        handler.focusedIndex = 1
        handler.beginReorder(grabbing: 1)
        handler.dragReorder(toContentY: 1)  // any movement makes it a drag
        #expect(handler.isReordering && !handler.isKeyboardMove)

        #expect(handler.handleKeyEvent(KeyEvent(key: .down)))
        #expect(handler.scrollOffset == 1, "the viewport moved")
        #expect(handler.focusedIndex == 1, "the cursor did not")

        #expect(handler.handleKeyEvent(KeyEvent(key: .down, shift: true)))
        #expect(handler.scrollOffset > 1, "and Shift scrolls coarsely")
        #expect(handler.focusedIndex == 1)

        #expect(handler.handleKeyEvent(KeyEvent(key: .end)))
        #expect(handler.scrollOffset == handler.maxOffset)
        #expect(handler.focusedIndex == 1, "still the row in hand")
        _ = rows
    }

    // MARK: - The whole selection

    /// A handler with a real multi-selection binding, so the reorder can read
    /// which rows are selected.
    private func multiHandler(_ rows: RowBox, selected: Set<String>) -> ItemListHandler<String> {
        let box = SelectionBox(selected)
        let handler = ItemListHandler<String>(
            focusID: "list", itemCount: rows.items.count, viewportHeight: 5,
            selectionMode: .multi)
        handler.multiSelection = box.binding
        handler.itemIDs = rows.items
        handler.onMove = { offsets, destination in
            rows.items.move(fromOffsets: offsets, toOffset: destination)
            handler.itemIDs = rows.items
            handler.itemCount = rows.items.count
        }
        return handler
    }

    @MainActor
    private final class SelectionBox {
        var value: Set<String>
        init(_ value: Set<String>) { self.value = value }
        var binding: Binding<Set<String>> { Binding(get: { self.value }, set: { self.value = $0 }) }
    }

    /// macOS's rule: grab ANY selected row and they all come. Disjoint rows
    /// land as one block, in their original relative order.
    @Test("A disjoint selection moves as one block, keeping its order")
    func disjointSelectionMovesAsABlock() {
        let rows = RowBox()  // a b c d e
        let handler = multiHandler(rows, selected: ["b", "d", "e"])
        handler.focusedIndex = 3  // d — one of the selected rows
        #expect(pickUpListRow(handler))
        #expect(handler.heldRowCount == 3, "the whole selection came")

        #expect(pressListKey(handler, .home))
        #expect(pressListKey(handler, .enter))
        #expect(rows.items == ["b", "d", "e", "a", "c"] as [String], "one block, original order")
    }

    /// Dragging an UNSELECTED row takes only it — which is what makes it
    /// possible to move a row out of a selection without clearing it first.
    @Test("An unselected row moves alone")
    func unselectedRowMovesAlone() {
        let rows = RowBox()
        let handler = multiHandler(rows, selected: ["b", "d"])
        handler.focusedIndex = 0  // a, not selected
        #expect(pickUpListRow(handler))
        #expect(handler.heldRowCount == 1)
        #expect(pressListKey(handler, .end))
        #expect(pressListKey(handler, .enter))
        #expect(rows.items == ["b", "c", "d", "e", "a"] as [String])
    }

    /// `.live` moves the data at every step, which several rows must not do:
    /// they are only a block once they land, and one `onMove` could never
    /// scatter them back if the move were cancelled.
    @Test("Several rows in hand always preview with a slot, never live")
    func multiRowNeverPreviewsLive() {
        let rows = RowBox()
        let handler = multiHandler(rows, selected: ["b", "c"])
        handler.reorderFeedback = .live
        handler.focusedIndex = 1
        #expect(pickUpListRow(handler))
        #expect(handler.effectiveReorderFeedback == .dimmed)
        #expect(pressListKey(handler, .end))
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String], "nothing moved yet")
        #expect(pressListKey(handler, .escape))
        #expect(rows.items == ["a", "b", "c", "d", "e"], "and the cancel is free")
    }

    // MARK: - Auto-scroll follow

    /// Auto-scroll engages at the CONTROL's edge — the indicator line, the
    /// header — which is by definition not a droppable row. The re-target
    /// replayed that position verbatim, resolved it to nothing, and left the
    /// slot where it was while the rows streamed past underneath: the "the
    /// dragged item stops following until you wiggle the mouse" report.
    @Test("A drag target held at the edge follows the auto-scroll")
    func autoScrollRetargetsOntoTheRows() {
        let rows = RowBox()
        let handler = makeHandler(rows, feedback: .dimmed)
        handler.viewportHeight = 3
        handler.contentHeight = 3

        // A frame's worth of geometry: three rows on lines 0...2. The pointer is
        // parked on line 4 — past the last row, where the bottom hot margin is.
        func publish(startingAt first: Int) {
            handler.publishRowBands(
                (0..<3).map {
                    .init(entry: .row(first + $0), yStart: $0, height: 1)
                })
        }
        publish(startingAt: 0)
        handler.beginReorder(grabbing: 0)
        handler.dragReorder(toContentY: 4)
        let offTheRows = handler.reorder?.targetOffset

        // Now the viewport scrolls under the motionless pointer, exactly as
        // auto-scroll does, and republishes its bands.
        handler.isAutoScrolling = true
        publish(startingAt: 1)
        let followed = handler.reorder?.targetOffset

        #expect(followed != nil, "the target survives a scroll under a still pointer")
        #expect(followed != offTheRows, "and moves with the rows")
    }

    // MARK: - Nudging

    /// The accelerator: one keystroke, one place, no mode. Ctrl+↑/↓ — the
    /// editor convention, as far as a terminal permits it.
    @Test("Ctrl-arrow moves the focused row one place, with no mode")
    func nudge() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        handler.focusedIndex = 2
        #expect(pressListKey(handler, .down, ctrl: true))
        #expect(rows.items == ["a", "b", "d", "c", "e"] as [String])
        #expect(handler.focusedIndex == 3, "the cursor rides along with the row")
        #expect(!handler.isKeyboardMove, "nothing to leave")

        #expect(pressListKey(handler, .up, ctrl: true))
        #expect(pressListKey(handler, .up, ctrl: true))
        #expect(rows.items == ["a", "c", "b", "d", "e"] as [String])
    }

    @Test("A nudge at the end of the list is a no-op, not a wrap")
    func nudgeClampsAtTheEnds() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        handler.focusedIndex = 0
        #expect(pressListKey(handler, .up, ctrl: true))
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String], "nowhere above the first row")
        handler.focusedIndex = 4
        #expect(pressListKey(handler, .down, ctrl: true))
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String], "nor below the last")
    }

    /// Without `onMove` there is nothing to reorder, and the chord is not the
    /// plain arrow either: it does nothing, and goes on for something else to
    /// take (MODKEY-1).
    @Test("A list with no onMove moves nothing, not even the cursor")
    func nudgeNeedsOnMove() {
        let rows = RowBox()
        let handler = makeHandler(rows, reorderable: false)
        #expect(!pressListKey(handler, .down, ctrl: true))
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String])
        #expect(handler.focusedIndex == 0, "neither the cursor nor the rows moved")
    }

    /// Mid-move the same chords move the SLOT, so the two ways of reordering do
    /// not contradict each other under the fingers.
    @Test("While a row is held, Ctrl-arrow moves its slot")
    func nudgeMovesTheSlotWhileHeld() {
        let rows = RowBox()
        let handler = makeHandler(rows, feedback: .dimmed)
        #expect(pickUpListRow(handler))
        #expect(pressListKey(handler, .down, ctrl: true))
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String], "the slot moved, not the data")
        #expect(handler.reorderPlaceholder?.slot == 1)
        #expect(pressListKey(handler, .enter))
        #expect(rows.items == ["b", "a", "c", "d", "e"] as [String])
    }

    /// macOS binds ⌃↑/⌃↓ to Mission Control, so on a stock Mac the editor
    /// convention never reaches the app. Option is what it leaves alone.
    @Test("Option+arrow nudges as well as Ctrl+arrow")
    func optionArrowNudges() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        handler.focusedIndex = 0
        #expect(handler.handleKeyEvent(KeyEvent(key: .down, alt: true)))
        #expect(rows.items == ["b", "a", "c", "d", "e"] as [String])
        #expect(handler.handleKeyEvent(KeyEvent(key: .up, alt: true)))
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String])
    }

    /// Shift is the coarse step everywhere else in the framework; it rides on
    /// top of whatever chord the move is bound to rather than needing its own.
    @Test("Shift makes a nudge jump by the configured multiplier")
    func shiftAcceleratesTheNudge() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        handler.shiftStepMultiplier = 3
        handler.focusedIndex = 0
        #expect(handler.handleKeyEvent(KeyEvent(key: .down, alt: true, shift: true)))
        #expect(rows.items == ["b", "c", "d", "a", "e"] as [String], "three places, not one")
        #expect(handler.focusedIndex == 3, "and the cursor rode along")
    }

    /// The fast way to send a row to an end — the reordering counterpart of
    /// Home/End, with no mode to enter.
    @Test("Option+Home/End send the row to the ends; Option+Page moves a screenful")
    func optionJumpsMoveTheRow() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        handler.focusedIndex = 2
        #expect(handler.handleKeyEvent(KeyEvent(key: .end, alt: true)))
        #expect(rows.items == ["a", "b", "d", "e", "c"])
        #expect(handler.handleKeyEvent(KeyEvent(key: .home, alt: true)))
        #expect(rows.items == ["c", "a", "b", "d", "e"] as [String])

        handler.focusedIndex = 0
        handler.viewportHeight = 3  // a screenful is two rows
        #expect(handler.handleKeyEvent(KeyEvent(key: .pageDown, alt: true)))
        #expect(rows.items == ["a", "b", "c", "d", "e"] as [String], "c moved down two")
    }

    @Test("Shift makes the held row jump by the multiplier too")
    func shiftAcceleratesTheHeldRow() {
        let rows = RowBox()
        let handler = makeHandler(rows, feedback: .dimmed)
        handler.shiftStepMultiplier = 3
        handler.focusedIndex = 0
        #expect(pickUpListRow(handler))
        // The bare arrows belong to the mode, so Shift cannot arrive as a bound
        // chord — the multiplier has to be applied on that path as well.
        #expect(handler.handleKeyEvent(KeyEvent(key: .down, shift: true)))
        #expect(handler.reorderPlaceholder?.slot == 3, "three slots down, not one")
        #expect(pressListKey(handler, .enter))
        #expect(rows.items == ["b", "c", "d", "a", "e"] as [String])
    }

    // MARK: - Feedback

    /// A KEYBOARD move always previews with a slot, whatever the view asked
    /// for: the faint copy is the only sign the mode is on, and `.live` — which
    /// just shuffles the data — shows nothing at all. So no mode moves the data
    /// until the row is placed.
    @Test("A keyboard move previews with a slot even when the view asked for .live")
    func feedbackDecidesWhenTheDataMoves() {
        let live = RowBox()
        let liveHandler = makeHandler(live, feedback: .live)
        #expect(pickUpListRow(liveHandler))
        #expect(liveHandler.effectiveReorderFeedback == .dimmed)
        #expect(pressListKey(liveHandler, .down))
        #expect(live.items == ["a", "b", "c", "d", "e"] as [String], "not yet — the slot moved")
        #expect(pressListKey(liveHandler, .enter))
        #expect(live.items == ["b", "a", "c", "d", "e"] as [String], "…now")

        let dimmed = RowBox()
        let dimmedHandler = makeHandler(dimmed, feedback: .dimmed)
        #expect(pickUpListRow(dimmedHandler))
        #expect(pressListKey(dimmedHandler, .down))
        #expect(dimmed.items == ["a", "b", "c", "d", "e"] as [String], "not yet — the slot moved")
        #expect(dimmedHandler.reorderPlaceholder?.slot == 1)
        #expect(pressListKey(dimmedHandler, .enter))
        #expect(dimmed.items == ["b", "a", "c", "d", "e"] as [String], "…now")
    }

    /// `.cursor` puts the row on the pointer, and a keyboard move has no
    /// pointer — so it shows what `.dimmed` shows instead of an empty gap and a
    /// row that is nowhere.
    @Test("Cursor feedback falls back to dimmed for a keyboard move")
    func cursorFallsBackForKeyboardMoves() {
        let rows = RowBox()
        let handler = makeHandler(rows, feedback: .cursor)
        #expect(handler.effectiveReorderFeedback == .cursor, "…while nothing is moving")
        #expect(pickUpListRow(handler))
        #expect(handler.effectiveReorderFeedback == .dimmed)
        #expect(handler.reorderFloatingRow == nil, "nothing rides a pointer that isn't there")
    }

    /// The same fallback where there is no drag session to draw a floating row
    /// above the frame — a mouse drag in that build would otherwise show a gap
    /// and no row at all.
    @Test("Cursor feedback falls back to dimmed when no row can be floated")
    func cursorFallsBackWithoutADragSession() {
        let rows = RowBox()
        let handler = makeHandler(rows, feedback: .cursor)
        handler.canFloatDraggedRow = false
        #expect(handler.effectiveReorderFeedback == .dimmed)
    }

    // MARK: - The rest of the grammar

    /// The mode is safe to be in because nothing else changes meaning: a key it
    /// does not claim keeps its own, and the row stays in hand.
    @Test("An unclaimed key keeps its meaning and the row stays held")
    func unclaimedKeysFallThrough() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        #expect(pickUpListRow(handler))
        #expect(!pressListKey(handler, .tab), "Tab still moves focus onward")
        #expect(handler.isKeyboardMove)
    }

    /// Escape has to be CLAIMED, not merely handled: `InputHandler` routes a
    /// claimed Escape through the focus system before the status bar or a
    /// page-level handler, and without the claim the example app's "⎋ back"
    /// navigated out of the page mid-move. Only a render publishes it, which is
    /// why no amount of handler-level testing caught it.
    @Test("A held row claims Escape, and says so in the status bar")
    func heldRowClaimsEscape() {
        let tui = TUIContext()
        var env = EnvironmentValues()
        env.focusManager = FocusManager()
        env.applyRuntimeServices(from: tui)
        // Its own status bar: the default is a shared instance, so a parallel
        // test's claim ("close menu") leaks into this one's first assertion.
        env.statusBar = StatusBarState()
        let context = RenderContext(
            availableWidth: 20, availableHeight: 8, environment: env, tuiContext: tui)

        var items = ["a", "b", "c"]
        let view = List {
            ForEach(items, id: \.self) { Text($0) }
                .onMove { items.move(fromOffsets: $0, toOffset: $1) }
        }
        env.focusManager?.beginRenderPass()
        _ = renderToBuffer(view, context: context)
        env.focusManager?.endRenderPass()
        #expect(context.environment.statusBar?.escapeLabelOverride == nil, "nothing held yet")

        #expect(env.focusManager?.dispatchKeyEvent(KeyEvent(key: .character("r"), ctrl: true)) == true)
        env.focusManager?.beginRenderPass()
        _ = renderToBuffer(view, context: context)
        env.focusManager?.endRenderPass()
        #expect(context.environment.statusBar?.escapeLabelOverride == "cancel move")
    }

    /// While a row is out of the list the cursor belongs to the SLOT — that is
    /// where the row visually is. `focusedIndex` is parked on a neighbour on
    /// purpose (scroll-follow reasons in data indices), so highlighting from it
    /// directly lit the row BELOW the one being moved.
    @Test("The row below the slot is not the cursor row")
    func heldRowDoesNotHighlightItsNeighbour() {
        let rows = RowBox()
        let handler = makeHandler(rows, feedback: .dimmed)
        handler.focusedIndex = 1
        #expect(handler.isCursorRow(1), "before the pick-up, the cursor is a row")
        #expect(pickUpListRow(handler))
        #expect(pressListKey(handler, .down))
        #expect(handler.isHoldingRow)
        for index in rows.items.indices {
            #expect(
                !handler.isCursorRow(index),
                "no DATA row is the cursor while one is in hand (index \(index))")
        }
        #expect(pressListKey(handler, .enter))
        #expect(handler.isCursorRow(handler.focusedIndex), "and it comes back on the drop")
    }

    @Test("The pick-up chord is rebindable like any other")
    func rebindable() {
        let rows = RowBox()
        let handler = makeHandler(rows)
        handler.shortcuts = RowShortcuts([.pickUpRow: [KeyboardShortcut("g", modifiers: .control)]])
            .lookup(commandKey: .control)
        #expect(!pickUpListRow(handler), "Ctrl-R was rebound away")
        #expect(pressListKey(handler, .character("g"), ctrl: true))
        #expect(handler.isKeyboardMove)
    }

    // MARK: - Several rows in hand, inside a section (hunt item LISTS-4)

    /// Two sections as a `List` of two `Section`s lays them out:
    /// `[hdrA, a1…a5, hdrB, b1…b3]`, section A's rows `1..<6` and B's `7..<10`.
    /// `onMove` here moves the list's own rows, so a slot that ran into B shows
    /// as rows landing after B's header.
    private func sectionedHandler(_ rows: RowBox, selected: Set<String>) -> ItemListHandler<String> {
        rows.items = ["hdrA", "a1", "a2", "a3", "a4", "a5", "hdrB", "b1", "b2", "b3"]
        let handler = multiHandler(rows, selected: selected)
        handler.reorderFeedback = .dimmed
        handler.movableRowSpan = { row in
            if (1..<6).contains(row) { return 1..<6 }
            if (7..<10).contains(row) { return 7..<10 }
            return nil
        }
        return handler
    }

    /// Closed up, with two rows out, section A ends at slot 4; slot 5 is
    /// before b1, so the slot was drawn under B's header and the cursor landed
    /// on it.
    @Test("End with two rows in hand stops at the end of their own section")
    func severalRowsStopAtTheirSectionsEnd() throws {
        let rows = RowBox()
        let handler = sectionedHandler(rows, selected: ["a2", "a3"])
        handler.focusedIndex = 3  // a3
        #expect(pickUpListRow(handler))
        #expect(handler.heldRowCount == 2)
        #expect(pressListKey(handler, .end))
        #expect(handler.reorder?.targetOffset == 4)
        let drawn = handler.reorderDrawnRows(0..<10)
        let slot = try #require(drawn.firstIndex(of: .slot))
        #expect(drawn[slot + 1] == .row(6), "the slot is drawn above B's header: \(drawn)")
        #expect(pressListKey(handler, .enter))
        #expect(rows.items == ["hdrA", "a1", "a4", "a5", "a2", "a3", "hdrB", "b1", "b2", "b3"])
        #expect(rows.items[handler.focusedIndex] == "a3", "the cursor stays on the row it held")
    }

    @Test("Past its section's end the slot does not run on: the first Up moves it back")
    func severalRowsHaveNoDeadZoneAtTheEnd() {
        let rows = RowBox()
        let handler = sectionedHandler(rows, selected: ["a2", "a3"])
        handler.focusedIndex = 3
        #expect(pickUpListRow(handler))
        for _ in 0..<5 { #expect(pressListKey(handler, .down)) }
        #expect(handler.reorder?.targetOffset == 4)
        #expect(pressListKey(handler, .up))
        #expect(handler.reorder?.targetOffset == 3)
    }

    /// The flat list's form of the same arithmetic: k rows in hand end at
    /// slot `itemCount - k`, not one row on per extra row.
    @Test("In a flat list, End with two rows in hand stops at the last slot")
    func severalRowsEndAtTheLastSlot() {
        let rows = RowBox()  // a b c d e
        let handler = multiHandler(rows, selected: ["b", "c"])
        handler.reorderFeedback = .dimmed
        handler.focusedIndex = 1
        #expect(pickUpListRow(handler))
        #expect(pressListKey(handler, .end))
        #expect(handler.reorder?.targetOffset == 3)
        #expect(pressListKey(handler, .up))
        #expect(handler.reorder?.targetOffset == 2, "one Up is one place")
        #expect(pressListKey(handler, .enter))
        #expect(rows.items == ["a", "d", "b", "c", "e"] as [String])
    }

    /// An element of two rows at the end of its section has nowhere further
    /// down to go: the nudge must not fire a no-op `onMove` and move the cursor
    /// into the next section.
    @Test("Ctrl-Down on the last element of a section moves nothing")
    func lastElementOfASectionStays() {
        let rows = RowBox()
        rows.items = ["hdrA", "x1a", "x1b", "x2a", "x2b", "hdrB", "y1a", "y1b"]
        let handler = makeHandler(rows, feedback: .dimmed)
        var moves = 0
        let move = handler.onMove
        handler.onMove = { moves += 1; move?($0, $1) }
        handler.movableRowSpan = { row in
            if (1..<5).contains(row) { return 1..<5 }
            if (6..<8).contains(row) { return 6..<8 }
            return nil
        }
        handler.reorderGroupSpan = { row in
            switch row {
            case 1, 2: 1..<3
            case 3, 4: 3..<5
            case 6, 7: 6..<8
            default: row..<(row + 1)
            }
        }
        handler.focusedIndex = 3  // x2a
        #expect(pressListKey(handler, .down, ctrl: true))
        #expect(moves == 0)
        #expect(rows.items == ["hdrA", "x1a", "x1b", "x2a", "x2b", "hdrB", "y1a", "y1b"] as [String])
        #expect(handler.focusedIndex == 3)
    }

    /// The drag's twin: auto-scroll carries the slot with the rows, and the
    /// carry was bounded by the span's end itself, one slot past the last row
    /// of the section even for one row in hand.
    @Test("Auto-scroll carries a dragged row no further than its section's end")
    func autoScrollCarryStopsAtTheSectionsEnd() {
        let rows = RowBox()
        let handler = sectionedHandler(rows, selected: [])
        handler.beginReorder(grabbing: 5)  // a5, alone
        handler.reorder?.active = true
        handler.reorder?.targetOffset = 4
        handler.isAutoScrolling = true
        handler.visibleRowBandsOffset = 0
        handler.scrollOffset = 3
        handler.carryReorderTargetThroughAutoScroll()
        #expect(handler.reorder?.targetOffset == 5, "slot 5 is the end of A; 6 is under B's header")
    }
}
