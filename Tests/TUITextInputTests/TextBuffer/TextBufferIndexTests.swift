//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBufferIndexTests.swift
//
//  A `TextBuffer`'s indices as its doc comments promise them: always between
//  two scalars (an offset inside one rounded down to its start), kept by a
//  change after them, lines found both ways with every kind of break, and
//  one past the end refused.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@_spi(TextBuffer) @testable import TUITextInput

@Suite("TextBuffer: indices and lines")
struct TextBufferIndexTests {
    @Test("An offset inside a scalar is rounded down to the scalar's start")
    func roundedDown() {
        let buffer = TextBuffer("a€🎉e\u{301}")
        // a: 0; €: 1..<4; 🎉: 4..<8; e: 8; the accent: 9..<11.
        let expected = [0, 1, 1, 1, 4, 4, 4, 4, 8, 9, 9, 11]
        for (offset, start) in expected.enumerated() {
            #expect(buffer.utf8Offset(of: buffer.index(atUTF8Offset: offset)) == start, "offset \(offset)")
        }
        // An index of another buffer, inside a scalar of this one.
        let foreign = TextBuffer("abcdefgh").index(atUTF8Offset: 6)
        #expect(buffer[buffer.startIndex..<foreign] == "a€")
        var edited = buffer
        edited.insert(contentsOf: "|", at: foreign)
        #expect(edited.string == "a€|🎉e\u{301}")
    }

    #if !os(WASI)  // An exit test needs a child process: the first of these stopped the program.
        @Test("A closed range ending inside a scalar takes in the whole of it")
        func closedRangeInsideAScalar() async {
            await #expect(processExitsWith: .success) {
                let foreign = TextBuffer("abcde").index(atUTF8Offset: 2)
                for (text, scalar) in [("aé", "é"), ("a😀b", "😀"), ("a€", "€")] {
                    var buffer = TextBuffer(text)
                    precondition(buffer[foreign...foreign] == scalar)
                    precondition(buffer[...foreign] == "a" + scalar)
                    buffer.removeSubrange(foreign...foreign)
                    precondition(!buffer.string.contains(scalar))
                }
            }
        }
    #endif

    @Test("A change leaves the indices before it where they were")
    func keptBeforeAChange() {
        var buffer = TextBuffer(String(repeating: "ünïcödé text\n", count: 2_000))
        let kept = buffer.index(ofLine: 700)
        let prefix = buffer[..<kept]
        buffer.insert(contentsOf: "inserted\r\n", at: buffer.index(ofLine: 1_200))
        buffer.removeSubrange(buffer.index(ofLine: 900)..<buffer.index(ofLine: 1_100))
        #expect(buffer[..<kept] == prefix)
        #expect(buffer.line(containing: kept) == 700)
        #expect(buffer.index(ofLine: 700) == kept)
    }

    @Test("Lines are found both ways with LF, CRLF and lone CR breaks")
    func lineBreakKinds() {
        let buffer = TextBuffer("one\ntwo\r\nthree\rfour\r\n\r\n\nend\r")
        let lines = ["one", "two", "three", "four", "", "", "end", ""]
        #expect(buffer.lineCount == lines.count)
        for (line, text) in lines.enumerated() {
            #expect(buffer[buffer.lineRange(line)] == text, "line \(line)")
            #expect(buffer.line(containing: buffer.index(ofLine: line)) == line, "line \(line)")
        }
        // Between a CR and its LF: still the line before.
        let betweenCRAndLF = buffer.index(atUTF8Offset: 8)
        #expect(buffer.line(containing: betweenCRAndLF) == 1)
        #expect(buffer.line(containing: buffer.endIndex) == lines.count - 1)
    }

    @Test("A CR and its LF stay in one chunk however they are made")
    func carriageReturnLineFeedAcrossAnEdge() throws {
        // A CRLF exactly where the text would be cut into chunks.
        let cut = TextChunk.filledLength
        let text = String(repeating: "x", count: cut - 1) + "\r\n" + String(repeating: "y", count: 5_000)
        var buffer = TextBuffer(text)
        TextBufferChecks.expectSound(buffer)
        #expect(buffer.lineCount == 2)
        // An LF typed at the start of a chunk whose neighbour ends in a CR.
        let edges = TextBufferDifferentialTests.chunkEdges(buffer)
        let edge = try #require(edges.dropFirst().first)
        buffer.replaceSubrange(buffer.index(atUTF8Offset: edge - 1)..<buffer.index(atUTF8Offset: edge), with: "\r")
        buffer.insert(contentsOf: "\n", at: buffer.index(atUTF8Offset: edge))
        TextBufferChecks.expectSound(buffer)
        #expect(buffer.lineCount == 3)
        // The bytes between a CR and an LF removed, joining them.
        var joined = TextBuffer(String(repeating: "a", count: 4_000) + "\r" + String(repeating: "-", count: 3_000) + "\nz")
        let crEnd = 4_001
        joined.removeSubrange(joined.index(atUTF8Offset: crEnd)..<joined.index(atUTF8Offset: crEnd + 3_000))
        TextBufferChecks.expectSound(joined)
        #expect(joined.lineCount == 2 && joined[joined.lineRange(1)] == "z")
    }

    @Test("Grapheme clusters cut by chunks' edges read back whole")
    func graphemesAcrossEdges() {
        // Flags and joined families, longer together than any chunk.
        let text = String(repeating: "🇦🇺👩‍👩‍👧e\u{301}\u{302}", count: 700)
        let buffer = TextBuffer(text)
        #expect(buffer.chunks.count { _ in true } > 1)
        #expect(buffer.string == text)
        #expect(buffer.chunks.joined() == text)
        // Each chunk ends between scalars: its scalars are the text's.
        #expect(buffer.chunks.flatMap(\.unicodeScalars) == Array(text.unicodeScalars))
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        @Test("An offset or a line past the end stops the program")
        func pastTheEnd() async {
            await #expect(processExitsWith: .failure) {
                _ = TextBuffer("abc").index(atUTF8Offset: 4)
            }
            await #expect(processExitsWith: .failure) {
                _ = TextBuffer("abc").index(ofLine: 1)
            }
            await #expect(processExitsWith: .failure) {
                let long = TextBuffer("abcdef")
                _ = TextBuffer("abc").line(containing: long.endIndex)
            }
        }
    #endif
}
