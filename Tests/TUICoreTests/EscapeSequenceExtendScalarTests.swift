//  🖥️ TUI — A Terminal UI framework for Swift
//  EscapeSequenceExtendScalarTests.swift
//
//  `String.escapeSequenceEnd(from:)` must scan at the Unicode-scalar level so
//  trailing combining/extend scalars do not fuse with an escape's terminator.
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUICore

@Suite("EscapeSequenceEnd Extend Scalar Boundaries")
struct EscapeSequenceExtendScalarTests {
    @Test("Combining mark after SGR terminator does not split the escape in cursorAdvance")
    func combiningMarkAfterSGRDoesNotSplitEscape() {
        #expect("\u{1B}[31m\u{0301}".cursorAdvance(perCharacter: \.terminalWidth) == 0)
        #expect("\u{1B}[31m\u{0301}a".cursorAdvance(perCharacter: \.terminalWidth) == 1)
    }

    @Test("Combining mark after CUF terminator does not break removingCursorCompensation")
    func combiningMarkAfterCUFRemovedByCompensation() {
        #expect("a\u{1B}[2C\u{0301}".removingCursorCompensation(coveringColumns: 0..<1) == "a\u{0301}")
    }

    @Test("Standalone skin-tone modifier after SGR terminator preserves the full SGR escape")
    func skinToneModifierAfterSGRPreservesEscape() {
        let compensated = "\u{1B}[31m\u{1F3FB}".withTerminalAppCursorCompensation()
        #expect(compensated.utf8.starts(with: "\u{1B}[31m".utf8), "actual bytes: \(Array(compensated.utf8))")
    }
}
