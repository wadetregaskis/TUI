//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBufferEditorTests.swift
//
//  A TextEditor bound to a `TextBuffer` beside one bound to a `String`
//  (TEXT-BINDING-1 (c), stage 4): the same keys, clicks and app writes played
//  into each through real frames, and after every step the two texts, their
//  screens and their selections checked against each other, byte for byte.
//  The `String` editor is the reference.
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
@_spi(TextBuffer) @testable import TUITextInput

/// Two editors of one text, a `String`'s and a buffer's, each in a harness
/// of its own with a clipboard of its own, played the same input.
@MainActor
private final class EditorPair {
    var string: String
    var stringSelection: TextSelection?
    var buffer: TextBuffer
    var bufferSelection: TextBufferSelection
    /// Whether each editor has its find bar up.
    let findsShown: Bool
    private let boards = (FakeClipboard(), FakeClipboard())
    private let harnesses: (InputChainHarness, InputChainHarness)

    /// The editors of `text`, the caret at its start, drawn twice.
    init(_ text: String, findsShown: Bool = false, width: Int = 30, height: Int = 8) {
        string = text
        stringSelection = TextSelection(insertionPoint: text.startIndex)
        buffer = TextBuffer(text)
        bufferSelection = TextBufferSelection(insertionPoint: TextBuffer().startIndex)
        self.findsShown = findsShown
        let boards = boards
        harnesses = (
            InputChainHarness(width: width, height: height) { $0.clipboardAccess = boards.0.access },
            InputChainHarness(width: width, height: height) { $0.clipboardAccess = boards.1.access }
        )
        frame()
        frame()
    }

    private func stringEditor() -> some View {
        TextEditor(
            text: Binding(get: { self.string }, set: { self.string = $0 }),
            selection: Binding(get: { self.stringSelection }, set: { self.stringSelection = $0 })
        ).findNavigator(isPresented: .constant(findsShown))
    }

    private func bufferEditor() -> some View {
        TextEditor(
            text: Binding(get: { self.buffer }, set: { self.buffer = $0 }),
            selection: Binding(get: { self.bufferSelection }, set: { self.bufferSelection = $0 })
        ).findNavigator(isPresented: .constant(findsShown))
    }

    /// Draws both, and answers their screens.
    @discardableResult
    func frame() -> (string: [String], buffer: [String]) {
        (
            harnesses.0.frame(stringEditor()).lines.map(\.stripped),
            harnesses.1.frame(bufferEditor()).lines.map(\.stripped)
        )
    }

    /// Plays `events` into both, a frame after each.
    func play(_ events: [KeyEvent]) {
        for event in events {
            harnesses.0.press(event)
            harnesses.1.press(event)
            frame()
        }
    }

    /// Types `text` into both, a character at a time.
    func type(_ text: String) {
        play(text.map { $0 == "\n" ? KeyEvent(key: .enter) : KeyEvent(character: $0) })
    }

    /// Clicks both at `column`, `row`.
    func click(column: Int, row: Int) {
        for phase in [MousePhase.pressed, .released] {
            harnesses.0.mouse(MouseEvent(button: .left, phase: phase, x: column, y: row))
            harnesses.1.mouse(MouseEvent(button: .left, phase: phase, x: column, y: row))
            frame()
        }
    }

    /// What each clipboard was last given.
    var copied: (String?, String?) { (boards.0.writes.last, boards.1.writes.last) }

    /// Puts `text` on both clipboards.
    func putOnClipboards(_ text: String) {
        boards.0.contents = text
        boards.1.contents = text
    }

    /// The app's write: `edit` made to the `String`, and to the buffer as
    /// the bytes it changed.
    func appWrites(_ edit: (inout String) -> Void) {
        var edited = string
        edit(&edited)
        let (start, end) = Self.sharedEnds(string, edited)
        let utf8 = edited.utf8
        let inserted = String(edited[utf8.index(utf8.startIndex, offsetBy: start)..<utf8.index(utf8.endIndex, offsetBy: -end)])
        buffer.replaceSubrange(
            buffer.index(atUTF8Offset: start)..<buffer.index(atUTF8Offset: string.utf8.count - end), with: inserted)
        string = edited
    }

    /// The bytes two strings share at their start and their end.
    private static func sharedEnds(_ old: String, _ new: String) -> (Int, Int) {
        let (a, b) = (Array(old.utf8), Array(new.utf8))
        var start = 0
        while start < min(a.count, b.count), a[start] == b[start] { start += 1 }
        var end = 0
        while end < min(a.count, b.count) - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        // Whole scalars, as a buffer is edited.
        while start > 0, start < a.count, a[start] & 0xC0 == 0x80 { start -= 1 }
        while end > 0, a[a.count - end] & 0xC0 == 0x80 { end -= 1 }
        return (start, end)
    }

    /// The `String` editor's selection, in UTF-8 bytes: a caret at the end
    /// where it runs past the text, as the editor reads one the app left
    /// behind a document it replaced (and leaves, as it is where the caret
    /// is), and as a buffer's selection reads (``TextBufferSelection``).
    var stringSelectionBytes: Range<Int>? {
        guard let indices = stringSelection?.indices else { return nil }
        let range: Range<String.Index>
        switch indices {
        case .selection(let selected): range = selected
        case .multiSelection(let set): range = set.ranges.first ?? string.endIndex..<string.endIndex
        @unknown default: return nil
        }
        let utf8 = string.utf8
        guard range.upperBound <= utf8.endIndex else { return utf8.count..<utf8.count }
        return utf8.distance(from: utf8.startIndex, to: range.lowerBound)..<utf8.distance(from: utf8.startIndex, to: range.upperBound)
    }

    /// Checks the two editors agree: their texts byte for byte, their
    /// screens, and their selections in bytes.
    func check(_ step: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let screens = frame()
        #expect(Array(buffer.string.utf8) == Array(string.utf8), "text after \(step)", sourceLocation: sourceLocation)
        #expect(screens.buffer == screens.string, "screen after \(step)", sourceLocation: sourceLocation)
        #expect(
            bufferSelection.utf8Range(in: buffer) == stringSelectionBytes, "selection after \(step)",
            sourceLocation: sourceLocation)
    }
}

private func control(_ letter: Character, shift: Bool = false) -> KeyEvent {
    KeyEvent(key: .character(letter), ctrl: true, shift: shift)
}

/// Lines enough to span several of a buffer's chunks, of every kind of
/// character the editor treats apart: ASCII, accents, wide characters, a
/// flag and a tab.
private func longText(lines: Int = 300, ending: String = "\n") -> String {
    (0..<lines).map { "line \($0): café 東京 🇺🇸\tend of the line \($0 % 7)" }.joined(separator: ending)
}

@MainActor
@Suite("A TextEditor of a TextBuffer beside one of a String")
struct TextBufferEditorTests {

    @Test("Typing, Return, Backspace and Delete leave the same text, screen and caret")
    func typingAndDeleting() {
        let pair = EditorPair(longText())
        pair.play([KeyEvent(key: .down), KeyEvent(key: .down), KeyEvent(key: .right)])
        pair.check("moving")
        pair.type("hello\nworld")
        pair.check("typing")
        pair.play(Array(repeating: KeyEvent(key: .backspace), count: 8))
        pair.check("Backspace")
        pair.play(Array(repeating: KeyEvent(key: .delete), count: 20))
        pair.check("Delete")
        // Across the scalars and graphemes of a line, both ways.
        pair.play(Array(repeating: KeyEvent(key: .right), count: 14) + [KeyEvent(key: .backspace)])
        pair.check("Backspace after a wide character")
        pair.play(Array(repeating: KeyEvent(key: .delete), count: 3))
        pair.check("Delete over a flag")
        pair.play([KeyEvent(key: .end), KeyEvent(key: .backspace)])
        pair.check("Backspace at the end")
    }

    @Test("A selection made with Shift and typed over, and the line ends and page keys")
    func selecting() {
        let pair = EditorPair(longText())
        pair.play(
            [KeyEvent(key: .pageDown), KeyEvent(key: .down)]
                + Array(repeating: KeyEvent(key: .right, shift: true), count: 9)
                + [KeyEvent(key: .down, shift: true)])
        pair.check("a selection")
        pair.type("X")
        pair.check("typing over it")
        pair.play([control("a"), KeyEvent(key: .down, shift: true), KeyEvent(key: .backspace)])
        pair.check("a line deleted")
        pair.play([control("e"), control("k"), control("y"), control("y")])
        pair.check("a kill and two yanks")
        pair.click(column: 4, row: 3)
        pair.check("a click")
    }

    @Test("Undo and redo step back and forth through the same texts")
    func undoAndRedo() {
        let pair = EditorPair(longText())
        pair.play(Array(repeating: KeyEvent(key: .down), count: 40))
        pair.type("first run")
        pair.play([KeyEvent(key: .left), KeyEvent(key: .left)])
        pair.type("second\nrun")
        pair.play([KeyEvent(key: .up), KeyEvent(key: .backspace), KeyEvent(key: .backspace)])
        pair.check("the edits")
        for step in 1...4 {
            pair.play([control("z")])
            pair.check("undo \(step)")
        }
        for step in 1...3 {
            pair.play([control("z", shift: true)])
            pair.check("redo \(step)")
        }
        pair.type("!")
        pair.check("typing after a redo")
        pair.play([control("z"), control("z")])
        pair.check("undone again")
    }

    @Test("Copy, cut and paste move the same text, a selection across lines included")
    func clipboard() {
        let pair = EditorPair(longText())
        pair.play([KeyEvent(key: .down)] + Array(repeating: KeyEvent(key: .down, shift: true), count: 3))
        pair.play([control("c")])
        #expect(pair.copied.0 == pair.copied.1)
        #expect(pair.copied.0?.isEmpty == false)
        pair.play([control("x")])
        pair.check("a cut")
        #expect(pair.copied.0 == pair.copied.1)
        pair.play(Array(repeating: KeyEvent(key: .down), count: 5) + [control("v")])
        pair.check("a paste of what was cut")
        pair.putOnClipboards("pasted\r\nwith a CRLF and 🇫🇷\n")
        pair.play([control("v")])
        pair.check("a paste of another text")
        pair.play([control("z")])
        pair.check("the paste undone")
    }

    @Test("The app's writes carry the caret and the selection the same way")
    func appWrites() {
        let pair = EditorPair(longText())
        pair.play(Array(repeating: KeyEvent(key: .down), count: 3) + Array(repeating: KeyEvent(key: .right), count: 6))
        pair.type("typed")
        // Above the caret, after it, and at the end.
        pair.appWrites { $0.insert(contentsOf: "APP ", at: $0.startIndex) }
        pair.check("a write above the caret")
        pair.type("Z")
        pair.check("typing after it")
        pair.appWrites { $0 += "\nappended" }
        pair.check("an append")
        pair.play(Array(repeating: KeyEvent(key: .right, shift: true), count: 4))
        pair.appWrites { text in
            let start = text.utf8.index(text.utf8.startIndex, offsetBy: 120)
            text.replaceSubrange(start..<text.utf8.index(start, offsetBy: 3), with: "é")
        }
        pair.check("a write under the selection")
        pair.type("Y")
        pair.check("typing after that")
        pair.play([control("z")])
        pair.check("an undo after the app's writes")
        // A document loaded in place of the one edited.
        pair.appWrites { $0 = "a new\r\ndocument" }
        pair.check("a document replaced")
        pair.type("Q\n")
        pair.check("typing into it")
    }

    @Test("A text with two kinds of line break is written with one, as the String editor writes it")
    func mixedLineBreaks() {
        let pair = EditorPair(longText(lines: 120, ending: "\r\n") + "\nan LF line\rand a CR one")
        pair.play([KeyEvent(key: .down), KeyEvent(key: .end)])
        pair.type("x")
        pair.check("a key in a text of mixed breaks")
        pair.type("\ny")
        pair.check("Return after it")
        pair.play([control("z"), control("z")])
        pair.check("undone")
    }

    @Test("The find bar finds and selects the same matches, stepping both ways")
    func find() {
        let pair = EditorPair(longText(), findsShown: true, width: 60, height: 10)
        for character in "café" { pair.play([KeyEvent(character: character)]) }
        pair.check("a query typed")
        pair.play([KeyEvent(key: .enter), KeyEvent(key: .enter), KeyEvent(key: .enter)])
        pair.check("stepped to the third match")
        pair.play([control("g", shift: true)])
        pair.check("back a match")
    }

    @Test("Replace and Replace All change the same matches, and an undo puts them back")
    func replace() {
        let pair = EditorPair(longText(), findsShown: true, width: 60, height: 10)
        for character in "café" { pair.play([KeyEvent(character: character)]) }
        // Past the two arrows, Done, the case toggle and the placement button.
        pair.play(Array(repeating: KeyEvent(key: .tab), count: 6))
        for character in "thé" { pair.play([KeyEvent(character: character)]) }
        pair.play([KeyEvent(key: .enter)])
        pair.check("one replaced")
        #expect(pair.buffer.string.contains("thé") && pair.buffer.string.contains("café"))
        pair.play([KeyEvent(key: .tab), KeyEvent(key: .tab), KeyEvent(key: .enter)])
        pair.check("all replaced")
        #expect(!pair.buffer.string.contains("café"))
        pair.click(column: 3, row: 7)
        pair.play([control("z")])
        pair.check("undone")
        #expect(pair.buffer.string.contains("café"))
    }

    @Test("A key's write shares every chunk with the buffer before it but those on the edit's path")
    func keySharesTheBuffer() {
        var text = TextBuffer(longText(lines: 3_000))
        let harness = InputChainHarness(width: 30, height: 8)
        let binding = Binding(get: { text }, set: { text = $0 })
        harness.frame(TextEditor(text: binding))
        harness.frame(TextEditor(text: binding))
        for _ in 0..<1_000 { harness.press(KeyEvent(key: .down)) }
        harness.frame(TextEditor(text: binding))
        let before = text
        harness.press(KeyEvent(character: "x"))
        harness.frame(TextEditor(text: binding))
        let (old, new) = (before.tree.root, text.tree.root)
        #expect(text.utf8Count == before.utf8Count + 1)
        #expect(old !== new)
        // Of the root's children, the one the key reached is new; the rest are
        // the very nodes the buffer before it had.
        let shared = zip(old.children, new.children).filter { $0.node === $1.node }.count
        #expect(old.children.count > 1)
        #expect(shared == old.children.count - 1, "the key rebuilt the buffer rather than editing it")
    }
}
