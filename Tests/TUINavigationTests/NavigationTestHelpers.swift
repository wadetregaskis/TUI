//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationTestHelpers.swift
//
//  Shared test helpers and fixtures for TUINavigationTests.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUINavigation
import TUITesting

/// A split view's column visibility held by reference so the binding a frame
/// builds reaches it. Each test app owns its own instance so suites running
/// concurrently share nothing.
final class SplitVisibilityBox: @unchecked Sendable {
    var value: NavigationSplitViewVisibility
    init(_ value: NavigationSplitViewVisibility) { self.value = value }
    var binding: Binding<NavigationSplitViewVisibility> {
        Binding(get: { self.value }, set: { self.value = $0 })
    }
}

/// Launches `app` in a headless ``TestApp`` and advances `frames` frames so
/// toolbars and split-view edge columns have settled.
@MainActor
func runningNavigationApp<A: App>(
    _ app: A, width: Int = 50, height: Int = 12, frames: Int = 5
) -> TestApp {
    let headless = TestApp(app, width: width, height: height)
    for index in 1...frames { headless.frame(atNanos: Int64(index) * 16_666_667) }
    return headless
}

/// Sends a left mouse press and release at `point` (`row`, `column`).
@MainActor
func clickNavigationApp(_ app: TestApp, at point: (row: Int, column: Int)) {
    _ = app.send(MouseEvent(button: .left, phase: .pressed, x: point.column, y: point.row))
    _ = app.send(MouseEvent(button: .left, phase: .released, x: point.column, y: point.row))
}
