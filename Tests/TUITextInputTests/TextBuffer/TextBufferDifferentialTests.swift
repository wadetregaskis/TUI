//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBufferDifferentialTests.swift
//
//  A `TextBuffer` edited at random, from a seed, against the same edits made
//  to an array of its bytes: after every edit, the same contents, counts and
//  lines both ways, and a sound tree. The edits are aimed at chunks' edges
//  as often as anywhere: multi-byte scalars and grapheme clusters cut there,
//  a CR and an LF either side, an edge emptied away.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
@testable import TUITestSupport

@_spi(TextBuffer) @testable import TUITextInput

@Suite("TextBuffer: random edits against String")
struct TextBufferDifferentialTests {
    /// Pieces that make the bytes hard: every line break, breaks a CR and an
    /// LF make together, scalars of two to four bytes, a combining mark, a
    /// flag, a joined family, and runs long enough to fill a chunk.
    static let pieces: [String] = [
        "a", "word ", "x", "\n", "\r", "\r\n", "\n\r", "\r\r\n", "é", "€", "🎉", "e\u{301}", "🇦🇺", "👩‍👩‍👧",
        "line of text\n", "line\r\n", String(repeating: "lorem ipsum ", count: 40), String(repeating: "\u{301}", count: 600),
        String(repeating: "日本語", count: 200) + "\r",
    ]

    /// Random pieces, at least `length` bytes of them.
    static func text(_ random: inout SplitMix64, length: Int) -> [UInt8] {
        var bytes: [UInt8] = []
        while bytes.count < length { bytes += Array(pieces.randomElement(using: &random)!.utf8) }
        return bytes
    }

    /// Short pieces mostly; now and then many, to split chunks.
    static func insertion(_ random: inout SplitMix64) -> [UInt8] {
        switch Int.random(in: 0..<10, using: &random) {
        case 0: return []
        case 1: return text(&random, length: Int.random(in: 1...12_000, using: &random))
        default: return Array(pieces.randomElement(using: &random)!.utf8)
        }
    }

    /// `offset` moved down to a scalar's start in `bytes`.
    static func scalarStart(_ offset: Int, in bytes: [UInt8]) -> Int {
        var offset = min(max(offset, 0), bytes.count)
        while !TextBufferChecks.isScalarStart(offset, in: bytes) { offset -= 1 }
        return offset
    }

    /// Where each chunk of `buffer` starts.
    static func chunkEdges(_ buffer: TextBuffer) -> [Int] {
        var edges: [Int] = []
        var offset = 0
        for chunk in buffer.chunks {
            edges.append(offset)
            offset += chunk.utf8.count
        }
        return edges
    }

    /// An edit's place: a chunk's edge or a byte either side of one, a third
    /// of the time; anywhere otherwise.
    static func place(_ random: inout SplitMix64, in buffer: TextBuffer, bytes: [UInt8]) -> Int {
        let edges = chunkEdges(buffer)
        guard Int.random(in: 0..<3, using: &random) == 0, let edge = edges.randomElement(using: &random) else {
            return scalarStart(Int.random(in: 0...bytes.count, using: &random), in: bytes)
        }
        return scalarStart(edge + Int.random(in: -2...2, using: &random), in: bytes)
    }

    @Test(
        "Random edits leave the same text, counts and lines as a String",
        arguments: [(1, 0), (2, 60_000), (3, 60_000), (4, 200_000)] as [(UInt64, Int)])
    func randomEdits(seed: UInt64, startLength: Int) {
        var random = SplitMix64(seed: seed)
        var bytes = Self.text(&random, length: startLength)
        if startLength == 0 { bytes = [] }
        var buffer = TextBuffer(TextBufferChecks.string(bytes))
        var held: [(TextBuffer, [UInt8])] = [(buffer, bytes)]
        for step in 0..<600 {
            let lower = Self.place(&random, in: buffer, bytes: bytes)
            // Short removals mostly; now and then one across chunks; and
            // more than is put back where the text has grown.
            let reach = Int.random(in: 0..<8, using: &random) == 0 || bytes.count > 2 * startLength + 20_000 ? 9_000 : 6
            let upper = Self.scalarStart(lower + Int.random(in: 0...reach, using: &random), in: bytes)
            let inserted = Self.insertion(&random)
            let text = TextBufferChecks.string(inserted)
            let range = buffer.index(atUTF8Offset: lower)..<buffer.index(atUTF8Offset: upper)
            var place = lower
            switch Int.random(in: 0..<6, using: &random) {
            case 0:
                buffer.insert(contentsOf: text, at: range.lowerBound)
                bytes.insert(contentsOf: inserted, at: lower)
            case 1:
                buffer.removeSubrange(range)
                bytes.removeSubrange(lower..<upper)
            case 2:
                place = bytes.count
                buffer.append(contentsOf: text)
                bytes += inserted
            default:
                buffer.replaceSubrange(range, with: text)
                bytes.replaceSubrange(lower..<upper, with: inserted)
            }
            check(buffer, bytes, near: place, step: step, random: &random)
            if step.isMultiple(of: 25) { held.append((buffer, bytes)) }
        }
        for (index, (version, versionBytes)) in held.enumerated() {
            #expect(Array(version.string.utf8) == versionBytes, "held version \(index)")
            TextBufferChecks.expectSound(version, "held version \(index)")
        }
    }

    /// Checks `buffer` against `bytes` after an edit at `place`: lines near
    /// it, at chunks' edges and at random, or every line now and then.
    private func check(_ buffer: TextBuffer, _ bytes: [UInt8], near place: Int, step: Int, random: inout SplitMix64) {
        let starts = TextBufferChecks.lineStarts(bytes)
        let line = starts.lastIndex { $0 <= place } ?? 0
        var lines = Array(line - 2...line + 3) + [0, starts.count - 1]
        var offsets = Array(place - 3...place + 3) + [0, bytes.count]
        for edge in Self.chunkEdges(buffer) { offsets += [edge - 1, edge, edge + 1] }
        for _ in 0..<8 {
            lines.append(Int.random(in: 0..<starts.count, using: &random))
            offsets.append(Int.random(in: 0...bytes.count, using: &random))
        }
        if (step + 1).isMultiple(of: 100) { lines = Array(starts.indices) }
        TextBufferChecks.expect(buffer, holds: bytes, starts: starts, lines: lines, offsets: offsets, "step \(step)")
        // A random range read back, by subscript and by its chunks.
        let lower = Self.scalarStart(Int.random(in: 0...bytes.count, using: &random), in: bytes)
        let upper = Self.scalarStart(Int.random(in: lower...min(bytes.count, lower + 9_000), using: &random), in: bytes)
        let range = buffer.index(atUTF8Offset: lower)..<buffer.index(atUTF8Offset: upper)
        let expected = Array(bytes[lower..<upper])
        #expect(Array(buffer[range].utf8) == expected, "step \(step): bytes \(lower)..<\(upper)")
        #expect(buffer.chunks(in: range).flatMap(\.utf8) == expected, "step \(step): chunks of \(lower)..<\(upper)")
    }
}
