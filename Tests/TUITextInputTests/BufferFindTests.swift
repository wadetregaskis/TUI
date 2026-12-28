//  🖥️ TUI — A Terminal UI framework for Swift
//  BufferFindTests.swift
//
//  The find bar's search of a `TextBuffer`, a chunk's lines at a time,
//  against its search of the same text as one `String`: random texts of many
//  chunks and every kind of line, queries of ASCII and not, with line breaks
//  and without, under every option.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
@testable import TUITestSupport

@_spi(TextBuffer) @testable import TUITextInput

@Suite("Find over a TextBuffer")
struct BufferFindTests {
    /// What the texts are made of: the queries' letters in both cases, word
    /// and other ASCII, what folds to a letter or joins one, and wide glyphs.
    static let letters = [
        "a", "b", "A", "B", "ab", "aab", "k", "K", "_", "1", " ", ".", "é", "e\u{301}", "\u{301}", "\u{212A}", "\u{130}", "日本",
        "🇦🇺", "👩‍👩‍👧", "\u{2028}", "\t",
    ]

    /// The queries: of a line's bytes, of characters only Foundation tells,
    /// and with line breaks, one after another among them.
    static let queries = ["a", "ab", "aa", "K", "b_1", "é", "日", "\u{301}", "a\nb", "\n", "\n\n", "b\r\na", "\r", "a\n\nb", "\u{2028}"]

    /// A text of at least `length` bytes: lines of every length, under
    /// `endings`, mostly of plain ASCII where `isPlain`.
    static func text(_ random: inout SplitMix64, length: Int, endings: [String], isPlain: Bool) -> String {
        var text = ""
        while text.utf8.count < length {
            let pieces = isPlain && Int.random(in: 0..<8, using: &random) > 0 ? letters[..<12] : letters[...]
            for _ in 0..<Int.random(in: 0..<30, using: &random) { text += pieces.randomElement(using: &random)! }
            if Int.random(in: 0..<40, using: &random) == 0 { text += String(repeating: "aB. ", count: 1_200) }
            text += endings.randomElement(using: &random)!
        }
        return text
    }

    /// Checks `query`'s matches in `buffer` against those in `text`, the same
    /// text, under every option.
    static func check(_ query: String, in buffer: TextBuffer, _ text: String, _ label: String) {
        for options in FindMatchASCIITests.allOptions {
            let found = FindMatchSet(query: query, options: options, text: .buffer(buffer)).utf8
            let expected = FindMatchSet(query: query, options: options, text: text).utf8
            if found != expected {
                let first = zip(found, expected).first { $0 != $1 }
                Issue.record(
                    "\(label): \(query.debugDescription) \(options): \(found.count) matches, a String's \(expected.count): \(String(describing: first))")
            }
        }
    }

    @Test(
        "A buffer's matches are its String's, for every query and option",
        arguments: [["\n"], ["\r\n"], ["\r"], ["\n", "\r\n", "\r"]], [true, false])
    func matchesAreTheStrings(endings: [String], isPlain: Bool) {
        var random = SplitMix64(seed: UInt64(endings.count * 10 + endings[0].utf8.count))
        let text = Self.text(&random, length: 20_000, endings: endings, isPlain: isPlain)
        var buffer = TextBuffer(text)
        #expect(buffer.chunks.count { _ in true } > 4)
        for query in Self.queries { Self.check(query, in: buffer, text, "\(endings) \(isPlain)") }
        // Edited, so its chunks are of other lengths.
        for _ in 0..<40 {
            let place = buffer.index(atUTF8Offset: Int.random(in: 0...buffer.utf8Count, using: &random))
            buffer.insert(contentsOf: ["ab", "\n", "a\nb", "é"].randomElement(using: &random)!, at: place)
        }
        for query in Self.queries { Self.check(query, in: buffer, buffer.string, "edited \(endings) \(isPlain)") }
    }

    /// Each query put at every place about a chunk's edge.
    @Test("A match across a chunk's edge is found, whole", arguments: queries)
    func acrossAnEdge(query: String) {
        let edge = TextChunk.filledLength
        for pad in ["x", "xxxxxxxxx xxxxxxxx xxxxxxx\n"] {
            for shift in -1...(query.utf8.count + 1) {
                let filler = String(repeating: pad, count: edge / pad.utf8.count + 1).prefix(edge - shift)
                let text = filler + query + " and " + query + String(repeating: "\nmore of it", count: 700)
                let buffer = TextBuffer(text)
                for options in FindMatchASCIITests.allOptions {
                    #expect(
                        FindMatchSet(query: query, options: options, text: .buffer(buffer)).utf8
                            == FindMatchSet(query: query, options: options, text: String(text)).utf8,
                        "\(options), \(shift) bytes before the edge")
                }
            }
        }
    }

    @Test("A buffer's line starts are its String's at or after any offset, a lone carriage return's too")
    func lineStarts() {
        let text = String(repeating: "one\rtwo\r\nthree é\n\nfour", count: 400)
        let buffer = TextBuffer(text)
        let starts = EditorLayout.lineBreaks(in: text).starts
        for offset in stride(from: 0, through: text.utf8.count + 3, by: 7) {
            let expected = starts.first { $0 >= offset } ?? text.utf8.count
            #expect(buffer.lineStart(atOrAfter: offset) == expected, "at \(offset)")
        }
    }
}
