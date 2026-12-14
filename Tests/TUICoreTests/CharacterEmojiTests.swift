//  🖥️ TUI — A Terminal UI framework for Swift
//  CharacterEmojiTests.swift
//
//  Which characters are emoji, against which are claimed two cells for being
//  one: the two answers must agree.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("Which characters are emoji")
struct CharacterEmojiTests {

    @Test(
        "An emoji presentation is an emoji, whatever its base",
        arguments: [
            "\u{1F389}", "\u{2139}\u{FE0F}", "\u{00A9}\u{FE0F}", "1\u{FE0F}\u{20E3}", "\u{261D}\u{1F3FD}",
            // A keycap base asking for emoji presentation, with no U+20E3:
            // two cells (the VS-16 rule), and drawn from the emoji font on
            // iTerm2 and Warp, in its own colours (`vs16_colour_card.py`).
            "1\u{FE0F}", "0\u{FE0F}", "#\u{FE0F}", "*\u{FE0F}",
        ] as [Character])
    func emoji(character: Character) {
        #expect(character.isEmojiPresented, "\(character.unicodeScalars.map(\.value))")
        #expect(character.drawsInItsOwnColours)
        #expect(character.terminalWidth == 2)
    }

    @Test(
        "Text is not, selector or no selector",
        arguments: [
            "1", "#", "A", "\u{00A9}", "\u{2122}",
            "A\u{FE0F}",  // no emoji form, so the selector asks for nothing
            "1\u{FE0E}",  // text presentation asked for
            "\u{00E9}\u{FE0F}",
        ] as [Character])
    func text(character: Character) {
        #expect(!character.isEmojiPresented, "\(character.unicodeScalars.map(\.value))")
        #expect(character.terminalWidth == 1)
    }

    /// The emoji rule and the width rule are written separately; across every
    /// character a row is likely to hold with a selector after it, an emoji
    /// presentation must be exactly what the selector widens.
    @Test("Every one-cell base with U+FE0F is an emoji exactly when the selector widens it")
    func emojiIsWhatTheSelectorWidens() {
        let bases = Array(0x21...0x7E) + Array(0xA0...0x2BFF)
        for value in bases {
            guard let scalar = Unicode.Scalar(value), Character(scalar).terminalWidth == 1 else { continue }
            var text = String(Character(scalar))
            text.unicodeScalars.append("\u{FE0F}")
            guard text.count == 1, let character = text.first else { continue }
            #expect(
                character.isEmojiPresented == (character.terminalWidth == 2),
                "U+\(String(value, radix: 16, uppercase: true))")
        }
    }
}
