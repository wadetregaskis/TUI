//  🖥️ TUI — A Terminal UI framework for Swift
//  DitheringStrengthTests.swift
//
//  `DitheringMode.floydSteinberg(strength:)` scales diffused quantisation error
//  smoothly between `.none` (`0`) and full `.floydSteinberg` (`1`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIImage
@testable import TUIStyling

@Suite("Configurable Floyd–Steinberg dithering strength")
struct DitheringStrengthTests {
    /// A smooth 32 × 16 horizontal gradient from level 20 to level 220.
    private static var gradient: RGBAImage {
        var pixels: [RGBA] = []
        pixels.reserveCapacity(32 * 16)
        for _ in 0..<16 {
            for x in 0..<32 {
                let level = UInt8(20 + (x * 200) / 31)
                pixels.append(RGBA(r: level, g: level, b: level))
            }
        }
        return RGBAImage(width: 32, height: 16, pixels: pixels)
    }

    /// Counts adjacent horizontal pixel transitions along rows — higher dither
    /// strength produces more high-frequency stipple transitions across bands.
    private func transitions(in image: RGBAImage) -> Int {
        var count = 0
        for y in 0..<image.height {
            for x in 1..<image.width where image.pixel(at: x, y) != image.pixel(at: x - 1, y) {
                count += 1
            }
        }
        return count
    }

    @Test("Strength 0 matches .none, strength 1 matches .floydSteinberg, and 0.5 produces intermediate stippling")
    func strengthInterpolatesDiffusion() {
        let source = Self.gradient
        for mode: ASCIIColorMode in [.mono, .palette(.shades(4)), .ansi16] {
            let none = ASCIIConverter(colorMode: mode, dithering: .none)
                .recoloured(source, width: 32, height: 16)
            let zero = ASCIIConverter(colorMode: mode, dithering: .floydSteinberg(strength: 0))
                .recoloured(source, width: 32, height: 16)
            let half = ASCIIConverter(colorMode: mode, dithering: .floydSteinberg(strength: 0.5))
                .recoloured(source, width: 32, height: 16)
            let full = ASCIIConverter(colorMode: mode, dithering: .floydSteinberg)
                .recoloured(source, width: 32, height: 16)
            let explicitOne = ASCIIConverter(colorMode: mode, dithering: .floydSteinberg(strength: 1))
                .recoloured(source, width: 32, height: 16)

            #expect(zero.pixels == none.pixels, "strength 0 matches .none in \(mode)")
            #expect(explicitOne.pixels == full.pixels, "strength 1 matches .floydSteinberg in \(mode)")
            #expect(half.pixels != none.pixels && half.pixels != full.pixels, "strength 0.5 is distinct in \(mode)")
            #expect(transitions(in: none) < transitions(in: half))
            #expect(transitions(in: half) < transitions(in: full))
        }
    }

    @Test("Posterization honours configurable dithering strength at trueColor")
    func posterizationStrength() {
        let source = Self.gradient
        let none = ASCIIConverter(colorMode: .trueColor, dithering: .none, posterizationLevels: 3)
            .recoloured(source, width: 32, height: 16)
        let half = ASCIIConverter(
            colorMode: .trueColor, dithering: .floydSteinberg(strength: 0.5), posterizationLevels: 3
        ).recoloured(source, width: 32, height: 16)
        let full = ASCIIConverter(colorMode: .trueColor, dithering: .floydSteinberg, posterizationLevels: 3)
            .recoloured(source, width: 32, height: 16)

        #expect(transitions(in: none) < transitions(in: half))
        #expect(transitions(in: half) < transitions(in: full))
    }

    @Test("Non-finite dithering strength and mono threshold never trap")
    func nonFiniteStrengthAndThresholdDoNotTrap() {
        let source = Self.gradient
        let none = ASCIIConverter(colorMode: .mono, dithering: .none)
            .recoloured(source, width: 32, height: 16)
        let nanDither = ASCIIConverter(
            colorMode: .mono(threshold: .nan),
            dithering: .floydSteinberg(strength: .nan)
        ).recoloured(source, width: 32, height: 16)
        #expect(nanDither.pixels == none.pixels)

        let nanPosterize = ASCIIConverter(
            colorMode: .trueColor,
            dithering: .floydSteinberg(strength: .nan),
            posterizationLevels: 3
        ).recoloured(source, width: 32, height: 16)
        let plainPosterize = ASCIIConverter(
            colorMode: .trueColor, dithering: .none, posterizationLevels: 3
        ).recoloured(source, width: 32, height: 16)
        #expect(nanPosterize.pixels == plainPosterize.pixels)
    }
}
