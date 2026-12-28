//  🖥️ TUI — A Terminal UI framework for Swift
//  GaugeStyle.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - GaugeStyle Protocol

/// The appearance of a ``Gauge``.
///
/// To configure the style for a single `Gauge` or for every gauge in a view
/// hierarchy, use the ``View/gaugeStyle(_:)`` modifier:
///
/// ```swift
/// Gauge(value: 0.7) { Text("CPU") }
///     .gaugeStyle(.accessoryCircular)
/// ```
///
/// ## Built-in Styles
///
/// SwiftUI's built-in gauges are drawn with real geometry. A terminal can't
/// draw arbitrary shapes, so each of these is a terminal-native rendering that
/// carries the same name and the same intent:
///
/// | Style | Terminal rendering |
/// |-------|--------------------|
/// | ``automatic`` / ``linearCapacity`` | A full horizontal bar with bound labels — a shaded meter |
/// | ``accessoryLinear`` | A plain line with a marker at the value (`─────●─────`) — position only, no fill |
/// | ``accessoryLinearCapacity`` | A slim, sub-cell-precise bar filled from the minimum to the value |
/// | ``accessoryCircular`` | A ring dial with a marker at the value's position on the ring |
/// | ``accessoryCircularCapacity`` | A ring dial whose arc fills from the minimum to the value |
/// | ``accessoryCircularTiny`` | A single compact pie glyph (`○◔◑◕●`) — where clarity matters less than size |
///
/// What each draws for a gauge at 70% labelled "CPU", with a current value
/// label and bounds of 0 and 100, in a space 30 columns wide and without its
/// colours:
///
/// ```text
/// .linearCapacity (.automatic)  CPU                        70%
///                               0 ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░ 100
///
/// .accessoryLinear              CPU                        70%
///                               0 ────────────────●─────── 100
///
/// .accessoryLinearCapacity      CPU                        70%
///                               0 ████████████████▊        100
///
/// .accessoryCircular[Capacity]  ╭────╮    .accessoryCircularTiny  ◕ 70%
///                               │ 70%│                            CPU
///                               ╰─  ─╯
///                                CPU
/// ```
///
/// The **capacity** styles are cumulative: they fill the range from the
/// minimum up to the current value. The **non-capacity** styles mark only the
/// value's *position* (a point / a marker on the ring). This mirrors SwiftUI's
/// distinction.
///
/// The first six carry SwiftUI's names and types. ``accessoryCircularTiny`` is
/// a TUI-specific addition with no SwiftUI counterpart — a terminal row is
/// often one line tall, and there the three-row ring does not fit.
///
/// ## Custom styles
///
/// Conform to `GaugeStyle` and implement ``makeBody(configuration:)`` to draw a
/// gauge however you like — a `▁▂▃▄▅▆▇` sparkline cell, an "N of M" readout, a
/// house bar. The built-in styles above don't implement `makeBody`; they render
/// procedurally, through `TrackRenderer` and the ring dial. Only custom styles
/// use it, exactly as with ``ButtonStyle``, ``ToggleStyle`` and ``LabelStyle``.
///
/// ```swift
/// struct BlocksGaugeStyle: GaugeStyle {
///     func makeBody(configuration: Configuration) -> some View {
///         let filled = Int((configuration.value * 5).rounded())
///         return HStack {
///             configuration.label
///             Text(String(repeating: "▰", count: filled)
///                 + String(repeating: "▱", count: 5 - filled))
///         }
///     }
/// }
/// ```
///
/// A custom style draws the whole gauge: the built-in label line and bound
/// labels are the built-in renderings' arrangement, not the gauge's, so whatever
/// of ``GaugeStyleConfiguration``'s five labels a custom body does not place is
/// not drawn. The same goes for ``View/labelsHidden()`` — the built-in styles
/// honour it, and a custom style that wants to reads `\.labelsVisibility` from
/// the environment itself.
///
/// ## Performance
///
/// Every built-in gauge style conforms to `Equatable` so TUI can skip redundant
/// redraws for subtrees under ``View/gaugeStyle(_:)``. Custom styles are
/// encouraged to conform as well; see <doc:KeepingYourAppFast>.
@preconcurrency @MainActor
public protocol GaugeStyle {
    /// A view representing the gauge's appearance.
    associatedtype Body: View = EmptyView

    /// Creates a view that represents the body of a gauge.
    ///
    /// - Parameter configuration: The properties of the gauge being styled.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// The properties of a gauge.
    typealias Configuration = GaugeStyleConfiguration
}

// MARK: - Configuration

/// The properties of a gauge, passed to a ``GaugeStyle`` so it can produce the
/// gauge's appearance.
///
/// You don't create this — TUI builds one per ``Gauge`` and hands it to a
/// custom style's ``GaugeStyle/makeBody(configuration:)``. It carries SwiftUI's
/// five properties under SwiftUI's names.
///
/// - Note: SwiftUI gives each label its own nested type-erasing struct
///   (`GaugeStyleConfiguration.Label` and friends). TUI's are names for
///   ``AnyView``, as ``ToggleStyleConfiguration``'s and
///   ``LabelStyleConfiguration``'s are: a style body places them the same way
///   either way, and source that names one compiles.
public struct GaugeStyleConfiguration {
    /// The gauge's label, which says what it measures, type-erased.
    public typealias Label = AnyView

    /// The label that shows the gauge's value, type-erased.
    public typealias CurrentValueLabel = AnyView

    /// The label for the low end of the gauge's range, type-erased.
    public typealias MinimumValueLabel = AnyView

    /// The label for the high end of the gauge's range, type-erased.
    public typealias MaximumValueLabel = AnyView

    /// The label for a value marked on the gauge, type-erased.
    public typealias MarkedValueLabel = AnyView

    /// The current value of the gauge, normalised to `0.0...1.0`.
    ///
    /// ``Gauge`` normalises against the bounds it was given and clamps, so a
    /// style never has to — and never sees the original units. Same range, and
    /// the same documented range, as SwiftUI's.
    public let value: Double

    /// A view that describes the purpose of the gauge, type-erased.
    public let label: AnyView

    /// A view that describes the current value, or `nil` when the gauge has
    /// none.
    public let currentValueLabel: AnyView?

    /// A view that describes the minimum of the range, or `nil` when the gauge
    /// has none.
    public let minimumValueLabel: AnyView?

    /// A view that describes the maximum of the range, or `nil` when the gauge
    /// has none.
    public let maximumValueLabel: AnyView?

    /// Whether the gauge's bounds reach below zero, so its value may come with
    /// a minus, which a built-in style keeps a cell for. TUI's, not SwiftUI's:
    /// a style sees only the normalised ``value``.
    package let goesBelowZero: Bool

    // `Gauge` was TUITextInput's from module split step B7 until step C7.
    /// The memberwise initialiser. Configurations are produced by ``Gauge``
    /// during rendering, never by client code, so this is `package`, not
    /// public, as SwiftUI's `GaugeStyleConfiguration` publishes no initialiser
    /// either; spelled out because the synthesized one is internal and `Gauge`
    /// is TUINumericControls'.
    package init(
        value: Double, label: AnyView, currentValueLabel: AnyView?, minimumValueLabel: AnyView?,
        maximumValueLabel: AnyView?, goesBelowZero: Bool = false
    ) {
        self.goesBelowZero = goesBelowZero
        self.value = value
        self.label = label
        self.currentValueLabel = currentValueLabel
        self.minimumValueLabel = minimumValueLabel
        self.maximumValueLabel = maximumValueLabel
    }
}
