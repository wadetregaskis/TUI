//  🖥️ TUI — A Terminal UI framework for Swift
//  VerticalTextFieldBlockSelectionTests.swift
//
//  Option-drag rectangular block selection in a vertical `TextField`
//  (`axis: .vertical`): highlighting the rectangle across rows (including
//  empty trailing cells on short rows), Shift corner-swapping, Copy, Cut,
//  Backspace/Delete, typing replacement, and Undo.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

private final class StringBox: @unchecked Sendable {
    var value: String
    init(_ value: String) { self.value = value }
    var binding: Binding<String> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

private final class ClipboardBox: @unchecked Sendable {
    var copied: String?
}

@MainActor
@Suite("Vertical TextField rectangular Option-drag selection")
struct VerticalTextFieldBlockSelectionTests {
    @Test("Option-drag selects a rectangular column block across rows, copies it, and replaces or undoes it cleanly")
    func optionDragBlockCopyTypeAndUndo() throws {
        let clip = ClipboardBox()
        let clipboard = ClipboardAccess(
            put: { text, _ in clip.copied = text; return .copied },
            read: { clip.copied })
        let harness = InputChainHarness(width: 12, height: 6)
        let undo = UndoManager()
        undo.groupsByEvent = false

        let box = StringBox("abcdef\nxy\n123456")
        let view = {
            TextField("Notes", text: box.binding, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(3...3)
                .environment(\.clipboardAccess, clipboard)
                .environment(\.undoManager, undo)
        }
        harness.frame(view())

        // Option-drag from column 1 on row 0 to column 4 on row 2 -> selects columns 1..<4 on rows 0...2:
        // row 0 ("abcdef") -> "bcd"
        // row 1 ("xy")     -> "y" (plus 2 highlighted empty cells in columns 2..<4)
        // row 2 ("123456") -> "234"
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 1, y: 0, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 4, y: 2, meta: true))
        let drawn = harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 4, y: 2, meta: true))
        harness.frame(view())

        let handler = try #require(harness.focusManager.currentFocused as? TextFieldHandler)
        #expect(handler.hasSelection)
        // Row 1 ("xy") has selected background across columns 1..<4, so it splits into more than one colour run.
        #expect(drawn.lines.count == 3)

        // Copy (`Ctrl+C`) copies each row's characters inside the rectangle joined by newlines.
        harness.press(KeyEvent(key: .character("c"), ctrl: true))
        #expect(clip.copied == "bcd\ny\n234")
        #expect(box.value == "abcdef\nxy\n123456")

        // Typing a character deletes the block across all spanned rows and inserts at the top-left corner.
        harness.press(KeyEvent(key: .character("Z")))
        #expect(box.value == "aZef\nx\n156")
        #expect(!handler.hasSelection)

        // Undo restores all three rows in a single step.
        undo.undo()
        #expect(box.value == "abcdef\nxy\n123456")
    }

    @Test("Shift during an Option-drag swaps which corner of the block moves, and Cut / Backspace delete the rectangle")
    func shiftCornerSwapCutAndBackspace() throws {
        let clip = ClipboardBox()
        let clipboard = ClipboardAccess(
            put: { text, _ in clip.copied = text; return .copied },
            read: { clip.copied })
        let harness = InputChainHarness(width: 12, height: 6)

        let box = StringBox("alpha\nbravo\ncharl")
        let view = {
            TextField("Notes", text: box.binding, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(3...3)
                .environment(\.clipboardAccess, clipboard)
        }
        harness.frame(view())

        // Drag (2, 0) -> (4, 1), then hold Shift and move 1 column left to adjust the top-left anchor from x=2 to x=1.
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 4, y: 1, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 3, y: 1, shift: true, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 3, y: 1, shift: true, meta: true))
        harness.frame(view())

        // Anchor was (2,0), head (4,1); on Shift toggle at pointer (3,1):
        // swapped head=(2,0), anchor=(4,1), pointerOffset=(2-3, 0-1)=(-1,-1), so new head=(3-1, 1-1)=(2,0);
        // dragging one more column left at (2,1) moves top-left head to (1,0) -> columns 1..<4 on rows 0...1!
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 4, y: 1, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 4, y: 1, shift: true, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 3, y: 1, shift: true, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 3, y: 1, shift: true, meta: true))
        harness.frame(view())

        // Cut (`Ctrl+X`) copies columns 1..<4 of rows 0...1 ("lph\nrav") and removes them.
        harness.press(KeyEvent(key: .character("x"), ctrl: true))
        #expect(clip.copied == "lph\nrav")
        #expect(box.value == "aa\nbo\ncharl")

        // Select columns 0..<2 across rows 0...2 and press Backspace.
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 0, y: 0, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 2, y: 2, meta: true))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 2, y: 2, meta: true))
        harness.frame(view())
        harness.press(KeyEvent(key: .backspace))
        #expect(box.value == "\n\narl")
    }
}
