//  🖥️ TUI — A Terminal UI framework for Swift
//  DrawnCellsOverClaimsTests.swift
//
//  A layer with gaps in it, laid where it draws over a base that carries
//  opacity claims, settles them all at once and lays each row in one walk.
//  What it leaves is what laying each word as a layer of its own leaves.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("A layer's words over claims")
struct DrawnCellsOverClaimsTests {
    private static let width = 18
    private static let height = 4

    private static func line(width: Int, blanks: Double, using random: inout ScanRandom) -> String {
        let styles = ["", "\u{1B}[31m", "\u{1B}[44m", "\u{1B}[48;2;9;80;20m", "\u{1B}[7m", "\u{1B}[4m", "\u{1B}[49m"]
        var line = ""
        var column = 0
        while column < width {
            let length = min(Int.random(in: 1...4, using: &random), width - column)
            let isBlank = Double.random(in: 0..<1, using: &random) < blanks
            let style = isBlank && Bool.random(using: &random) ? "" : styles.randomElement(using: &random) ?? ""
            var glyphs = String(repeating: isBlank ? " " : "x", count: length)
            if !isBlank, length == 2 { glyphs = "\u{6F22}" }
            line += style + glyphs + (style.isEmpty ? "" : "\u{1B}[0m")
            column += length
        }
        return line
    }

    /// Up to four claims of every kind a view makes, anywhere on the base.
    private static func claims(using random: inout ScanRandom) -> [OpacityRegion] {
        (0..<Int.random(in: 1...4, using: &random)).map { _ in
            let x = Int.random(in: 0..<width, using: &random)
            let y = Int.random(in: 0..<height, using: &random)
            var claim = OpacityRegion(
                offsetX: x, offsetY: y, width: Int.random(in: 1...(width - x), using: &random),
                height: Int.random(in: 1...(height - y), using: &random), opacity: 1)
            switch Int.random(in: 0..<4, using: &random) {
            case 0: claim.opacity = [0, 0.3, 0.7].randomElement(using: &random) ?? 0
            case 1: claim.fieldOpacity = 0.4
            case 2: claim.inkOpacity = 0.6
            default:
                claim.fieldOpacity = 0.5
                claim.fieldUnderContent = Bool.random(using: &random) ? .shown : .beneath("\u{1B}[48;2;40;0;90m")
            }
            return claim
        }
    }

    /// The claims on one cell, in their order, each moved to the origin.
    private static func claims(on row: Int, _ column: Int, of buffer: FrameBuffer) -> [OpacityRegion] {
        buffer.opacityRegions.filter { $0.contains(column: column, row: row) }.map { claim in
            var here = claim
            (here.offsetX, here.offsetY, here.width, here.height) = (0, 0, 1, 1)
            return here
        }
    }

    @Test("Laying them all at once leaves what laying them one by one leaves")
    func sameAsOneByOne() {
        var random = ScanRandom(seed: 20_261_223)
        let environment = CompositeEnvironment(EnvironmentValues())
        var settled = 0
        for round in 0..<1_500 {
            var base = FrameBuffer(
                lines: (0..<Self.height).map { _ in Self.line(width: Self.width, blanks: 0.4, using: &random) }, width: Self.width)
            base.opacityRegions = Self.claims(using: &random)
            if round.isMultiple(of: 5) {
                base.animatedCells = [
                    AnimatedCellRun(offsetX: 3, offsetY: 1, width: 4, frames: ["abcd", "ABCD"], clock: .cursor)
                ]
            }
            let layer = FrameBuffer(
                lines: (0..<3).map { _ in " " + Self.line(width: 13, blanks: 0.5, using: &random) }, width: 14)
            let at = (x: Int.random(in: 0...4, using: &random), y: Int.random(in: 0...1, using: &random))

            var together = base
            together.composite(drawnCellsOf: layer, at: at, in: environment)
            var oneByOne = base
            oneByOne.lay(drawnCellsOf: layer, at: at) { $0.layResolvingClaims(with: $1, at: $2, in: environment) }

            #expect(together.animatedCells == oneByOne.animatedCells, "round \(round)")
            for row in 0..<Self.height {
                let looks = [together, oneByOne].map { buffer in
                    paintedCells(buffer.lines[row]).map { PaintedCell(glyph: $0.glyph, state: $0.visibleState) }
                }
                #expect(
                    looks[0] == looks[1],
                    "round \(round), row \(row): \(together.lines[row].debugDescription) for \(oneByOne.lines[row].debugDescription)")
                for column in 0..<Self.width {
                    let (new, old) = (
                        Self.claims(on: row, column, of: together), Self.claims(on: row, column, of: oneByOne)
                    )
                    if !old.isEmpty { settled += 1 }
                    #expect(new == old, "round \(round), column \(column) of row \(row)")
                }
            }
        }
        #expect(settled > 10_000)
    }
}
