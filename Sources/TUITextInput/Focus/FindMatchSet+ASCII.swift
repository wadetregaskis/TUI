//  🖥️ TUI — A Terminal UI framework for Swift
//  FindMatchSet+ASCII.swift
//
//  The find bar's search of the ASCII lines of a text for a query of ASCII
//  characters with no line break, a byte at a time, where Foundation's
//  `range(of:options:range:)` compared a character at a time, folding each:
//  289 ms a key typed into the bar over `session/bigtext-find-query`'s 3.2 MB
//  of JSON (FIND-ASCII). Every other line, and every other query, is searched
//  by Foundation as before, so what is found is what it finds.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension FindMatchSet {
    /// The matches of `query` in the bytes `bytes` of `text` (which start and
    /// end on a character's edge), as ``search(_:options:in:bytes:)`` finds
    /// them, searched a line at a time: each line of ASCII bytes alone by
    /// comparing bytes, any other line by Foundation. `nil` for a query this
    /// cannot search, which Foundation then searches whole.
    ///
    /// What makes the bytes' answer Foundation's, character for character:
    /// - The query is ASCII with no line break, so no match takes in a line
    ///   feed and the lines can be searched apart. A line here ends after its
    ///   line feed, and there is always a character's edge after one, so each
    ///   line starts and ends on an edge, as the search's own start does.
    /// - In a line of ASCII bytes every byte is a character but a carriage
    ///   return before a line feed, which are one. The query holds neither,
    ///   so a match of its bytes never starts or ends inside that pair, and
    ///   its characters are the query's, one to one.
    /// - Ignoring case, an ASCII character is only ever the same as its other
    ///   case's: the characters that fold to an ASCII letter from outside it
    ///   (the Kelvin sign, the dotted capital I) are not ASCII, and a line
    ///   holding one goes to Foundation.
    /// - A match is taken where the last one ends, as Foundation's loop takes
    ///   them (``FindMatches/matches(of:in:options:within:)``), and its edges
    ///   as a word are read from the characters either side by the same test.
    static func asciiSearch(
        _ query: String, options: FindOptions, in text: String, bytes: Range<Int>
    ) -> [Range<Int>]? {
        guard let wanted = ASCIIQuery(searchingFor: query, options: options) else { return nil }
        var text = text
        text.makeContiguousUTF8()
        // A text all of ASCII, as a native string knows from its flags (its
        // UTF-16 as long as its UTF-8), is searched whole, or the run of
        // lines asked for whole (``searchingOn(bytes:)``): no match
        // takes in a line feed, so its lines need no telling apart.
        let isASCII = text.utf16.count == text.utf8.count
        return asciiSearch(for: wanted, query, options: options, in: text, bytes: bytes, isASCII: isASCII)
    }

    /// ``asciiSearch(_:options:in:bytes:)`` for `wanted`, `query`'s bytes, in
    /// `text`, native UTF-8, known to be all of ASCII where `isASCII`: also
    /// what a ``TextBuffer``'s chunks are searched by (``BufferFind``).
    static func asciiSearch(
        for wanted: ASCIIQuery, _ query: String, options: FindOptions, in text: String, bytes: Range<Int>, isASCII: Bool
    ) -> [Range<Int>]? {
        text.utf8.withContiguousStorageIfAvailable { buffer -> [Range<Int>] in
            var matches: [Range<Int>] = []
            if isASCII {
                unsafe Self.appendASCIIMatches(
                    of: wanted, placement: options.placement, in: buffer, line: bytes, to: &matches)
                return matches
            }
            var lineStart = bytes.lowerBound
            while lineStart < bytes.upperBound {
                let (lineEnd, isASCII) = unsafe Self.lineEnd(from: lineStart, before: bytes.upperBound, in: buffer)
                let line = lineStart..<lineEnd
                if isASCII {
                    unsafe Self.appendASCIIMatches(
                        of: wanted, placement: options.placement, in: buffer, line: line, to: &matches)
                } else {
                    matches += Self.foundationSearch(query, options: options, in: text, bytes: line)
                }
                lineStart = lineEnd
            }
            return matches
        }
    }

    /// A query's bytes, and for each the bit a letter's other case differs
    /// by where case is ignored: a byte with that bit set is the query's
    /// exactly when it is that letter in either case, as no other byte sets
    /// to a lower-case letter.
    struct ASCIIQuery {
        let bytes: [UInt8]
        let caseBits: [UInt8]

        init(_ query: String, folding: Bool) {
            caseBits = query.utf8.map { folding && ($0 | 0x20) >= 0x61 && ($0 | 0x20) <= 0x7A ? 0x20 : 0 }
            bytes = zip(query.utf8, caseBits).map { $0 | $1 }
        }

        /// `query`'s bytes under `options`, or `nil` where a line's bytes
        /// can't be searched for it: it is empty, not ASCII, or has a line
        /// break in it.
        init?(searchingFor query: String, options: FindOptions) {
            guard !query.isEmpty, query.utf8.allSatisfy({ $0 < 0x80 }), !query.contains(where: \.isNewline) else {
                return nil
            }
            self.init(query, folding: options.ignoresCase)
        }

        /// Whether `byte` is the query's `index`-th.
        func matches(_ byte: UInt8, at index: Int) -> Bool { byte | caseBits[index] == bytes[index] }
    }

    /// Where the line that starts at `start` ends, after its line feed or at
    /// `end`, and whether all of it is ASCII: eight bytes at a time while
    /// none of them is a line feed or past ASCII.
    private static func lineEnd(
        from start: Int, before end: Int, in buffer: UnsafeBufferPointer<UInt8>
    ) -> (end: Int, isASCII: Bool) {
        var offset = start
        if let base = buffer.baseAddress {
            let raw = unsafe UnsafeRawPointer(base)
            while offset + 8 <= end {
                let word = unsafe raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                // A byte of 0x0A is a byte of zero in `feeds`, which the
                // subtraction borrows through, setting its top bit.
                let feeds = word ^ 0x0A0A_0A0A_0A0A_0A0A
                let zeros = (feeds &- 0x0101_0101_0101_0101) & ~feeds & 0x8080_8080_8080_8080
                guard (word & 0x8080_8080_8080_8080) | zeros == 0 else { break }
                offset += 8
            }
        }
        var isASCII = true
        while offset < end {
            let byte = unsafe buffer[offset]
            offset += 1
            if byte >= 0x80 { isASCII = false } else if byte == 0x0A { break }
        }
        return (offset, isASCII)
    }

    private static func isASCIIWordByte(_ byte: UInt8) -> Bool {
        (byte >= 0x30 && byte <= 0x39)
            || (byte >= 0x41 && byte <= 0x5A)
            || (byte >= 0x61 && byte <= 0x7A)
            || byte == 0x5F
    }

    private static func standsASCII(
        start: Int, end: Int, in buffer: UnsafeBufferPointer<UInt8>, as placement: FindOptions.Placement
    ) -> Bool {
        switch placement {
        case .contains:
            return true
        case .startsWith:
            return start == 0 || !isASCIIWordByte(unsafe buffer[start - 1])
        case .endsWith:
            return end == buffer.count || !isASCIIWordByte(unsafe buffer[end])
        case .fullWord:
            let starts = start == 0 || !isASCIIWordByte(unsafe buffer[start - 1])
            let ends = end == buffer.count || !isASCIIWordByte(unsafe buffer[end])
            return starts && ends
        }
    }

    /// The matches of `wanted` in `buffer`'s bytes `line`, all ASCII, each
    /// starting where the last standing match ends, appended to `matches`,
    /// `offset` bytes on: where `buffer` starts in the text they are of.
    ///
    /// A match can start only at the query's first byte, in either case
    /// where case is ignored, and `memchr` finds the next of each: at the C
    /// library's speed in a debug build too, where a loop over every byte
    /// took 0.7 s of 100 MB of Markdown for each key typed into the bar.
    static func appendASCIIMatches(
        of wanted: ASCIIQuery, placement: FindOptions.Placement, in buffer: UnsafeBufferPointer<UInt8>,
        line: Range<Int>, offset: Int = 0, to matches: inout [Range<Int>]
    ) {
        let length = wanted.bytes.count
        guard line.count >= length, let base = buffer.baseAddress else { return }
        // The query's first byte, folded to lower case where case is
        // ignored, and its upper case: a lower-case letter less its case bit.
        let first = wanted.bytes[0]
        let upper = first & ~wanted.caseBits[0]
        let last = line.upperBound - length
        /// The offset of the first `byte` from `start` to `last`, or one past
        /// `last` where there is none.
        func next(_ byte: UInt8, from start: Int) -> Int {
            guard start <= last, let found = unsafe memchr(base + start, Int32(byte), last + 1 - start) else {
                return last + 1
            }
            return unsafe UnsafeRawPointer(base).distance(to: UnsafeRawPointer(found))
        }
        var nextFirst = next(first, from: line.lowerBound)
        var nextUpper = upper == first ? nextFirst : next(upper, from: line.lowerBound)
        var start = min(nextFirst, nextUpper)
        while start <= last {
            var matched = 1
            while matched < length, unsafe wanted.matches(buffer[start + matched], at: matched) { matched += 1 }
            var resume = start + 1
            if matched == length,
                unsafe Self.standsASCII(start: start, end: start + length, in: buffer, as: placement)
            {
                matches.append((start + offset)..<(start + length + offset))
                resume = start + length
            }
            if nextFirst < resume { nextFirst = next(first, from: resume) }
            if upper == first {
                nextUpper = nextFirst
            } else if nextUpper < resume {
                nextUpper = next(upper, from: resume)
            }
            start = min(nextFirst, nextUpper)
        }
    }
}
