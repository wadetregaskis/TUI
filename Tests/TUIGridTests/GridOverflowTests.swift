//  🖥️ TUI — A Terminal UI framework for Swift
//  GridOverflowTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

import TUICore
@testable import TUIFoundation
@testable import TUIGrid
@testable import TUIView

@MainActor
@Suite("Grid span cap and saturating lattice arithmetic", .serialized)
struct GridOverflowTests {

    @Test("gridCellColumns caps huge spans at 1_024")
    func gridCellColumnsCapsSpan() {
        let context = RenderContext(availableWidth: 40, availableHeight: 5)
        let grid = Grid {
            GridRow {
                Text("Wide").gridCellColumns(Int.max)
            }
        }
        let size = measureChild(grid, proposal: ProposedViewSize(width: 40, height: 5), context: context)
        #expect(size.width <= 40)
        #expect(size.height >= 1)
    }

    @Test("Grid with huge horizontalSpacing and verticalSpacing does not overflow or over-allocate")
    func gridHugeSpacingDoesNotOverflow() {
        var context = RenderContext(availableWidth: 30, availableHeight: 5)
        var env = context.environment
        env.stateStorage = StateStorage()
        context = context.withEnvironment(env)
        let grid = Grid(horizontalSpacing: Int.max / 2, verticalSpacing: Int.max / 2) {
            GridRow {
                Text("A")
                Text("B")
                Text("C")
            }
            GridRow {
                Text("D")
                Text("E")
                Text("F")
            }
        }
        let size = measureChild(grid, proposal: ProposedViewSize(width: 30, height: 5), context: context)
        #expect(size.width >= 0 && size.width <= 30)
        #expect(size.height >= 0 && size.height <= 5)
        let buffer = TUIView.renderToBuffer(grid, context: context)
        #expect(buffer.width <= 30)
        #expect(buffer.height <= 5)
    }
}
