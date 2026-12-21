//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapePictureWorld.swift
//
//  A pixel-art game's board as fun's Lightfoot and Duskwing draw theirs: one
//  opaque `Canvas` of 96 × 36 cells, a night sky in bands over textured
//  ground, each square of the board (two cells across, one down) a sprite
//  painted with `drawPixels`. Three ways of moving it:
//  - still: nothing moves; beside it, a sidebar whose clock reads to a tenth
//    of a second (fun's Nightjar, waiting for a key);
//  - scrolling: the view moves a square along the world at every tick, as
//    Lightfoot's runs;
//  - sprites: the scene stands still and six moths fly over it a quarter of
//    a square a tick, as Duskwing's flyers do.
//  Where the terminal shows pictures (`TUI_GRAPHICS=1`, a cell size in
//  pixels) the board is one, and what it costs to keep one standing still or
//  to move one shows (`Tools/Profiling/idle_cpu.py --cell-pixels`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

/// The page: a title over the board, moved at every tick of the harness's
/// clock, or a still board beside a sidebar with a clock.
struct PictureWorldApp: View {
    enum Motion: Equatable {
        /// Nothing on the board moves; a clock beside it ticks ten times a second.
        case still
        /// The view moves a square along the world a tick.
        case scrolls
        /// Moths fly over a still scene a quarter of a square a tick.
        case sprites
    }

    let motion: Motion
    @Environment(StressClock.self) private var clock

    var body: some View {
        if motion == .still {
            PictureStillPage()
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(motion == .scrolls ? "Run 1 · The Downs" : "Wave 1 · The Quarry")
                PictureWorldBoard(motion: motion, tick: clock.tick).equatable()
                    .frame(width: PictureWorld.columns, height: PictureWorld.rows)
            }
        }
    }
}

/// The still board beside a sidebar whose clock moves ten times a second, as
/// a game's does while it waits for a key: nothing in the picture changes.
private struct PictureStillPage: View {
    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            PictureWorldBoard(motion: .still, tick: 0).equatable()
                .frame(width: PictureWorld.columns, height: PictureWorld.rows)
            VStack(alignment: .leading, spacing: 1) {
                Text("Nightjar")
                TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
                    PictureStillClock(date: timeline.date)
                }
                Text("Pairs 0 of 18")
                Text("Best 1:42.3")
            }
        }
    }
}

/// The time to a tenth of a second.
private struct PictureStillClock: View {
    let date: Date

    var body: some View {
        let sinceReference: Double = date.timeIntervalSinceReferenceDate * 10
        let tenths = Int(clamping: sinceReference.truncatingRemainder(dividingBy: 36_000))
        let seconds: Int = tenths / 10 % 60
        Text(verbatim: "Time \(tenths / 600):\(seconds / 10)\(seconds % 10).\(tenths % 10)")
    }
}

/// The board at one tick.
struct PictureWorldBoard: View, Equatable {
    let motion: PictureWorldApp.Motion
    let tick: Int

    var body: some View {
        Canvas(opaque: true) { [motion, tick] context, size in
            PictureWorld.draw(in: &context, size: size, camera: motion == .scrolls ? tick : 0)
            if motion == .sprites { PictureWorld.drawMoths(in: &context, size: size, tick: tick) }
        }
    }
}

/// The world: what is at each square, and its sprites.
enum PictureWorld {
    /// The board in cells; a square is two of them across and one down.
    static let columns = 96
    static let rows = 36
    static let squares = (across: columns / 2, down: rows)

    /// What a square of the world holds.
    private enum Ground {
        case sky(band: Int)
        case star
        case turf
        case chalk
        case flint
    }

    /// How far down the ground starts at world square `x`: a long swell
    /// with a shorter one over it.
    private static func groundTop(_ x: Int) -> Int {
        let long: Double = sin(Double(x) / 9) * 4
        let short: Double = sin(Double(x) / 3.7) * 2
        return 24 + Int(clamping: (long + short).rounded())
    }

    private static func ground(x: Int, y: Int) -> Ground {
        let top = groundTop(x)
        if y < top {
            return mix(UInt64(x), y).isMultiple(of: 23) ? .star : .sky(band: min(5, y / 5))
        }
        if y == top { return .turf }
        return mix(UInt64(x &* 31), y).isMultiple(of: 7) ? .flint : .chalk
    }

    private static let skies: [Color] = (0..<6).map { index in
        let band = Double(index)
        let red: Double = 0.05 + 0.02 * band
        let green: Double = 0.05 + 0.03 * band
        let blue: Double = 0.16 + 0.05 * band
        return Color(red: red, green: green, blue: blue)
    }

    /// An 8 × 8 sprite of `base` speckled with `fleck` where `pattern`'s bit is set.
    private static func sprite(_ base: Color, _ fleck: Color, pattern: UInt64) -> [Color] {
        (0..<64).map { (bit: Int) -> Color in
            let isSet: Bool = (pattern >> UInt64(bit)) & 1 == 1
            return isSet ? fleck : base
        }
    }

    private static let turf = sprite(
        Color(red: 0.20, green: 0.45, blue: 0.18), Color(red: 0.36, green: 0.62, blue: 0.25),
        pattern: 0x0000_0000_0000_A5FF)
    private static let chalk = sprite(
        Color(red: 0.80, green: 0.78, blue: 0.70), Color(red: 0.66, green: 0.64, blue: 0.58),
        pattern: 0x0410_8020_0108_4002)
    private static let flint = sprite(
        Color(red: 0.80, green: 0.78, blue: 0.70), Color(red: 0.25, green: 0.25, blue: 0.30),
        pattern: 0x0000_1C3E_3E1C_0000)
    private static let star: [Color] = {
        var star = [Color](repeating: .clear, count: 64)
        for index in [19, 26, 27, 28, 35] { star[index] = Color(red: 1, green: 0.95, blue: 0.7) }
        return star
    }()
    private static let moth: [Color] = sprite(
        .clear, Color(red: 0.85, green: 0.75, blue: 0.95), pattern: 0x0042_E7FF_7E3C_1800)

    /// The view of the world `camera` squares along.
    static func draw(in context: inout GraphicsContext, size: CGSize, camera: Int) {
        let square = CGSize(width: size.width / CGFloat(squares.across), height: size.height / CGFloat(squares.down))
        for y in 0..<squares.down {
            // A band of sky in one fill a row, under its stars.
            context.fill(
                Path(CGRect(x: 0, y: CGFloat(y) * square.height, width: size.width, height: square.height)),
                with: .color(skies[min(5, y / 5)]))
        }
        for x in 0..<squares.across {
            for y in 0..<squares.down {
                let rect = CGRect(
                    x: CGFloat(x) * square.width, y: CGFloat(y) * square.height, width: square.width,
                    height: square.height)
                switch ground(x: x + camera, y: y) {
                case .sky: continue
                case .star: context.drawPixels(star, width: 8, height: 8, in: rect)
                case .turf: context.drawPixels(turf, width: 8, height: 8, in: rect)
                case .chalk: context.drawPixels(chalk, width: 8, height: 8, in: rect)
                case .flint: context.drawPixels(flint, width: 8, height: 8, in: rect)
                }
            }
        }
    }

    /// Six moths, each a square, flying a quarter of a square a tick and
    /// bobbing as they go.
    static func drawMoths(in context: inout GraphicsContext, size: CGSize, tick: Int) {
        let square = CGSize(width: size.width / CGFloat(squares.across), height: size.height / CGFloat(squares.down))
        let span = Double(squares.across - 1)
        for index in 0..<6 {
            let travelled = Double(tick) / 4 + Double(index * 7)
            let lap = travelled.truncatingRemainder(dividingBy: span * 2)
            let x = lap < span ? lap : span * 2 - lap
            let y = Double(4 + index * 3) + 1.5 * sin(Double(tick) / 6 + Double(index))
            let rect = CGRect(
                x: CGFloat(x) * square.width, y: CGFloat(y) * square.height, width: square.width,
                height: square.height)
            context.drawPixels(moth, width: 8, height: 8, in: rect)
        }
    }
}
