//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalProgressSupport.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - Which terminals draw a progress report

extension TerminalClient {

    // Probe: `Tools/TerminalProbes/progress_probe.py` (tmux 3.7c). Documented/
    // measured versions: Ghostty 1.3.1 configuration reference, iTerm2 3.7.6
    // help text, tmux 3.7c manual and built-in `terminal-features` table (gives
    // `progressbar` to iTerm2 alone of the four macOS hosts), Windows Terminal
    // 1.24.12741.0 (seen 2026-11-16), kitty 0.47.0 / <0.38 changelog. The
    // record: `Documentation/Terminals/Terminal compatibility survey.md`,
    // "Progress and attention".
    /// Whether `program` is documented to **take** a progress report — ConEmu's
    /// `OSC 9 ; 4`, which TUI sends for a view's `.terminalProgress(_:)` —
    /// drawing it as a bar on its tab, its window or its pane, or, for tmux,
    /// keeping it for the pane and passing it on to a client that draws one.
    ///
    /// A capability, so the default is "no", for the reason
    /// ``honoursHyperlinks(_:)`` gives: an unmeasured terminal gets the answer
    /// that cannot hurt. TUI sends the report only where this says yes.
    /// Whether the person then SEES it is `\.terminalCapabilities`'
    /// ``TerminalCapabilities/Feature/progressReports``, which is not
    /// supported wherever this says no, and under tmux asks tmux which
    /// clients it passes the bar on to; where it says no an app draws its
    /// progress itself.
    ///
    /// ## The table
    ///
    /// | Host | Takes it | Behaviour |
    /// |---|---|---|
    /// | Ghostty | yes, and draws it | draws graphical progress bars for `OSC 9;4` when `progress-style` is enabled (the default) |
    /// | iTerm2 | yes, and draws it | draws progress bars for `OSC 9;4` when "Enable Progress Bars" is enabled |
    /// | tmux | yes, and forwards it | tracks a progress bar per pane (`#{pane_pb_state}`), hands it to newly attached clients, and forwards each change (never repeats) to clients with the `progressbar` feature |
    /// | Windows Terminal | yes, and draws it | draws a progress ring on the tab and taskbar button |
    /// | Apple Terminal | no | does not implement `OSC 9;4` |
    /// | Warp | no | does not implement `OSC 9;4` |
    /// | conhost | no | does not implement `OSC 9;4` |
    /// | unidentified | no | an unmeasured host gets the answer that cannot hurt |
    ///
    /// kitty draws progress bars on recent releases (0.47.0 and later), while
    /// older releases (before 0.38) posted any `OSC 9` as a notification; TUI
    /// has no ``Program`` for kitty, so set `TUI_PROGRESS=1` to enable it there.
    package static func honoursProgressReports(_ program: Program) -> Bool {
        switch program {
        case .ghostty, .iTerm2, .windowsTerminal, .tmux: true
        case .appleTerminal, .warp, .gnomeTerminal, .xtermJS, .windowsConsole, .unidentified: false
        }
    }

    // Not public. Apps ask the environment's `terminalCapabilities`, which also says when the answer is not yet
    // known. Could be public if an app needs this answer outside a view.
    /// Whether TUI sends the terminal in front of the user a progress
    /// report: the environment, then the table (``honoursProgressReports(_:)``).
    ///
    /// Reads the DETECTED program, never ``simulated``, as
    /// ``clipboardWrites`` does: simulating a terminal changes how the app is
    /// drawn, and a progress report goes to the terminal actually there.
    @MainActor package static var progressReportsSupported: Bool {
        progressReportsSupported(
            environment: ProcessInfo.processInfo.environment, program: current.program)
    }

    /// The ladder behind ``progressReportsSupported``, posed on its inputs so
    /// it can be asked without a terminal: `TUI_PROGRESS` — `1` for on, `0`
    /// for off, which is how a user turns progress on for a terminal TUI
    /// does not know, or off for one it does — then the table.
    static func progressReportsSupported(
        environment: [String: String], program: @autoclosure () -> Program
    ) -> Bool {
        switch environment["TUI_PROGRESS"] {
        case "1": return true
        case "0": return false
        default: return honoursProgressReports(program())
        }
    }
}
