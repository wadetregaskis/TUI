//  🖥️ TUI — A Terminal UI framework for Swift
//  VS16KeycapBaseTests.swift
//
//  Pins U+FE0F on a digit, `#` or `*` WITHOUT the keycap mark against what the
//  hosts were measured to do (`advance_probe.py --only vs16_ascii_` and
//  `vs16_ascii_card.py`, 2026-12-14; the survey's section "VS-16 on a keycap
//  base, without the keycap").
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
import TUITerminalHost
@testable import TUITestSupport

/// `1` U+FE0F is an emoji presentation sequence that no host draws as a keycap:
/// TUI claims it two cells, as it does `©️` and `⚠️`, because the base is an
/// emoji base, and `A` U+FE0F one, because a letter has no emoji form at all.
///
/// Measured on the alternate screen, the digit pair is the VS-16 pictograph
/// class on every host: Apple Terminal and iTerm2 paint two cells and advance
/// one, so the writer erases two cells, draws the pair and steps over the
/// second (`ECH(2)` + cluster + `CUF(1)`), which the card confirmed lands the
/// row's next character on the ruler's column; Ghostty, Warp and tmux advance
/// two and are sent the pair as written.
@Suite("VS-16 on a keycap base, without the keycap")
struct VS16KeycapBaseTests {

    // MARK: - The claim

    /// The claim is the same under every host's traits: no trait widens a
    /// cluster whose only extra is a selector.
    @Test(
        "Each cluster's claim, under every host's traits",
        arguments: [
            ("1\u{FE0F}", 2), ("0\u{FE0F}", 2), ("#\u{FE0F}", 2), ("*\u{FE0F}", 2),
            ("A\u{FE0F}", 1),  // no variation sequence: the selector is ignored
            ("1\u{FE0E}", 1),  // text presentation asked for
            ("1\u{FE0F}\u{20E3}", 2),  // the keycap itself
            ("\u{00A9}\u{FE0F}", 2),  // ©️, the known class, for contrast
        ])
    func claim(cluster: String, cells: Int) {
        for program in TerminalClient.Program.allCases {
            TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: program)) {
                #expect(
                    Character(cluster).terminalWidth == cells,
                    "\(cluster.unicodeScalars.map(\.value)) on \(program.rawValue)")
            }
        }
    }

    // MARK: - The models against the records

    private struct Advance: Decodable { let advance: Int; let cluster: String }
    private struct Record: Decodable { let advances: [String: Advance] }

    /// Each host's alternate-screen record of the rows, the screen TUI apps
    /// run on. (iTerm2's primary screen advances the pairs 2, and Warp's 1;
    /// the models are of the alternate screen.)
    private static let hosts: [(file: String, program: TerminalClient.Program)] = [
        ("apple-terminal-455.1-alternate-vs16-ascii.json", .appleTerminal),
        ("iterm2-3.7.9-alternate-vs16-ascii.json", .iTerm2),
        ("ghostty-1.4.0-alternate-vs16-ascii.json", .ghostty),
        ("warpterminal-v0.2026.11.18.08.17.stable_06-alternate-vs16-ascii.json", .warp),
        ("tmux-3.8-alternate-vs16-ascii.json", .tmux),
    ]

    /// Where a host's advance is measured to differ from its model, and the
    /// difference is known: recorded rather than skipped, so it stays visible
    /// and a new one still fails. None now: tmux's `A️` (2, against a claim
    /// of 1) is in its model, and its walk drops the selector
    /// (`TmuxVariationSelectorTests`).
    private static let knownDivergences: Set<String> = []

    /// The cluster a record row names as `U+0031 U+FE0F`.
    private static func cluster(spelled: String) throws -> Character {
        var scalars = String.UnicodeScalarView()
        for token in spelled.split(separator: " ") {
            let value = try #require(UInt32(token.dropFirst(2), radix: 16), "\(spelled)")
            scalars.append(try #require(Unicode.Scalar(value), "\(spelled)"))
        }
        return Character(String(scalars))
    }

    @Test("Every host advances each row as its model says")
    func advancesAsModelled() throws {
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/TerminalProbes/data")
        var divergences: Set<String> = []
        for host in Self.hosts {
            let data = try Data(contentsOf: directory.appendingPathComponent(host.file))
            let advances = try JSONDecoder().decode(Record.self, from: data).advances
            #expect(advances.keys.contains("vs16_ascii_one"), "\(host.file) holds no vs16_ascii_ rows")
            for (id, measured) in advances where id.hasPrefix("vs16_ascii_") {
                let character = try Self.cluster(spelled: measured.cluster)
                let modelled = TerminalClient.cursorAdvance(of: character, on: host.program)
                let key = "\(host.program.rawValue)/\(id)"
                if modelled != measured.advance {
                    divergences.insert(key)
                    #expect(
                        Self.knownDivergences.contains(key),
                        "\(key): modelled \(modelled), measured \(measured.advance)")
                }
            }
        }
        for key in Self.knownDivergences.subtracting(divergences) {
            Issue.record("\(key) agrees with its model now: remove it from knownDivergences")
        }
    }

    // MARK: - What the writer sends

    /// The bytes each host is sent for `[1️]`, the shape of the demo's bracket
    /// rows: the repair where the host advances one, nothing where it
    /// advances two. GNOME Terminal was not measured with these rows; its
    /// model is the VS-16 pictograph class's, as the rows proved it is on
    /// Apple Terminal and iTerm2.
    @Test(
        "Each host is sent the pair repaired where it advances one, as written where it advances two",
        arguments: [
            (TerminalClient.Program.appleTerminal, true), (.iTerm2, true), (.gnomeTerminal, true),
            (.ghostty, false), (.warp, false), (.tmux, false),
        ])
    func bytesPerHost(program: TerminalClient.Program, repaired: Bool) {
        TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: program)) {
            for base in ["1", "0", "#", "*"] {
                let pair = base + "\u{FE0F}"
                let emitted = TerminalClient.compensating("[\(pair)]", for: program)
                let expected = repaired ? "[\u{1B}[2X\(pair)\u{1B}[1C]" : "[\(pair)]"
                #expect(emitted == expected, "\(program.rawValue): \(emitted.debugDescription)")
            }
            // A letter's selector is ignored by every native host, so it is
            // sent as written to all of them; tmux would widen it, and is sent
            // the letter alone.
            let letter = TerminalClient.compensating("[A\u{FE0F}]", for: program)
            #expect(letter == (program == .tmux ? "[A]" : "[A\u{FE0F}]"), "\(program.rawValue)")
        }
    }

    /// Whatever each walk emits, the cursor must finish where the claim put it.
    @Test("A row of the pairs lands where its claim says, on every host", arguments: TerminalClient.Program.allCases)
    func conserves(program: TerminalClient.Program) {
        TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: program)) {
            for row in ["|1\u{FE0F}|#\u{FE0F}|*\u{FE0F}|X", "1\u{FE0F}", "x1\u{FE0F}\u{20E3}0\u{FE0F}y"] {
                let emitted = TerminalClient.compensating(row, for: program)
                let landed = emitted.cursorAdvance { TerminalClient.cursorAdvance(of: $0, on: program) }
                #expect(landed == row.strippedLength, "\(program.rawValue): \(emitted.debugDescription)")
            }
        }
    }
}
