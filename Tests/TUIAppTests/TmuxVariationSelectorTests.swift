//  🖥️ TUI — A Terminal UI framework for Swift
//  TmuxVariationSelectorTests.swift
//
//  tmux 3.8 widens any one-cell cell followed by U+FE0F to two cells (its
//  `variation-selector-always-wide`, on by default), where every native host
//  ignores a selector on a base with no emoji form. Measured 2026-12-14 with
//  `advance_probe.py --only vs16_` in a detached session; see the survey's
//  "tmux and U+FE0F".
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
import TUITerminalHost
@testable import TUITestSupport

@Suite("tmux and U+FE0F")
struct TmuxVariationSelectorTests {

    private struct Advance: Decodable { let advance: Int; let cluster: String }
    private struct Record: Decodable { let advances: [String: Advance] }

    private static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Tools/TerminalProbes/data")

    private static func record(_ file: String) throws -> [String: Advance] {
        try JSONDecoder().decode(Record.self, from: Data(contentsOf: directory.appendingPathComponent(file))).advances
    }

    /// The cluster a record row names as `U+0041 U+FE0F`.
    private static func cluster(spelled: String) throws -> Character {
        var scalars = String.UnicodeScalarView()
        for token in spelled.split(separator: " ") {
            let value = try #require(UInt32(token.dropFirst(2), radix: 16), "\(spelled)")
            scalars.append(try #require(Unicode.Scalar(value), "\(spelled)"))
        }
        return Character(String(scalars))
    }

    @Test("tmux's model is what tmux advanced, for every VS-16 row, with tmux's defaults")
    func modelMatchesTheRecord() throws {
        let advances = try Self.record("tmux-3.8-alternate-vs16-base.json")
        #expect(advances.count > 30)
        for (id, measured) in advances {
            let character = try Self.cluster(spelled: measured.cluster)
            #expect(character.tmuxCursorAdvance == measured.advance, "\(id): model \(character.tmuxCursorAdvance)")
        }
    }

    /// The client does not change tmux's grid: the run inside a client
    /// attached from Apple Terminal is the detached run, row for row.
    @Test("An attached client changes nothing")
    func clientIndependent() throws {
        let detached = try Self.record("tmux-3.8-alternate-vs16-base.json")
        let attached = try Self.record("tmux-3.8-alternate-vs16-base-apple-client.json")
        #expect(detached.mapValues(\.advance) == attached.mapValues(\.advance))
    }

    /// Every native host advances a selector on a base with no emoji form as
    /// its base: the claim, and what tmux advances once the selector is gone.
    @Test(
        "Every native host advances a non-emoji base with U+FE0F as the base alone",
        arguments: [
            "apple-terminal-455.1-alternate-vs16-base.json", "apple-terminal-455.1-vs16-base.json",
            "iterm2-3.7.9-alternate-vs16-base.json", "iterm2-3.7.9-vs16-base.json",
            "ghostty-1.4.0-alternate-vs16-base.json", "ghostty-1.4.0-vs16-base.json",
            "warpterminal-v0.2026.11.18.08.17.stable_06-alternate-vs16-base.json",
            "warpterminal-v0.2026.11.18.08.17.stable_06-vs16-base.json",
        ])
    func nativeHostsIgnoreTheSelector(file: String) throws {
        for (id, measured) in try Self.record(file) where id.hasPrefix("vs16_base_") && id != "vs16_base_emoji_arrow" {
            let character = try Self.cluster(spelled: measured.cluster)
            #expect(character.terminalWidth == measured.advance, "\(file)/\(id): claim \(character.terminalWidth)")
        }
    }

    @Test(
        "A one-cell cluster's selector is dropped under tmux; an emoji's is kept",
        arguments: [
            ("A\u{FE0F}", "A"), ("\u{00E9}\u{FE0F}", "\u{00E9}"), ("\u{2500}\u{FE0F}", "\u{2500}"),
            (" \u{FE0F}", " "), ("e\u{0301}\u{FE0F}", "e\u{0301}"), ("A\u{FE0F}\u{FE0F}", "A"),
            ("\u{E000}\u{FE0F}", "\u{E000}"),
        ])
    func respelled(cluster: String, sent: String) throws {
        let character = Character(cluster)
        let respelled = try #require(character.tmuxRespelling, "\(cluster.unicodeScalars.map(\.value))")
        #expect(respelled.unicodeScalars.elementsEqual(sent.unicodeScalars))
        #expect(respelled.tmuxCursorAdvance == character.terminalWidth)
    }

    @Test(
        "No other cluster is respelled",
        arguments: [
            "A", "1\u{FE0F}", "\u{2764}\u{FE0F}", "\u{00A9}\u{FE0F}", "1\u{FE0F}\u{20E3}", "\u{4E2D}\u{FE0F}",
            "A\u{FE0E}", "A\u{FE00}", "\u{1F44D}",
        ] as [Character])
    func notRespelled(character: Character) {
        #expect(character.tmuxRespelling == nil, "\(character.unicodeScalars.map(\.value))")
    }

    @Test("The walk sends the letter alone, and the row lands where its claim says")
    func walkConserves() {
        TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: .tmux)) {
            let row = "|A\u{FE0F}|\u{2500}\u{FE0F}|\u{2764}\u{FE0F}|1\u{FE0F}|\u{1B}[31m \u{FE0F}\u{1B}[0m|X"
            let emitted = TerminalClient.compensating(row, for: .tmux)
            #expect(emitted == "|A|\u{2500}|\u{2764}\u{FE0F}|1\u{FE0F}|\u{1B}[31m \u{1B}[0m|X", "\(emitted.debugDescription)")
            let landed = emitted.cursorAdvance { TerminalClient.cursorAdvance(of: $0, on: .tmux) }
            #expect(landed == row.strippedLength)
        }
    }
}
