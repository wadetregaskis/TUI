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
    // WezTerm, Rio, Contour and Tabby were measured 2026-12-06. Which second-hand
    // sources are judged sound: `Documentation/Terminals/Second-hand terminal sources.md`.
    /// A terminal TUI can name, and how it knows it: one it has measured and
    /// modelled, whose ``Program`` it applies; one it has measured with its
    /// probes but not modelled; or one it knows only from what others have
    /// published about it.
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
    /// A terminal measured but not modelled (WezTerm, Rio, Contour and
    /// Tabby) is named the same way: its identification is
    /// ``TerminalCapabilities/Provenance/measured(_:)``, its ``program`` is
    /// ``Program/unidentified``, and its probes' answers are recorded for
    /// diagnostics. A cursor report says how far a terminal advanced, not
    /// what it painted, so no width repair follows from them either.
    ///
    /// What a second-hand profile adds is what its sources say the terminal
    /// draws, used only where TUI judged a source's method sound for that
    /// feature, and always marked ``TerminalCapabilities/Provenance/secondHand(_:)``:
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
        /// ``Program/unidentified`` for every profile it has no model of.
        public let program: Program

        // Not public. How TUI knows a capability is its own book-keeping, and changes as terminals are
        // measured. Could be public, perhaps as a simpler first-hand or second-hand answer, if an app needs to
        // say how sure TUI is.
        /// How TUI knows this terminal: ``TerminalCapabilities/Provenance/measured(_:)``
        /// for one it measured, modelled or not, ``TerminalCapabilities/Provenance/secondHand(_:)``
        /// for one it knows from another project's table, and
        /// ``TerminalCapabilities/Provenance/unknown`` where it named none.
        package let identification: TerminalCapabilities.Provenance

        /// What identifies a terminal TUI has no model of. Empty for a modelled
        /// one, which ``TerminalHost/hostProgram(environment:)`` names.
        package let fingerprint: Fingerprint

        /// What the sources say this terminal draws, each with its record.
        /// Only the features ``TerminalCapabilities/Feature/secondHandSettled``
        /// names are ever taken from here.
        package let facts: [Fact]

        /// What TUI's own probes saw, for a terminal measured but not
        /// modelled: each query and its answer, under ``identification``'s
        /// record. Shown, never acted on: what a probe can ask, TUI asks the
        /// terminal in front of it instead.
        package let observations: [Observation]

        package init(
            id: String, name: String, program: Program, identification: TerminalCapabilities.Provenance,
            fingerprint: Fingerprint = Fingerprint(), facts: [Fact] = [], observations: [Observation] = []
        ) {
            self.id = id
            self.name = name
            self.program = program
            self.identification = identification
            self.fingerprint = fingerprint
            self.facts = facts
            self.observations = observations
        }

        /// Whether TUI knows this terminal only second hand: named by another
        /// project's table, unverified by TUI, and repaired nowhere.
        public var isSecondHand: Bool {
            if case .secondHand = identification { return true }
            return false
        }

        /// The profile of a measured program, or of no terminal at all for
        /// ``Program/unidentified``.
        package static func measured(_ program: Program) -> Self {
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

    /// What identifies a terminal TUI has no model of: the strings it sets or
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

        /// Its Device Attributes replies, DA1 and DA2 verbatim, each pair as
        /// one version answered: the terminal's own answer, but a DA2 is
        /// shared by every terminal built on one emulator (xterm.js's
        /// `ESC[>0;276;0c`), so only the pair counts, and as strongly as
        /// `TERM`.
        package var deviceAttributes: [DeviceAttributes]

        package init(
            termPrograms: [String] = [], termTypes: [String] = [], variables: [String] = [],
            versionPrefixes: [String] = [], deviceAttributes: [DeviceAttributes] = []
        ) {
            self.termPrograms = termPrograms
            self.termTypes = termTypes
            self.variables = variables
            self.versionPrefixes = versionPrefixes
            self.deviceAttributes = deviceAttributes
        }

        /// How strongly `environment` (with `name`, what
        /// ``TerminalHost/hostProgram(environment:)`` found) and the startup
        /// exchange's `identity` name this terminal: 5 for the person's
        /// `TUI_TERM_PROGRAM`, 4 for its XTVERSION reply, 3 for its
        /// `TERM_PROGRAM`, 2 for its `TERM` or its Device Attributes, 1 for a
        /// variable of its own, 0 for nothing. The reply outranks
        /// `TERM_PROGRAM` because a terminal that sets none inherits the one
        /// it was started in, and the person outranks both.
        package func strength(name: String?, environment: [String: String], identity: TerminalIdentity?) -> Int {
            if let name, termPrograms.contains(name) { return environment["TUI_TERM_PROGRAM"] == name ? 5 : 3 }
            if let version = identity?.version, versionPrefixes.contains(where: version.hasPrefix) { return 4 }
            if let termType = environment["TERM"], termTypes.contains(termType) { return 2 }
            if let identity, deviceAttributes.contains(where: { $0.matches(identity) }) { return 2 }
            if variables.contains(where: { environment[$0]?.isEmpty == false }) { return 1 }
            return 0
        }

        /// Whether the terminal's XTVERSION reply says it is not this one:
        /// it answered, this terminal's own reply is known, and the answer is
        /// not it. The reply is the terminal's own word, where `TERM_PROGRAM`
        /// and a terminal's variables may be inherited from the one it was
        /// started in.
        package func isContradicted(by identity: TerminalIdentity?) -> Bool {
            guard let version = identity?.version, !versionPrefixes.isEmpty else { return false }
            return !versionPrefixes.contains(where: version.hasPrefix)
        }
    }

    /// A terminal's two Device Attributes replies, verbatim (`ESC[?62;4;9;22c`,
    /// `ESC[>0;276;0c`).
    package struct DeviceAttributes: Hashable, Sendable {
        package var primary: String
        package var secondary: String

        package init(primary: String, secondary: String) {
            self.primary = primary
            self.secondary = secondary
        }

        /// Whether `identity` answered both, exactly.
        package func matches(_ identity: TerminalIdentity) -> Bool {
            identity.primaryAttributes == primary && identity.secondaryAttributes == secondary
        }
    }

    /// One query TUI's probes asked a terminal it has no model of, and the
    /// answer (`DECRQM 2026`, `recognised, reset`).
    package struct Observation: Hashable, Sendable {
        package var query: String
        package var answer: String

        package init(_ query: String, _ answer: String) {
            self.query = query
            self.answer = answer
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
    /// The profile of the terminal `environment` and the startup exchange
    /// name, among `profiles` of terminals TUI has no model of, where they
    /// name no modelled one.
    ///
    /// A modelled program always wins: no profile overrides it. Then the
    /// profile whose fingerprint names the terminal most strongly
    /// (``TerminalClient/Fingerprint/strength(name:environment:identity:)``),
    /// and of two equally strong, the better known: TUI's own measurement
    /// before another project's. Two equally strong and equally known name
    /// nothing, as ambiguity is not evidence. Inside a session keeper the
    /// environment names the terminal outside, so nothing there names a
    /// profile either, unless `TUI_TERM_PROGRAM` does.
    ///
    /// A profile the terminal's XTVERSION reply contradicts
    /// (``TerminalClient/Fingerprint/isContradicted(by:)``) is not named,
    /// whatever the environment says: the reply wins over a `TERM_PROGRAM`
    /// inherited from the terminal this one was started in. Not over
    /// `TUI_TERM_PROGRAM`, which the person set.
    ///
    /// - Parameter identity: the startup exchange's answers, where it ran,
    ///   which correct `environment` first
    ///   (``environment(_:answeredBy:among:)``).
    package static func detectProfile(
        environment: [String: String], identity: TerminalIdentity? = nil,
        among profiles: [TerminalClient.Profile] = TerminalClient.Profile.probed + TerminalClient.Profile.secondHand
    ) -> TerminalClient.Profile {
        profile(
            named: Self.environment(environment, answeredBy: identity, among: profiles), identity: identity,
            among: profiles)
    }

    /// ``detectProfile(environment:identity:among:)``, once `environment` holds
    /// nothing the terminal's answer contradicts.
    private static func profile(
        named environment: [String: String], identity: TerminalIdentity?, among profiles: [TerminalClient.Profile]
    ) -> TerminalClient.Profile {
        let program = detectProgram(environment: environment)
        guard program == .unidentified else { return .measured(program) }
        let forced = environment["TUI_TERM_PROGRAM"]?.isEmpty == false
        guard forced || !isInsideSessionKeeper(environment: environment) else { return .measured(.unidentified) }
        let name = hostProgram(environment: environment)
        // Ranked by strength, then by how the profile is known (trust < 8).
        var best: (profile: TerminalClient.Profile, rank: Int)?
        var tied = false
        for profile in profiles {
            if !forced, profile.fingerprint.isContradicted(by: identity) { continue }
            let strength = profile.fingerprint.strength(name: name, environment: environment, identity: identity)
            guard strength > 0 else { continue }
            let rank = strength * 8 + profile.identification.trust
            if rank > best?.rank ?? 0 {
                (best, tied) = ((profile, rank), false)
            } else if rank == best?.rank {
                tied = true
            }
        }
        guard let best, !tied else { return .measured(.unidentified) }
        return best.profile
    }

    /// The name the environment gave a terminal whose own answer says it is
    /// another: one inherited from the terminal this one was started in. `nil`
    /// where the answer agrees, where there is none, and where the person
    /// named the terminal (`TUI_TERM_PROGRAM`).
    ///
    /// The environment names a terminal TUI has a model of, and the answer
    /// takes that name out; or it names a profile whose own XTVERSION reply is
    /// known and is not this one; or the reply names a profile the
    /// environment's name is not. The answer wins
    /// (``environment(_:answeredBy:among:)``), and diagnostics say so.
    package static func inheritedName(
        environment: [String: String], identity: TerminalIdentity?,
        among profiles: [TerminalClient.Profile] = TerminalClient.Profile.probed + TerminalClient.Profile.secondHand
    ) -> String? {
        guard environment["TUI_TERM_PROGRAM"]?.isEmpty != false else { return nil }
        let program = detectProgram(environment: environment)
        guard program == .unidentified else {
            let answered = Self.environment(environment, answeredBy: identity, among: profiles)
            return detectProgram(environment: answered) == program ? nil : program.termProgramName
        }
        guard identity?.version != nil, let name = hostProgram(environment: environment) else { return nil }
        let named = profiles.filter { $0.fingerprint.termPrograms.contains(name) }
        if named.contains(where: { $0.fingerprint.isContradicted(by: identity) }) { return name }
        let answered = profile(named: environment, identity: identity, among: profiles)
        let namedByReply = answered.fingerprint.strength(name: nil, environment: [:], identity: identity) == 4
        return namedByReply && !answered.fingerprint.termPrograms.contains(name) ? name : nil
    }

    /// The profile of the terminal hosting this process, from its
    /// environment and the startup exchange's answers.
    package static var profile: TerminalClient.Profile {
        detectProfile(environment: ProcessInfo.processInfo.environment, identity: startupIdentity)
    }
}
