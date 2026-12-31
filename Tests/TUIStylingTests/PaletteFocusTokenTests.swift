//  🖥️ TUI — A Terminal UI framework for Swift
//  PaletteFocusTokenTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIStyling

private struct DefaultFocusPalette: Palette {
    let id = "default-focus"
    let name = "Default focus"
    let background = Color.rgb(10, 10, 14)
    let foreground = Color.rgb(230, 230, 235)
    let accent = Color.rgb(40, 180, 220)
    let success = Color.green
    let warning = Color.yellow
    let error = Color.red
    let info = Color.blue
    let border = Color.gray
}

private struct DistinctFocusPalette: Palette {
    let id = "distinct-focus"
    let name = "Distinct focus"
    let background = Color.rgb(10, 10, 14)
    let foreground = Color.rgb(230, 230, 235)
    let accent = Color.rgb(40, 180, 220)
    let focus = Color.rgb(255, 140, 0).opacity(0.5)
    let focusBackground = Color.rgb(30, 50, 70).opacity(0.5)
    let cursorColor = Color.rgb(255, 220, 60).opacity(0.5)
    let fieldBackground = Color.rgb(20, 24, 30).opacity(0.5)
    let success = Color.green
    let warning = Color.yellow
    let error = Color.red
    let info = Color.blue
    let border = Color.gray
}

@Suite("Palette.focus and semantic focus/field tokens")
struct PaletteFocusTokenTests {
    @Test("Palette.focus defaults to accent and SystemPalette matches accent")
    func focusDefaultsToAccent() {
        let custom = DefaultFocusPalette()
        #expect(custom.focus == custom.accent)
        #expect(Color.palette.focus.resolve(with: custom) == custom.accent)

        for preset in SystemPalette.Preset.allCases {
            let palette = SystemPalette(preset)
            #expect(palette.focus == palette.accent)
            #expect(PaletteRoleSnapshot(palette).focus == palette.accent.resolve(with: palette))
        }
    }

    @Test("Semantic focus, focusBackground, cursorColor, and fieldBackground resolve and compose alpha")
    func tokensResolveAndComposeAlpha() throws {
        let palette = DistinctFocusPalette()
        #expect(Color.palette.focus.resolve(with: palette) == palette.focus)
        #expect(Color.palette.focusBackground.resolve(with: palette) == palette.focusBackground)
        #expect(Color.palette.cursorColor.resolve(with: palette) == palette.cursorColor)
        #expect(Color.palette.fieldBackground.resolve(with: palette) == palette.fieldBackground)

        // Composing reference alpha with a 50% slot yields roughly 25% alpha (64/255).
        let composed = Color.palette.focus.opacity(0.5).resolve(with: palette)
        #expect(composed.alpha > 55 && composed.alpha < 75, "got alpha \(composed.alpha)")
        let got = try #require(composed.rgbComponents)
        let expected = try #require(palette.focus.rgbComponents)
        #expect(got == expected)

        // Distinct focus differs from accent in PaletteRoleSnapshot.
        let snapshot = PaletteRoleSnapshot(palette)
        #expect(snapshot.focus == palette.focus)
        #expect(snapshot.focus != snapshot.accent)
    }

    @Test("SemanticColor raw values round-trip for the four new tokens")
    func rawValueRoundTrip() {
        for token in [SemanticColor.focus, .focusBackground, .cursorColor, .fieldBackground] {
            #expect(SemanticColor(rawValue: token.rawValue) == token)
        }
    }
}
