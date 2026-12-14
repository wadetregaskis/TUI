//  🖥️ TUI — A Terminal UI framework for Swift
//  TmuxVariationSelectorOptionTests.swift
//
//  tmux's server option `variation-selector-always-wide` decides how far tmux
//  advances a cluster carrying U+FE0F; TUI asks tmux for it with the clients
//  and walks each row by the answer. Measured 2026-12-14, tmux 3.8, the whole
//  `advance_probe.py` battery with the option on and off, and
//  `vs16_ascii_card.py` from Apple Terminal and Ghostty; see the survey's
//  "tmux and U+FE0F".
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

/// A value a `@Sendable` probe reads while the test changes it, on the main
/// actor only (as `ClientCapabilityRefresherTests`' cell).
private final class Cell<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
}

@Suite("tmux's variation-selector-always-wide")
struct TmuxVariationSelectorOptionTests {

    private struct Advance: Decodable { let advance: Int; let cluster: String }
    private struct Record: Decodable { let advances: [String: Advance] }

    private static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Tools/TerminalProbes/data")

    private static func record(_ file: String) throws -> [String: Advance] {
        try JSONDecoder().decode(Record.self, from: Data(contentsOf: directory.appendingPathComponent(file))).advances
    }

    /// The text a record row names as `U+0041 U+FE0F`: one cluster, or for a
    /// few battery rows, more.
    private static func text(spelled: String) throws -> String {
        var scalars = String.UnicodeScalarView()
        for token in spelled.split(separator: " ") {
            let value = try #require(UInt32(token.dropFirst(2), radix: 16), "\(spelled)")
            scalars.append(try #require(Unicode.Scalar(value), "\(spelled)"))
        }
        return String(scalars)
    }

    private static func carriesSelector(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value == 0xFE0F }
    }

    // MARK: - The records

    @Test("Only a cluster carrying U+FE0F advances differently with the option off")
    func onlySelectorRowsDiffer() throws {
        let on = try Self.record("tmux-3.8-alternate.json")
        let off = try Self.record("tmux-3.8-alternate-wide-off.json")
        #expect(on.count > 200)
        #expect(Set(on.keys) == Set(off.keys))
        var differing = 0
        for (id, measured) in on where off[id]?.advance != measured.advance {
            differing += 1
            #expect(Self.carriesSelector(try Self.text(spelled: measured.cluster)), "\(id)")
        }
        #expect(differing > 40)
    }

    @Test(
        "tmux's model is what tmux advanced for every row carrying U+FE0F, with the option on and off",
        arguments: [
            ("tmux-3.8-alternate.json", true), ("tmux-3.8-alternate-wide-off.json", false),
            ("tmux-3.8-alternate-vs16-base.json", true), ("tmux-3.8-alternate-vs16-base-wide-off.json", false),
        ])
    func modelMatchesTheRecords(file: String, widens: Bool) throws {
        var rows = 0
        for (id, measured) in try Self.record(file) {
            let text = try Self.text(spelled: measured.cluster)
            // A row of more than one cluster is a walk's, not one model answer's.
            guard Self.carriesSelector(text), text.count == 1, let character = text.first else { continue }
            rows += 1
            let model = character.tmuxCursorAdvance(widensVariationSelectors: widens)
            #expect(model == measured.advance, "\(file)/\(id): model \(model)")
        }
        #expect(rows > 25)
    }

    @Test("The model's default is the option on")
    func defaultIsOn() {
        for cluster in ["\u{26A0}\u{FE0F}", "A\u{FE0F}", "\u{00A9}\u{FE0F}", "\u{1F600}"] as [Character] {
            #expect(cluster.tmuxCursorAdvance == cluster.tmuxCursorAdvance(widensVariationSelectors: true))
        }
    }

    // MARK: - Asking tmux

    @Test(
        "tmux's answer decides; where it gives none, its version does",
        arguments: [
            ("on", nil, true), ("off", nil, false), ("off", "3.8", false), ("on", "3.3a", true),
            // No answer: tmux missing, a timeout, or a tmux before the option.
            (nil, "3.8", true), (nil, "3.5a", true), (nil, "3.4", true), (nil, "3.3a", false), (nil, "3.2", false),
            (nil, nil, true), (nil, "next-3.9", true),
            // An answer TUI does not know reads as no answer.
            ("maybe", "3.8", true), ("", "3.3a", false),
        ] as [(String?, String?, Bool)])
    func decision(option: String?, version: String?, widens: Bool) {
        var environment = ["TERM_PROGRAM": "tmux"]
        environment["TERM_PROGRAM_VERSION"] = version
        #expect(TerminalHost.tmuxWidensVariationSelectors(option: option, environment: environment) == widens)
    }

    @Test("Another terminal's version says nothing about tmux")
    func otherProgramsVersion() {
        let environment = ["TERM_PROGRAM": "Apple_Terminal", "TERM_PROGRAM_VERSION": "3.3"]
        #expect(TerminalHost.tmuxWidensVariationSelectors(option: nil, environment: environment))
    }

    @Test("The option is asked with the clients, and only once they have answered")
    func probeAsksWithTheClients() {
        var asked = 0
        let unanswered = ClientCapabilityRefresher.probeTmux(
            clients: { nil },
            widensVariationSelectors: {
                asked += 1
                return false
            })
        #expect(unanswered == nil, "a tmux that cannot list its clients keeps the previous answer")
        #expect(asked == 0)

        let off = ClientCapabilityRefresher.probeTmux(clients: { [] }, widensVariationSelectors: { false })
        #expect(off?.tmuxWidensVariationSelectors == false)
        let on = ClientCapabilityRefresher.probeTmux(clients: { [] }, widensVariationSelectors: { true })
        #expect(on?.tmuxWidensVariationSelectors == true)
        #expect(ClientCapabilityRefresher.nativeCapabilities(of: .ghostty).tmuxWidensVariationSelectors)
    }

    @Test("A change of the option alone redraws the screen")
    @MainActor
    func optionChangeFiresOnChange() async {
        let widens = Cell(true)
        let changes = Cell(0)
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: { ClientCapabilityRefresher.probeTmux(clients: { [] }, widensVariationSelectors: { widens.value }) },
            onChange: { changes.value += 1 })
        #expect(refresher.resolve().tmuxWidensVariationSelectors)

        refresher.refresh()
        await settle(until: { refresher.isIdleForTesting })
        #expect(changes.value == 0)

        widens.value = false
        refresher.refresh()
        await settle(until: { refresher.isIdleForTesting })
        #expect(changes.value == 1)
        #expect(refresher.resolve().tmuxWidensVariationSelectors == false)
    }

    // MARK: - The walk

    @Test("With the option off an emoji with U+FE0F is erased under, drawn, and stepped past")
    func walkOff() {
        TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: .tmux)) {
            let row = "|\u{26A0}\u{FE0F}|\u{00A9}\u{FE0F}|1\u{FE0F}|A\u{FE0F}|\u{1F600}|\u{3030}\u{FE0F}|X"
            let emitted = TerminalClient.compensating(
                row, for: .tmux, tmuxSkinTones: .all, tmuxWidensVariationSelectors: false)
            let treated: (String) -> String = { "\u{1B}[2X\($0)\u{1B}[1C" }
            let repaired: String = ["\u{26A0}\u{FE0F}", "\u{00A9}\u{FE0F}", "1\u{FE0F}"].map(treated).joined(separator: "|")
            let expected = "|\(repaired)|A\u{FE0F}|\u{1F600}|\u{3030}\u{FE0F}|X"
            #expect(emitted == expected, "\(emitted.debugDescription)")
            let landed = emitted.cursorAdvance { $0.tmuxCursorAdvance(widensVariationSelectors: false) }
            #expect(landed == row.strippedLength)
        }
    }

    @Test("With the option on the walk is the default's")
    func walkOn() {
        TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: .tmux)) {
            let row = "|\u{26A0}\u{FE0F}|A\u{FE0F}|\u{2500}\u{FE0F}|X"
            #expect(
                TerminalClient.compensating(row, for: .tmux, tmuxSkinTones: .all, tmuxWidensVariationSelectors: true)
                    == TerminalClient.compensating(row, for: .tmux))
            #expect(TerminalClient.compensating(row, for: .tmux) == "|\u{26A0}\u{FE0F}|A|\u{2500}|X")
        }
    }

    @Test("Off tmux the option changes nothing")
    func otherHostsIgnoreIt() {
        let row = "|\u{26A0}\u{FE0F}|A\u{FE0F}|X"
        for program in [TerminalClient.Program.ghostty, .appleTerminal, .iTerm2, .unidentified] {
            #expect(
                TerminalClient.compensating(row, for: program, tmuxSkinTones: .all, tmuxWidensVariationSelectors: false)
                    == TerminalClient.compensating(row, for: program))
        }
    }

    // MARK: - The run loop

    /// The loop draws with what tmux last said, and asks again on a resize
    /// (`invalidateDiffCache`, which SIGWINCH and the client-change hooks
    /// reach), never per frame.
    @Test("The run loop asks again on a resize, and draws by the new answer")
    @MainActor
    func reReadOnResize() async {
        let widens = Cell(true)
        let asked = Cell(0)
        let harness = RenderLoopHarness()
        let loop = harness.loop(
            WarningApp(),
            probe: {
                asked.value += 1
                return ClientCapabilityRefresher.probeTmux(clients: { [] }, widensVariationSelectors: { widens.value })
            },
            program: .tmux)
        let treated = "\u{1B}[2X\u{26A0}\u{FE0F}\u{1B}[1C"

        TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: .tmux)) { _ = loop.render() }
        #expect(harness.terminal.allOutput.contains("\u{26A0}\u{FE0F}"))
        #expect(!harness.terminal.allOutput.contains(treated))
        TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: .tmux)) { _ = loop.render() }
        #expect(asked.value == 1, "a frame asked tmux again")

        widens.value = false
        loop.invalidateDiffCache()
        await settle(until: { loop.resolveClientCapabilities().tmuxWidensVariationSelectors == false })
        #expect(asked.value == 2)
        TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: .tmux)) { _ = loop.render() }
        #expect(harness.terminal.allOutput.contains(treated), "the frame after the answer did not follow it")
    }
}

/// One emoji with U+FE0F on a row of its own.
private struct WarningApp: App {
    init() {}

    var body: some Scene {
        WindowGroup {
            Text("Careful \u{26A0}\u{FE0F} now")
        }
    }
}
