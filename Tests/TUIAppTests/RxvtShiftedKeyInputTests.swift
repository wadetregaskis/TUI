//  🖥️ TUI — A Terminal UI framework for Swift
//  RxvtShiftedKeyInputTests.swift
//
//  rxvt's shifted editing keys end in `$`, which is no final byte: the key
//  typed after one must still arrive.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore

/// The bytes are ncurses' terminfo entry `rxvt` (`infocmp -x rxvt`):
/// `kEND=\E[8$`, `kHOM=\E[7$`, `kDC=\E[3$`, `kIC=\E[2$`, `kPRV=\E[5$`,
/// `kNXT=\E[6$`, `kf21=\E[23$`, `kf22=\E[24$`. No rxvt was run here.
@MainActor
@Suite("rxvt's shifted editing keys, which end in a dollar sign")
struct RxvtShiftedKeyInputTests {
    private final class ByteBox { var bytes: [UInt8] = [] }

    private func makeTerminal() -> (Terminal, ([UInt8]) -> Void) {
        let terminal = Terminal()
        terminal.readsAtThePollsPace()
        let box = ByteBox()
        unsafe terminal.readSource = { buffer in
            guard !box.bytes.isEmpty else { return 0 }
            let count = min(box.bytes.count, buffer.count)
            for index in 0..<count { unsafe buffer[index] = box.bytes[index] }
            box.bytes.removeFirst(count)
            return count
        }
        return (terminal, { box.bytes.append(contentsOf: $0) })
    }

    /// Every event `terminal` produces in `pumps` calls, nils dropped.
    private func events(_ terminal: Terminal, pumps: Int = 12) -> [TerminalInput] {
        (0..<pumps).compactMap { _ in terminal.readEvent() }
    }

    private static let shiftEnd = Array("\u{1B}[8$".utf8)

    @Test("A letter typed straight after Shift-End arrives, behind the key")
    func letterBehindItArrives() {
        let (terminal, stage) = makeTerminal()
        stage(Self.shiftEnd + Array("x".utf8))
        #expect(events(terminal) == [.key(KeyEvent(key: .end, shift: true)), .key(KeyEvent(character: "x"))])
    }

    @Test("And in the read after it, before any wait has run out")
    func letterInTheNextReadArrives() {
        let (terminal, stage) = makeTerminal()
        stage(Self.shiftEnd)
        #expect(terminal.readEvent() == .key(KeyEvent(key: .end, shift: true)), "at once, not held for a final byte")
        stage(Array("x".utf8))
        #expect(terminal.readEvent() == .key(KeyEvent(character: "x")))
    }

    @Test("Digits and Return typed after it are not held and dropped with it")
    func digitsAndReturnArrive() {
        let (terminal, stage) = makeTerminal()
        stage(Self.shiftEnd + Array("42\r".utf8))
        #expect(
            events(terminal) == [
                .key(KeyEvent(key: .end, shift: true)), .key(KeyEvent(character: "4")),
                .key(KeyEvent(character: "2")), .key(KeyEvent(key: .enter)),
            ])
    }

    @Test("The key split across reads, its dollar sign last, is still the key")
    func splitBeforeTheDollarSign() {
        let (terminal, stage) = makeTerminal()
        stage(Array("\u{1B}[2".utf8))
        #expect(terminal.readEvent() == nil)
        stage(Array("4$y".utf8))
        #expect(events(terminal) == [.key(KeyEvent(key: .f12, shift: true)), .key(KeyEvent(character: "y"))])
    }

    /// DECRPM, `CSI ? Ps ; Pm $ y`, and its ANSI-mode form without the `?`: each
    /// has a `$` before its final byte, and neither is digits alone before it.
    @Test(
        "A mode report, which has a dollar sign too, is still taken whole: its y is not typed",
        arguments: ["\u{1B}[?2026;2$y", "\u{1B}[4;1$y", "\u{1B}[?2048;0$y"])
    func modeReportIsTakenWhole(report: String) {
        let (terminal, stage) = makeTerminal()
        stage(Array(report.utf8) + Array("a".utf8))
        #expect(events(terminal) == [.key(KeyEvent(character: "a"))])
    }

    @Test("A dollar sign with no number before it ends nothing")
    func bareDollarSignIsNoKey() {
        let (terminal, stage) = makeTerminal()
        stage(Array("\u{1B}[$x".utf8) + Array("b".utf8))
        #expect(events(terminal) == [.key(KeyEvent(character: "b"))], "CSI $ x is one sequence no key spells")
    }
}
