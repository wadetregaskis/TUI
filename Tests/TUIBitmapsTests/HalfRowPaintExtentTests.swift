//  🖥️ TUI — A Terminal UI framework for Swift
//  HalfRowPaintExtentTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("Half-row shape paints scale fixed .in(_:) extents and tile origins into half-rows")
struct HalfRowPaintExtentTests {

    private func render(_ view: some View, width: Int, height: Int) -> FrameBuffer {
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellAspect = 2.0
        let context = RenderContext(availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui)
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        return ColorDepth.withCurrent(.truecolor) { renderToBuffer(view, context: context) }
    }

    @Test("LinearGradient.in(rect) on a Circle matches an unanchored gradient over the same size")
    func linearGradientInRectMatchesFullHeightOnCircle() {
        let gradient = LinearGradient(
            colors: [.rgb(255, 0, 0), .rgb(0, 0, 255)], startPoint: .top, endPoint: .bottom)
        let plain = render(Circle().fill(gradient), width: 8, height: 6)
        let anchored = render(
            Circle().fill(gradient.in(CellRect(x: 0, y: 0, width: 8, height: 6))),
            width: 8, height: 6)
        #expect(anchored.lines == plain.lines)
    }

    @Test("ImagePaint.in(rect) vertical origin offsets half-row shape fills by full cell rows")
    func imagePaintInRectVerticalOriginMatchesFullRows() {
        // Top half red, bottom half blue (4x4 pixels, 2 rows tall at cell 1x2 pt).
        let pixels = RGBAImage(
            width: 4, height: 4,
            pixels: (0..<16).map { index in
                index / 4 < 2 ? RGBA(r: 255, g: 0, b: 0) : RGBA(r: 0, g: 0, b: 255)
            })
        let image = Image(.url("tui-test://halfrow-tile"), decoded: _DecodedImage(pixels))
        let cell = TerminalCellPoints(width: 1, height: 2)
        // Shifting tileOrigin.y by 1 cell row flips the 2-row red/blue tile so row 0 is blue.
        let unshifted = render(
            RoundedRectangle(cornerRadius: 1).fill(.image(image)).imageCellPoints(cell),
            width: 6, height: 4)
        let shifted = render(
            RoundedRectangle(cornerRadius: 1)
                .fill(ImagePaint(image: image).in(CellRect(x: 0, y: 1, width: 6, height: 4)))
                .imageCellPoints(cell),
            width: 6, height: 4)
        // At row 1 (inside the rounded rectangle), shifted and unshifted must differ in colour.
        #expect(shifted.lines[1] != unshifted.lines[1])
        // Specifically, shifting by 1 full cell row aligns row 1 of shifted with row 0's colour (red on row 1, blue on row 0).
        let shiftedMid = paintedCells(shifted.lines[1])[3]
        let unshiftedTop = paintedCells(unshifted.lines[0])[3]
        #expect(shiftedMid.ink == unshiftedTop.ink || shiftedMid.state.backgroundColour == unshiftedTop.state.backgroundColour)
        // A 2-row shift wraps a 2-row tile back onto itself identically.
        let wrapped = render(
            RoundedRectangle(cornerRadius: 1)
                .fill(ImagePaint(image: image).in(CellRect(x: 0, y: 2, width: 6, height: 4)))
                .imageCellPoints(cell),
            width: 6, height: 4)
        #expect(wrapped.lines == unshifted.lines)
    }
}
