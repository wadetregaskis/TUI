//  🖥️ TUI — A Terminal UI framework for Swift
//  LineSeparatorSanitizingTests.swift
//
//  U+2028 and U+2029 are line breaks: a line feed in a view's words, and a
//  space in a row that reaches the terminal with one still in it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("Line and paragraph separators")
struct LineSeparatorSanitizingTests {
    @Test("A view's words have each as a line feed", arguments: ["\u{2028}", "\u{2029}"])
    func separatorBecomesALineFeed(separator: String) {
        for lead in 0..<20 {
            let before = String(repeating: "a", count: lead)
            let text = before + separator + "b"
            #expect(text.mayHoldTerminalControls, "\(lead) bytes in")
            #expect(text.sanitizedForTerminal == before + "\nb", "\(lead) bytes in")
        }
        #expect("\u{1B}[31m\(separator)x".sanitizedForTerminal == "\nx")
        #expect("a\u{1B}[\(separator)x".sanitizedForTerminal == "a\nx")
        #expect("a\u{009B}\(separator)x".sanitizedForTerminal == "a\nx")
    }

    @Test("A row has each as a space", arguments: ["\u{2028}", "\u{2029}"])
    func separatorBecomesASpaceInARow(separator: String) {
        #expect("a\(separator)b".sanitizedForTerminalRow() == "a b")
        #expect("\u{1B}[31ma\(separator)\u{1B}[0m".sanitizedForTerminalRow() == "\u{1B}[31ma \u{1B}[0m")
        #expect("\(separator)".sanitizedForTerminalRow() == " ")
    }

    @Test("Their neighbours in a row stay as they are")
    func neighboursStayInARow() {
        let kept = "a\u{2027}b\u{202A}c—…─"
        #expect(kept.sanitizedForTerminalRow() == kept)
    }
}
