//  🖥️ TUI — A Terminal UI framework for Swift
//  RichTextEditorStagingTests.swift
//
//  An attributed TextEditor's edit made in its value (`AttributedTextSource.
//  stage`): a key reads the lines it edits, not the document's, and an edit
//  of several lines at once — Tab over a selection — places each in the
//  lines the ones before it left, every other character keeping its own ink.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("Text editor over an attributed string: an edit staged in the value")
struct RichTextEditorStagingTests {
    final class Box<Value>: @unchecked Sendable {
        var value: Value
        init(_ value: Value) { self.value = value }
        var binding: Binding<Value> { Binding(get: { self.value }, set: { self.value = $0 }) }
    }

    private typealias Runs = SelectionTestText

    /// An editor over `text`, rendered once, and its handler.
    private func editor(_ text: Box<AttributedString>) -> TextEditorHandler {
        let context = makeRenderContext(width: 30, height: 4)
        _ = renderToBuffer(TextEditor(text: text.binding).frame(width: 30, height: 4), context: context)
        return context.environment.focusManager!.activeSection!.focusables.compactMap { $0 as? TextEditorHandler }.first!
    }

    /// The ink of each character of `text`, in order.
    private func inks(_ text: AttributedString) -> [Color?] {
        text.runs.flatMap { run in Array(repeating: run.foregroundColor, count: text[run.range].characters.count) }
    }

    @Test("A key typed reads the lines it edits, not every line of the document")
    func keyReadsItsLines() {
        let lines = (0..<2_000).map { "line \($0)" }
        let text = Box(Runs.runs(lines.map { ($0 + "\n", $0.count.isMultiple(of: 2) ? Runs.red : Runs.blue) }))
        let handler = editor(text)
        handler.moveCursor(toLine: 1_000, column: 2)
        let made = Mutex(0)
        EditorLines.$madeReporter.withValue(TaskLocalReporter { made.withLock { $0 += 1 } }) {
            _ = handler.handleKeyEvent(KeyEvent(key: .character("X")))
        }
        let count = made.withLock { $0 }
        #expect(count <= 16, "made \(count) of 2,001 lines for one key")
        #expect(String(text.value.characters).hasPrefix(lines[..<1_000].joined(separator: "\n") + "\nliXne 1000\n"))
    }

    @Test("Tab and Shift-Tab over several lines place each line's indent where the ones before left it")
    func indentSeveralLines() {
        let text = Box(Runs.runs([("one\n", Runs.red), ("two\n", Runs.blue), ("three\n", Runs.green), ("four", Runs.yellow)]))
        let handler = editor(text)
        let before = inks(text.value)
        handler.indentUnit = "  "
        handler.moveCursor(toLine: 1, column: 1)
        handler.selectionAnchor = handler.cursor
        handler.moveCursor(toLine: 3, column: 2)
        _ = handler.handleKeyEvent(KeyEvent(key: .tab))
        #expect(String(text.value.characters) == "one\n  two\n  three\n  four")
        // Every character but the indents keeps its ink, in its place.
        var kept = inks(text.value)
        for offset in [19, 18, 11, 10, 5, 4] { kept.remove(at: offset) }
        #expect(kept == before)
        _ = handler.handleKeyEvent(KeyEvent(key: .tab, shift: true))
        #expect(String(text.value.characters) == "one\ntwo\nthree\nfour")
        #expect(inks(text.value) == before)
    }

    /// Such a text was written as one replacement, from the first break that
    /// changed to the last: everything between took one set of attributes,
    /// which in a long text with one odd break is nearly all of it.
    @Test("A key in a text that mixes line breaks makes each break the text's own in its own attributes, and keeps every run")
    func mixedLineBreaksKeepTheirRuns() {
        let text = Box(
            Runs.runs([
                ("one", Runs.red), ("\n", Runs.orange), ("TWO", Runs.blue), ("\n", Runs.orange), ("three", Runs.green),
                ("\r\n", Runs.orange), ("four", Runs.yellow),
            ]))
        let handler = editor(text)
        let before = inks(text.value)
        handler.moveCursor(toLine: 3, column: 4)
        _ = handler.handleKeyEvent(KeyEvent(key: .character("x")))
        #expect(String(text.value.characters) == "one\r\nTWO\r\nthree\r\nfourx")
        // A break is one character whichever it is, so every ink is where it was.
        #expect(inks(text.value) == before + [Runs.yellow])

        // And an edit before the breaks, which every break after it follows.
        let above = Box(Runs.runs([("one", Runs.red), ("\r", Runs.orange), ("TWO", Runs.blue), ("\n", Runs.green), ("three", Runs.yellow)]))
        let second = editor(above)
        let inksAbove = inks(above.value)
        second.moveCursor(toLine: 0, column: 0)
        _ = second.handleKeyEvent(KeyEvent(key: .character("x")))
        #expect(String(above.value.characters) == "xone\rTWO\rthree")
        #expect(inks(above.value) == [Runs.red] + inksAbove)
    }

    /// The edit put a CR beside the line's own LF, and the two are one
    /// character: made the text's break after the edit, the pair became one
    /// break, and every offset after it was one too far in the value.
    @Test("An edit that puts two breaks side by side in a text that mixes them keeps both in the value")
    func mixedLineBreaksKeepEveryBreak() {
        let text = Box(AttributedString("a\rb\nc"))
        let handler = editor(text)
        handler.moveCursor(toLine: 1, column: 1)
        _ = handler.handleKeyEvent(KeyEvent(key: .enter))
        #expect(String(text.value.characters) == "a\rb\r\rc")
        // The last line's styles are read at the value's own offsets.
        _ = handler.attributedStyles(ofLine: 3)
        handler.moveCursor(toLine: 2, column: 0)
        _ = handler.handleKeyEvent(KeyEvent(key: .character("x")))
        #expect(String(text.value.characters) == "a\rb\rx\rc")

        // A line between a CR and an LF, emptied.
        let emptied = Box(AttributedString("a\rb\nc"))
        let second = editor(emptied)
        second.moveCursor(toLine: 1, column: 1)
        _ = second.handleKeyEvent(KeyEvent(key: .backspace))
        #expect(String(emptied.value.characters) == "a\r\rc")
    }
}
