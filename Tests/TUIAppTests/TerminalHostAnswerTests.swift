//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalHostAnswerTests.swift
//
//  Which terminal this is, from the variables it was started with and what it
//  answered when asked: the terminal's own answer beats a variable that may be
//  another terminal's.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

/// What each terminal answers to XTVERSION, DA1, DA2 and the status fence.
///
/// Measured, but for Alacritty's, JetBrains', mosh's, xterm.js 7's and zellij's, which
/// were read from their sources (`Terminal compatibility survey.md`,
/// "Identifying the host terminal").
private enum Replies {
    static func stream(_ version: String?, _ primary: String, _ secondary: String) -> String {
        (version.map { "\u{1B}P>|\($0)\u{1B}\\" } ?? "") + "\u{1B}[?\(primary)c\u{1B}[>\(secondary)c\u{1B}[0n"
    }

    static let appleTerminal = stream(nil, "1;2", "1;95;0")
    static let ghostty = stream("ghostty 1.4.0", "62;22;52", "1;10;0")
    static let iTerm2 = stream("iTerm2 3.7.6", "64;1;2;4;6;17;18;21;22;52", "64;2500;0")
    static let warp = stream("Warp(v0.2026.07)", "62", "0;95;0")
    static let gnomeTerminal = stream("VTE(8001)", "61;1;21;22;28", "61;8001;1")
    static let tmux = stream("tmux 3.7c", "1;2;4", "84;0;0")
    static let windowsTerminal = stream(nil, "61;4;6;7;14;21;22;23;24;28;32;42", "0;10;1")
    static let conhost = stream(nil, "61;1;6;7;21;22;23;24;28;32;42", "0;10;1")
    static let xtermJS6 = stream(nil, "1;2", "0;276;0")
    static let xtermJS7 = stream("xterm.js(7.0.0)", "1;2", "0;276;0")

    static let kitty = stream("kitty(0.49.1)", "62;52;", "1;4000;49")
    static let wezTerm = stream("WezTerm 20240203-110809-5046fc22", "65;4;6;18;22", "1;277;0")
    static let konsole = stream("Konsole 25.04.1", "62;1;4", "1;115;0")
    static let alacritty = stream(nil, "6", "0;1601;1")
    static let jetBrains = stream(nil, "6", "0;10;0")
    static let mosh = stream(nil, "62", "1;10;0")
    static let screen = stream(nil, "1;2", "83;40003;0")
    static let zellij = stream("Zellij(0.44.0)", "62;4", "0;4400;0")

    /// Nobody's: an Apple Terminal that came to answer differently, say.
    static let unknown = stream(nil, "64;1;2", "1;500;0")
    static let nothing = ""
}

/// One place a program can find itself in.
struct HostScenario: Sendable, CustomTestStringConvertible {
    let name: String
    let environment: [String: String]
    let replies: String
    /// What the environment alone names, which decides where nothing answers.
    let byEnvironment: TerminalClient.Program
    /// What it is.
    let program: TerminalClient.Program

    init(
        _ name: String, _ environment: [String: String], _ replies: String, byEnvironment: TerminalClient.Program,
        is program: TerminalClient.Program
    ) {
        self.name = name
        self.environment = environment
        self.replies = replies
        self.byEnvironment = byEnvironment
        self.program = program
    }

    var testDescription: String { name }

    var identity: TerminalIdentity { TerminalIdentityQuery.parse(Array(replies.utf8)) }
}

@Suite("The terminal's answer against the environment")
struct TerminalHostAnswerTests {
    private static let apple = ["TERM_PROGRAM": "Apple_Terminal", "TERM_PROGRAM_VERSION": "455.1", "TERM": "xterm-256color"]
    private static let iTerm2 = [
        "TERM_PROGRAM": "iTerm.app", "TERM_PROGRAM_VERSION": "3.7.6", "LC_TERMINAL": "iTerm2",
        "LC_TERMINAL_VERSION": "3.7.6", "TERM": "xterm-256color",
    ]
    private static let ghostty = ["TERM_PROGRAM": "ghostty", "TERM_PROGRAM_VERSION": "1.4.0", "TERM": "xterm-ghostty"]
    private static let tmuxPane = [
        "TMUX": "/tmp/tmux-501/default,1,0", "TMUX_PANE": "%1", "TERM_PROGRAM": "tmux", "TERM_PROGRAM_VERSION": "3.7c",
        "TERM": "tmux-256color",
    ]
    private static let kitty = ["TERM": "xterm-kitty", "KITTY_WINDOW_ID": "1"]
    private static let generic = ["TERM": "xterm-256color"]

    /// `child`'s variables over the ones it inherited.
    private static func from(_ parent: [String: String], _ child: [String: String]) -> [String: String] {
        parent.merging(child) { $1 }
    }

    // MARK: - The scenarios

    /// One terminal started from another's shell, which passes its variables on.
    private static let startedFromAnother: [HostScenario] = [
        HostScenario(
            "kitty from Apple Terminal", from(apple, kitty), Replies.kitty, byEnvironment: .appleTerminal, is: .unidentified),
        HostScenario(
            "Alacritty from Apple Terminal", from(apple, ["TERM": "alacritty", "ALACRITTY_WINDOW_ID": "9"]),
            Replies.alacritty, byEnvironment: .appleTerminal, is: .unidentified),
        HostScenario(
            "Alacritty from Apple Terminal, without its terminfo", from(apple, ["ALACRITTY_WINDOW_ID": "9"]),
            Replies.alacritty, byEnvironment: .appleTerminal, is: .unidentified),
        HostScenario(
            "kitty from Apple Terminal, its TERM set by hand", from(apple, ["KITTY_WINDOW_ID": "1"]), Replies.kitty,
            byEnvironment: .appleTerminal, is: .unidentified),
        HostScenario(
            "JetBrains from Apple Terminal", from(apple, ["TERMINAL_EMULATOR": "JetBrains-JediTerm"]), Replies.jetBrains,
            byEnvironment: .appleTerminal, is: .unidentified),
        HostScenario("kitty from iTerm2", from(iTerm2, kitty), Replies.kitty, byEnvironment: .iTerm2, is: .unidentified),
        HostScenario("kitty from Ghostty", from(ghostty, kitty), Replies.kitty, byEnvironment: .ghostty, is: .unidentified),
        HostScenario(
            "kitty from Warp", from(["TERM_PROGRAM": "WarpTerminal"], kitty), Replies.kitty, byEnvironment: .warp,
            is: .unidentified),
        HostScenario(
            "kitty from WezTerm", from(["TERM_PROGRAM": "WezTerm", "WEZTERM_PANE": "0"], kitty), Replies.kitty,
            byEnvironment: .unidentified, is: .unidentified),
        HostScenario("kitty from a tmux pane", from(tmuxPane, kitty), Replies.kitty, byEnvironment: .tmux, is: .unidentified),
        HostScenario("Ghostty from a tmux pane", from(tmuxPane, ghostty), Replies.ghostty, byEnvironment: .tmux, is: .ghostty),
        HostScenario("Ghostty from kitty", from(kitty, ghostty), Replies.ghostty, byEnvironment: .ghostty, is: .ghostty),
        HostScenario(
            "Konsole from GNOME Terminal", from(generic, ["VTE_VERSION": "8001", "KONSOLE_VERSION": "250401"]),
            Replies.konsole, byEnvironment: .unidentified, is: .unidentified),
        HostScenario(
            "A classic console from Windows Terminal", ["WT_SESSION": "0f8d"], Replies.conhost,
            byEnvironment: .windowsTerminal, is: .windowsConsole),
        HostScenario(
            "Ghostty from a screen window", from(["STY": "1.pts-0.host", "WINDOW": "0"], ghostty), Replies.ghostty,
            byEnvironment: .unidentified, is: .ghostty),
    ]

    /// A terminal's own window, whatever its shell files make of its variables.
    private static let itself: [HostScenario] = [
        HostScenario("Apple Terminal", apple, Replies.appleTerminal, byEnvironment: .appleTerminal, is: .appleTerminal),
        HostScenario("iTerm2", iTerm2, Replies.iTerm2, byEnvironment: .iTerm2, is: .iTerm2),
        HostScenario("Ghostty", ghostty, Replies.ghostty, byEnvironment: .ghostty, is: .ghostty),
        HostScenario("Warp", ["TERM_PROGRAM": "WarpTerminal"], Replies.warp, byEnvironment: .warp, is: .warp),
        HostScenario(
            "GNOME Terminal", from(generic, ["VTE_VERSION": "8001"]), Replies.gnomeTerminal, byEnvironment: .gnomeTerminal,
            is: .gnomeTerminal),
        HostScenario(
            "Windows Terminal", ["WT_SESSION": "0f8d"], Replies.windowsTerminal, byEnvironment: .windowsTerminal,
            is: .windowsTerminal),
        HostScenario("kitty from the Dock", kitty, Replies.kitty, byEnvironment: .unidentified, is: .unidentified),
        HostScenario(
            "Apple Terminal, TERM=xterm-kitty in a shell file", from(apple, ["TERM": "xterm-kitty"]), Replies.appleTerminal,
            byEnvironment: .appleTerminal, is: .appleTerminal),
        HostScenario(
            "Ghostty, TERM=xterm-256color", from(ghostty, generic), Replies.ghostty, byEnvironment: .ghostty, is: .ghostty),
        HostScenario("A tmux pane", tmuxPane, Replies.tmux, byEnvironment: .tmux, is: .tmux),
        HostScenario(
            "A tmux pane whose server iTerm2 started", from(tmuxPane, ["LC_TERMINAL": "iTerm2"]), Replies.tmux,
            byEnvironment: .tmux, is: .tmux),
    ]

    /// Reached with the names left behind: by ssh, `sudo`, or a container.
    private static let namesLeftBehind: [HostScenario] = [
        HostScenario("Apple Terminal over ssh", generic, Replies.appleTerminal, byEnvironment: .unidentified, is: .appleTerminal),
        HostScenario(
            "Ghostty over ssh", ["TERM": "xterm-ghostty"], Replies.ghostty, byEnvironment: .ghostty, is: .ghostty),
        HostScenario("kitty over ssh", ["TERM": "xterm-kitty"], Replies.kitty, byEnvironment: .unidentified, is: .unidentified),
        HostScenario(
            "iTerm2 over ssh", from(generic, ["LC_TERMINAL": "iTerm2"]), Replies.iTerm2, byEnvironment: .iTerm2, is: .iTerm2),
        HostScenario(
            "ssh from a tmux pane", ["TERM": "tmux-256color"], Replies.tmux, byEnvironment: .unidentified, is: .tmux),
        HostScenario(
            "ssh from a tmux pane in iTerm2, with a plain TERM", from(generic, ["LC_TERMINAL": "iTerm2"]), Replies.tmux,
            byEnvironment: .iTerm2, is: .tmux),
        HostScenario(
            "ssh from a tmux pane that says TERM=xterm-ghostty", ["TERM": "xterm-ghostty"], Replies.tmux,
            byEnvironment: .ghostty, is: .tmux),
        HostScenario(
            "A tmux pane, its environment cleared", ["TERM": "tmux-256color"], Replies.tmux, byEnvironment: .unidentified,
            is: .tmux),
        HostScenario(
            "mosh from iTerm2", from(generic, ["LC_TERMINAL": "iTerm2"]), Replies.mosh, byEnvironment: .iTerm2,
            is: .unidentified),
        HostScenario(
            "A screen window", from(apple, ["STY": "1.pts-0.host", "TERM": "screen"]), Replies.screen,
            byEnvironment: .unidentified, is: .unidentified),
        HostScenario(
            "ssh from a screen window in iTerm2, with a plain TERM", from(generic, ["LC_TERMINAL": "iTerm2"]), Replies.screen,
            byEnvironment: .iTerm2, is: .unidentified),
        HostScenario(
            "ssh from a zellij pane in Ghostty", ["TERM": "xterm-ghostty"], Replies.zellij, byEnvironment: .ghostty,
            is: .unidentified),
        HostScenario("sudo in Apple Terminal", generic, Replies.appleTerminal, byEnvironment: .unidentified, is: .appleTerminal),
        HostScenario(
            "A container in Apple Terminal", ["TERM": "xterm"], Replies.appleTerminal, byEnvironment: .unidentified,
            is: .appleTerminal),
        HostScenario("VS Code's terminal over ssh", generic, Replies.xtermJS6, byEnvironment: .unidentified, is: .xtermJS),
        HostScenario("xterm.js 7, which says so", generic, Replies.xtermJS7, byEnvironment: .unidentified, is: .xtermJS),
    ]

    /// An answer TUI does not recognise, or none.
    private static let unrecognised: [HostScenario] = [
        HostScenario(
            "Apple Terminal, answering as it never has", apple, Replies.unknown, byEnvironment: .appleTerminal,
            is: .appleTerminal),
        HostScenario(
            "An unrecognised answer, and variables that disagree", from(apple, kitty), Replies.unknown,
            byEnvironment: .appleTerminal, is: .unidentified),
        HostScenario(
            "An unrecognised answer, and nothing named", generic, Replies.unknown, byEnvironment: .unidentified,
            is: .unidentified),
        HostScenario(
            "An older tmux, which answers otherwise", from(tmuxPane, ["LC_TERMINAL": "iTerm2"]), Replies.unknown,
            byEnvironment: .tmux, is: .tmux),
        HostScenario("No answer, and nothing named", generic, Replies.nothing, byEnvironment: .unidentified, is: .unidentified),
        HostScenario("No answer in Apple Terminal", apple, Replies.nothing, byEnvironment: .appleTerminal, is: .appleTerminal),
        HostScenario(
            "No answer, and variables that disagree", from(apple, kitty), Replies.nothing, byEnvironment: .appleTerminal,
            is: .appleTerminal),
        HostScenario(
            "Cut short before the fence", from(apple, kitty), "\u{1B}[?64;1;2c", byEnvironment: .appleTerminal,
            is: .appleTerminal),
    ]

    /// Where the environment is not overruled.
    private static let notOverruled: [HostScenario] = [
        HostScenario(
            "The person said so", from(apple, ["TUI_TERM_PROGRAM": "ghostty"]), Replies.kitty, byEnvironment: .ghostty,
            is: .ghostty),
        // A pseudo console may answer in the place of the terminal over it.
        HostScenario(
            "Another terminal on Windows, answered for by the console", ["TERM_PROGRAM": "ghostty"], Replies.conhost,
            byEnvironment: .ghostty, is: .ghostty),
        HostScenario(
            "The same, started from Windows Terminal", ["TERM_PROGRAM": "WezTerm", "WT_SESSION": "0f8d"], Replies.conhost,
            byEnvironment: .unidentified, is: .unidentified),
    ]

    static let scenarios = startedFromAnother + itself + namesLeftBehind + unrecognised + notOverruled

    @Test("The terminal is the one that answered", arguments: scenarios)
    func answer(scenario: HostScenario) {
        let corrected = TerminalHost.environment(scenario.environment, answeredBy: scenario.identity)
        #expect(TerminalHost.detectProgram(environment: corrected) == scenario.program)
        #expect(
            TerminalHost.detectProfile(environment: scenario.environment, identity: scenario.identity).program
                == scenario.program)
        #expect(
            TerminalClient.detected(environment: scenario.environment, identity: scenario.identity).program
                == scenario.program)
    }

    @Test("Where nothing answers, the environment decides", arguments: scenarios)
    func noAnswer(scenario: HostScenario) {
        for identity in [nil, TerminalIdentity()] {
            #expect(TerminalHost.environment(scenario.environment, answeredBy: identity) == scenario.environment)
            #expect(
                TerminalClient.detected(environment: scenario.environment, identity: identity).program
                    == scenario.byEnvironment)
        }
    }

    // MARK: - What is left of the environment

    @Test("An answer that agrees changes no variable, so the version beside the name stays")
    func agreementChangesNothing() {
        for (environment, replies) in [
            (Self.apple, Replies.appleTerminal), (Self.iTerm2, Replies.iTerm2), (Self.ghostty, Replies.ghostty),
            (Self.tmuxPane, Replies.tmux),
        ] {
            let identity = TerminalIdentityQuery.parse(Array(replies.utf8))
            #expect(TerminalHost.environment(environment, answeredBy: identity) == environment)
        }
    }

    @Test("A terminal with no model keeps its own variables, which name its profile")
    func profileSurvives() {
        for parent in [Self.apple, Self.iTerm2, Self.tmuxPane, ["TERM_PROGRAM": "WezTerm", "WEZTERM_PANE": "0"]] {
            let environment = Self.from(parent, Self.kitty)
            let identity = TerminalIdentityQuery.parse(Array(Replies.kitty.utf8))
            #expect(TerminalHost.detectProfile(environment: environment, identity: identity).id == "kitty")
            let corrected = TerminalHost.environment(environment, answeredBy: identity)
            #expect(corrected["TERM_PROGRAM"] == nil)
            #expect(corrected["TMUX"] == nil)
            #expect(TerminalSession.identity(environment: corrected) == "kitty::1", "its own window, not the pane's")
        }
        let wezTerm = ["TERM_PROGRAM": "WezTerm", "WEZTERM_PANE": "0"]
        #expect(
            TerminalHost.environment(wezTerm, answeredBy: TerminalIdentityQuery.parse(Array(Replies.wezTerm.utf8)))
                == wezTerm)
    }

    @Test("GNU screen's own variable stays, by which a copy finds its way through")
    func screenStays() {
        let window = Self.from(Self.apple, ["STY": "1.pts-0.host", "TERM": "screen"])
        let corrected = TerminalHost.environment(
            window, answeredBy: TerminalIdentityQuery.parse(Array(Replies.screen.utf8)))
        #expect(corrected["STY"] == "1.pts-0.host")
        #expect(corrected["TERM_PROGRAM"] == nil)
    }

    @Test("TUI_TERM_PROGRAM is believed, and the terminal is then not asked")
    func thePersonSaid() {
        #expect(!TerminalHost.asksIdentity(environment: ["TUI_TERM_PROGRAM": "kitty"]))
        #expect(TerminalHost.asksIdentity(environment: ["TUI_TERM_PROGRAM": ""]))
        #expect(TerminalHost.asksIdentity(environment: Self.apple))
        #expect(TerminalHost.asksIdentity(environment: Self.tmuxPane))
    }

    @Test("The signal is the answer's only where the answer decided")
    func signal() {
        func signal(_ environment: [String: String], _ replies: String) -> TerminalClient.Signal {
            TerminalClient.detected(
                environment: environment, identity: TerminalIdentityQuery.parse(Array(replies.utf8))
            ).namedBy
        }
        #expect(signal(Self.apple, Replies.appleTerminal) == .termProgram)
        #expect(signal(Self.generic, Replies.appleTerminal) == .deviceAttributes)
        #expect(signal(Self.from(Self.tmuxPane, Self.ghostty), Replies.ghostty) == .deviceAttributes)
        #expect(signal(Self.tmuxPane, Replies.tmux) == .tmuxSession)
        #expect(signal(["TERM": "tmux-256color"], Replies.tmux) == .deviceAttributes)
        #expect(signal(["TUI_TERM_PROGRAM": "ghostty"], Replies.kitty) == .explicitOverride)
        #expect(signal(Self.from(Self.apple, Self.kitty), Replies.kitty) == .none)
    }

    // MARK: - The exchange

    /// A terminal that answers `reads`, one read each, and nothing after them.
    @MainActor
    private static func terminal(answering reads: [String], environment: [String: String] = [:]) -> Terminal {
        let (terminal, _) = ScriptedTerminalOutput.terminal(environment: environment)
        var staged = reads.map { Array($0.utf8) }
        let send = terminal.exchangeTransport?.send ?? { _ in }
        unsafe terminal.readSource = { buffer in
            guard !staged.isEmpty else { return 0 }
            let chunk = staged.removeFirst()
            for (index, byte) in chunk.enumerated() { unsafe buffer[index] = byte }
            return chunk.count
        }
        terminal.exchangeTransport = .init(send: send, waitForInput: { _ in !staged.isEmpty })
        return terminal
    }

    @Test("Keys typed while the terminal is asked still arrive, in order")
    @MainActor
    func typedKeysArrive() {
        let replies = Replies.ghostty.replacingOccurrences(of: "\u{1B}[?62", with: "a\u{1B}[B\u{1B}[?62")
        let terminal = Self.terminal(answering: [replies + "b"])
        terminal.enableRawMode()
        let identity = terminal.queryIdentity()
        #expect(identity?.version == "ghostty 1.4.0")
        #expect(identity?.secondaryAttributes == "\u{1B}[>1;10;0c")
        let events = (0..<6).compactMap { _ in terminal.readEvent() }
        #expect(
            events == [
                .key(KeyEvent(character: "a")), .key(KeyEvent(key: .down)), .key(KeyEvent(character: "b")),
            ] as [TerminalInput])
    }

    @Test("Without raw mode there is nothing to ask")
    @MainActor
    func notAskedOutsideRawMode() {
        #expect(Self.terminal(answering: [Replies.ghostty]).queryIdentity() == nil)
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        /// The variables that name a terminal, which these tests set as they need.
        private static let naming = [
            "TUI_TERM_PROGRAM", "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "LC_TERMINAL", "TERM", "TMUX", "VTE_VERSION",
            "WT_SESSION", "STY",
        ]

        // An exit test, as the answer is the whole process's.
        @Test("The answer names the host, however early it was read, and no program the app starts inherits it")
        func theAnswerStaysInTheProcess() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    for name in Self.naming { ProcessWideState.setEnvironment(name, to: nil) }
                    let before = ProcessInfo.processInfo.environment
                    // Read before the terminal is asked, as an app's `init` may.
                    #expect(TerminalHost.program == .unidentified)

                    let terminal = Self.terminal(answering: [Replies.appleTerminal])
                    terminal.enableRawMode()
                    ProcessWideState.identifyHost(using: terminal)

                    #expect(TerminalHost.isAppleTerminal)
                    #expect(TerminalClient.current.namedBy == .deviceAttributes)
                    #expect(ProcessInfo.processInfo.environment == before, "what a program the app starts is given")
                }
            }
        }

        @Test("Where only the answer names tmux, no tmux command is sent to whichever server is here")
        func noTmuxCommandByAnswerAlone() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    for name in Self.naming { ProcessWideState.setEnvironment(name, to: nil) }
                    let terminal = Self.terminal(answering: [Replies.tmux])
                    terminal.enableRawMode()
                    ProcessWideState.identifyHost(using: terminal)
                    #expect(TerminalHost.isTmux)
                    #expect(!TerminalHost.tmuxServerIsKnown)
                    ProcessWideState.setEnvironment("TMUX", to: "/tmp/tmux-501/default,1,0")
                    #expect(TerminalHost.tmuxServerIsKnown)
                }
            }
        }
    #endif
}
