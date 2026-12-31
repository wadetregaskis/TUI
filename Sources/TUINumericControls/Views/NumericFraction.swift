//  🖥️ TUI — A Terminal UI framework for Swift
//  NumericFraction.swift
//
//  Overflow-safe normalisation of a numeric value within `[lower, upper]` into
//  `0...1`, shared by `Gauge`, `Slider`, and `ProgressView` timer intervals.
//
//  Created by Wade Tregaskis
//  License: MIT

/// Shared overflow-safe `[lower, upper] -> [0, 1]` normalisation for numeric controls.
enum NumericFraction {
    /// Normalises `value` within `lower...upper` into `0...1`, clamping out-of-range
    /// values and handling wide finite bounds whose span overflows to `+.infinity`.
    nonisolated static func normalize(_ value: Double, in lower: Double, _ upper: Double) -> Double {
        guard upper > lower, !value.isNaN else { return 0 }
        guard value > lower else { return 0 }
        guard value < upper else { return 1 }
        let span = upper - lower
        if span.isFinite {
            return min(1, max(0, (value - lower) / span))
        }
        // Wide finite bounds (e.g. `-1e308...1e308`) overflow `upper - lower`
        // to `+.infinity`, turning `(value - lower) / span` into `0` or `NaN`.
        let halfSpan = upper * 0.5 - lower * 0.5
        if halfSpan.isFinite, halfSpan > 0 {
            return min(1, max(0, (value * 0.5 - lower * 0.5) / halfSpan))
        }
        return lower.isInfinite && upper.isFinite ? 1 : 0
    }

    /// Normalises `value` within `bounds` into `0...1`.
    nonisolated static func normalize<V: BinaryFloatingPoint>(_ value: V, in bounds: ClosedRange<V>) -> Double {
        normalize(Double(value), in: Double(bounds.lowerBound), Double(bounds.upperBound))
    }
}
