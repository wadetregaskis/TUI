//  🖥️ TUI — A Terminal UI framework for Swift
//  MetaStringIntroducerTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITestSupport

/// A meta-sending terminal sends Option-_ as `ESC _` — byte for byte the
/// introducer of an APC reply, which the parser swallows until its
/// terminator. Redo is bound to Option-_ for the terminals with no better
/// redo key, so an `ESC _` that nothing ever follows has to be the chord.
@MainActor
@Suite("Option chords on a string introducer")
struct MetaStringIntroducerTests {

    /// A terminal reading whatever is staged, one read per stage.
    private func makeTerminal() -> (Terminal, ([UInt8]) -> Void) {
        let terminal = Terminal()
        terminal.readsAtThePollsPace()
        let box = Box()
        unsafe terminal.readSource = { buffer in
            guard !box.bytes.isEmpty else { return 0 }
            let count = min(box.bytes.count, buffer.count)
            for index in 0..<count { unsafe buffer[index] = box.bytes[index] }
            box.bytes.removeFirst(count)
            return count
        }
        return (terminal, { box.bytes.append(contentsOf: $0) })
    }

    private final class Box { var bytes: [UInt8] = [] }

    /// Every event `pumps` reads produce, nils dropped.
    private func events(_ terminal: Terminal, pumps: Int = 12) -> [TerminalInput] {
        (0..<pumps).compactMap { _ in terminal.readEvent() }
    }

    @Test("ESC _ with nothing behind it is Option-_, after the dead-sequence wait")
    func lonelyIntroducerIsTheChord() {
        let (terminal, stage) = makeTerminal()
        stage([0x1B, 0x5F])
        #expect(events(terminal) == [.key(KeyEvent(key: .character("_"), alt: true))] as [TerminalInput])
    }

    @Test("Each string introducer alone is its Option chord", arguments: Array("]P^X_".utf8))
    func everyIntroducer(byte: UInt8) {
        let (terminal, stage) = makeTerminal()
        stage([0x1B, byte])
        let character = Character(Unicode.Scalar(byte))
        #expect(events(terminal) == [.key(KeyEvent(key: .character(character), alt: true, shift: character.isUppercase))])
    }

    @Test("A string introducer pressed twice quickly decodes as two chords", arguments: Array("]P^X_".utf8))
    func twiceQuickly(byte: UInt8) {
        let (terminal, stage) = makeTerminal()
        stage([0x1B, byte, 0x1B, byte])
        let character = Character(Unicode.Scalar(byte))
        let chord = TerminalInput.key(KeyEvent(key: .character(character), alt: true, shift: character.isUppercase))
        #expect(events(terminal) == [chord, chord])
    }

    @Test("A cut-short reply with a body is swallowed ahead of a second chord")
    func cutShortReplyWithBodySwallowed() {
        let (terminal, stage) = makeTerminal()
        stage(Array("\u{1B}_Gi=1;OK\u{1B}_".utf8))
        #expect(events(terminal) == [.key(KeyEvent(key: .character("_"), alt: true))])
    }

    @Test("A reply that arrives whole is still swallowed")
    func wholeReplySwallowed() {
        let (terminal, stage) = makeTerminal()
        stage(Array("\u{1B}_Gi=1;OK\u{1B}\\x".utf8))
        #expect(events(terminal) == [.key(KeyEvent(character: "x"))] as [TerminalInput])
    }

    @Test("A reply whose tail comes on a later read is still swallowed")
    func splitReplySwallowed() {
        let (terminal, stage) = makeTerminal()
        stage([0x1B, 0x5F])
        _ = terminal.readEvent()
        stage(Array("Gi=1;OK\u{1B}\\x".utf8))
        #expect(events(terminal) == [.key(KeyEvent(character: "x"))])
    }
}
