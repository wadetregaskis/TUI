//  🖥️ TUI — A Terminal UI framework for Swift
//  BitmapSliceAndScalingBoundsTests.swift
//
//  Verifies RGBAImage crop/slice and _ImageCore pixelSize handle
//  non-finite and extreme inputs without trapping.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIBitmaps
@testable import TUIFoundation
@testable import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("Bitmap slice and scaling bounds")
struct BitmapSliceAndScalingBoundsTests {
    @Test("RGBAImage crop and pixelSize handle non-finite and extreme bounds without trapping")
    func nonFiniteCropAndPixelSizeNeverTrap() {
        let image = RGBAImage(
            width: 4, height: 4, pixels: Array(repeating: RGBA(r: 1, g: 2, b: 3, a: 255), count: 16))
        let croppedNaN = image.croppedToLeading(fraction: (.nan, .infinity))
        #expect((1...4).contains(croppedNaN.width) && (1...4).contains(croppedNaN.height))

        let croppedAspect = image.croppedSize(toAspectOf: 10_000, 1)
        #expect((1...4).contains(croppedAspect.width) && (1...4).contains(croppedAspect.height))

        let maxFitted = _ImageCore.pixelSize(of: (4, 4), fitting: (.max, .max))
        #expect(maxFitted == (4, 4))
    }

    @Test("RGBAImage.sliceMap does not trap on integer overflow when fittedCells is Int.max")
    func sliceMapHandlesOverflowingCapCells() {
        let map = RGBAImage.sliceMap(
            source: 2, leading: 1, trailing: 1, cells: 10, fittedCells: .max, tiles: false)
        #expect(!map.isEmpty)
        #expect(map.allSatisfy { (0..<2).contains($0) })
    }
}
