//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppPointerStyleTests.swift
//
//  The pointer's shape a TestApp's app last asked its terminal to show:
//  a view's `pointerStyle(_:)` or a control's own, where the pointer rests,
//  on a terminal taken to set it. Without `@testable`, as an app's tests are
//  written.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUITesting
import TUITextInput

/// A game's arena on the left, steered by the pointer and showing the
/// crosshair over it, and a plain strip on the right; Return, on its
/// focused Stop button, takes the arena away.
private struct Game: View {
    @State private var playing = true

    var body: some View {
        HStack(spacing: 0) {
            if playing {
                Color.clear.frame(width: 10, height: 3).pointerStyle(.rectSelection)
            } else {
                Color.clear.frame(width: 10, height: 3)
            }
            Button("Stop") { playing = false }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private let takesShapes = TerminalCapabilities(supported: .pointerShapes, unsupported: [])

@MainActor
@Suite("TestApp: the pointer's shape")
struct TestAppPointerStyleTests {
    @Test("pointerStyle is the style of the view where the pointer rests, and nil elsewhere")
    func styleWhereThePointerRests() {
        let app = TestApp(width: 30, height: 4) { Game() }
        app.terminalCapabilities = takesShapes
        #expect(app.pointerStyle == nil, "the pointer has not moved")
        app.hover(at: CellPoint(x: 4, y: 1))
        #expect(app.pointerStyle == .rectSelection)
        app.hover(at: CellPoint(x: 20, y: 3))
        #expect(app.pointerStyle == nil)
    }

    @Test("pointerStyle goes back to nil when the view that gave it goes")
    func styleGoesWithItsView() {
        let app = TestApp(width: 30, height: 4) { Game() }
        app.terminalCapabilities = takesShapes
        app.hover(at: CellPoint(x: 4, y: 1))
        #expect(app.pointerStyle == .rectSelection)
        app.press(.enter)
        #expect(app.pointerStyle == nil)
    }

    @Test("A terminal not taken to set the pointer's shape is sent none")
    func noShapeWithoutTheFeature() {
        let app = TestApp(width: 30, height: 4) { Game() }
        app.terminalCapabilities = TerminalCapabilities(supported: [], unsupported: .pointerShapes)
        app.hover(at: CellPoint(x: 4, y: 1))
        #expect(app.pointerStyle == nil)
    }

    @Test("A text field gives the pointer its I-beam")
    func controlsGiveTheirOwnShape() throws {
        let app = TestApp(width: 30, height: 3) {
            TextField("Name", text: .constant("Ada"))
        }
        app.terminalCapabilities = takesShapes
        try app.hover(over: "Ada")
        #expect(app.pointerStyle == .horizontalText)
    }
}
