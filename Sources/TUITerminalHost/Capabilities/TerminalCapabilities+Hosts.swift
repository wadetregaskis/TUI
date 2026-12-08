//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalCapabilities+Hosts.swift
//
//  What TUI's tables of terminals settle, and how a feature's switches
//  and its table combine into one answer.
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - The text decorations' table

extension TerminalCapabilities {
    // The owner read `line_style_card.py` on the four macOS terminals on 2026-10-18;
    // Windows Terminal and conhost were read on 2026-11-16.
    /// What the table of measured terminals says of `program`'s text
    /// decorations, every other feature undetermined.
    ///
    /// The terminals whose line styles have been read are settled, from
    /// `TerminalHost.lineStyles(for:)`, which is what the renderer reduces a
    /// style by, so the two cannot disagree: the four read with
    /// `line_style_card.py`, xterm.js (the survey's xterm.js table, read off
    /// its Text Styles page), and Windows Terminal and conhost. The
    /// strikethrough is from the same readings, where Apple Terminal and
    /// conhost alone drew none. Every other terminal is undetermined: GNOME
    /// Terminal has not been read, an unidentified one cannot be, and tmux draws a style in each
    /// terminal attached that can and a plain line in the others. See
    /// *Terminal compatibility survey*, "Underline shapes and colours".
    package static func textDecorations(of program: TerminalClient.Program) -> Self {
        guard let record = lineStyleRecord(of: program) else { return nothingKnown }
        let styles = TerminalHost.lineStyles(for: program)
        let measured = Provenance.measured(record)
        return nothingKnown
            .settling(.doubleUnderline, drawn: styles.doubleUnderline, by: measured)
            .settling(.patternedUnderline, drawn: styles.patternedUnderlines, by: measured)
            .settling(.underlineColor, drawn: styles.underlineColour, by: measured)
            .settling(
                .strikethrough, drawn: program != .appleTerminal && program != .windowsConsole, by: measured)
            .settling(.strikethroughColor, drawn: styles.strikethroughColour, by: measured)
    }

    /// What the table says of the text decorations of the terminal `profile`
    /// names: the measured table's row for a measured program, and for one
    /// known second hand what its sources say (``secondHand(_:)``).
    package static func textDecorations(of profile: TerminalClient.Profile) -> Self {
        profile.isSecondHand ? secondHand(profile) : textDecorations(of: profile.program)
    }

    // The owner's reading of `line_style_card.py` (2026-10-18) and the Windows
    // round (2026-11-16).
    /// The reading behind the table's row for `program`'s text decorations,
    /// or `nil` where it has none: the reading of `line_style_card.py`, on
    /// the macOS terminals and on Windows, and the survey's xterm.js table.
    package static func lineStyleRecord(of program: TerminalClient.Program) -> Record? {
        let version: String?
        let date: String?
        switch program {
        case .appleTerminal: (version, date) = ("455.1", "2026-10-18")
        case .iTerm2: (version, date) = ("3.7", "2026-10-18")
        case .ghostty: (version, date) = ("1.3.1", "2026-10-18")
        case .warp: (version, date) = ("v0.2026.10.14", "2026-10-18")
        case .xtermJS: (version, date) = ("6.0.0", nil)
        case .windowsTerminal: (version, date) = ("1.24.12741.0", "2026-11-16")
        case .windowsConsole: (version, date) = ("26300", "2026-11-16")
        case .gnomeTerminal, .tmux, .unidentified: return nil
        }
        return Record(source: "line_style_card.py", terminal: program.name, terminalVersion: version, date: date)
    }

    /// These capabilities with `features` supported where `drawn`, else
    /// unsupported, known `by` what `provenance` says.
    package func settling(_ features: Feature, drawn: Bool, by provenance: Provenance) -> Self {
        settling(features, as: drawn ? .supported : .unsupported, by: provenance)
    }
}

// MARK: - Second hand

extension TerminalCapabilities.Feature {
    // See `Documentation/Terminals/Second-hand terminal sources.md`.
    /// The features a second-hand source may settle, either way: the text
    /// decorations whose screenshot verdicts (terminfo.dev's, of real
    /// terminals) agreed with TUI's own readings where both exist. Not the
    /// double underline, tested as `21` where TUI sends `4:2`, nor the
    /// strikethrough's colour, which no source tests.
    package static let secondHandSettled: Self = [.patternedUnderline, .underlineColor, .strikethrough]
}

extension TerminalCapabilities {
    /// What `profile`'s sources say its terminal draws, of the features a
    /// second-hand source may settle (``Feature/secondHandSettled``), each
    /// ``Provenance/secondHand(_:)``; every other feature, and every feature
    /// of a profile not known second hand, undetermined.
    package static func secondHand(_ profile: TerminalClient.Profile) -> Self {
        guard profile.isSecondHand else { return nothingKnown }
        var known = nothingKnown
        for fact in profile.facts
        where !fact.feature.isEmpty && Feature.secondHandSettled.isSuperset(of: fact.feature) {
            known = known.settling(fact.feature, as: fact.status, by: .secondHand(fact.record))
        }
        return known
    }
}

// MARK: - A switch, then a table

extension TerminalCapabilities {
    /// How far a table of terminals reaches the one in front of the person,
    /// for one feature.
    package enum HostEvidence: Sendable {
        /// The table's row for this terminal is measured or documented: what
        /// TUI decided is the answer, known `by` what the provenance says
        /// (measured, or second hand where the row is the terminal's
        /// documentation).
        case known(by: Provenance)
        /// The terminal is named but its row is not known: nobody has
        /// measured it, or what the person sees depends on something TUI
        /// cannot ask (the terminals attached to tmux).
        case unknown
        /// The terminal was not identified. Where something else recognised
        /// it (kitty by its variables, say) TUI uses the feature, and it is
        /// supported, from that terminal's documentation, second hand;
        /// otherwise nobody knows.
        case unidentified
    }

    /// The answer for a feature TUI turns on or off by a ladder — an app's
    /// override, then the user's `TUI_*` switch, then a table of
    /// terminals: `uses`, whether it ended up on; `forced`, whether the
    /// override or the switch decided it; `evidence`, how far the table
    /// reaches this terminal.
    ///
    /// A forced answer is settled whichever terminal this is: on, the app or
    /// the person says it works; off, TUI does not send it.
    package static func answer(uses: Bool, forced: Bool, evidence: HostEvidence) -> Answer {
        if forced { return Answer(uses ? .supported : .unsupported, by: .configured) }
        switch evidence {
        case .known(let provenance): return Answer(uses ? .supported : .unsupported, by: provenance)
        case .unknown: return .undetermined
        case .unidentified: return uses ? Answer(.supported, by: .secondHand(documentedByItself)) : .undetermined
        }
    }

    /// The record behind a feature TUI uses on a terminal it did not
    /// identify but something else recognised, kitty by its variables say:
    /// that terminal's documentation, read by TUI and not measured.
    package static let documentedByItself = Record(source: "the terminal's documentation")

    /// The provenance of a row of a table of terminals that TUI measured:
    /// `program`'s, from the survey, at `version` where the row names one.
    package static func surveyed(
        _ program: TerminalClient.Program, version: String? = nil, date: String? = nil
    ) -> Provenance {
        .measured(
            Record(
                source: "Terminal compatibility survey", terminal: program.name, terminalVersion: version, date: date))
    }

    /// The provenance of a row of a table of terminals read from `program`'s
    /// own documentation, which TUI has not measured: second hand.
    package static func documented(_ program: TerminalClient.Program) -> Provenance {
        .secondHand(Record(source: "the terminal's documentation", terminal: program.name))
    }

    /// Whether the app's `override` or the user's `TUI_*` switch
    /// `variable`, set to `1` or `0` in `environment`, decides a feature — the
    /// two rungs every ladder here starts with.
    package static func isForced(override: Bool?, variable: String, in environment: [String: String]) -> Bool {
        override != nil || environment[variable] == "1" || environment[variable] == "0"
    }
}
