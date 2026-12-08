//  🖥️ TUI — A Terminal UI framework for Swift
//  ContentToolbar.swift
//
//  `.contentToolbar(for:content:)`: toolbar content a container's own view
//  keeps, whatever content it shows — the foot of a tab view's sidebar.
//
//  Here, below the tab view (TUITabs) that draws it and the toolbar content
//  (TUIChrome) that one of the two modifiers takes: each of those modules
//  sees this one, and neither sees the other.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

// MARK: - Content Toolbar Placement

/// The kind of content view whose toolbar ``View/contentToolbar(for:content:)-kus4``
/// populates — mirrors SwiftUI's `ContentToolbarPlacement`.
public struct ContentToolbarPlacement: Hashable, Sendable {
    /// The content views a content toolbar can be placed on.
    private enum Kind: Hashable, Sendable {
        case tabViewSidebar
    }

    private let kind: Kind

    /// The sidebar of a `.sidebarAdaptable` tab view: its toolbar is a row at
    /// the foot of the sidebar, under its tabs and its footer, above its
    /// bottom bar.
    ///
    /// SwiftUI's iPadOS spelling, which macOS marks unavailable; here, as for
    /// the other iOS placements TUI reads, it is the same sidebar on every
    /// platform, so ported iPad code keeps its sidebar toolbar.
    public static let tabViewSidebar = Self(kind: .tabViewSidebar)
}

// MARK: - Public Modifier

extension View {
    /// Populates the toolbar of the specified content view type with the views
    /// you provide — mirrors SwiftUI's `contentToolbar(for:content:)`.
    ///
    /// Toolbar content that stays the same whichever content the container
    /// shows. For ``ContentToolbarPlacement/tabViewSidebar``, a row of the
    /// views, one column apart, at the foot of a `.sidebarAdaptable` tab view's
    /// sidebar — under its tabs, whichever tab is selected:
    ///
    /// ```swift
    /// TabView {
    ///     Tab("Inbox", systemImage: "tray") { InboxView() }
    ///     Tab("Sent", systemImage: "paperplane") { SentView() }
    /// }
    /// .tabViewStyle(.sidebarAdaptable)
    /// .contentToolbar(for: .tabViewSidebar) {
    ///     Button("New Mailbox", systemImage: "plus") { addMailbox() }
    /// }
    /// ```
    ///
    /// Shown only by a `.sidebarAdaptable` tab view, as the sidebar's header
    /// and footer are; a tab view drawing a strip, or a compact size class's,
    /// has no sidebar to put it in. A sidebar tab view nested in one of the
    /// tabs draws it too, unless it has one of its own, as it draws the outer
    /// one's header and footer (SwiftUI's draws those; its content toolbar is
    /// not on macOS, where that was measured).
    ///
    /// - Parameters:
    ///   - placement: The content view whose toolbar to populate.
    ///   - content: The views of the toolbar.
    /// - Returns: A view whose tab view sidebar's toolbar holds `content`.
    nonisolated public func contentToolbar<Content: View>(
        for placement: ContentToolbarPlacement, @ViewBuilder content: () -> Content
    ) -> some View {
        contentToolbar(for: placement, drawing: AnyView(HStack(spacing: 1) { content() }))
    }

    /// Makes `toolbar` the content toolbar of `placement`'s content views:
    /// what both forms of ``contentToolbar(for:content:)`` — the views', and
    /// the toolbar content's (TUIChrome) — hand the tab view sidebar.
    nonisolated package func contentToolbar(for placement: ContentToolbarPlacement, drawing toolbar: AnyView) -> some View {
        _ContentToolbarModifier(content: self, toolbar: toolbar)
    }
}

// MARK: - Environment

/// Environment key for the toolbar a tab view's sidebar draws at its foot.
private struct TabViewSidebarToolbarKey: EnvironmentKey {
    // Computed: a stored view is not `Sendable`, and this is `nil`.
    static var defaultValue: AnyView? { nil }
}

extension EnvironmentValues {
    // Hunt H-91: left in place, it kept every memo in every tab's content from serving.
    /// The toolbar a `.sidebarAdaptable` tab view's sidebar draws at its foot
    /// (``View/contentToolbar(for:content:)``), or `nil` for none.
    ///
    /// Written straight into the environment, as the sidebar's header and
    /// footer are (TUITabs), rather than through an environment modifier: a
    /// view cannot be compared, and an incomparable value would turn every
    /// memo below the tab view off. Only the sidebar reads it, and it draws
    /// it every frame. A view cannot be compared by a stamp either, so the
    /// sidebar clears it for what it draws (TUITabs' `_TabSidebarLayout`):
    /// left in place, it kept every memo in every tab's content from serving.
    /// Between this modifier and the sidebar it stays, uncomparable,
    /// so no memo there serves a sidebar drawn with another toolbar. Below,
    /// the sidebar hands it on, under a key no stamp compares, to a sidebar
    /// tab view nested in a tab, which draws it where it has none of its own
    /// (TUITabs' `_InheritedTabViewSidebarAccessories`).
    package var tabViewSidebarToolbar: AnyView? {
        get { self[TabViewSidebarToolbarKey.self] }
        set { self[TabViewSidebarToolbarKey.self] = newValue }
    }
}

// MARK: - The Modifier

/// Sets the tab view sidebar's toolbar for `content`.
nonisolated struct _ContentToolbarModifier<Content: View>: View, Renderable, Layoutable {
    let content: Content
    let toolbar: AnyView

    @MainActor var body: Never { fatalError("_ContentToolbarModifier renders via Renderable") }

    @MainActor private func withToolbar(_ context: RenderContext) -> RenderContext {
        var context = context
        context.environment.tabViewSidebarToolbar = toolbar
        return context
    }

    @MainActor func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: withToolbar(context))
    }

    @MainActor func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: withToolbar(context))
    }
}
