//  🖥️ TUI — A Terminal UI framework for Swift
//  VSplitView.swift
//
//  SwiftUI's VSplitView: HSplitView's vertical twin, its children in a column.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// A layout container that arranges its children in a vertical line and allows
/// the user to resize them using dividers placed between them.
///
/// The vertical twin of ``HSplitView``: Up and Down move a divider, and a
/// pane's `.frame(minHeight:idealHeight:maxHeight:)` bounds it. Its sizes
/// are kept for the next launch, as an `HSplitView`'s are, unless
/// ``View/splitViewRestoresSizes(_:)`` says otherwise.
nonisolated public struct VSplitView<Content: View>: View {
    let content: Content

    /// Creates a vertical split view of the given children.
    ///
    /// - Parameter content: The panes, top to bottom.
    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @MainActor public var body: some View {
        _SplitViewCore(axis: .vertical) { content }
    }
}
