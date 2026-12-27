//  🖥️ TUI — A Terminal UI framework for Swift
//  SceneTestHelpers.swift
//
//  Shared test helpers for TUIScenesTests.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUITesting

/// Returns `app`'s rendered screen lines joined with newlines.
@MainActor
func sceneScreenText(_ app: TestApp) -> String {
    app.screen.lines.joined(separator: "\n")
}
