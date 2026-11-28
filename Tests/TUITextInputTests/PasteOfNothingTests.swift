//  🖥️ TUI — A Terminal UI framework for Swift
//  PasteOfNothingTests.swift
//
//  A paste the editor inserts nothing of — all control characters, a NUL
//  from a binary copy or an escape, or an empty paste — deleted the
//  selection it landed on and then inserted nothing: a paste of "nothing"
//  deleted text. The field already checked first; both now leave the
//  selection be.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

/// The string an editor or a field is bound to.
private final class TextBox: @unchecked Sendable {
    var text: String
    init(_ text: String) { self.text = text }
}

private func ctrl(_ letter: Character) -> KeyEvent {
    KeyEvent(key: .character(letter), ctrl: true)
}

/// Pastes with nothing in them to insert.
private let nothings = ["", "\u{1B}", "\u{0}\u{7}"]

@MainActor
@Suite("A paste of nothing insertable leaves the selection")
struct PasteOfNothingTests {

    /// An editor over "abc" with "b" selected, and the clipboard it reads.
    private func makeEditor() -> (TextEditorHandler, TextBox, FakeClipboard) {
        let box = TextBox("abc")
        let editor = TextEditorHandler(
            focusID: "editor", text: Binding(get: { box.text }, set: { box.text = $0 }))
        let board = FakeClipboard()
        editor.clipboard = board.access
        editor.cursor = TextEditorPosition(line: 0, column: 2)
        editor.selectionAnchor = TextEditorPosition(line: 0, column: 1)
        return (editor, box, board)
    }

    /// A field over "abc" with "b" selected, and the clipboard it reads.
    private func makeField() -> (TextFieldHandler, TextBox, FakeClipboard) {
        let box = TextBox("abc")
        let field = TextFieldHandler(
            focusID: "field", text: Binding(get: { box.text }, set: { box.text = $0 }), cursorPosition: 2)
        let board = FakeClipboard()
        field.clipboard = board.access
        field.selectionAnchor = 1
        return (field, box, board)
    }

    @Test("The terminal's paste of nothing insertable leaves the editor's selection and text", arguments: nothings)
    func editorPasteKey(pasted: String) {
        let (editor, box, _) = makeEditor()
        #expect(editor.handleKeyEvent(KeyEvent(key: .paste(pasted))))
        #expect(box.text == "abc", "\(pasted.debugDescription)")
        #expect(editor.selectionRange?.start == TextEditorPosition(line: 0, column: 1))
        #expect(editor.selectionRange?.end == TextEditorPosition(line: 0, column: 2))
    }

    @Test("Ctrl-V of a clipboard with nothing insertable leaves the editor's selection and text", arguments: nothings)
    func editorCtrlV(pasted: String) {
        let (editor, box, board) = makeEditor()
        board.contents = pasted
        #expect(editor.handleKeyEvent(ctrl("v")))
        #expect(box.text == "abc", "\(pasted.debugDescription)")
        #expect(editor.selectionRange != nil)
    }

    /// The paste of nothing records no step: the one undo after a real paste
    /// over the same selection puts the selection's text back.
    @Test("After a paste of nothing, one undo of a real paste restores the selection's text")
    func editorUndo() {
        let (editor, box, _) = makeEditor()
        _ = editor.handleKeyEvent(KeyEvent(key: .paste("\u{1B}")))
        _ = editor.handleKeyEvent(KeyEvent(key: .paste("XY")))
        #expect(box.text == "aXYc", "precondition: the real paste replaces the selection")
        _ = editor.handleKeyEvent(ctrl("z"))
        #expect(box.text == "abc")
        // And nothing older is left to undo: the paste of nothing was no step.
        _ = editor.handleKeyEvent(ctrl("z"))
        #expect(box.text == "abc")
    }

    /// The field filtered first already; pinned beside the editor.
    @Test("The field's paste of nothing insertable leaves its selection and text", arguments: nothings)
    func fieldPaste(pasted: String) {
        let (field, box, board) = makeField()
        #expect(field.handleKeyEvent(KeyEvent(key: .paste(pasted))))
        #expect(box.text == "abc", "\(pasted.debugDescription)")
        #expect(field.selectionRange == 1..<2)
        board.contents = pasted
        #expect(field.handleKeyEvent(ctrl("v")))
        #expect(box.text == "abc", "\(pasted.debugDescription)")
        #expect(field.selectionRange == 1..<2)
        _ = field.handleKeyEvent(KeyEvent(key: .paste("XY")))
        #expect(box.text == "aXYc")
        _ = field.handleKeyEvent(ctrl("z"))
        #expect(box.text == "abc", "one undo restores the selection's text")
    }
}
