//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorIndentationTests.swift
//
//  `textEditorIndentation(_:)`: Tab and Shift-Tab indent and outdent the
//  caret's line or the selected lines, each one step to undo, and Return
//  keeps the line's indentation. Without it, Tab passes on to move the focus.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

/// The string an editor is bound to.
private final class TextBox: @unchecked Sendable {
    var text: String
    init(_ text: String) { self.text = text }
}

private let tab = KeyEvent(key: .tab)
private let shiftTab = KeyEvent(key: .tab, shift: true)
private let undo = KeyEvent(key: .character("z"), ctrl: true)

@MainActor
@Suite("Text editor indentation")
struct TextEditorIndentationTests {
    private func makeEditor(
        _ initial: String, caret: TextEditorPosition, anchor: TextEditorPosition? = nil, indent: String? = "  "
    ) -> (TextEditorHandler, TextBox) {
        let box = TextBox(initial)
        let editor = TextEditorHandler(focusID: "editor", text: Binding(get: { box.text }, set: { box.text = $0 }))
        editor.clipboard = FakeClipboard().access
        editor.indentUnit = indent
        editor.cursor = caret
        editor.selectionAnchor = anchor
        return (editor, box)
    }

    private func at(_ line: Int, _ column: Int) -> TextEditorPosition {
        TextEditorPosition(line: line, column: column)
    }

    @Test("Without an indent, Tab passes on, to move the focus")
    func tabPassesOn() {
        let (editor, box) = makeEditor("a", caret: at(0, 1), indent: nil)
        #expect(!editor.handleKeyEvent(tab))
        #expect(box.text == "a")
    }

    @Test("Tab indents the caret's line, wherever the caret is, and the caret moves with the text")
    func tabIndentsTheLine() {
        let (editor, box) = makeEditor("one\ntwo", caret: at(1, 2))
        #expect(editor.handleKeyEvent(tab))
        #expect(box.text == "one\n  two")
        #expect(editor.cursor == at(1, 4))
    }

    @Test("Tab indents every line the selection touches, but not one it ends at the start of, nor a blank one")
    func tabIndentsTheSelection() {
        let (editor, box) = makeEditor("a\n\nb\nc", caret: at(3, 0), anchor: at(0, 1))
        #expect(editor.handleKeyEvent(tab))
        #expect(box.text == "  a\n\n  b\nc")
        #expect(editor.selectionAnchor == at(0, 3))
        #expect(editor.cursor == at(3, 0))
    }

    @Test("Shift-Tab takes away an indent, a tab, or the spaces there are; a line at the margin rings")
    func shiftTabOutdents() {
        let (editor, box) = makeEditor("    a\n\tb\n c\nd", caret: at(3, 1), anchor: at(0, 0))
        #expect(editor.handleKeyEvent(shiftTab))
        #expect(box.text == "  a\nb\nc\nd")
        let (margin, kept) = makeEditor("d", caret: at(0, 1))
        #expect(margin.handleKeyEvent(shiftTab), "the key went on to move the focus back")
        #expect(kept.text == "d")
    }

    @Test("Return keeps the line's indentation, up to the caret")
    func returnKeepsIndentation() {
        let (editor, box) = makeEditor("  \tkey: 1", caret: at(0, 9))
        #expect(editor.handleKeyEvent(KeyEvent(key: .enter)))
        #expect(box.text == "  \tkey: 1\n  \t")
        #expect(editor.cursor == at(1, 3))
        let (early, earlyBox) = makeEditor("    a", caret: at(0, 2))
        _ = early.handleKeyEvent(KeyEvent(key: .enter))
        #expect(earlyBox.text == "  \n    a")
    }

    @Test("Each indent is a step of its own to undo")
    func indentsUndoOneAtATime() {
        let (editor, box) = makeEditor("a", caret: at(0, 1))
        _ = editor.handleKeyEvent(tab)
        _ = editor.handleKeyEvent(tab)
        #expect(box.text == "    a")
        _ = editor.handleKeyEvent(undo)
        #expect(box.text == "  a")
        _ = editor.handleKeyEvent(undo)
        #expect(box.text == "a")
    }

    @Test("Option-Tab still types a tab")
    func optionTabTypes() {
        let (editor, box) = makeEditor("ab", caret: at(0, 1))
        _ = editor.handleKeyEvent(KeyEvent(key: .tab, alt: true))
        #expect(box.text == "a\tb")
    }

    @Test("Multi-line indent and outdent round-trip across many lines including blanks")
    func multiLineIndentOutdentRoundTrip() {
        let lines = (0..<40).map { $0.isMultiple(of: 5) ? "" : "line\($0)" }
        let initial = lines.joined(separator: "\n")
        let (editor, box) = makeEditor(initial, caret: at(39, 6), anchor: at(0, 0))
        #expect(editor.handleKeyEvent(tab))
        let expectedIndented = lines.map { $0.isEmpty ? "" : "  \($0)" }.joined(separator: "\n")
        #expect(box.text == expectedIndented)
        #expect(editor.cursor == at(39, 8))
        #expect(editor.selectionAnchor == at(0, 0))

        #expect(editor.handleKeyEvent(shiftTab))
        #expect(box.text == initial)
        #expect(editor.cursor == at(39, 6))
    }
}
