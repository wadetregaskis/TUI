//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasTiledImageSourceRectTests.swift
//
//  Created by LAYERED.work
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUIApp
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("Canvas tiled image shading sanitizes scale, clamps sourceRect, and handles degenerate inputs")
struct CanvasTiledImageSourceRectTests {

    private static let quadrants = RGBAImage(
        width: 4, height: 4,
        pixels: (0..<16).map { index in
            switch (index % 4 < 2, index / 4 < 2) {
            case (true, true): RGBA(r: 255, g: 0, b: 0)
            case (false, true): RGBA(r: 0, g: 255, b: 0)
            case (true, false): RGBA(r: 0, g: 0, b: 255)
            case (false, false): RGBA(r: 255, g: 255, b: 255)
            }
        })

    private static var image: Image {
        Image(.url("tui-test://canvas-tiled-quadrants"), decoded: _DecodedImage(quadrants))
    }

    private func renderCanvas(
        width: Int = 6, height: Int = 2,
        _ draw: @escaping (inout GraphicsContext, CGSize) -> Void
    ) -> FrameBuffer {
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellAspect = 2.0
        let context = RenderContext(availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui)
        let view = Canvas(renderer: draw)
            .canvasGrain(.halfBlocks)
            .imageCellPoints(TerminalCellPoints(width: 1, height: 2))
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        return ColorDepth.withCurrent(.truecolor) { renderToBuffer(view, context: context) }
    }

    @Test("Out-of-bounds empty clamped sourceRect draws clear instead of clamping edge pixels")
    func outOfBoundsSourceRectDrawsClear() {
        let image = Self.image
        let buffer = renderCanvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(
                Path(rect),
                with: .tiledImage(image, sourceRect: CGRect(x: -0.5, y: 0, width: 0.5, height: 1)))
        }
        let hasPaintedCell = buffer.lines.flatMap { paintedCells($0) }.contains {
            $0.state.backgroundColour != nil || $0.ink != nil
        }
        #expect(!hasPaintedCell, "clamped-empty sourceRect should paint clear, got: \(buffer.lines)")
    }

    @Test("Negative sourceRect dimensions standardize before sampling")
    func negativeSourceRectStandardizesToTopLeftQuadrant() {
        let image = Self.image
        let buffer = renderCanvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(
                Path(rect),
                with: .tiledImage(image, sourceRect: CGRect(x: 0.5, y: 0.5, width: -0.5, height: -0.5)))
        }
        let cells = buffer.lines.flatMap { paintedCells($0) }
        #expect(!cells.isEmpty)
        #expect(cells.allSatisfy { $0.state.backgroundColour == .rgb(255, 0, 0) })
    }

    @Test("Subnormal scale and singular transform do not trap")
    func subnormalScaleAndSingularTransformAreSafe() {
        let image = Self.image
        let subnormal = CGFloat(Double.leastNormalMagnitude / 2)
        let buffer = renderCanvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .tiledImage(image, scale: subnormal))
            context.scaleBy(x: 0, y: 1)
            context.fill(Path(rect), with: .tiledImage(image))
        }
        #expect(buffer.height == 2)
    }
}
