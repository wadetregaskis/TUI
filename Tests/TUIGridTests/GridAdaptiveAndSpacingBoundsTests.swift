//  🖥️ TUI — A Terminal UI framework for Swift
//  GridAdaptiveAndSpacingBoundsTests.swift
//
//  Verifies .adaptive GridItem/LazyGrids proposal bounds, empty GridRow
//  height parity and GridLayout spacing clamping.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIGrid
@testable import TUITestSupport

@MainActor
@Suite("Grid adaptive bounds, empty row height and spacing limits")
struct GridAdaptiveAndSpacingBoundsTests {
    @Test("Adaptive grid resolution with Int.max available width neither traps nor hangs")
    func adaptiveMaxAvailableSafe() {
        let one = GridItem.resolve([GridItem(.adaptive(minimum: 10), spacing: 1)], available: .max)
        #expect(!one.isEmpty)
        let zeroGap = GridItem.resolve([GridItem(.adaptive(minimum: 10), spacing: 0)], available: .max)
        #expect(!zeroGap.isEmpty)

        let grid = LazyVGrid(columns: [GridItem(.adaptive(minimum: 10), spacing: 1)]) {
            Text("A")
            Text("B")
        }
        let measured = measureChild(
            grid, proposal: ProposedViewSize(width: .max, height: nil),
            context: makeBareRenderContext(width: 80, height: 24))
        #expect(measured.width > 0 && measured.height > 0)
    }

    @Test("Empty zero-width GridRow sizeThatFits height matches renderToBuffer")
    func emptyZeroWidthGridMatchesRenderHeight() {
        let grid = Grid {
            GridRow {
                Color.clear.frame(width: 0, height: 0)
            }
        }
        let context = makeBareRenderContext(width: 40, height: 10)
        let measured = measureChild(grid, proposal: ProposedViewSize(width: 40, height: 10), context: context)
        let rendered = renderToBuffer(grid, context: context)
        #expect(rendered.height == 0)
        #expect(measured.height == rendered.height, "measured \(measured) vs rendered \(rendered.height)")
    }

    @Test("Mutating GridLayout spacings clamps extreme values to statedLengthLimit")
    func mutatingGridLayoutClampsSpacings() {
        var layout = GridLayout()
        layout.horizontalSpacing = .max
        layout.verticalSpacing = .min
        #expect(layout.horizontalSpacing == Int.statedLengthLimit)
        #expect(layout.verticalSpacing == -Int.statedLengthLimit)
    }
}
