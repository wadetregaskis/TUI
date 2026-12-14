//  🖥️ TUI — A Terminal UI framework for Swift
//  SwatchASCIISpellingTests.swift
//
//  Verifies swatch views emit ASCII bullets and check marks under
//  .ascii textSpelling.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIColorPicker
@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("Swatch views ASCII textSpelling")
struct SwatchASCIISpellingTests {
    private let sampleSwatches: [Color] = (0..<16).map { (i: Int) -> Color in
        Color.rgb(UInt8(i * 15), UInt8((i * 7) % 255), 80)
    }

    @Test("ASCII textSpelling uses ASCII bullet and check mark across swatch views and animated runs")
    func swatchViewsRespectASCIITextSpelling() throws {
        var env = EnvironmentValues()
        env.focusManager = FocusManager()
        env.textSpelling = .ascii(.standard)
        env.selectionIndicatorStyle = .pulse
        let ctx = RenderContext(availableWidth: 64, availableHeight: 24, environment: env, tuiContext: TUIContext())

        let fm = env.focusManager!
        fm.focus(id: "sg-ascii")
        fm.beginRenderPass()
        let swatchBuffer = renderToBuffer(
            _SwatchGridCore(
                entries: sampleSwatches, columns: 8, selection: .constant(sampleSwatches[0]),
                focusID: "sg-ascii"),
            context: ctx)
        fm.endRenderPass()
        #expect(!swatchBuffer.lines.joined().contains("✔"))
        #expect(swatchBuffer.lines.joined().stripped.contains("x"))
        let run = try #require(swatchBuffer.animatedCells.first)
        #expect(run.frames.allSatisfy { $0.stripped.contains("x") && !$0.stripped.contains("✔") })

        fm.focus(id: "g256-ascii")
        fm.beginRenderPass()
        _ = renderToBuffer(_Color256GridCore(selection: .constant(.palette256(196)), focusID: "g256-ascii"), context: ctx)
        fm.endRenderPass()
        fm.beginRenderPass()
        let grid256Buffer = renderToBuffer(_Color256GridCore(selection: .constant(.palette256(196)), focusID: "g256-ascii"), context: ctx)
        fm.endRenderPass()
        #expect(!grid256Buffer.lines.joined().contains("✔"))
        #expect(grid256Buffer.lines.joined().stripped.contains("x"))
        let run256 = try #require(grid256Buffer.animatedCells.first)
        #expect(run256.frames.allSatisfy { $0.stripped.contains("x") && !$0.stripped.contains("✔") })

        let cells = _ColorSwatchCells(color: .red, isSelected: true, isFocused: true, isHovered: false)
        let cellBuffer = renderToBuffer(cells, context: ctx)
        let cellRun = try #require(cellBuffer.animatedCells.first)
        #expect(cellRun.frames.allSatisfy { $0.stripped == "o" })
    }
}
