//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalCapabilities+Provenance.swift
//
//  Where each answer about the terminal came from, and so how far it can be
//  trusted (owner rulings TERM-ONBOARD-1 and -3, 2026-12-06).
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Provenance

extension TerminalCapabilities {
    // Which sources were judged sound, and for what:
    // `Documentation/Terminals/Second-hand terminal sources.md`.
    // Not public. How TUI knows a capability is its own book-keeping, and changes as terminals are measured.
    // Could be public, perhaps as a simpler first-hand or second-hand answer, if an app needs to say how sure
    // TUI is.
    /// Where TUI's answer about a feature came from, and so how far it can be
    /// trusted: ``provenance(of:)``.
    ///
    /// From the most trusted to the least: ``configured``, ``queried``,
    /// ``measured(_:)``, ``secondHand(_:)``, ``unknown``. A first-hand answer
    /// — one the app or the person gave, the terminal gave, or TUI measured —
    /// always outranks a second-hand one.
    ///
    /// **Second-hand means unverified by TUI.** It is what someone else says
    /// the terminal does: another project's table of terminals (terminfo.dev,
    /// say), or the terminal's own documentation. TUI uses such a fact only
    /// where it has judged the source's method sound for that feature, and never to
    /// repair how wide a character is drawn. An app that tells the person
    /// what their terminal can do may want to say so more softly here.
    package enum Provenance: Hashable, Sendable {
        /// The app, a test, or the person (a `TUI_*` switch) said so; or TUI
        /// turned the feature off itself, and does not send it.
        case configured
        /// The terminal said so this session: its answer to a question TUI
        /// asked, or a key it sent that showed it.
        case queried
        /// TUI's own record of this terminal, measured by its probes: which
        /// terminal, at which version, and when, as far as the record says.
        case measured(Record)
        /// Someone other than TUI says so, and TUI has not verified it: which
        /// source, at which revision, about which version of the terminal.
        case secondHand(Record)
        /// Nobody knows: the feature is undetermined.
        case unknown

        /// Whether TUI has this first hand: from the app or the person, the
        /// terminal, or its own measurement.
        package var isFirstHand: Bool {
            switch self {
            case .configured, .queried, .measured: true
            case .secondHand, .unknown: false
            }
        }

        /// How far this is trusted, higher more: what orders the cases.
        package var trust: Int {
            switch self {
            case .configured: 4
            case .queried: 3
            case .measured: 2
            case .secondHand: 1
            case .unknown: 0
            }
        }
    }

    /// Who said what a terminal does, about which version of it, and when.
    ///
    /// Every field but ``source`` is `nil` where the record does not say.
    package struct Record: Hashable, Sendable {
        /// Who said it: one of TUI's probes, another project's table, or a
        /// terminal's documentation.
        package let source: String

        /// The source's revision it was read at — a commit — for another
        /// project's table.
        package let revision: String?

        /// The terminal it is about, by name.
        package let terminal: String?

        /// The version of that terminal it holds for.
        package let terminalVersion: String?

        /// When it was measured or published, as an ISO 8601 date.
        package let date: String?

        package init(
            source: String, revision: String? = nil, terminal: String? = nil, terminalVersion: String? = nil,
            date: String? = nil
        ) {
            self.source = source
            self.revision = revision
            self.terminal = terminal
            self.terminalVersion = terminalVersion
            self.date = date
        }
    }

    /// Where the answer about `feature` came from (``Provenance``):
    /// ``Provenance/unknown`` where it is undetermined.
    ///
    /// For a group such as ``Feature/patternedUnderline``, the least trusted
    /// of its members': an answer is only as good as its weakest part.
    package func provenance(of feature: Feature) -> Provenance {
        var weakest: Provenance?
        for member in feature.members {
            let provenance = provenances[member.rawValue] ?? .unknown
            if weakest.map({ provenance.trust < $0.trust }) ?? true { weakest = provenance }
        }
        return weakest ?? .unknown
    }
}

// MARK: - Members

extension TerminalCapabilities.Feature {
    /// Each feature in this set on its own, lowest bit first.
    package var members: [Self] {
        var remaining = rawValue
        var members: [Self] = []
        while remaining != 0 {
            let lowest = remaining & (~remaining &+ 1)
            members.append(Self(rawValue: lowest))
            remaining &= remaining &- 1
        }
        return members
    }
}
