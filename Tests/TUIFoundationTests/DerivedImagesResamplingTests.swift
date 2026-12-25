//  🖥️ TUI — A Terminal UI framework for Swift
//  DerivedImagesResamplingTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation

/// The small copy the terminal image store keeps of a picture it sent, to
/// derive dimmed and frosted copies from, is shrunk by the resampler every
/// picture is (`PixelResampler`; owner 2026-11-22, O-36 (a)).
@Suite("A sent picture's small copy is shrunk as every picture is")
struct DerivedImagesResamplingTests {

    /// It averaged straight colour beside alpha, so a transparent pixel's
    /// stored colour (green here, to show if it leaks) bled into its opaque
    /// neighbour: half red and half green, at half coverage.
    @Test("A transparent pixel lends the small copy no colour")
    func transparentLendsNoColour() {
        let red: [UInt8] = [255, 0, 0, 255]
        let clear: [UInt8] = [0, 255, 0, 0]
        // Three to two: the second covers half of the red and all of the clear.
        let out = DerivedImages.downsampled((red + red + clear, .rgba, 3, 1), to: (2, 1))
        #expect(Array(out[0..<4]) == [255, 0, 0, 255] as [UInt8], "\(out)")
        #expect(Array(out[4..<8]) == [255, 0, 0, 85] as [UInt8], "\(out)")
    }

    /// A ratio that is not whole shares the pixel on the boundary between the
    /// two it falls in, where it went whole to one of them.
    @Test("A fractional ratio shares the boundary pixel; RGB comes out opaque")
    func fractionalRatioShares() {
        let out = DerivedImages.downsampled(([0, 0, 0, 255, 255, 255, 0, 0, 0], .rgb, 3, 1), to: (2, 1))
        #expect(out == [85, 85, 85, 255, 85, 85, 85, 255], "\(out)")
    }

    /// Enlarging is as it was: each pixel the one it falls in.
    @Test("Enlarging repeats the pixel each falls in")
    func enlargingRepeats() {
        let out = DerivedImages.downsampled(([10, 20, 30, 200, 100, 50], .rgb, 2, 1), to: (4, 1))
        #expect(out == [10, 20, 30, 255, 10, 20, 30, 255, 200, 100, 50, 255, 200, 100, 50, 255], "\(out)")
    }

    @Test("An empty size or picture gives nothing to draw, not a trap")
    func emptyIsTransparent() {
        #expect(DerivedImages.downsampled(([], .rgba, 0, 0), to: (2, 1)) == [UInt8](repeating: 0, count: 8))
        #expect(DerivedImages.downsampled(([1, 2, 3, 4], .rgba, 1, 1), to: (0, 3)).isEmpty)
    }

    @Test("RGB pixels kept whole come out opaque RGBA; a short buffer is cut at its last whole pixel")
    func rgbKeptAsRGBA() {
        #expect(DerivedImages.rgba(([1, 2, 3, 4, 5, 6], .rgb, 2, 1)) == [1, 2, 3, 255, 4, 5, 6, 255])
        #expect(DerivedImages.rgba(([1, 2, 3, 4, 5], .rgb, 2, 1)) == [1, 2, 3, 255])
        #expect(DerivedImages.rgba(([9, 8, 7, 6], .rgba, 1, 1)) == [9, 8, 7, 6])
    }

    @Test("Wide strips and pictures under fullPixelLimit keep SmallCopy lazy; dropped frames over 256 KB downsample eagerly")
    func smallCopyLazinessPolicy() {
        var derived = DerivedImages()
        // 1544 x 68 RGB = 314,976 bytes (> 256 KB heldPixelLimit, < 4 MB fullPixelLimit).
        let stripBytes = [UInt8](repeating: 42, count: 1544 * 68 * 3)
        let strip = (bytes: stripBytes, format: KittyGraphics.PixelFormat.rgb, width: 1544, height: 68)

        // Caller holds the tile bytes (TileSignature): stays lazy even if keepsOwnPixels is false.
        derived.remember(1, columns: 193, rows: 4, pixels: strip, keepsOwnPixels: false, pixelsHeldByCaller: true)
        #expect(!derived.hasMadeSmallCopy(of: 1))

        // Ordinary picture under fullPixelLimit (keepsOwnPixels: true): source.full retains pixels, so SmallCopy stays lazy.
        derived.remember(2, columns: 193, rows: 4, pixels: strip, keepsOwnPixels: true, pixelsHeldByCaller: false)
        #expect(!derived.hasMadeSmallCopy(of: 2))

        // Playing picture frame that drops its own pixels (> 256 KB): SmallCopy downsamples eagerly so original can go.
        derived.remember(3, columns: 193, rows: 4, pixels: strip, keepsOwnPixels: false, pixelsHeldByCaller: false)
        #expect(derived.hasMadeSmallCopy(of: 3))

        // Picture over fullPixelLimit (4 MB) when cropping is supported and caller doesn't hold pixels: eager.
        let huge = (bytes: [UInt8](repeating: 7, count: 1025 * 1025 * 4), format: KittyGraphics.PixelFormat.rgba, width: 1025, height: 1025)
        KittyGraphics.withClassicPlacementsCrop(true) {
            derived.remember(4, columns: 100, rows: 50, pixels: huge, keepsOwnPixels: true, pixelsHeldByCaller: false)
            #expect(derived.hasMadeSmallCopy(of: 4))
        }
    }
}
