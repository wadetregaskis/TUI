//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalModeClaimTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

/// What a terminal's word about each mode TUI asks at startup changes of
/// what TUI sends (`Terminal.applyModeVerdicts`), with a scripted terminal
/// whose output is captured.
@MainActor
@Suite("What a terminal's answer about a mode changes")
struct TerminalModeClaimTests {

    private static func claimed(_ mode: Int, _ value: Int) -> [Int: TerminalClient.ModeVerdict] {
        TerminalClient.modeVerdicts(answers: [mode: value], profileID: "contour", version: nil)
    }

    /// One frame that writes two rows.
    private func frame(on terminal: Terminal) {
        terminal.beginFrame()
        terminal.beginSynchronizedUpdate()
        terminal.moveCursor(toRow: 1, column: 1)
        terminal.write("x")
        terminal.moveCursor(toRow: 2, column: 1)
        terminal.write("y")
        terminal.endFrame()
    }

    // MARK: - Synchronized output (2026)

    @Test(
        "Frames are held unless the terminal says synchronized output does nothing here",
        arguments: [(0, false), (1, true), (2, true), (3, true), (4, false)])
    func synchronizedOutput(value: Int, held: Bool) {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        terminal.applyModeVerdicts(Self.claimed(2026, value), environment: [:])
        frame(on: terminal)
        #expect(output.bytes.contains(Terminal.synchronizedUpdateBegin) == held)
        #expect(terminal.outputModesOff.contains(Terminal.synchronizedUpdateEnd) == held)
    }

    @Test("TUI_SYNCHRONIZED_OUTPUT=1 holds frames whatever the terminal says")
    func synchronizedOutputForced() {
        let environment = ["TUI_SYNCHRONIZED_OUTPUT": "1"]
        let (terminal, output) = ScriptedTerminalOutput.terminal(environment: environment)
        terminal.applyModeVerdicts(Self.claimed(2026, 0), environment: environment)
        frame(on: terminal)
        #expect(output.bytes.contains(Terminal.synchronizedUpdateBegin))
    }

    @Test("A measured record beats the claim: a terminal recorded to hold frames is held though it says not")
    func synchronizedOutputOverride() {
        let record = TerminalCapabilities.Record(source: "a probe", terminal: "Contour")
        let verdicts = TerminalClient.modeVerdicts(
            answers: [2026: 0], profileID: "contour", version: nil,
            overrides: [.init(terminal: "contour", mode: 2026, supported: true, record: record)])
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        terminal.applyModeVerdicts(verdicts, environment: [:])
        frame(on: terminal)
        #expect(output.bytes.contains(Terminal.synchronizedUpdateBegin))
    }

    @Test("A terminal that was not asked, or did not answer, is held as before")
    func synchronizedOutputUnasked() {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        terminal.applyModeVerdicts([:], environment: [:])
        frame(on: terminal)
        #expect(output.bytes.contains(Terminal.synchronizedUpdateBegin))
    }

    // MARK: - Bracketed paste (2004)

    @Test(
        "Bracketed paste is asked for again on a resume unless the terminal says it does nothing here",
        arguments: [(0, false), (2, true), (4, false)])
    func bracketedPaste(value: Int, asked: Bool) {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        terminal.applyModeVerdicts(Self.claimed(2004, value), environment: [:])
        terminal.enableRawMode()
        defer { terminal.disableRawMode() }
        #expect(output.bytes.contains("\u{1B}[?2004h") == asked)
    }

    // MARK: - Colour-scheme reports (2031)

    @Test(
        "Colour-scheme reports are asked for again on a resume unless the terminal says they do nothing here",
        arguments: [(0, false), (1, true), (4, false)])
    func colorSchemeReports(value: Int, asked: Bool) {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        terminal.applyModeVerdicts(Self.claimed(2031, value), environment: [:])
        terminal.enableRawMode()
        defer { terminal.disableRawMode() }
        #expect(output.bytes.contains("\u{1B}[?2031h") == asked)
    }

    // MARK: - Grapheme clustering (2027)

    @Test(
        "Grapheme clustering is set where the terminal says it has it and it is off, and owed back",
        arguments: [
            (TerminalClient.Program.unidentified, 2, true), (.unidentified, 1, false), (.unidentified, 3, false),
            (.unidentified, 0, false), (.unidentified, 4, false), (.ghostty, 2, true), (.ghostty, 1, false),
            // A modelled host was measured as it comes: its model wins.
            (.iTerm2, 2, false), (.warp, 2, false), (.gnomeTerminal, 2, false), (.xtermJS, 2, false),
        ] as [(TerminalClient.Program, Int, Bool)])
    func graphemeClustering(program: TerminalClient.Program, value: Int, set: Bool) {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        let verdicts = Self.claimed(2027, value)
        terminal.pinGraphemeClustering(
            answer: TerminalModeQuery.State(rawValue: value), verdict: verdicts[2027], program: program)
        #expect(output.bytes.contains("\u{1B}[?2027h") == set)
        #expect(terminal.pinnedGraphemeClustering == set)
        #expect(terminal.signalDebt.contains(Terminal.graphemeClusteringOff) == set)
    }

    @Test("Not asked, or a measured record that it does nothing: grapheme clustering is left alone, then and on resume")
    func graphemeClusteringLeftAlone() {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        terminal.pinGraphemeClustering(answer: nil, verdict: nil, program: .unidentified)
        let record = TerminalCapabilities.Record(source: "a probe", terminal: "Contour")
        let overridden = TerminalClient.modeVerdicts(
            answers: [2027: 2], profileID: "contour", version: nil,
            overrides: [.init(terminal: "contour", mode: 2027, supported: false, record: record)])
        terminal.pinGraphemeClustering(answer: .reset, verdict: overridden[2027], program: .unidentified)
        #expect(!output.bytes.contains("\u{1B}[?2027h"))
        #expect(!terminal.pinsGraphemeClusteringOnResume)
    }

    // MARK: - In-band resize (2048)

    @Test("In-band resize's answer is kept as a verdict, and nothing is sent for it: TUI does not use the mode yet")
    func inBandResizeRecorded() {
        let verdicts = Self.claimed(2048, 2)
        #expect(verdicts[2048] == TerminalClient.ModeVerdict(supported: true, provenance: .queried))
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        terminal.applyModeVerdicts(verdicts, environment: [:])
        terminal.enableRawMode()
        defer { terminal.disableRawMode() }
        #expect(!output.bytes.contains("?2048"))
    }

    @Test("DECRPM/DECRQM reply classifier requires CSI introducer")
    func modeReportReplyRequiresCSI() {
        #expect(TerminalModeReport.isReply(Array("\u{1B}[?2026;1$y".utf8)[...]))
        #expect(TerminalModeReport.isReply(Array("\u{1B}[?2026$p".utf8)[...]))
        #expect(!TerminalModeReport.isReply(Array("\u{1B}]0;foo$p".utf8)[...]))
        #expect(!TerminalModeReport.isReply(Array("text$p".utf8)[...]))
    }
}
