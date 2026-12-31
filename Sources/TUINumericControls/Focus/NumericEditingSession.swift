//  🖥️ TUI — A Terminal UI framework for Swift
//  NumericEditingSession.swift
//
//  Shared editing-span state and NaN-safe bounds clamping for `SliderHandler`
//  and `StepperHandler`.
//
//  Created by Wade Tregaskis
//  License: MIT

/// Tracks an idempotent editing span (`onEditingChanged(true)` / `false`) and
/// provides NaN-safe clamping shared by numeric control focus handlers.
struct NumericEditingSession {
    /// Whether the control is currently in an editing span.
    private(set) var isEditing = false

    /// Begins an editing span if one is not already active.
    mutating func beginIfNeeded(notifying onEditingChanged: ((Bool) -> Void)?) {
        guard !isEditing else { return }
        isEditing = true
        onEditingChanged?(true)
    }

    /// Ends the current editing span if one is active.
    mutating func endIfNeeded(notifying onEditingChanged: ((Bool) -> Void)?) {
        guard isEditing else { return }
        isEditing = false
        onEditingChanged?(false)
    }

    /// `value`, or the nearer bound of `bounds`; `bounds.lowerBound` when
    /// `value` is not comparable as greater (such as `NaN`).
    static func clamped<V: Comparable>(_ value: V, to bounds: ClosedRange<V>) -> V {
        value > bounds.lowerBound ? min(value, bounds.upperBound) : bounds.lowerBound
    }
}
