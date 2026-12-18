//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageTileRasterTinyTileTests.swift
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
@testable import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("ImageTileRaster handles sub-cell and subnormal tile sizes without trapping")
struct ImageTileRasterTinyTileTests {
    private static func exerciseTinyTiles() {
        let pixels = RGBAImage(
            width: 2, height: 2,
            pixels: Array(repeating: RGBA(r: 200, g: 100, b: 50), count: 4))
        let image = Image(.url("tui-test://tiny-tile"), decoded: _DecodedImage(pixels))
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellAspect = 2.0
        let context = RenderContext(availableWidth: 4, availableHeight: 2, environment: environment, tuiContext: tui)

        let subnormal = Double.leastNormalMagnitude / 2
        let tinyWidth = 1e-200
        let tinyHeight = 1e-110
        let cases: [(rect: CGRect, scale: Double)] = [
            (CGRect(origin: .zero, size: CGSize(width: 1, height: subnormal)), 1),
            (CGRect(origin: .zero, size: CGSize(width: subnormal, height: 1)), 1),
            (CGRect(origin: .zero, size: CGSize(width: tinyWidth, height: tinyHeight)), 1e-100),
            (CGRect(origin: .zero, size: CGSize(width: 1, height: subnormal)), subnormal),
        ]
        for (rect, scale) in cases {
            let view = Rectangle()
                .fill(.image(image, sourceRect: rect, scale: scale))
                .imageCellPoints(TerminalCellPoints(width: 1, height: 2))
            tui.stateStorage.beginRenderPass()
            let buffer = ColorDepth.withCurrent(.truecolor) { renderToBuffer(view, context: context) }
            tui.stateStorage.endRenderPass()
            precondition(buffer.height == 2)
        }
    }

    #if !os(WASI)
    @Test("Tiny positive sourceRect and scale do not overflow or trap on pixelIndex")
    func tinyTileDoesNotTrap() async {
        await #expect(processExitsWith: .success) {
            await MainActor.run {
                Self.exerciseTinyTiles()
            }
        }
    }
    #else
    @Test("Tiny positive sourceRect and scale do not overflow or trap on pixelIndex")
    func tinyTileDoesNotTrap() {
        Self.exerciseTinyTiles()
    }
    #endif
}
