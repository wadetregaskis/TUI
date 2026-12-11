//  🖥️ TUI — A Terminal UI framework for Swift
//  PresentationBackdropDimming.swift
//
//  `presentationBackdropDimming(_:)`: whether a modal sheet dims the page
//  behind it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Modifier

extension View {
    /// Controls whether a modal presentation dims the page behind it.
    ///
    /// TUI-specific: apply it to the sheet's **content**, alongside
    /// ``View/presentationBackground(_:)`` or ``View/presentationDetents(_:)``:
    ///
    /// ```swift
    /// .sheet(isPresented: $editingCurve) {
    ///     CurveEditor()
    ///         .presentationBackdropDimming(.hidden)
    /// }
    /// ```
    ///
    /// `.automatic` (the default) and `.visible` dim the backdrop beneath a
    /// sheet or modal so the dialog stands out. `.hidden` leaves the cells
    /// behind the sheet undimmed — useful for colour, tone or image editors
    /// where the reader inspects live changes on the page beneath — while
    /// keeping the backdrop inert to keyboard and pointer input. Full-screen
    /// covers, popovers and live sheets with active background interaction
    /// already leave the page undimmed.
    ///
    /// - Parameter visibility: The preferred visibility of backdrop dimming.
    nonisolated public func presentationBackdropDimming(_ visibility: Visibility) -> some View {
        _PresentationBackdropDimmingView(content: self, backdropDimmingVisibility: visibility)
    }
}

// MARK: - The trait

/// Content that has said whether its sheet dims the backdrop beneath it.
@MainActor
protocol PresentationBackdropDimmingProviding {
    /// The visibility the content asked for.
    var backdropDimmingVisibility: Visibility { get }
}

/// The wrapper ``View/presentationBackdropDimming(_:)`` produces. Renders and
/// measures as its content; carrying the visibility is its whole job.
nonisolated struct _PresentationBackdropDimmingView<Content: View>: View, PresentationBackdropDimmingProviding {
    let content: Content
    let backdropDimmingVisibility: Visibility

    @MainActor var body: Never {
        fatalError("_PresentationBackdropDimmingView renders via Renderable")
    }
}

@MainActor extension _PresentationBackdropDimmingView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: context)
    }
}

@MainActor extension _PresentationBackdropDimmingView: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

@MainActor extension _PresentationBackdropDimmingView: PresentationTraitWrapper {
    var presentationTraitContent: any View { content }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it, and hands on the
/// members of a group it is written on, each inside a copy of it.
@MainActor extension _PresentationBackdropDimmingView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _PresentationBackdropDimmingView<V>(content: view, backdropDimmingVisibility: backdropDimmingVisibility)
    }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _PresentationBackdropDimmingView: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _PresentationBackdropDimmingView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _PresentationBackdropDimmingView: GridRowProviding where Content: GridRowProviding {}
