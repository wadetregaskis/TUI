//  🖥️ TUI — A Terminal UI framework for Swift
//  PresentationTestHelpers.swift
//
//  Shared test helpers for TUIPresentationTests.
//
//  Created by Wade Tregaskis
//  License: MIT

@testable import TUIFoundation
@testable import TUITestSupport

/// Renders `view` into an isolated render context and composites its overlays
/// into a single ANSI-stripped string.
@MainActor
func renderCompositedText(_ view: some View, width: Int = 80, height: Int = 24) -> String {
    let context = RenderContext(
        availableWidth: width, availableHeight: height, tuiContext: TUIContext()
    ).isolatingRenderCache()
    return renderToBuffer(view, context: context)
        .compositingOverlays(maxWidth: width, maxHeight: height, palette: context.environment.palette)
        .lines.joined(separator: "\n").stripped
}
