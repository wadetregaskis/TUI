//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBufferCharactersTests.swift
//
//  The characters read about a place in a `TextBuffer` are the whole text's,
//  and few, however long the line; and an app's write of a buffer is rounded
//  to the characters a `String`'s is.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@_spi(TextBuffer) @testable import TUITextInput

@Suite("TextBuffer: the characters about a place")
struct TextBufferCharactersTests {
    /// Scalars that join those beside them in every way there is: marks,
    /// joiners, skin tones, flags, a conjunct's parts, Hangul's, a prepended
    /// sign, a spacing mark, line breaks and controls, and what never joins.
    static let scalars: [String] = [
        "a", "b", " ", "1", "é", "日", "\u{301}", "\u{308}", "\u{200D}", "\u{FE0F}", "👩", "❤", "\u{1F3FD}", "🇦", "🇺", "🇯",
        "\u{915}", "\u{94D}", "\u{937}", "\u{93F}", "\u{1100}", "\u{1161}", "\u{11A8}", "\u{AC00}", "\u{600}", "\u{E33}",
        "\n", "\r", "\r\n", "\u{1B}", "\u{2028}", "\u{200B}",
    ]

    /// A text of `count` of them, in runs of one now and then.
    static func text(_ random: inout SplitMix64, _ count: Int) -> String {
        (0..<count).map { _ in
            let scalar = scalars.randomElement(using: &random)!
            return Int.random(in: 0..<20, using: &random) == 0 ? String(repeating: scalar, count: 90) : scalar
        }.joined()
    }

    @Test("They start and end on the text's own characters' edges, about any byte", arguments: UInt64(1)...6)
    func edgesAreTheTexts(seed: UInt64) {
        var random = SplitMix64(seed: seed)
        let text = Self.text(&random, 400)
        let buffer = TextBuffer(text)
        var edges = Set([text.utf8.count])
        for index in text.indices { edges.insert(text.utf8.distance(from: text.startIndex, to: index)) }
        for offset in 0..<text.utf8.count {
            let (characters, start) = buffer.characters(around: offset)
            let end = start + characters.utf8.count
            #expect(start <= offset && offset < end, "about \(offset): \(start)..<\(end)")
            var place = start
            for character in characters {
                if !edges.contains(place) { Issue.record("about \(offset): \(place) is inside a character") }
                place += String(character).utf8.count
            }
            #expect(edges.contains(end), "about \(offset): \(end) is inside a character")
            let within = edges.count { $0 >= start && $0 < end }
            #expect(characters.count == within, "about \(offset)")
        }
    }

    @Test("They are few in a line of a megabyte, of ASCII and not, and found at the first look", arguments: ["plain words ", "日本語のテキスト", "é"])
    func fewInALongLine(word: String) {
        let line = String(repeating: word, count: (1 << 20) / word.utf8.count)
        let buffer = TextBuffer(line)
        for offset in [0, 1, 500_000, 500_001, 500_002, buffer.utf8Count - 1] {
            #expect(buffer.characters(around: offset).text.utf8.count < 32, "about \(offset)")
            #expect(buffer.characters(around: offset, within: 32) != nil, "about \(offset)")
        }
    }

    @Test("An app's edit of a buffer is rounded to the characters a String's is", arguments: UInt64(1)...8)
    func appEditsAreTheStrings(seed: UInt64) {
        var random = SplitMix64(seed: seed)
        for round in 0..<60 {
            let old = Self.text(&random, 60)
            let scalars = Array(old.unicodeScalars)
            let lower = Int.random(in: 0...scalars.count, using: &random)
            let upper = min(scalars.count, lower + Int.random(in: 0..<4, using: &random))
            var new = String.UnicodeScalarView()
            new.append(contentsOf: scalars[..<lower])
            new.append(contentsOf: Self.text(&random, Int.random(in: 0..<3, using: &random)).unicodeScalars)
            new.append(contentsOf: scalars[upper...])
            let written = String(new)
            #expect(
                AppTextEdit(from: TextBuffer(old), to: TextBuffer(written)) == AppTextEdit(from: old, to: written),
                "round \(round): \(old.debugDescription) to \(written.debugDescription)")
        }
    }
}
