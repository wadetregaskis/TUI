//  🖥️ TUI — A Terminal UI framework for Swift
//  DisabledModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

// MARK: - isEnabled environment

// `@usableFromInline` since module split step A3.
/// Environment key for the cascading enabled state (SwiftUI's `\.isEnabled`).
///
/// `.disabled(true)` flips it to `false` for a whole subtree; controls combine
/// it with their own disabled state. It is **additive** — a descendant cannot
/// re-enable what an ancestor disabled.
///
/// `@usableFromInline`, so internal rather than `private`, with its default: the
/// `@inlinable` accessor reads it.
@usableFromInline
struct IsEnabledKey: EnvironmentKey {
    @usableFromInline static let defaultValue = true
}

extension EnvironmentValues {
    /// Whether interactive controls in this subtree are enabled. Set via
    /// ``View/disabled(_:)`` on a container; read by each control, which
    /// combines it with its own `disabled` state.
    @inlinable
    public var isEnabled: Bool {
        get { self[IsEnabledKey.self] }
        set { self[IsEnabledKey.self] = newValue }
    }
}

// MARK: - Disabled modifier

/// Disables every control in its content's subtree by ANDing `isEnabled` with
/// `!disabled` (a read-modify-write at render, so it composes additively — like
/// ``StyleCascadeModifier`` and ``EnvironmentModifier``).
nonisolated package struct DisabledModifier<Content: View>: View {
    public let content: Content
    public let disabled: Bool

    public init(content: Content, disabled: Bool) {
        self.content = content
        self.disabled = disabled
    }

    /// Not used during rendering — ``Renderable`` conformance takes priority.
    @MainActor public var body: some View { content }

    /// `context` with `isEnabled` ANDed with `!disabled` — `context` itself
    /// where that changes nothing, as `.disabled(false)` and `.disabled(true)`
    /// in a disabled subtree do: a write copies the whole environment, which
    /// the context shares with its parent's (`framedcolumns`: 0.7% of a
    /// frame, every list and toggle measured under one).
    @MainActor private func modifiedContext(_ context: RenderContext) -> RenderContext {
        let wasEnabled = context.environment.isEnabled
        let enabled = wasEnabled && !disabled
        guard enabled != wasEnabled else { return context }
        return context.withEnvironment(context.environment.setting(\.isEnabled, to: enabled))
    }
}

@MainActor extension DisabledModifier: Renderable {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: modifiedContext(context))
    }
}

@MainActor extension DisabledModifier: Layoutable {
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: modifiedContext(context))
    }
}

extension View {
    /// Disables (or re-enables) every interactive control in this view's subtree.
    ///
    /// Cascades through the environment and is additive — once a container is
    /// `.disabled(true)`, a descendant `.disabled(false)` does not re-enable it.
    /// A control's own `.disabled(_:)` combines with this.
    ///
    /// ```swift
    /// VStack {
    ///     Button("Save") { … }
    ///     Toggle("Wrap", isOn: $wrap)
    /// }
    /// .disabled(!isEditable)   // both controls disabled together
    /// ```
    nonisolated public func disabled(_ disabled: Bool = true) -> some View {
        DisabledModifier(content: self, disabled: disabled)
    }
}

// MARK: - Seeing Through the Wrapper

/// - Note: The flag is published into `\.isEnabled`, so distributing it to each
///   member is the same thing as applying it once around the pair — an
///   environment value reaches a subtree whether it was set one level up or
///   two.
@MainActor extension DisabledModifier: ContentRewrapping {
    public var wrappedContent: Content { content }

    /// Its content's context: the disabled state it publishes (``SingleContentWrapper/wrappedContentContext(_:)``).
    public func wrappedContentContext(_ context: RenderContext) -> RenderContext? { modifiedContext(context) }

    public func rewrapping<V: View>(_ view: V) -> any View {
        DisabledModifier<V>(content: view, disabled: disabled)
    }
}

/// A wrapper that disables the controls inside it, read by a view that takes a
/// control out from under its modifiers to draw it itself — an alert, whose
/// actions are drawn as the alert's buttons — and disables it there.
@MainActor
package protocol ContentDisabling {
    /// Whether the content is disabled: `false` for `.disabled(false)`, which
    /// cannot re-enable what a wrapper further out disabled.
    var disablesContent: Bool { get }
}

@MainActor extension DisabledModifier: ContentDisabling {
    package var disablesContent: Bool { disabled }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension DisabledModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension DisabledModifier: GridRowProviding where Content: GridRowProviding {}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension DisabledModifier: DrawsContentUnchanged {}
