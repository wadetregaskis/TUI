//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderArmedTestSupport.swift
//
//  Created by LAYERED.work
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUIAppTestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

import Testing
import TUIChrome
import TUICore

@testable import TUIFoundation

/// Renders `view` through a full frame pass and arms `tui.mouseEventDispatcher`
/// with the composited hit-test regions, matching the run loop before it hands
/// a frame to pointer or keyboard dispatch.
///
/// - Parameter returningComposited: When `true`, returns the overlay-composited
///   buffer (screen coordinates); when `false` (default), returns the base
///   buffer with overlays attached.
@MainActor
@discardableResult
func renderArmed(
    _ view: some View,
    tui: TUIContext,
    context: RenderContext,
    returningComposited: Bool = false
) -> FrameBuffer {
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
    context.environment.focusManager?.endRenderPass()
    tui.stateStorage.endRenderPass()
    return returningComposited ? composited : buffer
}

#endif
