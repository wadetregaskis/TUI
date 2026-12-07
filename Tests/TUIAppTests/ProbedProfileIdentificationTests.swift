//  🖥️ TUI — A Terminal UI framework for Swift
//  ProbedProfileIdentificationTests.swift
//
//  Terminals TUI has measured with its core probe set but has no model of
//  (Contour, Rio, Tabby, WezTerm, 2026-12-06): from what each set in its
//  environment and answered to the startup exchange, as its records say, to
//  the profile named and the bytes sent — named first hand, repaired nowhere.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITerminalHost
@testable import TUITestSupport

@MainActor
@Suite("Terminals measured but not modelled")
struct ProbedProfileIdentificationTests {
    /// What each terminal set and answered, from its
    /// `Tools/TerminalProbes/data/<terminal>-<version>-identity.json`.
    struct Host: Sendable, CustomTestStringConvertible {
        let id: String
        let environment: [String: String]
        let primary: String
        let secondary: String
        let version: String?

        var testDescription: String { id }

        /// The startup exchange's answers, as over ssh.
        var identity: TerminalIdentity {
            TerminalIdentity(
                primaryAttributes: primary, secondaryAttributes: secondary, answeredVersion: version != nil,
                version: version, sawFence: true)
        }
    }

    nonisolated static let hosts = [
        Host(
            id: "contour", environment: ["TERM": "contour", "TERM_PROGRAM": "contour"],
            primary: "\u{1B}[?65;1;3;4;7;9;18;21;22;29;52;314c", secondary: "\u{1B}[>65;800;0c",
            version: "contour 0.8.0.9335"),
        Host(
            id: "rio", environment: ["TERM": "rio", "TERM_PROGRAM": "rio"],
            primary: "\u{1B}[?62;4;6;22;52c", secondary: "\u{1B}[>0;532;1c", version: "Rio 0.5.32"),
        Host(
            id: "tabby", environment: ["TERM": "xterm-256color", "TERM_PROGRAM": "Tabby"],
            primary: "\u{1B}[?62;4;9;22c", secondary: "\u{1B}[>0;276;0c", version: nil),
        Host(
            id: "wezterm",
            environment: ["TERM": "xterm-256color", "TERM_PROGRAM": "WezTerm", "WEZTERM_PANE": "0"],
            primary: "\u{1B}[?65;4;6;18;22c", secondary: "\u{1B}[>1;277;0c",
            version: "WezTerm 20240203-110809-5046fc22"),
    ]

    /// Over ssh: nothing in the environment but a generic `TERM`.
    private static let overSSH = ["TERM": "xterm-256color"]

    @Test("Its own environment names it, as measured and with no model", arguments: hosts)
    func namedLocally(host: Host) {
        let profile = TerminalHost.detectProfile(environment: host.environment)
        #expect(profile.id == host.id)
        #expect(profile.program == .unidentified, "no model is applied")
        #expect(!profile.isSecondHand)
        guard case .measured(let record) = profile.identification else {
            Issue.record("identified as \(profile.identification), not measured")
            return
        }
        #expect(record.date == "2026-12-06")
        #expect(!profile.observations.isEmpty)
        #expect(profile.facts.isEmpty, "what a probe can ask, TUI asks at run time")
    }

    @Test("Over ssh its answers name it, and name no modelled terminal", arguments: hosts)
    func namedOverSSH(host: Host) {
        #expect(TerminalHost.nameFromDeviceAttributes(host.identity) == nil, "nothing is seeded, so nothing repaired")
        #expect(TerminalHost.detectProfile(environment: Self.overSSH, identity: host.identity).id == host.id)
        // The Device Attributes alone, without XTVERSION: the pair still names it.
        var attributesOnly = host.identity
        attributesOnly.version = nil
        attributesOnly.answeredVersion = false
        #expect(TerminalHost.detectProfile(environment: Self.overSSH, identity: attributesOnly).id == host.id)
    }

    @Test("Half a Device Attributes pair names nothing: Tabby's DA2 is every xterm.js's")
    func halfAPairNamesNothing() {
        let xtermJS = TerminalIdentity(
            primaryAttributes: "\u{1B}[?1;2c", secondaryAttributes: "\u{1B}[>0;276;0c", sawFence: true)
        #expect(TerminalHost.nameFromDeviceAttributes(xtermJS) == "xterm.js")
        #expect(TerminalHost.detectProfile(environment: Self.overSSH, identity: xtermJS) == .measured(.unidentified))
        #expect(TerminalHost.detectProfile(environment: Self.overSSH, identity: nil) == .measured(.unidentified))
    }

    @Test("TUI's own measurement wins over another project's at equal strength, and a modelled program over both")
    func measuredBeatsSecondHand() {
        let record = TerminalCapabilities.Record(source: "a table", terminal: "WezTerm")
        let rival = TerminalClient.Profile(
            id: "wezterm-second-hand", name: "WezTerm", program: .unidentified, identification: .secondHand(record),
            fingerprint: TerminalClient.Fingerprint(termPrograms: ["WezTerm"]))
        let environment = Self.hosts[3].environment
        #expect(
            TerminalHost.detectProfile(environment: environment, among: [rival] + TerminalClient.Profile.probed).id
                == "wezterm")
        #expect(TerminalHost.detectProfile(environment: environment, among: [rival]).id == "wezterm-second-hand")
        #expect(
            TerminalHost.detectProfile(environment: environment.merging(["TERM_PROGRAM": "ghostty"]) { $1 })
                == .measured(.ghostty))
    }

    @Test("Naming it repairs nothing: its bytes are an unidentified terminal's", arguments: hosts)
    func noRepair(host: Host) {
        let profile = TerminalHost.detectProfile(environment: Self.overSSH, identity: host.identity)
        let row = "a❤️b🇦c👍🏽d👨‍👩‍👧‍👦e\u{100195}fस्त्रg"
        #expect(TerminalClient.compensating(row, for: profile.program) == row)
        #expect(TerminalClient.widthTraits(of: profile.program) == TerminalClient.widthTraits(of: .unidentified))
        #expect(TerminalHost.lineStyles(for: profile) == .plain, "no probe looked at a line style")

        let launch = TerminalCapabilities.atLaunch(
            features: .none, reporting: .legacy, environment: Self.overSSH, program: .unidentified, profile: profile)
        #expect(launch.host == .unidentified)
        #expect(launch.status(of: .patternedUnderline) == .undetermined)
        #expect(launch.provenance(of: .textDecorations) == .unknown)
    }
}
