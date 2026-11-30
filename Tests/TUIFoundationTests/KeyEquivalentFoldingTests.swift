//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyEquivalentFoldingTests.swift
//
//  A key is folded to lower case, with a Shift for what that took away, by its
//  code when it is ASCII and by the Unicode tables otherwise: both must say
//  what the tables say (REPLAY-EFFECTS).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation

@Suite("KeyEquivalent case folding")
struct KeyEquivalentFoldingTests {

    /// What the Unicode tables say: the folding before ASCII was read by code.
    private func tablesFold(_ character: Character) -> (key: KeyEquivalent, shifted: Bool) {
        guard character.isUppercase else { return (KeyEquivalent(character), false) }
        return (KeyEquivalent(Character(character.lowercased())), true)
    }

    @Test("Every ASCII key, and a few beyond, folds as the Unicode tables fold it")
    func foldsAsTheTables() {
        var characters = (0..<128).map { Character(Unicode.Scalar(UInt8($0))) }
        characters += ["\r\n", "É", "é", "Σ", "ß", "Ǆ", "\u{F700}", "ﬀ", "Ⅻ"]
        for character in characters {
            let folded = KeyEquivalent(character).foldingCase
            let expected = tablesFold(character)
            #expect(folded.key == expected.key && folded.shifted == expected.shifted, "\(character.unicodeScalars.map(\.value))")
        }
    }
}
