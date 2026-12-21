//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapePixelSprites.swift
//
//  A pixel-art game's shape, as fun's (née tuiarcade) Starhive draws its sky: one
//  `Canvas` of 104 × 36 cells, mostly clear, with sprites painted into it by
//  `drawPixels`: a swarm stepping every half second and shots moving at every
//  frame of a `TimelineView(.animation)`.
//  Where the terminal shows pictures the canvas is one, and its clear cells are
//  handed back to what is behind it, so the frame's cost is what finding and
//  resolving those cells costs beside the drawing (fun's TUI-FEEDBACK.md,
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
        /// The swarm and its shots as an `Image` of pixels each, moved by an
        /// offset, in place of one canvas: what drawing a sprite as a picture
        /// sent once costs beside painting it.
        case images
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
        if sky == .images {
            PixelImages(frame: frame)
        } else {
            Canvas { [frame, sky] context, size in
                if sky == .swarm { Self.drawSwarm(in: &context, size: size, frame: frame) } else { Self.drawSparse(in: &context, frame: frame) }
            }
        }
    }

    /// The invader as the rows of its pixels, `#` drawn.
    static let invaderRows = [
        "..#.....#..",
        "...#...#...",
        "..#######..",
        ".##.###.##.",
        "###########",
        "#.#######.#",
        "#.#.....#.#",
        "...##.##...",
    ]

    /// Sideways and back across twenty columns, a column every half second:
    /// between its steps, only the shots' rows change.
    static func sweep(at frame: Int) -> Int {
        let step = frame / 30
        return step % 40 < 20 ? step % 20 : 20 - step % 20
    }

    /// An invader, 11 × 8 pixels.
    private static let invader: [Color] = invaderRows.flatMap { $0.map { $0 == "#" ? Color.green : Color.clear } }

    private static func drawSwarm(in context: inout GraphicsContext, size: CGSize, frame: Int) {
        // A sprite's pixel is half a column across and as tall as it is wide:
        // an invader about six cells by two, nine of them abreast.
        let pixel = CGSize(width: size.width / 208, height: size.width / 208)
        let sprite = CGSize(width: 11 * pixel.width, height: 8 * pixel.height)
        let sweep = sweep(at: frame)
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

/// The swarm and its shots as images of pixels, each placed by an offset in
/// cells: an invader is about six cells by two, as the canvas draws it.
private struct PixelImages: View {
    let frame: Int

    private static let invader = RGBAImage(width: 11, height: 8, pixels: invaderPixels())
    private static let shot = RGBAImage(width: 1, height: 1, pixels: [RGBA(r: 230, g: 230, b: 0)])

    // In pieces: the body as one expression (the images, their modifiers and
    // the offsets' arithmetic) takes the type checker past the guard's limit.
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            invaders
            shots
        }
    }

    private var invaders: some View {
        let sweep = PixelSky.sweep(at: frame)
        return ForEach(0..<45, id: \.self) { index in
            Self.sprite(Self.invader, width: 6, height: 2, at: Self.invaderPlace(index, sweep: sweep))
        }
    }

    private var shots: some View {
        ForEach(0..<3, id: \.self) { shot in
            Self.sprite(Self.shot, width: 1, height: 1, at: Self.shotPlace(shot, frame: frame))
        }
    }

    private static func sprite(_ pixels: RGBAImage, width: Int, height: Int, at place: CGSize) -> some View {
        Image(pixels: pixels)
            .resizable()
            .interpolation(.none)
            .frame(width: width, height: height)
            .offset(place)
    }

    /// Where invader `index` is, in cells: nine to a row, three rows apart.
    private static func invaderPlace(_ index: Int, sweep: Int) -> CGSize {
        let column = 1 + sweep + index % 9 * 8
        let row = 1 + index / 9 * 3
        return CGSize(width: column, height: row)
    }

    /// Where shot `shot` is, in cells: rising a cell every four frames.
    private static func shotPlace(_ shot: Int, frame: Int) -> CGSize {
        let row = 35 - (frame / 4 + shot * 13) % 36
        return CGSize(width: 20 + shot * 30, height: row)
    }

    private static func invaderPixels() -> [RGBA] {
        let ink = RGBA(r: 0, g: 200, b: 0)
        let clear = RGBA(r: 0, g: 0, b: 0, a: 0)
        var pixels: [RGBA] = []
        for row in PixelSky.invaderRows {
            for mark in row.unicodeScalars { pixels.append(mark == "#" ? ink : clear) }
        }
        return pixels
    }
}
