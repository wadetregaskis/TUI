//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasAndMeshGradientClampingTests.swift
//
//  Verifies MeshColourField and Canvas shading, filters and pixel draws
//  survive extreme and non-finite inputs.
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
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("Canvas and MeshColourField float-to-integer clamping")
struct CanvasAndMeshGradientClampingTests {
    @Test("MeshColourField and Canvas shading/filters/pixels survive extreme and non-finite inputs")
    func meshAndCanvasSurviveExtremeAndNonFiniteInputs() {
        let colors: [Color] = [
            Color.rgb(255, 0, 0).opacity(0),
            .rgb(0, 255, 0),
            .rgb(0, 0, 255),
            Color.rgb(255, 255, 0).opacity(0),
            Color.rgb(255, 0, 0).opacity(0),
            .rgb(0, 255, 0),
            .rgb(0, 0, 255),
            Color.rgb(255, 255, 0).opacity(0),
        ]
        let points: [SIMD2<Float>] = [
            SIMD2(0, 0), SIMD2(0.33, 0), SIMD2(0.66, 0), SIMD2(1, 0),
            SIMD2(0, 1), SIMD2(0.33, 1), SIMD2(0.66, 1), SIMD2(1, 1),
        ]
        let paint = MeshPaint(
            width: 4, height: 2, locations: .points(points), colors: colors,
            background: .clear, smoothsColors: true, colorSpace: .device)
        let field = MeshColourField(paint)
        _ = field.colour(column: 1, row: 0, across: 1.5, down: 0.5)

        let extremeGradient = Gradient(stops: [
            .init(color: Color.rgb(255, 0, 0).opacity(0.2), location: -Double.greatestFiniteMagnitude),
            .init(color: .rgb(0, 0, 255), location: Double.greatestFiniteMagnitude),
        ])
        let canvas = Canvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    extremeGradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0),
                    options: .linearColor))
            var matrix = ColorMatrix()
            matrix.r1 = .nan
            matrix.a4 = .infinity
            context.addFilter(.colorMultiply(.rgb(255, 128, 64)))
            context.addFilter(.blur(radius: .infinity))
            context.drawPixels([.rgb(10, 20, 30)], width: 1, height: 1, in: CGRect(origin: .zero, size: size))
            context.stroke(
                Path { path in
                    path.move(to: CGPoint(x: -1e8, y: 0))
                    path.addLine(to: CGPoint(x: 1e8, y: 1))
                }, with: .color(.rgb(255, 255, 255)), lineWidth: 1)
            _ = matrix.applied(to: CanvasRGBA(red: 120, green: 60, blue: 30, alpha: 200))
        }
        let drawn = canvasDrawn(canvas, columns: 6, rows: 3)
        #expect(drawn.width == 6 && drawn.lines.count == 3)
    }
}
