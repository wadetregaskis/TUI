//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewSidebarAccessories.swift
//
//  The views a `.sidebarAdaptable` tab view's sidebar shows above and below
//  its tabs, and the modifiers that set them. Split from TabViewSidebar.swift,
//  which keeps the sidebar that draws them.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// The views a tab view's sidebar shows above and below its tabs.
///
/// Written straight into the environment by the modifiers that set them, as a
/// badge is, rather than through an environment modifier: a view cannot be
/// compared, and an incomparable value would turn every memo below the tab
/// view off. Only the sidebar reads them, and it draws them every frame, and
/// clears them for what it draws: incomparable, they still turned off the
/// memos of what they were left on, every tab's content (H-91).
///
/// The sidebar's toolbar, `.contentToolbar(for: .tabViewSidebar)`, is
/// carried the same way, in TUIFoundation (`tabViewSidebarToolbar`).
struct _TabViewSidebarAccessories: _EnvironmentRenderComparing {
    var header: AnyView?
    var footer: AnyView?
    var bottomBar: AnyView?

    /// None: comparable, as an empty set is, which is what the sidebar leaves
    /// below it. Any view: not, since a view cannot be compared, so no memo
    /// between the modifier and the sidebar serves a sidebar drawn with
    /// another.
    var renderProjection: (any Equatable)? {
        header == nil && footer == nil && bottomBar == nil ? true : nil
    }
}

private struct TabViewSidebarAccessoriesKey: EnvironmentKey {
    static var defaultValue: _TabViewSidebarAccessories { _TabViewSidebarAccessories() }
}

extension EnvironmentValues {
    /// The views a `.sidebarAdaptable` tab view's sidebar shows above and below
    /// its tabs.
    var tabViewSidebarAccessories: _TabViewSidebarAccessories {
        get { self[TabViewSidebarAccessoriesKey.self] }
        set { self[TabViewSidebarAccessoriesKey.self] = newValue }
    }
}

/// Sets one of the sidebar's accessory views for `content`, or, under the
/// sidebar, clears them and its toolbar.
nonisolated struct _TabViewSidebarAccessoryModifier<Content: View>: View, Renderable, Layoutable {
    let content: Content
    let apply: (inout EnvironmentValues) -> Void

    @MainActor var body: Never { fatalError("_TabViewSidebarAccessoryModifier renders via Renderable") }

    @MainActor private func accessorized(_ context: RenderContext) -> RenderContext {
        var context = context
        apply(&context.environment)
        return context
    }

    @MainActor func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: accessorized(context))
    }

    @MainActor func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: accessorized(context))
    }
}

extension View {
    /// Adds a custom header to the sidebar of a tab view: above the tabs.
    ///
    /// Shown only by a `.sidebarAdaptable` tab view, as in SwiftUI: the
    /// sidebar list's first row, which scrolls with the tabs. The cursor steps
    /// over it, as over a section's header, and a control in it is a Tab stop.
    ///
    /// - Parameter content: The header.
    nonisolated public func tabViewSidebarHeader<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let header = AnyView(content())
        return _TabViewSidebarAccessoryModifier(content: self) { $0.tabViewSidebarAccessories.header = header }
    }

    /// Adds a custom footer to the sidebar of a tab view: below the tabs.
    ///
    /// Shown only by a `.sidebarAdaptable` tab view, as in SwiftUI: the
    /// sidebar list's last row, which scrolls with the tabs. The cursor steps
    /// over it, as over a section's header, and a control in it is a Tab stop.
    /// ``View/tabViewSidebarBottomBar(content:)`` is the one that stays put.
    ///
    /// - Parameter content: The footer.
    nonisolated public func tabViewSidebarFooter<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let footer = AnyView(content())
        return _TabViewSidebarAccessoryModifier(content: self) { $0.tabViewSidebarAccessories.footer = footer }
    }

    /// Adds a custom bottom bar to the sidebar of a tab view, pinned at its
    /// bottom below the footer.
    ///
    /// Shown only by a `.sidebarAdaptable` tab view, as in SwiftUI. It stays
    /// put below the sidebar list while the tabs, the header and the footer
    /// scroll.
    ///
    /// - Parameter content: The bottom bar.
    nonisolated public func tabViewSidebarBottomBar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let bottomBar = AnyView(content())
        return _TabViewSidebarAccessoryModifier(content: self) { $0.tabViewSidebarAccessories.bottomBar = bottomBar }
    }
}
