//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLineBreaksTests.swift
//
//  A text's line breaks found in its bytes in memory, by `memchr`, are the
//  ones a walk of its bytes one at a time finds: every LF, CRLF and lone CR,
//  the ending the text uses, and whether it uses only that one.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUITextInput

@Suite("Editor layout: a text's line breaks")
struct EditorLineBreaksTests {
    /// Texts of letters, LFs, CRs and CRLFs in every order, from a seed.
    static func texts(seed: UInt64) -> [String] {
        var state = seed
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        let pieces = ["a", "bc", "\n", "\r", "\r\n", "é", " "]
        return (0..<300).map { _ in (0..<next(12)).map { _ in pieces[next(pieces.count)] }.joined() }
    }

    @Test("Found in memory, the breaks are the walk's")
    func memoryMatchesTheWalk() {
        let special = ["", "\r", "\n", "\r\n", "a\r", "\r\r\n", "\n\r", "a\r\nb\rc\nd", "\r\n\r\n"]
        for text in special + Self.texts(seed: 1) {
            let found = EditorLayout.lineBreaks(in: text)
            // Any sequence of bytes is walked a byte at a time.
            let walked = EditorLayout.lineBreaks(inBytes: text.utf8)
            #expect(found.starts == walked.starts, "\(text.debugDescription)")
            #expect(found.ending == walked.ending, "\(text.debugDescription)")
            #expect(found.isUniform == walked.isUniform, "\(text.debugDescription)")
        }
    }

    @Test("A layout's lines start where their characters, counted, put them")
    func characterStartsAreTheLinesCounts() {
        let special = ["", "\r\n", "plain\nascii\nlines", "crlf\r\nlines\r\nhere", "cr\rlines", "mixed\r\nand\nlf"]
        for text in special + Self.texts(seed: 2) {
            let layout = EditorLayout(text: text)
            var expected: [Int] = []
            var next = 0
            for line in layout.lines {
                expected.append(next)
                next += line.count + 1
            }
            #expect(layout.characterStarts == expected, "\(text.debugDescription)")
        }
    }
}
