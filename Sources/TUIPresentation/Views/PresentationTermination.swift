//  🖥️ TUI — A Terminal UI framework for Swift
//  PresentationTermination.swift
//
//  `presentationPreventsAppTermination(_:)` and
//  `dialogPreventsAppTermination(_:)`: a presentation that stops the quit key
//  while it is on screen.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Modifiers

extension View {
    /// Whether a presentation prevents the app from being quit. Mirrors
    /// SwiftUI's `presentationPreventsAppTermination(_:)`.
    ///
    /// Apply it to the presented **content** — a sheet's, a cover's or a
    /// popover's — as with ``View/interactiveDismissDisabled(_:)``:
    ///
    /// ```swift
    /// .sheet(isPresented: $editing) {
    ///     Editor()
    ///         .presentationPreventsAppTermination(true)
    /// }
    /// ```
    ///
    /// SwiftUI's quit is the app menu's Quit item; a terminal app's is its quit
    /// key (Control-Q, unless the scene moves it with `quitShortcut(_:)`). While a
    /// presentation that prevents termination is on screen the key does
    /// nothing and the status bar stops offering it.
    /// ⌃\\ asks over it, and quits at a second press, and a signal is not stopped:
    /// `kill` still ends the app, as a force quit does on macOS.
    ///
    /// `nil` asks for the automatic behaviour, which here is not to prevent
    /// it: in a terminal the quit key is a presentation's escape hatch, offered
    /// on its status bar. (SwiftUI's automatic rule reads the sheet's toolbar,
    /// which a terminal has none of.) Of several statements, a non-`nil` one
    /// overrides `nil`, and `true` takes precedence over `false`.
    ///
    /// - Parameter prevents: Whether the presentation prevents quitting, or
    ///   `nil` for the automatic behaviour.
    nonisolated public func presentationPreventsAppTermination(_ prevents: Bool?) -> some View {
        _AppTerminationView(content: self, preventsAppTermination: prevents)
    }

    /// Whether the alerts and confirmation dialogs presented in this view
    /// prevent the app from being quit. Mirrors SwiftUI's
    /// `dialogPreventsAppTermination(_:)`.
    ///
    /// Apply it after the `alert` or `confirmationDialog`, as SwiftUI's
    /// examples do. While such a dialog is up the quit key does nothing and
    /// the status bar stops offering it; ⌃\\ and a signal still end the app. See
    /// ``View/presentationPreventsAppTermination(_:)``.
    ///
    /// `nil` asks for the automatic behaviour, which is macOS's rule: the
    /// dialog prevents quitting unless it has a single button whose role is
    /// not ``ButtonRole/destructive``, its ``View/dialogSeverity(_:)`` is not
    /// critical, and it holds no text field. Counted over the actions passed,
    /// as SwiftUI counts them; no actions at all is the one standard OK button
    /// a dialog then shows. (A TUI dialog draws only buttons, so the text
    /// field clause never applies.) So a one-button notice leaves the quit key
    /// working, and a question — OK and Cancel, a destructive action, an
    /// error — holds it until it is answered.
    ///
    /// - Parameter prevents: Whether the dialogs prevent quitting, or `nil`
    ///   for the automatic behaviour.
    nonisolated public func dialogPreventsAppTermination(_ prevents: Bool?) -> some View {
        environment(\.dialogPreventsAppTermination, prevents)
    }
}

/// The wrapper ``View/presentationPreventsAppTermination(_:)`` produces.
/// Renders and measures as its content; carrying the flag is its whole job.
nonisolated struct _AppTerminationView<Content: View>: View, AppTerminationPreventing {
    let content: Content
    let preventsAppTermination: Bool?

    @MainActor var body: Never {
        fatalError("_AppTerminationView renders via Renderable")
    }
}

@MainActor extension _AppTerminationView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: context)
    }
}

@MainActor extension _AppTerminationView: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

@MainActor extension _AppTerminationView: PresentationTraitWrapper {
    var presentationTraitContent: any View { content }
}

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _AppTerminationView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _AppTerminationView<V>(content: view, preventsAppTermination: preventsAppTermination)
    }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _AppTerminationView: DrawsContentUnchanged {}

// MARK: - The dialogs' rule

@MainActor extension AlertPresentationModifier {
    // Decisions B36: macOS's automatic rule.
    /// Whether a dialog with `buttons` stops the quit key: as stated, or by
    /// macOS's automatic rule where `stated` is `nil` — unless
    /// it has a single button that is not destructive, is not critical, and
    /// holds no text field (a TUI dialog holds none). No buttons is the one
    /// standard OK button SwiftUI shows then.
    static func preventsTermination(stated: Bool?, buttons: [AlertAction], isCritical: Bool) -> Bool {
        if let stated { return stated }
        let isOneHarmlessButton = buttons.count <= 1 && buttons.first?.role != .destructive
        return !isOneHarmlessButton || isCritical
    }
}

// MARK: - The dialogs' environment value

extension EnvironmentValues {
    private struct DialogPreventsAppTerminationKey: EnvironmentKey {
        static let defaultValue: Bool? = nil
    }

    /// Whether the dialogs presented in this environment prevent quitting —
    /// set by ``View/dialogPreventsAppTermination(_:)``.
    var dialogPreventsAppTermination: Bool? {
        get { self[DialogPreventsAppTerminationKey.self] }
        set { self[DialogPreventsAppTerminationKey.self] = newValue }
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _AppTerminationView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _AppTerminationView: GridRowProviding where Content: GridRowProviding {}
