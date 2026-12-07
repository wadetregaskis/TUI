//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalModeTrustTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUITerminalHost

/// What TUI takes a terminal's DECRQM answers to mean: its word, unless TUI
/// has measured that terminal answering that mode wrongly.
@Suite("Taking a terminal at its word about its modes")
struct TerminalModeTrustTests {

    typealias Verdict = TerminalClient.ModeVerdict

    @Test(
        "Each answer is the terminal's word: 1, 2 and 3 say the mode works, 0 and 4 that it does nothing",
        arguments: [(0, false), (1, true), (2, true), (3, true), (4, false)])
    func claim(value: Int, supported: Bool) {
        let verdicts = TerminalClient.modeVerdicts(
            answers: [2026: value], profileID: "contour", version: "contour 0.8.0.9335", overrides: [])
        #expect(verdicts == [2026: Verdict(supported: supported, provenance: .queried)])
    }

    @Test("A value DECRPM does not define is no claim at all")
    func undefinedValue() {
        #expect(TerminalClient.modeVerdicts(answers: [2026: 7], profileID: "contour", version: nil).isEmpty)
    }

    @Test("A measured record beats the claim it contradicts: iTerm2's `4` for a working SGR-Pixels mouse")
    func overrideBeatsClaim() {
        let verdict = TerminalClient.modeVerdicts(
            answers: [1016: 4], profileID: TerminalClient.Program.iTerm2.rawValue, version: nil)[1016]
        #expect(verdict?.supported == true)
        guard case .measured(let record) = verdict?.provenance else {
            Issue.record("the override's measurement, not the claim, should be what is trusted")
            return
        }
        #expect(record.terminalVersion == "3.7.6")
    }

    @Test("WezTerm's `0` for the alternate screen it has is overridden too, and nobody else's")
    func overrideIsPerTerminal() {
        let wezterm = TerminalClient.modeVerdicts(answers: [1049: 0], profileID: "wezterm", version: nil)
        #expect(wezterm[1049]?.supported == true)
        let rio = TerminalClient.modeVerdicts(answers: [1049: 0], profileID: "rio", version: nil)
        #expect(rio[1049] == Verdict(supported: false, provenance: .queried))
    }

    @Test("A record that agrees with the claim leaves it the terminal's word")
    func agreeingRecord() {
        let verdict = TerminalClient.modeVerdicts(
            answers: [1016: 2], profileID: TerminalClient.Program.iTerm2.rawValue, version: nil)[1016]
        #expect(verdict == Verdict(supported: true, provenance: .queried))
    }

    @Test("A record of some versions holds only for them")
    func versionBound() {
        let override = TerminalClient.ModeOverride(
            terminal: "rio", versionPrefix: "Rio 0.5.", mode: 2026, supported: false,
            record: TerminalCapabilities.Record(source: "a probe", terminal: "Rio", terminalVersion: "0.5.32"))
        let measured = TerminalClient.modeVerdicts(
            answers: [2026: 2], profileID: "rio", version: "Rio 0.5.32", overrides: [override])
        #expect(measured[2026]?.supported == false)
        #expect(measured[2026]?.provenance == .measured(override.record))
        let later = TerminalClient.modeVerdicts(
            answers: [2026: 2], profileID: "rio", version: "Rio 0.6.0", overrides: [override])
        #expect(later[2026] == Verdict(supported: true, provenance: .queried))
        let unasked = TerminalClient.modeVerdicts(
            answers: [2026: 2], profileID: "rio", version: nil, overrides: [override])
        #expect(unasked[2026] == Verdict(supported: true, provenance: .queried))
    }

    @Test("No mode asked at startup has a record against it: every claim there is taken as given")
    func startupModesHaveNoRecord() {
        let asked: Set = [2004, 2026, 2027, 2031, 2048]
        #expect(TerminalClient.modeOverrides.allSatisfy { !asked.contains($0.mode) })
    }
}
