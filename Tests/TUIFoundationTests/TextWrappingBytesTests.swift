//  🖥️ TUI — A Terminal UI framework for Swift
//  TextWrappingBytesTests.swift
//
//  The wrap by a text's bytes gives the lines the wrap by its characters
//  gives, whatever the text mixes, whole and stopped at a line limit.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Wrapping by bytes")
struct TextWrappingBytesTests {
    /// `text` wrapped a paragraph at a time by the character, as every text
    /// that was not all ASCII once was.
    private func wrappedByCharacter(
        _ text: String, width: Int, lineLimit: Int?
    ) -> (wrapped: TextWrapping.Wrapped, stoppedEarly: Bool) {
        var (lines, widths, brokeAWord) = ([String](), [Int](), false)
        let paragraphs = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }
        for (index, paragraph) in paragraphs.enumerated() {
            if let lineLimit, lines.count >= lineLimit {
                return (.init(lines: lines, widths: widths, brokeAWord: brokeAWord), true)
            }
            let (wrapped, stoppedEarly) = TextWrapping.wrapParagraph(
                paragraph, width: width, lineLimit: lineLimit.map { $0 - lines.count })
            lines += wrapped.lines
            widths += wrapped.widths
            brokeAWord = brokeAWord || wrapped.brokeAWord
            if stoppedEarly { return (.init(lines: lines, widths: widths, brokeAWord: brokeAWord), true) }
            #expect(index < paragraphs.count)
        }
        return (.init(lines: lines, widths: widths, brokeAWord: brokeAWord), false)
    }

    private func expectSame(_ text: String, width: Int, lineLimit: Int?) {
        let bytes = TextWrapping.wrapByBytes(text, width: width, lineLimit: lineLimit)
        let characters = wrappedByCharacter(text, width: width, lineLimit: lineLimit)
        // Byte for byte: `==` of strings takes "é" for "e" and an accent.
        guard bytes.wrapped.lines.map({ Array($0.utf8) }) != characters.wrapped.lines.map({ Array($0.utf8) })
            || bytes.wrapped.widths != characters.wrapped.widths
            || bytes.wrapped.brokeAWord != characters.wrapped.brokeAWord
            || bytes.stoppedEarly != characters.stoppedEarly
        else { return }
        Issue.record(
            "\(text.debugDescription) at \(width), limit \(String(describing: lineLimit)): \(bytes) is not \(characters)")
    }

    /// Words, breaks and characters of every kind the two walks tell apart.
    private static let pieces = [
        "a", "word", "superlongwordwithoutspaces", " ", " ", "   ", "\n", "\r\n", "\r", "",
        "é", "l'été", "naïveté", "—", "“so”", "…", "•", "Ωμέγα", "Привет", "ñandú-ñandú-ñandú", "\u{AD}", "\u{A0}",
        "\u{2AF}\u{2B0}", "\u{36F}", "\u{370}", "\u{482}\u{483}", "\u{200B}", "\u{2028}", "\u{2010}\u{2027}", "\u{205E}\u{205F}",
        "e\u{301}", "\u{301}", "\u{200D}", "\u{FE0F}", "©\u{FE0F}", "‼\u{FE0F}", "\t", "\u{7F}", "\u{85}", "\u{9C}", "\0",
        "\u{1B}[31m", "\u{1B}[0m", "\u{1B}]8;;https://e.com/a b\u{1B}\\", "\u{1B}",
        "日本", "한국어", "👩‍🚀", "🇳🇿", "🇳", "→", "✓", "ก็", "नि", "\u{600}",
    ]

    @Test("Random mixes of every kind of text wrap as they do by the character", arguments: [UInt64(1), 2, 3])
    func randomTexts(seed: UInt64) {
        var rng = SplitMix64(seed: seed)
        for round in 0..<4_000 {
            // Half of them mostly of what the bytes can wrap, so whole paragraphs of it come up.
            let pool = round.isMultiple(of: 2) ? Self.pieces[..<22] : Self.pieces[...]
            let text = (0..<Int.random(in: 0...16, using: &rng)).map { _ in pool.randomElement(using: &rng)! }.joined()
            let width = Int.random(in: 1...24, using: &rng)
            expectSame(text, width: width, lineLimit: nil)
            for limit in [1, 2, 5] { expectSame(text, width: width, lineLimit: limit) }
        }
    }

    @Test("Every pair of pieces, spaced and not")
    func pairs() {
        for first in Self.pieces {
            for second in Self.pieces {
                for text in [first + second, first + " " + second, "  " + first + "\n" + second + " x"] {
                    for width in [1, 3, 8] { expectSame(text, width: width, lineLimit: nil) }
                    expectSame(text, width: 3, lineLimit: 2)
                }
            }
        }
    }

    @Test("What the bytes take for one cell is one, and a character of its own, on every host")
    func oneCellScalars() {
        for value in UInt32(0x80)...0x10FFFF where TextWrapping.isOneCell(value) {
            guard let scalar = Unicode.Scalar(value) else { continue }
            #expect(Character.isStandaloneClusterScalar(value) && scalar.loneTerminalWidth == 1, "U+\(String(value, radix: 16))")
            // Below the glyphs whose width follows the host.
            #expect(value < 0x2190)
        }
    }

    @Test("Only the paragraph that needs it is wrapped by the character")
    func laterParagraphsKeepTheirLines() {
        let text = "The first of them, plain.\nA\ttab here.\nAn “odd” café — and the last."
        let wrapped = TextWrapping.wrapByBytes(text, width: 12, lineLimit: nil).wrapped
        #expect(wrapped.lines == ["The first of", "them, plain.", "A\ttab here.", "An “odd”", "café — and", "the last."])
    }

    @Test("Bounded wrap matches the prefix of the unbounded wrap across edge cases")
    func boundedMatchesUnboundedPrefix() {
        let cases: [(String, Int)] = [
            ("", 1),
            ("", 8),
            ("     indented wider than width", 3),
            ("  indented first line that wraps onto several more lines here", 10),
            ("a\r\r\nb\r\nc", 4),
            ("aaa bbb ccc 日本語", 4),
            ("aa   bb cc dd 日本", 4),
            ("cafe\u{0301} re\u{0301}sume\u{0301} nai\u{0308}ve", 6),
            ("\u{1B}[31mred alert\u{1B}[0m extra words here", 8),
            ("superlongwordwithoutspaces", 1),
            ("superlongwordwithoutspaces", 5),
        ]
        for (text, width) in cases {
            let full = TextWrapping.wrapByBytes(text, width: width, lineLimit: nil).wrapped
            for limit in [1, 2, 4, full.lines.count + 2] {
                let bounded = TextWrapping.wrapByBytes(text, width: width, lineLimit: limit)
                #expect(
                    bounded.wrapped.lines == Array(full.lines.prefix(limit)),
                    "lines mismatch for \(text.debugDescription) width=\(width) limit=\(limit)")
                #expect(
                    bounded.wrapped.widths == Array(full.widths.prefix(limit)),
                    "widths mismatch for \(text.debugDescription) width=\(width) limit=\(limit)")
                #expect(
                    bounded.stoppedEarly == (full.lines.count > limit),
                    "stoppedEarly mismatch for \(text.debugDescription) width=\(width) limit=\(limit)")
            }
        }
    }
}
