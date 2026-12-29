//  🖥️ TUI — A Terminal UI framework for Swift
//  ShiftStepMultiplier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Environment key

extension EnvironmentValues {
    // Made `@usableFromInline` in module split step A3.
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct ShiftStepMultiplierKey: EnvironmentKey {
        // 5× by default: holding Shift while pressing an arrow (or a Stepper's ±)
        // takes five base steps at once. The base step stays one unit, so existing
        // un-Shifted behaviour is unchanged.
        @usableFromInline static let defaultValue = 5
        @usableFromInline static let maximum = Int.statedLengthLimit
    }

    /// How many base steps an interaction takes per key press while **Shift** is
    /// held — the shared accelerator for arrow-key scrolling (``ScrollView``),
    /// focus-cursor movement (``List``, ``Table``), and value stepping
    /// (``Stepper``, ``Slider``). A base, un-Shifted step is always one unit;
    /// Shift multiplies it by this. Defaults to `5`, and is clamped to at least 1.
    ///
    /// Set it for a whole subtree with ``View/shiftStepMultiplier(_:)``.
    @inlinable
    public var shiftStepMultiplier: Int {
        get { self[ShiftStepMultiplierKey.self] }
        set { self[ShiftStepMultiplierKey.self] = min(ShiftStepMultiplierKey.maximum, max(1, newValue)) }
    }
}

// MARK: - Modifier

extension View {
    /// Sets how many base steps a **Shift**-accelerated key press takes for
    /// scrolling, focus-cursor movement, and value stepping within this subtree.
    ///
    /// Holding Shift while pressing an arrow (or a ``Stepper``'s ±) multiplies the
    /// usual one-unit step by `factor` — so `.shiftStepMultiplier(10)` makes
    /// Shift+Down scroll ten lines, move a list cursor ten rows, or add ten to a
    /// stepper at once. Like any environment value it cascades to every
    /// descendant, so applying it once near the root configures the whole
    /// hierarchy below. `factor` is clamped to at least 1.
    ///
    /// This is a terminal-specific affordance (there is no SwiftUI equivalent),
    /// kept as a modifier so it propagates the way styling and other environment
    /// values do.
    nonisolated public func shiftStepMultiplier(_ factor: Int) -> some View {
        environment(\.shiftStepMultiplier, factor)
    }
}
