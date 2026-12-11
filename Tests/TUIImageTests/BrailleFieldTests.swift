//  🖥️ TUI — A Terminal UI framework for Swift
//  BrailleFieldTests.swift
//
//  Braille renders pure foreground Braille dots (never solid cell-background
//  blocks that invert brightness between 7 and 8 lit dots), mapping continuous
//  tones through a 2×4 ordered Bayer dither in colour while preserving
//  sub-cell edge sharpness and honouring an explicit `inkThreshold`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIImage
@testable import TUIStyling

@Suite("Pure Braille tone density and ink threshold")
struct BrailleFieldTests {
    /// One braille cell, 2 × 4 pixels: its top half `top`, its bottom half
    /// `bottom`.
    private static func cell(top: RGBA, bottom: RGBA) -> RGBAImage {
        RGBAImage(width: 2, height: 4, pixels: [top, top, top, top, bottom, bottom, bottom, bottom])
    }

    private static let pureWhite = RGBA(r: 255, g: 255, b: 255)
    private static let white = RGBA(r: 250, g: 250, b: 250)
    private static let midBlue = RGBA(r: 40, g: 130, b: 230)
    private static let navy = RGBA(r: 20, g: 30, b: 120)

    private func line(_ image: RGBAImage, _ mode: ASCIIColorMode, threshold: Double? = nil) -> String {
        let converter = ASCIIConverter(
            characterSet: .blocks(.braille), colorMode: mode, inkThreshold: threshold)
        return converter.convert(image, width: 1, height: 1).lines[0]
    }

    /// Counts the lit Braille dots (0...8) in the single Braille glyph of `drawn`.
    private func litDotCount(_ drawn: String) -> Int {
        for scalar in drawn.unicodeScalars where (0x2800...0x28FF).contains(scalar.value) {
            return Int(UInt8(scalar.value - 0x2800).nonzeroBitCount)
        }
        return -1
    }

    @Test("Colour Braille never paints solid cell backgrounds, and ordered dither scales dot count monotonically with tone")
    func colourPureBrailleOrderedToneDensity() {
        // An image with a bright white surround and a mid-blue subject (the
        // shape of an opaque JPEG mascot): neither the subject nor the
        // surround may emit a `48;` cell background block, and brighter tones
        // must light strictly more Braille dots than darker tones.
        let composite = RGBAImage(
            width: 6, height: 4,
            pixels: (0..<4).flatMap { _ in
                [Self.navy, Self.navy, Self.midBlue, Self.midBlue, Self.white, Self.white]
            })
        let converter = ASCIIConverter(characterSet: .blocks(.braille), colorMode: .trueColor)
        let art = converter.convert(composite, width: 3, height: 1)
        let row = art.lines[0]
        #expect(!row.contains("48;"), "colour Braille must never paint cell backgrounds: \(row.debugDescription)")

        let navyDots = litDotCount(line(Self.cell(top: Self.navy, bottom: Self.navy), .trueColor))
        let blueDots = litDotCount(line(Self.cell(top: Self.midBlue, bottom: Self.midBlue), .trueColor))
        let whiteDots = litDotCount(line(Self.cell(top: Self.white, bottom: Self.white), .trueColor))
        #expect(navyDots > 0, "dark navy still lights at least one dot so dark subjects do not vanish")
        #expect(navyDots < blueDots && blueDots < whiteDots, "dots scale with tone: \(navyDots) < \(blueDots) < \(whiteDots)")
        #expect(whiteDots == 8, "bright white lights all 8 dots")
    }

    @Test("In mono there is one ink, and no background")
    func monoPaintsNoField() {
        let drawn = line(Self.cell(top: Self.white, bottom: Self.navy), .mono)
        #expect(!drawn.contains("48;"), "\(drawn.debugDescription)")
    }

    @Test("A stated threshold decides the dots cleanly without cell backgrounds, from all lit at 0 to empty at 1 even on pure white")
    func statedThreshold() {
        let mixed = Self.cell(top: Self.pureWhite, bottom: Self.navy)
        let all = line(mixed, .trueColor, threshold: 0)
        let none = line(mixed, .trueColor, threshold: 1)
        #expect(!all.contains("48;") && !none.contains("48;"))
        #expect(all.contains("\u{28FF}"), "every dot lit at threshold 0: \(all.debugDescription)")
        #expect(none.contains("\u{2800}"), "no dot lit at threshold 1 even for 255 white: \(none.debugDescription)")
    }
}
