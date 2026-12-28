//  🖥️ TUI — A Terminal UI framework for Swift
//  Gauge.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Gauge

/// Shows where a value sits between a lower and an upper bound, as a meter.
///
/// Mirrors SwiftUI's `Gauge`. Unlike ``ProgressView`` (which measures progress
/// toward completion), a gauge shows where a value sits between a lower and
/// upper bound — with an optional label, current-value label, and
/// minimum/maximum bound labels.
///
/// A gauge is display-only: it takes no focus and has no interaction.
///
/// ## Visual output
///
/// The default (``GaugeStyle/linearCapacity``) is a shaded horizontal meter —
/// deliberately distinct from ``ProgressView``'s solid bar and ``Slider``'s
/// knob-on-a-rail:
///
/// ```
/// CPU                                   42%
/// 0 ▓▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░░░░░░░░░░░░░░░░░ 100
/// ```
///
/// - **Line 1** (when a label or current-value label is present): the label
///   left-aligned, the current-value label right-aligned. Where the two do not
///   fit, the label is shortened with an ellipsis and the current value keeps
///   its width.
/// - **Line 2**: the minimum-value label, the bar, and the maximum-value label.
///   The bound labels are left out where they would leave the bar fewer than
///   three cells.
///
/// Other styles are selected with ``View/gaugeStyle(_:)`` — see
/// ``GaugeStyle`` for the linear, accessory-linear and circular variants.
///
/// ## Examples
///
/// ```swift
/// Gauge(value: 0.42) { Text("CPU") }
///
/// Gauge(value: 0.7) { Text("Load") }
///     .gaugeStyle(.accessoryCircular)
///
/// Gauge(value: bpm, in: 60...180) {
///     Text("Heart rate")
/// } currentValueLabel: {
///     Text("\(Int(bpm)) BPM")
/// } minimumValueLabel: {
///     Text("60")
/// } maximumValueLabel: {
///     Text("180")
/// }
/// ```
nonisolated public struct Gauge<Label: View, CurrentValueLabel: View, BoundsLabel: View, MarkedValueLabels: View>: View {
    /// The normalised position of the value within its bounds (0.0–1.0).
    let fraction: Double

    /// Whether the bounds reach below zero, so a value may come with a minus:
    /// a read-out keeps its cell (``OpticalReadout``).
    let goesBelowZero: Bool

    /// The label describing what the gauge measures.
    let label: Label

    /// The label showing the current value (right-aligned above the bar).
    let currentValueLabel: CurrentValueLabel?

    /// The label for the lower bound (left of the bar).
    let minimumValueLabel: BoundsLabel?

    /// The label for the upper bound (right of the bar).
    let maximumValueLabel: BoundsLabel?

    /// Views each describing a particular value of the gauge. Kept and not
    /// drawn: SwiftUI documents that its gauge "ignores this parameter", and
    /// no built-in style draws marks.
    let markedValueLabels: MarkedValueLabels?

    @MainActor public var body: some View {
        _GaugeCore(
            fraction: fraction,
            goesBelowZero: goesBelowZero,
            label: label,
            currentValueLabel: currentValueLabel,
            minimumValueLabel: minimumValueLabel,
            maximumValueLabel: maximumValueLabel
        )
    }
}

// MARK: - Initializers

extension Gauge {
    /// Creates a gauge with a label, current-value label, bound labels, and
    /// marked-value labels.
    ///
    /// - Parameters:
    ///   - value: The value to show.
    ///   - bounds: The range the value sits within (default `0...1`).
    ///   - label: A view describing what the gauge measures.
    ///   - currentValueLabel: A view showing the current value.
    ///   - minimumValueLabel: A view labelling the lower bound.
    ///   - maximumValueLabel: A view labelling the upper bound.
    ///   - markedValueLabels: Tagged views each describing a particular value.
    ///     Ignored, as SwiftUI documents its own gauge ignoring them.
    public init<V: BinaryFloatingPoint>(
        value: V,
        in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
        @ViewBuilder minimumValueLabel: () -> BoundsLabel,
        @ViewBuilder maximumValueLabel: () -> BoundsLabel,
        @ViewBuilder markedValueLabels: () -> MarkedValueLabels
    ) {
        self.fraction = Self.normalized(value: value, in: bounds)
        self.goesBelowZero = bounds.lowerBound < 0
        self.label = label()
        self.currentValueLabel = currentValueLabel()
        self.minimumValueLabel = minimumValueLabel()
        self.maximumValueLabel = maximumValueLabel()
        self.markedValueLabels = markedValueLabels()
    }
}

extension Gauge where BoundsLabel == EmptyView {
    /// Creates a gauge with a label, a current-value label, and marked-value
    /// labels.
    ///
    /// - Parameters:
    ///   - value: The value to show.
    ///   - bounds: The range the value sits within (default `0...1`).
    ///   - label: A view describing what the gauge measures.
    ///   - currentValueLabel: A view showing the current value.
    ///   - markedValueLabels: Tagged views each describing a particular value.
    ///     Ignored, as SwiftUI documents its own gauge ignoring them.
    public init<V: BinaryFloatingPoint>(
        value: V,
        in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
        @ViewBuilder markedValueLabels: () -> MarkedValueLabels
    ) {
        self.fraction = Self.normalized(value: value, in: bounds)
        self.goesBelowZero = bounds.lowerBound < 0
        self.label = label()
        self.currentValueLabel = currentValueLabel()
        self.minimumValueLabel = nil
        self.maximumValueLabel = nil
        self.markedValueLabels = markedValueLabels()
    }
}

extension Gauge where MarkedValueLabels == EmptyView {
    /// Creates a gauge with a label, current-value label, and bound labels.
    ///
    /// - Parameters:
    ///   - value: The value to show.
    ///   - bounds: The range the value sits within (default `0...1`).
    ///   - label: A view describing what the gauge measures.
    ///   - currentValueLabel: A view showing the current value.
    ///   - minimumValueLabel: A view labelling the lower bound.
    ///   - maximumValueLabel: A view labelling the upper bound.
    public init<V: BinaryFloatingPoint>(
        value: V,
        in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
        @ViewBuilder minimumValueLabel: () -> BoundsLabel,
        @ViewBuilder maximumValueLabel: () -> BoundsLabel
    ) {
        self.fraction = Self.normalized(value: value, in: bounds)
        self.goesBelowZero = bounds.lowerBound < 0
        self.label = label()
        self.currentValueLabel = currentValueLabel()
        self.minimumValueLabel = minimumValueLabel()
        self.maximumValueLabel = maximumValueLabel()
        self.markedValueLabels = nil
    }
}

extension Gauge where BoundsLabel == EmptyView, MarkedValueLabels == EmptyView {
    /// Creates a gauge with a label and a current-value label.
    ///
    /// - Parameters:
    ///   - value: The value to show.
    ///   - bounds: The range the value sits within (default `0...1`).
    ///   - label: A view describing what the gauge measures.
    ///   - currentValueLabel: A view showing the current value.
    public init<V: BinaryFloatingPoint>(
        value: V,
        in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> CurrentValueLabel
    ) {
        self.fraction = Self.normalized(value: value, in: bounds)
        self.goesBelowZero = bounds.lowerBound < 0
        self.label = label()
        self.currentValueLabel = currentValueLabel()
        self.minimumValueLabel = nil
        self.maximumValueLabel = nil
        self.markedValueLabels = nil
    }
}

extension Gauge where CurrentValueLabel == EmptyView, BoundsLabel == EmptyView, MarkedValueLabels == EmptyView {
    /// Creates a gauge with only a label.
    ///
    /// - Parameters:
    ///   - value: The value to show.
    ///   - bounds: The range the value sits within (default `0...1`).
    ///   - label: A view describing what the gauge measures.
    public init<V: BinaryFloatingPoint>(
        value: V,
        in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> Label
    ) {
        self.fraction = Self.normalized(value: value, in: bounds)
        self.goesBelowZero = bounds.lowerBound < 0
        self.label = label()
        self.currentValueLabel = nil
        self.minimumValueLabel = nil
        self.maximumValueLabel = nil
        self.markedValueLabels = nil
    }
}

extension Gauge
where Label == Text, CurrentValueLabel == EmptyView, BoundsLabel == EmptyView, MarkedValueLabels == EmptyView {
    /// Creates a gauge with a localised title.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for text describing what the gauge measures.
    ///   - value: The value to show.
    ///   - bounds: The range the value sits within (default `0...1`).
    public init<V: BinaryFloatingPoint>(
        _ titleKey: LocalizedStringKey,
        value: V,
        in bounds: ClosedRange<V> = 0...1
    ) {
        self.init(value: value, in: bounds) { Text(titleKey) }
    }

    /// Creates a gauge with a string title, displayed as written.
    ///
    /// - Parameters:
    ///   - title: A string describing what the gauge measures.
    ///   - value: The value to show.
    ///   - bounds: The range the value sits within (default `0...1`).
    @_disfavoredOverload
    public init<S: StringProtocol, V: BinaryFloatingPoint>(
        _ title: S,
        value: V,
        in bounds: ClosedRange<V> = 0...1
    ) {
        self.init(value: value, in: bounds) { Text(String(title)) }
    }
}

// MARK: - Normalization Helper

@MainActor extension Gauge {
    /// Normalizes a value within bounds to a 0.0–1.0 fraction, clamping.
    nonisolated static func normalized<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V>) -> Double {
        let lower = Double(bounds.lowerBound)
        let upper = Double(bounds.upperBound)
        let current = Double(value)
        guard upper > lower, !current.isNaN else { return 0 }
        guard current > lower else { return 0 }
        guard current < upper else { return 1 }
        let span = upper - lower
        if span.isFinite {
            return min(1, max(0, (current - lower) / span))
        }
        // Wide finite bounds (e.g. `-1e308...1e308`) overflow `upper - lower`
        // to `+.infinity`, turning `(current - lower) / span` into `0` or `NaN`.
        let halfSpan = upper * 0.5 - lower * 0.5
        if halfSpan.isFinite, halfSpan > 0 {
            return min(1, max(0, (current * 0.5 - lower * 0.5) / halfSpan))
        }
        return lower.isInfinite && upper.isFinite ? 1 : 0
    }
}

// MARK: - Internal Core View

/// Child-identity indices for `_GaugeCore`'s four caller-supplied label
/// slots. File scope: a generic type cannot hold static storage.
private enum GaugeLabelSlot: Int {
    case label = 0
    case currentValue = 1
    case minimumValue = 2
    case maximumValue = 3
}

/// Internal view that renders the gauge: an optional label line above a bar
/// flanked by optional bound labels.
private struct _GaugeCore<Label: View, CurrentValueLabel: View, BoundsLabel: View>: View, Renderable, Layoutable {
    let fraction: Double
    let goesBelowZero: Bool
    let label: Label
    let currentValueLabel: CurrentValueLabel?
    let minimumValueLabel: BoundsLabel?
    let maximumValueLabel: BoundsLabel?

    var body: Never {
        fatalError("_GaugeCore renders via Renderable")
    }

    /// A linear gauge fills the available width; a circular gauge hugs its dial
    /// and value. Either way the height is the label line (when present) plus
    /// the indicator row. Reporting this directly (rather than rendering to
    /// measure) keeps `sizeThatFits` and `renderToBuffer` in agreement.
    ///
    /// A custom ``GaugeStyle`` draws an ordinary view, so it is measured as one.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let style = context.environment.gaugeStyle
        guard let shape = style.builtInShape else {
            return style.makeSize(
                configuration: configuration(), proposal: proposal, context: context)
        }
        if case .linear = shape {
            let width = proposal.width ?? context.availableWidth
            // Grounded into the context, as a progress bar's is: the label
            // wraps at the width the gauge is drawn at, not the row's.
            var context = context
            context.availableWidth = width
            let height = labelLines(width: width, context: context).count + 1
            // Greedy, so no ideal width of its own (`fillingWidth(proposal:)`);
            // the label line is still laid out across the offer.
            return ViewSize(
                width: context.fillingWidth(proposal: proposal), height: height,
                isWidthFlexible: true, isHeightFlexible: false)
        }
        let size = circularSize(shape: shape, context: context)
        return ViewSize(
            width: size.width, height: size.height, isWidthFlexible: false, isHeightFlexible: false)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let palette = context.environment.palette
        let style = context.environment.gaugeStyle
        // The built-in styles render procedurally (a `TrackRenderer` bar, or the
        // ring dial); a custom `GaugeStyle` renders through its `makeBody`.
        guard let shape = style.builtInShape else {
            return style.makeBuffer(configuration: configuration(), context: context)
        }
        switch shape {
        case .tinyDial:
            return renderCircularTiny(palette: palette, context: context)
        case .ring(let capacity):
            return renderCircularDial(capacity: capacity, palette: palette, context: context)
        case .linear(let trackStyle):
            let width = context.availableWidth
            var lines = labelLines(width: width, context: context)
            let barRow = lines.count
            let bar = renderBarLine(
                width: width, trackStyle: trackStyle, palette: palette, context: context)
            lines.append(bar.line)
            var buffer = FrameBuffer(lines: lines)
            buffer.opacityRegions += bar.claims.map { $0.shifted(byX: 0, y: barRow) }
            return buffer
        }
    }

    /// The gauge's properties, for a custom ``GaugeStyle``'s
    /// ``GaugeStyle/makeBody(configuration:)``.
    ///
    /// Absent labels arrive as `nil` rather than as an `EmptyView`, matching
    /// SwiftUI: a gauge built without a current-value label has
    /// `configuration.currentValueLabel == nil`, which is what lets a style lay
    /// out around the labels it actually has instead of reserving a row for one
    /// that draws nothing. `label` is not optional in SwiftUI either, so a
    /// label-less gauge passes an empty one.
    ///
    /// Unlike the built-in renderings, the labels are not drawn under
    /// ``GaugeLabelSlot`` child identities here — a custom body places them
    /// itself, so they take their identity from where it puts them, as any other
    /// view does. Nothing collides: `_GaugeCore` keeps no `@State` of its own at
    /// its identity, so the style's body may use index 0 there.
    private func configuration() -> GaugeStyleConfiguration {
        func erase<V: View>(_ view: V?) -> AnyView? {
            guard let view, !(view is EmptyView) else { return nil }
            return AnyView(view)
        }
        return GaugeStyleConfiguration(
            value: fraction,
            label: erase(label) ?? AnyView(EmptyView()),
            currentValueLabel: erase(currentValueLabel),
            minimumValueLabel: erase(minimumValueLabel),
            maximumValueLabel: erase(maximumValueLabel), goesBelowZero: goesBelowZero)
    }

    // MARK: - Rendering

    // The collision class 778699f5 closed and 6ab904e7 carried to
    // ProgressView's two labels; these sites were missed instances.
    /// Renders a label view to its first line, or `""` for an `EmptyView` /
    /// absent label.
    ///
    /// The render happens under the slot's OWN child identity, not the core's.
    /// The four labels are caller-supplied `@ViewBuilder` content, and at one
    /// identity a composite label's first `@State` binds
    /// `StateKey(coreIdentity, 0)` — the same key for all four: a matching
    /// type silently shares one box, and a mismatched one makes
    /// `storage(for:)` replace the box every render, so both labels read
    /// their defaults every frame. `minimumValueLabel` and `maximumValueLabel` are the same
    /// generic parameter, so the type could never have told them apart — the
    /// slot index is what does.
    private func inlineText<V: View>(
        _ view: V?, slot: GaugeLabelSlot, context: RenderContext
    ) -> String {
        labelRows(view, slot: slot, context: context).first ?? ""
    }

    /// Every line of a label view, under its slot's identity (``inlineText(_:slot:context:)``).
    private func labelRows<V: View>(
        _ view: V?, slot: GaugeLabelSlot, context: RenderContext
    ) -> [String] {
        guard let view, !(view is EmptyView) else { return [] }
        let slotContext = context.withChildIdentity(
            erasedType: type(of: view), index: slot.rawValue)
        return TUIView.renderToBuffer(view, context: slotContext).lines
    }

    /// The label's lines (label left, current-value right of the first), none
    /// where nothing shows — so a blank label doesn't push the bar down.
    private func labelLines(width: Int, context: RenderContext) -> [String] {
        // The caption goes under `.labelsHidden()`; the bound and current-value
        // labels stay, being readouts of the value rather than names for it.
        // See the same split in `ProgressView.labelLines`.
        let caption =
            context.environment.controlLabelsAreHidden
            ? [] : labelRows(label, slot: .label, context: CaptionValueLine.context(context))
        let valueText = inlineText(currentValueLabel, slot: .currentValue, context: context)
        return CaptionValueLine.lines(caption: caption, value: valueText, width: width)
    }

    // Hunt REST-4: the over-wide row cut the maximum label.
    /// The bar line: `min bar max`, with the bar taking whatever width the
    /// bound labels leave. Where they would leave it fewer than
    /// `gaugeMinimumLabelledBarWidth` cells, both are left out and the bar
    /// takes the row: the row used to run past the gauge's width, and a stack
    /// cut the maximum label to its first figures.
    /// - Returns: The line, and the bar's claims already shifted past the minimum
    ///   label — the offset is known only here, and re-deriving `minPart` in the
    ///   caller is exactly the divergence one function per rule exists to prevent.
    private func renderBarLine(
        width: Int, trackStyle: TrackStyle, palette: any Palette, context: RenderContext
    ) -> (line: String, claims: [OpacityRegion]) {
        let minText = inlineText(minimumValueLabel, slot: .minimumValue, context: context)
        let maxText = inlineText(maximumValueLabel, slot: .maximumValue, context: context)
        var minPart = minText.strippedLength > 0 ? minText + " " : ""
        var maxPart = maxText.strippedLength > 0 ? " " + maxText : ""
        if minPart.strippedLength + maxPart.strippedLength + gaugeMinimumLabelledBarWidth > width {
            minPart = ""
            maxPart = ""
        }
        let barWidth = max(1, width - minPart.strippedLength - maxPart.strippedLength)
        let fill = TrackFill(environment: context.environment, palette: palette)
        let bar = TrackRenderer.render(
            fraction: fraction,
            width: barWidth,
            style: trackStyle,
            fillColor: fill.colour,
            backgroundColor: palette.foregroundTertiary,
            accentColor: palette.accent,
            fillScaling: context.environment.trackFillGradientScaling,
            backgroundScaling: context.environment.trackBackgroundGradientScaling,
            fillRamp: fill.ramp,
            palette: palette,
            ascii: context.textSpelling.isASCII,
            graphics: context.gradientGraphics(token: "track-\(context.identity.path)")
        )
        return (
            minPart + bar.text + maxPart,
            bar.claims.map { $0.shifted(byX: minPart.strippedLength, y: 0) })
    }

    // MARK: - Circular rendering

    /// The tiny circular dial: a single pie glyph beside the current value, with
    /// the label (if any) on the row below.
    private func renderCircularTiny(palette: any Palette, context: RenderContext) -> FrameBuffer {
        // Through `ClaimingRow` rather than `colorize` directly, so a translucent
        // `.tint` states its opaque spelling and sends its alpha up as a region —
        // this dial is one of the four emit sites §31.4 found bypassing
        // `TrackRenderer` entirely.
        var row = ClaimingRow()
        // A gradient tint: the ramp's colour at the value.
        let ink = TrackFill(environment: context.environment, palette: palette).ramp?.color(at: fraction) ?? palette.accent
        row.append(
            String(GaugePieDial.glyph(for: fraction, ascii: context.textSpelling.isASCII)), cells: 1, ink: ink)
        let valueText = inlineText(currentValueLabel, slot: .currentValue, context: context)
        if valueText.strippedLength > 0 {
            row.skip(cells: 1)
            row.appendFinished(valueText, cells: valueText.strippedLength)
        }
        var lines = [row.text]
        let labelText = context.environment.controlLabelsAreHidden
            ? ""
            : inlineText(label, slot: .label, context: context)
        if labelText.strippedLength > 0 {
            lines.append(labelText)
        }
        var buffer = FrameBuffer(lines: lines)
        buffer.opacityRegions += row.claims
        return buffer
    }

    /// The full ring dial: a rounded box whose border is the gauge track and
    /// whose centre holds the value. For `capacity` the border fills clockwise
    /// from the top-left, proportional to the value; otherwise a single bright
    /// cell marks the value's position on the ring. The label (if any) sits
    /// below. Uses more space than the tiny dial, for clarity.
    private func renderCircularDial(
        capacity: Bool, palette: any Palette, context: RenderContext
    ) -> FrameBuffer {
        let valueText = inlineText(currentValueLabel, slot: .currentValue, context: context)
        let readout = OpticalReadout(valueText.stripped)
        // Fixed interior width so the dial never resizes as the value changes
        // ("67%" and "100%" both fit); only an unusually wide value grows it.
        let inner = max(gaugeCircularInnerWidth, readout.width(reservingLead: reservedLead))
        let dim = palette.foregroundTertiary
        let accent = palette.accent

        // Border glyphs per cell of the 3×(inner+2) box.
        func edge(_ leading: Character, _ fill: Character, _ trailing: Character) -> [Character] {
            var row = [leading]
            row += repeatElement(fill, count: inner)
            row.append(trailing)
            return row
        }
        var glyphs: [[Character]] = [edge("╭", "─", "╮"), edge("│", " ", "│"), edge("╰", "─", "╯")]
        // A centred break at the bottom edge shows where the ring starts and
        // ends. It is one cell when the ring's width (inner + 2) is odd and two
        // when it is even; since inner + 2 shares inner's parity, that is:
        let gapCells = inner.isMultiple(of: 2) ? 2 : 1
        let gapStart = 1 + (inner - gapCells) / 2  // symmetric: same parity as inner
        let gapCols = Set(gapStart..<(gapStart + gapCells))
        for col in gapCols { glyphs[2][col] = " " }

        // Perimeter cells in the order a SPEEDOMETER sweeps: starting at the
        // arc's most counter-clockwise cell — just left of the bottom-centre
        // break — and progressing clockwise all the way around to the cell
        // just right of the break. The break itself is excluded, so the fill
        // arc and the position marker never land on a gap cell and the ring
        // visibly opens there.
        var perimeter: [(r: Int, c: Int)] = []
        for col in stride(from: gapStart - 1, through: 0, by: -1) {
            perimeter.append((2, col))  // bottom-left arc: break → corner
        }
        perimeter.append((1, 0))  // left side, upward
        for col in 0...(inner + 1) { perimeter.append((0, col)) }  // top L→R
        perimeter.append((1, inner + 1))  // right side, downward
        for col in stride(from: inner + 1, through: gapStart + gapCells, by: -1) {
            perimeter.append((2, col))  // bottom-right arc: corner → break
        }

        // Which perimeter cells are "on" (accent): a filled arc for capacity,
        // a single marker for position.
        var isOn = [Bool](repeating: false, count: perimeter.count)
        if capacity {
            let filled = Int(clamping: (fraction * Double(perimeter.count)).rounded())
            for index in 0..<min(filled, perimeter.count) { isOn[index] = true }
        } else {
            let marker = Int(clamping: (fraction * Double(perimeter.count - 1)).rounded())
            isOn[min(max(0, marker), perimeter.count - 1)] = true
        }
        // A gradient tint runs along the sweep, its first stop at the start, as
        // SwiftUI's `.accessoryCircular` draws one: lit cells in it, the rest in
        // it faintly, as SwiftUI's capacity ring draws its unfilled track.
        // (SwiftUI's capacity ring runs the ramp the other way round, its last
        // stop at the start — measured; not copied.)
        let ramp = TrackFill(environment: context.environment, palette: palette).ramp
        var colorAt: [String: Color] = [:]
        for (index, cell) in perimeter.enumerated() {
            let colour: Color
            if let ramp {
                let along = ramp.color(at: perimeter.count > 1 ? Double(index) / Double(perimeter.count - 1) : 0)
                colour = isOn[index] ? along : along.mix(with: palette.background, by: TrackFill.unlitRampFade)
            } else {
                colour = isOn[index] ? accent : dim
            }
            colorAt["\(cell.r),\(cell.c)"] = colour
        }
        // Without colour, or where the accent draws as the ring's grey at the
        // terminal's depth, the lit cells say so by their glyph: otherwise the
        // ring was the same at every value, and one with no value label said
        // nothing at all.
        if context.statesWithoutColor || context.drawsAsResting(accent, dim) {
            GaugeRingGlyphs.light(&glyphs, along: perimeter, isOn: isOn, ascii: context.textSpelling.isASCII)
        }

        var lines: [String] = []
        var claims: [OpacityRegion] = []
        for row in 0..<3 {
            // The middle row is assembled by CELLS, not grid columns. The glyph
            // grid holds one Character per column, and the ring's own glyphs
            // are all one cell wide — but the VALUE is arbitrary text, and a
            // wide character (CJK, emoji, a fun unit) in it occupies two cells
            // in one column, shoving the right wall out of the ring. `inner`
            // and `leftPad` are already cell counts (`strippedLength` sums
            // terminal widths), so composing wall + pad + value + wall directly
            // keeps all three rows the same visible width.
            var drawn = ClaimingRow()
            if row == 1 {
                let stripped = valueText.stripped
                // Centred, as SwiftUI's ring centres its value (the owner,
                // 2026-10-27, over the right-aligned read-out of 7b84b4f73); an
                // odd cell over goes to the right, as `.center` puts it. Centred
                // by its figures, its sign and degree or percent sign hanging
                // either side (``OpticalReadout``).
                let start = readout.start(in: inner, reservingLead: reservedLead)
                let spare = max(0, inner - valueText.strippedLength - start)
                func wall(_ col: Int) {
                    drawn.append(
                        String(glyphs[1][col]), cells: 1, ink: colorAt["1,\(col)"])
                }
                wall(0)
                drawn.skip(cells: start)
                if !stripped.isEmpty {
                    drawn.append(
                        stripped, cells: valueText.strippedLength, ink: palette.foreground)
                }
                drawn.skip(cells: spare)
                wall(inner + 1)
            } else {
                for col in 0...(inner + 1) {
                    drawn.append(
                        String(glyphs[row][col]), cells: 1, ink: colorAt["\(row),\(col)"])
                }
            }
            claims += drawn.claims.map { $0.shifted(byX: 0, y: row) }
            lines.append(drawn.text)
        }
        // The label centred under the ring, or the ring over a wider label, as
        // SwiftUI stacks the two: centred on one another.
        let labelText = context.environment.controlLabelsAreHidden
            ? ""
            : inlineText(label, slot: .label, context: context)
        let ringWidth = inner + 2
        let labelWidth = labelText.strippedLength
        let ringIndent = max(0, labelWidth - ringWidth) / 2
        if ringIndent > 0 {
            let indent = String(repeating: " ", count: ringIndent)
            lines = lines.map { indent + $0 }
            claims = claims.map { $0.shifted(byX: ringIndent, y: 0) }
        }
        if labelWidth > 0 {
            lines.append(String(repeating: " ", count: max(0, ringWidth - labelWidth) / 2) + labelText)
        }
        var buffer = FrameBuffer(lines: lines)
        buffer.opacityRegions += claims
        return buffer
    }

    /// The cells a ring's read-out keeps before its figures for a minus that
    /// may come: one where the bounds go below zero.
    private var reservedLead: Int { goesBelowZero ? 1 : 0 }

    /// The natural size of a circular gauge (kept in step with the renderers).
    private func circularSize(shape: GaugeShape, context: RenderContext) -> (width: Int, height: Int) {
        let valueText = inlineText(currentValueLabel, slot: .currentValue, context: context)
        let valueWidth = valueText.strippedLength
        let labelWidth = context.environment.controlLabelsAreHidden
            ? 0
            : inlineText(label, slot: .label, context: context).strippedLength
        if shape == .tinyDial {
            let rowWidth = valueWidth > 0 ? 1 + 1 + valueWidth : 1  // dial + space + value
            return (max(1, max(rowWidth, labelWidth)), labelWidth > 0 ? 2 : 1)
        }
        // Ring dial: a 3-row box of width inner+2, plus a label row. Mirrors
        // renderCircularDial's fixed interior width so measure == render.
        let inner = max(
            gaugeCircularInnerWidth, OpticalReadout(valueText.stripped).width(reservingLead: reservedLead))
        let width = max(inner + 2, labelWidth)
        return (width, labelWidth > 0 ? 4 : 3)
    }
}

/// The fewest cells a linear gauge's bar keeps beside its bound labels; with
/// less, the labels leave the row. A free constant because `_GaugeCore` is
/// generic (which can't hold a static stored property).
private let gaugeMinimumLabelledBarWidth = 3

/// The fixed interior width of the ring dial, sized so the widest common value
/// ("100%") always fits and the dial never resizes as the value changes. A free
/// constant because `_GaugeCore` is generic (which can't hold a static stored
/// property).
private let gaugeCircularInnerWidth = 4

/// The pie glyphs a circular gauge dial fills through, and the nearest one for
/// a fraction. A free helper because `_GaugeCore` is generic (which can't hold
/// a static stored property).
private enum GaugePieDial {
    /// 0 % / 25 % / 50 % / 75 % / 100 %.
    static let glyphs: [Character] = ["○", "◔", "◑", "◕", "●"]

    /// The same five where text is spelled in ASCII (`TUI_PLAIN_TEXT`): more ink
    /// for more of the dial, as the `.shade` spinner's ASCII frames run. Folded
    /// at output the quarters have no shape and were blank, and `○` and `●` are
    /// both `o`, so an empty dial and a full one read alike.
    static let asciiGlyphs: [Character] = [".", ":", "+", "*", "#"]

    static func glyph(for fraction: Double, ascii: Bool = false) -> Character {
        let index = min(glyphs.count - 1, max(0, Int(clamping: (fraction * 4).rounded())))
        return (ascii ? asciiGlyphs : glyphs)[index]
    }
}

/// A ring dial's lit cells where they are told apart by glyph rather than
/// colour (``RenderContext/statesWithoutColor``): each light line's heavy one,
/// and in ASCII, where the two fold alike, `=` along the top and bottom and `#`
/// elsewhere. A free helper because `_GaugeCore` is generic.
private enum GaugeRingGlyphs {
    /// `glyphs` with each cell of `perimeter` that `isOn` in its lit form.
    static func light(
        _ glyphs: inout [[Character]], along perimeter: [(r: Int, c: Int)], isOn: [Bool], ascii: Bool
    ) {
        for (index, cell) in perimeter.enumerated() where isOn[index] {
            glyphs[cell.r][cell.c] = lit(glyphs[cell.r][cell.c], ascii: ascii)
        }
    }

    static func lit(_ glyph: Character, ascii: Bool) -> Character {
        if ascii { return glyph == "─" ? "=" : "#" }
        switch glyph {
        case "╭": return "┏"
        case "╮": return "┓"
        case "╰": return "┗"
        case "╯": return "┛"
        case "─": return "━"
        case "│": return "┃"
        default: return glyph
        }
    }
}

// MARK: - From a Configuration

extension Gauge
where Label == AnyView, CurrentValueLabel == AnyView, BoundsLabel == AnyView, MarkedValueLabels == EmptyView {
    /// A gauge drawing what a configuration describes — the body of a built-in
    /// ``GaugeStyle``, for a style that composes one. The labels a configuration
    /// leaves `nil` stay absent.
    init(_ configuration: GaugeStyleConfiguration) {
        self.init(
            fraction: configuration.value,
            goesBelowZero: configuration.goesBelowZero,
            label: configuration.label,
            currentValueLabel: configuration.currentValueLabel,
            minimumValueLabel: configuration.minimumValueLabel,
            maximumValueLabel: configuration.maximumValueLabel,
            markedValueLabels: nil)
    }
}
