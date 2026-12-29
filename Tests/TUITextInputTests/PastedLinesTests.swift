//  🖥️ TUI — A Terminal UI framework for Swift
//  PastedLinesTests.swift
//
//  What a paste puts in a TextEditor, read from its bytes in one pass, held to
//  the walk of its characters it took the place of.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("TextEditor: a paste's lines from its bytes")
struct PastedLinesTests {
    /// The lines as they were found a character at a time: what is kept
    /// (`isInsertable`), every line break an LF, split at the LFs.
    private static func characterWalk(_ string: String) -> [TextCharacters] {
        var normalized = ""
        for character in string where TextEditorHandler.isInsertable(character) {
            normalized.append(character == "\r\n" || character == "\r" ? "\n" : character)
        }
        guard !normalized.isEmpty else { return [] }
        return normalized.split(separator: "\n", omittingEmptySubsequences: false).map { TextCharacters($0) }
    }

    /// Whether the two are the same lines, byte for byte and split into the
    /// same characters: `==` takes "é" and "e" with an acute for one.
    private static func expectSame(_ string: String, _ comment: Comment? = nil) {
        let made = TextEditorHandler.insertedLines(of: string)
        let walked = characterWalk(string)
        #expect(made.count == walked.count, comment)
        #expect(zip(made, walked).allSatisfy { $0.hasSameBytes(as: $1) }, comment)
    }

    nonisolated private static let pieces = [
        "a", "word", " ", "\t", "\n", "\r", "\r\n", "\n", "é", "e\u{301}", "\u{301}", "語", "🇦🇺", "🇦", "👩‍👩‍👧", "\u{200D}",
        "\u{FE0F}", "\0", "\u{1B}", "\u{1B}[31m", "\u{1B}]8;;https://swift.org\u{1B}\\", "\u{7F}", "\u{80}", "\u{85}", "\u{9B}",
        "\u{9F}", "\u{A0}", "\u{BF}", "Â", "\u{AD}", "\u{2028}", "\u{2029}", "\u{0B}", "\u{0C}", "\u{FEFF}", "\u{600}",
    ]

    @Test("Each piece alone, every pair and every scalar to U+0100", arguments: pieces)
    func pairs(first: String) {
        Self.expectSame(first)
        for second in Self.pieces { Self.expectSame(first + second, "\(first.debugDescription) \(second.debugDescription)") }
        for value in UInt32(0)...0x100 {
            let scalar = String(Character(Unicode.Scalar(value)!))
            Self.expectSame(first + scalar + first, "\(first.debugDescription) U+\(String(value, radix: 16))")
        }
    }

    @Test("Random strings of text, breaks, controls, escape sequences and combining marks")
    func randomStrings() {
        var random = SplitMix64(seed: 0xBA57E)
        for round in 0..<3_000 {
            let string = (0..<Int.random(in: 0...30, using: &random)).map { _ in Self.pieces.randomElement(using: &random)! }
                .joined()
            Self.expectSame(string, "round \(round): \(string.debugDescription)")
        }
    }

    @Test("Nothing to insert is no lines; a break alone is two empty ones")
    func edges() {
        #expect(TextEditorHandler.insertedLines(of: "").isEmpty)
        #expect(TextEditorHandler.insertedLines(of: "\0\u{1B}\u{9B}").isEmpty)
        #expect(TextEditorHandler.insertedLines(of: "\0\r\n\u{85}") == [[], []])
    }

    #if canImport(ObjectiveC)
        @Test("A string still an NSString's, whose bytes are not in one run")
        func bridged() {
            let native = String(repeating: "un café\r\n\u{1B}[1mnaïf\r", count: 20)
            let bridged = NSString(string: NSMutableString(string: native)) as String
            #expect(bridged.utf8.withContiguousStorageIfAvailable { _ in true } == nil, "precondition: it is not native")
            Self.expectSame(bridged)
        }
    #endif
}
