//  🖥️ TUI — A Terminal UI framework for Swift
//  TableRowInsetNumberTests.swift
//
//  A row's inset reads the SGR sequences a line opens with. Kept text
//  (`.textKeepsEscapeSequences()`) can open with a parameter of any length,
//  and one of nineteen digits or more overflowed the sum.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUITables

@Suite("A table row's inset reads any SGR number")
struct TableRowInsetNumberTests {
    private func effect(_ sequence: String) -> Bool? {
        TableRowInset.backgroundEffect(of: Array(sequence.utf8))
    }

    @Test("A parameter too long to be a number leaves the background alone")
    func hugeParameter() {
        #expect(effect("\u{1B}[99999999999999999999m") == nil)
        #expect(effect("\u{1B}[99999999999999999999999999999999999999999m") == nil)
        // And the parameters beside it still say what they say.
        #expect(effect("\u{1B}[99999999999999999999;41m") == true)
        #expect(effect("\u{1B}[41;99999999999999999999m") == true)
    }

    @Test("The codes it knows read as they did")
    func knownCodes() {
        #expect(effect("\u{1B}[m") == false)
        #expect(effect("\u{1B}[0m") == false)
        #expect(effect("\u{1B}[;41m") == true)
        #expect(effect("\u{1B}[49m") == false)
        #expect(effect("\u{1B}[41m") == true)
        #expect(effect("\u{1B}[104m") == true)
        #expect(effect("\u{1B}[48;5;200m") == true)
        #expect(effect("\u{1B}[48:2::1:2:3m") == true)
        #expect(effect("\u{1B}[38;5;41m") == nil)
        #expect(effect("\u{1B}[1;x;31m") == nil)
    }
}
