//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalCapabilities+Launch.swift
//
//  What the app runner publishes to `\.terminalCapabilities` at launch, once
//  the terminal is named and asked: each feature from the ladder TUI
//  itself decides it by, so that the answer and what is sent cannot disagree.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation
import TUITerminalHost

extension TerminalCapabilities {
    /// What is known once the terminal has been identified and asked,
    /// before the first frame: the text decorations from the measured table,
    /// or for a terminal known only second hand from its sources
    /// (`profile`), pictures from the graphics handshake, the keyboard from
    /// the kitty protocol's negotiation (`reporting`, known `by`
    /// `keyboardProvenance`), and the host integration from what TUI decided
    /// to send (`features`, and the ladders behind hyperlinks and clipboard
    /// writes). The progress bar is the render loop's to publish, as it learns
    /// whether it shows (``progressAbsence(program:environment:)`` says what
    /// its absence means), and Option as Meta the input's. Each answer
    /// carries where it came from (``provenance(of:)``).
    ///
    /// `program` is the terminal TUI identified, which the capabilities name
    /// (``TerminalCapabilities/host``) for the chords it keeps; a test names
    /// one. `profile` is its profile: by default the measured program's, or
    /// where `program` is unidentified the one `environment` names second
    /// hand, if any.
    @MainActor
    static func atLaunch(
        features: TerminalFeatures, reporting: KeyboardReporting,
        environment: [String: String] = TerminalHost.environment,
        program: TerminalClient.Program = TerminalHost.program,
        profile: TerminalClient.Profile? = nil,
        drawsAmbiguousWide: Bool? = nil
    ) -> Self {
        let profile =
            profile
            ?? (program == .unidentified
                ? TerminalHost.detectProfile(environment: environment, identity: TerminalHost.startupIdentity)
                : .measured(program))
        return textDecorations(of: profile)
            .settling(.colorEmoji, to: colorEmojiAnswer(program: program, environment: environment))
            .settling(
                negotiatedKeyboard,
                from: keyboard(reporting, by: keyboardProvenance(program: program, environment: environment)))
            .settling(.pictures, to: picturesAnswer(program: program, environment: environment))
            .settling(.hyperlinks, to: hyperlinksAnswer(environment: environment))
            .settling(.clipboardWrites, to: clipboardWritesAnswer(program: program, environment: environment))
            .settling(
                .notifications,
                to: answer(
                    uses: features.postsNotifications,
                    forced: isForced(override: nil, variable: "TUI_NOTIFICATIONS", in: environment),
                    evidence: hostIntegrationEvidence(program, for: .notifications)))
            .settling(
                .pointerShapes,
                to: answer(
                    uses: features.pointerShapes,
                    forced: environment["TUI_POINTER_SHAPES"] == "apps"
                        || isForced(
                            override: TerminalClient.pointerShapeSupport, variable: "TUI_POINTER_SHAPES",
                            in: environment),
                    evidence: pointerShapesEvidence(program)))
            .hosted(by: program)
            .withAmbiguousWide(drawsAmbiguousWide)
    }

    /// Whether the host draws colour emoji: `TUI_COLOR_EMOJI` overrides either
    /// way, `TUI_PLAIN_TEXT` (`1` or `transliterate`) settles it unsupported,
    /// GUI terminals known to draw colour emoji settle it supported, Linux
    /// console and classic Windows console settle it unsupported, and
    /// unidentified terminals or tmux remain undetermined.
    static func colorEmojiAnswer(
        program: TerminalClient.Program, environment: [String: String]
    ) -> Answer {
        switch environment["TUI_COLOR_EMOJI"] {
        case "1": return Answer(.supported, by: .configured)
        case "0": return Answer(.unsupported, by: .configured)
        default: break
        }
        if environment["TUI_PLAIN_TEXT"] == "1" || environment["TUI_PLAIN_TEXT"] == "transliterate" {
            return Answer(.unsupported, by: .configured)
        }
        switch program {
        case .appleTerminal, .iTerm2, .ghostty, .warp, .gnomeTerminal:
            return Answer(.supported, by: documented(program))
        case .windowsConsole:
            return Answer(.unsupported, by: documented(program))
        case .tmux, .windowsTerminal, .xtermJS:
            return .undetermined
        case .unidentified:
            if environment["TERM"] == "linux" {
                return Answer(.unsupported, by: .secondHand(Record(source: "Linux console documentation")))
            }
            if TerminalClient.namesClipboardWritingTerminal(environment)
                || environment["TERM_PROGRAM"] == "kitty"
                || environment["TERM_PROGRAM"] == "foot"
            {
                return Answer(.supported, by: .secondHand(Record(source: "the terminal's documentation")))
            }
            return .undetermined
        }
    }

    /// Where the kitty keyboard protocol's answer came from: the person's
    /// `TUI_KEYBOARD_PROTOCOL=0`, which keeps TUI from asking; TUI's record
    /// of Apple Terminal, which is not asked; else the terminal's answer.
    static func keyboardProvenance(program: TerminalClient.Program, environment: [String: String]) -> Provenance {
        if !Terminal.keyboardProtocolAllowed(environment: environment) { return .configured }
        if program == .appleTerminal { return surveyed(.appleTerminal, version: "455.1") }
        return .queried
    }

    /// The graphics ladder (`TerminalClient.graphicsSupported`): an override
    /// or `TUI_GRAPHICS` settles it; else the handshake's answer, and
    /// undetermined where it never ran. Apple Terminal is not asked, as it
    /// prints the question: there the answer is TUI's record.
    @MainActor
    static func picturesAnswer(program: TerminalClient.Program, environment: [String: String]) -> Answer {
        if isForced(override: TerminalClient.graphicsSupport, variable: "TUI_GRAPHICS", in: environment)
            || environment["TUI_GRAPHICS"] == "classic" || environment["TUI_GRAPHICS"] == "sixel"
        {
            return Answer(TerminalClient.graphicsSupported ? .supported : .unsupported, by: .configured)
        }
        if TerminalClient.sixelInUse { return Answer(.supported, by: .queried) }
        let asked: Provenance = program == .appleTerminal ? surveyed(.appleTerminal, version: "455.1") : .queried
        switch TerminalClient.detectedPictures {
        case .some(true): return Answer(.supported, by: asked)
        case .some(false): return Answer(.unsupported, by: asked)
        case .none: return .undetermined
        }
    }

    /// The hyperlink ladder (`TerminalClient.hyperlinksSupported`), which
    /// reads the effective program, so a simulated host moves the answer as
    /// it moves what is sent. Under tmux TUI sends the link, and whether
    /// the person sees it is up to tmux and the terminals attached.
    @MainActor
    static func hyperlinksAnswer(environment: [String: String]) -> Answer {
        let program = TerminalClient.effective.program
        let evidence: HostEvidence =
            switch program {
            case .tmux: .unknown
            case .unidentified: .unidentified
            case .appleTerminal: .known(by: surveyed(program, version: "455.1"))
            case .iTerm2: .known(by: surveyed(program, version: "3.6.11"))
            case .ghostty: .known(by: surveyed(program, version: "1.3.1"))
            case .warp: .known(by: surveyed(program, version: "v0.2026.08.26"))
            case .gnomeTerminal: .known(by: surveyed(program, version: "3.56.2"))
            case .xtermJS: .known(by: surveyed(program, version: "6.0.0"))
            case .windowsTerminal: .known(by: surveyed(program, version: "1.25"))
            case .windowsConsole: .known(by: surveyed(program, version: "26300"))
            }
        return answer(
            uses: TerminalClient.hyperlinksSupported,
            forced: isForced(override: TerminalClient.hyperlinkSupport, variable: "TUI_HYPERLINKS", in: environment),
            evidence: evidence)
    }

    /// The clipboard ladder (`TerminalClient.clipboardWrites`): honoured is
    /// supported, unconfirmed undetermined, unsupported unsupported — but on a
    /// terminal TUI did not identify, or whose row is not known
    /// (``hostIntegrationEvidence(_:for:)``), which the table answers "no" for
    /// safety. Under tmux, unless forced, undetermined without asking: tmux's
    /// options decide at each copy, and asking them costs a subprocess.
    @MainActor
    static func clipboardWritesAnswer(program: TerminalClient.Program, environment: [String: String]) -> Answer {
        clipboardWritesAnswer(
            program: program, writes: TerminalClient.clipboardWrites,
            forced: isForced(override: TerminalClient.clipboardWriteSupport, variable: "TUI_OSC52", in: environment))
    }

    /// The ladder behind ``clipboardWritesAnswer(program:environment:)``,
    /// posed on its inputs: `writes`, what the clipboard ladder decided, and
    /// `forced`, whether the app or `TUI_OSC52` decided it.
    static func clipboardWritesAnswer(
        program: TerminalClient.Program, writes: TerminalClient.ClipboardWriteSupport, forced: Bool
    ) -> Answer {
        if program == .tmux, !forced { return .undetermined }
        switch writes {
        case .honoured:
            return answer(uses: true, forced: forced, evidence: hostIntegrationEvidence(program, for: .clipboardWrites))
        case .unconfirmed: return .undetermined
        case .unsupported:
            return answer(
                uses: false, forced: forced, evidence: hostIntegrationEvidence(program, for: .clipboardWrites))
        }
    }

    /// How far the tables of what a terminal does with notifications
    /// (`TerminalClient.honoursNotifications`), progress reports
    /// (`honoursProgressReports`) and clipboard writes
    /// (`TerminalClient.support(of:)`) reach `program`: every host they name
    /// but xterm.js. There each is the page's to handle (an `OSC 9` handler
    /// of its own, its clipboard addon), which nothing can see, and the
    /// survey measured none of them ("What TUI does about it —
    /// `TerminalClient.Program.xtermJS`"). TUI sends none of the three
    /// there, and says it does not know whether the person would see one.
    ///
    /// Each row is known `by` the survey's measurement where it has one
    /// (every clipboard row; notifications on iTerm2, Ghostty and tmux; the
    /// progress bar under tmux), and else by the terminal's documentation,
    /// second hand.
    static func hostIntegrationEvidence(
        _ program: TerminalClient.Program, for feature: Feature
    ) -> HostEvidence {
        switch program {
        case .appleTerminal, .iTerm2, .ghostty, .warp, .gnomeTerminal, .windowsTerminal, .windowsConsole, .tmux:
            .known(by: hostIntegrationProvenance(program, for: feature))
        case .xtermJS: .unknown
        case .unidentified: .unidentified
        }
    }

    /// The record behind a row of ``hostIntegrationEvidence(_:for:)``.
    private static func hostIntegrationProvenance(
        _ program: TerminalClient.Program, for feature: Feature
    ) -> Provenance {
        switch (feature, program) {
        case (.clipboardWrites, .appleTerminal): surveyed(program, version: "455.1")
        case (.clipboardWrites, .iTerm2): surveyed(program, version: "3.7.6", date: "2026-10-19")
        case (.clipboardWrites, .ghostty): surveyed(program, version: "1.3.1", date: "2026-10-19")
        case (.clipboardWrites, .warp): surveyed(program, version: "v0.2026.09.30")
        case (.clipboardWrites, .gnomeTerminal): surveyed(program, version: "3.56.2", date: "2026-10-23")
        case (.clipboardWrites, .tmux): surveyed(program, version: "3.7c")
        case (.clipboardWrites, _): surveyed(program)
        case (.notifications, .iTerm2): surveyed(program, version: "3.7.6", date: "2026-11-10")
        case (.notifications, .ghostty): surveyed(program, version: "1.4.0", date: "2026-11-10")
        case (_, .tmux): surveyed(program, version: "3.7c", date: "2026-10-19")
        default: documented(program)
        }
    }

    // The pointer-shape table: decisions O12.
    /// How far the pointer-shape table reaches `program`: the
    /// hosts it documents, Apple Terminal and Warp, which document none, and
    /// not GNOME Terminal or tmux, whose rows are unmeasured. iTerm2's and
    /// Ghostty's rows are measured; Apple Terminal's and Warp's are their
    /// documentation's.
    static func pointerShapesEvidence(_ program: TerminalClient.Program) -> HostEvidence {
        switch program {
        case .iTerm2: .known(by: surveyed(program, version: "3.7.6"))
        case .ghostty: .known(by: surveyed(program, version: "1.3.1"))
        case .appleTerminal, .warp: .known(by: documented(program))
        case .gnomeTerminal, .xtermJS, .windowsTerminal, .windowsConsole, .tmux: .unknown
        case .unidentified: .unidentified
        }
    }

    /// What a progress bar that does not show says of the terminal, for
    /// ``Feature/progressReports``, which is supported where it shows:
    /// unsupported where `TUI_PROGRESS` turned it off, on a terminal TUI
    /// knows draws none, and under tmux, which was asked about the terminals
    /// attached; undetermined on a terminal TUI did not identify, and on
    /// xterm.js, whose page may draw one (``hostIntegrationEvidence(_:for:)``).
    static func progressAbsence(program: TerminalClient.Program, environment: [String: String]) -> Answer {
        answer(
            uses: false, forced: isForced(override: nil, variable: "TUI_PROGRESS", in: environment),
            evidence: hostIntegrationEvidence(program, for: .progressReports))
    }

    /// Where a progress bar that shows is known from: the person's
    /// `TUI_PROGRESS=1`, the terminals attached to tmux, which were asked,
    /// or the table's row for `program`.
    static func progressPresence(program: TerminalClient.Program, environment: [String: String]) -> Provenance {
        if isForced(override: nil, variable: "TUI_PROGRESS", in: environment) { return .configured }
        if program == .tmux { return .queried }
        return hostIntegrationProvenance(program, for: .progressReports)
    }
}
