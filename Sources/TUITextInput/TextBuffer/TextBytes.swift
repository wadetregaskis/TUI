//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBytes.swift
//
//  What a `TextBuffer`'s chunks count of their bytes, eight at a time: line
//  breaks (an LF, a CRLF, a lone CR) and bytes that aren't ASCII. And the
//  rules a chunk is cut by: between scalars, never between a CR and an LF.
//
//  Created by Wade Tregaskis
//  License: MIT

/// The counts a ``TextBuffer`` keeps of each chunk and each subtree.
struct TextSummary: SummedTreeSummary {
    /// UTF-8 bytes: the tree's base measure.
    var bytes = 0
    /// Line breaks: each LF, each CRLF and each lone CR, counted once.
    var lineBreaks = 0
    /// Line feeds, a CRLF's among them.
    var lineFeeds = 0
    /// Carriage returns, a CRLF's among them.
    var carriageReturns = 0
    /// Bytes that aren't ASCII: none means one byte a character.
    var nonASCII = 0

    static let zero = Self()

    var length: Int { bytes }

    /// The breaks of each kind: every break is an LF of its own, a CR of its
    /// own, or both.
    var breakKinds: (lf: Int, cr: Int, crlf: Int) {
        (lineBreaks - carriageReturns, lineBreaks - lineFeeds, lineFeeds + carriageReturns - lineBreaks)
    }

    static func + (lhs: Self, rhs: Self) -> Self {
        var sum = lhs
        sum += rhs
        return sum
    }

    static func - (lhs: Self, rhs: Self) -> Self {
        Self(
            bytes: lhs.bytes - rhs.bytes, lineBreaks: lhs.lineBreaks - rhs.lineBreaks,
            lineFeeds: lhs.lineFeeds - rhs.lineFeeds, carriageReturns: lhs.carriageReturns - rhs.carriageReturns,
            nonASCII: lhs.nonASCII - rhs.nonASCII)
    }

    static func += (lhs: inout Self, rhs: Self) {
        lhs.bytes += rhs.bytes
        lhs.lineBreaks += rhs.lineBreaks
        lhs.lineFeeds += rhs.lineFeeds
        lhs.carriageReturns += rhs.carriageReturns
        lhs.nonASCII += rhs.nonASCII
    }
}

/// Counting and cutting UTF-8 bytes.
enum TextBytes {
    /// A line feed.
    static let lineFeed: UInt8 = 0x0A
    /// A carriage return.
    static let carriageReturn: UInt8 = 0x0D

    /// Each byte of a word repeated: `0x01` in every byte.
    private static let everyByte: UInt64 = 0x0101_0101_0101_0101
    /// The low seven bits of every byte.
    private static let lowSeven: UInt64 = 0x7F7F_7F7F_7F7F_7F7F
    /// The high bit of every byte.
    private static let highBits: UInt64 = 0x8080_8080_8080_8080

    /// The high bit of each byte of `word` that is `byte`, and no other bit:
    /// exact, with no false positive from a neighbour's borrow.
    @inline(__always)
    private static func marks(of byte: UInt8, in word: UInt64) -> UInt64 {
        let difference = word ^ (everyByte &* UInt64(byte))
        // A byte's high bit is set here when any of its bits is: its low
        // seven added to 0x7F carry into bit 7, which never carries further.
        return ~(((difference & lowSeven) &+ lowSeven) | difference | lowSeven)
    }

    /// The counts of `bytes`, a CR at their end taken for a lone one.
    static func summary(of bytes: UnsafeRawBufferPointer) -> TextSummary {
        let count = bytes.count
        var lineFeeds = 0
        var carriageReturns = 0
        var pairs = 0
        var nonASCII = 0
        // The high bit set when the byte before this word is a CR.
        var crBefore: UInt64 = 0
        var offset = 0
        while offset + 8 <= count {
            let word = UInt64(littleEndian: unsafe bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
            let lineFeedMarks = marks(of: lineFeed, in: word)
            let carriageReturnMarks = marks(of: carriageReturn, in: word)
            nonASCII += (word & highBits).nonzeroBitCount
            lineFeeds += lineFeedMarks.nonzeroBitCount
            carriageReturns += carriageReturnMarks.nonzeroBitCount
            // An LF whose byte before is a CR: one break, not two. Little
            // endian, so the byte before is the next lower eight bits.
            pairs += (lineFeedMarks & ((carriageReturnMarks << 8) | crBefore)).nonzeroBitCount
            crBefore = carriageReturnMarks >> 56
            offset += 8
        }
        var previousIsCR = crBefore != 0
        while offset < count {
            let byte = unsafe bytes[offset]
            if byte >= 0x80 { nonASCII += 1 }
            if byte == lineFeed {
                lineFeeds += 1
                if previousIsCR { pairs += 1 }
            } else if byte == carriageReturn {
                carriageReturns += 1
            }
            previousIsCR = byte == carriageReturn
            offset += 1
        }
        return TextSummary(
            bytes: count, lineBreaks: lineFeeds + carriageReturns - pairs, lineFeeds: lineFeeds,
            carriageReturns: carriageReturns, nonASCII: nonASCII)
    }

    /// The offset of the first byte of `bytes`, at `start` or after it, that
    /// isn't ASCII: their count where there is none.
    static func firstNonASCII(in bytes: UnsafeRawBufferPointer, from start: Int) -> Int {
        var offset = start
        func word(at offset: Int) -> UInt64 {
            UInt64(littleEndian: unsafe bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
        }
        // Four words at a time while there is nothing in them to find.
        while offset + 32 <= bytes.count {
            let words = word(at: offset) | word(at: offset + 8) | word(at: offset + 16) | word(at: offset + 24)
            guard words & highBits == 0 else { break }
            offset += 32
        }
        while offset + 8 <= bytes.count {
            let high = word(at: offset) & highBits
            if high != 0 { return offset + high.trailingZeroBitCount / 8 }
            offset += 8
        }
        while offset < bytes.count, unsafe bytes[offset] < 0x80 { offset += 1 }
        return offset
    }

    /// Whether `text` is all ASCII, or the bytes `range` of it are.
    ///
    /// Its bytes are read. Its UTF-16 being as long as its UTF-8 says the same,
    /// and at once of a native string that is ASCII; but of one that isn't,
    /// Swift counts the UTF-16 by indexing the whole text, which was three
    /// quarters of an editor's first frame on 100 MB with one dash in it.
    static func isASCII(_ text: String, bytes range: Range<Int>? = nil) -> Bool {
        text.utf8.withContiguousStorageIfAvailable { bytes in
            let asked = unsafe UnsafeRawBufferPointer(UnsafeBufferPointer(rebasing: bytes[range ?? 0..<bytes.count]))
            return unsafe firstNonASCII(in: asked, from: 0) == asked.count
        } ?? (text.utf16.count == text.utf8.count)
    }

    /// The offset just after the `nth` line break of `bytes` (from 1), where
    /// the next line starts, or `nil` where they have fewer.
    static func end(ofBreak nth: Int, in bytes: UnsafeRawBufferPointer) -> Int? {
        let count = bytes.count
        var remaining = nth
        var crBefore: UInt64 = 0
        var offset = 0
        // Whole words skipped by their counts. A CR at a word's end is
        // counted there, its LF in the next word not at all, so the count
        // reaching `remaining` may be that CR's: the bytes below settle it.
        while offset + 8 <= count {
            let word = UInt64(littleEndian: unsafe bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
            let lineFeedMarks = marks(of: lineFeed, in: word)
            let carriageReturnMarks = marks(of: carriageReturn, in: word)
            let pairs = lineFeedMarks & ((carriageReturnMarks << 8) | crBefore)
            let breaks = lineFeedMarks.nonzeroBitCount + carriageReturnMarks.nonzeroBitCount - pairs.nonzeroBitCount
            if breaks >= remaining { break }
            remaining -= breaks
            crBefore = carriageReturnMarks >> 56
            offset += 8
        }
        // An LF after a CR the words above counted is that CR's break.
        if crBefore != 0, offset < count, unsafe bytes[offset] == lineFeed { offset += 1 }
        while offset < count {
            let byte = unsafe bytes[offset]
            let isBreakEnd = unsafe byte == lineFeed
                || (byte == carriageReturn && !(offset + 1 < count && bytes[offset + 1] == lineFeed))
            offset += 1
            if isBreakEnd {
                remaining -= 1
                if remaining == 0 { return offset }
            }
        }
        return nil
    }

    /// The line breaks that end before `offset` in `bytes`: a CR just
    /// before it whose LF is just after it is not one yet.
    static func lineBreaks(before offset: Int, in bytes: UnsafeRawBufferPointer) -> Int {
        let prefix = unsafe UnsafeRawBufferPointer(rebasing: bytes[0..<offset])
        var breaks = unsafe summary(of: prefix).lineBreaks
        if unsafe offset > 0 && offset < bytes.count && bytes[offset - 1] == carriageReturn && bytes[offset] == lineFeed {
            breaks -= 1
        }
        return breaks
    }

    /// Whether a chunk may end at `offset` in `bytes`: at a scalar's start
    /// (or the end), and not between a CR and its LF.
    static func isCut(_ offset: Int, in bytes: UnsafeRawBufferPointer) -> Bool {
        guard offset > 0, offset < bytes.count else { return true }
        let byte = unsafe bytes[offset]
        return unsafe byte & 0xC0 != 0x80 && !(byte == lineFeed && bytes[offset - 1] == carriageReturn)
    }

    /// The nearest place at or before `offset` that a chunk may end at.
    static func cut(atOrBefore offset: Int, in bytes: UnsafeRawBufferPointer) -> Int {
        var cut = offset
        while cut > 0, unsafe !isCut(cut, in: bytes) { cut -= 1 }
        return cut
    }
}
