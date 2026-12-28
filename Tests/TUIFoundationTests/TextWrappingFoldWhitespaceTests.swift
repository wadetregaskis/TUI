//  🖥️ TUI — A Terminal UI framework for Swift
//  TextWrappingFoldWhitespaceTests.swift
//
//  `TextWrapping.foldRemainder` must preserve non-breaking spaces, tabs, and
//  CJK ideographic spaces just as `wrapParagraph` preserves them as content.
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("TextWrapping Fold Non-Space Whitespace")
struct TextWrappingFoldWhitespaceTests {
    @Test("Folding keeps leading non-breaking space after a newline")
    func preservesLeadingNBSP() {
        #expect(
            TextWrapping.fit("hello\n\u{00A0}world\nmore", width: 20, maxLines: 2)
                == ["hello", "\u{00A0}world more…"])
    }

    @Test("Folding keeps leading tab after a newline")
    func preservesLeadingTab() {
        #expect(
            TextWrapping.fit("hello\n\tworld\nmore", width: 20, maxLines: 2)
                == ["hello", "\tworld more…"])
    }

    @Test("Folding preserves ideographic space following a soft wrap break")
    func preservesIdeographicSpaceAfterBreak() {
        let lines = TextWrapping.fit("hello \u{3000}world more", width: 7, maxLines: 2)
        #expect(lines.count == 2)
        #expect(lines[1].hasPrefix("\u{3000}"), "expected preserved ideographic space, got \(lines)")
    }

    /// Independent unbounded reference matching the pre-bounded `fit` path.
    private func referenceFit(
        _ text: String, width: Int, maxLines: Int, mode: TruncationMode, atWordBoundary: Bool
    ) -> [String] {
        var lines = TextWrapping.wrap(text, width: width)
        if lines.count > maxLines {
            var kept = Array(lines.prefix(maxLines - 1))
            var cursor = text.startIndex
            for line in kept {
                for ch in line {
                    while cursor < text.endIndex, text[cursor] != ch,
                        text[cursor] == " " || text[cursor].isNewline
                    {
                        cursor = text.index(after: cursor)
                    }
                    guard cursor < text.endIndex, text[cursor] == ch else { continue }
                    cursor = text.index(after: cursor)
                }
            }
            if kept.isEmpty {
                while cursor < text.endIndex, text[cursor].isNewline {
                    cursor = text.index(after: cursor)
                }
            } else {
                var paragraphStart: String.Index?
                while cursor < text.endIndex, text[cursor] == " " || text[cursor].isNewline {
                    if text[cursor].isNewline { paragraphStart = text.index(after: cursor) }
                    cursor = text.index(after: cursor)
                }
                if let paragraphStart, text[paragraphStart..<cursor].allSatisfy({ $0 == " " }) {
                    cursor = paragraphStart
                }
            }
            let remainder = String(text[cursor...]).replacingOccurrences(
                of: "[\r\n]+", with: " ", options: .regularExpression)
            kept.append(
                remainder.truncatedToWidth(
                    width, mode: mode, atWordBoundary: atWordBoundary, forceEllipsis: true))
            lines = kept
        }
        return lines.map { $0.truncatedToWidth(width, mode: mode, atWordBoundary: atWordBoundary) }
    }

    @Test("Bounded tail fit matches unbounded wrap+fold across edge cases and long text")
    func boundedTailFitMatchesReference() {
        let longProse = String(
            repeating: "The quick brown fox jumps over the lazy dog near the river bank. ",
            count: 200)
        let longLog = (0..<120).map { "2026-12-25 [INFO] req=\($0) status=200 path=/v1/items/\($0)" }
            .joined(separator: "\r\n")
        let corpus: [(String, Int)] = [
            ("hello   ", 5),
            ("a\nhello   ", 5),
            ("a\nb\nhello   ", 5),
            ("a\n", 10),
            ("  indented first line that wraps onto several more lines here", 18),
            (String(repeating: "abcdefghij", count: 30), 12),
            ("日本語のテキストを折り返して省略するテスト文字列が長く続きます" + String(repeating: "あいう", count: 40), 14),
            ("mix 日本語 and English words with\r\nmultiple\r\r\nbreaks and trailing content", 16),
            ("cafe\u{0301} re\u{0301}sume\u{0301} nai\u{0308}ve fac\u{0327}ade " + String(repeating: "word ", count: 40), 12),
            ("\u{1B}[31mred alert\u{1B}[0m \u{1B}]8;;https://example.com\u{1B}\\link text\u{1B}]8;;\u{1B}\\ "
                + String(repeating: "extra ", count: 30), 20),
            (longProse, 80),
            (longLog, 80),
        ]
        for (text, width) in corpus {
            for maxLines in [1, 2, 4] {
                for atWordBoundary in [false, true] {
                    for mode in [TruncationMode.tail, .head, .middle] {
                        // Compute cold bounded fit first, then compare with reference.
                        TextWrapping.clearWrapCache()
                        let actual = TextWrapping.fit(
                            text, width: width, maxLines: maxLines, mode: mode, atWordBoundary: atWordBoundary)
                        TextWrapping.clearWrapCache()
                        let expected = referenceFit(
                            text, width: width, maxLines: maxLines, mode: mode, atWordBoundary: atWordBoundary)
                        #expect(
                            actual == expected,
                            "mismatch width=\(width) maxLines=\(maxLines) wb=\(atWordBoundary) mode=\(mode)")
                    }
                }
            }
        }
    }

    @Test("Cold bounded tail fit does not pollute full wrap cache")
    func boundedTailFitDoesNotPolluteWrapCache() {
        let longText = String(repeating: "alpha beta gamma delta epsilon ", count: 60)
        TextWrapping.clearWrapCache()
        let fitted = TextWrapping.fit(longText, width: 40, maxLines: 1, mode: .tail)
        #expect(fitted.count == 1)
        let fullWrap = TextWrapping.wrap(longText, width: 40)
        #expect(fullWrap.count > 20, "expected full wrap after bounded fit, got \(fullWrap.count) lines")
    }

    @Test("maxLines == Int.max falls back to unbounded wrap without overflow")
    func maxLinesIntMaxDoesNotOverflow() {
        TextWrapping.clearWrapCache()
        let lines = TextWrapping.fit("hello world again", width: 6, maxLines: Int.max, mode: .tail)
        #expect(lines == ["hello", "world", "again"])
        let nearMax = TextWrapping.fit("hello world again", width: 6, maxLines: Int.max - 1, mode: .tail)
        #expect(nearMax == ["hello", "world", "again"])
    }

    @Test("ASCII byte wrap matches Character wrap across 2,000 random ASCII inputs", arguments: [UInt64(1), 2])
    func asciiByteWrapMatchesCharacterPath(seed: UInt64) {
        let tokens = [
            "a", "bc", "hello", "world", "superlongwordwithoutspaces", " ", "  ", "   ",
            "\n", "\r\n", "\r", "", "x", "12345",
        ]
        var rng = SplitMix64(seed: seed)
        for _ in 0..<1_000 {
            let count = Int.random(in: 0...14, using: &rng)
            let text = (0..<count).map { _ in tokens.randomElement(using: &rng)! }.joined()
            let width = Int.random(in: 1...24, using: &rng)
            // Appending a non-ASCII NBSP on a separate trailing paragraph forces the
            // Character path while leaving every preceding paragraph identical.
            // Use "\r" when `text` ends with "\r" so "\r" + "\n" does not fuse into "\r\n".
            let sep = text.last == "\r" ? "\r" : "\n"
            let sentinel = text + sep + "\u{00A0}"
            TextWrapping.clearWrapCache()
            let asciiWrapped = TextWrapping.wrapMeasured(text, width: width)
            TextWrapping.clearWrapCache()
            let charWrapped = TextWrapping.wrapMeasured(sentinel, width: width)
            let expectedLines = Array(charWrapped.lines.dropLast())
            let expectedWidths = Array(charWrapped.widths.dropLast())
            #expect(
                asciiWrapped.lines == expectedLines,
                "lines mismatch width=\(width) text=\(text.debugDescription) seed=\(seed)")
            #expect(
                asciiWrapped.widths == expectedWidths,
                "widths mismatch width=\(width) text=\(text.debugDescription) seed=\(seed)")
            #expect(
                asciiWrapped.brokeAWord == charWrapped.brokeAWord,
                "brokeAWord mismatch width=\(width) text=\(text.debugDescription) seed=\(seed)")
        }
    }
}
