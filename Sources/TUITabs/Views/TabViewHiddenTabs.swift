//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewHiddenTabs.swift
//
//  The tabs a tab view is not showing keep their state for when it shows them
//  again.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension _TabViewCore {
    /// Keeps the state of the tabs not shown — a counter's count, a navigation
    /// stack's pushed screen, a scroll view's position — for when they are
    /// shown again, as SwiftUI's tab view does. Each tab is a branch of its own
    /// (`contentContext(_:stripHeight:available:)`), so what one keeps is never
    /// another's (``RenderContext/retainBranches(_:)``).
    func retainHiddenTabs(besides selectedIndex: Int, context: RenderContext) {
        context.retainBranches(
            tabs.indices.lazy.filter { $0 != selectedIndex }.map { "tab-\(tabs[$0].identityKey)" })
    }
}
