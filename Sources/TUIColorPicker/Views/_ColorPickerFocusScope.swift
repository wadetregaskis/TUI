//  🖥️ TUI — A Terminal UI framework for Swift
//  _ColorPickerFocusScope.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIFoundation

/// Supplies this subtree's `context.identity.path` as a stable scope prefix
/// for child focus IDs without inserting an extra structural view identity.
struct _ColorPickerFocusScope<Content: View>: View, Renderable, Layoutable {
    let build: @MainActor (String) -> Content

    var body: Never { fatalError("_ColorPickerFocusScope renders via Renderable") }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(build(context.identity.path), proposal: proposal, context: context)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIFoundation.renderToBuffer(build(context.identity.path), context: context)
    }
}
