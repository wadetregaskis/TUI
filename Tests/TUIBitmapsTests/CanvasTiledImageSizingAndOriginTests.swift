//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasTiledImageSizingAndOriginTests.swift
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
@Suite("Canvas tiled image scales tiles by sourceRect and honours ImagePaint tileOrigin")
struct CanvasTiledImageSizingAndOriginTests {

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

    private static let striped = RGBAImage(
        width: 8, height: 4,
        pixels: (0..<32).map { index in
            let x = index % 8
            if x < 2 { return RGBA(r: 255, g: 0, b: 0) }
            if x < 4 { return RGBA(r: 0, g: 255, b: 0) }
            return RGBA(r: 0, g: 0, b: 255)
        })

    private static var quadrantsImage: Image {
        Image(.url("tui-test://canvas-quadrants-origin"), decoded: _DecodedImage(quadrants))
    }

    private static var stripedImage: Image {
        Image(.url("tui-test://canvas-striped-sizing"), decoded: _DecodedImage(striped))
    }

    private func renderCanvas(
        width: Int = 8, height: Int = 2,
        _ draw: @escaping (inout GraphicsContext, CGSize) -> Void
    ) -> [String] {
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellAspect = 2.0
        let context = RenderContext(
            availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui)
        let view = Canvas(renderer: draw)
            .canvasGrain(.halfBlocks)
            .imageCellPoints(TerminalCellPoints(width: 1, height: 2))
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        let buffer = ColorDepth.withCurrent(.truecolor) { renderToBuffer(view, context: context) }
        return buffer.lines.prefix(height).map { line in
            paintedCells(line).prefix(width).map { cell -> String in
                switch cell.state.backgroundColour {
                case .rgb(255, 0, 0): "R"
                case .rgb(0, 255, 0): "G"
                case .rgb(0, 0, 255): "B"
                case .rgb(255, 255, 255): "W"
                case nil: "."
                default: "?"
                }
            }.joined()
        }
    }

    @Test("Sub-sourceRect scales Canvas tile dimensions to the region's share of the image")
    func subSourceRectScalesTileDimensionsToRegionShare() {
        let image = Self.stripedImage
        let region = CGRect(x: 0, y: 0, width: 0.5, height: 1)

        let tiledRows = renderCanvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .tiledImage(image, sourceRect: region))
        }
        #expect(tiledRows == ["RRGGRRGG", "RRGGRRGG"] as [String])

        let paintRows = renderCanvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .style(ImagePaint(image: image, sourceRect: region)))
        }
        #expect(paintRows == ["RRGGRRGG", "RRGGRRGG"] as [String])
    }

    @Test("ImagePaint.in(_:) shifts the Canvas tile origin and clamps extreme origins safely")
    func imagePaintInRectShiftsCanvasTileOrigin() {
        let paint = ImagePaint(image: Self.quadrantsImage)

        let shifted = renderCanvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .style(paint.in(CellRect(x: 2, y: 1, width: 8, height: 4))))
        }
        #expect(shifted == ["WWBBWWBB", "GGRRGGRR"] as [String])

        let extreme = renderCanvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .style(paint.in(CellRect(x: .min, y: .max, width: 1, height: 1))))
        }
        #expect(extreme.count == 2)
        #expect(Set(extreme[0]).count == 2, "extreme origin smeared a single colour: \(extreme[0])")
    }
}
