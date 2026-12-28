//  🖥️ TUI — A Terminal UI framework for Swift
//  StatusBarSystemItemsModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - StatusBarSystemItemsModifier

/// A modifier that configures which system items are shown in the status bar.
///
/// System items are the built-in shortcuts like quit (`⌃Q`), theme (`t`),
/// and appearance (`a`).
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

    /// The items asked for.
    let items: StatusBarState.SystemItems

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
        let items = items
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
    /// Configures which of TUI's own items the status bar shows.
    ///
    /// They are:
    /// - **theme** (`t`): Goes to the next colour palette. Off by default.
    /// - **appearance** (`a`): Goes to the next border appearance. Off by
    ///   default.
    /// - **Return** and **Escape**: What the key would do now, while something
    ///   has said.
    /// - **quit** (`⌃Q`): Quits.
    /// - **undo** and **redo**: Each while there is a step for it.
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
    /// The theme and appearance items bring their keys with them: `t` and `a` are
    /// ordinary keys until the item is shown. Leaving out any of the others
    /// changes only what is drawn. The keys go on working exactly as they did.
    ///
    /// To hide the status bar altogether, turn off all that are on, on a view
    /// that registers no items of its own:
    ///
    /// ```swift
    /// ContentView()
    ///     .statusBarSystemItems(returnKey: false, escapeKey: false, quit: false, undo: false)
    /// ```
    ///
    /// The bar still comes back for a tooltip shown in it, and to name a key
    /// that is the only way on: F7 while the focused view keeps Tab for itself,
    /// and F6 while a notification with buttons is up.
    ///
    /// - Parameters:
    ///   - theme: Whether to show the theme item, and give it `t`. Default is `false`.
    ///   - appearance: Whether to show the appearance item, and give it `a`.
    ///     Default is `false`.
    ///   - returnKey: Whether the bar carries a Return entry while something
    ///     claims the key. Default is `true`.
    ///   - escapeKey: Whether the bar carries an Escape entry while something
    ///     claims the key. Default is `true`.
    ///   - quit: Whether the bar shows the quit key. Default is `true`.
    ///   - undo: Whether the bar shows undo and redo, each while there is a step
    ///     for it. Default is `true`.
    /// - Returns: A view with the configured system items.
    nonisolated public func statusBarSystemItems(
        theme: Bool = false,
        appearance: Bool = false,
        returnKey: Bool = true,
        escapeKey: Bool = true,
        quit: Bool = true,
        undo: Bool = true
    ) -> some View {
        StatusBarSystemItemsModifier(
            content: self,
            items: StatusBarState.SystemItems(
                theme: theme, appearance: appearance, returnKey: returnKey, escapeKey: escapeKey, quit: quit,
                undo: undo))
    }
}
