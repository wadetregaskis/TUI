//  🖥️ TUI — A Terminal UI framework for Swift
//  PredefinedPaletteTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIStyling

// MARK: - Green Palette Tests

@MainActor
@Suite("Green Palette Tests")
struct GreenPaletteTests {

    @Test("Green palette foregrounds get progressively dimmer")
    func greenForegroundLuminanceOrder() throws {
        let palette = SystemPalette(.green)
        let fgLum = try #require(palette.foreground.relativeLuminance)
        let fgSecLum = try #require(palette.foregroundSecondary.relativeLuminance)
        let fgTerLum = try #require(palette.foregroundTertiary.relativeLuminance)

        #expect(fgLum > fgSecLum, "foreground should be brighter than foregroundSecondary")
        #expect(fgSecLum > fgTerLum, "foregroundSecondary should be brighter than foregroundTertiary")
    }
}
