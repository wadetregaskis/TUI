//  🖥️ TUI — A Terminal UI framework for Swift
//  TableTestHelpers.swift
//
//  Shared test helpers and fixtures for TUITablesTests.
//
//  Created by Wade Tregaskis
//  License: MIT

@testable import TUIFoundation
@testable import TUITestSupport

/// Minimal recursive outline node shared across outline table tests.
struct TableOutlineNode: Identifiable, Hashable, Sendable {
    let id: String
    var children: [Self]?
}

/// Runs one full render pass — matching the run loop — and returns the
/// ANSI-stripped lines of the buffer while updating mouse hit regions.
@MainActor
@discardableResult
func renderTableFrame(
    _ view: some View, tui: TUIContext, context: RenderContext
) -> [String] {
    tui.mouseEventDispatcher.beginRenderPass()
    tui.keyEventDispatcher.clearHandlers()
    tui.stateStorage.beginRenderPass()
    tui.renderCache.beginRenderPass()
    context.environment.focusManager?.beginRenderPass()
    let buffer = renderToBuffer(view, context: context)
    let composited = buffer.compositingOverlays(
        maxWidth: context.availableWidth, maxHeight: context.availableHeight,
        palette: context.environment.palette)
    tui.mouseEventDispatcher.setRegions(composited.hitTestRegions)
    tui.stateStorage.endRenderPass()
    context.environment.focusManager?.endRenderPass()
    return buffer.lines.map(\.stripped)
}

/// The column index of the first occurrence of `needle` across `lines`.
func columnOffset(of needle: String, in lines: [String]) -> Int? {
    for line in lines {
        if let range = line.range(of: needle) {
            return line.distance(from: line.startIndex, to: range.lowerBound)
        }
    }
    return nil
}
