//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLineBreaksTests.swift
//
//  A text's line breaks found in its bytes in memory, by `memchr`, are the
//  ones a walk of its bytes one at a time finds: every LF, CRLF and lone CR,
//  the ending the text uses, and whether it uses only that one.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import Testing

@testable import TUIFoundation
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

    /// Lines longer than the eight bytes the scan reads at a time, with what
    /// isn't ASCII at every place in them: more than one scalar a character,
    /// and a mark on its own at a line's start, among it.
    @Test("They do wherever the characters that aren't ASCII are", arguments: ["—", "é", "e\u{301}", "\u{301}", "👩‍👩‍👧", "🇫🇷"])
    func characterStartsPastASCII(piece: String) {
        for ending in ["\n", "\r\n", "\r"] {
            for place in 0...20 {
                let line = String(repeating: "x", count: place) + piece + String(repeating: "y", count: 20 - place)
                let plain = "a line of nothing but ASCII"
                let lines = [plain, line, "", plain, line, line, plain, piece]
                let layout = EditorLayout(text: lines.joined(separator: ending))
                var expected: [Int] = []
                var next = 0
                for line in lines {
                    expected.append(next)
                    next += line.count + 1
                }
                #expect(layout.characterStarts == expected, "\(piece) at \(place)")
            }
        }
    }

    /// The other lines are counted by their bytes: a document with a dash in
    /// it was made whole, line by line, to lay it out.
    @Test("Only the lines that aren't ASCII are made")
    func onlyTheLinesPastASCIIAreMade() {
        let lines = (0..<500).map { $0 == 90 || $0 == 400 ? "a dash — here" : "a line of words, \($0)" }
        let made = Mutex(0)
        EditorLines.$madeReporter.withValue(TaskLocalReporter { made.withLock { $0 += 1 } }) {
            _ = EditorLayout(text: lines.joined(separator: "\n"))
        }
        #expect(made.withLock { $0 } == 2)
    }

    /// The scan reads 32 bytes at a time, then eight, then one.
    @Test("A byte that isn't ASCII is found wherever it is")
    func firstNonASCII() {
        for length in 0...70 {
            let plain = String(repeating: "x", count: length)
            #expect(TextBytes.isASCII(plain))
            for place in 0..<length {
                let text = String(repeating: "x", count: place) + "é" + String(repeating: "y", count: length - place)
                #expect(!TextBytes.isASCII(text), "\(place) of \(length)")
                #expect(TextBytes.isASCII(text, bytes: 0..<place))
                #expect(!TextBytes.isASCII(text, bytes: 0..<(place + 1)))
                #expect(TextBytes.isASCII(text, bytes: (place + 2)..<text.utf8.count))
                let bytes = Array(text.utf8)
                bytes.withUnsafeBytes { #expect(unsafe TextBytes.firstNonASCII(in: $0, from: 0) == place) }
            }
        }
    }
}
