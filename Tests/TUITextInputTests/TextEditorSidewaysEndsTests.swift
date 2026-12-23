//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorSidewaysEndsTests.swift
//
//  Up from the first line and Down from the last of an editor that does not
//  wrap: the ends of the text, as in one that does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITextInput

@MainActor
@Suite("TextEditor: past the first and last lines of one that does not wrap")
struct TextEditorSidewaysEndsTests {
    private func editor() -> TextEditorHandler {
        var text = "ab\ncd"
        return TextEditorHandler(focusID: "e", text: Binding(get: { text }, set: { text = $0 }))
    }

    @Test("Down from the last line goes to the end of the text, and Up from the first to its start")
    func ends() {
        let editor = editor()
        editor.moveCursor(toLine: 1, column: 1)
        _ = editor.handleKeyEvent(KeyEvent(key: .down))
        #expect(editor.cursorLine == 1 && editor.cursorColumn == 2, "\(editor.cursorLine), \(editor.cursorColumn)")
        editor.moveCursor(toLine: 0, column: 1)
        _ = editor.handleKeyEvent(KeyEvent(key: .up))
        #expect(editor.cursorLine == 0 && editor.cursorColumn == 0, "\(editor.cursorLine), \(editor.cursorColumn)")
        _ = editor.handleKeyEvent(KeyEvent(key: .down))
        #expect(editor.cursorLine == 1 && editor.cursorColumn == 0, "at the column it went to")
    }

    @Test("Shift-Down on the last line selects to the end")
    func selects() {
        let editor = editor()
        editor.moveCursor(toLine: 1, column: 1)
        _ = editor.handleKeyEvent(KeyEvent(key: .down, shift: true))
        #expect(editor.selectionRange.map(editor.selectedText) == "d")
    }
}
