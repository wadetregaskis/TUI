//  🖥️ TUI — A Terminal UI framework for Swift
//  DirectionalControlSanitizingTests.swift
//
//  The explicit directional controls (embeddings, overrides, isolates) are
//  removed from text a program did not write, with its escape sequences: one
//  in a file's name reverses the rest of the row on a terminal that reorders.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("sanitizedForTerminal and the directional controls")
struct DirectionalControlSanitizingTests {
    static let controls: [Unicode.Scalar] =
        (0x202A...0x202E).compactMap(Unicode.Scalar.init) + (0x2066...0x2069).compactMap(Unicode.Scalar.init)

    @Test("An override in a name is removed, and the name's letters stay")
    func overrideIsRemoved() {
        #expect("photo\u{202E}gpj.exe".sanitizedForTerminal == "photogpj.exe")
    }

    @Test("A directional control interrupting a malformed CSI is still removed", arguments: controls)
    func directionalControlAfterMalformedCSI(control: Unicode.Scalar) {
        #expect("photo\u{1B}[\(control)gpj.exe".sanitizedForTerminal == "photogpj.exe")
        #expect("photo\u{009B}\(control)gpj.exe".sanitizedForTerminal == "photogpj.exe")
    }

    /// The gate reads eight bytes at a time: a control is found wherever it
    /// falls in a word, across two, and in the bytes left over.
    @Test("Every one is removed, wherever it falls", arguments: controls)
    func everyControlAtEveryOffset(control: Unicode.Scalar) {
        for lead in 0..<20 {
            let before = String(repeating: "a", count: lead)
            let text = before + String(control) + "z"
            #expect(text.mayHoldTerminalControls, "\(lead) bytes in")
            #expect(text.sanitizedForTerminal == before + "z", "\(lead) bytes in")
        }
    }

    @Test("The marks, and every other character that starts with the same byte, stay")
    func neighboursStay() {
        // LRM, RLM, a zero-width space and joiner, the characters either side
        // of each range, and what text is full of: dashes, an ellipsis, box
        // drawing.
        let kept = "\u{200E}\u{200F}\u{200B}\u{200D}\u{2027}\u{202F}\u{2065}\u{206A}—…─│┌ \u{2060}"
        #expect(kept.sanitizedForTerminal == kept)
        for lead in 0..<9 {
            let text = String(repeating: "a", count: lead) + "—…──────┐"
            #expect(!text.mayHoldTerminalControls, "walked for nothing, \(lead) bytes in")
        }
    }
}
