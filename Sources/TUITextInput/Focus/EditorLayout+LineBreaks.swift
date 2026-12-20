//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLayout+LineBreaks.swift
//
//  A text's line breaks, and its lines, found in its bytes: the breaks a
//  byte at a time, or by `memchr` where the bytes lie in memory, and each
//  line's string made from its bytes by offset.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension EditorLayout {
    /// The text's line breaks: where each line starts, in bytes; the ending
    /// the text uses — CRLF if it has one, else a lone CR if it has one, else
    /// LF — and whether it uses no other.
    ///
    /// A byte at a time: a line break is a grapheme of its own (Unicode's
    /// rules GB4 and GB5 break after and before every CR and LF), so its bytes
    /// are where its character is.
    static func lineBreaks(in text: String) -> (starts: [Int], ending: String, isUniform: Bool) {
        text.utf8.withContiguousStorageIfAvailable { unsafe lineBreaks(inBuffer: $0) } ?? lineBreaks(inBytes: text.utf8)
    }

    /// ``lineBreaks(in:)`` of `bytes`, which start at byte `base` of a text:
    /// the starts are the text's, the first of them `base`.
    static func lineBreaks(
        inBytes bytes: some Sequence<UInt8>, startingAt base: Int = 0
    ) -> (starts: [Int], ending: String, isUniform: Bool) {
        var starts = [base]
        var kinds = (lf: false, crlf: false, cr: false)
        // A CR seen, which the byte after it says is a CRLF's or a lone one.
        var afterCR = false
        var offset = base
        for byte in bytes {
            if afterCR {
                afterCR = false
                if byte == 0x0A {
                    kinds.crlf = true
                    starts.append(offset + 1)
                    offset += 1
                    continue
                }
                kinds.cr = true
                starts.append(offset)
            }
            if byte == 0x0D {
                afterCR = true
            } else if byte == 0x0A {
                kinds.lf = true
                starts.append(offset + 1)
            }
            offset += 1
        }
        if afterCR {
            kinds.cr = true
            starts.append(offset)
        }
        let ending = kinds.crlf ? "\r\n" : kinds.cr ? "\r" : "\n"
        let seen = [kinds.lf, kinds.crlf, kinds.cr].filter { $0 }.count
        return (starts, ending, seen <= 1)
    }

    /// `text`'s lines, each its bytes from one of `starts` — where
    /// ``lineBreaks(in:)`` found each line starts — to the break after it.
    static func lines(of text: String, startingAt starts: [Int]) -> [TextCharacters] {
        // Bridged text read as UTF-8 once, so the offsets below are O(1).
        var source = text
        source.makeContiguousUTF8()
        if let lines = source.utf8.withContiguousStorageIfAvailable({ unsafe Self.lines(inBuffer: $0, startingAt: starts) }) {
            return lines
        }
        let utf8 = source.utf8
        var lines: [TextCharacters] = []
        lines.reserveCapacity(starts.count)
        var lower = utf8.startIndex
        for index in starts.indices {
            var length = utf8.count - starts[index]
            if index + 1 < starts.count {
                // Less the break: a CRLF's two bytes, a CR's or an LF's one.
                length = starts[index + 1] - starts[index] - 1
                if length > 0, utf8[utf8.index(lower, offsetBy: length)] == 0x0A,
                    utf8[utf8.index(lower, offsetBy: length - 1)] == 0x0D
                {
                    length -= 1
                }
            }
            let upper = utf8.index(lower, offsetBy: length)
            lines.append(TextCharacters(source[lower..<upper]))
            if index + 1 < starts.count { lower = utf8.index(utf8.startIndex, offsetBy: starts[index + 1]) }
        }
        return lines
    }

    /// ``lineBreaks(in:)`` of bytes in memory: each LF, and
    /// each CR, found by `memchr`, so a long text is searched at the C
    /// library's speed in a debug build too. A byte at a time, 100 MB of text
    /// took 2.7 s there.
    static func lineBreaks(
        inBuffer bytes: UnsafeBufferPointer<UInt8>
    ) -> (starts: [Int], ending: String, isUniform: Bool) {
        var starts = [0]
        var kinds = (lf: false, crlf: false, cr: false)
        guard let first = bytes.baseAddress else { return (starts, "\n", true) }
        let count = bytes.count
        /// The offset of the first `byte` in `range`, or `range`'s end.
        func next(_ byte: UInt8, in range: Range<Int>) -> Int {
            guard !range.isEmpty, let found = unsafe memchr(first + range.lowerBound, Int32(byte), range.count)
            else { return range.upperBound }
            return unsafe UnsafeRawPointer(first).distance(to: UnsafeRawPointer(found))
        }
        // Whether there is a CR at all: most texts have none, and their lines
        // are found by their LFs alone.
        let hasCR = next(0x0D, in: 0..<count) < count
        var lineStart = 0
        while lineStart <= count {
            let lf = next(0x0A, in: lineStart..<count)
            var crSearch = lineStart
            // Each CR before the LF: a CRLF's, or a lone one, which breaks a
            // line of its own.
            while hasCR, crSearch < lf {
                let cr = next(0x0D, in: crSearch..<lf)
                guard cr < lf else { break }
                if cr + 1 == lf, lf < count {
                    kinds.crlf = true
                } else {
                    kinds.cr = true
                    starts.append(cr + 1)
                }
                crSearch = cr + 1
            }
            guard lf < count else { break }
            var isCRLF = false
            if hasCR, lf > 0 { isCRLF = unsafe first[lf - 1] == 0x0D }
            if !isCRLF { kinds.lf = true }
            starts.append(lf + 1)
            lineStart = lf + 1
        }
        let ending = kinds.crlf ? "\r\n" : kinds.cr ? "\r" : "\n"
        let seen = [kinds.lf, kinds.crlf, kinds.cr].filter { $0 }.count
        return (starts, ending, seen <= 1)
    }

    /// The line ending `buffer` uses (CRLF if it has one, else a lone CR if
    /// it has one, else LF) and whether it uses no other, as
    /// ``lineBreaks(in:)`` tells a `String`'s: from its carriage returns
    /// alone, each found by `memchr`, and the tree's count of its breaks. A
    /// chunk never ends between a CR and its LF, so a CR at a chunk's end is
    /// a lone one.
    static func lineBreakKinds(of buffer: TextBuffer) -> (ending: String, isUniform: Bool) {
        var (pairs, lone) = (0, 0)
        for chunk in buffer.chunks {
            var chunk = chunk
            chunk.withUTF8 { bytes in
                guard let base = bytes.baseAddress else { return }
                var offset = 0
                while offset < bytes.count, let found = unsafe memchr(base + offset, 0x0D, bytes.count - offset) {
                    let cr = unsafe UnsafeRawPointer(base).distance(to: UnsafeRawPointer(found))
                    if cr + 1 < bytes.count, unsafe bytes[cr + 1] == 0x0A { pairs += 1 } else { lone += 1 }
                    offset = cr + 1
                }
            }
        }
        // Every other break is an LF of its own.
        let kinds = (lf: buffer.lineCount - 1 - pairs - lone > 0, crlf: pairs > 0, cr: lone > 0)
        let ending = kinds.crlf ? "\r\n" : kinds.cr ? "\r" : "\n"
        return (ending, [kinds.lf, kinds.crlf, kinds.cr].filter { $0 }.count <= 1)
    }

    /// ``lines(of:startingAt:)`` of a text's bytes in memory: each line's
    /// string made from its bytes by offset, where the string's indices,
    /// moved a line at a time, were about half the time 1.95 M lines took to
    /// make in a debug build.
    static func lines(inBuffer bytes: UnsafeBufferPointer<UInt8>, startingAt starts: [Int]) -> [TextCharacters] {
        var lines: [TextCharacters] = []
        lines.reserveCapacity(starts.count)
        var index = 0
        while index < starts.count {
            let lower = starts[index]
            var upper = bytes.count
            if index + 1 < starts.count {
                // Less the break: a CRLF's two bytes, a CR's or an LF's one.
                upper = starts[index + 1] - 1
                if upper > lower, unsafe bytes[upper] == 0x0A, unsafe bytes[upper - 1] == 0x0D { upper -= 1 }
            }
            // Whole lines of a string's own bytes: valid UTF-8.
            // swiftlint:disable:next optional_data_string_conversion
            let line = unsafe String(decoding: UnsafeBufferPointer(rebasing: bytes[lower..<upper]), as: UTF8.self)
            lines.append(TextCharacters(line))
            index += 1
        }
        return lines
    }
}
