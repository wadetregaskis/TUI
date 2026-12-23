//  🖥️ TUI — A Terminal UI framework for Swift
//  ReplacedSelectionTests.swift
//
//  Text typed, pasted or dropped over a selection takes its place in one
//  write. As two, the selection taken out and then the text put in, a binding
//  that refuses what is left between them (empty, or too short) kept the old
//  text and took the new beside it: "5" typed over "12" made "512".
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("Text over a selection replaces it in one write")
struct ReplacedSelectionTests {

    /// A text the app keeps only where `accepts` it, and every write asked of it.
    private final class Kept: @unchecked Sendable {
        var text: String
        var asked: [String] = []
        let accepts: (String) -> Bool

        init(_ text: String, accepts: @escaping (String) -> Bool = { !$0.isEmpty }) {
            self.text = text
            self.accepts = accepts
        }

        var binding: Binding<String> {
            Binding(
                get: { self.text },
                set: {
                    self.asked.append($0)
                    if self.accepts($0) { self.text = $0 }
                })
        }
    }

    private func editor(_ kept: Kept) -> TextEditorHandler {
        let editor = TextEditorHandler(focusID: "editor", text: kept.binding)
        editor.clipboard = FakeClipboard().access
        return editor
    }

    private func field(_ kept: Kept) -> TextFieldHandler {
        let field = TextFieldHandler(focusID: "field", text: kept.binding)
        field.clipboard = FakeClipboard().access
        return field
    }

    @Test(
        "In an editor whose binding ignores empty text",
        arguments: [
            (KeyEvent(key: .character("5")), "5", 0, 1),
            (KeyEvent(key: .space), " ", 0, 1),
            (KeyEvent(key: .paste("5\n67")), "5\n67", 1, 2),
            (KeyEvent(key: .enter), "\n", 1, 0),
            (KeyEvent(key: .tab, alt: true), "\t", 0, 1),
        ])
    func editorReplaces(key: KeyEvent, expected: String, line: Int, column: Int) {
        let kept = Kept("12")
        let editor = editor(kept)
        editor.selectAll()
        #expect(editor.handleKeyEvent(key))
        #expect(kept.text == expected)
        #expect(kept.asked == [expected])
        #expect(editor.cursor == TextEditorPosition(line: line, column: column))
        #expect(editor.selectionRange == nil)
        // And one step to undo.
        _ = editor.handleKeyEvent(KeyEvent(key: .character("z"), ctrl: true))
        #expect(kept.text == "12")
    }

    @Test("In an editor, a paste from the clipboard")
    func editorPastes() {
        let kept = Kept("12")
        let editor = editor(kept)
        let clipboard = FakeClipboard()
        clipboard.access.write("5")
        editor.clipboard = clipboard.access
        editor.selectAll()
        _ = editor.handleKeyEvent(KeyEvent(key: .character("v"), ctrl: true))
        #expect(kept.asked == ["5"])
    }

    @Test("In an editor, a refused replacement leaves the text selected")
    func editorRefuses() {
        let kept = Kept("12", accepts: { $0.count > 1 })
        let editor = editor(kept)
        editor.selectAll()
        for key in [KeyEvent(key: .character("5")), KeyEvent(key: .enter), KeyEvent(key: .paste("6"))] {
            _ = editor.handleKeyEvent(key)
            #expect(kept.text == "12")
            #expect(editor.selectionRange?.start == TextEditorPosition(line: 0, column: 0))
            #expect(editor.selectionRange?.end == TextEditorPosition(line: 0, column: 2))
        }
        // Accepted once it is long enough, over the same selection.
        _ = editor.handleKeyEvent(KeyEvent(key: .paste("789")))
        #expect(kept.text == "789")
    }

    @Test("In an editor, over part of two lines, and beside a mark that joins the character before")
    func editorAcrossLines() {
        let kept = Kept("one two\nthree four\nfive")
        let editor = editor(kept)
        editor.selectionAnchor = TextEditorPosition(line: 0, column: 3)
        editor.cursor = TextEditorPosition(line: 1, column: 5)
        _ = editor.handleKeyEvent(KeyEvent(key: .character("\u{301}")))
        #expect(kept.text == "one\u{301} four\nfive")
        #expect(editor.cursor == TextEditorPosition(line: 0, column: 3))
        _ = editor.handleKeyEvent(KeyEvent(key: .character("!")))
        #expect(kept.text == "one\u{301}! four\nfive")
    }

    @Test("In an editor, a block typed over goes in one write, the text where its corner was")
    func editorBlock() {
        let kept = Kept("abcd\nefgh\nijkl", accepts: { $0.count > 6 })
        let editor = editor(kept)
        editor.block = TextEditorBlock(anchor: CellPoint(x: 1, y: 0), head: CellPoint(x: 3, y: 2))
        _ = editor.handleKeyEvent(KeyEvent(key: .character("X")))
        #expect(kept.asked == ["aXd\neh\nil"])
        #expect(kept.text == "aXd\neh\nil")
        #expect(editor.cursor == TextEditorPosition(line: 0, column: 2))
        #expect(editor.block == nil)
    }

    @Test(
        "In an editor, dragged text is moved in one write, or left where it was",
        arguments: [
            // (from, to, target) in "one two\nthree", the text left, and the caret.
            (TextEditorPosition(line: 0, column: 0), TextEditorPosition(line: 0, column: 4),
                TextEditorPosition(line: 0, column: 7), "twoone \nthree", TextEditorPosition(line: 0, column: 7)),
            (TextEditorPosition(line: 0, column: 4), TextEditorPosition(line: 0, column: 7),
                TextEditorPosition(line: 0, column: 0), "twoone \nthree", TextEditorPosition(line: 0, column: 3)),
            (TextEditorPosition(line: 0, column: 3), TextEditorPosition(line: 1, column: 1),
                TextEditorPosition(line: 1, column: 5), "onehree two\nt", TextEditorPosition(line: 1, column: 1)),
        ])
    func editorMoves(
        start: TextEditorPosition, end: TextEditorPosition, target: TextEditorPosition, expected: String,
        caret: TextEditorPosition
    ) {
        // Refuses any text shorter than it holds: the text without what is moved.
        let kept = Kept("one two\nthree", accepts: { $0.count >= 13 })
        let moving = editor(kept)
        moving.selectionAnchor = start
        moving.cursor = end
        #expect(moving.moveSelection(to: target))
        #expect(kept.text == expected)
        #expect(kept.asked == [expected])
        #expect(moving.cursor == caret)
        #expect(moving.selectionRange != nil)

        let frozen = Kept("one two\nthree", accepts: { _ in false })
        let refused = editor(frozen)
        refused.selectionAnchor = start
        refused.cursor = end
        #expect(!refused.moveSelection(to: target))
        #expect(frozen.text == "one two\nthree")
        #expect(refused.cursor == end)
        #expect(refused.selectionAnchor == start)
    }

    @Test("In a field whose binding ignores empty text, typed or pasted")
    func fieldReplaces() {
        for edit in [{ $0.insertText("5") }, { $0.insertCharacter("5") }] as [@MainActor (TextFieldHandler) -> Void] {
            let kept = Kept("12")
            let field = field(kept)
            field.selectAll()
            edit(field)
            #expect(kept.text == "5")
            #expect(kept.asked == ["5"])
            #expect(field.cursorPosition == 1)
            #expect(!field.hasSelection)
            _ = field.handleKeyEvent(KeyEvent(key: .character("z"), ctrl: true))
            #expect(kept.text == "12")
        }
    }

    @Test("In a field, a refused paste leaves the text selected")
    func fieldRefuses() {
        let kept = Kept("12", accepts: { $0.count > 1 })
        let field = field(kept)
        field.selectAll()
        field.insertText("5")
        #expect(kept.text == "12")
        #expect(field.selectionRange == 0..<2)
        #expect(kept.asked == ["5"])
    }

    @Test("In a field, an arrow with text selected goes to the selection's edge, as macOS and the editor do")
    func fieldArrows() {
        for (key, caret) in [(Key.left, 1), (.right, 4)] {
            for (anchor, cursor) in [(1, 4), (4, 1)] {
                let field = field(Kept("Hello"))
                field.cursorPosition = cursor
                field.selectionAnchor = anchor
                _ = field.handleKeyEvent(KeyEvent(key: key))
                #expect(field.cursorPosition == caret, "\(key) from \(anchor) to \(cursor)")
                #expect(!field.hasSelection)
            }
        }
    }
}
