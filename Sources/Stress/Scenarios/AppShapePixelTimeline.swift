//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapePixelTimeline.swift
//
//  A profiler's timeline, as remora's is written: one `Canvas` filling the
//  page, its spans drawn as a bitmap with `drawPixels`, a row of spans a cell
//  tall, each a few pixels wide in one of 300 colours, and a stack of them
//  hanging from the top of each column, so the cells below it are clear. The
//  scrolling variant moves the window a column on at every tick, so every
//  cell of the canvas changes; the hovering variant keeps the spans where
//  they are and lightens one under a pointer that moves at every tick, as
//  the timeline shows the span under the pointer (remora's TUI-FEEDBACK.md,
//  item 3).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

/// The page: the timeline, moved on at every tick of the harness's clock.
struct PixelTimelineApp: View {
    /// What changes between frames.
    enum Motion {
        /// The window, a column a tick: every cell changes.
        case scrolls
        /// The span under a pointer, lightened: the rest of the bitmap is as it was.
        case hovers
    }

    let motion: Motion
    let seed: UInt64
    @Environment(StressClock.self) private var clock
    @State private var picture = PixelTimelinePicture()

    var body: some View {
        PixelTimelineCanvas(tick: clock.tick, motion: motion, seed: seed, picture: picture)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The bitmap a window of the timeline makes, kept between frames as remora
/// keeps it: made again only for another window or another grid.
@MainActor
final class PixelTimelinePicture {
    private var key: (width: Int, height: Int, shift: Int, seed: UInt64)?
    private(set) var pixels: [Color] = []

    /// The window `shift` pixel columns along, `width` × `height` pixels.
    func pixels(width: Int, height: Int, shift: Int, seed: UInt64) -> [Color] {
        if let key, key == (width, height, shift, seed) { return pixels }
        key = (width, height, shift, seed)
        pixels = Self.draw(width: width, height: height, shift: shift, seed: seed)
        return pixels
    }

    /// The span at `depth` over pixel column `x` of the whole timeline: its
    /// index along the row, and its first column.
    static func span(depth: Int, x: Int, seed: UInt64) -> Int {
        // Narrower spans deeper down, as a profile's are: one to six pixels.
        let width = 1 + (5 - depth % 6)
        return (x + Int(mix(seed, depth) % 7)) / width
    }

    /// How deep the stack over pixel column `x` of the whole timeline goes.
    static func depth(x: Int, rows: Int, seed: UInt64) -> Int {
        let floor = max(1, rows / 4)
        return floor + Int(mix(seed, x / 12) % UInt64(max(1, rows - floor)))
    }

    /// A span's colour: one of 300.
    static func colour(depth: Int, span: Int, seed: UInt64) -> Color {
        palette[Int(mix(mix(seed, depth), span) % UInt64(palette.count))]
    }

    private static let palette: [Color] = (0..<300).map { index in
        let h = mix(0x7EED, index)
        return Color(
            red: 0.4 + Double(h & 0xFF) / 425, green: 0.2 + Double((h >> 8) & 0xFF) / 425,
            blue: Double((h >> 16) & 0xFF) / 510)
    }

    private static func draw(width: Int, height: Int, shift: Int, seed: UInt64) -> [Color] {
        // A row of spans is a cell tall: two pixels at the quadrants' grain.
        let rowPixels = 2
        let rows = max(1, height / rowPixels)
        var pixels = [Color](repeating: .clear, count: width * height)
        for column in 0..<width {
            let x = column + shift
            let deep = depth(x: x, rows: rows, seed: seed)
            for depth in 0..<min(deep, rows) {
                let fill = colour(depth: depth, span: span(depth: depth, x: x, seed: seed), seed: seed)
                for y in (depth * rowPixels)..<min(height, (depth + 1) * rowPixels) {
                    pixels[y * width + column] = fill
                }
            }
        }
        return pixels
    }
}

/// The canvas at one tick.
private struct PixelTimelineCanvas: View {
    let tick: Int
    let motion: PixelTimelineApp.Motion
    let seed: UInt64
    let picture: PixelTimelinePicture

    var body: some View {
        Canvas { [tick, motion, seed, picture] context, size in
            let grid = context.pixelGrid
            guard grid.width > 0, grid.height > 0 else { return }
            // A column of cells a tick: as many pixels as the grain puts in one.
            let across = max(1, grid.width / max(1, Int(size.width)))
            let shift = motion == .scrolls ? tick * across : 0
            var pixels = picture.pixels(width: grid.width, height: grid.height, shift: shift, seed: seed)
            if motion == .hovers {
                Self.lighten(&pixels, width: grid.width, height: grid.height, tick: tick, seed: seed)
            }
            context.drawPixels(pixels, width: grid.width, height: grid.height, in: CGRect(origin: .zero, size: size))
        }
    }

    /// The span under the pointer at `tick`, drawn in its colour at 0.8, as a
    /// timeline shows the span the pointer is on.
    private static func lighten(_ pixels: inout [Color], width: Int, height: Int, tick: Int, seed: UInt64) {
        let rowPixels = 2
        let rows = max(1, height / rowPixels)
        let x = tick * 37 % width
        let depth = min(tick % 7, PixelTimelinePicture.depth(x: x, rows: rows, seed: seed) - 1, rows - 1)
        guard depth >= 0 else { return }
        let span = PixelTimelinePicture.span(depth: depth, x: x, seed: seed)
        let colour = PixelTimelinePicture.colour(depth: depth, span: span, seed: seed).opacity(0.8)
        var first = x
        while first > 0, PixelTimelinePicture.span(depth: depth, x: first - 1, seed: seed) == span { first -= 1 }
        var end = x + 1
        while end < width, PixelTimelinePicture.span(depth: depth, x: end, seed: seed) == span { end += 1 }
        for y in (depth * rowPixels)..<min(height, (depth + 1) * rowPixels) {
            for column in first..<end { pixels[y * width + column] = colour }
        }
    }
}
