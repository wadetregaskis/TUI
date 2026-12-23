//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasImageTests.swift
//
//  Pictures drawn on a `Canvas`: through the module seam from TUIFoundation's
//  context to this module's decoded pixels, read back from the cells.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIBitmaps
@testable import TUIFoundation
import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("Canvas: drawing images")
struct CanvasImageTests {
    /// Two pixels by two: red and green above, blue and white below.
    private static let quadrants = RGBAImage(
        width: 2, height: 2,
        pixels: [
            RGBA(r: 255, g: 0, b: 0), RGBA(r: 0, g: 255, b: 0),
            RGBA(r: 0, g: 0, b: 255), RGBA(r: 255, g: 255, b: 255),
        ])

    private static var picture: Image {
        Image(.url("tui-test://canvas-quadrants"), decoded: _DecodedImage(quadrants))
    }

    /// `canvas` at the cell grain, as a letter a cell: the field's colour.
    private func fields(_ canvas: some View, columns: Int, rows: Int) -> [String] {
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellAspect = 2
        let context = RenderContext(availableWidth: columns, availableHeight: rows, environment: environment, tuiContext: tui)
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        let buffer = ColorDepth.withCurrent(.truecolor) { renderToBuffer(canvas.canvasGrain(.cells), context: context) }
        return buffer.lines.map { line in
            paintedCells(line).map { cell -> String in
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

    @Test("An image fills the rectangle it is drawn in, stretched to it")
    func stretched() {
        let canvas = Canvas { context, _ in
            context.draw(Self.picture.interpolation(.none), in: CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        #expect(fields(canvas, columns: 6, rows: 2) == ["RRGG..", "BBWW.."] as [String])
    }

    @Test("A transform turns an image, as it could not turn a glyph")
    func rotated() {
        let canvas = Canvas { context, _ in
            context.translateBy(x: 2, y: 2)
            context.rotate(by: .degrees(180))
            context.draw(Self.picture.interpolation(.none), in: CGRect(x: -2, y: -2, width: 4, height: 4))
        }
        #expect(fields(canvas, columns: 4, rows: 2) == ["WWBB", "GGRR"] as [String])
    }

    @Test("A resolved image knows its size, and is drawn at it by its anchor")
    func atItsOwnSize() {
        var size = CGSize.zero
        let canvas = Canvas { context, _ in
            let resolved = context.resolve(Self.picture.interpolation(.none))
            size = resolved.size
            context.draw(resolved, at: CGPoint(x: 1, y: 0), anchor: .topLeading)
        }
        _ = fields(canvas, columns: 4, rows: 2)
        #expect(size.width > 0 && size.height > 0)
    }

    @Test("A picture that has not loaded has no size, and draws nothing at it")
    func unloadedAtItsOwnSize() {
        let missing = Image(.url("tui-test://canvas-never"))
        let canvas = Canvas { context, _ in context.draw(missing, at: CGPoint(x: 1, y: 1), anchor: .topLeading) }
        #expect(renderToBuffer(canvas, context: makeRenderContext(width: 4, height: 2)).lines.allSatisfy { $0.stripped.allSatisfy { $0 == " " } })
    }

    @Test("One picture landing leaves the next as it was, not loading again")
    func landingLeavesTheNextAlone() async throws {
        let fixture = try BitmapFixture(width: 8, height: 8, left: (255, 0, 0), right: (255, 0, 0))
        let harness = InputChainHarness(width: 4, height: 1)
        func page(landed: Bool) -> some View {
            let first = landed ? Self.picture : Image(.file("/nonexistent/tui-canvas.png"))
            return Canvas { context, _ in
                context.draw(first, in: CGRect(x: 0, y: 0, width: 2, height: 2))
                context.draw(Image(.file(fixture.path)), in: CGRect(x: 2, y: 0, width: 2, height: 2))
            }
            // Nor a cache that would hand the picture back at any place.
            .canvasGrain(.cells).imageSynchronousDecodeLimit(0).environment(\.urlImageCache, URLImageCache(byteLimit: 0))
        }
        func isRed(_ buffer: FrameBuffer) -> Bool {
            paintedCells(buffer.lines[0]).dropFirst(2).allSatisfy { $0.state.backgroundColour == .rgb(255, 0, 0) }
        }
        await ColorDepth.withCurrent(.truecolor) {
            harness.frame(page(landed: false))
            await settle(until: { isRed(harness.frame(page(landed: false))) })
        }
        try #require(ColorDepth.withCurrent(.truecolor) { isRed(harness.frame(page(landed: false))) }, "precondition: it has loaded")
        #expect(ColorDepth.withCurrent(.truecolor) { isRed(harness.frame(page(landed: true))) })
    }

    @Test("A template image draws its shape in the shading")
    func template() {
        let canvas = Canvas { context, _ in
            var resolved = context.resolve(Self.picture.renderingMode(.template))
            resolved.shading = .color(.rgb(0, 0, 255))
            context.draw(resolved, in: CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        #expect(fields(canvas, columns: 2, rows: 1) == ["BB"] as [String])
    }

    @Test("A tiled image repeats from its origin")
    func tiled() {
        let canvas = Canvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .tiledImage(Self.picture.interpolation(.none), sourceRect: CGRect(x: 0, y: 0, width: 1, height: 0.5)))
        }
        let drawn = fields(canvas, columns: 4, rows: 1)
        #expect(drawn[0].contains("R") || drawn[0].contains("G"), "\(drawn)")
    }

    @Test("An image paint as a style is its pixels")
    func imagePaintStyle() {
        let canvas = Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .style(ImagePaint.image(Self.picture)))
        }
        #expect(fields(canvas, columns: 2, rows: 1)[0].allSatisfy { $0 != "." })
    }

    @Test("An enlarged picture's soft edge is its own colour, not darkened by the clear pixel beside it")
    func enlargedEdges() {
        let picture = Image(
            .url("tui-test://canvas-edge"),
            decoded: _DecodedImage(
                RGBAImage(width: 2, height: 1, pixels: [RGBA(r: 255, g: 0, b: 0), RGBA(r: 0, g: 0, b: 0, a: 0)])))
        let surface = GraphicsContext.Surface(
            canvasOf: 4, 1, unitsPerRow: 2, grid: (across: 2, down: 2), grain: .automatic, backdrop: nil, isLinear: false,
            symbols: [], context: makeRenderContext(width: 4, height: 1))
        GraphicsContext(surface: surface).draw(picture, in: CGRect(x: 0, y: 0, width: 4, height: 2))
        let edge = (0..<8).map { surface.raster[$0, 0] }
        #expect(edge.contains { $0.alpha > 0 && $0.alpha < 255 }, "it is soft")
        #expect(edge.allSatisfy { $0.alpha == 0 || $0.red == 255 }, "\(edge)")
    }
}
