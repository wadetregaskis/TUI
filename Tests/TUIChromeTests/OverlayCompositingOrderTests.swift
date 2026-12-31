//  🖥️ TUI — A Terminal UI framework for Swift
//  OverlayCompositingOrderTests.swift
//
//  The order the screen root composites its floating layers in, where the
//  level and the z index tie: content past its region (`isOverflow`) is its
//  view's cells at its place in the stacking order, and goes under a layer
//  that floats over every view, whatever order the tree emitted them in.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation

@MainActor
@Suite("Floating layers composited in order")
struct OverlayCompositingOrderTests {
    @Test("A floating layer is over overflow the tree emitted after it, at one level and z index")
    func floatOverLaterOverflow() {
        // A matched view in flight floats over every view (Deliberate
        // deviations A8); a later view's overflow is its cells at its place in
        // the stacking order. Both are `.popover` layers at the displaced
        // drawing z index, emitted float first: "oo" lands on cells 1 and 2,
        // the overflow's "rr" on cells 0 and 1, and the float must win cell 1.
        let float = OverlayLayer(
            offsetX: 1, offsetY: 0, content: FrameBuffer(lines: ["oo"]), level: .popover,
            zIndex: OverlayLayer.displacedDrawingZIndex, clampsToScreen: false, isOpaque: false)
        var overflow = OverlayLayer(
            offsetX: 0, offsetY: 0, content: FrameBuffer(lines: ["rr"]), level: .popover,
            zIndex: OverlayLayer.displacedDrawingZIndex, clampsToScreen: false, isOpaque: false)
        overflow.isOverflow = true
        var page = FrameBuffer(lines: ["      "])
        page.overlays = [float, overflow]
        let drawn = page.compositingOverlays(maxWidth: 6, maxHeight: 1, palette: EnvironmentValues().palette)
        #expect(drawn.lines.first?.stripped.hasPrefix("roo") == true, "\(drawn.lines.map(\.stripped))")
    }

    @Test("A layer with NaN zIndex sorts as zIndex 0 alongside finite layers")
    func nanZIndexOrdersAsZero() {
        // With NaN left unnormalized, `zIndex != other` is true and `zIndex < other`
        // is false in both directions, breaking strict weak ordering in `sort`.
        let low = OverlayLayer(
            offsetX: 0, offsetY: 0, content: FrameBuffer(lines: ["LLLL"]), level: .popover,
            zIndex: -1, clampsToScreen: false, isOpaque: false)
        let nan = OverlayLayer(
            offsetX: 0, offsetY: 0, content: FrameBuffer(lines: ["NNNN"]), level: .popover,
            zIndex: .nan, clampsToScreen: false, isOpaque: false)
        let zero = OverlayLayer(
            offsetX: 0, offsetY: 0, content: FrameBuffer(lines: ["ZZZZ"]), level: .popover,
            zIndex: 0, clampsToScreen: false, isOpaque: false)
        let high = OverlayLayer(
            offsetX: 0, offsetY: 0, content: FrameBuffer(lines: ["HHHH"]), level: .popover,
            zIndex: 1, clampsToScreen: false, isOpaque: false)

        // Check `nan` placed before `high` and after `low` across permutations.
        for layers in [[high, nan, low], [nan, high, low], [low, high, nan]] {
            var page = FrameBuffer(lines: ["    "])
            page.overlays = layers
            let drawn = page.compositingOverlays(maxWidth: 4, maxHeight: 1, palette: EnvironmentValues().palette)
            #expect(drawn.lines.first?.stripped == "HHHH", "high must win over nan and low: \(drawn.lines.map(\.stripped))")
        }

        // `nan` draws over `low` (zIndex -1).
        var overLow = FrameBuffer(lines: ["    "])
        overLow.overlays = [nan, low]
        let drawnOverLow = overLow.compositingOverlays(maxWidth: 4, maxHeight: 1, palette: EnvironmentValues().palette)
        #expect(drawnOverLow.lines.first?.stripped == "NNNN", "\(drawnOverLow.lines.map(\.stripped))")

        // Tied with `zero`, original emission order breaks the tie (later wins on top).
        var tie = FrameBuffer(lines: ["    "])
        tie.overlays = [zero, nan]
        let drawnTie = tie.compositingOverlays(maxWidth: 4, maxHeight: 1, palette: EnvironmentValues().palette)
        #expect(drawnTie.lines.first?.stripped == "NNNN", "\(drawnTie.lines.map(\.stripped))")
    }
}
