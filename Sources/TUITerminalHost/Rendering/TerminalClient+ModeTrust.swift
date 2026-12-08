//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalClient+ModeTrust.swift
//
//  Taking a terminal at its word about the DEC private modes it recognises,
//  unless TUI has measured it answering wrongly (owner, 2026-12-07,
//  TERM-MODES-TRUST: "if we don't know that it's buggy and it does respond to
//  our query and does claim something, we should take it on its word by
//  default").
//
//  Created by Wade Tregaskis
//  License: MIT

extension TerminalClient {
    /// What TUI takes a DEC private mode to do on this terminal, and on whose
    /// word.
    ///
    /// The terminal's DECRQM answer by default (``TerminalCapabilities/Provenance/queried``):
    /// `1`, `2` and `3` say it recognises the mode, `0` and `4` that asking
    /// for it achieves nothing. Where TUI has measured this terminal answering
    /// that mode wrongly (``modeOverrides``), the measurement instead
    /// (``TerminalCapabilities/Provenance/measured(_:)``).
    package struct ModeVerdict: Hashable, Sendable {
        /// Whether setting the mode does what it says.
        package var supported: Bool
        /// Whose word that is.
        package var provenance: TerminalCapabilities.Provenance

        package init(supported: Bool, provenance: TerminalCapabilities.Provenance) {
            self.supported = supported
            self.provenance = provenance
        }
    }

    /// A measured record of a terminal answering DECRQM wrongly for one mode:
    /// what it really does, which beats what it says.
    package struct ModeOverride: Hashable, Sendable {
        /// The terminal, by its profile's ``Profile/id`` (a modelled
        /// program's raw value, `iTerm2`, or a profile's own, `wezterm`).
        package var terminal: String
        /// The start of the XTVERSION reply of the versions it holds for, or
        /// `nil` for every version: a record of one version holds for the
        /// later ones until one is measured to answer rightly.
        package var versionPrefix: String?
        /// The mode it is about.
        package var mode: Int
        /// What setting the mode was measured to do.
        package var supported: Bool
        /// The measurement.
        package var record: TerminalCapabilities.Record

        package init(
            terminal: String, versionPrefix: String? = nil, mode: Int, supported: Bool,
            record: TerminalCapabilities.Record
        ) {
            self.terminal = terminal
            self.versionPrefix = versionPrefix
            self.mode = mode
            self.supported = supported
            self.record = record
        }

        /// Whether this holds for the terminal profiled `profileID` that
        /// answered XTVERSION with `version` (`nil` where it was not asked).
        package func holds(forProfile profileID: String, version: String?) -> Bool {
            guard terminal == profileID else { return false }
            guard let versionPrefix else { return true }
            return version?.hasPrefix(versionPrefix) == true
        }
    }

    // The measurements: `Documentation/Terminals/Terminal compatibility survey.md`.
    /// Every DECRQM answer TUI has measured to be wrong, each with its
    /// measurement.
    ///
    /// Of the modes asked at startup (2004, 2026, 2027, 2031, 2048), no
    /// measured terminal has been caught answering wrongly: none is here.
    /// These two are of modes TUI does not ask, kept so that a mode added to
    /// the startup question is not taken on a word already known false.
    package static let modeOverrides: [ModeOverride] = [
        // Answers `4`, permanently reset, for SGR-Pixels mouse, every time,
        // and reports pixel positions anyway: 24 of 24 clicks right
        // (`pixel_mouse_probe.py`; survey, "SGR-Pixels mouse").
        ModeOverride(
            terminal: Program.iTerm2.rawValue, mode: 1016, supported: true,
            record: TerminalCapabilities.Record(
                source: "Tools/TerminalProbes/pixel_mouse_probe.py", terminal: "iTerm2", terminalVersion: "3.7.6",
                date: "2026-11-01")),
        // Answers `0`, not recognised, for the alternate screen, which it has:
        // `advance_probe.py` ran on it (survey, "Measured, not modelled").
        ModeOverride(
            terminal: "wezterm", mode: 1049, supported: true,
            record: TerminalCapabilities.Record(
                source: "Tools/TerminalProbes core probe set", terminal: "WezTerm",
                terminalVersion: "20240203-110809-5046fc22", date: "2026-12-06")),
    ]

    /// What TUI takes each answered mode to do: `answers`' word (DECRPM
    /// values by mode), unless one of `overrides` holds for this terminal.
    /// A value DECRPM does not define is no claim, and has no verdict.
    package static func modeVerdicts(
        answers: [Int: Int], profileID: String, version: String?, overrides: [ModeOverride] = modeOverrides
    ) -> [Int: ModeVerdict] {
        var verdicts: [Int: ModeVerdict] = [:]
        for (mode, value) in answers {
            let claim: Bool
            switch value {
            case 1, 2, 3: claim = true
            case 0, 4: claim = false
            default: continue
            }
            if let override = overrides.first(where: { $0.mode == mode && $0.holds(forProfile: profileID, version: version) }),
                override.supported != claim
            {
                verdicts[mode] = ModeVerdict(supported: override.supported, provenance: .measured(override.record))
            } else {
                verdicts[mode] = ModeVerdict(supported: claim, provenance: .queried)
            }
        }
        return verdicts
    }

    /// What TUI took each mode the terminal answered at startup to do
    /// (``modeVerdicts(answers:profileID:version:overrides:)`` of
    /// ``answeredModes``): what drives the features those modes are. Empty
    /// where nothing was asked or answered. Written once, by the app's
    /// startup colour exchange.
    @MainActor package static var modeVerdicts: [Int: ModeVerdict] = [:]

    /// Whether the terminal said, or TUI measured, that `mode` does nothing
    /// here: `false` where it answered otherwise, and where it was not asked.
    /// What turns off a mode TUI otherwise sets unasked.
    @MainActor package static func modeIsUnsupported(_ mode: Int) -> Bool {
        modeVerdicts[mode]?.supported == false
    }
}
