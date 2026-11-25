//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapeCanvasLabels.swift
//
//  A treemap's shape, as tuidisk's is written: one `Canvas` filling the page,
//  forty tiles filled at the canvas's own grain and, in the labelled variant,
//  a short name drawn at each tile's top-left with `context.draw(Text, at:)`.
//  The tiles' colours move on at every frame of a `TimelineView(.animation)`,
//  so no memo serves the canvas and a frame is what drawing it costs. The
//  pair prices the labels: tuidisk measured its map's names costing more
//  than all its fills (TUI-FEEDBACK.md, M2 item 9). The interleaved variant
//  draws each tile and then its name, as a treemap that names a tile as it
//  lays it out does: every fill then lands on a canvas that already holds
//  the names before it (H-86, LEAF-3).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

/// The page: the treemap, redrawn at every frame.
struct CanvasLabelsApp: View {
    /// Whether the tiles are named, and when.
    enum Labels {
        /// No names: the fills alone.
        case none
        /// Every tile, then every name.
        case afterFills
        /// Each tile, then its name.
        case interleaved
    }

    let labels: Labels
    let seed: UInt64

    var body: some View {
        TimelineView(.animation) { timeline in
            CanvasLabelsMap(
                phase: Int(timeline.date.timeIntervalSinceReferenceDate * 60) % 4, labels: labels, seed: seed)
        }
    }
}

/// Forty tiles in eight columns of five, each filled, and named as `labels`
/// says.
private struct CanvasLabelsMap: View {
    static let across = 8
    static let down = 5

    let phase: Int
    let labels: CanvasLabelsApp.Labels
    let seed: UInt64

    var body: some View {
        Canvas { [phase, labels, seed] context, size in
            let colours: [Color] = [.red, .blue, .yellow, .green]
            let (across, down) = (Self.across, Self.down)
            let tile = CGSize(width: size.width / CGFloat(across), height: size.height / CGFloat(down))
            func origin(of index: Int) -> CGPoint {
                CGPoint(x: CGFloat(index % across) * tile.width, y: CGFloat(index / across) * tile.height)
            }
            func fill(_ index: Int) {
                let rect = CGRect(origin: origin(of: index), size: tile).insetBy(dx: 0.25, dy: 0.25)
                context.fill(Path(rect), with: .color(colours[(Int(mix(seed, index) % 4) + phase) % 4]))
            }
            func name(_ index: Int) {
                let origin = origin(of: index)
                context.draw(
                    Text(verbatim: "dir \(index)").foregroundStyle(.white), at: CGPoint(x: origin.x + 1, y: origin.y),
                    anchor: .topLeading)
            }
            let tiles = 0..<(across * down)
            switch labels {
            case .none:
                tiles.forEach(fill)
            case .afterFills:
                tiles.forEach(fill)
                tiles.forEach(name)
            case .interleaved:
                for index in tiles {
                    fill(index)
                    name(index)
                }
            }
        }
    }
}
