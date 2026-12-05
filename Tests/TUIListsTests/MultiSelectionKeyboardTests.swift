//  🖥️ TUI — A Terminal UI framework for Swift
//  MultiSelectionKeyboardTests.swift
//
//  The macOS keyboard-selection model for Set-bound Lists/Tables, adapted to
//  terminals: Shift+movement extends the span from the anchor (where the
//  terminal delivers Shift), `v` toggles an extend mode so plain arrows do
//  the same in ANY terminal, Ctrl+A selects all or, with every row selected,
//  none, Ctrl+Shift+A deselects all, and Escape ends extend mode and otherwise
//  falls through, the selection kept, so a focused list never blocks page
//  navigation (the owner's HE-LISTESC, 2026-12-05). What Escape reaches then is
//  covered in ListEscapeFallsThroughTests; the extend mode's claim on it in
//  EscapeClaimRenderTests below.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("macOS-style multi-selection keyboard")
struct MultiSelectionKeyboardTests {

    private final class SelectionBox {
        var selection: Set<String> = []
        var binding: Binding<Set<String>> {
            Binding(get: { self.selection }, set: { self.selection = $0 })
        }
    }

    private func makeHandler(
        _ box: SelectionBox, ids: [String] = ["a", "b", "c", "d", "e"]
    ) -> ItemListHandler<String> {
        let handler = ItemListHandler<String>(
            focusID: "test", itemCount: ids.count, viewportHeight: ids.count,
            selectionMode: .multi)
        handler.itemIDs = ids
        handler.multiSelection = box.binding
        return handler
    }

    private func click(_ handler: ItemListHandler<String>, at index: Int) {
        handler.handleClickSelection(
            at: index, event: MouseEvent(button: .left, phase: .released, x: 0, y: 0))
    }

    @discardableResult
    private func press(
        _ handler: ItemListHandler<String>, _ key: Key,
        ctrl: Bool = false, shift: Bool = false
    ) -> Bool {
        handler.handleKeyEvent(KeyEvent(key: key, ctrl: ctrl, shift: shift))
    }

    @Test("Shift+arrows extend the span from the anchor and shrink back")
    func shiftArrowExtends() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        click(handler, at: 1)  // anchor at b
        press(handler, .down, shift: true)
        press(handler, .down, shift: true)
        #expect(box.selection == ["b", "c", "d"])
        #expect(handler.focusedIndex == 3)

        // Reversing direction shrinks the span (the anchor stays put).
        press(handler, .up, shift: true)
        #expect(box.selection == ["b", "c"])

        // Crossing the anchor re-pivots to the other side.
        press(handler, .up, shift: true)
        press(handler, .up, shift: true)
        #expect(box.selection == ["a", "b"], "\(box.selection)")
    }

    @Test("The first extension anchors at the pre-move cursor")
    func firstExtensionAnchors() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        press(handler, .down)  // plain move: cursor 1, no selection
        #expect(box.selection.isEmpty)
        press(handler, .down, shift: true)
        #expect(box.selection == ["b", "c"], "anchored where the cursor stood")
    }

    @Test("Shift+Home/End extend to the ends, re-pivoting around the anchor")
    func shiftHomeEndExtend() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        click(handler, at: 2)  // anchor at c
        press(handler, .end, shift: true)
        #expect(box.selection == ["c", "d", "e"])
        #expect(handler.focusedIndex == 4)

        press(handler, .home, shift: true)
        #expect(box.selection == ["a", "b", "c"])
        #expect(handler.focusedIndex == 0)
    }

    @Test("Extension clamps at the ends instead of wrapping")
    func extensionClampsAtEnds() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        click(handler, at: 4)
        press(handler, .down, shift: true)
        #expect(box.selection == ["e"], "no wrap to the top")
        #expect(handler.focusedIndex == 4)
    }

    @Test("Ctrl-V extend mode: plain arrows extend, Ctrl-V again exits keeping the selection")
    func extendModeWalks() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        press(handler, .down)  // cursor 1
        #expect(press(handler, .character("v"), ctrl: true))
        #expect(handler.isExtendingSelection)
        #expect(box.selection == ["b"], "entering selects the cursor row — the mode's feedback")

        press(handler, .down)
        press(handler, .down)
        #expect(box.selection == ["b", "c", "d"])

        #expect(press(handler, .character("v"), ctrl: true))
        #expect(!handler.isExtendingSelection)
        press(handler, .down)
        #expect(box.selection == ["b", "c", "d"], "after exiting, arrows move without selecting")
        #expect(handler.focusedIndex == 4)
    }

    @Test("Inside extend mode Shift+arrow keeps its accelerated (multiplier) step")
    func extendModeShiftAccelerates() {
        let box = SelectionBox()
        let ids = (0..<20).map { "r\($0)" }
        let handler = makeHandler(box, ids: ids)

        press(handler, .character("v"), ctrl: true)
        press(handler, .down, shift: true)
        #expect(handler.focusedIndex == 5, "the default ×5 multiplier")
        #expect(box.selection == Set(ids[0...5]))
    }

    @Test("Space toggles at the cursor and moves the anchor")
    func spaceToggleAnchors() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        press(handler, .down)
        press(handler, .down)  // cursor 2
        press(handler, .space)
        #expect(box.selection == ["c"])

        press(handler, .down, shift: true)
        #expect(box.selection == ["c", "d"], "extension pivots around the toggled row")
    }

    @Test("Ctrl+A selects all selectable rows")
    func ctrlASelectsAll() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        #expect(press(handler, .character("a"), ctrl: true))
        #expect(box.selection == ["a", "b", "c", "d", "e"])

        // With a selectable subset (headers/footers excluded), only that
        // subset is selected.
        let subsetBox = SelectionBox()
        let subsetHandler = makeHandler(subsetBox)
        subsetHandler.selectableIndices = [1, 2, 3]
        press(subsetHandler, .character("a"), ctrl: true)
        #expect(subsetBox.selection == ["b", "c", "d"])
    }

    @Test("Ctrl+A with every row selected deselects them all; with any row unselected, selects them all")
    func ctrlAToggles() {
        let box = SelectionBox()
        let handler = makeHandler(box)
        press(handler, .character("a"), ctrl: true)
        #expect(press(handler, .character("a"), ctrl: true))
        #expect(box.selection.isEmpty, "a second Ctrl+A deselects")
        box.selection = ["a", "b", "c", "e"]
        press(handler, .character("a"), ctrl: true)
        #expect(box.selection == ["a", "b", "c", "d", "e"], "one row short: selects all")

        // Every row of a selectable subset is every row; a stale id or one
        // outside the subset does not stop it.
        let subsetBox = SelectionBox()
        let subsetHandler = makeHandler(subsetBox)
        subsetHandler.selectableIndices = [1, 2, 3]
        subsetBox.selection = ["b", "c", "d", "gone"]
        press(subsetHandler, .character("a"), ctrl: true)
        #expect(subsetBox.selection.isEmpty, "\(subsetBox.selection)")
    }

    /// Kitty's `CSI 97;6u` is Control and Shift on `a`, the key event a
    /// terminal under the kitty keyboard protocol sends for ⌃⇧A.
    @Test("Ctrl+Shift+A, as the kitty keyboard protocol sends it, deselects all and ends extend mode")
    func ctrlShiftADeselects() throws {
        let decoded = try #require(KittyKeyDecoder.decode(Array("\u{1B}[97;6u".utf8)))
        guard case .key(let event) = try #require(decoded.first) else {
            Issue.record("not a key: \(decoded)")
            return
        }
        let box = SelectionBox()
        let handler = makeHandler(box)
        press(handler, .character("v"), ctrl: true)
        press(handler, .down)
        #expect(box.selection == ["a", "b"])
        #expect(handler.handleKeyEvent(event))
        #expect(box.selection.isEmpty)
        #expect(!handler.isExtendingSelection)
        // A legacy encoding sends it as Ctrl+A, which toggles.
        box.selection = ["a", "b", "c", "d", "e"]
        #expect(press(handler, .character("a"), ctrl: true))
        #expect(box.selection.isEmpty)
    }

    @Test("Ctrl+Shift+A is rebindable, and unbound it is not taken")
    func ctrlShiftARebinds() {
        let box = SelectionBox()
        let handler = makeHandler(box)
        handler.shortcuts = RowShortcuts([.deselectAll: .unbound]).lookup(commandKey: .control)
        box.selection = ["b"]
        #expect(!handler.handleKeyEvent(KeyEvent(key: .character("A"), ctrl: true, shift: true)))
        #expect(box.selection == ["b"])
        handler.shortcuts = RowShortcuts([.deselectAll: [KeyboardShortcut("u", modifiers: .control)]])
            .lookup(commandKey: .control)
        #expect(press(handler, .character("u"), ctrl: true))
        #expect(box.selection.isEmpty)
    }

    @Test("Ctrl+A works through the windowed (lazy idAt) path")
    func ctrlASelectsAllWindowed() {
        let box = SelectionBox()
        let handler = ItemListHandler<String>(
            focusID: "test", itemCount: 1000, viewportHeight: 10, selectionMode: .multi)
        handler.idAt = { "row\($0)" }
        handler.multiSelection = box.binding

        press(handler, .character("a"), ctrl: true)
        #expect(box.selection.count == 1000)
        #expect(box.selection.contains("row999"))
    }

    @Test("Escape ends extend mode, then falls through, the selection kept")
    func escapeEndsExtendModeThenFallsThrough() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        press(handler, .character("v"), ctrl: true)
        press(handler, .down)
        #expect(box.selection == ["a", "b"])

        #expect(press(handler, .escape), "first press: consumed, exits extend mode")
        #expect(!handler.isExtendingSelection)
        #expect(box.selection == ["a", "b"], "the selection survives leaving the mode")

        #expect(
            !press(handler, .escape),
            "second press: NOT consumed — it goes on to the page, as SwiftUI's does")
        #expect(box.selection == ["a", "b"], "and the selection stays")
    }

    @Test("Single-selection mode is untouched by the multi-selection keys")
    func singleModeUntouched() {
        final class SingleBox {
            var selection: String?
        }
        let box = SingleBox()
        let ids = (0..<10).map { "r\($0)" }
        let handler = ItemListHandler<String>(
            focusID: "test", itemCount: ids.count, viewportHeight: ids.count,
            selectionMode: .single)
        handler.itemIDs = ids
        handler.singleSelection = Binding(get: { box.selection }, set: { box.selection = $0 })

        // Shift+arrow keeps its accelerated-move meaning.
        press(handler, .down, shift: true)
        #expect(handler.focusedIndex == 5)
        #expect(box.selection == nil)

        // The multi-selection keys pass through unconsumed.
        #expect(!press(handler, .character("v"), ctrl: true))
        #expect(!press(handler, .character("a"), ctrl: true))
        #expect(!press(handler, .character("A"), ctrl: true, shift: true))
        box.selection = "r5"
        #expect(!press(handler, .escape), "Escape falls through even with a single selection")
        #expect(box.selection == "r5")
    }

    @Test("A stale anchor beyond freshly-shrunk data extends without trapping")
    func staleAnchorShrunkData() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        click(handler, at: 4)  // anchor at the last row
        handler.itemIDs = ["a", "b"]
        handler.itemCount = 2  // the async-reload shrink

        press(handler, .up, shift: true)
        #expect(
            box.selection.isSubset(of: ["a", "b"]) && !box.selection.isEmpty,
            "the span is clamped into the shrunken data: \(box.selection)")
    }

    @Test("Clicks and focus loss end extend mode")
    func clicksAndFocusLossEndExtendMode() {
        let box = SelectionBox()
        let handler = makeHandler(box)

        press(handler, .character("v"), ctrl: true)
        #expect(handler.isExtendingSelection)
        click(handler, at: 3)
        #expect(!handler.isExtendingSelection, "a click ends the keyboard mode")

        press(handler, .character("v"), ctrl: true)
        handler.onFocusLost()
        #expect(!handler.isExtendingSelection, "focus loss ends the mode")
    }

    @Test("Focus loss puts the cursor on the first selected row in the rows' order, not the selection Set's")
    func focusLossCursorFollowsTheRows() {
        let ids = (0..<40).map { "r\($0)" }
        // Several selections: a cursor put where a `Set`'s order leaves it
        // lands on the first row of each only by chance, one time in six.
        for rows in [[5, 9, 2, 31, 17, 3], [30, 12, 8, 21, 39, 14], [1, 4, 7, 10, 13, 16], [38, 25, 11, 6, 19, 33]] {
            let box = SelectionBox()
            let handler = makeHandler(box, ids: ids)
            box.selection = Set(rows.map { ids[$0] })
            handler.focusedIndex = 0
            handler.onFocusLost()
            #expect(handler.focusedIndex == rows.min(), "\(rows)")
        }
        // A cursor on a selected row already stays there.
        let box = SelectionBox()
        let handler = makeHandler(box, ids: ids)
        box.selection = ["r3", "r9", "r20"]
        handler.focusedIndex = 9
        handler.onFocusLost()
        #expect(handler.focusedIndex == 9)
    }

    // MARK: - From no row (`.selectionFollowsCursor()`, nothing placed)

    /// The guard that keeps the reorder chords off a cursor on no row took
    /// every row chord: ⌃A, ⌃V and the sort chords were swallowed too.
    @Test("From no row, Ctrl-A still selects all")
    func selectAllFromNoRow() {
        let box = SelectionBox()
        let handler = makeHandler(box)
        handler.selectionFollowsCursor = true
        #expect(handler.cursorIsUnplaced, "precondition")
        #expect(press(handler, .character("a"), ctrl: true))
        #expect(box.selection == ["a", "b", "c", "d", "e"])
    }

    @Test("From no row, Ctrl-V enters extend mode on the first row")
    func extendChordFromNoRow() {
        let box = SelectionBox()
        let handler = makeHandler(box)
        handler.selectionFollowsCursor = true
        #expect(press(handler, .character("v"), ctrl: true))
        #expect(handler.isExtendingSelection)
        #expect(box.selection == ["a"])
    }

    @Test("From no row, the sort chord still sorts")
    func sortChordFromNoRow() {
        let box = SelectionBox()
        let handler = makeHandler(box)
        handler.selectionFollowsCursor = true
        var sorted: [RowAction] = []
        handler.onSort = { sorted.append($0) }
        #expect(press(handler, .character("s"), ctrl: true))
        #expect(sorted == [.sortNextColumn])
    }

    /// Hunt item LISTS-5: under `.selectionFollowsCursor()` the app's clear
    /// forgets the cursor, and Ctrl-V was swallowed there, or with a cursor
    /// on no row would have anchored at the forgotten one. It starts where a
    /// fresh list's does, on the first row. The frames are the render's
    /// `followWrittenSelection()` calls, the app writing in between.
    @Test("After the app clears the selection, Ctrl-V starts at the first row")
    func extendChordAfterAnAppClear() {
        let box = SelectionBox()
        let ids = (0..<100).map { "r\($0)" }
        let handler = makeHandler(box, ids: ids)
        handler.selectionFollowsCursor = true
        handler.followWrittenSelection()  // the first frame, nothing selected
        box.selection = ["r50"]
        handler.followWrittenSelection()
        #expect(handler.focusedIndex == 50, "precondition: the cursor went onto the written row")
        box.selection = []
        handler.followWrittenSelection()
        #expect(press(handler, .character("v"), ctrl: true))
        #expect(box.selection == ["r0"])
    }
}

// MARK: - Render-pass claim publication

@MainActor
@Suite("Multi-selection Escape claim publication")
struct EscapeClaimRenderTests {

    /// A focused multi-select List in extend mode publishes the lightweight
    /// Escape claim during its render pass; out of it, with rows selected or
    /// none, it publishes none, leaving page navigation untouched
    /// (HE-LISTESC, 2026-12-05).
    @Test("The focused list claims Escape only in extend mode, not for a selection")
    func listPublishesClaimOnlyInExtendMode() {
        var selection: Set<String> = []
        let binding = Binding<Set<String>>(get: { selection }, set: { selection = $0 })
        let list = List(selection: binding) {
            ForEach(["one", "two", "three"], id: \.self) { Text($0) }
        }

        let focus = FocusManager()
        let context = makeRenderContext(width: 30, height: 8) { env, _ in
            env.focusManager = focus
        }
        let statusBar = context.environment.statusBar!

        func render() {
            // What the RenderLoop's beginRenderPass does for these.
            statusBar.escapeLabelOverride = nil
            statusBar.escapeClaimGrabsInput = true
            focus.beginRenderPass()
            _ = renderToBuffer(list, context: context)
            focus.endRenderPass()
        }

        render()  // registers + auto-focuses the lone focusable
        render()
        #expect(statusBar.escapeLabelOverride == nil, "no selection → no claim")

        selection = ["two"]
        render()
        #expect(statusBar.escapeLabelOverride == nil, "a selection claims nothing: Escape goes on")

        let handler = focus.currentFocused as? ItemListHandler<String>
        #expect(handler?.handleKeyEvent(KeyEvent(key: .character("v"), ctrl: true)) == true)
        render()
        #expect(statusBar.escapeLabelOverride != nil, "extend mode claims ESC")
        #expect(!statusBar.escapeClaimGrabsInput, "the claim is lightweight (no input grab)")

        #expect(handler?.handleKeyEvent(KeyEvent(key: .escape)) == true)
        render()
        #expect(statusBar.escapeLabelOverride == nil, "leaving the mode releases the claim")
    }
}
