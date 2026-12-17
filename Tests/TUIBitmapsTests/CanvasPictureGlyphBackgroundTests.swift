//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasPictureGlyphBackgroundTests.swift
//
//  Created by LAYERED.work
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
@Suite("Canvas picture mode gives glyphs their underlying raster colour as background", .serialized)
struct CanvasPictureGlyphBackgroundTests {
    @Test("Glyphs drawn over a painted region inherit the cell's raster colour as background")
    func glyphInheritsPaintedCellBackground() {
        let tile = Color.rgb(200, 120, 60)
        let canvas = Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(tile))
            context.draw(Text(verbatim: "Hi").foregroundStyle(.black), at: .zero, anchor: .topLeading)
        }
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellPixels = TerminalCellPixels(width: 8, height: 16)
        let context = RenderContext(availableWidth: 4, availableHeight: 1, environment: environment, tuiContext: tui)
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }

        let buffer = ColorDepth.withCurrent(.truecolor) {
            KittyGraphics.withSupport(true) {
                renderToBuffer(canvas, context: context)
            }
        }
        let line = buffer.lines[0]
        #expect(line.stripped.hasPrefix("Hi"))
        // The 'H' and 'i' cells must carry the tile's RGB as their SGR background rather than
        // leaving the background unset (which paints the terminal's default black over the picture).
        #expect(line.contains("48;2;200;120;60"), "expected tile RGB background on glyph cells, got: \(line.debugDescription)")
    }

    @Test("Glyphs over unpainted transparent pixels keep no background")
    func glyphOverClearPixelsStaysTransparent() {
        let tile = Color.rgb(200, 120, 60)
        let canvas = Canvas { context, _ in
            context.fill(Path(CGRect(x: 0, y: 0, width: 1, height: 2)), with: .color(tile))
            context.draw(Text(verbatim: "Z").foregroundStyle(.white), at: CGPoint(x: 2, y: 0), anchor: .topLeading)
        }
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellPixels = TerminalCellPixels(width: 8, height: 16)
        let context = RenderContext(availableWidth: 4, availableHeight: 1, environment: environment, tuiContext: tui)
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }

        let buffer = ColorDepth.withCurrent(.truecolor) {
            KittyGraphics.withSupport(true) {
                renderToBuffer(canvas, context: context)
            }
        }
        let line = buffer.lines[0]
        #expect(!line.contains("48;2;200;120;60"), "clear cell should not borrow another cell's colour: \(line.debugDescription)")
    }
}
