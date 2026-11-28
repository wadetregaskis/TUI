//  🖥️ TUI — A Terminal UI framework for Swift
//  SFSymbolsDrawingTests.swift
//
//  Whether SF Symbols are drawn: the launch decision (`TUI_SF_SYMBOLS`, else
//  this Mac's font where the user is provably at it, owner ruling O-16) and
//  `\.drawsSFSymbols`, which every view that draws a symbol reads.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

@MainActor
@Suite("Drawing SF Symbols: the launch decision and the environment's value")
struct SFSymbolsDrawingTests {
    /// A desk session's chain, as `SessionLocalityTests` has it.
    static let deskChain = ["zsh", "login", "Terminal", "launchd"]

    /// The launch decision under `environment`, the locality asked of the same
    /// environment over a desk's chain — `SessionLocality`'s own decision, so
    /// an ssh variable there is what makes the session remote — and the font
    /// installed, so only the locality and the variable decide.
    private func decision(_ environment: [String: String], fontAvailable: Bool = true) -> Bool {
        TerminalClient.drawsSFSymbolsAtLaunch(
            environment: environment, fontAvailable: fontAvailable,
            isLocal: {
                SessionLocality.isLocal(
                    environment: environment, ownChain: Self.deskChain, tmuxClientChains: nil, inTmux: false)
            })
    }

    static let ssh = ["SSH_CONNECTION": "10.0.0.1 5000 10.0.0.2 22"]

    @Test("Unset, symbols are drawn at the desk where the font is, and not over ssh")
    func unsetFollowsLocality() {
        #expect(decision([:]))
        #expect(!decision(Self.ssh), "the serving Mac's font says nothing of the user's terminal")
        #expect(!decision([:], fontAvailable: false))
    }

    @Test("TUI_SF_SYMBOLS=1 draws them over ssh and without the font; 0 never")
    func variableDecides() {
        #expect(decision(Self.ssh.merging(["TUI_SF_SYMBOLS": "1"]) { $1 }))
        #expect(decision(["TUI_SF_SYMBOLS": "1"], fontAvailable: false))
        #expect(!decision(["TUI_SF_SYMBOLS": "0"]))
        // Anything else is ignored, as an empty variable is.
        #expect(!decision(Self.ssh.merging(["TUI_SF_SYMBOLS": "yes"]) { $1 }))
        #expect(!decision(Self.ssh.merging(["TUI_SF_SYMBOLS": ""]) { $1 }))
    }

    @Test("The variable is read before the locality, which is asked only where it matters")
    func localityAskedOnlyWhenNeeded() {
        var asked = 0
        let isLocal = {
            asked += 1
            return true
        }
        _ = TerminalClient.drawsSFSymbolsAtLaunch(environment: ["TUI_SF_SYMBOLS": "0"], fontAvailable: true, isLocal: isLocal)
        _ = TerminalClient.drawsSFSymbolsAtLaunch(environment: [:], fontAvailable: false, isLocal: isLocal)
        #expect(asked == 0, "inside tmux the question costs a subprocess")
    }

    // MARK: - The views

    /// The rendered text, its trailing padding removed.
    private func text(_ view: some View, width: Int = 30) -> String {
        renderToBuffer(view, context: makeBareRenderContext(width: width, height: 4))
            .lines
            .map { $0.stripped.replacingOccurrences(of: " +$", with: "", options: .regularExpression) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @Test("Over ssh, a symbol label shows its title alone and an image draws nothing")
    func remoteDrawsNoSymbols() {
        let drawn = decision(Self.ssh)
        #expect(text(Label("Star", systemImage: "star").environment(\.drawsSFSymbols, drawn)) == "Star")
        #expect(text(Label("Star", systemImage: "star").labelStyle(.iconOnly).environment(\.drawsSFSymbols, drawn)) == "Star")
        let builder = Label { Text(verbatim: "Star") } icon: { Image(systemName: "star").foregroundStyle(.red) }
        #expect(text(builder.labelStyle(.iconOnly).environment(\.drawsSFSymbols, drawn)) == "Star")
        #expect(text(Image(systemName: "star").environment(\.drawsSFSymbols, drawn)).isEmpty)
    }

    // The table is compiled in on Apple platforms alone, so only there can a
    // symbol be forced to draw.
    #if canImport(AppKit)
        @Test("TUI_SF_SYMBOLS=1 draws the symbol over ssh, whatever this Mac's font")
        func forcedDrawsSymbols() throws {
            let star = try #require(SFSymbol.glyph(named: "star"))
            let drawn = decision(Self.ssh.merging(["TUI_SF_SYMBOLS": "1"]) { $1 }, fontAvailable: false)
            #expect(text(Label("Star", systemImage: "star").environment(\.drawsSFSymbols, drawn)) == star + " Star")
            #expect(text(Image(systemName: "star").environment(\.drawsSFSymbols, drawn)) == star)
            let filled = try #require(SFSymbol.glyph(named: "star.fill"))
            #expect(
                text(Label("Star", systemImage: "star").symbolVariant(.fill).environment(\.drawsSFSymbols, drawn))
                    == filled + " Star")
        }

        @Test("TUI_SF_SYMBOLS=0 draws none, at the desk with the font")
        func refusedDrawsNone() {
            let drawn = decision(["TUI_SF_SYMBOLS": "0"])
            #expect(text(Label("Star", systemImage: "star").environment(\.drawsSFSymbols, drawn)) == "Star")
            #expect(text(Image(systemName: "star").environment(\.drawsSFSymbols, drawn)).isEmpty)
        }

        /// An app's own `.environment` goes over the launch's decision, for its
        /// subtree, either way.
        @Test("The environment value an app sets overrides the launch decision")
        func environmentOverrides() throws {
            let star = try #require(SFSymbol.glyph(named: "star"))
            let launch = decision(Self.ssh)
            let forced = VStack {
                Label("Star", systemImage: "star").environment(\.drawsSFSymbols, true)
            }
            .environment(\.drawsSFSymbols, launch)
            #expect(text(forced) == star + " Star")
            let refused = VStack {
                Label("Star", systemImage: "star").environment(\.drawsSFSymbols, false)
            }
            .environment(\.drawsSFSymbols, true)
            #expect(text(refused) == "Star")
        }
    #endif
}
