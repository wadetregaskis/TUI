//  🖥️ TUI — A Terminal UI framework for Swift
//  TabSymbolDrawingTests.swift
//
//  A tab's SF Symbol is drawn before its title exactly where the tab view's
//  environment draws symbols (`\.drawsSFSymbols`, owner ruling O-16): a tab is
//  declared before any environment is known, so the tab view adds it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITabs
@testable import TUITestSupport

@MainActor
@Suite("A tab's symbol follows the environment")
struct TabSymbolDrawingTests {
    private func strip(drawingSymbols: Bool) -> String {
        let view = TabView {
            Tab("Inbox", systemImage: "tray") { Text("INBOX BODY") }
            Tab("Sent", systemImage: "paperplane") { Text("SENT BODY") }
        }
        .environment(\.drawsSFSymbols, drawingSymbols)
        return renderToBuffer(view, context: makeBareRenderContext(width: 40, height: 6))
            .lines.map(\.stripped).joined(separator: "\n")
    }

    @Test("Where symbols are not drawn, the strip shows the titles alone")
    func noSymbols() throws {
        let drawn = strip(drawingSymbols: false)
        #expect(drawn.contains("Inbox"))
        if let tray = SFSymbol.glyph(named: "tray") {
            #expect(!drawn.contains(tray), "\(drawn)")
        }
    }

    // The name table is compiled in on Apple platforms alone.
    #if canImport(AppKit)
        @Test("Where symbols are drawn, each title has its symbol before it, whatever this Mac's font")
        func symbols() throws {
            let tray = try #require(SFSymbol.glyph(named: "tray"))
            let drawn = strip(drawingSymbols: true)
            #expect(drawn.contains(tray + " Inbox"), "\(drawn)")
        }
    #endif

    @Test("A tab's settings title carries its symbol as the strip's does")
    func settingsTitles() {
        let view = TabView {
            Tab("Inbox", systemImage: "tray") { Text("INBOX BODY") }
        }
        var off = EnvironmentValues()
        off.drawsSFSymbols = false
        #expect(view.settingsTabs(in: off).map(\.title) == ["Inbox"])
        var on = EnvironmentValues()
        on.drawsSFSymbols = true
        let glyph = SFSymbol.glyph(named: "tray")
        #expect(view.settingsTabs(in: on).map(\.title) == [glyph.map { (symbol: String) -> String in symbol + " Inbox" } ?? "Inbox"] as [String?])
    }
}
