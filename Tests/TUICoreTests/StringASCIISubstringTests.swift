//  🖥️ TUI — A Terminal UI framework for Swift
//  StringASCIISubstringTests.swift
//
//  `String.asciiOccurrence(of:)` answers only where the bytes are the
//  characters, and there answers as the `Character`-wise searches do.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("String.asciiOccurrence(of:): the byte search where the bytes are the characters")
struct StringASCIISubstringTests {
    @Test("Plain ASCII: the first occurrence and the byte after it, or absent")
    func plainASCII() {
        #expect("button-Root/VStack.1/Text".asciiOccurrence(of: "Root/VStack.1") == .found(next: UInt8(ascii: "/")))
        #expect("button-Root/VStack.1".asciiOccurrence(of: "Root/VStack.1") == .found(next: nil))
        #expect("a#7#70".asciiOccurrence(of: "#7") == .found(next: UInt8(ascii: "#")))
        #expect("Root/VStack.1".asciiOccurrence(of: "Root/VStack.2") == .absent)
        #expect("Root".asciiOccurrence(of: "Root/VStack") == .absent)
        #expect("aab".asciiOccurrence(of: "ab") == .found(next: nil))
    }

    @Test("Not plain ASCII, or an empty needle: the Character-wise search decides")
    func undecided() {
        // `"e\u{301}"` is one `Character`, which `"e"` does not match, though
        // its first byte does.
        #expect("Row[e\u{301}]".asciiOccurrence(of: "e") == .undecided)
        #expect("Row[é]".asciiOccurrence(of: "Row") == .undecided)
        #expect("Row".asciiOccurrence(of: "é") == .undecided)
        // A carriage return before a line feed is one `Character` with it.
        #expect("a\r\nb".asciiOccurrence(of: "\r") == .undecided)
        #expect("abc".asciiOccurrence(of: "") == .undecided)
    }

    @Test("containsPath agrees with contains(_:) on every kind of string")
    func containsPathAgrees() {
        let haystacks = ["button-Root/VStack.1/Text", "Row[e\u{301}]", "Row[é]", "a\r\nb", "", "abc"]
        let needles = ["Root/VStack.1", "e", "é", "Row[", "\r", "\n", "b", "abcd", ""]
        for haystack in haystacks {
            for needle in needles {
                #expect(haystack.containsPath(needle) == haystack.contains(needle), "\(haystack) / \(needle)")
            }
        }
    }
}
