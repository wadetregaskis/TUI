//  🖥️ TUI — A Terminal UI framework for Swift
//  Slider+ValueLabels.swift
//
//  SwiftUI's slider initialisers that take a view for each end of the range,
//  drawn either side of the slider.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension Slider {
    /// Makes a slider that sets `value` to a point in `bounds`, with a label at
    /// each end of the track.
    ///
    /// The minimum value label is drawn before the track and the maximum one
    /// after it — after the value read-out, which TUI draws beside the
    /// track and SwiftUI does not.
    ///
    /// - Parameters:
    ///   - value: The selected value within `bounds`.
    ///   - bounds: The range of valid values. Defaults to `0...1`.
    ///   - label: Says what the slider sets.
    ///   - minimumValueLabel: A view describing `bounds.lowerBound`.
    ///   - maximumValueLabel: A view describing `bounds.upperBound`.
    ///   - onEditingChanged: Called with `true` when a drag or a key starts
    ///     moving the knob, and with `false` when that stops.
    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> Label,
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, stepOrContinuous: nil, label: label,
            minimumValueLabel: minimumValueLabel, maximumValueLabel: maximumValueLabel,
            onEditingChanged: onEditingChanged)
    }

    /// Makes a slider that sets `value` to a point in `bounds`, in whole steps
    /// of `step`, with a label at each end of the track.
    ///
    /// - Parameters:
    ///   - value: The selected value within `bounds`.
    ///   - bounds: The range of valid values.
    ///   - step: The gap between one allowed value and the next. Defaults to `1`.
    ///   - label: Says what the slider sets.
    ///   - minimumValueLabel: A view describing `bounds.lowerBound`.
    ///   - maximumValueLabel: A view describing `bounds.upperBound`.
    ///   - onEditingChanged: Called with `true` when a drag or a key starts
    ///     moving the knob, and with `false` when that stops.
    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V>,
        step: V.Stride = 1,
        @ViewBuilder label: () -> Label,
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, stepOrContinuous: step, label: label,
            minimumValueLabel: minimumValueLabel, maximumValueLabel: maximumValueLabel,
            onEditingChanged: onEditingChanged)
    }

    /// The value-label forms' shared body: `step` is the distance between each
    /// valid value, or `nil` for a continuous slider (SwiftUI's forms with no
    /// `step:`), which the public stepped form's `step: V.Stride = 1` cannot say.
    nonisolated init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V>,
        stepOrContinuous step: V.Stride?,
        label: () -> Label,
        minimumValueLabel: () -> ValueLabel,
        maximumValueLabel: () -> ValueLabel,
        onEditingChanged: @escaping (Bool) -> Void
    ) where V.Stride: BinaryFloatingPoint {
        self.value = Binding(
            get: { Double(value.wrappedValue) },
            set: { value.wrappedValue = V($0) }
        )
        self.bounds = Double(bounds.lowerBound)...Double(bounds.upperBound)
        self.step = step.map { Double($0) }
        self.label = label()
        self.minimumValueLabel = minimumValueLabel()
        self.maximumValueLabel = maximumValueLabel()
        self.trackStyle = .knob
        self.focusID = nil
        self.isDisabled = false
        self.onEditingChanged = onEditingChanged
    }
}
