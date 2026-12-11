//  🖥️ TUI — A Terminal UI framework for Swift
//  PaletteSemanticResolutionTests.swift
//
//  Verifies Palette highlight, emphasis, readableText and stripeFill helpers
//  resolve semantic and system colours against self.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIStyling

private struct SemanticAccentPalette: Palette {
    let id = "semantic-accent"
    let name = "Semantic Accent"
    let background = Color.rgb(20, 22, 26)
    let foreground = Color.rgb(235, 235, 240)
    let accent = Color.palette.warning
    let success = Color.rgb(0, 200, 80)
    let warning = Color.rgb(230, 175, 40)
    let error = Color.rgb(220, 50, 50)
    let info = Color.rgb(60, 140, 240)
    let border = Color.rgb(80, 85, 95)
}

@MainActor
@Suite("Palette semantic colour resolution")
struct PaletteSemanticResolutionTests {
    @Test("Palette highlightFill, emphasisFill, readableText, and stripeFill resolve semantic and system colours")
    func paletteHelpersResolveWithSelf() {
        ColorDepth.withCurrent(.truecolor) {
            let palette = SemanticAccentPalette()
            let emphasis = palette.emphasisFill(over: .palette.background)
            if case .reversed = emphasis {
                Issue.record("emphasisFill should resolve semantic accent and background into .pulse, not .reversed")
            }

            let highlight = palette.highlightFill(.palette.accent, over: .palette.background, tint: .palette.accent)
            if case .reversed = highlight {
                Issue.record("highlightFill should resolve semantic colours instead of falling back to .reversed")
            }

            let textOnAccent = palette.readableText(on: .palette.accent)
            #expect(textOnAccent.rgbComponents != nil, "readableText must return a concrete resolved colour on semantic accent")

            let onDefault = palette.readableText(on: .default)
            #expect(onDefault == palette.foreground.resolve(with: palette))

            let stripe = palette.stripeFill(over: .palette.background, at: .truecolor)
            #expect(stripe != nil, "stripeFill should resolve semantic background and accent")
        }
    }
}
