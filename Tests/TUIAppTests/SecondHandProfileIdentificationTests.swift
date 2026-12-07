//  🖥️ TUI — A Terminal UI framework for Swift
//  SecondHandProfileIdentificationTests.swift
//
//  A terminal TUI knows only second hand, from an environment dictionary to
//  the bytes sent to it: named, marked second hand, repaired nowhere, and
//  drawn the line styles its sources settle (rulings TERM-ONBOARD-1 and -3).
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
@Suite("Terminals known second hand")
struct SecondHandProfileIdentificationTests {
    private static let record = TerminalCapabilities.Record(
        source: "terminfo.dev", revision: "aaddbbf", terminal: "Kitten", terminalVersion: "1.0", date: "2026-11-28")

    /// A terminal no measured program names, as a generated table holds it:
    /// its fingerprint, and what its source says it draws.
    private static let kitten = TerminalClient.Profile(
        id: "kitten", name: "Kitten", program: .unidentified, identification: .secondHand(record),
        fingerprint: TerminalClient.Fingerprint(
            termPrograms: ["Kitten"], termTypes: ["xterm-kitten"], variables: ["KITTEN_WINDOW_ID"],
            versionPrefixes: ["kitten("]),
        facts: [
            .init(.curlyUnderline, .supported, record: record),
            .init(.dottedUnderline, .supported, record: record),
            .init(.dashedUnderline, .supported, record: record),
            .init(.underlineColor, .supported, record: record),
            .init(.doubleUnderline, .supported, record: record),
        ])

    /// Another, set apart only by a variable.
    private static let mitten = TerminalClient.Profile(
        id: "mitten", name: "Mitten", program: .unidentified, identification: .secondHand(record),
        fingerprint: TerminalClient.Fingerprint(variables: ["MITTEN_PID"]))

    private static let profiles = [kitten, mitten]

    private func detect(_ environment: [String: String], versionReply: String? = nil) -> TerminalClient.Profile {
        TerminalHost.detectProfile(
            environment: environment, identity: versionReply.map { TerminalIdentity(answeredVersion: true, version: $0) },
            among: Self.profiles)
    }

    @Test(
        "Its own name, its TERM, its variable or its XTVERSION reply names it",
        arguments: [
            ["TERM_PROGRAM": "Kitten"], ["TUI_TERM_PROGRAM": "Kitten"], ["TERM": "xterm-kitten"],
            ["KITTEN_WINDOW_ID": "3", "TERM": "xterm-256color"],
        ])
    func named(environment: [String: String]) {
        let profile = detect(environment)
        #expect(profile.id == "kitten")
        #expect(profile.isSecondHand)
        #expect(profile.program == .unidentified, "no model is applied")
        #expect(detect(["TERM": "xterm-256color"], versionReply: "kitten(1.0)").id == "kitten")
    }

    @Test("A measured terminal is never overridden by second-hand data")
    func measuredWins() {
        let profile = detect(["TERM_PROGRAM": "ghostty", "KITTEN_WINDOW_ID": "3", "TERM": "xterm-kitten"])
        #expect(profile == .measured(.ghostty))
        #expect(!profile.isSecondHand)
        #expect(detect(["TMUX": "/tmp/tmux-1/default,1,0", "TERM": "xterm-kitten"]) == .measured(.tmux))
    }

    @Test("Ambiguity names nothing: two equally strong fingerprints, or a session keeper's inherited variables")
    func ambiguityNamesNothing() {
        #expect(detect(["KITTEN_WINDOW_ID": "3", "MITTEN_PID": "9"]) == .measured(.unidentified))
        #expect(detect(["KITTEN_WINDOW_ID": "3", "MITTEN_PID": "9", "TERM": "xterm-kitten"]).id == "kitten")
        #expect(detect(["STY": "1234.pts-0", "TERM": "xterm-kitten"]) == .measured(.unidentified))
        #expect(detect(["STY": "1234.pts-0", "TUI_TERM_PROGRAM": "Kitten"]).id == "kitten")
        #expect(detect(["TERM": "xterm-256color"]) == .measured(.unidentified))
    }

    @Test("Naming a terminal second hand repairs nothing: its bytes are an unidentified terminal's")
    func noRepair() {
        let profile = detect(["TERM": "xterm-kitten"])
        // Clusters every measured model repairs somewhere: a VS-16 emoji, a
        // lone regional indicator, a skin tone, a ZWJ family, an SF Symbol,
        // a Devanagari conjunct.
        let row = "a❤️b🇦c👍🏽d👨‍👩‍👧‍👦e\u{100195}fस्त्रg"
        #expect(TerminalClient.compensating(row, for: profile.program) == row)
        #expect(
            TerminalClient.compensating(row, for: profile.program)
                == TerminalClient.compensating(row, for: .unidentified))
        #expect(TerminalClient.widthTraits(of: profile.program) == TerminalClient.widthTraits(of: .unidentified))
    }

    @Test("It is drawn the line styles its sources settle, and no double underline")
    func lineStylesFollowTheSources() {
        let styles = TerminalHost.lineStyles(for: detect(["TERM": "xterm-kitten"]))
        #expect(styles.patternedUnderlines)
        #expect(styles.underlineColour)
        #expect(!styles.doubleUnderline, "a second-hand source may not settle the double underline")
        #expect(!styles.strikethroughColour)
        #expect(TerminalHost.lineStyles(for: detect(["MITTEN_PID": "1"])) == .plain, "nothing settled, nothing drawn")
        #expect(TerminalHost.lineStyles(for: detect([:])) == .plain)

        let curly = Text("x").underline(pattern: .curly)
        #expect(bytes(curly, support: styles).contains("4:3"))
        #expect(!bytes(curly, support: TerminalHost.lineStyles(for: detect([:]))).contains("4:3"))
    }

    @Test("At launch its capabilities are its sources', marked second hand")
    func launchPublishesSecondHand() {
        let launch = TerminalCapabilities.atLaunch(
            features: .none, reporting: .legacy, environment: [:], program: .unidentified,
            profile: detect(["TERM": "xterm-kitten"]))
        #expect(launch.status(of: .patternedUnderline) == .supported)
        #expect(launch.provenance(of: .patternedUnderline) == .secondHand(Self.record))
        #expect(launch.status(of: .doubleUnderline) == .undetermined)
        #expect(launch.provenance(of: .doubleUnderline) == .unknown)
        #expect(launch.host == .unidentified)
    }

    /// The bytes `view` renders to on a terminal that draws `support`.
    private func bytes(_ view: some View, support: LineStyleSupport) -> String {
        var context = RenderContext(availableWidth: 20, availableHeight: 1, tuiContext: TUIContext())
            .isolatingRenderCache()
        context.environment.lineStyleSupport = support
        return ColorDepth.withCurrent(.truecolor) { renderToBuffer(view, context: context).lines.joined() }
    }
}
