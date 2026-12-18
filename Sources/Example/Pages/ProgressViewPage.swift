//  🖥️ TUI — A Terminal UI framework for Swift
//  ProgressViewPage.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Observation
import TUI

/// The demo's determinate pace: **1% every half-second**, so 0 to 1 over 50 s.
///
/// The update rate is the DATA's rate, not a frame rate, and that is the whole
/// point of the number. A bar sixty cells wide advances one cell every 0.83 s at
/// this pace, so ticking ten times a second would draw nine identical screens
/// out of every ten — and each of those is a full render of the page. A
/// determinate bar should be advanced when its value changes, and no more often.
private enum DemoProgress {
    static let interval: Duration = .milliseconds(500)

    /// How many steps make a full sweep.
    ///
    /// A COUNT rather than a `Double` step, because 0.01 is not exact in binary
    /// and a hundred additions of it come to 1.0000000000000007 — past the wrap
    /// test, so the demo reset one step early and never once showed 100%. The
    /// fraction is `Double(step) / Double(steps)` instead, which hits both ends
    /// exactly.
    static let steps = 100
}

/// Holds the determinate demo's step count in its own observable model so only
/// the determinate and gauge child sections observe 500 ms ticks — leaving
/// `ProgressViewPage.body` and the ten indeterminate bars untouched.
@MainActor
@Observable
private final class DemoProgressClock {
    var step = 0
    var fraction: Double { Double(step) / Double(DemoProgress.steps) }

    func advance() {
        step = (step + 1) % (DemoProgress.steps + 1)
    }
}

/// Progress-view demo page.
///
/// Shows ``ProgressView`` in its determinate (a known fraction) and
/// indeterminate (no known total) modes, across every built-in style.
struct ProgressViewPage: View {
    @State private var demoClock = DemoProgressClock()

    /// The determinate track styles the top "Determinate" section cycles
    /// through with the `s` shortcut. The "Determinate styles" section below
    /// shows the full catalogue in parallel and is unaffected by this.
    private static let cyclableStyles: [(name: String, style: TrackStyle)] = [
        ("block", .block),
        ("blockFine", .blockFine),
        ("shade", .shade),
        ("bar", .bar),
        ("dot", .dot),
        ("braille", .braille),
    ]

    /// Which style the top "Determinate" section is currently showing.
    @State private var determinateStyleIndex = 0

    /// Whether the gradient rows below measure their ramp across the whole bar
    /// (the default, so a colour always marks the same value) or across the
    /// lit part (so it follows the fill). Watch `shadeRamp(g)` as it changes.
    @State private var gradientScaling = TrackGradientScaling.track

    /// Whether ramps on this page go to the terminal as PICTURES where it
    /// draws them — the block tracks, the indeterminate `gradient` motion —
    /// or as cells. Greyed on a terminal with no graphics, where it is moot.
    @State private var gradientGraphics = true

    /// Whether the gradient-editor dialog is up.
    @State private var editingGradient = false

    /// The `gradient(c)` row's stops, persisted across sessions as
    /// comma-separated hex (the editor's changes survive relaunch, like the
    /// track-style editor's selections). Default: the teal → violet demo.
    @AppStorage("progressDemo.gradientStops")
    private var gradientStopsRaw = "3CC8BE,506EF0,AA46DC"

    /// The indeterminate catalogue's speed, as an `IndeterminateSpeedChoice`
    /// name, and its bars' width in cells, persisted like the stops above.
    @AppStorage("progress.indeterminateSpeed") private var indeterminateSpeed = IndeterminateSpeedChoice.automatic.rawValue
    @AppStorage("progress.indeterminateWidth") private var indeterminateWidth = IndeterminateCatalogueWidth.standard

    /// The persisted stops decoded to colours (invalid entries dropped; fewer
    /// than two falls back to the default so the row always shows a gradient).
    private var gradientStops: Gradient {
        GradientStopsCodec.decode(
            gradientStopsRaw,
            fallback: Gradient(colors: [
                .rgb(60, 200, 190), .rgb(80, 110, 240), .rgb(170, 70, 220),
            ]))
    }

    /// The editor's binding: decodes on read, re-encodes on write.
    private var gradientStopsBinding: Binding<Gradient> {
        Binding(
            get: { gradientStops },
            set: { gradientStopsRaw = GradientStopsCodec.encode($0) })
    }

    /// Decides whether the Determinate and Indeterminate sections sit
    /// side-by-side (wide terminals) or stack (narrow). An explicit width
    /// check rather than `ViewThatFits`: both sections hold width-flexible
    /// bars, and flexible content always "fits" whatever is proposed, so
    /// `ViewThatFits` would never reject the side-by-side variant.
    @Environment(\.terminalWidth) private var terminalWidth

    /// Advances ``demoFraction`` on its own, so the determinate bars keep
    /// moving whatever else is (or is not) driving renders. Cancelled
    /// automatically when the page goes away.
    private func runDemoProgress() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: DemoProgress.interval)
            guard !Task.isCancelled else { return }
            demoClock.advance()
        }
    }

    var body: some View {
        let current = Self.cyclableStyles[determinateStyleIndex]
        LazyVStack(alignment: .leading, spacing: 1) {

            // Two columns of the same shape: each mode, then that mode's
            // catalogue of styles directly under it.
            //
            // A wider threshold than the `>= 80` this took when only the two
            // top sections were side by side. Those hold width-flexible bars
            // and shrink to whatever column they are given; the catalogues
            // below them are fixed-width rows (24 cells for a determinate bar,
            // 36 for an indeterminate one) and cannot.
            if terminalWidth >= Self.twoColumnWidth {
                HStack(alignment: .top, spacing: 2) {
                    ProgressDeterminateColumn(
                        clock: demoClock, topStyle: current.style,
                        gradientScaling: $gradientScaling,
                        gradientGraphics: $gradientGraphics)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        ProgressIndeterminateSection()
                            .equatable()
                        ProgressIndeterminateStylesSection(
                            speedValue: indeterminateSpeed,
                            widthValue: indeterminateWidth,
                            indeterminateSpeed: $indeterminateSpeed,
                            indeterminateWidth: $indeterminateWidth,
                            editingGradient: $editingGradient,
                            gradientStops: gradientStops
                        )
                        .equatable()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ProgressDeterminateColumn(
                    clock: demoClock, topStyle: current.style,
                    gradientScaling: $gradientScaling,
                    gradientGraphics: $gradientGraphics)
                ProgressIndeterminateSection()
                    .equatable()
                ProgressIndeterminateStylesSection(
                    speedValue: indeterminateSpeed,
                    widthValue: indeterminateWidth,
                    indeterminateSpeed: $indeterminateSpeed,
                    indeterminateWidth: $indeterminateWidth,
                    editingGradient: $editingGradient,
                    gradientStops: gradientStops
                )
                .equatable()
            }

            // Build-your-own TrackConfiguration: every ingredient the named
            // presets are made of, applied live to a determinate bar.
            DemoSection("page.trackEditor.section") {
                TrackStyleEditor(preview: .progress)
            }

            // …and its twin for the other mode. The catalogue above shows what
            // the five named animations look like; this is what they are made
            // of, and every one of them is a preset of what these controls
            // build.
            DemoSection("page.indeterminateEditor.section") {
                IndeterminateStyleEditor()
            }

            ProgressGaugeSection(clock: demoClock)

            Spacer()
        }
        .gradientGraphics(gradientGraphics)
        .scrollableDemoPage()
        .task {
            await runDemoProgress()
        }
        .modal(isPresented: $editingGradient) {
            GradientEditorPanel(
                "page.progressView.gradientTitle",
                gradient: gradientStopsBinding,
                isPresented: $editingGradient)
        }
        .navigationTitle("menu.item.progress")
        // A page that declares status items declares the WHOLE bar — the app's
        // own "⎋ back" is replaced rather than merged with, which is why every
        // other page that has items of its own re-states it (Containers, Text
        // Input, both Image pages). This one did not, so its bar was the only
        // one in the app that did not say how to leave. Informational, with no
        // action: Escape is still handled above this page, which is why the key
        // worked all along and only the label was missing.
        //
        // Cycles only the top "Determinate" section's style; the style
        // catalogues below stay put.
        .statusBarItems {
            StatusBarItem(shortcut: Shortcut.escape, label: "status.back")
            StatusBarItem(shortcut: "s", label: "\(L("page.progressView.styleLabel")): \(current.name)") {
                determinateStyleIndex =
                    (determinateStyleIndex + 1) % Self.cyclableStyles.count
            }
        }
    }

    /// How wide the terminal has to be for the two catalogues to sit side
    /// by side. Their rows are fixed-width, so below this they stack rather
    /// than clip.
    private static let twoColumnWidth = 106
}

// MARK: - Determinate & Gauge Child Views (sole observers of DemoProgressClock)

private struct ProgressDeterminateColumn: View {
    let clock: DemoProgressClock
    let topStyle: TrackStyle
    @Binding var gradientScaling: TrackGradientScaling
    @Binding var gradientGraphics: Bool

    var body: some View {
        let fraction = clock.fraction
        VStack(alignment: .leading, spacing: 1) {
            determinateSection(style: topStyle, fraction: fraction)
            determinateStylesSection(fraction: fraction)
        }
    }

    @ViewBuilder
    private func determinateStylesSection(fraction: Double) -> some View {
        DemoSection("page.progressView.determinateStyles") {
            VStack(alignment: .leading, spacing: 0) {
                Picker("page.progressView.gradientScaling", selection: $gradientScaling) {
                    Text("page.progressView.gradientScalingTrack").tag(TrackGradientScaling.track)
                    Text("page.progressView.gradientScalingFill").tag(TrackGradientScaling.region)
                }
                .pickerStyle(.inline)
                Toggle("page.progressView.gradientGraphics", isOn: $gradientGraphics)
                    .disabled(!KittyGraphics.isSupported)
                HStack(spacing: 1) {
                    Text("Style        ").dim()
                    Text("    Progress       ").dim().frame(width: 24)
                }
                determinateRow(label: "block        ", style: .block, fraction: fraction)
                determinateRow(label: "blockFine    ", style: .blockFine, fraction: fraction)
                determinateRow(label: "shade        ", style: .shade, fraction: fraction)
                determinateRow(label: "bar          ", style: .bar, fraction: fraction)
                determinateRow(label: "dot          ", style: .dot, fraction: fraction)
                determinateRow(label: "braille      ", style: .braille, fraction: fraction)
                determinateRow(label: "shadeRamp    ", style: .shadeRamp(gradient: nil), fraction: fraction)
                determinateRow(
                    label: "shadeRamp(g) ",
                    style: .shadeRamp(gradient: Gradient(colors: [
                        .rgb(255, 80, 80), .rgb(255, 200, 80), .rgb(80, 220, 120),
                    ])),
                    fraction: fraction)
                determinateRow(
                    label: "threeSegment ",
                    style: .threeSegment(
                        leading: "Sw", middle: "i", trailing: "ft", backgroundPattern: "·"),
                    fraction: fraction)
                determinateRow(
                    label: "threeSeg(per)",
                    style: .threeSegment(
                        leading: "Sw", middle: "i", trailing: "ft", backgroundPattern: "·",
                        coloring: .perSegment(
                            leading: .rgb(255, 120, 60),
                            middle: .rgb(220, 220, 220),
                            trailing: .rgb(80, 160, 255))),
                    fraction: fraction)
                determinateRow(
                    label: "threeSeg(gr) ",
                    style: .threeSegment(
                        leading: "Sw", middle: "i", trailing: "ft", backgroundPattern: "·",
                        coloring: .gradient(Gradient(colors: [
                            .rgb(255, 80, 80), .rgb(255, 200, 80), .rgb(80, 220, 120),
                        ]))),
                    fraction: fraction)
                determinateRow(
                    label: "custom       ",
                    style: .custom(
                        TrackConfiguration(
                            fullGlyph: "█", leadingEdge: ["░", "▒", "▓"], background: .solid)),
                    fraction: fraction)
            }
            .trackGradientScaling(gradientScaling)
        }
    }

    @ViewBuilder
    private func determinateSection(style: TrackStyle, fraction: Double) -> some View {
        DemoSection("page.progressView.determinate") {
            VStack(alignment: .leading, spacing: 1) {
                ProgressView("page.progressView.downloadingFiles", value: fraction)
                    .trackStyle(style)
                ProgressView(value: fraction) {
                    Text("page.progressView.buildProgress")
                        .foregroundStyle(.palette.foreground)
                } currentValueLabel: {
                    Text("\(Int(clamping: (fraction * 100).rounded()))%")
                        .foregroundStyle(.palette.foregroundSecondary)
                }
                .trackStyle(style)
            }
        }
    }

    @ViewBuilder
    private func determinateRow(label: String, style: TrackStyle, fraction: Double) -> some View {
        HStack(spacing: 1) {
            Text(label).dim()
            ProgressView(value: fraction)
                .trackStyle(style)
                .frame(width: 24)
        }
    }
}

private struct ProgressGaugeSection: View {
    let clock: DemoProgressClock

    private var heat: Gradient { Gradient(colors: [.green, .yellow, .orange, .red]) }

    var body: some View {
        let fraction = clock.fraction
        DemoSection("page.progressView.gaugeSection") {
            VStack(alignment: .leading, spacing: 1) {
                Gauge(value: fraction, in: 0...1) {
                    Text("page.newControls.gaugeLabel")
                } currentValueLabel: {
                    Text("\(Int(clamping: (fraction * 100).rounded()))%")
                } minimumValueLabel: {
                    Text("0")
                } maximumValueLabel: {
                    Text("100")
                }
                gaugeRow(label: "accessoryLinear         ", fraction: fraction, style: .accessoryLinear)
                gaugeRow(label: "accessoryLinearCapacity ", fraction: fraction, style: .accessoryLinearCapacity)
                HStack(spacing: 3) {
                    circularGauge(
                        label: "accessoryCircular", fraction: fraction,
                        text: percent(fraction), style: .accessoryCircular)
                    circularGauge(
                        label: "…Capacity", fraction: fraction,
                        text: "\(percent(fraction))%", style: .accessoryCircularCapacity)
                    circularGauge(
                        label: "…Tiny", fraction: fraction,
                        text: "\(percent(fraction))%", style: .accessoryCircularTiny)
                }
                gaugeRow(label: ".tint(.green)           ", fraction: fraction, style: .linearCapacity)
                    .tint(.green)
                gaugeRow(label: ".tint(Gradient(…))      ", fraction: fraction, style: .linearCapacity)
                    .tint(heat)
                HStack(spacing: 3) {
                    circularGauge(
                        label: "accessoryCircular", fraction: fraction,
                        text: percent(fraction), style: .accessoryCircular)
                    circularGauge(
                        label: "…Capacity", fraction: fraction,
                        text: "\(percent(fraction))%", style: .accessoryCircularCapacity)
                    circularGauge(
                        label: "…Tiny", fraction: fraction,
                        text: "\(percent(fraction))%", style: .accessoryCircularTiny)
                }
                .tint(heat)
                Text("page.progressView.gaugeNonPercent")
                    .foregroundStyle(.palette.foregroundSecondary)
                gaugeRow(
                    label: "0…1                     ", fraction: fraction,
                    text: fraction.formatted(.number.precision(.fractionLength(2))), style: .accessoryLinear)
                gaugeRow(
                    label: "0…140                   ", fraction: fraction,
                    text: "\(Int(clamping: (fraction * 140).rounded()))", style: .accessoryLinear)
                gaugeRow(
                    label: "0…140 (capacity)        ", fraction: fraction,
                    text: "\(Int(clamping: (fraction * 140).rounded()))", style: .accessoryLinearCapacity)
                HStack(spacing: 3) {
                    circularGauge(
                        label: "0…1", fraction: fraction,
                        text: fraction.formatted(.number.precision(.fractionLength(2))), style: .accessoryCircular)
                    circularGauge(
                        label: "0…140", fraction: fraction,
                        text: "\(Int(clamping: (fraction * 140).rounded()))", style: .accessoryCircular)
                    circularGauge(
                        label: "−20…40°", fraction: fraction,
                        text: "\(Int(clamping: (-20 + fraction * 60).rounded()))°", style: .accessoryCircular)
                }
            }
        }
    }

    @ViewBuilder
    private func gaugeRow<S: GaugeStyle>(
        label: String, fraction: Double, text: String? = nil, style: S
    ) -> some View {
        HStack(spacing: 1) {
            Text(label).dim()
            Gauge(value: fraction) { EmptyView() } currentValueLabel: {
                Text(text ?? "\(Int(clamping: (fraction * 100).rounded()))%")
            }
            .gaugeStyle(style)
            .frame(width: 28)
        }
    }

    @ViewBuilder
    private func circularGauge<S: GaugeStyle>(
        label: String, fraction: Double, text: String, style: S
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Gauge(value: fraction) { EmptyView() } currentValueLabel: {
                Text(text)
            }
            .gaugeStyle(style)
            Text(label).dim()
        }
    }

    private func percent(_ fraction: Double) -> String {
        "\(Int(clamping: (fraction * 100).rounded()))"
    }
}

// MARK: - Indeterminate Child Views (memoised across demoStep ticks)

/// The "Indeterminate" section — isolated in its own composite view so
/// `demoStep` updates on the determinate bars leave these spinners memoised.
private struct ProgressIndeterminateSection: View, Equatable {
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { true }
    var body: some View {
        DemoSection("page.progressView.indeterminate") {
            VStack(alignment: .leading, spacing: 1) {
                ProgressView("page.progressView.connecting")

                ProgressView {
                    Text("page.progressView.reticulatingSplines")
                        .foregroundStyle(.palette.foreground)
                }

                HStack(spacing: 1) {
                    Text("page.progressView.working").dim()
                    ProgressView()
                }
            }
        }
    }
}

/// The indeterminate catalogue — isolated in its own composite view so
/// `demoStep` updates on the determinate bars do not rebuild all seven
/// animated runs every 500 ms.
private struct ProgressIndeterminateStylesSection: View, Equatable {
    let speedValue: String
    let widthValue: Int
    @Binding var indeterminateSpeed: String
    @Binding var indeterminateWidth: Int
    @Binding var editingGradient: Bool
    let gradientStops: Gradient

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.speedValue == rhs.speedValue
            && lhs.widthValue == rhs.widthValue
            && lhs.gradientStops == rhs.gradientStops
    }

    var body: some View {
        let width = IndeterminateCatalogueWidth.valid(indeterminateWidth)
        DemoSection("page.progressView.indeterminateStyles") {
            VStack(alignment: .leading, spacing: 0) {
                IndeterminateCatalogueControls(
                    speed: $indeterminateSpeed, width: $indeterminateWidth)
                indeterminateRow(label: "sweep        ", style: .sweep, width: width)
                indeterminateRow(label: "barberPole   ", style: .barberPole, width: width)
                indeterminateRow(label: "pulse        ", style: .pulse, width: width)
                indeterminateRow(label: "knightRider  ", style: .knightRider, width: width)
                indeterminateRow(label: "gradient     ", style: .gradient(), width: width)
                indeterminateRow(
                    label: "gradient(c)  ",
                    style: .gradient(gradientStops), width: width)
                HStack(spacing: 1) {
                    ForEach(Array(gradientStops.stops.enumerated()), id: \.offset) { _, stop in
                        Text("██").foregroundStyle(stop.color)
                    }
                    Button("page.progressView.editGradient") { editingGradient = true }
                }
            }
            .indicatorAnimationSpeed(
                IndeterminateSpeedChoice(stored: indeterminateSpeed).speed,
                for: .indeterminateProgress)
        }
    }

    @ViewBuilder
    private func indeterminateRow(label: String, style: IndeterminateStyle, width: Int) -> some View {
        HStack(spacing: 1) {
            Text(label).dim()
            ProgressView().frame(width: width).indeterminateStyle(style)
        }
    }
}
