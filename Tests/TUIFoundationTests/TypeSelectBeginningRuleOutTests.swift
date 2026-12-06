//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectBeginningRuleOutTests.swift
//
//  A row read as the beginning of its line answers a prefix that runs past
//  the beginning with no where the beginning's plain characters already
//  differ from it (`TypeSelectQuery.rulesOut(beginning:)`, SEARCH-MENU-PERF),
//  rather than leaving it to the whole line, drawn. Every answer a beginning
//  gives must be the whole text's, and every answer it gave before must stand.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation

@Suite("Type select's beginnings that rule a prefix out")
struct TypeSelectBeginningRuleOutTests {
    /// Whole texts of every kind the rules look at: plain titles and their
    /// details, marks and symbols ahead of the words, digits, upper case,
    /// accents and marks after plain letters, line breaks, selectors.
    static let texts = [
        "willow quantum hollow      sealed", "widget anchor   active", "azure delta", "ancient beacon", "Alphabet soup",
        "alpha", "ab", "abc", "a", "#generalist", "#general chat", "--x-ray", "42 answers", "[x] done list", "  lead",
        "e\u{301}cole", "cafe\u{301} au lait", "a\u{301}bc", "x\u{FE0F}yz", "ab\u{FE0F}c", "a\r\nb", "\r\nabc", "ab\rcd",
        "émile", "Ölberg", "日本語 text", "#émile", "-日本", "İstanbul", "ß ok", "ﬁne", "Σigma", "_under score",
        "Ab-Cd", "zz top", "A\u{30A}ngstrom", "#e\u{301}x", "9lives", "a b c d", "ab\u{301}cd",
    ]

    /// The prefixes typed: each text's own starts and its words' starts, a
    /// letter off each, and long ones that run past every short beginning.
    static func prefixes(of text: String) -> [String] {
        var asked = [
            "a", "ab", "zz", "é", "#", "#g", "g", "x", "4", "abababababababababab", "willow quantum hollow sealed",
            "widget anchor active", "generali", "generalist", "alphab", "alphabet", "ecole", "cafe", "xy", "ancient b",
        ]
        var cut = ""
        for character in text {
            cut.append(character)
            asked.append(cut)
            asked.append(cut + "q")
        }
        if let words = text.firstIndex(where: { $0.isLetter || $0.isNumber }) {
            var cut = ""
            for character in text[words...] {
                cut.append(character)
                asked.append(cut)
                asked.append(cut + "q")
            }
        }
        return asked
    }

    /// Every beginning of `text`: cut at each of its characters, and at each
    /// of its scalars, which can end inside a character.
    static func beginnings(of text: String) -> [String] {
        var cuts: [String] = []
        var cut = ""
        for character in text {
            cut.append(character)
            cuts.append(cut)
        }
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            scalars.append(scalar)
            cuts.append(String(scalars))
        }
        return cuts
    }

    /// ``TypeSelectQuery/answers(beginning:)`` as it was before a beginning
    /// could rule a prefix out: what must still be answered, and answered
    /// alike.
    static func formerAnswer(_ query: TypeSelectQuery, beginning: String) -> Bool? {
        func reaches(_ text: Substring, from start: Substring.Index) -> Bool {
            guard let end = text.index(start, offsetBy: query.count, limitedBy: text.endIndex) else { return false }
            return end < text.endIndex
        }
        guard reaches(beginning[...], from: beginning.startIndex) else { return nil }
        if let first = beginning.first, first.isLetter || first.isNumber { return query.answers(beginning) }
        if let words = beginning.firstIndex(where: { $0.isLetter || $0.isNumber }), reaches(beginning[...], from: words) {
            return query.answers(beginning)
        }
        return TypeSelectBuffer.starts(beginning[...], with: query.wanted, count: query.count) ? true : nil
    }

    @Test("A beginning's answer is the whole text's, and every answer it gave before stands")
    func beginningsAnswerAsTheWholeText() {
        var asked = 0
        var decidedBefore = 0
        var ruledOut = 0
        for text in Self.texts {
            for prefix in Self.prefixes(of: text) {
                let query = TypeSelectQuery(prefix)
                let whole = query.answers(text)
                for beginning in Self.beginnings(of: text) {
                    asked += 1
                    let former = Self.formerAnswer(query, beginning: beginning)
                    let label = "\(text.debugDescription) begun \(beginning.debugDescription), prefix \(prefix.debugDescription)"
                    let decided = query.answers(beginning: beginning)
                    if let former {
                        decidedBefore += 1
                        #expect(decided == former, "\(label): was \(former)")
                    } else if decided != nil {
                        ruledOut += 1
                    }
                    guard let decided else { continue }
                    #expect(decided == whole, "\(label): the whole text says \(whole)")
                }
            }
        }
        // Not vacuous: the beginnings answer many prefixes they left to the
        // whole text before, beside the many they answered already.
        #expect(decidedBefore > asked / 10, "\(decidedBefore) of \(asked)")
        #expect(ruledOut > asked / 20, "\(ruledOut) of \(asked)")
    }

    @Test("A title answers a long prefix no from its first letter; marks, accents and the words rule are respected")
    func namedCases() {
        func answer(_ prefix: String, _ beginning: String) -> Bool? {
            TypeSelectQuery(prefix).answers(beginning: beginning)
        }
        // The Stress case's rows: a title, then a spacer and a detail.
        #expect(answer("abababababababababab", "willow quantum hollow") == false)
        #expect(answer("abababababababababab", "azure delta") == false)
        // A prefix the title could still start: left to the whole text.
        #expect(answer("azure deltaxyz", "azure delta") == nil)
        // Upper case is folded: `Al` does not rule out `alphab`.
        #expect(answer("alphab", "Al") == nil)
        #expect(answer("alphxx", "Alphab") == false)
        // A mark ahead of the words: the start differs, the words may not.
        #expect(answer("generali", "#gen") == nil)
        #expect(answer("gxyzw", "#gen") == false)
        // A plain letter with an accent or a selector after it is not known
        // to be that letter alone.
        #expect(answer("xyz", "e\u{301}") == nil)
        #expect(answer("abcd", "x\u{FE0F}") == nil)
        // A line break's carriage return is part of a character with what
        // follows it.
        #expect(answer("\rq", "\r") == nil)
    }
}
