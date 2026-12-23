//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalHostIdentificationTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

/// Whether the host terminal is *identified* — which every other compensation
/// test takes as given, by injecting `isAppleTerminal:` directly into
/// `FrameDiffWriter`.
///
/// That gap is why an ssh session rendered emoji one cell short for every
/// cluster while 126 width and compensation tests passed: they all proved the
/// compensation correct *given* a known host, and nothing proved the host was
/// known. The last test here closes the loop the others leave open — from an
/// environment dictionary to the bytes on the wire.
@Suite("Terminal host identification")
struct TerminalHostIdentificationTests {

    /// The environment of a real `ssh` session into macOS from Terminal.app,
    /// captured verbatim (2026-08-26). The point of it is what is ABSENT:
    /// OpenSSH forwards `LANG` and `LC_*` only, so `TERM_PROGRAM` — the
    /// variable every terminal sets — does not survive the hop.
    private static let sshSession = [
        "LANG": "en_AU.UTF-8",
        "TERM": "xterm-256color",
        "SSH_CLIENT": "192.168.72.1 49252 22",
        "SSH_CONNECTION": "192.168.72.1 49252 192.168.72.4 22",
        "SSH_TTY": "/dev/ttys008",
        "SHELL": "/bin/zsh",
    ]

    @Test("An ssh session from a generic-TERM terminal names nothing")
    func sshSessionNamesNothing() {
        let env = Self.sshSession
        #expect(TerminalHost.hostProgram(environment: env) == nil)
        #expect(!TerminalHost.detectAppleTerminal(environment: env))
        #expect(!TerminalHost.detectITerm2(environment: env))
        #expect(!TerminalHost.detectGhostty(environment: env))
        #expect(!TerminalHost.detectWarp(environment: env))
        #expect(!TerminalHost.detectTmux(environment: env))
    }

    @Test(
        "TUI_TERM_PROGRAM names the host an ssh hop stripped",
        arguments: [
            ("Apple_Terminal", true, false, false, false),
            ("iTerm.app", false, true, false, false),
            ("ghostty", false, false, true, false),
            ("WarpTerminal", false, false, false, true),
        ])
    func overrideNamesTheHost(
        forced: String, apple: Bool, iterm: Bool, ghostty: Bool, warp: Bool
    ) {
        var env = Self.sshSession
        env["TUI_TERM_PROGRAM"] = forced
        #expect(TerminalHost.detectAppleTerminal(environment: env) == apple)
        #expect(TerminalHost.detectITerm2(environment: env) == iterm)
        #expect(TerminalHost.detectGhostty(environment: env) == ghostty)
        #expect(TerminalHost.detectWarp(environment: env) == warp)
    }

    @Test("The override outranks a TERM_PROGRAM that disagrees with it")
    func overrideOutranksNative() {
        // The case this exists for: a terminal multiplexer, a wrapper, or a
        // remote shell that sets TERM_PROGRAM to something other than the
        // terminal actually painting the glyphs. The person who set the
        // override has said which one that is.
        let env = ["TERM_PROGRAM": "iTerm.app", "TUI_TERM_PROGRAM": "Apple_Terminal"]
        #expect(TerminalHost.detectAppleTerminal(environment: env))
        #expect(!TerminalHost.detectITerm2(environment: env))
    }

    @Test("LC_TERMINAL carries iTerm2 across a hop, in its own vocabulary")
    func forwardedITerm2() {
        var env = Self.sshSession
        env["LC_TERMINAL"] = "iTerm2"  // NOT "iTerm.app" — the variable spells it differently
        #expect(TerminalHost.detectITerm2(environment: env))
        #expect(!TerminalHost.detectAppleTerminal(environment: env))
    }

    @Test("LC_TERMINAL from a multiplexer's pane names nothing", arguments: ["tmux-256color", "screen-256color", "screen", "tmux"])
    func forwardedFromAPane(termtype: String) {
        var env = Self.sshSession
        env["LC_TERMINAL"] = "iTerm2"
        env["TERM"] = termtype
        #expect(TerminalHost.hostProgram(environment: env) == nil)
    }

    @Test("A local TERM_PROGRAM beats a forwarded LC_TERMINAL")
    func nativeBeatsForwarded() {
        // LC_TERMINAL survives an ssh hop, so it can arrive stale — exported by
        // an iTerm2 several hops back while the terminal actually painting this
        // session is something else, which said so locally.
        let env = ["TERM_PROGRAM": "ghostty", "LC_TERMINAL": "iTerm2"]
        #expect(TerminalHost.detectGhostty(environment: env))
        #expect(!TerminalHost.detectITerm2(environment: env))
    }

    @Test("A distinctive TERM names its terminal across an ssh hop")
    func distinctiveTermtypeNamesItsTerminal() {
        // Ghostty is the one host of the four measured that names itself in
        // TERM, and TERM is the one variable ssh carries (RFC 4254 pty-req).
        // Before this, Ghostty over ssh was unidentified — TERM_PROGRAM gone,
        // no LC_TERMINAL, and the DA fingerprint names only Apple Terminal —
        // so its VS-15 chrome and SF Symbols went uncompensated.
        var env = Self.sshSession
        env["TERM"] = "xterm-ghostty"
        #expect(TerminalHost.hostProgram(environment: env) == "ghostty")
        #expect(TerminalHost.detectGhostty(environment: env))
        #expect(!TerminalHost.detectAppleTerminal(environment: env))
        #expect(!TerminalHost.detectITerm2(environment: env))
        #expect(!TerminalHost.detectWarp(environment: env))
    }

    @Test(
        "A termtype shared by several terminals names none of them",
        arguments: ["xterm-256color", "xterm", "screen-256color", "tmux-256color", "vt100"])
    func genericTermtypeNamesNothing(termtype: String) {
        // Three of the four measured hosts report xterm-256color, so it names
        // nothing; the multiplexer termtypes are the ones a naive table would
        // most easily get wrong, and $TMUX answers for those anyway.
        var env = Self.sshSession
        env["TERM"] = termtype
        #expect(TerminalHost.hostProgram(environment: env) == nil)
    }

    @Test("A local TERM_PROGRAM beats a TERM that disagrees with it")
    func termProgramOutranksTermtype() {
        let env = ["TERM_PROGRAM": "Apple_Terminal", "TERM": "xterm-ghostty"]
        #expect(TerminalHost.hostProgram(environment: env) == "Apple_Terminal")
        #expect(!TerminalHost.detectGhostty(environment: env))
    }

    @Test("An unrecognised LC_TERMINAL falls through to TERM rather than blocking it")
    func unrecognisedForwardedNameDoesNotBlockTermtype() {
        // LC_TERMINAL naming a terminal with no model here has nothing for
        // TERM to beat, so it must not shadow a TERM that does name one.
        var env = Self.sshSession
        env["LC_TERMINAL"] = "SomeUnmeasuredTerminal"
        env["TERM"] = "xterm-ghostty"
        #expect(TerminalHost.hostProgram(environment: env) == "ghostty")
    }

    @Test("An unmeasured LC_TERMINAL names nothing rather than guessing")
    func unknownForwardedNameIsNotGuessed() {
        let env = ["LC_TERMINAL": "SomeFutureTerminal"]
        #expect(TerminalHost.hostProgram(environment: env) == nil)
    }

    @Test("An empty value is not a name")
    func emptyValuesAreIgnored() {
        // An exported-but-empty variable must fall through to the next signal,
        // not mask it — `export TUI_TERM_PROGRAM=` is a common way to
        // "unset" something in a shell profile.
        let env = ["TUI_TERM_PROGRAM": "", "TERM_PROGRAM": "Apple_Terminal"]
        #expect(TerminalHost.detectAppleTerminal(environment: env))
        #expect(TerminalHost.hostProgram(environment: ["TERM_PROGRAM": ""]) == nil)
    }

    @Test("tmux is still recognised by $TMUX, and nameable by the override")
    func tmuxUnaffected() {
        #expect(TerminalHost.detectTmux(environment: ["TMUX": "/tmp/tmux-501/default,1,0"]))
        #expect(TerminalHost.detectTmux(environment: ["TUI_TERM_PROGRAM": "tmux"]))
        #expect(!TerminalHost.detectTmux(environment: Self.sshSession))
    }

    // MARK: - Session keepers and inherited variables

    /// A GNU screen 4.00.03 window's environment, measured 2026-11-28 on macOS
    /// 15.8.3 with screen started from an environment naming Apple Terminal,
    /// iTerm2 and VTE: screen set `TERM`, `STY` and `WINDOW` and passed every
    /// other one through unchanged.
    private static let screenWindow = [
        "TERM": "screen",
        "STY": "14423.h61",
        "WINDOW": "0",
        "TERM_PROGRAM": "Apple_Terminal",
        "TERM_PROGRAM_VERSION": "455.1",
        "LC_TERMINAL": "iTerm2",
        "VTE_VERSION": "8001",
        "GNOME_TERMINAL_SCREEN": "/org/gnome/Terminal/screen/x",
    ]

    @Test("Inside screen, the terminal that started the session is not named")
    func screenNamesNothing() {
        #expect(
            TerminalHost.detectProgram(environment: ["TERM_PROGRAM": "Apple_Terminal", "STY": "1234.pts-0.host"])
                == .unidentified)
        #expect(TerminalHost.detectProgram(environment: Self.screenWindow) == .unidentified)
        #expect(!TerminalHost.detectAppleTerminal(environment: Self.screenWindow))
        #expect(TerminalHost.hostProgram(environment: Self.screenWindow) == nil)
    }

    @Test(
        "Inside zellij or another keeper, inherited names are not taken",
        arguments: ["ZELLIJ", "ZELLIJ_SESSION_NAME", "ABDUCO_SESSION", "SHPOOL_SESSION_NAME"])
    func keeperNamesNothing(variable: String) {
        for inherited in [
            ["TERM_PROGRAM": "ghostty"], ["LC_TERMINAL": "iTerm2"], ["VTE_VERSION": "8001"],
            ["TERM": "xterm-ghostty"],
        ] {
            let env = inherited.merging([variable: "0"]) { $1 }
            #expect(TerminalHost.detectProgram(environment: env) == .unidentified, "\(env)")
        }
        // An empty keeper variable is not a session.
        #expect(
            TerminalHost.detectProgram(environment: ["TERM_PROGRAM": "ghostty", variable: ""]) == .ghostty)
    }

    @Test("tmux and the override still name the host inside a keeper")
    func tmuxAndOverrideOutrankKeepers() {
        var env = Self.screenWindow
        env["TUI_TERM_PROGRAM"] = "ghostty"
        #expect(TerminalHost.detectProgram(environment: env) == .ghostty)
        #expect(
            TerminalHost.detectProgram(environment: Self.screenWindow.merging(["TMUX": "/tmp/tmux-501/default,1,0"]) {
                $1
            }) == .tmux)
        // A tmux pane whose $TMUX was scrubbed is still tmux's.
        #expect(TerminalHost.detectProgram(environment: ["TERM_PROGRAM": "tmux", "STY": "1.x"]) == .tmux)
        #expect(TerminalHost.detectProgram(environment: ["TUI_TERM_PROGRAM": "tmux", "ZELLIJ": "0"]) == .tmux)
        // The override names the host; a TERM_PROGRAM of tmux behind it does not.
        #expect(
            !TerminalHost.detectTmux(environment: ["TUI_TERM_PROGRAM": "ghostty", "TERM_PROGRAM": "tmux"]))
    }

    @Test("GNOME Terminal is still named by its own variables")
    func vteVariablesNameGnomeTerminal() {
        for env in [
            ["VTE_VERSION": "8001", "TERM": "xterm-256color"],
            ["GNOME_TERMINAL_SCREEN": "/org/gnome/Terminal/screen/1"],
            ["GNOME_TERMINAL_SERVICE": ":1.80"],
        ] {
            #expect(TerminalHost.detectProgram(environment: env) == .gnomeTerminal, "\(env)")
        }
    }

    @Test("An inherited VTE_VERSION does not outrank a TERM or a variable naming another terminal")
    func inheritedVTEDoesNotOutrankAnotherTerminal() {
        #expect(
            TerminalHost.hostProgram(environment: [
                "VTE_VERSION": "8001", "TERM": "xterm-kitty", "KITTY_WINDOW_ID": "1",
            ]) == nil)
        for other in [
            ["TERM": "xterm-kitty"], ["TERM": "foot"], ["TERM": "foot-extra"], ["TERM": "alacritty"],
            ["TERM": "wezterm"], ["KITTY_WINDOW_ID": "1"], ["ALACRITTY_WINDOW_ID": "94"],
            ["KONSOLE_VERSION": "250401"], ["WEZTERM_PANE": "0"], ["XTERM_VERSION": "XTerm(390)"],
        ] {
            let env = other.merging(["VTE_VERSION": "8001", "GNOME_TERMINAL_SCREEN": "/x"]) { $1 }
            #expect(TerminalHost.detectProgram(environment: env) == .unidentified, "\(env)")
        }
        // A TERM that names a terminal with a model names it.
        #expect(
            TerminalHost.detectProgram(environment: ["VTE_VERSION": "8001", "TERM": "xterm-ghostty"]) == .ghostty)
    }

    @Test("Apple Terminal is recognised whatever platform the app runs on")
    func notGatedOnThePlatform() {
        // The terminal and the process need not be on the same machine: over
        // ssh a Mac running Terminal.app routinely hosts a process on Linux,
        // and the advance quirks belong to the terminal painting the glyphs,
        // not to the kernel the app runs on. A platform gate here would make
        // the whole ssh identification path do its work and discard the answer
        // on exactly the systems people ssh into most.
        var env = Self.sshSession
        env["TUI_TERM_PROGRAM"] = "Apple_Terminal"
        #expect(TerminalHost.detectAppleTerminal(environment: env))
        // …and the process-wide answer agrees with the predicate, on whichever
        // platform is running this test.
        #expect(
            TerminalHost.isAppleTerminal
                == TerminalHost.detectAppleTerminal(
                    environment: ProcessInfo.processInfo.environment))
    }

    // MARK: - Environment to bytes

    /// The link nothing else tests: an environment, through detection, into the
    /// bytes a row is written with.
    ///
    /// `🖥️` (U+1F5A5 U+FE0F) paints two cells on Terminal.app and advances the
    /// cursor by one, so its row needs `ESC[1C` after the glyph. Unidentified,
    /// the row goes out bare and everything after the emoji sits one cell left —
    /// which is exactly what an ssh session rendered, silently, while every
    /// compensation test passed.
    @Test("An identified host compensates the row an unidentified one leaves bare")
    @MainActor
    func environmentReachesTheWire() {
        func row(environment: [String: String]) -> String {
            let writer = FrameDiffWriter(program: TerminalHost.detectProgram(environment: environment))
            return writer.buildOutputLines(
                buffer: FrameBuffer(text: "🖥️X"), terminalWidth: 8, terminalHeight: 1,
                bgCode: "", reset: "")[0]
        }

        let cursorForward = "\u{1B}[1C"
        // The state that shipped: an ssh session, no compensation, row shifted.
        #expect(!row(environment: Self.sshSession).contains(cursorForward))

        var named = Self.sshSession
        named["TUI_TERM_PROGRAM"] = "Apple_Terminal"
        #expect(row(environment: named).contains(cursorForward))
        // And it is the same row a local Terminal.app would have produced.
        #expect(row(environment: named) == row(environment: ["TERM_PROGRAM": "Apple_Terminal"]))

        // GNOME Terminal detected via VTE_VERSION reaches the wire.
        var gnome = Self.sshSession
        gnome["VTE_VERSION"] = "7600"
        #expect(row(environment: gnome).contains(cursorForward))
    }

    @Test("lineStyles(for:) maps each terminal program exhaustively")
    func lineStylesPerProgram() {
        #expect(TerminalHost.lineStyles(for: .tmux) == .underlines)
        #expect(TerminalHost.lineStyles(for: .iTerm2) == .all)
        #expect(TerminalHost.lineStyles(for: .ghostty) == .underlines)
        #expect(TerminalHost.lineStyles(for: .warp) == LineStyleSupport(
            doubleUnderline: true, patternedUnderlines: false, underlineColour: false, strikethroughColour: false))
        #expect(TerminalHost.lineStyles(for: .appleTerminal) == .plain)
        #expect(TerminalHost.lineStyles(for: .gnomeTerminal) == .plain)
        for windows in [TerminalClient.Program.windowsTerminal, .windowsConsole] {
            #expect(TerminalHost.lineStyles(for: windows) == LineStyleSupport(
                doubleUnderline: true, patternedUnderlines: true, underlineColour: true, strikethroughColour: false))
        }
        #expect(TerminalHost.lineStyles(for: .unidentified) == .plain)
    }

    @Test("Rendering trait queries map each terminal program exhaustively")
    func programRenderingTraits() {
        for program in TerminalClient.Program.allCases {
            switch program {
            case .appleTerminal:
                #expect(TerminalHost.supportsEmojiChrome(for: program))
                #expect(!TerminalHost.blockElementsFillTheLine(for: program))
                #expect(!TerminalHost.cornerTrianglesFillTheCell(for: program))
            case .warp:
                #expect(TerminalHost.supportsEmojiChrome(for: program))
                #expect(TerminalHost.blockElementsFillTheLine(for: program))
                #expect(!TerminalHost.cornerTrianglesFillTheCell(for: program))
            case .iTerm2, .ghostty, .gnomeTerminal:
                #expect(TerminalHost.supportsEmojiChrome(for: program))
                #expect(TerminalHost.blockElementsFillTheLine(for: program))
                #expect(TerminalHost.cornerTrianglesFillTheCell(for: program))
            case .windowsTerminal, .windowsConsole:
                #expect(!TerminalHost.supportsEmojiChrome(for: program))
                #expect(TerminalHost.blockElementsFillTheLine(for: program))
                #expect(!TerminalHost.cornerTrianglesFillTheCell(for: program))
            case .xtermJS, .tmux, .unidentified:
                #expect(!TerminalHost.supportsEmojiChrome(for: program))
                #expect(TerminalHost.blockElementsFillTheLine(for: program))
                #expect(TerminalHost.cornerTrianglesFillTheCell(for: program))
            }
        }
    }
}
