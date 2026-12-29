//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalExchangeTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITestSupport

/// The startup exchanges, run end to end against a scripted terminal.
///
/// A real exchange writes to stdout, waits on stdin and reads through
/// `Terminal.readSource`. Here the replies come through `readSource`, one
/// staged chunk per read, and `Terminal.exchangeTransport` takes the write and
/// the wait. The queries' own guards (a TTY in raw mode, a host that is not
/// Apple Terminal) are what `askMode` and `askGraphicsSupport` leave out.
@MainActor
@Suite("Terminal startup exchanges")
struct TerminalExchangeTests {

    private static let fence = "\u{1B}[0n"

    private func makeTerminal(reads: [String]) -> (Terminal, ScriptedTerminalChunks) {
        let terminal = Terminal()
        let script = ScriptedTerminalChunks(reads: reads)
        script.attach(to: terminal)
        return (terminal, script)
    }

    // MARK: - A terminal that does not answer

    /// A silent terminal used to wait out every question in turn, 2.3 s in all
    /// before its first frame.
    @Test("Once one question at launch waits out its deadline, no more are asked")
    func launchGivesUpOnSilence() {
        let (terminal, script) = makeTerminal(reads: ["q", "", "r" + Self.fence])
        terminal.askingAtLaunch {
            #expect(terminal.askMode(2027, timeout: 5) == nil)
            #expect(terminal.askGraphicsSupport(timeout: 5) == TerminalGraphicsQuery.Answers())
            _ = terminal.askColors(isTmux: false, askingKeyboardFlags: true, probingAmbiguousWidth: true, askingModes: true)
        }
        #expect(script.requests == [TerminalModeQuery.request(mode: 2027)] as [String])
        #expect(terminal.input.count == 1, "what was typed is handed back")
        // A question asked later, on a resume, is asked.
        #expect(terminal.askMode(2027, timeout: 5) == nil)
        #expect(script.requests.count == 2)
        #expect(
            [terminal.readEvent(), terminal.readEvent()]
                == [.key(KeyEvent(character: "q")), .key(KeyEvent(character: "r"))] as [TerminalInput?])
    }

    @Test("A terminal that answers is asked every question at launch")
    func launchAsksOnWhileAnswered() {
        let (terminal, script) = makeTerminal(reads: [Self.fence, Self.fence, Self.fence])
        terminal.askingAtLaunch {
            _ = terminal.askMode(2027, timeout: 5)
            _ = terminal.askGraphicsSupport(timeout: 5)
            _ = terminal.askColors(isTmux: false)
        }
        #expect(script.requests.count == 3)
    }

    // MARK: - Through the seams

    @Test("The mode exchange sends DECRQM and reads the DECRPM reply")
    func modeExchangeReadsItsReply() {
        let (terminal, script) = makeTerminal(reads: ["\u{1B}[?2027;2$y" + Self.fence])
        #expect(terminal.askMode(2027, timeout: 5) == .reset)
        #expect(script.requests == [TerminalModeQuery.request(mode: 2027)] as [String])
    }

    @Test("A terminal that answers only the fence says nothing about the mode")
    func modeExchangeSilence() {
        let (terminal, _) = makeTerminal(reads: [Self.fence])
        #expect(terminal.askMode(2027, timeout: 5) == nil)
    }

    @Test("The graphics exchange sends its request and reads both acknowledgements")
    func graphicsExchangeReadsItsReplies() {
        let placement = "\u{1B}_Gi=\(TerminalGraphicsQuery.probeID);OK\u{1B}\\"
        let compression = "\u{1B}_Gi=\(TerminalGraphicsQuery.compressionProbeID);OK\u{1B}\\"
        let (terminal, script) = makeTerminal(reads: [placement, compression + Self.fence])
        let both = TerminalGraphicsQuery.Answers(placement: true, compression: true)
        #expect(terminal.askGraphicsSupport(timeout: 5) == both)
        #expect(script.requests == [TerminalGraphicsQuery.request] as [String])
    }

    @Test("The graphics question isn't put to a host that would print it, or title itself with it")
    func graphicsQuestionIsNotForEveryHost() {
        func isAskable(apple: Bool = false, tmux: Bool = false, secondary: String? = nil) -> Bool {
            TerminalGraphicsQuery.isAskable(
                isAppleTerminal: apple, isTmux: tmux, identity: TerminalIdentity(secondaryAttributes: secondary))
        }
        #expect(!isAskable(apple: true))
        #expect(!isAskable(tmux: true))
        #expect(!isAskable(secondary: "\u{1B}[>83;40003;0c"), "GNU screen 4.00.03")
        #expect(isAskable(secondary: "\u{1B}[>1;10;0c"), "Ghostty")
        #expect(isAskable(), "one that says nothing of itself")
        #expect(TerminalGraphicsQuery.isAskable(isAppleTerminal: false, isTmux: false, identity: nil))
    }

    @Test("An exchange stops reading once the fence is in")
    func exchangeStopsAtTheFence() {
        let (terminal, script) = makeTerminal(reads: ["\u{1B}[?2027;1$y", Self.fence, "later"])
        #expect(terminal.askMode(2027, timeout: 5) == .set)
        #expect(script.readCount == 2, "the read after the fence belongs to the input parser")
        #expect(script.reads == [Array("later".utf8)] as [[UInt8]])
    }

    // MARK: - What is not a reply reaches the input parser

    /// Every event the parser produces in `pumps` calls, nils dropped.
    private func events(_ terminal: Terminal, pumps: Int = 12) -> [TerminalInput] {
        (0..<pumps).compactMap { _ in terminal.readEvent() }
    }

    /// The exchanges that hand back what they read — the two that used to
    /// discard it, and iTerm2's text-area question — each with a reply it
    /// credits.
    enum Exchange: String, CaseIterable, Sendable {
        case mode, graphics, textArea

        var reply: String {
            switch self {
            case .mode: "\u{1B}[?2027;2$y"
            case .graphics: "\u{1B}_Gi=\(TerminalGraphicsQuery.probeID);OK\u{1B}\\"
            case .textArea: "\u{1B}[4;668;1083t"
            }
        }

        /// Runs the exchange, and whether it credited the reply.
        @MainActor
        func run(on terminal: Terminal) -> Bool {
            switch self {
            case .mode: terminal.askMode(2027, timeout: 5) == .reset
            case .graphics: terminal.askGraphicsSupport(timeout: 5).placement
            case .textArea: terminal.askTextAreaSize(timeout: 5).map { [$0.width, $0.height] } == [1083, 668]
            }
        }
    }

    private static let focusIn = "\u{1B}[I"
    private static let focusOut = "\u{1B}[O"

    /// A terminal can send a focus report the instant `enableRawMode` turns
    /// reporting on, and a user can type while the app starts. Both land on
    /// stdin during whichever exchange is reading it, and both are the input
    /// parser's.
    @Test(
        "A keystroke and a focus report during the exchange reach the parser",
        arguments: Exchange.allCases)
    func interleavedInputReachesTheParser(exchange: Exchange) {
        let (terminal, _) = makeTerminal(
            reads: ["q" + exchange.reply + Self.focusIn + Self.fence])
        #expect(exchange.run(on: terminal), "the reply is still read")
        #expect(
            events(terminal) == [
                .key(KeyEvent(character: "q")), .focusChanged(isFocused: true),
            ] as [TerminalInput])
    }

    @Test(
        "Input split across the exchange's reads still reaches the parser in order",
        arguments: Exchange.allCases)
    func splitInputReachesTheParser(exchange: Exchange) {
        let reply = Array(exchange.reply)
        let half = reply.count / 2
        let (terminal, _) = makeTerminal(reads: [
            Self.focusOut + String(reply[..<half]),
            String(reply[half...]) + "\u{1B}",
            "[A" + Self.focusIn + Self.fence,
        ])
        #expect(exchange.run(on: terminal))
        #expect(
            events(terminal) == [
                .focusChanged(isFocused: false), .key(KeyEvent(key: .up)),
                .focusChanged(isFocused: true),
            ] as [TerminalInput])
    }

    @Test(
        "What arrives behind the fence in the same read reaches the parser",
        arguments: Exchange.allCases)
    func inputBehindTheFenceReachesTheParser(exchange: Exchange) {
        let (terminal, _) = makeTerminal(
            reads: [exchange.reply + Self.fence + Self.focusIn + "x"])
        #expect(exchange.run(on: terminal))
        #expect(
            events(terminal) == [
                .focusChanged(isFocused: true), .key(KeyEvent(character: "x")),
            ] as [TerminalInput])
    }

    @Test("Replies and the fence never reach the parser", arguments: Exchange.allCases)
    func repliesStayWithTheExchange(exchange: Exchange) {
        let (terminal, _) = makeTerminal(reads: [exchange.reply, Self.fence])
        #expect(exchange.run(on: terminal))
        #expect(events(terminal).isEmpty)
        #expect(!terminal.hasPendingInput)
    }

    @Test(
        "A keystroke still reaches the parser when the fence never comes",
        arguments: Exchange.allCases)
    func inputReachesTheParserWithoutAFence(exchange: Exchange) {
        let (terminal, _) = makeTerminal(reads: [exchange.reply + "q"])
        #expect(exchange.run(on: terminal))
        #expect(events(terminal) == [.key(KeyEvent(character: "q"))] as [TerminalInput])
    }

    // MARK: - The split itself

    private static func unconsumed(_ stream: String) -> String {
        let kept = TerminalQueryReplies.unconsumed(
            Array(stream.utf8), isReply: TerminalModeQuery.isReply,
            isFence: TerminalQueryReplies.isStatusFence)
        return String(bytes: kept, encoding: .utf8) ?? "<not UTF-8>"
    }

    @Test("Keys, Alt chords and a trailing bare ESC are kept byte for byte")
    func keysAreKeptVerbatim() {
        let reply = "\u{1B}[?2027;1$y"
        let keys = "\u{1B}[A" + reply + "\u{1B}x" + "\u{1B}\u{1B}[B" + "é" + "\u{1B}"
        #expect(Self.unconsumed(keys) == "\u{1B}[A\u{1B}x\u{1B}\u{1B}[Bé\u{1B}")
    }

    @Test("A sequence that is not this exchange's reply is kept, for the parser's own rules")
    func otherSequencesAreKept() {
        let osc = "\u{1B}]11;rgb:0000/0000/0000\u{1B}\\"
        let apc = "\u{1B}_Gi=1;OK\u{07}"
        #expect(Self.unconsumed(osc + apc + Self.fence) == osc + apc)
    }

    @Test("A sequence the bytes cut short is kept, with whatever the timeout left")
    func truncatedSequencesAreKept() {
        #expect(Self.unconsumed("\u{1B}[?2027;1$y" + "\u{1B}[24;") == "\u{1B}[24;")
        #expect(Self.unconsumed("\u{1B}]11;rgb:00") == "\u{1B}]11;rgb:00")
    }

    @Test("A string sequence a new ESC interrupts keeps its prefix, and the fence behind it counts")
    func interruptedStringSequenceKeepsItsPrefix() {
        #expect(Self.unconsumed("\u{1B}_Gi=1;O" + Self.fence + "z") == "\u{1B}_Gi=1;Oz")
    }

    @Test("The mode exchange's replies are DECRPM, and its fence the status report")
    func modeRepliesAndFence() {
        #expect(TerminalModeQuery.isReply(Array("\u{1B}[?2027;2$y".utf8)[...]))
        #expect(!TerminalModeQuery.isReply(Array(Self.focusIn.utf8)[...]))
        #expect(TerminalQueryReplies.isStatusFence(Array(Self.fence.utf8)[...]))
        #expect(!TerminalQueryReplies.isStatusFence(Array("\u{1B}[A".utf8)[...]))
    }

    @Test("The graphics exchange's replies are Kitty acknowledgements and cursor reports off row 1, and nothing else")
    func graphicsReplies() {
        #expect(TerminalGraphicsQuery.isReply(Array("\u{1B}_Gi=1;OK\u{1B}\\".utf8)[...]))
        #expect(TerminalGraphicsQuery.isReply(Array("\u{1B}[2;1R".utf8)[...]))
        #expect(!TerminalGraphicsQuery.isReply(Array("\u{1B}[1;2R".utf8)[...]), "Shift-F3")
        #expect(!TerminalGraphicsQuery.isReply(Array("\u{1B}]11;rgb:0/0/0\u{07}".utf8)[...]))
        #expect(!TerminalGraphicsQuery.isReply(Array(Self.focusIn.utf8)[...]))
    }

    // MARK: - A key shaped like a cursor report

    /// xterm spells a modified F3 `CSI 1;m R` — Shift-F3 is `CSI 1;2 R` — which
    /// is a cursor-position report's shape. While these exchanges were fenced
    /// by `CSI 6 n`, the key ENDED the read: here the reply comes in the read
    /// after it, so the exchange gave up before its answer (DECRQM unread, the
    /// pictures off for the session), and the key went to nobody. Fenced by
    /// `CSI 5 n`, whose `CSI 0 n` no key sends, the read passes over it.
    @Test(
        "A modified F3 during the exchange does not end it, and reaches the parser",
        arguments: Exchange.allCases)
    func modifiedF3IsNotTheFence(exchange: Exchange) {
        let (terminal, script) = makeTerminal(reads: ["\u{1B}[1;2R", exchange.reply + Self.fence])
        #expect(exchange.run(on: terminal), "the reply after the key is read")
        #expect(script.readCount == 2, "the read went on past the key to the fence")
        // Handed back for the parser to decide what it is: the input buffer
        // holds it, not a reply or the fence. (What the parser makes of a
        // modified F3 is the parser's business, and not this test's.)
        #expect(terminal.hasPendingInput)
        #expect(script.reads.isEmpty)
    }

    /// The graphics exchange asks for cursor reports as data, what its placements
    /// did to the cursor (`TerminalGraphicsQuery.cursorReports(in:)`), and is
    /// fenced by status like the rest.
    @Test("Each exchange's request ends with the status fence, and only the graphics one asks for a cursor report")
    func requestsAreFencedByStatus() {
        for request in [
            TerminalModeQuery.request(mode: 2027), TerminalGraphicsQuery.request, TerminalTextAreaQuery.request,
        ] {
            #expect(request.hasSuffix(TerminalQueryReplies.statusFence))
        }
        #expect(!TerminalModeQuery.request(mode: 2027).contains("\u{1B}[6n"))
        #expect(!TerminalTextAreaQuery.request.contains("\u{1B}[6n"))
    }
}
