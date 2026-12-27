//  🖥️ TUI — A Terminal UI framework for Swift
//  FoundationViewsEdgeCaseTests.swift
//
//  Regression tests for empty/non-finite/overflow edge cases in TUIFoundation
//  views (ImagePaintPixels, Text.Layout.Line, ScrollIndicatorFlash).
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIView

@Suite("TUIFoundation views edge cases")
struct FoundationViewsEdgeCaseTests {
    @Test("ImagePaintPixels nearest and blended return clear on zero dimensions or non-finite coordinates")
    func imagePaintPixelsZeroAndNonFinite() {
        let empty = ImagePaintPixels(width: 0, height: 0, rgba: [], pointWidth: 0, pointHeight: 0)
        #expect(empty.nearest(0, 0) == .clear)
        #expect(empty.blended(0, 0) == .clear)
        #expect(empty.nearest(Double.nan, Double.infinity) == .clear)
        #expect(empty.blended(Double.nan, Double.infinity) == .clear)

        let one = ImagePaintPixels(width: 1, height: 1, rgba: [10, 20, 30, 255], pointWidth: 1, pointHeight: 1)
        #expect(one.blended(Double.nan, 0.5) == .clear)
        #expect(one.blended(0.5, Double.infinity) == .clear)
        #expect(one.blended(0.5, -Double.infinity) == .clear)
        #expect(one.blended(0.5, 0.5) == CanvasRGBA(red: 10, green: 20, blue: 30, alpha: 255))
    }

    @Test("Text.Layout.Line.typographicBounds clamps non-finite origin coordinates without trapping")
    func textLayoutLineNonFiniteOrigin() {
        var line = Text.Layout.Line(origin: CGPoint(x: 3, y: 4), runs: [], width: 10)
        #expect(line.typographicBounds == Text.Layout.TypographicBounds(column: 3, row: 4, width: 10))
        line.origin = CGPoint(x: Double.nan, y: Double.infinity)
        let bounds = line.typographicBounds
        #expect(bounds.origin.x == 0)
        #expect(bounds.origin.y == CGFloat(Int.max))
        #expect(bounds.width == 10)
    }

    @MainActor
    @Test("ScrollIndicatorFlash handles extreme timestamps without signed Int64 overflow")
    func scrollIndicatorFlashExtremeTimestamps() {
        let flash = ScrollIndicatorFlash()
        let scheduler = AnimationScheduler()
        var env = EnvironmentValues()
        env.animationScheduler = scheduler
        var nearMaxRequest = ScrollIndicatorsFlashRequest()
        nearMaxRequest.triggeredAtNanos = Int64.max - 10
        env.scrollIndicatorsFlash = nearMaxRequest
        env.animationFrame = AnimationFrame(nowNanos: Int64.max - 5, step: 1, canAnimate: true)
        let ctx = RenderContext(availableWidth: 20, availableHeight: 10, environment: env)
        scheduler.beginFrame()
        let nearMax = flash.strength(context: ctx)
        scheduler.endFrame()
        #expect(nearMax != nil)

        var underflowEnv = env
        var underflowRequest = ScrollIndicatorsFlashRequest()
        underflowRequest.triggeredAtNanos = -100
        underflowEnv.scrollIndicatorsFlash = underflowRequest
        underflowEnv.animationFrame = AnimationFrame(nowNanos: Int64.max, step: 1, canAnimate: true)
        let underflowCtx = RenderContext(availableWidth: 20, availableHeight: 10, environment: underflowEnv)
        #expect(flash.strength(context: underflowCtx) == nil)
    }
}
