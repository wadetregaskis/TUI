//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyEventRepeatedEscapeTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("KeyEvent repeated ESC runs")
struct KeyEventRepeatedEscapeTests {
    private let esc: UInt8 = 0x1B

    @Test("Three or more leading ESC bytes never decode as one key chord")
    func repeatedEscapesReturnNil() {
        #expect(KeyEvent.parse([esc, esc, esc]) == nil)
        #expect(KeyEvent.parse([esc, esc, esc] + Array("[A".utf8)) == nil)
        #expect(KeyEvent.parse([UInt8](repeating: esc, count: 50_000) + Array("[A".utf8)) == nil)
    }
}
