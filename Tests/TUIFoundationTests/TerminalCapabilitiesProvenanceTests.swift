//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalCapabilitiesProvenanceTests.swift
//
//  Where each answer about the terminal came from: configured, queried,
//  measured, second hand or unknown (rulings TERM-ONBOARD-1 and -3).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITerminalHost

@Suite("Terminal capabilities' provenance")
struct TerminalCapabilitiesProvenanceTests {
    private typealias Capabilities = TerminalCapabilities

    private static let source = Capabilities.Record(
        source: "terminfo.dev", revision: "aaddbbf", terminal: "kitty", terminalVersion: "0.51.1", date: "2026-11-28")

    @Test("What an app or a test builds is configured; what nobody knows, unknown")
    func builtIsConfigured() {
        let built = Capabilities(supported: .keyReleases, unsupported: .hyperlinks)
        #expect(built.provenance(of: .keyReleases) == .configured)
        #expect(built.provenance(of: .hyperlinks) == .configured)
        #expect(built.provenance(of: .pictures) == .unknown)
        #expect(Capabilities.nothingKnown.provenance(of: .keyReleases) == .unknown)
    }

    @Test("Settling records the provenance, and an undetermined feature keeps none")
    func settlingRecords() {
        let measured = Capabilities.Provenance.measured(Self.source)
        let known = Capabilities.nothingKnown.settling(.curlyUnderline, as: .supported, by: measured)
        #expect(known.provenance(of: .curlyUnderline) == measured)
        let forgotten = known.settling(.curlyUnderline, as: .undetermined, by: .queried)
        #expect(forgotten.provenance(of: .curlyUnderline) == .unknown)
        #expect(forgotten == .nothingKnown)
    }

    @Test("A group is only as trusted as its least trusted member")
    func groupIsItsWeakest() {
        let known = Capabilities.nothingKnown
            .settling(.curlyUnderline, as: .supported, by: .queried)
            .settling(.dottedUnderline, as: .supported, by: .secondHand(Self.source))
            .settling(.dashedUnderline, as: .supported, by: .configured)
        #expect(known.provenance(of: .patternedUnderline) == .secondHand(Self.source))
        #expect(known.provenance(of: [.curlyUnderline, .dashedUnderline]) == .queried)
        #expect(known.provenance(of: [.curlyUnderline, .pictures]) == .unknown)
    }

    @Test("First hand outranks second hand: configured, queried, measured, then second hand")
    func ranking() {
        let order: [Capabilities.Provenance] = [
            .configured, .queried, .measured(Self.source), .secondHand(Self.source), .unknown,
        ]
        #expect(order.map(\.trust) == order.map(\.trust).sorted(by: >))
        #expect(order.map(\.isFirstHand) == [true, true, true, false, false])
    }

    @Test("Settling from another set takes its provenance with its answers")
    func settlingFromAnother() {
        let theirs = Capabilities.nothingKnown.settling(.keyReleases, as: .supported, by: .queried)
        let mine = Capabilities(supported: .keyReleases, unsupported: [])
        #expect(mine.settling(.keyReleases, from: theirs).provenance(of: .keyReleases) == .queried)
        #expect(mine.settling(.keyReleases, from: .nothingKnown).provenance(of: .keyReleases) == .unknown)
    }

    @Test("A measured terminal's text decorations carry the reading they came from")
    func measuredDecorations() {
        let apple = Capabilities.textDecorations(of: .appleTerminal)
        guard case .measured(let record) = apple.provenance(of: .curlyUnderline) else {
            Issue.record("not measured: \(apple.provenance(of: .curlyUnderline))")
            return
        }
        #expect(record.terminal == "Apple Terminal")
        #expect(record.terminalVersion == "455.1")
        #expect(record.date == "2026-10-18")
        #expect(Capabilities.textDecorations(of: .gnomeTerminal).provenance(of: .textDecorations) == .unknown)
    }

    @Test("An Option chord shows Option as Meta, as the terminal's own answer")
    func optionAsMetaIsQueried() {
        let event = KeyEvent(key: .character("x"), alt: true)
        let learnt = Capabilities.nothingKnown.observing(event)
        #expect(learnt?.provenance(of: .optionAsMeta) == .queried)
    }

    @Test("A second-hand profile settles only what second-hand sources may, each marked second hand")
    func secondHandSettlesOnlyWhatItMay() {
        let facts: [TerminalClient.Fact] = [
            .init(.curlyUnderline, .supported, record: Self.source),
            .init(.dottedUnderline, .supported, record: Self.source),
            .init(.dashedUnderline, .supported, record: Self.source),
            .init(.underlineColor, .unsupported, record: Self.source),
            .init(.strikethrough, .supported, record: Self.source),
            // None of these may be taken second hand.
            .init(.doubleUnderline, .supported, record: Self.source),
            .init(.strikethroughColor, .supported, record: Self.source),
            .init(.hyperlinks, .supported, record: Self.source),
            .init(.keyReleases, .supported, record: Self.source),
        ]
        let profile = TerminalClient.Profile(
            id: "kitty", name: "kitty", program: .unidentified, identification: .secondHand(Self.source),
            facts: facts)
        let known = Capabilities.secondHand(profile)
        #expect(known.supported == [.patternedUnderline, .strikethrough])
        #expect(known.unsupported == .underlineColor)
        #expect(known.provenance(of: [.patternedUnderline, .underlineColor]) == .secondHand(Self.source))
        #expect(Capabilities.textDecorations(of: profile) == known)

        let measured = TerminalClient.Profile.measured(.appleTerminal)
        #expect(Capabilities.secondHand(measured) == .nothingKnown, "a measured profile has no second-hand facts")
    }
}
