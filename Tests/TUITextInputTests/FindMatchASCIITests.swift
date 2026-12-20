//  🖥️ TUI — A Terminal UI framework for Swift
//  FindMatchASCIITests.swift
//
//  The find bar's search of a text's ASCII lines by their bytes (FIND-ASCII)
//  finds what Foundation's `range(of:options:range:)` finds, a character at a
//  time: in random texts of ASCII, line breaks of both kinds, and characters
//  that fold to an ASCII letter or join one, under every option.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUITextInput

@Suite("The find bar's search of ASCII lines by their bytes")
struct FindMatchASCIITests {
    /// The characters the texts are made of: the queries' letters in both
    /// cases, word and non-word ASCII, both line breaks and a lone carriage
    /// return, and what makes a line Foundation's: an accented letter, a
    /// combining accent (which joins the letter before it), the Kelvin sign
    /// (which folds to `k`) and the dotted capital I.
    static let alphabet: [Character] = [
        "a", "b", "k", "A", "B", "K", "_", "1", " ", ".", "\n", "\r\n", "\r", "é", "\u{301}", "\u{212A}", "\u{130}",
        "a", "b", "k",
    ]

    /// Every option the bar has.
    static let allOptions: [FindOptions] = [true, false].flatMap { ignoresCase in
        FindOptions.Placement.allCases.map { FindOptions(ignoresCase: ignoresCase, placement: $0) }
    }

    /// A seeded generator, so a failure names the case that made it.
    struct Random {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func below(_ bound: Int) -> Int { Int(next() % UInt64(max(1, bound))) }
        mutating func text(_ length: Int, from alphabet: [Character]) -> String {
            String((0..<length).map { _ in alphabet[below(alphabet.count)] })
        }
    }

    /// `query`'s matches in `text`'s bytes `bytes` as the bar finds them, and
    /// as Foundation finds them.
    static func both(_ query: String, _ options: FindOptions, in text: String, bytes: Range<Int>? = nil)
        -> (found: [Range<Int>], foundation: [Range<Int>])
    {
        let bytes = bytes ?? 0..<text.utf8.count
        return (
            FindMatchSet.search(query, options: options, in: text, bytes: bytes),
            FindMatchSet.foundationSearch(query, options: options, in: text, bytes: bytes)
        )
    }

    @Test(
        "Random texts and queries: the matches are Foundation's, under every option",
        arguments: ["a", "ab", "K", "aa", "a b", "b_1", "k."])
    func randomTextsMatchFoundation(query: String) {
        var random = Random(state: UInt64(query.utf8.reduce(0) { $0 &* 31 &+ Int($1) }))
        var wrong: [String] = []
        for round in 0..<400 {
            let text = random.text(1 + random.below(60), from: Self.alphabet)
            for options in Self.allOptions {
                let (found, foundation) = Self.both(query, options, in: text)
                if found != foundation {
                    wrong.append("round \(round) \(options): \(text.debugDescription): \(found), Foundation \(foundation)")
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(3))")
    }

    @Test(
        "Random texts all of ASCII, searched whole: the matches are Foundation's, under every option",
        arguments: ["a", "ab", "K", "aa", "a b", "b_1", "k.", ".", "1"])
    func asciiTextsMatchFoundation(query: String) {
        let ascii: [Character] = ["a", "b", "k", "A", "B", "K", "_", "1", " ", ".", "\n", "\r\n", "\r", "a", "b", "k"]
        var random = Random(state: UInt64(query.utf8.reduce(7) { $0 &* 31 &+ Int($1) }))
        var wrong: [String] = []
        for round in 0..<400 {
            let text = random.text(1 + random.below(80), from: ascii)
            for options in Self.allOptions {
                let (found, foundation) = Self.both(query, options, in: text)
                if found != foundation {
                    wrong.append("round \(round) \(options): \(text.debugDescription): \(found), Foundation \(foundation)")
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(3))")
    }

    @Test("A region of whole lines, as an edit's lines are searched again, finds what Foundation finds there")
    func linesOfATextMatchFoundation() {
        var random = Random(state: 42)
        var wrong: [String] = []
        for round in 0..<300 {
            let text = random.text(1 + random.below(60), from: Self.alphabet)
            // The region: from one line's start to another line's end, the
            // breaks included, as `carried(through:to:)` asks.
            let starts = [0] + text.utf8.indices.filter { text.utf8[$0] == 0x0A }.map {
                text.utf8.distance(from: text.utf8.startIndex, to: $0) + 1
            }
            let first = random.below(starts.count)
            let last = first + random.below(starts.count - first)
            let bytes = starts[first]..<(last + 1 < starts.count ? starts[last + 1] : text.utf8.count)
            for options in Self.allOptions {
                let (found, foundation) = Self.both("ab", options, in: text, bytes: bytes)
                if found != foundation {
                    wrong.append("round \(round) \(options) \(bytes): \(text.debugDescription): \(found), Foundation \(foundation)")
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(3))")
    }

    @Test("A character that folds to an ASCII letter, or joins one, is matched as Foundation matches it")
    func foldingAndJoiningCharacters() {
        let ignoring = FindOptions(ignoresCase: true, placement: .contains)
        // The Kelvin sign folds to `k`: found beside the ASCII one.
        let kelvin = Self.both("k", ignoring, in: "k \u{212A}\nk")
        #expect(kelvin.found == kelvin.foundation)
        #expect(kelvin.found.count == 3)
        // An accent after `e` makes one character of them, which is not `e`.
        let accented = Self.both("e", ignoring, in: "e\u{301} e\nxe")
        #expect(accented.found == accented.foundation)
        #expect(accented.found == [4..<5, 7..<8])
    }

    @Test("A carriage return before a line feed is one character with it: a match beside the pair is still found")
    func carriageReturnLineFeed() {
        let options = FindOptions(ignoresCase: true, placement: .fullWord)
        let pair = Self.both("ab", options, in: "ab\r\nAB\rab")
        #expect(pair.found == pair.foundation)
        #expect(pair.found == [0..<2, 4..<6, 7..<9] as [Range<Int>])
    }
}
