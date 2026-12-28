//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitViewPaneCollapsed.swift
//
//  `splitViewPaneCollapsed(_:)`: lets a pane of a split view, or the view an
//  inspector is on, collapse when its divider is taken past its minimum.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

extension View {
    // TUI-only: SwiftUI's `HSplitView` and `VSplitView` collapse no pane
    // (measured, `Tools/SwiftUIProbes/Collapsing a split's pane by its divider
    // (SPLIT-COLLAPSE)/`), and AppKit's `NSSplitViewItem.canCollapse` and
    // `isCollapsed` have no SwiftUI spelling. Asked for by the owner for am,
    // 2026-12-28.
    /// Lets this pane of a split view collapse, and says whether it is
    /// collapsed.
    ///
    /// Write it on a pane of an ``HSplitView`` or a ``VSplitView``, or on the
    /// view an inspector is on. Without it, a divider stops at the pane's
    /// minimum. With it, a divider dragged on past the minimum, until less than
    /// half of it is left, collapses the pane: the pane beside it takes the
    /// room, and TUI writes `true` through `isCollapsed`.
    ///
    /// ```swift
    /// @State private var hidesList = false
    /// @State private var showsDetails = true
    ///
    /// var body: some View {
    ///     ProcessList()
    ///         .frame(minWidth: 24)
    ///         .splitViewPaneCollapsed($hidesList)
    ///         .inspector(isPresented: $showsDetails) {
    ///             ProcessDetails()
    ///                 .inspectorColumnWidth(min: 20, ideal: 50)
    ///         }
    /// }
    /// ```
    ///
    /// The divider stays where the pane went, with an arrow at its middle that
    /// points the way it opens. A click on the arrow, or Return or Space with
    /// the divider focused, brings the pane back at the size it had before it
    /// was collapsed. Dragging the divider back opens it too, in the same drag
    /// or a later one. From the keyboard, an arrow key, Home or End pressed
    /// again where the divider can go no further collapses the pane on that
    /// side, and the opposite key opens it.
    ///
    /// Set `isCollapsed` yourself to collapse the pane or bring it back, from a
    /// menu command, say. TUI doesn't keep it from one launch to the next;
    /// store it in `@SceneStorage` if you want that. The pane's size is kept,
    /// as any split view's sizes are (``View/splitViewRestoresSizes(_:)``).
    ///
    /// A collapsed pane isn't drawn and takes no focus. It keeps its state, so
    /// a list comes back scrolled where it was, but it disappears and appears:
    /// `onDisappear`, `onAppear` and `task` run as they do for a view that goes
    /// and returns. A split view never hides all its panes: while every pane it
    /// has is collapsed, it shows them all, so the view an inspector is on
    /// shows whenever the inspector doesn't.
    ///
    /// The inspector itself needs no modifier: its divider collapses it through
    /// `isPresented`, and `interactiveDismissDisabled()` on its content
    /// prevents that. In an inspector's content, and anywhere that isn't a pane
    /// of a split view, this modifier does nothing.
    ///
    /// A TUI addition: SwiftUI's `HSplitView` and `VSplitView` never collapse a
    /// pane.
    ///
    /// - Parameter isCollapsed: Whether the pane is collapsed; written as the
    ///   person collapses it and brings it back.
    /// - Returns: A view that, as a split view's pane, can collapse.
    nonisolated public func splitViewPaneCollapsed(_ isCollapsed: Binding<Bool>) -> some View {
        _SplitViewPaneCollapsedView(content: self, isCollapsed: isCollapsed)
    }
}

/// The wrapper ``View/splitViewPaneCollapsed(_:)`` produces. Renders and
/// measures as its content; carrying the binding is its whole job.
nonisolated struct _SplitViewPaneCollapsedView<Content: View>: View {
    let content: Content
    let isCollapsed: Binding<Bool>

    @MainActor var body: Never {
        fatalError("_SplitViewPaneCollapsedView renders via Renderable")
    }
}

/// A view that says whether the split's pane it is is collapsed.
@MainActor
protocol SplitPaneCollapsing {
    var isCollapsed: Binding<Bool> { get }
}

@MainActor extension _SplitViewPaneCollapsedView: SplitPaneCollapsing {}

@MainActor extension _SplitViewPaneCollapsedView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: context)
    }
}

@MainActor extension _SplitViewPaneCollapsedView: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _SplitViewPaneCollapsedView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _SplitViewPaneCollapsedView<V>(content: view, isCollapsed: isCollapsed)
    }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays, and a split finds the bounds of a frame inside it
/// (``SplitPaneBounds/of(_:along:)``) — see `DrawsContentUnchanged`.
@MainActor extension _SplitViewPaneCollapsedView: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _SplitViewPaneCollapsedView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _SplitViewPaneCollapsedView: GridRowProviding where Content: GridRowProviding {}
