//  🖥️ TUI — A Terminal UI framework for Swift
//  ASCIIConverter+Braille.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Braille Conversion

extension ASCIIConverter {

    /// 2×4 ordered Bayer dither thresholds (`0...255` luminance scaled by
    /// `1000`), indexed by `dy * 2 + dx`, spanning dark shadows (`12`) through
    /// highlights (`222`) across the 8 sub-pixels (`[[0, 4], [6, 2], [1, 5], [7, 3]]`).
    ///
    /// Used in colour Braille whenever no explicit `inkThreshold` is stated:
    /// dark tones still light 1–3 dots in their own colour instead of vanishing,
    /// midtones light 4–6 dots, bright whites light all 8 dots (`⣿`), sharp
    /// sub-cell boundaries light only the dots on the bright side of the edge,
    /// and `background` stays `nil` so pure Braille never mixes with coarse
    /// solid cell-background blocks or inverts brightness between 7 and 8 dots.
    private static let brailleOrderedThresholds: [Int] = [
        12_000, 132_000,
        192_000, 72_000,
        42_000, 162_000,
        222_000, 102_000,
    ]

    /// Converts using 2×4 Braille character cells (`U+2800`…`U+28FF`) as pure
    /// foreground dots (`background: nil`).
    ///
    /// In colour without an explicit `inkThreshold`, each sub-pixel's coverage
    /// and luminance are tested against ``brailleOrderedThresholds`` and the
    /// cell's foreground is the premultiplied mean of the lit dots. When
    /// `inkThreshold` is stated (or in `.mono`), every dot is tested against
    /// `monoThreshold` instead.
    func convertBraille(
        _ image: RGBAImage, width: Int, height: Int, mode: ASCIIColorMode, monoThreshold: Double
    ) -> ASCIIArt {
        // Braille bit index for each (dy, dx) of the 2x4 cell (`dy * 2 + dx`).
        let dotBitsFlat: [UInt8] = [0, 3, 1, 4, 2, 5, 6, 7]

        let imageWidth = image.width
        let imageHeight = image.height
        let cellOffsets: [Int] = (0..<8).map { index in
            let dy = index / 2
            let dx = index % 2
            return dy * imageWidth + dx
        }

        // At threshold 1.0 (`monoThreshold == 255`), step one unit past `255_000`
        // so setting `inkThreshold = 1.0` cleanly produces zero lit dots even
        // on pure `(255, 255, 255)` white pixels.
        let scaledThreshold = monoThreshold >= 255 ? 255_001 : Int(clamping: monoThreshold * 1000)
        let usesOrderedTone = !mode.isMono && statedInkThreshold == nil
        let ordered = Self.brailleOrderedThresholds
        let colours = CellColours(mode: mode, posterizationLevels: posterizationLevels, lookups: width * height)

        return image.pixels.withUnsafeBufferPointer { buffer -> ASCIIArt in
            var lines = [String]()
            var coverage = CoverageMap()
            var uncovered = CoverageMap()
            lines.reserveCapacity(height)

            for charY in 0..<height {
                var row = ANSIRowBuilder(capacity: width * 20)
                let pixelY = charY * 4

                for charX in 0..<width {
                    let pixelX = charX * 2
                    let baseIndex = pixelY * imageWidth + pixelX

                    let cellHeight = min(4, imageHeight - pixelY)
                    let cellWidth = min(2, imageWidth - pixelX)
                    guard cellHeight > 0, cellWidth > 0 else { continue }

                    var pattern: UInt8 = 0
                    var totalR = 0
                    var totalG = 0
                    var totalB = 0
                    var totalA = 0
                    var count = 0
                    var litR = 0
                    var litG = 0
                    var litB = 0
                    var litA = 0
                    var litCount = 0

                    for index in 0..<8 {
                        let dy = index / 2
                        let dx = index % 2
                        if dy >= cellHeight || dx >= cellWidth { continue }
                        let pixel = unsafe buffer[baseIndex + cellOffsets[index]]
                        let pixelCoverage = Int(pixel.a)
                        let r = Int(pixel.r)
                        let g = Int(pixel.g)
                        let b = Int(pixel.b)
                        totalR += r * pixelCoverage
                        totalG += g * pixelCoverage
                        totalB += b * pixelCoverage
                        totalA += pixelCoverage
                        count += 1

                        let dotThreshold = usesOrderedTone ? ordered[index] : scaledThreshold
                        if pixelCoverage >= 128, r * 299 + g * 587 + b * 114 >= dotThreshold {
                            pattern |= 1 << dotBitsFlat[index]
                            litR += r * pixelCoverage
                            litG += g * pixelCoverage
                            litB += b * pixelCoverage
                            litA += pixelCoverage
                            litCount += 1
                        }
                    }

                    let brailleChar = Character(Unicode.Scalar(0x2800 + UInt32(pattern))!)
                    let inkPixel: RGBA
                    if litA > 0 {
                        inkPixel = Self.mean((litR, litG, litB, litA), of: litCount)
                    } else if totalA > 0 {
                        inkPixel = Self.mean((totalR, totalG, totalB, totalA), of: count)
                    } else {
                        inkPixel = RGBA(r: 0, g: 0, b: 0, a: 0)
                    }

                    if totalA == 0 { uncovered.note(line: charY, column: charX, ink: 0, field: 0) }
                    coverage.note(line: charY, column: charX, ink: inkPixel.a, field: .max)
                    row.setColors(foreground: litA > 0 ? colours.color(for: inkPixel) : nil, background: nil)
                    row.append(brailleChar)
                }
                lines.append(row.finish())
            }

            return ASCIIArt(
                lines: lines, coverage: coverage.runs, uncovered: uncovered.runs,
                knownUniformWidth: width)
        }
    }

    /// The mean colour of `count` dots whose premultiplied sums are `sums`,
    /// their alpha the sum's share of each.
    private static func mean(_ sums: (r: Int, g: Int, b: Int, a: Int), of count: Int) -> RGBA {
        RGBA(
            r: UInt8(clamping: sums.r / max(1, sums.a)), g: UInt8(clamping: sums.g / max(1, sums.a)),
            b: UInt8(clamping: sums.b / max(1, sums.a)), a: UInt8(clamping: sums.a / max(1, count)))
    }
}
