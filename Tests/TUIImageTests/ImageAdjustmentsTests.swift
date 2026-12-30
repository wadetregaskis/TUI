//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageAdjustmentsTests.swift
//
//  Exposure, black point, highlights and contrast: each leaves a picture
//  alone at its default, and does what a photo editor's does (the owner,
//  2026-10-28, afternoon list #29).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIImage

@Suite("Image adjustments")
struct ImageAdjustmentsTests {
    /// The adjusted byte of `byte`.
    private func adjusted(_ byte: UInt8, _ adjustments: ImageAdjustments) -> UInt8 {
        adjustments.table()[Int(byte)]
    }

    @Test("Nothing given changes nothing")
    func identity() {
        #expect(ImageAdjustments.none.isIdentity)
        #expect(ImageAdjustments.none.table() == (0...255).map { (level: Int) -> UInt8 in UInt8(level) })
    }

    @Test("A stop of exposure doubles a channel's light, and clips at white")
    func exposure() {
        let brighter = ImageAdjustments(exposure: 1)
        #expect(adjusted(64, brighter) == 128)
        #expect(adjusted(200, brighter) == 255)
        #expect(adjusted(64, ImageAdjustments(exposure: -1)) == 32)
    }

    @Test("The black point sends what is at or below it to black and spreads the rest")
    func blackPoint() {
        let lifted = ImageAdjustments(blackPoint: 0.5)
        #expect(adjusted(100, lifted) == 0)
        #expect(adjusted(255, lifted) == 255)
        #expect(adjusted(191, lifted) == 127)
    }

    @Test("Contrast pushes tones from mid-grey, and at -1 flattens them to it")
    func contrast() {
        #expect(adjusted(64, ImageAdjustments(contrast: -1)) == 128)
        #expect(adjusted(200, ImageAdjustments(contrast: -1)) == 128)
        #expect(adjusted(160, ImageAdjustments(contrast: 1)) > 160)
        #expect(adjusted(96, ImageAdjustments(contrast: 1)) < 96)
    }

    @Test("Highlights move only the top half")
    func highlights() {
        let recovered = ImageAdjustments(highlights: -0.5)
        #expect(adjusted(100, recovered) == 100, "the bottom half is untouched")
        #expect(adjusted(255, recovered) < 255, "near-white drawn in")
    }

    @Test("Adjusting a picture keeps each pixel's alpha")
    func keepsAlpha() {
        var image = RGBAImage(width: 1, height: 1, pixels: [RGBA(r: 64, g: 64, b: 64, a: 77)])
        ImageAdjustments(exposure: 1).apply(to: &image)
        #expect(image.pixels[0] == RGBA(r: 128, g: 128, b: 128, a: 77))
    }

    @Test("Non-finite adjustments clamp cleanly without trapping")
    func nonFiniteAdjustmentsNeverTrap() {
        let extreme = [
            ImageAdjustments(exposure: .infinity),
            ImageAdjustments(exposure: -.infinity),
            ImageAdjustments(exposure: .nan),
            ImageAdjustments(blackPoint: 1.0, highlights: .infinity, contrast: .infinity),
            ImageAdjustments(blackPoint: .nan, highlights: .nan, contrast: -.infinity),
        ]
        for adjustment in extreme {
            let lut = adjustment.table()
            #expect(lut.count == 256)
            var image = RGBAImage(width: 1, height: 1, pixels: [RGBA(r: 128, g: 64, b: 200, a: 255)])
            adjustment.apply(to: &image)
            #expect(image.pixels[0].a == 255)
        }
    }

    @Test("Extreme positive exposure keeps pure black at 0 and still flattens under contrast -1")
    func extremeExposurePreservesBlackAndContrast() {
        // 0 * pow(2, 1024) overflows pow to +.infinity and yields NaN; black must stay black.
        #expect(adjusted(0, ImageAdjustments(exposure: 1024)) == 0)
        #expect(adjusted(1, ImageAdjustments(exposure: 1024)) == 255)
        // Wide finite exposure + blackPoint overflows `(tone - black) / (1 - black)` to +.infinity;
        // contrast -1 must still flatten every tone to mid-grey (128), not drop to black (0).
        let flattened = ImageAdjustments(exposure: 1023, blackPoint: 0.5, contrast: -1)
        #expect(adjusted(255, flattened) == 128)
    }
}
