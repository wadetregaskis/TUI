//  🖥️ TUI — A Terminal UI framework for Swift
//  InteractiveDismissDisabled.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// The wrapper ``View/interactiveDismissDisabled(_:)`` produces. Renders and
/// measures as its content; carrying the flag is its whole job.
nonisolated struct _InteractiveDismissView<Content: View>: View, InteractiveDismissDisabling {
    let content: Content
    let interactiveDismissIsDisabled: Bool

    @MainActor var body: Never {
        fatalError("_InteractiveDismissView renders via Renderable")
    }
}

@MainActor extension _InteractiveDismissView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Tells the presentation it is in, wherever in the content this is:
        // the presenter reads the outermost trait chain before the content
        // draws, and this flag, when Escape or a click arrives, for the rest.
        // A per-frame registration — the gate is cleared before every render
        // of the content — so a served subtree would stop forbidding.
        if interactiveDismissIsDisabled, !context.isMeasuring, let gate = context.environment.dismissalGate {
            context.environment.volatileReadTracker?.recordRenderSideEffect()
            gate.interactiveDismissIsDisabled = true
        }
        return TUIView.renderToBuffer(content, context: context)
    }
}

@MainActor extension _InteractiveDismissView: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

@MainActor extension _InteractiveDismissView: PresentationTraitWrapper {
    var presentationTraitContent: any View { content }
}

extension View {
    /// Conditionally prevents a presentation from being dismissed by hand.
    ///
    /// Mirrors SwiftUI's `interactiveDismissDisabled(_:)`. Apply it to the
    /// presented **content**:
    ///
    /// ```swift
    /// .sheet(isPresented: $editing) {
    ///     Editor()
    ///         .interactiveDismissDisabled(hasUnsavedChanges)
    /// }
    /// ```
    ///
    /// SwiftUI's gesture is a downward swipe; a terminal's are **Escape** and a
    /// click outside, so those are what this suppresses. Everything else still
    /// closes the presentation: a `Done` button flipping the binding,
    /// `@Environment(\.dismiss)`, or the app setting it to `false` — which is
    /// the point of the modifier, not a gap in it. It is how a sheet insists on
    /// an answer rather than letting the reader wander off.
    ///
    /// Escape still belongs to the sheet. It presses the content's cancel
    /// button, where it has one (`.keyboardShortcut(.cancelAction)`), as it
    /// would on a Mac — that is an answer — and otherwise does nothing. It never
    /// reaches what the app bound Escape to behind the sheet, such as an
    /// app-wide "⎋ back".
    ///
    /// A dismissal-disabled popover still swallows the click that lands outside
    /// it. Letting that click through to the page would be the opposite of what
    /// was asked for: the presentation stays up and something behind it acts.
    ///
    /// It holds from anywhere inside the presented content — in a view of the
    /// app's own, under other modifiers — as SwiftUI's does.
    ///
    /// Alerts and confirmation dialogs are unaffected. Escape there does not
    /// dismiss anything — it CHOOSES the `.cancel`-role button, which is an
    /// answer, and an answer is not something this modifier takes away.
    ///
    /// - Parameter isDisabled: Whether to prevent interactive dismissal.
    ///   Default `true`.
    nonisolated public func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View {
        _InteractiveDismissView(content: self, interactiveDismissIsDisabled: isDisabled)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _InteractiveDismissView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _InteractiveDismissView<V>(content: view, interactiveDismissIsDisabled: interactiveDismissIsDisabled)
    }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _InteractiveDismissView: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _InteractiveDismissView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _InteractiveDismissView: GridRowProviding where Content: GridRowProviding {}
