//  🖥️ TUI — A Terminal UI framework for Swift
//  BufferFind.swift
//
//  The find bar's search of a `TextBuffer`, a chunk's lines at a time, in the
//  chunk: what it finds is what the search of a `String` of the same text
//  finds (`FindMatchSet+ASCII.swift`, `FindMatches`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// A search of a ``TextBuffer`` for a query, for the matches a search of the
/// same text as one `String` finds (``FindMatchSet/search(_:options:in:bytes:)``).
///
/// A query with no line break in it is searched for a line at a time, in the
/// chunk the line lies in; a line that lies across chunks is copied out. One
/// with a line break is searched for in runs of lines copied out, each with
/// as many lines after it as a match could reach into.
struct BufferFind {
    let query: String
    let options: FindOptions
    let buffer: TextBuffer
    /// The query's bytes, where a line's bytes can be searched for them
    /// (``FindMatchSet/ASCIIQuery``).
    private let ascii: FindMatchSet.ASCIIQuery?
    /// The most line breaks of the text a match can take in: how many bytes
    /// of the query are a line feed or a carriage return.
    let lineBreaks: Int

    init(_ query: String, options: FindOptions, in buffer: TextBuffer) {
        self.query = query
        self.options = options
        self.buffer = buffer
        ascii = FindMatchSet.ASCIIQuery(searchingFor: query, options: options)
        lineBreaks = query.utf8.count { $0 == TextBytes.lineFeed || $0 == TextBytes.carriageReturn }
    }

    /// The matches of the query that start from `start` on and before `end`:
    /// `end` a line's start or the text's end, and `start` a line's start, or
    /// where a match of a query with a line break ended.
    ///
    /// - Returns: The matches, and where the search goes on: `end`, or the
    ///   end of the last match, where it reaches past it.
    func matches(from start: Int, to end: Int) -> (found: [Range<Int>], next: Int) {
        var found: [Range<Int>] = []
        guard start < end, !query.isEmpty else { return (found, max(start, end)) }
        if lineBreaks > 0 {
            let next = searchRuns(from: start, to: end, into: &found)
            return (found, next)
        }
        searchLines(start..<end, into: &found)
        return (found, end)
    }

    // MARK: - A query of one line

    /// Appends to `found` the matches in the whole lines `lines`.
    private func searchLines(_ lines: Range<Int>, into found: inout [Range<Int>]) {
        // What the chunks before hold of a line that ends in a chunk after.
        var carried = CarriedLine()
        var cursor = SummedTree<TextChunk>.LeafCursor(root: buffer.tree.root, at: lines.lowerBound)
        while let (chunk, chunkStart) = cursor.next(), chunkStart < lines.upperBound {
            unsafe chunk.withBytes { (bytes: UnsafeRawBufferPointer) in
                let isASCII = chunk.summary.nonASCII == 0
                var lower = max(lines.lowerBound - chunkStart, 0)
                let upper = min(lines.upperBound - chunkStart, bytes.count)
                if !carried.bytes.isEmpty {
                    let end = unsafe TextBytes.end(ofBreak: 1, in: bytes) ?? bytes.count + 1
                    unsafe carried.append(bytes[..<min(end, upper)], isASCII: isASCII)
                    guard end <= upper else { return }
                    search(&carried, into: &found)
                    lower = end
                }
                // The lines' own end ends a line, whether or not a break does.
                let isEnd = chunkStart + upper == lines.upperBound
                let end = isEnd ? upper : unsafe TextBytes.lastLineStart(in: lower..<upper, of: bytes)
                if isASCII, let ascii {
                    unsafe FindMatchSet.appendASCIIMatches(
                        of: ascii, placement: options.placement, in: bytes.assumingMemoryBound(to: UInt8.self),
                        line: lower..<end, offset: chunkStart, to: &found)
                } else {
                    search(chunk.string, bytes: lower..<end, startingAt: chunkStart, into: &found)
                }
                if end < upper {
                    carried.start = chunkStart + end
                    unsafe carried.append(bytes[end..<upper], isASCII: isASCII)
                }
            }
        }
        search(&carried, into: &found)
    }

    /// The start of a line that lies across chunks, and where it is.
    private struct CarriedLine {
        var bytes: [UInt8] = []
        var start = 0
        /// Whether the chunks its bytes are of hold nothing but ASCII.
        var isASCII = true

        mutating func append(_ more: Slice<UnsafeRawBufferPointer>, isASCII: Bool) {
            unsafe bytes += UnsafeRawBufferPointer(rebasing: more)
            if !isASCII { self.isASCII = false }
        }
    }

    /// Appends to `found` the matches in `line`, now whole, and empties it.
    private func search(_ line: inout CarriedLine, into found: inout [Range<Int>]) {
        guard !line.bytes.isEmpty else { return }
        if line.isASCII, let ascii {
            line.bytes.withUnsafeBufferPointer { bytes in
                unsafe FindMatchSet.appendASCIIMatches(
                    of: ascii, placement: options.placement, in: bytes, line: 0..<bytes.count, offset: line.start, to: &found)
            }
        } else {
            // Whole scalars of a buffer's own bytes: valid UTF-8.
            // swiftlint:disable:next optional_data_string_conversion
            let text = String(decoding: line.bytes, as: UTF8.self)
            search(text, bytes: 0..<line.bytes.count, startingAt: line.start, into: &found)
        }
        line.bytes.removeAll(keepingCapacity: true)
        line.isASCII = true
    }

    /// Appends to `found` the matches in `text`'s bytes `bytes`, whole lines,
    /// where `text` starts at byte `start` of the buffer. A match's edges as
    /// a word read a line break beside the lines, or nothing: no word's
    /// character either way.
    private func search(_ text: String, bytes: Range<Int>, startingAt start: Int, into found: inout [Range<Int>]) {
        guard !bytes.isEmpty else { return }
        let matches = ascii.flatMap {
            FindMatchSet.asciiSearch(for: $0, query, options: options, in: text, bytes: bytes, isASCII: false)
        } ?? FindMatchSet.foundationSearch(query, options: options, in: text, bytes: bytes)
        for match in matches { found.append((match.lowerBound + start)..<(match.upperBound + start)) }
    }

    // MARK: - A query with a line break

    /// How many bytes of lines are copied out at a time.
    private static let runLength = 1 << 16

    /// Appends to `found` the matches that start from `start` on and before
    /// `end`, a line's start or the text's end; returns `end`, or the last
    /// match's end where it reaches past it.
    private func searchRuns(from start: Int, to end: Int, into found: inout [Range<Int>]) -> Int {
        var next = start
        while next < end {
            let runEnd = min(end, buffer.lineStart(atOrAfter: next + Self.runLength))
            // From the start of the line `next` is in, for the character
            // before it, to a line past the last a match could end in, for
            // the character after it.
            let lower = buffer.lineStart(buffer.line(containing: TextBuffer.Index(next)))
            let last = buffer.line(containing: TextBuffer.Index(runEnd)) + lineBreaks + 1
            let upper = last < buffer.lineCount ? buffer.lineStart(last) : buffer.utf8Count
            let text = buffer[TextBuffer.Index(lower)..<TextBuffer.Index(upper)]
            let bytes = (next - lower)..<(upper - lower)
            next = runEnd
            for match in FindMatchSet.foundationSearch(query, options: options, in: text, bytes: bytes) {
                // One that starts past the run is found again with the next.
                guard match.lowerBound + lower < runEnd else { break }
                found.append((match.lowerBound + lower)..<(match.upperBound + lower))
                next = max(runEnd, match.upperBound + lower)
            }
        }
        return next
    }
}

extension TextBuffer {
    /// The first line's start at or after `offset`, or the text's end where
    /// no line starts there.
    func lineStart(atOrAfter offset: Int) -> Int {
        guard offset > 0, offset < utf8Count else { return min(max(0, offset), utf8Count) }
        let line = line(containing: Index(offset))
        let start = lineStart(line)
        if start == offset { return start }
        return line + 1 < lineCount ? lineStart(line + 1) : utf8Count
    }
}

extension TextBytes {
    /// Where the last line that starts in `range` of `bytes` starts: after its
    /// last line break, or at its start where it has none.
    fileprivate static func lastLineStart(in range: Range<Int>, of bytes: UnsafeRawBufferPointer) -> Int {
        var end = range.upperBound
        while end > range.lowerBound {
            let byte = unsafe bytes[end - 1]
            if byte == lineFeed || byte == carriageReturn { break }
            end -= 1
        }
        return end
    }
}
