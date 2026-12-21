//  🖥️ TUI — A Terminal UI framework for Swift
//  PageFillAnsweredClaimsTests.swift
//
//  The writer fills the page's colour under every line it writes, and back
//  after every reset, so a canvas's blank cells, which hand their field back to
//  what is behind them, are answered by that fill: the screen's resolution
//  leaves them to it rather than rebuilding every row they are on. The screen
//  must show what it showed, in no more bytes.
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
@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("The writer's page fill answers a canvas's blank cells by itself")
struct PageFillAnsweredClaimsTests {
    private static let columns = 24
    private static let rows = 4

    /// A timeline's shape: stacks of spans of several colours hanging from the
    /// top, a span's edge inside a cell, one span translucent, and a label on
    /// blank cells, the cells under each stack clear.
    private static let canvas = Canvas { context, _ in
        let colours: [Color] = [.rgb(200, 40, 40), .rgb(40, 40, 200), .rgb(40, 160, 40), .rgb(170, 120, 30)]
        for column in 0..<6 {
            let depth = 1 + column % 3
            for row in 0..<depth {
                let rect = CGRect(x: Double(column) * 3.5, y: Double(row) * 2, width: 3.5, height: 2)
                context.fill(Path(rect), with: .color(colours[(column + row) % colours.count]))
            }
        }
        context.fill(Path(CGRect(x: 21, y: 0, width: 3, height: 2)), with: .color(.rgb(90, 90, 220).opacity(0.6)))
        context.draw(Text(verbatim: "lap"), at: CGPoint(x: 19, y: 6), anchor: .topLeading)
    }

    private var palette: any Palette { EnvironmentValues().palette }

    private func drawn() -> FrameBuffer {
        renderToBuffer(Self.canvas, context: makeRenderContext(width: Self.columns, height: Self.rows))
    }

    /// Everything the writer sends for `buffer`, as one frame of a new screen.
    private func written(_ buffer: FrameBuffer, columns: Int = Self.columns, rows: Int = Self.rows) -> String {
        let terminal = MockTerminal()
        let writer = FrameDiffWriter(program: .unidentified)
        let page = ANSIRenderer.backgroundCode(for: palette.background)
        let lines = writer.buildReusingOutputLines(
            buffer: buffer, terminalWidth: columns, terminalHeight: rows, bgCode: page,
            reset: ANSIRenderer.reset)
        writer.writeContentDiff(
            newLines: lines, terminal: terminal, startRow: 1, terminalWidth: columns, bgCode: page,
            reset: ANSIRenderer.reset)
        return terminal.allOutput
    }

    private func screen(_ output: String, columns: Int = Self.columns, rows: Int = Self.rows) -> VTScreenModel {
        var model = VTScreenModel(width: columns, height: rows)
        model.feed(output)
        return model
    }

    @Test("Left to the writer, the blank cells show what they showed, in no more bytes")
    func sameScreen() {
        withColorDepth(.truecolor) {
            let buffer = drawn()
            #expect(palette.background.resolve(with: palette).rgbComponents != nil, "the page has no colour to show")
            #expect(!buffer.opacityRegions.isEmpty, "the canvas claimed no blank cell")
            let resolved = buffer.resolvingOpacity(surface: palette.background, palette: palette, images: nil)
            let answered = buffer.resolvingOpacityUnderThePage(
                surface: palette.background, palette: palette, images: nil, reusing: nil)
            let before = screen(written(resolved))
            let after = screen(written(answered))
            for row in 0..<Self.rows {
                for column in 0..<Self.columns {
                    #expect(
                        after.cells[row][column].paintsLike(before.cells[row][column]),
                        "row \(row), column \(column)")
                }
            }
            #expect(written(answered).utf8.count <= written(resolved).utf8.count)
        }
    }

    private static func mix(_ seed: UInt64, _ index: Int) -> UInt64 {
        var z = seed &+ (UInt64(bitPattern: Int64(index)) &* 0x9E37_79B9_7F4A_7C15)
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A line chart's shape: a wave stroked over the page, and labels.
    private static let chart = Canvas { context, size in
        for tick in 0..<5 {
            context.draw(Text(verbatim: "\(100 - tick * 20)"), at: CGPoint(x: 0, y: size.height * CGFloat(tick) / 5), anchor: .topLeading)
        }
        for tick in 0..<8 {
            let x: CGFloat = 4 + (size.width - 4) * CGFloat(tick) / 8
            context.draw(Text(verbatim: "t\(tick)"), at: CGPoint(x: x, y: size.height - 2), anchor: .topLeading)
        }
        var wave = Path()
        for index in 0..<1000 {
            let noise: Double = Double(mix(1, index) % 1_000) / 1_000 - 0.5
            let height: Double = sin(Double(index) / 40) * 0.35 + noise * 0.1
            let x: CGFloat = 4 + (size.width - 4) * CGFloat(index) / 999
            let point = CGPoint(x: x, y: size.height * CGFloat(0.5 - height))
            if index == 0 { wave.move(to: point) } else { wave.addLine(to: point) }
        }
        context.stroke(wave, with: .color(.green), lineWidth: 0.5)
    }

    // `Stress --check-counts`'s canvas-stroke wrote 260 more bytes on opening
    // with the drop, before the collapse dropped what a reset undoes.
    /// A chart's rows keep claims on the wave's part-covered cells, so they are
    /// still resolved where those are, and spliced: what the splice leaves of
    /// the drawn line must cost nothing.
    @Test("A stroked chart left to the writer shows what it showed, in no more bytes")
    func chartSameScreen() {
        withColorDepth(.truecolor) {
            let (columns, rows) = (80, 24)
            let buffer = renderToBuffer(Self.chart, context: makeRenderContext(width: columns, height: rows))
            let resolved = buffer.resolvingOpacity(surface: palette.background, palette: palette, images: nil)
            let answered = buffer.resolvingOpacityUnderThePage(
                surface: palette.background, palette: palette, images: nil, reusing: nil)
            let old = written(resolved, columns: columns, rows: rows)
            let new = written(answered, columns: columns, rows: rows)
            let before = screen(old, columns: columns, rows: rows)
            let after = screen(new, columns: columns, rows: rows)
            for row in 0..<rows {
                for column in 0..<columns {
                    #expect(
                        after.cells[row][column].paintsLike(before.cells[row][column]),
                        "row \(row), column \(column)")
                }
            }
            #expect(new.utf8.count <= old.utf8.count)
        }
    }

    @Test("A row whose only claims are blank cells' is written as it was drawn")
    func rowsLeftAlone() {
        withColorDepth(.truecolor) {
            let buffer = drawn()
            let answered = buffer.resolvingOpacityUnderThePage(
                surface: palette.background, palette: palette, images: nil, reusing: nil)
            // Rows 1 to 3: the stacks' lower spans, their clear cells and the
            // label, and nothing translucent.
            for row in 1..<Self.rows {
                #expect(answered.lines[row] == buffer.lines[row], "row \(row) was resolved")
            }
            // Row 0 holds the translucent span, which still fades toward the page.
            #expect(answered.lines[0] != buffer.lines[0])
        }
    }
}
