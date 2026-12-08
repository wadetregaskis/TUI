//  🖥️ TUI — A Terminal UI framework for Swift
//  EscapeDuringExchangeTests.swift
//
//  A key typed while a startup exchange waits for the terminal's answers is
//  read by the exchange, and handed to the input parser once the exchange
//  ends, together with everything else it read. The pause after an Escape,
//  which is all that tells the Escape key from the Option prefix of the next
//  key, was lost on the way: Escape and, half a second later, Control-Q were
//  handed over side by side and read as one chord, Option-Control-Q, so the
//  app never quit. The exchange now keeps the pause.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIFoundation

@MainActor
@Suite("A key typed during a startup exchange")
struct EscapeDuringExchangeTests {
    /// The terminal's side: what each read brings, and when it arrives.
    private final class Script {
        var reads: [(bytes: [UInt8], atMilliseconds: UInt64)] = []
        var now: UInt64 = 0
    }

    private static let esc: [UInt8] = [0x1B]
    private static let fence = Array("\u{1B}[0n".utf8)

    /// A terminal whose reads come from `script`, each at its instant; a wait
    /// with nothing staged runs out, as an exchange's does at its deadline.
    private func makeTerminal(_ script: Script) -> Terminal {
        let terminal = Terminal()
        unsafe terminal.readSource = { buffer in
            guard !script.reads.isEmpty else { return 0 }
            let read = script.reads.removeFirst()
            script.now = max(script.now, read.atMilliseconds * 1_000_000)
            for (index, byte) in read.bytes.enumerated() { unsafe buffer[index] = byte }
            return read.bytes.count
        }
        terminal.nowNanos = { script.now }
        terminal.exchangeTransport = .init(
            send: { _ in },
            waitForInput: { _ in
                guard script.reads.isEmpty else { return true }
                script.now += 100_000_000
                return false
            })
        return terminal
    }

    /// Runs one fenced exchange as a startup query does, and hands back what
    /// was not a reply.
    private func exchange(_ terminal: Terminal) {
        let collected = terminal.fencedExchange(
            request: "\u{1B}[5n", timeout: 5, sawFence: TerminalQueryReplies.sawStatusFence)
        terminal.handBackUnconsumed(
            from: collected, isReply: { _ in false }, isFence: TerminalQueryReplies.isStatusFence)
    }

    /// Every event the parser gives once the exchanges are over, read as the
    /// run loop reads: again every 25 ms while it holds something.
    private func events(_ terminal: Terminal, _ script: Script) -> [TerminalInput] {
        var events: [TerminalInput] = []
        for _ in 0..<40 {
            while let event = terminal.readEvent() { events.append(event) }
            guard terminal.hasPendingInput else { break }
            script.now += 25_000_000
        }
        return events
    }

    private static let escape = TerminalInput.key(KeyEvent(key: .escape))
    private static let controlQ = TerminalInput.key(KeyEvent(key: .character("q"), ctrl: true))

    @Test(
        "Escape, and a key half a second later, in one exchange, are two keys",
        arguments: [
            (UInt8(0x11), KeyEvent(key: .character("q"), ctrl: true)),
            (UInt8(0x03), KeyEvent(key: .character("c"), ctrl: true)),
            (UInt8(0x1C), KeyEvent(key: .character("\\"), ctrl: true)),
            (UInt8(0x09), KeyEvent(key: .tab)),
            (UInt8(ascii: "a"), KeyEvent(key: .character("a"))),
        ])
    func escapeThenKey(byte: UInt8, key: KeyEvent) {
        let script = Script()
        script.reads = [(Self.esc, 0), ([byte], 600), (Self.fence, 700)]
        let terminal = makeTerminal(script)
        exchange(terminal)
        #expect(events(terminal, script) == [Self.escape, .key(key)])
    }

    @Test("Escape at the end of one exchange, and Control-Q in the next, are two keys")
    func escapeAcrossExchanges() {
        let script = Script()
        script.reads = [(Self.esc, 0)]
        let terminal = makeTerminal(script)
        exchange(terminal)
        script.reads = [([0x11], 600), (Self.fence, 700)]
        exchange(terminal)
        #expect(events(terminal, script) == [Self.escape, Self.controlQ])
    }

    @Test("Escape just before the terminal's answer, and Control-Q after the exchange, are two keys")
    func escapeBeforeTheFence() {
        let script = Script()
        script.reads = [(Self.esc, 0), (Self.fence, 2)]
        let terminal = makeTerminal(script)
        exchange(terminal)
        script.reads = [([0x11], 600)]
        #expect(events(terminal, script) == [Self.escape, Self.controlQ])
    }

    @Test("Escape behind the fence, and Control-Q half a second later, are two keys")
    func escapeBehindTheFence() {
        let script = Script()
        script.reads = [(Self.fence + Self.esc, 0), ([0x11], 600)]
        let terminal = makeTerminal(script)
        exchange(terminal)
        #expect(events(terminal, script) == [Self.escape, Self.controlQ])
    }

    @Test("Escape, and an arrow split across reads half a second later, are Escape and the arrow")
    func escapeThenSplitArrow() {
        let script = Script()
        script.reads = [(Self.esc, 0), (Self.esc, 600), (Array("[A".utf8), 610), (Self.fence, 700)]
        let terminal = makeTerminal(script)
        exchange(terminal)
        #expect(events(terminal, script) == [Self.escape, .key(KeyEvent(key: .up))])
    }

    @Test("An arrow split across reads just after its ESC is still the arrow")
    func splitArrow() {
        let script = Script()
        script.reads = [(Self.esc, 0), (Array("[A".utf8), 10), (Self.fence, 20)]
        let terminal = makeTerminal(script)
        exchange(terminal)
        #expect(events(terminal, script) == [.key(KeyEvent(key: .up))])
    }

    @Test("An Option chord, its ESC and key a moment apart or in one read, is still the chord")
    func optionChord() {
        let script = Script()
        script.reads = [(Self.esc, 0), (Array("a".utf8), 10), (Self.esc + Array("b".utf8), 300), (Self.fence, 400)]
        let terminal = makeTerminal(script)
        exchange(terminal)
        #expect(
            events(terminal, script) == [
                .key(KeyEvent(key: .character("a"), alt: true)), .key(KeyEvent(key: .character("b"), alt: true)),
            ])
    }
}
