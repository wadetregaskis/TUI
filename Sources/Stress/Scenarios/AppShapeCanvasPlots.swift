//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapeCanvasPlots.swift
//
//  Two plots drawn on a `Canvas` at every frame of a `TimelineView(.animation)`,
//  so no memo serves them and a frame is what drawing them costs. A character
//  plot writes every cell with `setCell`, the per-cell API a map or a
//  character-cell chart calls once a cell: it prices a glyph written into a
//  row that already holds many (H-86, LEAF-4). A line chart draws its axis
//  labels and then strokes a polyline of many points over them: it prices a
//  long stroke's rasterising and a paint over glyphs (H-86, LEAF-3, LEAF-8).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

/// The character plot: every cell of the page, written one at a time.
struct CanvasCellsApp: View {
    let seed: UInt64

    var body: some View {
        TimelineView(.animation) { timeline in
            CanvasCellsPlot(phase: Int(timeline.date.timeIntervalSinceReferenceDate * 60) % 8, seed: seed)
        }
    }
}

/// A page of cells, each a shade character that moves on with `phase`.
private struct CanvasCellsPlot: View {
    static let shades: [Character] = [" ", "░", "▒", "▓", "█", "▓", "▒", "░"]
    static let colours: [Color] = [.red, .blue, .yellow, .green]

    let phase: Int
    let seed: UInt64
    @Environment(\.imageCellAspect) private var aspect

    var body: some View {
        Canvas { [phase, seed, aspect] context, size in
            let rows = Int(clamping: (Double(size.height) / aspect).rounded())
            for row in 0..<rows {
                for column in 0..<Int(size.width) {
                    let value = Int(mix(seed, row * 1_000 + column) % 8)
                    context.setCell(
                        column: column, row: row, to: Self.shades[(value + phase) % 8],
                        foreground: Self.colours[(value + row) % 4])
                }
            }
        }
    }
}

/// The line chart: labels down its left and along its foot, then the line.
struct CanvasStrokeApp: View {
    let points: Int
    let seed: UInt64

    var body: some View {
        TimelineView(.animation) { timeline in
            CanvasStrokeChart(
                phase: Int(timeline.date.timeIntervalSinceReferenceDate * 60) % 60, points: points, seed: seed)
        }
    }
}

/// `points` samples of a wave with noise, stroked as one path, its phase moved
/// on a sample a frame.
private struct CanvasStrokeChart: View {
    let phase: Int
    let points: Int
    let seed: UInt64

    var body: some View {
        // The drawing is a method of its own, not the closure's body: as one closure the type checker
        // took past the guard build's solver threshold (batch 88).
        Canvas { [self] context, size in draw(in: &context, size: size) }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        for tick in 0..<5 {
            let y = size.height * CGFloat(tick) / 5
            context.draw(Text(verbatim: "\(100 - tick * 20)"), at: CGPoint(x: 0, y: y), anchor: .topLeading)
        }
        for tick in 0..<8 {
            let x = 4 + (size.width - 4) * CGFloat(tick) / 8
            context.draw(Text(verbatim: "t\(tick)"), at: CGPoint(x: x, y: size.height - 2), anchor: .topLeading)
        }
        context.stroke(wavePath(size: size), with: .color(.green), lineWidth: 0.5)
    }

    private func wavePath(size: CGSize) -> Path {
        var line = Path()
        let span = size.width - 4
        let last = CGFloat(max(1, points - 1))
        for index in 0..<points {
            let noise: Double = Double(mix(seed, index + phase) % 1_000) / 1_000 - 0.5
            let wave: Double = sin(Double(index + phase) / 40) * 0.35 + noise * 0.1
            let x: CGFloat = 4 + span * CGFloat(index) / last
            let point = CGPoint(x: x, y: size.height * CGFloat(0.5 - wave))
            if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
        }
        return line
    }
}
