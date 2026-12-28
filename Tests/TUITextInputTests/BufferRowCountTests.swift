//  🖥️ TUI — A Terminal UI framework for Swift
//  BufferRowCountTests.swift
//
//  A `TextBuffer`'s rows, counted from its chunks' bytes, against the rows its
//  lines laid out one at a time have, and against a `String`'s of the same
//  text: over lines of every kind, under every line break, whichever side of
//  a chunk's edge they fall.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@_spi(TextBuffer) @testable import TUITextInput

@MainActor
@Suite("Rows over a TextBuffer, counted from its bytes")
struct BufferRowCountTests {
    /// What a line is made of: plain words and runs of spaces mostly, and
    /// now and then what only the walk measures (a tab, a vertical tab, a
    /// form feed, a wide glyph, a flag, a joined family, a combining mark), a
    /// control character, or a run longer than a row, or than a chunk.
    static func line(_ random: inout SplitMix64) -> String {
        let plain = ["word", " ", "  ", "a", "longer-word", "x y z", "0123456789"]
        let odd = ["\t", "\u{0B}", "\u{0C}", "é", "日本語", "🇦🇺", "👩‍👩‍👧", "e\u{301}", "\u{1B}", "\u{7F}", "\u{301}"]
        var line = ""
        let isOdd = Int.random(in: 0..<4, using: &random) == 0
        for _ in 0..<Int.random(in: 0..<14, using: &random) {
            line += (isOdd && Bool.random(using: &random) ? odd : plain).randomElement(using: &random)!
        }
        switch Int.random(in: 0..<200, using: &random) {
        case 0: line += String(repeating: "lorem ipsum ", count: 700)
        case 1: line += String(repeating: "日本 ", count: 900)
        default: break
        }
        return line
    }

    /// `count` lines, joined by `endings` in turn.
    static func text(_ random: inout SplitMix64, lines count: Int, endings: [String]) -> String {
        (0..<count).map { line(&random) + ($0 + 1 < count ? endings[$0 % endings.count] : "") }.joined()
    }

    /// The rows each of `layout`'s lines has, laid out.
    static func laidOut(_ layout: EditorLayout, width: Int) -> [Int] {
        layout.lines.map { SoftWrapLayout($0, width: width, tabWidth: .periodic(4)).rowCount }
    }

    @Test(
        "Each line's rows are its layout's, and a String's, at every width",
        arguments: [["\n"], ["\r\n"], ["\r"], ["\n", "\r\n", "\r", "\n"]])
    func rowsAreTheLayouts(endings: [String]) {
        var random = SplitMix64(seed: UInt64(endings.count * 100 + endings[0].utf8.count))
        let mixed = Self.text(&random, lines: 700, endings: endings)
        // All ASCII too, tabs and feeds among it, whose chunks say nothing
        // of the lines that hold them.
        let ascii = String(String.UnicodeScalarView(mixed.unicodeScalars.filter(\.isASCII)))
        for text in [mixed, mixed + endings[0], ascii] {
            let string = EditorLayout(text: text)
            let layout = EditorLayout(buffer: TextBuffer(text))
            #expect(layout.lines.count == string.lines.count)
            for width in [1, 2, 7, 30, 80] {
                let counts = BufferRowCounter(width: width, tabWidth: .periodic(4))
                    .rows(ofLines: 0..<layout.lines.count, in: TextBuffer(text))
                #expect(counts.map(Int.init) == Self.laidOut(string, width: width), "at \(width)")
                #expect(
                    layout.rowStarts(width: width, tabWidth: .periodic(4))
                        == string.rowStarts(width: width, tabWidth: .periodic(4)), "at \(width)")
            }
        }
    }

    @Test("A run of lines counted from anywhere is that run of all of them")
    func runsOfLines() {
        var random = SplitMix64(seed: 5)
        let text = Self.text(&random, lines: 600, endings: ["\n", "\r\n", "\r"])
        let buffer = TextBuffer(text)
        let counter = BufferRowCounter(width: 20, tabWidth: .periodic(4))
        let all = counter.rows(ofLines: 0..<buffer.lineCount, in: buffer)
        for _ in 0..<200 {
            let lower = Int.random(in: 0...buffer.lineCount, using: &random)
            let upper = min(buffer.lineCount, lower + Int.random(in: 0..<90, using: &random))
            #expect(counter.rows(ofLines: lower..<max(lower, upper), in: buffer) == Array(all[lower..<max(lower, upper)]))
        }
        #expect(counter.rows(ofLines: 0..<1, in: TextBuffer()) == [1])
    }

    /// Lines of every length around a chunk's, plain and not, so that each
    /// kind of line starts, ends and is cut at a chunk's edge.
    @Test("A line that lies across chunks is counted whole", arguments: ["\n", "\r\n", "\r"])
    func linesAcrossChunks(ending: String) {
        let filled = TextChunk.filledLength
        for length in [filled - 2, filled - 1, filled, filled + 1, 2 * filled, 4 * filled + 7] {
            for word in ["plain ", "tab\t", "é日 "] {
                let line = String(repeating: word, count: length / word.utf8.count + 1)
                let text = [line, "short", line, "", line].joined(separator: ending)
                let counts = BufferRowCounter(width: 30, tabWidth: .periodic(4)).rows(ofLines: 0..<5, in: TextBuffer(text))
                #expect(counts.map(Int.init) == Self.laidOut(EditorLayout(text: text), width: 30), "\(length) of \(word.debugDescription)")
            }
        }
    }

    @Test("Counting a buffer's rows makes no line of it that is plain")
    func plainLinesAreNotMade() {
        let made = Mutex(0)
        let text = String(repeating: "a plain line of words\n", count: 2_000)
        let layout = EditorLayout(buffer: TextBuffer(text))
        let rows = EditorLayout(text: text).rowStarts(width: 12, tabWidth: .periodic(4))
        EditorLines.$madeReporter.withValue(TaskLocalReporter { made.withLock { $0 += 1 } }) {
            #expect(layout.rowStarts(width: 12, tabWidth: .periodic(4)) == rows)
        }
        #expect(made.withLock { $0 } == 0)
    }
}
