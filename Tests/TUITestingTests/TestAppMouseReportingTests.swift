//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppMouseReportingTests.swift
//
//  What a TestApp's terminal is asked to report about the mouse, and that a
//  pointer's move arrives only where it was asked for, as in a terminal.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUITesting

/// What a view's handler heard, kept outside the view so a test can read it.
@MainActor
private final class Heard {
    var phases: [MousePhase] = []
}

@MainActor
@Suite("What a TestApp's terminal is asked to report about the mouse")
struct TestAppMouseReportingTests {
    @Test("mouseReporting is the scene's support with what the views on screen ask for on top")
    func reporting() {
        #expect(TestApp { Text("x") }.mouseReporting == .standard)
        #expect(TestApp { Text("x").onHover { _ in } }.mouseReporting == .full)
        #expect(TestApp { Text("x").mouseSupport(.scrollOnly) }.mouseReporting == .scrollOnly)
        #expect(TestApp { Text("x").onContinuousHover { _ in } }.mouseReporting.subCellLocations)
    }

    @Test("onMouseEvent asks where in the cell the pointer is when it says so, adding to the app's support")
    func mouseEventAsksForSubCellLocations() {
        #expect(!TestApp { Text("x").onMouseEvent { _ in false } }.mouseReporting.subCellLocations)
        let asking = TestApp { Text("x").onMouseEvent(subCellLocations: true) { _ in false } }
        #expect(asking.mouseReporting == MouseSupport(
            clicks: true, scrolling: true, drag: true, motion: true, subCellLocations: true))
        let scrolling = TestApp {
            Text("x").onMouseEvent(subCellLocations: true) { _ in false }.mouseSupport(.scrollOnly)
        }
        #expect(scrolling.mouseReporting == MouseSupport(scrolling: true, motion: true, subCellLocations: true))
    }

    @Test("onMouseEvent asks for the pointer's moves, and hears them")
    func mouseEventHearsMoves() {
        let heard = Heard()
        let app = TestApp(width: 20, height: 3) {
            Text("pad")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onMouseEvent { event in
                    heard.phases.append(event.phase)
                    return false
                }
        }
        #expect(app.mouseReporting.motion)
        app.hover(at: CellPoint(x: 3, y: 1))
        app.hover(at: CellPoint(x: 4, y: 1))
        #expect(heard.phases == [.entered, .moved])
        #expect(!TestApp { Text("x").onScrollWheel { _ in true } }.mouseReporting.motion, "the wheel alone asks for no moves")
    }
}
