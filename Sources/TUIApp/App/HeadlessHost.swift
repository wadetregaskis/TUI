//  🖥️ TUI — A Terminal UI framework for Swift
//  HeadlessHost.swift
//
//  The terminal a headless app draws for, which it has none of: the process's,
//  for a harness that measures what an app sends there, or one TUI has
//  measured nothing of, for a test, whose output must not depend on where its
//  process was started.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// Hunt LOOP2-1: a `TestApp` forked `tmux list-clients` for each app inside tmux.
/// The terminal a ``HeadlessApp`` draws for: what its writer compensates for,
/// its hairline layer stacks against, its line styles, what the terminals in
/// front of the person can render (`ClientCapabilities`), whether its rows are
/// folded to ASCII, and the route a copy takes.
///
/// A running app reads every one of these from its process: `TERM_PROGRAM`
/// and its kin, `$TMUX` (and tmux itself, a subprocess), the locale's
/// character set, `SSH_*`. A test's process was started in some terminal too,
/// a different one on each machine and none on CI, so a `TestApp` that read
/// them drew `⬛︎` for a toggle in iTerm2 and `■` on CI, dropped a skin tone
/// from iTerm2 and tmux, folded every row to ASCII under a Latin-1 locale, and
/// forked `tmux list-clients` for each app inside tmux.
package enum HeadlessHost: Sendable {
    /// The terminal this process was started in, as an app's run loop reads
    /// it: what Stress draws for, since what it measures of the writer's
    /// output per host is deliberate.
    case process

    // Owner's ruling O-02 (b) (2026-11-21): rows fold to ASCII only under the
    // person's `TUI_PLAIN_TEXT`.
    /// A terminal TUI has measured nothing of, outside tmux and on this
    /// machine, whose glyphs and line styles are the ones a render that says
    /// nothing of its terminal gets (``EnvironmentValues``' own defaults): what
    /// a test draws for, the same on every machine. Its rows fold to ASCII
    /// only under the person's `TUI_PLAIN_TEXT`, which a test run under it
    /// draws as an app run under it would; never by the locale's character
    /// set.
    case unmeasured

    /// The program the writer, the hairline layer and the client-capability
    /// refresher model.
    var program: TerminalClient.Program {
        switch self {
        case .process: TerminalHost.program
        case .unmeasured: .unidentified
        }
    }

    /// The underline and strikethrough styles the terminal draws: every
    /// underline shape and colour where nothing is measured, as a render with
    /// no terminal has them (`LineStyleSupport.underlines`).
    @MainActor var lineStyles: LineStyleSupport {
        switch self {
        case .process: TerminalHost.lineStyles
        case .unmeasured: .underlines
        }
    }

    // REPLAY-ITERM (2026-11-29): read from the process, bold breathing
    // differed between iTerm2/tmux and CI.
    /// Whether the terminal draws bold visibly, which a cursor row breathes by
    /// where there is no colour: the process's answer
    /// (``TerminalClient/drawsBold``, `nil` here), or not, as for any terminal
    /// TUI has not identified. Read from the process, a focused segment or
    /// date field breathed by its weight at `.noColor` in iTerm2 and tmux and
    /// held still on CI.
    var drawsBold: Bool? {
        switch self {
        case .process: nil
        case .unmeasured: false
        }
    }

    /// How the loop asks what the terminals in front of the person render: the
    /// process's host, through tmux where it runs inside one, or a fixed answer
    /// asked of nothing.
    var clientCapabilities: @Sendable () -> ClientCapabilities? {
        switch self {
        case .process: ClientCapabilityRefresher.probeHost
        case .unmeasured: { ClientCapabilityRefresher.nativeCapabilities(of: .unidentified) }
        }
    }

    /// The variables whether to send plain text is read from
    /// (``PlainTerminalText``): the process's, or only its `TUI_PLAIN_TEXT`.
    var plainTextEnvironment: [String: String] {
        let environment = ProcessInfo.processInfo.environment
        switch self {
        case .process: return environment
        case .unmeasured: return environment.filter { $0.key == "TUI_PLAIN_TEXT" }
        }
    }

    /// A copy's route out of the app: `nil` for the process's, the route a
    /// running app's copy takes (`TerminalClient.clipboardDelivery`, which
    /// asks tmux, and `SessionLocality.isLocal()`, which reads the session's
    /// variables and asks tmux), and otherwise one to a clipboard in memory
    /// (``ClipboardWriter/overNoTerminal(requestFrame:)``).
    @MainActor
    func clipboardWriter(requestFrame: @escaping @Sendable () -> Void) -> ClipboardWriter? {
        switch self {
        case .process: nil
        case .unmeasured: .overNoTerminal(requestFrame: requestFrame)
        }
    }
}

extension RenderLoop {
    /// Draws for `host` what the loop's initialiser does not take: its line
    /// styles, whether it shows bold, and whether its text goes out as plain
    /// ASCII. Shared by `HeadlessApp` and the tests' `RenderLoopHarness`, so a
    /// loop a test builds by hand draws for the same terminal a `TestApp` does.
    func draw(for host: HeadlessHost) {
        lineStyleSupport = host.lineStyles
        drawsBold = host.drawsBold
        // The person's `TUI_PLAIN_TEXT`, as `AppRunner` reads it: a test run
        // under it draws what an app run under it would. The locale's
        // character set only where the host is the process's.
        textRespelling = PlainTerminalText.respelling(in: host.plainTextEnvironment)
        diffWriter.sendsPlainText = PlainTerminalText.isNeeded(in: host.plainTextEnvironment)
    }

    /// `frame` — a render — on a stack large enough for a deep page
    /// (`LargeStack`), with the loop's ``drawsBold`` in force where it states
    /// one and a test has not pinned its own around the call
    /// (`TerminalClient.drawsBoldPin`). Here rather than in `render` because
    /// `RenderLoop.swift` is at its length limit.
    func runFrame<R>(_ frame: () -> R) -> R {
        guard let drawsBold, TerminalClient.drawsBoldPin == nil else { return LargeStack.run(frame) }
        return TerminalClient.$drawsBoldPin.withValue(drawsBold) { LargeStack.run(frame) }
    }
}
