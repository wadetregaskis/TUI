//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapePixelSprites.swift
//
//  A pixel-art game's shape, as tuiarcade's Starhive draws its sky: one
//  `Canvas` of 104 × 36 cells, mostly clear, with sprites painted into it by
//  `drawPixels`: a swarm stepping every half second and shots moving at every
//  frame of a `TimelineView(.animation)`.
//  Where the terminal shows pictures the canvas is one, and its clear cells are
//  handed back to what is behind it, so the frame's cost is what finding and
//  resolving those cells costs beside the drawing (tuiarcade's TUI-FEEDBACK.md,
//  "Pixel art", item 1). The sparse variant is that report's repro: ten small
//  squares along the top, one moving a frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

/// The page: a score line over the sky, the sky redrawn at every frame.
struct PixelSpritesApp: View {
    /// What the sky holds.
    enum Sky {
        /// A swarm of 45 invaders, stepping sideways every half second, and
        /// three shots rising every frame.
        case swarm
        /// Ten squares along the top, one moving.
        case sparse
    }

    static let columns = 104
    static let rows = 36

    let sky: Sky

    var body: some View {
        // The score line is also what the selfcheck sees of the page: as text,
        // `drawPixels` paints whole cells as coloured spaces, and a headless
        // frame leaves out what `.offset` moves, so the sky alone reads blank.
        VStack(spacing: 0) {
            Text("1UP  00000   HI  20000")
            TimelineView(.animation) { timeline in
                PixelSky(frame: Int(timeline.date.timeIntervalSinceReferenceDate * 60), sky: sky)
                    .frame(width: Self.columns, height: Self.rows)
            }
        }
    }
}

/// The canvas at one frame.
private struct PixelSky: View {
    let frame: Int
    let sky: PixelSpritesApp.Sky

    var body: some View {
        Canvas { [frame, sky] context, size in
            switch sky {
            case .swarm: Self.drawSwarm(in: &context, size: size, frame: frame)
            case .sparse: Self.drawSparse(in: &context, frame: frame)
            }
        }
    }

    /// An invader, 11 × 8 pixels.
    private static let invader: [Color] = {
        let rows = [
            "..#.....#..",
            "...#...#...",
            "..#######..",
            ".##.###.##.",
            "###########",
            "#.#######.#",
            "#.#.....#.#",
            "...##.##...",
        ]
        return rows.flatMap { $0.map { $0 == "#" ? Color.green : Color.clear } }
    }()

    private static func drawSwarm(in context: inout GraphicsContext, size: CGSize, frame: Int) {
        // A sprite's pixel is half a column across and as tall as it is wide:
        // an invader about six cells by two, nine of them abreast.
        let pixel = CGSize(width: size.width / 208, height: size.width / 208)
        let sprite = CGSize(width: 11 * pixel.width, height: 8 * pixel.height)
        // Sideways and back across twenty columns, a column every half second:
        // between its steps, only the shots' rows change.
        let step = frame / 30
        let sweep = step % 40 < 20 ? step % 20 : 20 - step % 20
        for index in 0..<45 {
            let origin = CGPoint(
                x: CGFloat(4 + sweep) * pixel.width * 2 + CGFloat(index % 9) * sprite.width * 1.4,
                y: 4 * pixel.height + CGFloat(index / 9) * sprite.height * 1.5)
            context.drawPixels(invader, width: 11, height: 8, in: CGRect(origin: origin, size: sprite))
        }
        // Three shots rising, a sprite pixel a frame.
        for shot in 0..<3 {
            let y = size.height - CGFloat((frame + shot * 40) % 140) * pixel.height
            let rect = CGRect(x: CGFloat(20 + shot * 30) * pixel.width * 2, y: y, width: pixel.width, height: pixel.height * 3)
            context.drawPixels([.yellow], width: 1, height: 1, in: rect)
        }
    }

    private static func drawSparse(in context: inout GraphicsContext, frame: Int) {
        for x in stride(from: 0, to: 100, by: 10) {
            let moved = x == 0 ? frame % 90 : x
            context.drawPixels([.red], width: 1, height: 1, in: CGRect(x: moved, y: 0, width: 2, height: 2))
        }
    }
}
