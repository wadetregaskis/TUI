//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorChannelClampingTests.swift
//
//  Verifies Color.Resolved.byte and TUIStyling channel conversions clamp
//  +infinity, -infinity, NaN and out-of-range magnitudes safely.
//
//  Created by Wade Tregaskis
//  License: MIT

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

    @Test("Color channel conversions clamp NaN, infinities, and out-of-range magnitudes deterministically")
    func channelConversionsNeverTrap() {
        let nanHSB = Color.hsb(.nan, 50, 50).rgbComponents
        #expect(nanHSB != nil)
        let infHSB = Color.hsb(.infinity, 200, 200).rgbComponents
        #expect(infHSB != nil)
        let achromaticMax = Color.hsb(-720, -10, .greatestFiniteMagnitude).rgbComponents
        #expect(achromaticMax?.red == 255 && achromaticMax?.green == 255 && achromaticMax?.blue == 255)

        #expect(Color.encodedChannel(.nan) == 0)
        #expect(Color.encodedChannel(.infinity) == 255)
        #expect(Color.encodedChannel(-.infinity) == 0)

        #expect(Color.mixedByte(10, 200, phase: .nan) == 0)
        #expect(Color.mixedByte(10, 200, phase: .infinity) == 255)

        #expect(Color.rgb(120, 180, 240).opacity(.infinity).alpha == 255)
        #expect(Color.rgb(120, 180, 240).opacity(.nan).alpha == 0)
    }
}
