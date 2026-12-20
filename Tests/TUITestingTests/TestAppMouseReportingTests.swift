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
}
