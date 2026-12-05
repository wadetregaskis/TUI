//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectASCIIAnswerTests.swift
//
//  Type select reads a plain ASCII text's answer off its bytes
//  (`TypeSelectBuffer.asciiAnswer(_:to:count:)`, TYPESELECT-FAST): the answer
//  must be the one folding its characters gives, for every text and prefix,
//  and the bytes must leave alone every text they cannot answer for.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation

@Suite("Type select's ASCII answer")
struct TypeSelectASCIIAnswerTests {
    /// Texts of every kind the rules look at: plain ASCII, marks ahead of the
    /// words, digits, upper case, and characters ASCII bytes are only part of.
    static let texts = [
        "alpha", "Alpha", "ALPHA beta", "#general", "--x", "42 answers", "a", "", " lead", "a b", "[x] done",
        "e\u{301}cole", "cafe\u{301}", "x\u{FE0F}y", "ab\u{FE0F}", "a\r\nb", "\r\nab", "ab\r", "^e\u{301}", "`a",
        "~tilde", "émile", "Ölberg", "日本", "#émile", "#e\u{301}", "-日本", "ab\u{301}c", "A\u{30A}", "Zz", "@@",
        "abc", "abcd", "ab", "b", "#", "#a", "##ab", "a#", "9lives", "_under", "Ab-Cd", "İ", "İs", "ß", "ﬁ", "Σ",
    ]

    /// The prefixes asked of every text: plain, cased, marked and not ASCII.
    static let prefixes = [
        "a", "ab", "abc", "abcd", "b", "e", "é", "#", "#g", "g", "ge", "gen", "4", "42", "x", "xy", "^", "^e", "`",
        "~t", "t", "日", "@", "c", "ca", "caf", "cafe", "9", "_", "_u", "u", "A", "Ab", "ab-", "-", "--", "z", "zz",
        "i", "is", "ss", "fi", "σ", "abcdefgh",
    ]

    @Test("Where the bytes answer, it is the answer folding the characters gives")
    func bytesAgreeWithTheFold() {
        var answered = 0
        for text in Self.texts {
            for typed in Self.prefixes {
                let wanted = TypeSelectBuffer.folded(typed[...])
                let count = wanted.count
                let folded = TypeSelectBuffer.foldedAnswer(text, to: wanted, count: count)
                guard let bytes = TypeSelectBuffer.asciiAnswer(text, to: wanted, count: count) else { continue }
                answered += 1
                #expect(bytes == folded, "\(text.debugDescription) asked \(typed.debugDescription)")
            }
        }
        // Not vacuous: most of the plain texts are answered from their bytes.
        #expect(answered > Self.texts.count * Self.prefixes.count / 3, "\(answered)")
    }

    @Test(
        "A text whose characters ASCII bytes are only part of is left to the fold",
        arguments: ["cafe\u{301}", "x\u{FE0F}y", "a\r\nb", "émile", "#e\u{301}"])
    func partOfACharacterIsLeftToTheFold(text: String) {
        // Asked for the whole text, the bytes read reach the mark, the
        // selector, the line break or the accented letter.
        let whole = TypeSelectBuffer.folded(text[...])
        #expect(TypeSelectBuffer.asciiAnswer(text, to: whole, count: whole.count) == nil)
    }
}
