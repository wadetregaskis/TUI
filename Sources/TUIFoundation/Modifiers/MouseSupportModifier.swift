//  🖥️ TUI — A Terminal UI framework for Swift
//  MouseSupportModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Mouse Support Modifier

/// A view modifier that overrides the scene-level ``MouseSupport``
/// configuration for the entirety of the current render pass.
///
/// Unlike ``Scene/mouseSupport(_:)`` which sets the *base*
/// configuration at app start, this modifier replaces that base
/// dynamically — the latest `.mouseSupport(...)` evaluated during a
/// render pass wins. Useful for temporarily disabling mouse capture
/// so the user can use their terminal's native text-selection
/// behaviour, or for boosting the configuration when a particular
/// view temporarily wants hover events.
///
/// ## Example
///
/// ```swift
/// @State var selectingText = false
///
/// var body: some View {
///     ContentView()
///         .mouseSupport(selectingText ? .disabled : .standard)
///         .onKeyEvent(.character("s"), modifiers: .command) {
///             selectingText.toggle()
///             return true
///         }
/// }
/// ```
nonisolated package struct MouseSupportModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// The mouse-support configuration to install.
    let support: MouseSupport

    @MainActor package var body: Never {
        fatalError("MouseSupportModifier renders via Renderable")
    }
}

// MARK: - Renderable

@MainActor extension MouseSupportModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Posting the override needs to happen *during* the render
        // pass so the AppRunner picks it up when computing the
        // effective configuration after rendering completes. Measure
        // passes are silent — they shouldn't alter terminal state.
        if !context.isMeasuring,
            let dispatcher = context.environment.mouseEventDispatcher
        {
            // Declare the registration to any value-memoizing ancestor, exactly
            // as `.statusBarItems` does. The override is cleared every render
            // pass (`MouseEventDispatcher.beginRenderPass()`), so a subtree
            // served from the cache never reinstalls it and the scene base
            // comes back — mouse capture returns and starts swallowing the
            // selection drags this modifier was yielding, while
            // `.mouseSupport(.disabled)` is still on screen. Nothing in the
            // buffer reveals it: this modifier adds no hit region and reads no
            // volatile value, which is exactly why its mouse siblings
            // (`onHover`, `onMouseEvent`, `.contextMenu`) are safe without it
            // and this one is not.
            context.environment.volatileReadTracker?.recordRenderSideEffect()
            dispatcher.setConfigOverride(support)
        }
        return TUIView.renderToBuffer(content, context: context)
    }
}

// MARK: - Layoutable

@MainActor extension MouseSupportModifier: Layoutable {
    /// Behaviour-only decorator — renders `content` unchanged, so it measures as
    /// `content` (the terminal-state side-effect above is render-only).
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - View Modifier

extension View {
    /// Overrides the scene-level ``MouseSupport`` configuration for
    /// this view subtree.
    ///
    /// Unlike the scene-level modifier of the same name, this view
    /// modifier applies *per render pass* — toggle the argument
    /// reactively to turn mouse capture on and off at runtime
    /// (e.g. to temporarily yield to the terminal's native text
    /// selection).
    ///
    /// The latest `.mouseSupport(...)` evaluated during a render pass
    /// takes effect (innermost wins). Per-frame feature requests
    /// from other modifiers (e.g. an `onHover` view wanting motion)
    /// are still unioned on top.
    ///
    /// - Parameter support: The desired mouse-support configuration.
    /// - Returns: A view that applies the configuration during render.
    nonisolated public func mouseSupport(_ support: MouseSupport) -> some View {
        MouseSupportModifier(content: self, support: support)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Groups: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension MouseSupportModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    package func rewrapping<V: View>(_ view: V) -> any View {
        MouseSupportModifier<V>(content: view, support: support)
    }

    package var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension MouseSupportModifier: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension MouseSupportModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension MouseSupportModifier: GridRowProviding where Content: GridRowProviding {}
