//  🖥️ TUI — A Terminal UI framework for Swift
//  Slider+Ticks.swift
//
//  SwiftUI's slider initialisers with a neutral value, enabled bounds, a
//  current-value label and ticks.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

@MainActor extension Slider {
    /// Makes a slider that sets `value` to a point in `bounds`, with its labels
    /// — mirrors SwiftUI's
    /// `init(value:in:neutralValue:enabledBounds:label:currentValueLabel:minimumValueLabel:maximumValueLabel:onEditingChanged:)`.
    ///
    /// - Parameters:
    ///   - value: The selected value within `bounds`.
    ///   - bounds: The range of values. Defaults to `0...1`.
    ///   - neutralValue: Where the fill starts, or `nil` for the low end.
    ///   - enabledBounds: The values that may be selected, or `nil` for all of
    ///     `bounds`. The track beyond them is drawn disabled.
    ///   - label: Says what the slider sets.
    ///   - currentValueLabel: A view describing `value`, drawn in place of the
    ///     slider's own read-out.
    ///   - minimumValueLabel: A view describing `bounds.lowerBound`.
    ///   - maximumValueLabel: A view describing `bounds.upperBound`. Leave both
    ///     out for none; SwiftUI's empty defaults cannot type a label that two
    ///     parameters share, so the forms without them are their own.
    ///   - onEditingChanged: Called with `true` when a drag or a key starts
    ///     moving the knob, and with `false` when that stops.
    @_disfavoredOverload
    nonisolated public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        neutralValue: V? = nil,
        enabledBounds: ClosedRange<V>? = nil,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> some View = { EmptyView() },
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, stepOrContinuous: nil, label: label,
            minimumValueLabel: minimumValueLabel, maximumValueLabel: maximumValueLabel,
            onEditingChanged: onEditingChanged)
        configure(
            neutralValue: neutralValue, enabledBounds: enabledBounds,
            currentValueLabel: currentValueLabel(), ticks: [SliderTick<V>]())
    }

    /// Makes a slider that sets `value` to a point in `bounds`, with its labels
    /// and ticks — mirrors SwiftUI's
    /// `init(value:in:neutralValue:enabledBounds:label:currentValueLabel:minimumValueLabel:maximumValueLabel:ticks:onEditingChanged:)`.
    ///
    /// - Parameters:
    ///   - value: The selected value within `bounds`.
    ///   - bounds: The range of values. Defaults to `0...1`.
    ///   - neutralValue: Where the fill starts, or `nil` for the low end.
    ///   - enabledBounds: The values that may be selected, or `nil` for all of
    ///     `bounds`.
    ///   - label: Says what the slider sets.
    ///   - currentValueLabel: A view describing `value`, drawn in place of the
    ///     slider's own read-out.
    ///   - minimumValueLabel: A view describing `bounds.lowerBound`.
    ///   - maximumValueLabel: A view describing `bounds.upperBound`. Leave both
    ///     out for none; SwiftUI's empty defaults cannot type a label that two
    ///     parameters share, so the forms without them are their own.
    ///   - ticks: The ticks drawn under the track, each a mark with its label
    ///     under it.
    ///   - onEditingChanged: Called with `true` when a drag or a key starts
    ///     moving the knob, and with `false` when that stops.
    @_disfavoredOverload
    nonisolated public init<V>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        neutralValue: V? = nil,
        enabledBounds: ClosedRange<V>? = nil,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> some View = { EmptyView() },
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        @SliderTickBuilder<V> ticks: () -> some SliderTickContent<V>,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, stepOrContinuous: nil, label: label,
            minimumValueLabel: minimumValueLabel, maximumValueLabel: maximumValueLabel,
            onEditingChanged: onEditingChanged)
        configure(
            neutralValue: neutralValue, enabledBounds: enabledBounds,
            currentValueLabel: currentValueLabel(), ticks: ticks().body)
    }

    /// Makes a slider that sets `value` to a point in `bounds`, in whole steps
    /// of `step`, with its labels and a tick at each step that `tick` gives one
    /// — mirrors SwiftUI's
    /// `init(value:in:step:neutralValue:enabledBounds:label:currentValueLabel:minimumValueLabel:maximumValueLabel:tick:onEditingChanged:)`.
    ///
    /// - Parameters:
    ///   - value: The selected value within `bounds`.
    ///   - bounds: The range of values.
    ///   - step: The gap between one allowed value and the next. Defaults to `1`.
    ///   - neutralValue: Where the fill starts, or `nil` for the low end.
    ///   - enabledBounds: The values that may be selected, or `nil` for all of
    ///     `bounds`.
    ///   - label: Says what the slider sets.
    ///   - currentValueLabel: A view describing `value`, drawn in place of the
    ///     slider's own read-out.
    ///   - minimumValueLabel: A view describing `bounds.lowerBound`.
    ///   - maximumValueLabel: A view describing `bounds.upperBound`. Leave both
    ///     out for none; SwiftUI's empty defaults cannot type a label that two
    ///     parameters share, so the forms without them are their own.
    ///   - tick: The tick for each step's value, or `nil` for none there.
    ///   - onEditingChanged: Called with `true` when a drag or a key starts
    ///     moving the knob, and with `false` when that stops.
    @_disfavoredOverload
    nonisolated public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V>,
        step: V.Stride = 1,
        neutralValue: V? = nil,
        enabledBounds: ClosedRange<V>? = nil,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> some View = { EmptyView() },
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        tick: (V) -> SliderTick<V>? = { _ in nil },
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, step: step, label: label,
            minimumValueLabel: minimumValueLabel, maximumValueLabel: maximumValueLabel,
            onEditingChanged: onEditingChanged)
        configure(
            neutralValue: neutralValue, enabledBounds: enabledBounds,
            currentValueLabel: currentValueLabel(), ticks: Self.ticks(in: bounds, step: step, tick: tick))
    }

    /// The most steps a stepped slider asks `tick:` about: more than any
    /// terminal has cells across, so more than a track could draw apart.
    nonisolated static var maximumTickSteps: Int { 10_000 }

    // Hunt CTRLS-5: the running sum dropped the top tick.
    /// One tick per step, as SwiftUI asks `tick` for each, from the low bound
    /// to the last whole step within the high one; a bound that is not a whole
    /// number of steps from the low end gets no step of its own.
    ///
    /// Each value is the low bound plus a whole number of steps, NOT a running
    /// sum of steps: `0.1 + 0.1 + 0.1` is `0.30000000000000004`, past `0.3`, so
    /// the sum dropped the top tick of `0...0.3 step 0.1` and handed `tick`
    /// values such as `0.7999999999999999`. The count allows a
    /// billionth of a step for the same error, and the values are held to the
    /// high bound. `3 * 0.1` is still not `0.3`: that is binary floating point,
    /// and Swift's own `stride(from:through:by:)` gives the same.
    ///
    /// More steps than ``maximumTickSteps`` are asked about evenly, every n-th
    /// and the last, rather than counted off from the low end. The sum's cap
    /// counted MARKS, so with a `tick` that made none (the default) it never
    /// bound: `in: 20...20_000, step: 0.001` asked twenty million times, and a
    /// `Float` slider past 2^24, where adding 1 changes nothing, never left its
    /// initialiser.
    nonisolated static func ticks<V: BinaryFloatingPoint>(
        in bounds: ClosedRange<V>, step: V.Stride, tick: (V) -> SliderTick<V>?
    ) -> [SliderTick<V>] where V.Stride: BinaryFloatingPoint {
        let span = Double(bounds.upperBound - bounds.lowerBound) / Double(step)
        guard step > 0, span.isFinite else { return [] }
        let count = Int(clamping: (span + 1e-9).rounded(.down))
        let every = max(1, count / maximumTickSteps + (count.isMultiple(of: maximumTickSteps) ? 0 : 1))
        var steps: [SliderTick<V>] = []
        var index = 0
        while true {
            let raw = Double(bounds.lowerBound) + Double(index) * Double(step)
            let position = min(bounds.upperBound, V(raw))
            if let mark = tick(position) { steps.append(mark) }
            guard index < count else { return steps }
            // The last step is asked about even where `every` would pass it.
            index = count - index > every ? index + every : count
        }
    }

    /// Records the settings the newer initialisers add, in the slider's own
    /// `Double` units.
    nonisolated private mutating func configure<V: BinaryFloatingPoint>(
        neutralValue: V?, enabledBounds: ClosedRange<V>?, currentValueLabel: some View,
        ticks: some Collection<SliderTick<V>>
    ) {
        // Statements rather than `map` closures, which would capture `V`'s
        // metatype in the main actor's isolation.
        if let neutralValue { self.neutralValue = Double(neutralValue) }
        if let enabledBounds {
            self.enabledBounds = Double(enabledBounds.lowerBound)...Double(enabledBounds.upperBound)
        }
        var marks: [_SliderTickMark] = []
        for tick in ticks { marks.append(_SliderTickMark(tick)) }
        self.ticks = marks
        self.currentValueLabel = currentValueLabel is EmptyView ? nil : AnyView(currentValueLabel)
    }
}

// The forms with no value labels. SwiftUI writes these as `{ EmptyView() }`
// defaults on the minimum and maximum labels, but a generic parameter two
// parameters share cannot be inferred from a default (Swift 6.3 warns, and a
// later language mode refuses), so they are spelled out.
extension Slider where ValueLabel == EmptyView {
    /// Creates a slider with a neutral value, enabled bounds and a
    /// current-value label, and no value labels — see
    /// ``Slider/init(value:in:neutralValue:enabledBounds:label:currentValueLabel:minimumValueLabel:maximumValueLabel:onEditingChanged:)``.
    @_disfavoredOverload
    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        neutralValue: V? = nil,
        enabledBounds: ClosedRange<V>? = nil,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> some View = { EmptyView() },
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, neutralValue: neutralValue, enabledBounds: enabledBounds,
            label: label, currentValueLabel: currentValueLabel,
            minimumValueLabel: { EmptyView() }, maximumValueLabel: { EmptyView() },
            onEditingChanged: onEditingChanged)
    }

    /// Creates a slider with ticks and no value labels — see
    /// ``Slider/init(value:in:neutralValue:enabledBounds:label:currentValueLabel:minimumValueLabel:maximumValueLabel:ticks:onEditingChanged:)``.
    @_disfavoredOverload
    public init<V>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        neutralValue: V? = nil,
        enabledBounds: ClosedRange<V>? = nil,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> some View = { EmptyView() },
        @SliderTickBuilder<V> ticks: () -> some SliderTickContent<V>,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, neutralValue: neutralValue, enabledBounds: enabledBounds,
            label: label, currentValueLabel: currentValueLabel,
            minimumValueLabel: { EmptyView() }, maximumValueLabel: { EmptyView() },
            ticks: ticks, onEditingChanged: onEditingChanged)
    }

    /// Creates a stepped slider with a tick per step and no value labels — see
    /// ``Slider/init(value:in:step:neutralValue:enabledBounds:label:currentValueLabel:minimumValueLabel:maximumValueLabel:tick:onEditingChanged:)``.
    @_disfavoredOverload
    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V>,
        step: V.Stride = 1,
        neutralValue: V? = nil,
        enabledBounds: ClosedRange<V>? = nil,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> some View = { EmptyView() },
        tick: (V) -> SliderTick<V>? = { _ in nil },
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, step: step, neutralValue: neutralValue, enabledBounds: enabledBounds,
            label: label, currentValueLabel: currentValueLabel,
            minimumValueLabel: { EmptyView() }, maximumValueLabel: { EmptyView() },
            tick: tick, onEditingChanged: onEditingChanged)
    }
}
