//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalNotificationSupport.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - Which terminals post a notification

extension TerminalClient {

    // Probe: `Tools/TerminalProbes/progress_probe.py` (tmux 3.7c passes no
    // `OSC 9` on to the outer terminal, does pass a bell). Documented/measured
    // versions: Ghostty 1.3.1 configuration reference, iTerm2 3.7.6 help text,
    // tmux 3.7c, Windows Terminal 1.24.12741.0 (measured 2026-11-16). The
    // record: `Documentation/Terminals/Terminal compatibility survey.md`,
    // "Progress and attention".
    /// Whether `program` is documented to **post** a desktop notification for
    /// iTerm2's `OSC 9 ; message`, which TUI sends for an app's
    /// `requestAttention(_:)`; where it is not, the request rings the bell.
    ///
    /// A capability, so the default is "no", as ``honoursProgressReports(_:)``
    /// has it — and here the cost of a wrong "yes" is plain: the request is
    /// lost, where the bell it replaced would have been heard.
    ///
    /// ## The table
    ///
    /// | Host | Posts it | Behaviour |
    /// |---|---|---|
    /// | Ghostty | yes | posts desktop notifications for `OSC 9` when `desktop-notifications` is enabled (the default) |
    /// | iTerm2 | yes | posts desktop notifications for `OSC 9` (profile notifications are on by default) |
    /// | tmux | no | does not forward `OSC 9` to the outer terminal; falls back to the bell, which tmux passes on |
    /// | Apple Terminal | no | ignores `OSC 9`; falls back to the bell |
    /// | Warp | no | ignores `OSC 9`; falls back to the bell |
    /// | Windows Terminal | no | neither `OSC 9` nor `OSC 777` posts a notification; the bell marks the tab |
    /// | conhost | no | ignores `OSC 9`; falls back to the bell |
    /// | unidentified | no | falls back to the bell, which every terminal has |
    ///
    /// kitty posts desktop notifications too, but has no ``Program``;
    /// `TUI_NOTIFICATIONS=1` turns it on there.
    package static func honoursNotifications(_ program: Program) -> Bool {
        switch program {
        case .ghostty, .iTerm2: true
        case .tmux, .appleTerminal, .warp, .gnomeTerminal, .xtermJS, .windowsTerminal, .windowsConsole,
            .unidentified:
            false
        }
    }

    // Not public. Apps ask the environment's `terminalCapabilities`, which also says when the answer is not yet
    // known. Could be public if an app needs this answer outside a view.
    /// Whether the terminal in front of the user posts a notification: the
    /// environment, then the table (``honoursNotifications(_:)``).
    ///
    /// Reads the DETECTED program, never ``simulated``, as
    /// ``progressReportsSupported`` does.
    @MainActor package static var notificationsSupported: Bool {
        notificationsSupported(environment: ProcessInfo.processInfo.environment, program: current.program)
    }

    /// The ladder behind ``notificationsSupported``, posed on its inputs:
    /// `TUI_NOTIFICATIONS` — `1` for on, `0` for off, which is how a user
    /// keeps every request to the bell, or turns notifications on for a
    /// terminal TUI does not know — then the table.
    static func notificationsSupported(
        environment: [String: String], program: @autoclosure () -> Program
    ) -> Bool {
        switch environment["TUI_NOTIFICATIONS"] {
        case "1": return true
        case "0": return false
        default: return honoursNotifications(program())
        }
    }
}
