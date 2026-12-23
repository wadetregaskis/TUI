//  🖥️ TUI — A Terminal UI framework for Swift
//  PictureMixTests.swift
//
//  A veil or a fade over a picture changes its pixels from a table of each
//  channel's 256 values, and works a run of one colour out once. The bytes
//  are those of the arithmetic done for every pixel.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("A picture's pixels under a mix")
struct PictureMixTests {
    /// Every value of a channel, in each channel, with an alpha of its own.
    private static let everyValue: [UInt8] = {
        var pixels: [UInt8] = []
        for value in UInt8.min...UInt8.max {
            pixels.append(value)
            pixels.append(255 - value)
            pixels.append(value &* 7)
            pixels.append(value &* 3)
        }
        return pixels
    }()

    /// `pixels` changed by `change`, a pixel at a time, alpha left alone.
    private func eachPixel(_ pixels: [UInt8], _ change: ([UInt8]) -> [UInt8]) -> [UInt8] {
        var changed: [UInt8] = []
        for at in stride(from: 0, to: pixels.count, by: 4) {
            changed += change(Array(pixels[at..<(at + 3)]))
            changed.append(pixels[at + 3])
        }
        return changed
    }

    @Test("Toward a colour, plainly and in linear light", arguments: [false, true])
    func towardAColour(linearLight: Bool) {
        let toward: [UInt8] = [12, 130, 251]
        for step in 1...64 {
            let fraction = Double(step) / 64
            let expected = eachPixel(Self.everyValue) { pixel in
                var mixed: [UInt8] = []
                for (value, toward) in zip(pixel, toward) {
                    if linearLight {
                        let kept = Color.linearChannel(value) * (1 - fraction)
                        mixed.append(Color.encodedChannel(kept + Color.linearChannel(toward) * fraction))
                    } else {
                        let kept = Double(value) * (1 - fraction)
                        mixed.append(UInt8.clampedByte(kept + Double(toward) * fraction))
                    }
                }
                return mixed
            }
            let transform = ImageTransform(
                blurs: false, toward: (toward[0], toward[1], toward[2]), fraction: fraction, linearLight: linearLight)
            let found = DerivedImages.applying(transform, to: Self.everyValue, width: 256, height: 1)
            #expect(found == expected, "\(step) of 64")
        }
    }

    @Test("Toward each pixel's own grey, through runs of one colour")
    func towardGrey() {
        var random = ScanRandom(seed: 41)
        // Black first, as the walk starts out expecting, then runs.
        var pixels: [UInt8] = [0, 0, 0, 255]
        for _ in 0..<200 {
            let pixel = (0..<4).map { _ in UInt8.random(in: 0...255, using: &random) }
            for _ in 0..<Int.random(in: 1...5, using: &random) { pixels += pixel }
        }
        for step in [1, 24, 64] {
            let expected = eachPixel(pixels) { pixel in
                let moved = Color.saturated(
                    red: pixel[0], green: pixel[1], blue: pixel[2], keeping: 1 - Double(step) / 64)
                return [moved.red, moved.green, moved.blue]
            }
            let found = DerivedImages.applying(
                ImageTransform(greying: Double(step) / 64), to: pixels, width: pixels.count / 4, height: 1)
            #expect(found == expected, "\(step) of 64")
        }
    }
}
