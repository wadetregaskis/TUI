//  🖥️ TUI — A Terminal UI framework for Swift
//  StatusBarSystemItemsModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - StatusBarSystemItemsModifier

/// A modifier that configures which system items are shown in the status bar.
///
/// System items are the built-in shortcuts like quit (`q`), theme (`t`),
/// and appearance (`a`). By default, only quit is shown.
///
/// # Example
///
/// ```swift
/// @main
/// struct MyApp: App {
///     var body: some Scene {
///         WindowGroup {
///             ContentView()
///                 .statusBarSystemItems(theme: true, appearance: true)
///         }
///     }
/// }
/// ```
nonisolated struct StatusBarSystemItemsModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// Whether to show the theme item (`t`).
    let showTheme: Bool

    /// Whether to show the appearance item (`a`).
    let showAppearance: Bool

    /// Whether the bar carries a Return entry when something claims the key.
    let showReturn: Bool

    /// Whether the bar carries an Escape entry when something claims the key.
    let showEscape: Bool

    /// The journal kind of its choice.
    static var kind: EffectJournal.Kind { EffectJournal.Kind("statusBarSystemItems") }

    @MainActor var body: Never {
        fatalError("StatusBarSystemItemsModifier renders via Renderable")
    }
}

// MARK: - Renderable

/// Draws its content unchanged, at its own identity, so a removal transition written
/// inside it plays — see `DrawsContentUnchanged`.
@MainActor extension StatusBarSystemItemsModifier: DrawsContentUnchanged {
    var wrappedContent: Content { content }

    /// It keeps its content's geometry: it only registers its items.
    static var _keepsContentGeometry: Bool { true }

    /// Its content is laid out in its own context.
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

@MainActor extension StatusBarSystemItemsModifier: Renderable {
    func renderToBuffer(context renderContext: RenderContext) -> FrameBuffer {
        guard let statusBar = renderContext.environment.statusBar else {
            return TUIView.renderToBuffer(content, context: renderContext)
        }
        let items = StatusBarState.SystemItems(
            theme: showTheme, appearance: showAppearance, returnKey: showReturn, escapeKey: showEscape)
        statusBar.adoptSystemItems(items)
        // Asked again by each frame that shows the view, one a memo serves
        // included, as `.statusBarItems` is.
        renderContext.environment.volatileReadTracker?.recordReplayableEffect()
        if let journal = renderContext.recordingEffectJournal {
            journal.append(
                EffectJournal.Entry(
                    kind: Self.kind, channelToken: renderContext.environment.keyChannelToken
                ) { replay in replay.environment.statusBar?.adoptSystemItems(items) })
        }

        return TUIView.renderToBuffer(content, context: renderContext)
    }
}

// MARK: - Layoutable

@MainActor extension StatusBarSystemItemsModifier: Layoutable {
    /// System status-bar items render on a separate bar, not inline, so this
    /// measures as `content` (and the toggle side-effects stay render-only).
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - View Extension

extension View {
    /// Configures which system items are shown in the status bar.
    ///
    /// System items are the built-in shortcuts:
    /// - **quit** (`q`): Always shown by default
    /// - **theme** (`t`): Cycles through available colour themes
    /// - **appearance** (`a`): Cycles through border appearances
    ///
    /// # Example
    ///
    /// ```swift
    /// ContentView()
    ///     .statusBarSystemItems(theme: true, appearance: true)
    /// ```
    ///
    /// The choice holds while the view is on screen: written on one page of an
    /// app, it goes with the page. Written on two views, one inside the other,
    /// the inner one's holds.
    ///
    /// To hide the status bar completely, combine this with no registered
    /// user items and set ``StatusBarState/showSystemItems`` to `false`. A
    /// status-bar tooltip still brings the bar back for as long as it shows.
    ///
    /// - Parameters:
    ///   - theme: Whether to show the theme switcher (`t theme`). Default is `false`.
    ///   - appearance: Whether to show the appearance switcher (`a appearance`). Default is `false`.
    ///   - returnKey: Whether the bar carries a Return entry while something
    ///     claims the key. Default is `true`.
    ///   - escapeKey: Whether the bar carries an Escape entry while something
    ///     claims the key. Default is `true`.
    /// - Returns: A view with the configured system items.
    ///
    /// Return and Escape are on by default because they are the two keys common
    /// enough, and special enough, to be worth a permanent place — and because
    /// what they do changes with the focus, so a bar that omits them is a bar
    /// that never says. They appear only while something has said what they do
    /// this frame; see ``StatusBarState/showEscapeItem``.
    ///
    /// Turning either off is a display decision and nothing more. The keys go on
    /// working exactly as they did.
    nonisolated public func statusBarSystemItems(
        theme: Bool = false,
        appearance: Bool = false,
        returnKey: Bool = true,
        escapeKey: Bool = true
    ) -> some View {
        StatusBarSystemItemsModifier(
            content: self,
            showTheme: theme,
            showAppearance: appearance,
            showReturn: returnKey,
            showEscape: escapeKey
        )
    }
}
