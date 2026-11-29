//  🖥️ TUI — A Terminal UI framework for Swift
//  String+ASCIISubstring.swift
//
//  Where one string first occurs in another, found over the bytes where that
//  is the same answer: the identity paths and focus IDs the focus system
//  matches against each other.
//
//  Created by Wade Tregaskis
//  License: MIT

/// Where a search over the bytes (``Swift/String/asciiOccurrence(of:)``) found
/// a needle, or that it could not answer.
package enum ASCIIOccurrence: Equatable {
    /// One of the two strings is not plain ASCII: the bytes are not its
    /// characters, and the `Character`-wise search must answer.
    case undecided
    /// The needle does not occur.
    case absent
    /// The needle's first occurrence, which ends before `next`, the byte after
    /// it, or at the end (`nil`).
    case found(next: UInt8?)
}

extension String {
    /// Where `needle` first occurs in `self`, found over the UTF-8 bytes, or
    /// ``ASCIIOccurrence/undecided`` where the bytes cannot say.
    ///
    /// What it is NOT: a general substring search. It answers only where both
    /// strings are ASCII without a carriage return, because there each byte is
    /// a `Character` of its own and has no other spelling, so the first byte
    /// match is the first match of `contains(_:)` and `range(of:)`, which
    /// compare characters by canonical equivalence (`"é"` matches `"e\u{301}"`).
    /// A carriage return is the one ASCII byte that is not a character alone:
    /// before a line feed the two are one `Character`, which neither half
    /// matches.
    ///
    /// Why: `focusID.contains(stackPath)` asked of every pulled child a column
    /// drew, a 1,000-section stack's walk in from its edge, built a substring
    /// searcher for each (`SubstringSearcher.State.init`), 7.2% of
    /// `SectionLoopCrossingTests.endStaysTheEnd`; the paths and focus IDs it
    /// compares are type names, indices and keys, ASCII but for a key of
    /// non-ASCII data.
    package func asciiOccurrence(of needle: String) -> ASCIIOccurrence {
        let answer = utf8.withContiguousStorageIfAvailable { haystack in
            needle.utf8.withContiguousStorageIfAvailable { needle in
                unsafe Self.asciiOccurrence(of: needle, in: haystack)
            }
        }
        return answer.flatMap { $0 } ?? .undecided
    }

    private static func asciiOccurrence(
        of needle: UnsafeBufferPointer<UInt8>, in haystack: UnsafeBufferPointer<UInt8>
    ) -> ASCIIOccurrence {
        let carriageReturn = UInt8(ascii: "\r")
        func isPlain(_ byte: UInt8) -> Bool { byte < 0x80 && byte != carriageReturn }
        guard unsafe needle.allSatisfy(isPlain), unsafe haystack.allSatisfy(isPlain) else { return .undecided }
        // An empty needle is the searches' own to answer: they do not agree.
        guard !needle.isEmpty else { return .undecided }
        guard needle.count <= haystack.count else { return .absent }
        let first = unsafe needle[0]
        var start = 0
        let last = haystack.count - needle.count
        while start <= last {
            if unsafe haystack[start] == first {
                var matched = 1
                while matched < needle.count, unsafe haystack[start + matched] == needle[matched] { matched += 1 }
                if matched == needle.count {
                    let end = start + needle.count
                    return .found(next: end < haystack.count ? unsafe haystack[end] : nil)
                }
            }
            start += 1
        }
        return .absent
    }

    /// Whether `needle` occurs in `self`: ``asciiOccurrence(of:)`` where it
    /// can say, the standard library's `contains(_:)` where it cannot (this
    /// file imports no Foundation, whose `contains(_:)` would answer instead).
    package func containsPath(_ needle: String) -> Bool {
        switch asciiOccurrence(of: needle) {
        case .found: true
        case .absent: false
        case .undecided: contains(needle)
        }
    }
}
