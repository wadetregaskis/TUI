//  🖥️ TUI — A Terminal UI framework for Swift
//  EmojiPageTests.swift
//
//  What the Emoji page's filter finds.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("The Emoji page's filter")
struct EmojiPageTests {
    /// The page with `text` typed into its filter.
    private func filtered(by text: String) throws -> TestScreen {
        let app = TestApp(width: 160, height: 100) { EmojiPage() }
        try app.click("page.emoji.filterPrompt")
        app.type(text)
        return app.screen
    }

    /// The letters A to F are hex digits, so these words are numbers too, and
    /// only the emoji of that number was looked for: none.
    @Test("A word spelt in A to F finds the emoji named it", arguments: [("face", "DOG FACE"), ("bee", "HONEYBEE")])
    func hexWords(word: String, name: String) throws {
        let screen = try filtered(by: word)
        #expect(screen.contains(name), "\(screen)")
    }

    @Test("A code point finds its emoji, and it alone", arguments: ["1F600", "1f600", "U+1F600", "0x1F600"])
    func codePoints(typed: String) throws {
        let screen = try filtered(by: typed)
        #expect(screen.contains("GRINNING FACE"), "\(screen)")
        #expect(screen.contains("page.emoji.emojiCount 1 "), "\(screen)")
    }

    @Test("With U+ or 0x a code point is only that, whatever its digits spell", arguments: ["U+FACE", "0xFACE"])
    func prefixedWords(typed: String) throws {
        let screen = try filtered(by: typed)
        #expect(screen.contains("page.emoji.emojiCount 0 "), "\(screen)")
    }

    @Test("A pasted emoji finds itself, its skin tone set aside", arguments: ["👍", "👍🏽"])
    func pasted(emoji: String) throws {
        let screen = try filtered(by: emoji)
        #expect(screen.contains("THUMBS UP SIGN"), "\(screen)")
        #expect(screen.contains("page.emoji.emojiCount 1 "), "\(screen)")
    }
}

#endif
