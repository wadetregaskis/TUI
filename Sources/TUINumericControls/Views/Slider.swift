//  🖥️ TUI — A Terminal UI framework for Swift
//  Slider.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Slider

// Deliberate deviation V10 (owner's ruling, 2026-11-28): one cell per key
// unless Shift or a step. Measured: `Tools/SwiftUIProbes/Slider keyboard and
// wheel increment (H-28)`, macOS 15.8.3.
/// A control that picks a value from a range, by moving a knob along a track.
///
/// A slider displays a visual track that the user can adjust using keyboard
/// controls. The track shows the current position within the range.
///
/// ## Rendering
///
/// The default track is a rail with a round knob at the value — distinct at a
/// glance from `ProgressView`'s solid block bar and `Gauge`'s shaded meter:
///
/// ```
/// ◀ ━━━━━━━━●──────── ▶ 50%    (the arrows breathe the accent while it holds the focus)
/// ```
///
/// The ``ControlSize`` sets the gap between each arrow and the track, as it
/// sets a bordered button's padding — none at `.small` and `.mini`
/// (`◀━━━━●────▶ 50%`), two cells at `.extraLarge` — and the track takes what
/// the gaps leave of the width the slider is given. The arrows stay at every
/// size: they are its buttons.
///
/// ## Keyboard Controls
///
/// | Key | Action |
/// |-----|--------|
/// | `→` or `+` | Increment by step |
/// | `←` or `-` | Decrement by step |
/// | `Shift+→` / `Shift+←` | Increment / decrement by five steps, or with no `step:` a twentieth of the range |
/// | `Home` | Jump to minimum |
/// | `End` | Jump to maximum |
///
/// ## Basic Example
///
/// ```swift
/// @State var volume: Double = 0.5
///
/// Slider(value: $volume)
/// ```
///
/// ## With Range and Step
///
/// ```swift
/// @State var brightness: Double = 50
///
/// Slider(value: $brightness, in: 0...100, step: 5)
/// ```
///
/// A slider with no `step:` is continuous: the pointer sets the value under it,
/// and each arrow key, ◀/▶ press and wheel notch moves it by one cell of its
/// track as drawn, however wide or narrow — 100 / 30 on `0...100` in a
/// 40-column slider. Shift+arrow, and Shift with the wheel, move it by a
/// twentieth of its range, or a cell where a cell is more.
///
/// This deliberately departs from SwiftUI, whose arrow keys move a step-less
/// `Slider` a twentieth of its range (measured on macOS 15.8.3), which jumps
/// several cells of a terminal track at once. A slider moves no more than a
/// cell by default, unless the user holds Shift or the code sets a step. A
/// `step:` is always moved by as given, across several cells if it spans them.
///
/// ## With a Description
///
/// The `label` (or string title) describes the slider's purpose, and is drawn
/// to the left of the track on the same line, shortening the track to fit — as
/// macOS SwiftUI draws it (measured by hosting real `Slider`s in an
/// `NSHostingView`; iOS hides it). With no label the track starts at column 0.
/// `.labelsHidden()` takes the label's cells away.
///
/// ```swift
/// Slider(value: $volume, in: 0...1) {
///     Text("Volume")
/// }
/// // Volume ◀ ━━━━━●──── ▶ 50%
/// ```
///
/// ## With Editing Callback
///
/// ```swift
/// Slider(value: $volume, in: 0...1) { isEditing in
///     print("Editing: \(isEditing)")
/// }
/// ```
nonisolated public struct Slider<Label: View, ValueLabel: View>: View {
    /// The binding to the current value.
    let value: Binding<Double>

    /// The range of valid values.
    let bounds: ClosedRange<Double>

    /// The gap between one allowed value and the next, or `nil` for a continuous
    /// slider, whose keys and wheel move it by one cell of its track
    /// (`_SliderCore.keyStep(drawnTrackWidth:)`).
    let step: Double?

    /// The label view describing the slider's purpose, drawn to the left of
    /// the track.
    let label: Label?

    /// The views drawn at the low and high ends of the track — SwiftUI's
    /// `minimumValueLabel` and `maximumValueLabel` — or `nil` for none.
    let minimumValueLabel: ValueLabel?
    let maximumValueLabel: ValueLabel?

    /// The visual style of the track.
    var trackStyle: TrackStyle

    /// The unique focus identifier.
    var focusID: String?

    /// Whether the slider is disabled.
    var isDisabled: Bool

    /// Callback when editing begins or ends.
    let onEditingChanged: ((Bool) -> Void)?

    /// Where the fill starts, or `nil` for the low end — SwiftUI's
    /// `neutralValue:`.
    var neutralValue: Double?

    /// The values that may be selected, or `nil` for all of `bounds` —
    /// SwiftUI's `enabledBounds:`.
    var enabledBounds: ClosedRange<Double>?

    /// The marks drawn under the track.
    var ticks: [_SliderTickMark] = []

    /// The app's description of the value, drawn in place of the slider's own
    /// read-out — SwiftUI's `currentValueLabel:` — or `nil` for the read-out.
    var currentValueLabel: AnyView?

    /// Default track width when no explicit frame is set.
    @MainActor private static var defaultTrackWidth: Int { 20 }

    @MainActor public var body: some View {
        // The label renders inline to the left of the track (SwiftUI parity):
        // "Volume ◀ ━━━●─── ▶ 50%". An empty/absent label collapses, so an
        // unlabelled slider still starts at column 0 with a full-length track.
        //
        // Composed as an HStack sibling rather than drawn inside `_SliderCore`
        // on purpose: the core's geometry — `trackLeft`, the arrow click zones,
        // the track-drag mapping — is all measured from its OWN buffer, and the
        // stack shifts its hit regions for us. Prepending the label inside the
        // core would leave `trackLeft` pointing into the label, so clicking the
        // label would auto-repeat a decrement. `controlKind` lets the label
        // resolve `.style(.control(.slider))` like the value read-out does.
        //
        // The value labels go either side of the core for the same reason, a
        // cell apart from it. The maximum one follows the read-out rather than
        // sitting between the ▶ and it: the read-out is drawn by the core.
        // Top-aligned, so a slider with ticks — whose core is taller than its
        // row — keeps its labels on the track's row.
        _LabelledControlRow {
            HStack(alignment: .top, spacing: 0) {
                _CollapsingLabel(label: label, controlDisabled: isDisabled)
                // An `EmptyView` value label — what SwiftUI's newer initialisers
                // default to — takes no cell, padding included.
                if let minimumValueLabel, !(minimumValueLabel is EmptyView) {
                    minimumValueLabel.disabled(isDisabled).padding(.trailing, 1)
                }
                let core = _SliderCore(
                    value: value,
                    bounds: bounds,
                    step: step,
                    trackStyle: trackStyle,
                    focusID: focusID,
                    isDisabled: isDisabled,
                    onEditingChanged: onEditingChanged,
                    neutralValue: neutralValue,
                    enabledBounds: enabledBounds,
                    ticks: ticks
                )
                // The app's description of the value stands where the read-out
                // would, and the read-out steps aside for it.
                if let currentValueLabel {
                    core.environment(\.sliderShowsValue, false)
                    currentValueLabel.disabled(isDisabled).padding(.leading, 1)
                } else {
                    core
                }
                if let maximumValueLabel, !(maximumValueLabel is EmptyView) {
                    maximumValueLabel.disabled(isDisabled).padding(.leading, 1)
                }
            }
        }
        .environment(\.controlKind, .slider)
    }
}

// MARK: - Slider Initializers (No Label)

extension Slider where Label == EmptyView, ValueLabel == EmptyView {
    // Deliberate deviation V10 (owner, 2026-11-28): a step-less slider's keys
    // move one cell, not a twentieth.
    /// Makes a slider that sets `value` to a point in `bounds`.
    ///
    /// - Parameters:
    ///   - value: The selected value within `bounds`.
    ///   - bounds: The range of valid values. Defaults to `0...1`.
    ///   - step: The gap between one allowed value and the next, or `nil` (the default)
    ///     for a continuous slider, whose arrow keys and wheel move it by one
    ///     cell of its track, and with Shift by a twentieth of `bounds` (macOS
    ///     SwiftUI's arrow keys move a twentieth).
    ///   - onEditingChanged: Called with `true` when a drag or a key starts
    ///     moving the knob, and with `false` when that stops.
    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        step: V.Stride? = nil,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.value = Binding(
            get: { Double(value.wrappedValue) },
            set: { value.wrappedValue = V($0) }
        )
        self.bounds = Double(bounds.lowerBound)...Double(bounds.upperBound)
        self.step = step.map { Double($0) }
        self.label = nil
        self.minimumValueLabel = nil
        self.maximumValueLabel = nil
        self.trackStyle = .knob
        self.focusID = nil
        self.isDisabled = false
        self.onEditingChanged = onEditingChanged
    }
}

// MARK: - Slider Initializers (String Title)

extension Slider where Label == Text, ValueLabel == EmptyView {
    // Deliberate deviation V10 (owner, 2026-11-28): a step-less slider's keys
    // move one cell, not a twentieth.
    /// Creates a slider with a title string.
    ///
    /// The title is drawn to the left of the track, as macOS SwiftUI draws it.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the slider's title.
    ///   - value: The selected value within `bounds`.
    ///   - bounds: The range of valid values. Defaults to `0...1`.
    ///   - step: The gap between one allowed value and the next, or `nil` (the default)
    ///     for a continuous slider, whose arrow keys and wheel move it by one
    ///     cell of its track, and with Shift by a twentieth of `bounds` (macOS
    ///     SwiftUI's arrow keys move a twentieth).
    ///   - onEditingChanged: Called with `true` when a drag or a key starts
    ///     moving the knob, and with `false` when that stops.
    public init<V: BinaryFloatingPoint>(
        _ titleKey: LocalizedStringKey,
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        step: V.Stride? = nil,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, step: step, label: { Text(titleKey) }, onEditingChanged: onEditingChanged)
    }

    // Deliberate deviation V10 (owner, 2026-11-28): a step-less slider's keys
    // move one cell, not a twentieth.
    /// Creates a slider with a title displayed as written.
    ///
    /// - Parameters:
    ///   - title: The slider's title.
    ///   - value: The selected value within `bounds`.
    ///   - bounds: The range of valid values. Defaults to `0...1`.
    ///   - step: The gap between one allowed value and the next, or `nil` (the default)
    ///     for a continuous slider, whose arrow keys and wheel move it by one
    ///     cell of its track, and with Shift by a twentieth of `bounds` (macOS
    ///     SwiftUI's arrow keys move a twentieth).
    ///   - onEditingChanged: Called with `true` when a drag or a key starts
    ///     moving the knob, and with `false` when that stops.
    @_disfavoredOverload
    public init<S: StringProtocol, V: BinaryFloatingPoint>(
        _ title: S,
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        step: V.Stride? = nil,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(
            value: value, in: bounds, step: step, label: { Text(String(title)) }, onEditingChanged: onEditingChanged)
    }
}

// MARK: - Slider Initializers (ViewBuilder Label)

extension Slider where ValueLabel == EmptyView {
    // Deliberate deviation V10 (owner, 2026-11-28): a step-less slider's keys
    // move one cell, not a twentieth.
    /// Creates a slider with a custom label.
    ///
    /// - Parameters:
    ///   - value: The selected value within `bounds`.
    ///   - bounds: The range of valid values. Defaults to `0...1`.
    ///   - step: The gap between one allowed value and the next, or `nil` (the default)
    ///     for a continuous slider, whose arrow keys and wheel move it by one
    ///     cell of its track, and with Shift by a twentieth of `bounds` (macOS
    ///     SwiftUI's arrow keys move a twentieth).
    ///   - label: Says what the slider sets.
    ///   - onEditingChanged: Called with `true` when a drag or a key starts
    ///     moving the knob, and with `false` when that stops.
    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        step: V.Stride? = nil,
        @ViewBuilder label: () -> Label,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.value = Binding(
            get: { Double(value.wrappedValue) },
            set: { value.wrappedValue = V($0) }
        )
        self.bounds = Double(bounds.lowerBound)...Double(bounds.upperBound)
        self.step = step.map { Double($0) }
        self.label = label()
        self.minimumValueLabel = nil
        self.maximumValueLabel = nil
        self.trackStyle = .knob
        self.focusID = nil
        self.isDisabled = false
        self.onEditingChanged = onEditingChanged
    }
}

// MARK: - Slider Modifiers

extension Slider {
    /// Sets the visual style of the slider track.
    ///
    /// ```swift
    /// Slider(value: $volume)
    ///     .trackStyle(.dot)
    /// ```
    ///
    /// - Parameter style: The track style.
    /// - Returns: A slider with the specified track style.
    public func trackStyle(_ style: TrackStyle) -> Slider {
        var copy = self
        copy.trackStyle = style
        return copy
    }

    /// Creates a disabled version of this slider.
    ///
    /// As with `View.disabled(_:)`, what the slider draws of yours sees it:
    /// its label reads `\.isEnabled` as `false`.
    ///
    /// - Parameter disabled: Whether the slider is disabled.
    /// - Returns: A new slider with the disabled state.
    public func disabled(_ disabled: Bool = true) -> Slider {
        var copy = self
        copy.isDisabled = isDisabled || disabled
        return copy
    }

    /// Sets a custom focus identifier for this slider.
    ///
    /// - Parameter id: The unique focus identifier.
    /// - Returns: A slider with the specified focus identifier.
    public func focusID(_ id: String) -> Slider {
        var copy = self
        copy.focusID = id
        return copy
    }
}
