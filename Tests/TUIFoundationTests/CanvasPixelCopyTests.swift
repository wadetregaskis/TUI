//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasPixelCopyTests.swift
//
//  Pixels at hand drawn on a `Canvas` with no loading state: copied where they
//  land one for one, and stretched where they don't.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUIFoundation

@MainActor
@Suite("Canvas: copying pixels")
struct CanvasPixelCopyTests {
    /// Pixels spelled as letters: `R` red, `B` blue, `h` red at half strength,
    /// `.` clear.
    private func pixels(_ rows: [String]) -> ImagePaintPixels {
        let rgba = rows.joined().flatMap { letter -> [UInt8] in
            switch letter {
            case "R": [255, 0, 0, 255]
            case "B": [0, 0, 255, 255]
            case "h": [255, 0, 0, 128]
            default: [0, 0, 0, 0]
            }
        }
        return ImagePaintPixels(
            width: rows[0].count, height: rows.count, rgba: rgba, pointWidth: Double(rows[0].count), pointHeight: Double(rows.count))
    }

    // A quadrant is half a unit across and one down.
    @Test("At their own size pixels are copied, their clear ones leaving what is there")
    func copied() {
        let drawn = canvasSurface(columns: 3, rows: 2) { context, _ in
            context.fill(Path(CGRect(x: 0, y: 0, width: 3, height: 2)), with: .color(.rgb(0, 0, 255)))
            context.draw(pixels(["R.R", ".R."]), in: CGRect(x: 0.5, y: 1, width: 1.5, height: 2))
        }
        #expect(canvasLetters(drawn) == ["BBBBBB", "BRBRBB", "..R...", "......"] as [String])
    }

    @Test("Between two pixels they go to the nearer, and stay sharp")
    func nearestPixel() {
        let drawn = canvasSurface(columns: 3, rows: 1) { context, _ in
            context.translateBy(x: 0.7, y: 0.2)
            context.draw(pixels(["RB"]), in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        #expect(canvasLetters(drawn) == [".RB...", "......"] as [String])
    }

    @Test("Pixels past the canvas's edges are left out")
    func pastTheEdges() {
        let drawn = canvasSurface(columns: 1, rows: 1) { context, _ in
            context.draw(pixels(["RRB", "RBR"]), in: CGRect(x: -0.5, y: -1, width: 1.5, height: 2))
            context.draw(pixels(["R"]), in: CGRect(x: 40, y: 0, width: 0.5, height: 1))
            context.draw(pixels(["R"]), in: CGRect(x: -1e30, y: 0, width: 0.5, height: 1))
        }
        #expect(canvasLetters(drawn) == ["BR", ".."] as [String])
    }

    @Test("At another size they are stretched, and turned they are turned")
    func stretched() {
        let doubled = canvasSurface(columns: 2, rows: 1) { context, _ in
            context.draw(pixels(["RR", "RR"]), in: CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        #expect(canvasLetters(doubled) == ["RRRR", "RRRR"] as [String])
        let turned = canvasSurface(columns: 1, rows: 1) { context, _ in
            context.translateBy(x: 1, y: 2)
            context.rotate(by: .degrees(180))
            context.draw(pixels(["RB", ".."]), in: CGRect(x: 0, y: 0, width: 1, height: 2))
        }
        #expect(canvasLetters(turned) == ["..", "BR"] as [String])
    }

    @Test("The opacity, clip, blend mode and filters all apply to a copy")
    func state() {
        let faded = canvasSurface(columns: 1, rows: 1) { context, _ in
            context.opacity = 0.5
            context.draw(pixels(["R"]), in: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        }
        #expect(faded.raster[0, 0] == CanvasRGBA(red: 255, green: 0, blue: 0, alpha: 128))
        let clipped = canvasSurface(columns: 1, rows: 1) { context, _ in
            context.clip(to: Path(CGRect(x: 0, y: 0, width: 0.5, height: 2)))
            context.draw(pixels(["RR", "RR"]), in: CGRect(x: 0, y: 0, width: 1, height: 2))
        }
        #expect(canvasLetters(clipped) == ["R.", "R."] as [String])
        let cleared = canvasSurface(columns: 1, rows: 1) { context, _ in
            context.fill(Path(CGRect(x: 0, y: 0, width: 1, height: 2)), with: .color(.rgb(0, 0, 255)))
            context.blendMode = .destinationOut
            context.draw(pixels(["R.", ".R"]), in: CGRect(x: 0, y: 0, width: 1, height: 2))
        }
        #expect(canvasLetters(cleared) == [".B", "B."] as [String])
        let grey = canvasSurface(columns: 1, rows: 1) { context, _ in
            context.addFilter(.colorInvert(1))
            context.draw(pixels(["RR", "RR"]), in: CGRect(x: 0, y: 0, width: 1, height: 2))
        }
        #expect(grey.raster[0, 0] == CanvasRGBA(red: 0, green: 255, blue: 255, alpha: 255))
    }

    @Test("A copy covers a glyph where it hides most of its cell, and leaves one it mostly misses")
    func glyphs() {
        let drawn = canvasSurface(columns: 2, rows: 1) { context, _ in
            context.setCell(column: 0, row: 0, to: "a")
            context.setCell(column: 1, row: 0, to: "b")
            context.draw(pixels(["RR.R", "RR.."]), in: CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        #expect(drawn.rows[0]?[0] == nil)
        #expect(drawn.rows[0]?[1]?.character == "b")
    }
}
