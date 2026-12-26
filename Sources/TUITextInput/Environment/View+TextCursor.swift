//  🖥️ TUI — A Terminal UI framework for Swift
//  View+TextCursor.swift
//
//  `.textCursor(_:)`. The value it sets, `\.textCursorStyle`, is in
//  TUIFoundation, where the settings panel can reach it too.
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation
import TUIStyling

// MARK: - View Extension

extension View {
    /// Sets the text cursor style for text controls within this view.
    ///
    /// Use this modifier to customise the cursor appearance in ``TextField``,
    /// ``SecureField``, and ``TextEditor`` views.
    ///
    /// ```swift
    /// TextField("Name", text: $name)
    ///     .textCursor(.bar)
    /// ```
    ///
    /// - Parameter style: The cursor style to use.
    /// - Returns: A view with the cursor style applied.
    nonisolated public func textCursor(_ style: TextCursorStyle) -> some View {
        environment(\.textCursorStyle, style)
    }

    /// Sets the text cursor style with separate shape and animation parameters.
    ///
    /// How fast the cursor animates is set apart from its style, with
    /// ``View/indicatorAnimationSpeed(_:for:)`` for
    /// ``IndicatorAnimations/textCursor``:
    ///
    /// ```swift
    /// TextField("Code", text: $code)
    ///     .textCursor(.underscore, animation: .blink)
    ///     .indicatorAnimationSpeed(.doubleSpeed, for: .textCursor)
    /// ```
    ///
    /// - Parameters:
    ///   - shape: The cursor shape.
    ///   - animation: The cursor animation. Defaults to `.pulse`.
    /// - Returns: A view with the cursor style applied.
    nonisolated public func textCursor(
        _ shape: TextCursorStyle.Shape,
        animation: TextCursorStyle.Animation = .pulse
    ) -> some View {
        environment(\.textCursorStyle, TextCursorStyle(shape: shape, animation: animation))
    }
}
