//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorCopiedTextTests.swift
//
//  A copy of a selection across lines takes the text's bytes, and is the text
//  its lines joined give.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@_spi(TextBuffer) @testable import TUITextInput

@MainActor
@Suite("The text a copy takes")
struct EditorCopiedTextTests {
    /// The lines from `start` to `end` joined by LFs, as a copy once was.
    private func joined(_ layout: EditorLayout, from start: TextEditorPosition, to end: TextEditorPosition) -> String {
        var parts = [String(layout.lines[start.line][start.column...])]
        for line in (start.line + 1)..<end.line { parts.append(layout.lines[line].string) }
        parts.append(String(layout.lines[end.line][..<end.column]))
        return parts.joined(separator: "\n")
    }

    @Test("Any two places on different lines give the lines between, joined by LFs", arguments: ["\n", "\r\n", "\r", nil])
    func everySpan(ending: String?) {
        let lines = ["", "one", "日本語", "", "e\u{301}lan 👍🏽", "\u{1B}[31mred", "", "last"]
        let endings = ["\n", "\r\n", "\r"]
        var text = lines[0]
        for (index, line) in lines.dropFirst().enumerated() { text += (ending ?? endings[index % 3]) + line }
        for storage in [EditorStorage.string(text), .buffer(TextBuffer(text))] {
            let layout = EditorLayout(storage: storage)
            let places = layout.lines.indices.flatMap { line in
                (0...layout.lines[line].count).map { TextEditorPosition(line: line, column: $0) }
            }
            for start in places {
                for end in places where end.line > start.line {
                    let copied = layout.text(from: start, to: end)
                    #expect(Array(copied.utf8) == Array(joined(layout, from: start, to: end).utf8), "\(start) to \(end)")
                }
            }
        }
    }

    @Test("A copy of a long text makes none of the lines between its ends")
    func makesNoLines() {
        for ending in ["\n", "\r\n"] {
            let layout = EditorLayout(text: String(repeating: "a line of text" + ending, count: 5_000))
            let made = Mutex(0)
            let copied = EditorLines.$madeReporter.withValue(TaskLocalReporter { made.withLock { $0 += 1 } }) {
                layout.text(from: TextEditorPosition(line: 0, column: 2), to: TextEditorPosition(line: 4_999, column: 6))
            }
            #expect(copied.utf8.count == 4_999 * 15 + 4)
            let count = made.withLock { $0 }
            #expect(count <= 2, "made \(count) lines")
        }
    }
}
