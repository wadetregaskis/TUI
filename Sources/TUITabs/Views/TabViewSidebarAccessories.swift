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
import TUIFoundation
import TUIView

// H-91: incomparable accessories turned off the memos below.
/// The views a tab view's sidebar shows above and below its tabs.
///
/// Written straight into the environment by the modifiers that set them, as a
/// badge is, rather than through an environment modifier: a view cannot be
/// compared, and an incomparable value would turn every memo below the tab
/// view off. Only the sidebar reads them, and it draws them every frame, and
/// clears them for what it draws: incomparable, they still turned off the
/// memos of what they were left on, every tab's content. It hands them
/// on to a sidebar tab view nested in a tab under a key no stamp compares
/// (``_InheritedTabViewSidebarAccessories``).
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

extension EnvironmentValues {
    private struct TabViewSidebarAccessoriesKey: EnvironmentKey {
        static var defaultValue: _TabViewSidebarAccessories { _TabViewSidebarAccessories() }
    }

    /// The views a `.sidebarAdaptable` tab view's sidebar shows above and below
    /// its tabs.
    var tabViewSidebarAccessories: _TabViewSidebarAccessories {
        get { self[TabViewSidebarAccessoriesKey.self] }
        set { self[TabViewSidebarAccessoriesKey.self] = newValue }
    }
}

/// Sets one of the sidebar's accessory views for `content`; or, under the
/// sidebar, clears them and its toolbar; or, around it, takes those of the
/// sidebar tab view it is nested in.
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
    /// A sidebar tab view nested in one of the tabs draws it too, unless it
    /// has a header of its own, as SwiftUI's does; so do the footer, the
    /// bottom bar and the content toolbar, each on its own.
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

// MARK: - What a nested sidebar draws of an outer one's

// H-91. Probe: Tools/SwiftUIProbes/Nested sidebar tab views (H-91)/nested.out,
// cases 5 and 8.
/// What a sidebar tab view leaves its tabs' content of what its sidebar draws
/// around the tabs: the header, the footer, the bottom bar and the toolbar.
///
/// A sidebar tab view nested in a tab draws each of these it sets none of
/// itself, as SwiftUI's does, each on its own: with only the outer one's, both
/// sidebars draw them; with the inner one's header alone, the inner sidebar
/// draws that header and the outer one's footer and bottom bar. The toolbar, `.contentToolbar(for: .tabViewSidebar)`, is
/// unavailable on macOS and so unmeasured; it is carried as the three are.
///
/// Under a key no stamp compares, so the views, which nothing can compare,
/// leave every memo in the tabs' content comparable, and served. A
/// nested sidebar that draws one of them records a read no memo keys on
/// (``VolatileReadTracker/recordUnkeyedRead()``), so no memo around it keeps
/// what it drew with one, and none serves it drawn with another.
struct _InheritedTabViewSidebarAccessories {
    var header: AnyView?
    var footer: AnyView?
    var bottomBar: AnyView?
    var toolbar: AnyView?
}

extension EnvironmentValues {
    private struct InheritedTabViewSidebarAccessoriesKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
        static var defaultValue: _InheritedTabViewSidebarAccessories { _InheritedTabViewSidebarAccessories() }
    }

    /// What the sidebar tab view this is in the content of draws around its
    /// tabs, for a sidebar tab view nested here.
    var inheritedTabViewSidebarAccessories: _InheritedTabViewSidebarAccessories {
        get { self[InheritedTabViewSidebarAccessoriesKey.self] }
        set { self[InheritedTabViewSidebarAccessoriesKey.self] = newValue }
    }

    /// Takes, for a sidebar tab view here, each accessory and the toolbar it
    /// sets none of from the sidebar tab view it is nested in, recording the
    /// read where it takes one.
    mutating func inheritEnclosingSidebarAccessories() {
        let inherited = inheritedTabViewSidebarAccessories
        var accessories = tabViewSidebarAccessories
        var took = false
        if accessories.header == nil, let header = inherited.header {
            accessories.header = header
            took = true
        }
        if accessories.footer == nil, let footer = inherited.footer {
            accessories.footer = footer
            took = true
        }
        if accessories.bottomBar == nil, let bottomBar = inherited.bottomBar {
            accessories.bottomBar = bottomBar
            took = true
        }
        if tabViewSidebarToolbar == nil, let toolbar = inherited.toolbar {
            tabViewSidebarToolbar = toolbar
            took = true
        }
        guard took else { return }
        tabViewSidebarAccessories = accessories
        volatileReadTracker?.recordUnkeyedRead()
    }
}
