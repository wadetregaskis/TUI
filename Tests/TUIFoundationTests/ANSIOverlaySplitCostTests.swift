//  🖥️ TUI — A Terminal UI framework for Swift
//  ANSIOverlaySplitCostTests.swift
//
//  Splitting a row round an overlay walked the WHOLE row Character by Character,
//  however little of it the overlay covered, so every composite of every overlay
//  row, every animation tick's splice and every opacity splice paid for the
//  whole base line (hunt 11-20, CORE1-5, H-83). These hold the split of a row
//  whose width its caller knows to the cells up to the overlay's end: the rest
//  of the row is copied, not decoded.
//
//  Measured in CPU time, the fastest of several batches, as
//  `FrameBufferCombineScalingTests` explains; what is asserted is the SHAPE —
//  a ratio between two sizes — so it means the same on any machine.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUITestSupport

@Suite("Splitting a row costs the cells up to the overlay")
struct ANSIOverlaySplitCostTests {
    /// A chrome row `cells` wide: box drawing in 20-cell runs, each in a colour of
    /// its own, as a styled border or a treemap's row is.
    private static func row(cells: Int) -> String {
        var row = ""
        for run in 0..<(cells / 20) {
            row += "\u{1B}[38;5;\(run % 200)m" + String(repeating: "─", count: 20)
        }
        return row + "\u{1B}[0m"
    }

    /// The cost of splitting `row` round a 3-cell overlay at column 10.
    private static func splice(into row: String) -> TimeInterval {
        let width = row.strippedLength
        return bestCPUSeconds {
            for _ in 0..<50 {
                let split = row.ansiOverlaySplit(prefixColumns: 10, suffixDropColumns: 13, knownTotalWidth: width)
                precondition(split.totalWidth == width && split.prefixWidth == 10)
            }
        }
    }

    /// 10× the row under the same 3-cell overlay. Decoding the whole row costs
    /// 10× (9.7× before H-83); decoding to the overlay's end and copying the
    /// rest costs 1.0×.
    @Test("A 3-cell splice into a long row does not decode the whole row")
    func smallSpliceIntoALongRow() {
        let ratio = Self.splice(into: Self.row(cells: 2_000)) / Self.splice(into: Self.row(cells: 200))
        #expect(
            ratio < 4,
            """
            the split grew \(ratio.formatted(.number.precision(.fractionLength(1))))× for 10× the row \
            under a 3-cell overlay — it is decoding the cells after the overlay again.
            """)
    }
}
