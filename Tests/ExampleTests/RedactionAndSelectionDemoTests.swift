//  🖥️ TUI — A Terminal UI framework for Swift
//  RedactionAndSelectionDemoTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Foundation
import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("The Text Styles page's Placeholders section", .serialized)
struct RedactionAndSelectionDemoTests {
    @Test("Enabling Show activity sweeps a visible glint across the placeholder lines")
    func showActivityAnimatesPlaceholder() {
        for depth: ColorDepth in [.truecolor, .palette256] {
            ColorDepth.withCurrent(depth) {
                let app = TestApp(width: 100, height: 20) {
                    RedactionAndSelectionDemo()
                        .theme(Theme(palette: SystemPalette(.green)))
                }
                app.date = Date(timeIntervalSinceReferenceDate: 0)
                let initialLines = app.screen.lines
                var sawGlintGlyphs = false
                for _ in 0..<10 {
                    app.advance(by: .milliseconds(100))
                    let current = app.screen.lines.joined(separator: "\n")
                    if current.contains("▒") || current.contains("▓") {
                        sawGlintGlyphs = true
                        // The unredacted heading stays readable.
                        #expect(current.contains("page.textStyles.redacted.heading"))
                        break
                    }
                }
                #expect(sawGlintGlyphs, "Show activity must sweep a visible glint across placeholder cells at \(depth): \(initialLines)")
            }
        }
    }

    @Test("Hide private data redacts the street address and email while keeping the contact name visible")
    func hidePrivateDataRedactsStreetAddressAndEmailOnly() throws {
        let app = TestApp(width: 100, height: 20) {
            RedactionAndSelectionDemo()
        }
        // Turn off "Still loading" so only privacy redaction applies.
        try app.click("page.textStyles.redacted.loading")
        #expect(app.screen.contains("Ada Lovelace"))
        #expect(app.screen.contains("12 St James's Square, London"))
        #expect(app.screen.contains("ada@example.com"))

        // Turn on "Hide private data": name stays visible, street address and email are hidden.
        try app.click("page.textStyles.redacted.private")
        #expect(app.screen.contains("Ada Lovelace"))
        #expect(!app.screen.contains("12 St James's Square, London"), "street address remained visible:\n\(app.screen.text)")
        #expect(!app.screen.contains("ada@example.com"), "email remained visible:\n\(app.screen.text)")
    }
}

#endif
