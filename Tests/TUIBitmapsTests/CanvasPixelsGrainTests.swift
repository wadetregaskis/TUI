//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasPixelsGrainTests.swift
//
//  A `Canvas` asked for the terminal's own pixels: how many it has, what it
//  does where that is too many, and where there are no pictures.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Canvas: the terminal's own pixels", .serialized)
struct CanvasPixelsGrainTests {
    /// The pixels a cell has in the picture at `grain`, or `[]` for cells.
    private func perCell(_ grain: CanvasGrain, cell: (Int, Int) = (16, 34), columns: Int = 40, rows: Int = 10) -> [Int] {
        grain.pictureGrid(cellPixels: TerminalCellPixels(width: cell.0, height: cell.1), columns: columns, rows: rows)
            .map { [$0.across, $0.down] } ?? []
    }

    @Test("Every pixel, or one for each few of them")
    func factors() {
        #expect(perCell(.pixels()) == [16, 34])
        #expect(perCell(.pixels(downsampledBy: 2)) == [8, 17])
        #expect(perCell(.pixels(downsampledBy: 4), cell: (16, 32)) == [4, 8])
        #expect(perCell(.pixels(downsampledBy: 0)) == [16, 34], "from 1")
        #expect(perCell(.pixels(), cell: (9, 19)) == [9, 19])
    }

    @Test("A factor that doesn't divide the cell is the next one up, and with none the nearest down")
    func indivisible() {
        #expect(perCell(.pixels(downsampledBy: 3), cell: (16, 32)) == [4, 8])
        #expect(perCell(.pixels(downsampledBy: 3)) == [8, 17])
        #expect(perCell(.pixels(downsampledBy: .max), cell: (16, 32)) == [2, 4])
        #expect(perCell(.pixels(downsampledBy: 5), cell: (9, 19)) == [9, 19])
    }

    @Test("Too many pixels take the next factor up, not cells")
    func tooMany() {
        // A 48 × 18 board at 3×: 2,304 × 1,836 pixels, just past the limit.
        #expect(perCell(.pixels(), columns: 144, rows: 54) == [8, 17])
        #expect(perCell(.pixels(), columns: 144, rows: 53) == [16, 34])
        #expect(perCell(.pixels(), cell: (9, 19), columns: 200, rows: 150).isEmpty, "nothing divides it")
    }

    @Test("Automatic is as it was")
    func automatic() {
        #expect(perCell(.automatic) == [8, 17])
        #expect(perCell(.automatic, cell: (8, 16)) == [8, 16])
        #expect(perCell(.automatic, cell: (7, 14)) == [7, 14])
        #expect(perCell(.automatic, cell: (24, 48)) == [8, 16])
        #expect(perCell(.automatic, columns: 250, rows: 130).isEmpty, "cells past the limit")
        #expect(perCell(.quadrants).isEmpty)
    }

    @Test("A canvas draws and sends that many, and quadrants where there are no pictures")
    func drawn() {
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellPixels = TerminalCellPixels(width: 16, height: 34)
        let context = RenderContext(availableWidth: 3, availableHeight: 2, environment: environment, tuiContext: tui)
        var seen: [Int] = []
        let canvas = Canvas { context, size in
            seen = [context.pixelGrid.width, context.pixelGrid.height]
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.rgb(255, 0, 0)))
        }
        .canvasGrain(.pixels())
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        ColorDepth.withCurrent(.truecolor) {
            _ = KittyGraphics.withSupport(true) { renderToBuffer(canvas, context: context) }
            #expect(seen == [48, 68])
            #expect(tui.terminalImageStore.takePending().contains("s=48,v=68"))
            _ = KittyGraphics.withSupport(false) { renderToBuffer(canvas, context: context) }
            #expect(seen == [6, 4])
        }
    }
}
