//  🖥️ TUI — A Terminal UI framework for Swift
//  HitTestingModifier.swift
//
//  Taking the MOUSE away from a view without taking its space or its drawing:
//  `allowsHitTesting(false)` leaves the view exactly as it looked and lets
//  clicks fall through to whatever is beneath.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - allowsHitTesting()

extension View {
    // Owner ruling O-10 (a), 2026-11-21: a view drawn over a control takes its clicks.
    /// Controls whether this view can be the target of mouse input.
    ///
    /// Mirrors SwiftUI's `allowsHitTesting(_:)`. With `false` the view still
    /// draws and still occupies its space; clicks, drags and wheel events pass
    /// through it to whatever is beneath. A view drawn over a control takes
    /// the control's clicks where it draws, as in SwiftUI, and this is how to
    /// let them through.
    ///
    /// ```swift
    /// // A decorative overlay that must not swallow clicks.
    /// content.overlay(watermark.allowsHitTesting(false))
    /// ```
    ///
    /// This is not ``View/disabled(_:)``. A disabled control looks disabled and
    /// leaves the focus ring; a non-hit-testable one looks entirely normal and
    /// stays reachable by keyboard. Reach for this when the view is *decoration*
    /// that happens to sit over something interactive — not when an action is
    /// unavailable.
    ///
    /// - Parameter enabled: Whether the view may be hit. Default `true`.
    /// - Returns: A view whose hit regions are kept or dropped.
    nonisolated public func allowsHitTesting(_ enabled: Bool) -> some View {
        _HitTestingView(content: self, enabled: enabled)
    }
}

/// Drops the hit regions of `content` when disabled.
///
/// - Important: Framework infrastructure, created by
///   ``View/allowsHitTesting(_:)``.
nonisolated private struct _HitTestingView<Content: View>: View, Renderable, Layoutable {
    let content: Content
    let enabled: Bool

    @MainActor var body: Never { fatalError("_HitTestingView renders via Renderable") }

    @MainActor func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }

    @MainActor func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var drawn = TUIView.renderToBuffer(content, context: context)
        guard !enabled else { return drawn }
        drawn.removeSubtreeHitTargets()
        // Nor do its cells take a click from a control they are drawn over:
        // a layer is hit where it draws, so a decoration over a button would
        // take the button's clicks (`FrameBuffer.clickShielding(under:at:)`)
        // but for this passage, which says nothing drawn here is hit.
        if drawn.width > 0, drawn.height > 0, !context.isMeasuring {
            drawn.hitTestRegions.removeAll(where: \.isClickPassage)
            drawn.hitTestRegions.append(.clickPassage(x: 0, y: 0, width: drawn.width, height: drawn.height))
        }
        return drawn
    }
}

// MARK: - Seeing Through the Wrapper

/// - Note: Dropping each member's hit regions is dropping the pair's; there are
///   no regions belonging to the group itself.
@MainActor extension _HitTestingView: ContentRewrapping {
    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }

    func rewrapping<V: View>(_ view: V) -> any View {
        _HitTestingView<V>(content: view, enabled: enabled)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension _HitTestingView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension _HitTestingView: GridRowProviding where Content: GridRowProviding {}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _HitTestingView: DrawsContentUnchanged {}
