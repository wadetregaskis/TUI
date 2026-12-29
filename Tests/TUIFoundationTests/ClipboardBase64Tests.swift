//  🖥️ TUI — A Terminal UI framework for Swift
//  ClipboardBase64Tests.swift
//
//  A copy's base64 is Foundation's, for every length and every kind of text.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation

@Suite("A copy's base64")
struct ClipboardBase64Tests {
    @Test("OSC 52 carries the text's UTF-8 as Foundation's base64 string has it")
    func osc52() {
        let texts =
            (1...70).map { String(repeating: "x", count: $0) }
            + ["é", "日本語\r\n👍🏽", "\u{1B}[31m\u{7}\0", String(repeating: "ß\n", count: 5_000)]
        for text in texts {
            let expected = "\u{1B}]52;c;" + Data(text.utf8).base64EncodedString() + "\u{1B}\\"
            #expect(ClipboardSequence.write(text) == expected, "\(text.utf8.count) bytes")
        }
    }
}
