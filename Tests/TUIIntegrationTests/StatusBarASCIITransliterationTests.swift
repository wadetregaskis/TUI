//  🖥️ TUI — A Terminal UI framework for Swift
//  StatusBarASCIITransliterationTests.swift
//
//  Verifies StatusBar transliterates tooltip rows and measures ASCII
//  shortcuts for translucent opacity claims.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUISearch
@testable import TUIStrings
@testable import TUIStyling
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("StatusBar ASCII transliteration and opacity claims")
struct StatusBarASCIITransliterationTests {
    @Test("StatusBar opacity claims and tooltips use ASCII-transliterated cell widths")
    func statusBarASCIIOpacityClaimsAndTooltips() throws {
        var highlight = Color.cyan
        highlight.alpha = 128
        let bar = StatusBar(
            userItems: [StatusBarItem(shortcut: Shortcut.escape, label: "Quit")],
            systemItems: [],
            style: .compact,
            alignment: .leading,
            highlightColor: highlight,
            labelColor: .white,
            tooltipLines: ["Привіт"])
        let context = makeRenderContext(width: 40, height: bar.height) { environment, _ in
            environment.locale = Locale(identifier: "uk")
            environment.textSpelling = .ascii(.standard)
        }
        let buffer = renderToBuffer(bar, context: context)
        let plain = buffer.lines.map(\.stripped).joined(separator: "\n")
        let expectedTooltip = TextTransliteration.spelled("Привіт", as: .ascii(.standard))
        #expect(plain.contains(expectedTooltip), "StatusBar tooltip was not transliterated to ASCII:\n\(plain)")

        // Under ASCII spelling, "⎋" spells as "Esc" (3 columns), not 1 column.
        let highlightClaim = try #require(buffer.opacityRegions.first { $0.inkOpacity < 1.0 && $0.offsetY == 1 })
        #expect(highlightClaim.width == 3, "Expected Esc shortcut opacity claim width 3, got \(highlightClaim)")
    }
}
