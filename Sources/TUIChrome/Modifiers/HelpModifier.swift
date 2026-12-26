//  🖥️ TUI — A Terminal UI framework for Swift
//  HelpModifier.swift
//
//  `help(_:)` — SwiftUI's tooltip, on a surface with no pointer to depend on.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Help Modifier

/// Attaches help text to a view: SwiftUI's `help(_:)`.
///
/// The modifier does two separable things, because a terminal has two ways to
/// point at a view and neither covers the other:
///
/// - **Hover.** It establishes a hit region and publishes the text to
///   ``TooltipState`` on `.entered` / `.exited`, exactly as `.onHover` does —
///   which is also why `help(_:)` makes a plain `Text` hit-testable where it was
///   not. The tooltip appears once the pointer has rested for
///   ``EnvironmentValues/tooltipDelay``, and the delay needs a clock the
///   demand-driven run loop does not otherwise have, so the modifier schedules a
///   one-shot wake at the deadline.
/// - **Focus.** It writes `EnvironmentValues.helpText` for its content, and the
///   focused control claims it from there. Revealed by the help key rather than
///   automatically — see `TooltipState.keyboardRevealed`.
nonisolated package struct HelpModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// The help text, with the key it was read from where it was: read again
    /// where a subtree's `\.locale` names another language.
    let text: _LocalizedPlainText

    @MainActor package var body: Never {
        fatalError("HelpModifier renders via Renderable")
    }

    @MainActor
    private func resolvedText(in context: RenderContext) -> String {
        text.resolved(in: context)
    }
}

// MARK: - Renderable

@MainActor extension HelpModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let text = resolvedText(in: context)
        let owner = "\(context.identity.path)#\(context.environmentApplicationDepth)"
        var childContext = context
        childContext.environmentApplicationDepth += 1
        childContext.environment.helpText = text
        childContext.environment.helpOwner = owner
        // Inside a focused `.focusable()` view, this is the view's help for the
        // help key as well (`EnvironmentValues.focusStopHelp`). Before the
        // content draws, so a help nested inside this one writes over it and
        // the innermost wins, as under the pointer. A render side effect: a
        // memo between here and the stop must not serve a frame that would
        // not write it again.
        let gathering = context.isMeasuring ? nil : context.environment.focusStopHelp
        let gatheredBefore = gathering.map { (text: $0.text, owner: $0.owner) }
        if let gathering {
            gathering.text = text
            gathering.owner = owner
            context.environment.volatileReadTracker?.recordRenderSideEffect()
        }
        var buffer = TUIView.renderToBuffer(content, context: childContext)

        // Help on a view nothing can point at, a hidden one above all, is no
        // tooltip by any route, as SwiftUI's hidden view has none, in either
        // order of `.hidden()` and `.help(_:)` (measured,
        // `Tools/SwiftUIProbes/What a hidden view keeps (Q-B)/`). So it is not
        // a focused `.focusable()` view's help after all, and nothing inside a
        // hidden view holds the focus to claim it either.
        if buffer.keepsNoInteractionCell {
            if let gathering, let gatheredBefore {
                gathering.text = gatheredBefore.text
                gathering.owner = gatheredBefore.owner
            }
            return buffer
        }

        // The pointer's half, and the popover for either half: shared with a
        // table's column titles (`HelpRegion`).
        HelpRegion.attach(text, owner: owner, to: &buffer, context: context)
        return buffer
    }
}

// MARK: - Layoutable

@MainActor extension HelpModifier: Layoutable {
    /// Forwards measurement to the content — help text changes no layout. The
    /// child is measured with `helpText` set, so a control that reads it while
    /// measuring sees the same value it will render with.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let text = resolvedText(in: context)
        let owner = "\(context.identity.path)#\(context.environmentApplicationDepth)"
        var childContext = context
        childContext.environmentApplicationDepth += 1
        childContext.environment.helpText = text
        childContext.environment.helpOwner = owner
        return measureChild(content, proposal: proposal, context: childContext)
    }
}

// MARK: - View Extension

extension View {
    /// Adds help text to this view, shown as a tooltip.
    ///
    /// The text appears when the pointer rests on the view for
    /// `View.tooltipDelay(_:)`, or when the view holds the keyboard focus and
    /// the reader presses the help key (`?` by default). It is presented either
    /// as a row in the status bar or as a popover attached to the control — the
    /// app's choice, through `View.tooltipStyle(_:)`.
    ///
    /// `View.tooltips(_:)` chooses when: ``TooltipTrigger/onFocus`` drops the
    /// help key requirement, so moving the focus through a page explains it.
    ///
    /// The view holding the focus is the control the help is written on or
    /// around, or a ``View/focusable(_:)`` view it is written inside or
    /// outside: `Canvas { … }.help("…").focusable()` shows its help for the
    /// help key as `.focusable().help("…")` does. Of a help on each side, the
    /// inner one shows, as under the pointer.
    ///
    /// ```swift
    /// Button("Rebuild") { rebuild() }
    ///     .help("Rebuild the index from scratch")
    /// ```
    ///
    /// > Note: `help(_:)` gives the view a hit region so the pointer can be
    /// > known to be over it. On a view that had none — a plain `Text` — that is
    /// > a small behavioural change to whatever sits underneath.
    ///
    /// Empty text is no help, so a view can have some only at times.
    ///
    /// - Parameter textKey: The key for the help text.
    nonisolated public func help(_ textKey: LocalizedStringKey) -> some View {
        HelpModifier(content: self, text: _LocalizedPlainText(textKey))
    }

    /// Adds help text to this view, displayed as written.
    ///
    /// Generic over `StringProtocol` AND disfavoured, both as SwiftUI declares
    /// it (`@_disfavoredOverload … help<S>(_ text: S) where S : StringProtocol`
    /// in the macOS SDK's interface): together they are what keeps a *literal*
    /// binding to the key overload above, so `.help("…")` is looked up as
    /// `Text("…")` is — see ``LocalizedStringKey``. Without the attribute the
    /// literal went to this overload and was shown as written, key and all.
    ///
    /// - Parameter text: The help text.
    @_disfavoredOverload
    nonisolated public func help<S: StringProtocol>(_ text: S) -> some View {
        HelpModifier(content: self, text: _LocalizedPlainText(String(text)))
    }

    /// Adds help text to this view, from a `Text`.
    ///
    /// SwiftUI's third overload. Only the string is used: a tooltip is drawn in
    /// the chrome's own styling in both presentations, so a `Text`'s colour or
    /// weight has nowhere to land.
    ///
    /// - Parameter text: The help text.
    nonisolated public func help(_ text: Text) -> some View {
        HelpModifier(content: self, text: _LocalizedPlainText(text.content, source: text.localization))
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. Read-only: it does
/// NOT conform to ``ContentRewrapping``, so nothing about it is distributed to
/// the members of multi-view content.
@MainActor extension HelpModifier: SingleContentWrapper {
    /// Its content's geometry is its own — its help text is published to its content, drawn as it is — so a guide
    /// inside it passes unmoved (``SingleContentWrapper/_keepsContentGeometry``).
    package static var _keepsContentGeometry: Bool { true }

    package var wrappedContent: Content { content }

    /// Its content's context: the help text it publishes (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? {
        let text = resolvedText(in: context)
        let owner = "\(context.identity.path)#\(context.environmentApplicationDepth)"
        var childContext = context
        childContext.environmentApplicationDepth += 1
        childContext.environment.helpText = text
        childContext.environment.helpOwner = owner
        return childContext
    }
}

/// Help on several views is each one's, as SwiftUI's modifier on a `Group`
/// reaches each member: hovering either member of `Group { a; b }.help("…")`
/// shows it, and an `HStack` lays the members side by side.
@MainActor extension HelpModifier: ContentRewrapping {
    package func rewrapping<V: View>(_ view: V) -> any View {
        HelpModifier<V>(content: view, text: text)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension HelpModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Help written on a form row is the help of the row the form lays out, which
/// keeps its place: SwiftUI's form keeps a row with help in it (measured).
@MainActor extension HelpModifier: FormRowRewrapping {
    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        HelpModifier<V>(content: row, text: text)
    }
}
