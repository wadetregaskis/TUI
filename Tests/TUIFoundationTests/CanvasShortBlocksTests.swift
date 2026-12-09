//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasShortBlocksTests.swift
//
//  Where the terminal draws Block Elements short of the line (Apple's
//  Terminal), a canvas at its automatic grain draws half blocks, not
//  quadrants: a quadrant reaching the top of its cell stood lower than a
//  neighbouring cell of one colour, so an area chart's edge rose and fell as
//  it scrolled.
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
@testable import TUITestSupport

/// `view` drawn in a `width` × `height` frame, as the screen would show it, by
/// a terminal whose Block Elements fill the line or not.
@MainActor
private func glyphs(_ view: some View, width: Int, height: Int, fillTheLine: Bool) -> [String] {
    var context = makeRenderContext(width: width, height: height)
    context.environment.blockElementsFillTheLine = fillTheLine
    return ColorDepth.withCurrent(.truecolor) { renderToScreen(view, context: context) }.lines.map(\.stripped)
}

/// Every glyph cutting a cell in quarters that is not a half block, a full
/// block or a space.
private let quadrants = Set(TerminalSymbols.quadrants).subtracting([" ", "▀", "▄", "▌", "▐", "█"])

private func drawsQuadrants(_ rows: [String]) -> Bool {
    rows.joined().contains { quadrants.contains($0) }
}

@MainActor
@Suite("A canvas where Block Elements fall short of the line")
struct CanvasShortBlocksTests {

    /// An area chart's rising edge, as a history chart draws one: filled below
    /// a line from the bottom left to the top right.
    private var chart: some View {
        Canvas { context, size in
            var area = Path()
            area.move(to: CGPoint(x: 0, y: size.height))
            area.addLine(to: CGPoint(x: size.width, y: 0))
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .color(.green))
        }
        // In cells: a canvas the terminal could draw as a picture is one.
        .gradientGraphics(false)
    }

    @Test("Its automatic grain draws half blocks there, and quadrants where they fill the line")
    func automaticGrain() {
        let short = glyphs(chart, width: 12, height: 3, fillTheLine: false)
        #expect(!drawsQuadrants(short), "\(short)")
        #expect(short == glyphs(chart.canvasGrain(.halfBlocks), width: 12, height: 3, fillTheLine: true))
        #expect(drawsQuadrants(glyphs(chart, width: 12, height: 3, fillTheLine: true)))
    }

    @Test("A grain asked for by name is kept")
    func namedGrain() {
        #expect(drawsQuadrants(glyphs(chart.canvasGrain(.quadrants), width: 12, height: 3, fillTheLine: false)))
    }
}
