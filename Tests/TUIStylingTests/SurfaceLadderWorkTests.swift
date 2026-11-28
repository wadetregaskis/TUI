//  🖥️ TUI — A Terminal UI framework for Swift
//  SurfaceLadderWorkTests.swift
//
//  Every rung of the surface ladder is walked once per palette, base, separation,
//  depth and terminal report, and then served: a field off the page, a lifted
//  surface, a header's two steps and a stripe's fallback step ask it every
//  render, for the same answer every time (hunt H-93, STYLE-8).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIStyling

@Suite("The surface ladder is walked once, then served")
struct SurfaceLadderWorkTests {
    /// The walks a body took, as `SurfaceLadderMemo.walkReporter` is told of them.
    final class Walks: @unchecked Sendable {
        var count = 0
    }

    /// The ladder walks `body` took.
    static func walks(_ body: () -> Void) -> Int {
        let walks = Walks()
        SurfaceLadderMemo.$walkReporter.withValue(TaskLocalReporter { walks.count += 1 }) { body() }
        return walks.count
    }

    /// What a page of 20 fields in a tab's body, a lifted surface, a list's header
    /// (two steps up from the rows) and its stripe ask of the ladder in one render.
    static func render<P: Palette>(_ palette: P) {
        let tab = palette.liftedBackground
        for _ in 0..<20 { _ = palette.fieldBackground(on: tab) }
        let stronger = palette.lifted(from: tab)
        _ = palette.lifted(from: stronger)
        _ = palette.stripeFill(over: tab)
    }

    /// The first render may walk — another test may have walked these rungs first,
    /// or none has — and every render after it walks nothing.
    @Test(
        "A second render of fields off the page, a header and a stripe walks no rung",
        arguments: [ColorDepth.truecolor, .palette256, .basic16])
    func secondRenderWalksNothing(depth: ColorDepth) {
        ColorDepth.withCurrent(depth) {
            for preset in SystemPalette.Preset.allCases {
                let palette = SystemPalette(preset)
                _ = Self.walks { Self.render(palette) }
                let again = Self.walks { Self.render(palette) }
                #expect(again == 0, "\(preset) @\(depth): \(again) walks on a render whose rungs were all walked")
            }
        }
    }
}
