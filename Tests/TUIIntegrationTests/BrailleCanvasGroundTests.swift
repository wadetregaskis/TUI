//  🖥️ TUI — A Terminal UI framework for Swift
//  BrailleCanvasGroundTests.swift
//
//  A Braille canvas draws dots and nothing behind them: a cell whose eight
//  dots are all touched is dots, whatever strengths or colours touched them,
//  and only an opaque canvas has a ground of its own.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUITesting

@MainActor
@Suite("A Braille canvas's cells have no ground of their own")
struct BrailleCanvasGroundTests {
    /// A zigzag across the canvas, two units wide, in two halves.
    private func zigzag(_ first: Color, _ second: Color, isOpaque: Bool = false) -> TestApp {
        TestApp(width: 20, height: 6) {
            Canvas(opaque: isOpaque) { context, size in
                for (part, colour) in [first, second].enumerated() {
                    var path = Path()
                    for step in 0...10 {
                        let x = size.width * (Double(part) * 0.45 + Double(step) / 20)
                        let point = CGPoint(x: x, y: step.isMultiple(of: 2) ? 1 : size.height - 1)
                        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(colour), lineWidth: 2)
                }
            }
            .canvasGrain(.braille)
            .frame(width: 20, height: 6)
        }
    }

    /// The backgrounds drawn, each once.
    private func grounds(_ app: TestApp) -> [TestScreen.CellStyle.Colour?] {
        var found: [TestScreen.CellStyle.Colour?] = []
        for cell in 0..<120 {
            let ground = app.screen.style(at: CellPoint(x: cell % 20, y: cell / 20))?.background
            if !found.contains(ground) { found.append(ground) }
        }
        return found
    }

    @Test("A stroke over a clear ground has no background in any cell, of one colour or two")
    func strokeOverNothing() {
        for (first, second) in [(Color.red, Color.red), (.red, .blue)] {
            let app = zigzag(first, second)
            #expect(app.screen.text.unicodeScalars.contains("\u{28FF}"), "a cell with every dot: \(app.screen)")
            // The page's own, wherever it shows.
            #expect(grounds(app).count == 1, "\(first), \(second): \(grounds(app))")
        }
    }

    @Test("An opaque canvas has one ground, whatever is drawn on it")
    func opaque() {
        let app = zigzag(.red, .blue, isOpaque: true)
        #expect(grounds(app).count == 1, "\(grounds(app))")
        #expect(grounds(app).first.flatMap { $0 } != nil)
    }
}
