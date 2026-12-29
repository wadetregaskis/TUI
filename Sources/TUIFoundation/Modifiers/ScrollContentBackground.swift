//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollContentBackground.swift
//
//  `scrollContentBackground(_:)`: whether the scrollable views in a subtree
//  paint a background of their own.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Environment

extension EnvironmentValues {
    private struct ScrollContentBackgroundKey: EnvironmentKey {
        static let defaultValue: Visibility = .automatic
    }

    /// Whether the scrollable views in this subtree paint a background of their
    /// own — see ``TUI/View/scrollContentBackground(_:)``.
    ///
    /// Internal: SwiftUI exposes the modifier, not an environment value.
    var scrollContentBackground: Visibility {
        get { self[ScrollContentBackgroundKey.self] }
        set { self[ScrollContentBackgroundKey.self] = newValue }
    }
}

// MARK: - Modifier

extension View {
    /// Says whether the scrolling views inside this one draw a background of
    /// their own. Matches SwiftUI's modifier of the same name.
    ///
    /// The scrollable views are ``ScrollView``, ``List``, ``Table``, ``Form``
    /// and ``TextEditor``. None of them draws a background of its own here —
    /// a `List` paints its row highlights and nothing behind them — so
    /// `.automatic` and `.hidden` leave them as they are, and SwiftUI's
    /// commonest use draws as it does there:
    ///
    /// ```swift
    /// List { … }
    ///     .scrollContentBackground(.hidden)
    ///     .background(Color.blue)
    /// ```
    ///
    /// `.visible` paints the palette's background (`.windowBackground`) behind
    /// the whole view, its border and scroll bars included: the page's own
    /// colour, which over a coloured container is what makes the scrollable
    /// opaque. That is the macOS reading too, where `.visible` is what makes a
    /// `ScrollView` draw the background a `List` draws by default.
    ///
    /// A `TextEditor` under a ``TextEditorStyle`` of the app's own is drawn by
    /// that style's body, in the editor's place, and paints what that body
    /// paints: the setting reaches the two built-in styles' editor.
    ///
    /// - Parameter visibility: The visibility to use for the background.
    /// - Returns: A view whose scrollables paint, or do not paint, a
    ///   background.
    nonisolated public func scrollContentBackground(_ visibility: Visibility) -> some View {
        environment(\.scrollContentBackground, visibility)
    }

    /// This scrollable, behind which the palette's background is painted when
    /// ``EnvironmentValues/scrollContentBackground`` is `.visible`. Each of the
    /// five scrollables applies it in its body.
    ///
    /// - Parameter reads: `false` for a scroll view that is framework chrome
    ///   (``ScrollView/asChrome()``), which never paints. Applied either way,
    ///   so the scrollable's body has one shape whatever it is.
    package func paintingScrollContentBackground(
        reads: Bool = true
    ) -> ModifiedView<Self, ScrollContentBackgroundModifier> {
        modifier(ScrollContentBackgroundModifier(reads: reads))
    }
}

/// Paints the palette's background behind a scrollable whose environment asks
/// for its background to be `.visible` — and nothing otherwise, at the cost of
/// one environment read.
///
/// Applied by the scrollables themselves; apps use
/// ``TUI/View/scrollContentBackground(_:)``.
nonisolated package struct ScrollContentBackgroundModifier: BufferModifier, Equatable {
    /// Its content stays where it is laid out — a scroll view's background is drawn behind its content, where it is — so a guide inside it
    /// passes unmoved (``BufferModifier/_keepsContentGeometry``).
    @MainActor package static var _keepsContentGeometry: Bool { true }

    /// Whether the environment is read at all — see
    /// ``TUI/View/paintingScrollContentBackground(reads:)``.
    let reads: Bool

    @MainActor package func modify(buffer: FrameBuffer, context: RenderContext) -> FrameBuffer {
        _modify(buffer: buffer, context: context, owner: Self.self)
    }

    @MainActor package func _modify(buffer: FrameBuffer, context: RenderContext, owner: Any.Type) -> FrameBuffer {
        guard reads, context.environment.scrollContentBackground == .visible else { return buffer }
        // The `.background(.windowBackground)` fill, keyed on the same owner, so
        // a palette change inside `withAnimation` moves as any background's does.
        return BackgroundModifier(style: WindowBackgroundShapeStyle())
            ._modify(buffer: buffer, context: context, owner: owner)
    }
}
