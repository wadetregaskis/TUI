//  🖥️ TUI — A Terminal UI framework for Swift
//  DisabledModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

// MARK: - isEnabled environment

extension EnvironmentValues {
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
    package let content: Content
    package let disabled: Bool

    package init(content: Content, disabled: Bool) {
        self.content = content
        self.disabled = disabled
    }

    /// Not used during rendering — ``Renderable`` conformance takes priority.
    @MainActor package var body: some View { content }

    /// `context` with `isEnabled` ANDed with `!disabled` — `context` itself
    /// where that changes nothing, as `.disabled(false)` and `.disabled(true)`
    /// in a disabled subtree do: a write copies the whole environment, which
    /// the context shares with its parent's (`framedcolumns`: 0.7% of a
    /// frame, every list and toggle measured under one).
    @MainActor private func modifiedContext(_ context: RenderContext) -> RenderContext {
        let wasEnabled = context.environment.isEnabled
        let enabled = wasEnabled && !disabled
        guard enabled != wasEnabled else { return context }
        return context.withDerivedEnvironment(context.environment.setting(\.isEnabled, to: enabled))
    }
}

@MainActor extension DisabledModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let modified = modifiedContext(context)
        var buffer = TUIView.renderToBuffer(content, context: modified)
        // Where this disables what was enabled, it says so at the corners of
        // what it draws, for a modifier round it that is not itself disabled
        // but whose content is, whether in its own body or not: an app's
        // `.contextMenu`, which makes no focus stop of a disabled view
        // (`FrameBuffer.isDisabledWhole`). Only inside one, the one reader:
        // elsewhere what a disabled view draws is as it was.
        if context.environment.hasAppContextMenu, context.environment.isEnabled, !modified.environment.isEnabled,
            buffer.width > 0, buffer.height > 0
        {
            buffer.hitTestRegions.insert(
                contentsOf: HitTestRegion.disabledFrameMarkers(width: buffer.width, height: buffer.height), at: 0)
        }
        return buffer
    }
}

@MainActor extension DisabledModifier: Layoutable {
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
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
    package var wrappedContent: Content { content }

    /// Its content's context: the disabled state it publishes (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { modifiedContext(context) }

    package func rewrapping<V: View>(_ view: V) -> any View {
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

// MARK: - What a Disabled View Says of Itself

extension HitTestRegion.HandlerID {
    /// The marker `.disabled(true)` puts at the top-left of what it disables,
    /// where its content was enabled, paired with ``disabledFrameEnd`` one cell
    /// past the bottom-right (``FrameBuffer/isDisabledWhole``).
    ///
    /// Fixed rather than minted, as a content shape's corners are
    /// (``contentShapeFrameStart``), so a buffer served from a memo needs
    /// nothing filed again. In the geometry bit's range, below the focus
    /// frames', which the marker mint, counting up from the bit, never reaches.
    package static let disabledFrameStart = Self(geometryMarkerBit | 0x3FFF_FFFF_FFFF_FFF2)

    /// The marker one cell past the bottom-right of what `.disabled(true)`
    /// disables.
    package static let disabledFrameEnd = Self(geometryMarkerBit | 0x3FFF_FFFF_FFFF_FFF3)
}

extension HitTestRegion {
    /// The two markers that say a `.disabled(true)` disables all of a frame
    /// `width` × `height` at the carrying buffer's origin: zero-area regions,
    /// so no pointer lands on them (``geometryMarker(_:)``).
    static func disabledFrameMarkers(width: Int, height: Int) -> [Self] {
        [
            Self(offsetX: 0, offsetY: 0, width: 0, height: 0, handlerID: .disabledFrameStart),
            Self(offsetX: width, offsetY: height, width: 0, height: 0, handlerID: .disabledFrameEnd),
        ]
    }
}

extension FrameBuffer {
    /// Whether a `.disabled(true)` disables all that this buffer draws, where
    /// whoever drew it was enabled: its markers cover exactly this frame
    /// (``HitTestRegion/HandlerID/disabledFrameStart``). However it is
    /// written, in a view's own `body` or round it: the environment's
    /// `isEnabled` as the content resolved it, read from what the content
    /// drew. One that disables only a part, or a part inside a padding, is
    /// that part's.
    package var isDisabledWhole: Bool {
        let regions = hitTestRegions
        var index = regions.startIndex
        while index + 1 < regions.endIndex {
            let start = regions[index]
            if start.handlerID == .disabledFrameStart, start.offsetX == 0, start.offsetY == 0 {
                let end = regions[index + 1]
                if end.handlerID == .disabledFrameEnd, end.offsetX == width, end.offsetY == height { return true }
            }
            index += 1
        }
        return false
    }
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
