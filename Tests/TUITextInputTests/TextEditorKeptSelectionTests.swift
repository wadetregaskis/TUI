//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorKeptSelectionTests.swift
//
//  A key the editor has no use for leaves its selection alone: a function
//  key, Escape, Tab where it moves the focus, a chord bound to nothing, and an
//  editing command with nothing to do.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

/// The string an editor or a field is bound to.
private final class TextBox: @unchecked Sendable {
    var text: String
    init(_ text: String) { self.text = text }
    var binding: Binding<String> { Binding(get: { self.text }, set: { self.text = $0 }) }
}

@MainActor
@Suite("TextEditor keeps its selection through a key it has no use for")
struct TextEditorKeptSelectionTests {
    nonisolated static let unused: [KeyEvent] = [
        KeyEvent(key: .f1), KeyEvent(key: .f6), KeyEvent(key: .f10), KeyEvent(key: .f10, shift: true),
        KeyEvent(key: .escape), KeyEvent(key: .tab), KeyEvent(key: .tab, shift: true),
        KeyEvent(key: .character("g"), ctrl: true), KeyEvent(key: .character("l"), ctrl: true),
        KeyEvent(key: .character("x"), alt: true),
    ]

    /// An editor over "hello world" with "world" selected, the caret at its end.
    private func selecting(_ text: String = "hello world") -> (TextEditorHandler, TextBox) {
        let box = TextBox(text)
        let editor = TextEditorHandler(focusID: "editor", text: box.binding)
        editor.selectionAnchor = TextEditorPosition(line: 0, column: 6)
        editor.cursor = TextEditorPosition(line: 0, column: 11)
        return (editor, box)
    }

    @Test("A key the editor passes on leaves the selection and the text alone", arguments: unused)
    func unusedKeyKeepsTheSelection(event: KeyEvent) {
        let (editor, box) = selecting()
        let selected = editor.selectionAnchor
        #expect(!editor.handleKeyEvent(event))
        #expect(selected != nil && editor.selectionAnchor == selected)
        #expect(editor.cursor == TextEditorPosition(line: 0, column: 11))
        #expect(box.text == "hello world")
    }

    @Test("And a block", arguments: unused)
    func unusedKeyKeepsTheBlock(event: KeyEvent) {
        let box = TextBox("abcd\nefgh")
        let editor = TextEditorHandler(focusID: "editor", text: box.binding)
        let block = TextEditorBlock(anchor: CellPoint(x: 1, y: 0), head: CellPoint(x: 3, y: 1))
        editor.block = block
        #expect(!editor.handleKeyEvent(event))
        #expect(editor.block == block)
    }

    @Test("What is selected is still typed over after F10")
    func typingAfterStillReplaces() {
        let (editor, box) = selecting()
        _ = editor.handleKeyEvent(KeyEvent(key: .f10))
        _ = editor.handleKeyEvent(KeyEvent(key: .character("X")))
        #expect(box.text == "hello X")
    }

    /// The field, whose keys already leave it, is the reference.
    @Test("The field keeps its selection through the same keys", arguments: unused)
    func matchesTheField(event: KeyEvent) {
        let box = TextBox("hello world")
        let field = TextFieldHandler(focusID: "field", text: box.binding, cursorPosition: 11)
        field.selectionAnchor = 6
        _ = field.handleKeyEvent(event)
        #expect(field.selectionAnchor == 6)
    }

    // Commands that are the editor's, with nothing to do.

    @Test("Ctrl-Y with nothing killed and Ctrl-K at the text's end leave the selection", arguments: ["y", "k"])
    func commandWithNothingToDo(letter: Character) {
        let (editor, box) = selecting()
        let selected = editor.selectionAnchor
        #expect(editor.handleKeyEvent(KeyEvent(key: .character(letter), ctrl: true)))
        #expect(selected != nil && editor.selectionAnchor == selected)
        #expect(box.text == "hello world")
    }

    @Test("Ctrl-U and Ctrl-W at the line's start leave the selection", arguments: ["u", "w"])
    func killWithNothingBeforeTheCaret(letter: Character) {
        let (editor, box) = selecting()
        editor.selectionAnchor = TextEditorPosition(line: 0, column: 5)
        editor.cursor = TextEditorPosition(line: 0, column: 0)
        let selected = editor.selectionAnchor
        #expect(editor.handleKeyEvent(KeyEvent(key: .character(letter), ctrl: true)))
        #expect(selected != nil && editor.selectionAnchor == selected)
        #expect(box.text == "hello world")
    }

    @Test("Ctrl-Z with nothing to undo leaves a block")
    func undoWithNothingToUndo() {
        let editor = TextEditorHandler(focusID: "editor", text: TextBox("abcd\nefgh").binding)
        let block = TextEditorBlock(anchor: CellPoint(x: 1, y: 0), head: CellPoint(x: 3, y: 1))
        editor.block = block
        #expect(editor.handleKeyEvent(KeyEvent(key: .character("z"), ctrl: true)))
        #expect(editor.block == block)
    }

    // A motion drops the selection even where the caret has nowhere to go, as
    // an NSTextView's does.

    @Test(
        "A motion that cannot move still drops the selection",
        arguments: [KeyEvent(key: .end), KeyEvent(key: .character("e"), ctrl: true), KeyEvent(key: .right, alt: true)])
    func motionDropsTheSelection(event: KeyEvent) {
        let (editor, _) = selecting()
        #expect(editor.handleKeyEvent(event))
        #expect(editor.selectionRange == nil)
        #expect(editor.cursor == TextEditorPosition(line: 0, column: 11))
    }

    @Test("In an app, F10 goes on past the editor, which stays selected as drawn")
    func throughTheInputChain() throws {
        let harness = InputChainHarness(width: 30, height: 5)
        let box = TextBox("hello world")
        func page() -> some View { TextEditor(text: box.binding).frame(width: 20, height: 3) }
        harness.frame(page())
        harness.frame(page())
        let editor = try #require(harness.focusManager.currentFocused as? TextEditorHandler)
        editor.moveCursor(toLine: 0, column: 6)
        for _ in 0..<5 { harness.press(KeyEvent(key: .right, shift: true)) }
        let selected = harness.frame(page()).lines
        harness.press(KeyEvent(key: .f10))
        #expect(harness.frame(page()).lines == selected)
        #expect(editor.selectionRange?.start == TextEditorPosition(line: 0, column: 6))
    }
}
