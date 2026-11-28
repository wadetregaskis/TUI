//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorSelectionDeletionTests.swift
//
//  With a selection, Option-Backspace, Option-Delete and Ctrl-D in a
//  `TextEditor` dropped it and deleted at the caret: "hello world" with
//  "world" selected lost "hello " and kept "world". A field deletes the
//  selection for all three, as an `NSTextView` does, and as plain Backspace
//  and Delete already did in the editor. The kills, Ctrl-K, Ctrl-U and
//  Ctrl-W, stay at the caret, as documented.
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

private let optionBackspace = KeyEvent(key: .backspace, alt: true)
private let optionDelete = KeyEvent(key: .delete, alt: true)

private func ctrl(_ letter: Character) -> KeyEvent {
    KeyEvent(key: .character(letter), ctrl: true)
}

@MainActor
@Suite("TextEditor's deleting chords take the selection")
struct TextEditorSelectionDeletionTests {

    /// An editor over "hello world" with "world" (6..<11) selected and the
    /// caret at its left end, where a drag back from the end of "world"
    /// leaves it.
    private func makeEditor() -> (TextEditorHandler, TextBox) {
        let box = TextBox("hello world")
        let editor = TextEditorHandler(
            focusID: "editor", text: Binding(get: { box.text }, set: { box.text = $0 }))
        editor.cursor = TextEditorPosition(line: 0, column: 6)
        editor.selectionAnchor = TextEditorPosition(line: 0, column: 11)
        return (editor, box)
    }

    @Test(
        "Option-Backspace, Option-Delete and Ctrl-D delete the selection, and one undo puts it back",
        arguments: [("Option-Backspace", optionBackspace), ("Option-Delete", optionDelete), ("Ctrl-D", ctrl("d"))])
    func deletingChordTakesTheSelection(name: String, event: KeyEvent) {
        let (editor, box) = makeEditor()
        #expect(editor.handleKeyEvent(event))
        #expect(box.text == "hello ", "\(name)")
        #expect(editor.cursor == TextEditorPosition(line: 0, column: 6), "\(name)")
        #expect(editor.selectionRange == nil, "\(name)")

        #expect(editor.handleKeyEvent(ctrl("z")))
        #expect(box.text == "hello world", "\(name): one undo restores the selection's text")
    }

    /// The field is the reference, and its Ctrl-D already deleted the
    /// selection (`TextFieldWordDeletionTests.selectionGoesInstead` pins the
    /// Option keys).
    @Test("The editor deletes the selection the field deletes")
    func matchesTheField() {
        for event in [optionBackspace, optionDelete, ctrl("d")] {
            let (editor, editorBox) = makeEditor()
            _ = editor.handleKeyEvent(event)

            let fieldBox = TextBox("hello world")
            let field = TextFieldHandler(
                focusID: "field", text: Binding(get: { fieldBox.text }, set: { fieldBox.text = $0 }),
                cursorPosition: 6)
            field.selectionAnchor = 11
            _ = field.handleKeyEvent(event)

            #expect(editorBox.text == fieldBox.text, "\(event.key) ctrl: \(event.ctrl) alt: \(event.alt)")
        }
    }

    /// A block's columns go too, as plain Delete takes them.
    @Test("Option-Backspace with a block deletes the block's columns")
    func deletingChordTakesTheBlock() {
        let box = TextBox("abcd\nefgh")
        let editor = TextEditorHandler(
            focusID: "editor", text: Binding(get: { box.text }, set: { box.text = $0 }))
        editor.block = TextEditorBlock(anchor: CellPoint(x: 1, y: 0), head: CellPoint(x: 3, y: 1))
        #expect(editor.handleKeyEvent(optionBackspace))
        #expect(box.text == "ad\neh")
    }

    /// The kills are documented as acting at the caret, the selection going
    /// first (`TextEditorHandler.perform(_:)`'s Ctrl-U).
    @Test(
        "Ctrl-K, Ctrl-U and Ctrl-W drop the selection and act at the caret",
        arguments: [("k", "hello "), ("u", "world"), ("w", "world")])
    func killsStayAtTheCaret(letter: Character, expected: String) {
        let (editor, box) = makeEditor()
        #expect(editor.handleKeyEvent(ctrl(letter)))
        #expect(box.text == expected, "Ctrl-\(letter)")
        #expect(editor.selectionRange == nil, "Ctrl-\(letter)")
    }
}
