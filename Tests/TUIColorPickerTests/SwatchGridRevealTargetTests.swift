//  🖥️ TUI — A Terminal UI framework for Swift
//  SwatchGridRevealTargetTests.swift
//
//  Verifies _SwatchGridCore publishes whole-grid and cursor-swatch reveal
//  targets.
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
@Suite("SwatchGrid scroll reveal targets")
struct SwatchGridRevealTargetTests {
    private let sampleSwatches: [Color] = (0..<16).map { (i: Int) -> Color in
        Color.rgb(UInt8(i * 15), UInt8((i * 7) % 255), 80)
    }

    @Test("_SwatchGridCore revealTarget tracks the cursor swatch rather than locking to cell 0")
    func swatchGridRevealTargetFollowsCursor() throws {
        let tui = TUIContext()
        let fm = FocusManager()
        var env = EnvironmentValues()
        env.focusManager = fm
        env.mouseEventDispatcher = tui.mouseEventDispatcher
        let ctx = RenderContext(availableWidth: 40, availableHeight: 12, environment: env, tuiContext: tui)

        var selected = sampleSwatches[0]
        let selection = Binding(get: { selected }, set: { selected = $0 })
        let grid = _SwatchGridCore(
            entries: sampleSwatches, columns: 8, selection: selection,
            focusID: "sg-rev")
        fm.beginRenderPass()
        _ = renderToBuffer(grid, context: ctx)
        fm.endRenderPass()
        fm.focus(id: "sg-rev")
        #expect(fm.dispatchKeyEvent(KeyEvent(key: .down)))

        fm.beginRenderPass()
        let moved = renderToBuffer(grid, context: ctx)
        fm.endRenderPass()

        let whole = try #require(moved.revealTarget(focusID: "sg-rev", wholeControl: true))
        let cursor = try #require(moved.revealTarget(focusID: "sg-rev", wholeControl: false))
        #expect(whole.height == 2)
        #expect(cursor.height == 1)
        #expect(cursor.top == 1, "expected cursor reveal on row 1, got \(cursor)")
    }
}
