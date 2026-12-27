//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalModeReport.swift
//
//  Asking a terminal, first hand, which of the DEC private modes TUI sets it
//  recognises (TERM-PROFILES 3, owner ruling TERM-ONBOARD-1, 2026-12-06:
//  query the actual terminal wherever that is an option).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// The DEC private modes asked at startup, on the colour exchange, of a
/// terminal identification has shown safe to ask.
///
/// ## What is asked
///
/// DECRQM (`CSI ? Ps $ p`) for bracketed paste (2004), synchronized output
/// (2026), grapheme clustering (2027), colour-scheme reports (2031) and
/// in-band resize (2048): the modes TUI sets or reads. The answers are kept
/// (``TerminalClient/answeredModes``) and shown in diagnostics as what this
/// terminal said this session; `0` and `4` both read as "not supported"
/// (``TerminalModeQuery/State/isSupported``).
///
/// The terminal is taken at its word (``TerminalClient/modeVerdicts``):
/// asking is how TUI finds out what it can do. Where TUI has measured a
/// terminal answering a mode wrongly, that measurement beats the answer
/// (``TerminalClient/modeOverrides``: iTerm2 3.7.6 answers `4` for mode
/// 1016 and draws it; WezTerm 20240203 answers `0` for 1049 and has the
/// alternate screen). What each mode's verdict changes is that feature's
/// own to say.
///
/// ## Of whom
///
/// DECRQM carries both a private marker and an intermediate byte, the shape
/// Apple Terminal prints instead of consuming (survey, "Asking the terminal
/// — Device Attributes"). So it is asked only once identification has ruled
/// that out (``mayAsk(program:profile:identity:insideSessionKeeper:)``): of a
/// terminal whose DECRQM TUI has measured, named by its model or by its
/// measured profile, or of one that answered XTVERSION at startup, which
/// Apple Terminal never does. Never under tmux, whose answers describe its
/// own pane, nor inside another session keeper, whose parser is unmeasured.
///
/// ## How
///
/// On the colour exchange every app already makes
/// (`Terminal.askColors(isTmux:timeout:askingKeyboardFlags:probingAmbiguousWidth:askingModes:)`),
/// ahead of its status fence: no round trip of its own, so a terminal that
/// answers none of it costs nothing more than it did. A terminal that sends
/// a question back as input (``echoed(in:)``) is never asked a mode again
/// (`Terminal.echoesModeQueries`), and in either case what it sent is a
/// reply, not a key.
enum TerminalModeReport {
    /// DEC mode 2004, bracketed paste.
    static let bracketedPaste = 2004

    /// DEC mode 2026, synchronized output.
    static let synchronizedOutput = 2026

    /// DEC mode 2031, colour-scheme change reports.
    static let colorSchemeReports = 2031

    /// DEC mode 2048, in-band resize reports.
    static let inBandResize = 2048

    /// The modes asked, in the order asked.
    static let modes = [
        bracketedPaste, synchronizedOutput, TerminalModeQuery.graphemeClustering, colorSchemeReports, inBandResize,
    ]

    /// One DECRQM per mode, back to back; the colour exchange's fence ends
    /// the read.
    static let request = modes.map(question).joined()

    /// The DECRQM question for `mode`, unfenced.
    static func question(_ mode: Int) -> String {
        "\u{1B}[?\(mode)$p"
    }

    /// Whether identification has shown the terminal safe to ask DECRQM.
    ///
    /// - Parameters:
    ///   - program: the modelled terminal named, if any.
    ///   - profile: the terminal's profile, which may name a measured
    ///     terminal TUI has no model of.
    ///   - identity: the startup exchange's answers, where it ran.
    ///   - insideSessionKeeper: whether a session keeper (GNU screen, zellij)
    ///     stands between the app and the terminal.
    static func mayAsk(
        program: TerminalClient.Program, profile: TerminalClient.Profile, identity: TerminalIdentity?,
        insideSessionKeeper: Bool
    ) -> Bool {
        guard !insideSessionKeeper else { return false }
        switch program {
        // Measured to consume DECRQM and answer it (survey: "Synchronized
        // output (mode 2026)", "SGR-Pixels mouse (`?1016`)", the xterm.js
        // and Windows sections).
        case .iTerm2, .ghostty, .warp, .gnomeTerminal, .xtermJS, .windowsTerminal, .windowsConsole: return true
        // Prints the question's final byte.
        case .appleTerminal: return false
        // Answers for its pane, not the terminal.
        case .tmux: return false
        case .unidentified:
            // Measured with `decrqm_probe.py`, which printed nothing.
            if case .measured = profile.identification { return true }
            return identity?.answeredVersion == true
        }
    }

    /// Every DECRPM reply in `bytes` for one of ``modes``.
    static func parse(_ bytes: [UInt8]) -> [Int: TerminalModeQuery.State] {
        var states: [Int: TerminalModeQuery.State] = [:]
        for mode in modes {
            if let state = TerminalModeQuery.parse(bytes, mode: mode) { states[mode] = state }
        }
        return states
    }

    /// Whether the terminal sent the question for one of `modes` back as
    /// input, as one that echoes what it does not understand does.
    static func echoed(in bytes: [UInt8], modes: [Int] = Self.modes) -> Bool {
        modes.contains { mode in
            let question = Array(question(mode).utf8)
            guard bytes.count >= question.count else { return false }
            return (0...(bytes.count - question.count)).contains {
                bytes[$0..<($0 + question.count)].elementsEqual(question)
            }
        }
    }

    /// Whether one complete escape sequence is a DECRPM reply, or a DECRQM
    /// question sent back: either way not a key. No key ends `$ p`.
    static func isReply(_ sequence: ArraySlice<UInt8>) -> Bool {
        guard sequence.count >= 4, sequence.first == 0x1B,
            sequence[sequence.startIndex + 1] == 0x5B,
            sequence[sequence.endIndex - 2] == 0x24
        else { return false }
        return sequence.last == 0x79 || sequence.last == 0x70
    }
}
