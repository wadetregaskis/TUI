//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalClient+Profile.swift
//
//  Which terminal TUI names, measured or known only second hand, and what
//  is known of it (owner rulings TERM-ONBOARD-1 and -3, 2026-12-06).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

// MARK: - Profile

extension TerminalClient {
    /// A terminal TUI can name, and how it knows it: one it has measured,
    /// whose ``Program`` it applies, or one it knows only from what others
    /// have published about it.
    ///
    /// ``Program`` is the closed set of terminals TUI has measured, each a
    /// model of how that terminal advances the cursor and what TUI repairs
    /// there; it grows only when TUI measures another. A profile is open: the
    /// table of terminals known second hand grows to dozens without a new
    /// model, because naming a terminal second hand applies none. Every such
    /// profile has ``program`` ``Program/unidentified``, so TUI repairs
    /// nothing there, exactly as for a terminal it cannot name — a source
    /// that misjudged a defect would otherwise break good output.
    ///
    /// What a second-hand profile adds is what its sources say the terminal
    /// draws, used only where TUI judged a source's method sound for that
    /// feature (`Documentation/Terminals/Second-hand terminal sources.md`),
    /// and always marked ``TerminalCapabilities/Provenance/secondHand(_:)``:
    /// **unverified by TUI**.
    ///
    /// ```swift
    /// let profile = TerminalClient.current.profile
    /// if profile.isSecondHand {
    ///     print("\(profile.name) (known second hand, unverified)")
    /// }
    /// ```
    public struct Profile: Hashable, Sendable, Identifiable {
        /// A stable identifier: the program's raw value for a measured
        /// terminal (`appleTerminal`), the source's for one known second hand
        /// (`kitty`, `wezterm`).
        public let id: String

        /// The terminal's name, as a person would say it.
        public let name: String

        /// The model TUI applies: the measured program, and
        /// ``Program/unidentified`` for every profile known second hand.
        public let program: Program

        /// How TUI knows this terminal: ``TerminalCapabilities/Provenance/measured(_:)``
        /// for a program it measured, ``TerminalCapabilities/Provenance/secondHand(_:)``
        /// for one it knows from another project's table, and
        /// ``TerminalCapabilities/Provenance/unknown`` where it named none.
        public let identification: TerminalCapabilities.Provenance

        /// What identifies a terminal known second hand. Empty for a measured
        /// one, which ``TerminalHost/hostProgram(environment:)`` names.
        package let fingerprint: Fingerprint

        /// What the sources say this terminal draws, each with its record.
        /// Only the features ``TerminalCapabilities/Feature/secondHandSettled``
        /// names are ever taken from here.
        package let facts: [Fact]

        package init(
            id: String, name: String, program: Program, identification: TerminalCapabilities.Provenance,
            fingerprint: Fingerprint = Fingerprint(), facts: [Fact] = []
        ) {
            self.id = id
            self.name = name
            self.program = program
            self.identification = identification
            self.fingerprint = fingerprint
            self.facts = facts
        }

        /// Whether TUI knows this terminal only second hand: named by another
        /// project's table, unverified by TUI, and repaired nowhere.
        public var isSecondHand: Bool {
            if case .secondHand = identification { return true }
            return false
        }

        /// The profile of a measured program, or of no terminal at all for
        /// ``Program/unidentified``.
        public static func measured(_ program: Program) -> Self {
            guard program != .unidentified else {
                return Self(id: program.rawValue, name: program.name, program: program, identification: .unknown)
            }
            return Self(
                id: program.rawValue, name: program.name, program: program,
                identification: .measured(
                    TerminalCapabilities.Record(
                        source: "Terminal compatibility survey", terminal: program.name)))
        }
    }

    /// What identifies a terminal known second hand: the strings it sets or
    /// answers with that name it and no other.
    package struct Fingerprint: Hashable, Sendable {
        /// `TERM_PROGRAM` (or `TUI_TERM_PROGRAM`) values that name it.
        package var termPrograms: [String]

        /// `TERM` values that name it exactly.
        package var termTypes: [String]

        /// Variables it sets in its children, any non-empty value naming it.
        /// Inherited by a terminal started from this one, so the weakest.
        package var variables: [String]

        /// Prefixes of its XTVERSION reply (`kitty(`): the terminal's own
        /// answer, so as strong as `TERM_PROGRAM`.
        package var versionPrefixes: [String]

        package init(
            termPrograms: [String] = [], termTypes: [String] = [], variables: [String] = [],
            versionPrefixes: [String] = []
        ) {
            self.termPrograms = termPrograms
            self.termTypes = termTypes
            self.variables = variables
            self.versionPrefixes = versionPrefixes
        }

        /// How strongly `environment` (with `name`, what
        /// ``TerminalHost/hostProgram(environment:)`` found) and `versionReply`
        /// name this terminal: 3 for its own name (`TERM_PROGRAM`, the
        /// override, XTVERSION), 2 for its `TERM`, 1 for a variable of its
        /// own, 0 for nothing.
        package func strength(name: String?, environment: [String: String], versionReply: String?) -> Int {
            if let name, termPrograms.contains(name) { return 3 }
            if let versionReply, versionPrefixes.contains(where: versionReply.hasPrefix) { return 3 }
            if let termType = environment["TERM"], termTypes.contains(termType) { return 2 }
            if variables.contains(where: { environment[$0]?.isEmpty == false }) { return 1 }
            return 0
        }
    }

    /// One thing a source says a terminal does: `feature` is `status`, by
    /// `record`.
    package struct Fact: Hashable, Sendable {
        package var feature: TerminalCapabilities.Feature
        package var status: TerminalCapabilities.Status
        package var record: TerminalCapabilities.Record

        package init(
            _ feature: TerminalCapabilities.Feature, _ status: TerminalCapabilities.Status,
            record: TerminalCapabilities.Record
        ) {
            self.feature = feature
            self.status = status
            self.record = record
        }
    }
}

// MARK: - Names

extension TerminalClient.Program {
    /// The terminal's name, as a person would say it.
    public var name: String {
        switch self {
        case .appleTerminal: "Apple Terminal"
        case .iTerm2: "iTerm2"
        case .ghostty: "Ghostty"
        case .warp: "Warp"
        case .gnomeTerminal: "GNOME Terminal"
        case .xtermJS: "xterm.js"
        case .windowsTerminal: "Windows Terminal"
        case .windowsConsole: "Windows console (conhost)"
        case .tmux: "tmux"
        case .unidentified: "unidentified"
        }
    }
}

// MARK: - Finding the profile

extension TerminalHost {
    /// The profile of the terminal `environment` names, among `profiles`
    /// known second hand where it names no measured one.
    ///
    /// A measured program always wins: second-hand data never overrides
    /// TUI's own measurement. Then the profile whose fingerprint names the
    /// terminal most strongly (``TerminalClient/Fingerprint/strength(name:environment:versionReply:)``);
    /// two equally strong name nothing, as ambiguity is not evidence. Inside a
    /// session keeper the environment names the terminal outside, so nothing
    /// there names a second-hand one either, unless `TUI_TERM_PROGRAM` does.
    ///
    /// - Parameter versionReply: the terminal's XTVERSION reply, where it was
    ///   asked and answered.
    package static func detectProfile(
        environment: [String: String], versionReply: String? = nil,
        among profiles: [TerminalClient.Profile] = TerminalClient.Profile.secondHand
    ) -> TerminalClient.Profile {
        let program = detectProgram(environment: environment)
        guard program == .unidentified else { return .measured(program) }
        let forced = environment["TUI_TERM_PROGRAM"]?.isEmpty == false
        guard forced || !isInsideSessionKeeper(environment: environment) else { return .measured(.unidentified) }
        let name = hostProgram(environment: environment)
        var best: (profile: TerminalClient.Profile, strength: Int)?
        var tied = false
        for profile in profiles {
            let strength = profile.fingerprint.strength(
                name: name, environment: environment, versionReply: versionReply)
            guard strength > 0 else { continue }
            if strength > best?.strength ?? 0 {
                (best, tied) = ((profile, strength), false)
            } else if strength == best?.strength {
                tied = true
            }
        }
        guard let best, !tied else { return .measured(.unidentified) }
        return best.profile
    }

    /// The profile of the terminal hosting this process, from its
    /// environment.
    package static var profile: TerminalClient.Profile {
        detectProfile(environment: ProcessInfo.processInfo.environment)
    }
}
