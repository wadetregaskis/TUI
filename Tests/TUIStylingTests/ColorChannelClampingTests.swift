//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorChannelClampingTests.swift
//
//  Verifies Color.Resolved.byte and TUIStyling channel conversions clamp
//  +infinity, -infinity, NaN and out-of-range magnitudes safely.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIStyling

@MainActor
@Suite("Color channel and resolved byte clamping")
struct ColorChannelClampingTests {
    @Test("Color.Resolved.byte clamps +infinity and huge Doubles to 255 rather than 0")
    func resolvedColorClampsPositiveInfinityToWhite() {
        let infRed = Color(.sRGB, red: .infinity, green: 0, blue: 0, opacity: 1)
        let infRGB = infRed.rgbComponents
        #expect(infRGB?.red == 255 && infRGB?.green == 0 && infRGB?.blue == 0, "expected red=255, got \(String(describing: infRGB))")

        let hugeGreen = Color(.sRGB, red: 0, green: 1e39, blue: -.infinity, opacity: 1)
        let hugeRGB = hugeGreen.rgbComponents
        #expect(hugeRGB?.red == 0 && hugeRGB?.green == 255 && hugeRGB?.blue == 0, "expected green=255, got \(String(describing: hugeRGB))")

        let nanBlue = Color(.sRGB, red: 0, green: 0, blue: .nan, opacity: 1)
        let nanRGB = nanBlue.rgbComponents
        #expect(nanRGB?.red == 0 && nanRGB?.green == 0 && nanRGB?.blue == 0)
    }

    @Test("Color channel conversions handle NaN, infinities, and out-of-range magnitudes without trapping")
    func channelConversionsNeverTrap() {
        _ = Color.hsb(.nan, 50, 50)
        _ = Color.hsb(.infinity, 200, 200)
        _ = Color.hsb(-720, -10, .greatestFiniteMagnitude)
        _ = Color.encodedChannel(.nan)
        _ = Color.encodedChannel(.infinity)
        _ = Color.encodedChannel(-.infinity)
        _ = Color.mixedByte(10, 200, phase: .nan)
        _ = Color.mixedByte(10, 200, phase: .infinity)
        _ = Color.rgb(120, 180, 240).opacity(.infinity)
        _ = Color.rgb(120, 180, 240).opacity(.nan)
    }
}
