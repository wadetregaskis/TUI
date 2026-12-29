//  🖥️ TUI — A Terminal UI framework for Swift
//  ToolbarItemHiddenModifier.swift
//
//  `.toolbarItemHidden(_:)`: one view of a toolbar item hidden, the rest of the
//  item drawn.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Public Modifier

extension View {
    /// Hides an individual view within a control group toolbar item — mirrors
    /// SwiftUI's `toolbarItemHidden(_:)`.
    ///
    /// Inside a toolbar item — a `ControlGroup`'s button, one of a
    /// ``ToolbarItemGroup``'s views — a hidden view takes no room and draws
    /// nothing, and the item's other views close up round it; its `@State` is
    /// kept for when it shows again. Anywhere else it changes nothing, as in
    /// SwiftUI, where the modifier speaks only to a toolbar.
    ///
    /// ```swift
    /// ToolbarItem(id: "share") {
    ///     ControlGroup {
    ///         ShareButton()
    ///         CollaborationButton()
    ///             .toolbarItemHidden(!inCollaboration)
    ///     }
    /// }
    /// ```
    ///
    /// - Parameter hidden: Whether the view in a control group toolbar item is
    ///   hidden.
    /// - Returns: The view, hidden within its toolbar item if `hidden`.
    nonisolated public func toolbarItemHidden(_ hidden: Bool = true) -> some View {
        _ToolbarItemHiddenModifier(content: self, isHidden: hidden)
    }
}

// MARK: - Where a View Is Drawn

extension EnvironmentValues {
    /// Environment key for whether a view is drawn as part of a toolbar item.
    private struct DrawsToolbarItemKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether this view is drawn as part of a toolbar item — in one of the
    /// window's bars or a presentation's rows (`_ToolbarEntryView`) — which is
    /// where `.toolbarItemHidden(_:)` hides it.
    var drawsToolbarItem: Bool {
        get { self[DrawsToolbarItemKey.self] }
        set { self[DrawsToolbarItemKey.self] = newValue }
    }
}

// MARK: - The Modifier

/// Draws `content`, or — hidden inside a toolbar item — nothing, keeping its
/// state.
nonisolated struct _ToolbarItemHiddenModifier<Content: View>: View, Renderable, Layoutable {
    let content: Content
    let isHidden: Bool

    @MainActor var body: Never { fatalError("_ToolbarItemHiddenModifier renders via Renderable") }

    /// Whether the view is hidden where it is drawn.
    @MainActor private func hides(in context: RenderContext) -> Bool {
        isHidden && context.environment.drawsToolbarItem
    }

    @MainActor func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard hides(in: context) else { return TUIView.renderToBuffer(content, context: context) }
        // Undrawn, so its state would be collected at the end of the pass:
        // kept, as a hidden bar keeps its items' (`retainUndrawnItems`). The
        // content renders at this modifier's own identity.
        if !context.isMeasuring, let storage = context.stateStorage {
            storage.markActive(context.identity)
            storage.retainSubtree(context.identity)
        }
        return FrameBuffer()
    }

    /// No room at all while hidden, so a stack closes up round it.
    @MainActor func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard hides(in: context) else { return measureChild(content, proposal: proposal, context: context) }
        return ViewSize(width: 0, height: 0)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Probe: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// Names its content so a z-index or a container value written inside it still
/// reaches the container around it. It also hands on the members of a group it
/// is written on, each inside a copy of it, as SwiftUI puts a modifier written
/// on a group round each member.
@MainActor extension _ToolbarItemHiddenModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _ToolbarItemHiddenModifier<V>(content: view, isHidden: isHidden)
    }

    var wrappedContent: Content { content }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _ToolbarItemHiddenModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _ToolbarItemHiddenModifier: GridRowProviding where Content: GridRowProviding {}
