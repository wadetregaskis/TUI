//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalIdentityRideTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

/// Who a terminal the environment named, but TUI has no model of, says it is:
/// XTVERSION, DA1 and DA2 riding the startup's graphics handshake (or, where
/// that is not made, its colour exchange), so no round trip of their own; and
/// what the reply decides when it names another terminal than the
/// environment does.
///
/// Run through the exchanges without their guards, against a scripted
/// terminal behind `readSource` and `exchangeTransport`, as
/// TerminalColorStartupTests does.
@MainActor
@Suite("Identity riding a startup exchange")
struct TerminalIdentityRideTests {

    private static let fence = "\u{1B}[0n"
    private static let weztermVersion = "\u{1B}P>|WezTerm 20240203-110809-5046fc22\u{1B}\\"
    private static let weztermPrimary = "\u{1B}[?65;4;6;18;22c"
    private static let weztermSecondary = "\u{1B}[>1;277;0c"

    /// The terminal's side: replies staged as reads, and each write it was sent.
    private final class ScriptedTerminal {
        var reads: [[UInt8]] = []
        var requests: [String] = []
    }

    private func makeTerminal(reads: [String]) -> (Terminal, ScriptedTerminal) {
        let terminal = Terminal()
        let script = ScriptedTerminal()
        script.reads = reads.map { Array($0.utf8) }
        unsafe terminal.readSource = { buffer in
            guard !script.reads.isEmpty else { return 0 }
            let chunk = script.reads.removeFirst()
            precondition(chunk.count <= buffer.count, "a staged read larger than the buffer")
            for (index, byte) in chunk.enumerated() { unsafe buffer[index] = byte }
            return chunk.count
        }
        terminal.exchangeTransport = .init(
            send: { script.requests.append($0) },
            waitForInput: { _ in !script.reads.isEmpty })
        return (terminal, script)
    }

    private func events(_ terminal: Terminal) -> [TerminalInput] {
        (0..<8).compactMap { _ in terminal.readEvent() }
    }

    // MARK: - Of whom

    @Test(
        "Asked of a terminal the environment named and TUI has no model of, and of no other",
        arguments: [
            (["TERM_PROGRAM": "WezTerm"], true),
            (["TERM_PROGRAM": "contour", "TERM": "contour"], true),
            (["TERM_PROGRAM": "Hyper"], true),
            (["TUI_TERM_PROGRAM": "kitty"], true),
            // Modelled: nothing to ask.
            (["TERM_PROGRAM": "Apple_Terminal"], false),
            (["TERM_PROGRAM": "iTerm.app"], false),
            (["TERM_PROGRAM": "ghostty"], false),
            // tmux answers for its pane; a session keeper's parser is unmeasured.
            (["TERM_PROGRAM": "tmux", "TMUX": "/tmp/tmux-501/default,1,0"], false),
            (["TERM_PROGRAM": "WezTerm", "STY": "1.pts-0.host"], false),
            (["TUI_TERM_PROGRAM": "kitty", "ZELLIJ": "0"], false),
            // Named by nothing: asked on an exchange of its own, as before.
            (["TERM": "xterm-256color"], false),
        ] as [([String: String], Bool)])
    func whoIsAsked(environment: [String: String], asked: Bool) {
        #expect(TerminalHost.ridesIdentity(environment: environment) == asked)
    }

    // MARK: - Riding

    @Test("The questions go first in the graphics handshake's one write, and their answers are kept, not typed")
    func ridesTheGraphicsHandshake() {
        let replies = Self.weztermVersion + Self.weztermPrimary + "q" + Self.weztermSecondary + Self.fence
        let (terminal, script) = makeTerminal(reads: [replies])
        let answers = terminal.askGraphicsSupport(timeout: 5, askingIdentity: true)
        #expect(script.requests == [TerminalIdentityQuery.questions + TerminalGraphicsQuery.request] as [String])
        #expect(answers == TerminalGraphicsQuery.Answers())
        #expect(terminal.riddenIdentity?.version == "WezTerm 20240203-110809-5046fc22")
        #expect(terminal.riddenIdentity?.answeredVersion == true)
        #expect(terminal.riddenIdentity?.primaryAttributes == Self.weztermPrimary)
        #expect(terminal.riddenIdentity?.secondaryAttributes == Self.weztermSecondary)
        #expect(terminal.riddenIdentity?.sawFence == true)
        // The input parser drops a stray DA or DCS reply, so the events alone
        // could not show one handed back: the byte count does.
        #expect(terminal.input.count == 1, "only the typed q is handed back")
        #expect(events(terminal) == [.key(KeyEvent(character: "q"))] as [TerminalInput])
    }

    @Test("Where the handshake is not made, they ride the colour exchange: first, in its one write")
    func ridesTheColourExchange() {
        let (terminal, script) = makeTerminal(reads: [Self.weztermVersion + Self.weztermPrimary + Self.fence])
        _ = terminal.askColors(isTmux: false, askingModes: true, askingIdentity: true)
        #expect(
            script.requests == [
                TerminalIdentityQuery.questions + TerminalModeReport.request + TerminalColorQuery.nativeRequest
            ] as [String])
        #expect(terminal.riddenIdentity?.version == "WezTerm 20240203-110809-5046fc22")
        #expect(terminal.riddenIdentity?.secondaryAttributes == nil)
        #expect(terminal.input.isEmpty, "the answers are not handed back as typing")
    }

    @Test("Not asking sends nothing more and keeps nothing, whatever arrives")
    func notAsked() {
        let (terminal, script) = makeTerminal(reads: [Self.weztermVersion + Self.fence, Self.fence])
        _ = terminal.askGraphicsSupport(timeout: 5)
        _ = terminal.askColors(isTmux: false)
        #expect(script.requests == [TerminalGraphicsQuery.request, TerminalColorQuery.nativeRequest] as [String])
        #expect(terminal.riddenIdentity == nil)
    }

    @Test("No round trip of their own: the startup's two exchanges are two writes, with the questions or without")
    func noExtraRoundTrip() {
        for asking in [false, true] {
            let (terminal, script) = makeTerminal(reads: [Self.weztermVersion + Self.fence, Self.fence])
            _ = terminal.askGraphicsSupport(timeout: 5, askingIdentity: asking)
            _ = terminal.askColors(isTmux: false, askingModes: true)
            #expect(script.requests.count == 2)
            #expect(script.requests[0].hasPrefix(TerminalIdentityQuery.questions) == asking)
        }
    }

    // MARK: - An inherited name

    private func identity(version: String) -> TerminalIdentity {
        TerminalIdentity(answeredVersion: true, version: version, sawFence: true)
    }

    @Test("A TERM_PROGRAM the reply contradicts loses to it: the terminal is the one that answered")
    func replyBeatsAnInheritedName() {
        let environment = ["TERM_PROGRAM": "WezTerm", "WEZTERM_PANE": "0", "TERM": "xterm-256color"]
        let kitty = identity(version: "kitty(0.35.2)")
        #expect(TerminalHost.detectProfile(environment: environment, identity: kitty).id == "kitty")
        #expect(TerminalHost.inheritedName(environment: environment, identity: kitty) == "WezTerm")
        // A reply that names nothing TUI knows still says it is not WezTerm.
        let unknown = identity(version: "Elsewhere 1.0")
        #expect(TerminalHost.detectProfile(environment: environment, identity: unknown).program == .unidentified)
        #expect(TerminalHost.detectProfile(environment: environment, identity: unknown).id != "wezterm")
        #expect(TerminalHost.inheritedName(environment: environment, identity: unknown) == "WezTerm")
    }

    @Test("A reply that agrees, or none, leaves the environment's name standing")
    func agreeingReply() {
        let environment = ["TERM_PROGRAM": "WezTerm"]
        let wezterm = identity(version: "WezTerm 20240203-110809-5046fc22")
        #expect(TerminalHost.detectProfile(environment: environment, identity: wezterm).id == "wezterm")
        #expect(TerminalHost.inheritedName(environment: environment, identity: wezterm) == nil)
        #expect(TerminalHost.detectProfile(environment: environment, identity: nil).id == "wezterm")
        #expect(TerminalHost.inheritedName(environment: environment, identity: nil) == nil)
    }

    @Test("A name with no reply of its own on record loses to a reply that names another terminal")
    func replyNamesAnother() {
        let environment = ["TERM_PROGRAM": "Hyper"]
        let kitty = identity(version: "kitty(0.35.2)")
        #expect(TerminalHost.detectProfile(environment: environment, identity: kitty).id == "kitty")
        #expect(TerminalHost.inheritedName(environment: environment, identity: kitty) == "Hyper")
    }

    @Test("The person's TUI_TERM_PROGRAM is not overruled by the reply")
    func personBeatsTheReply() {
        let environment = ["TUI_TERM_PROGRAM": "WezTerm"]
        let kitty = identity(version: "kitty(0.35.2)")
        #expect(TerminalHost.detectProfile(environment: environment, identity: kitty).id == "wezterm")
        #expect(TerminalHost.inheritedName(environment: environment, identity: kitty) == nil)
    }
}
