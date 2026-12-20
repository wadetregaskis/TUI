//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLayout+LineBreaks.swift
//
//  A text's line breaks found in its bytes in memory by `memchr`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension EditorLayout {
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
}
