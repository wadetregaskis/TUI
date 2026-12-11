//  🖥️ TUI — A Terminal UI framework for Swift
//  CircularGaugeLabelsHiddenTests.swift
//
//  Verifies circular Gauge styles honour .labelsHidden().
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUINumericControls
import TUIStyling
@testable import TUITestSupport
import TUIView

@MainActor
@Suite("Circular Gauge labelsHidden")
struct CircularGaugeLabelsHiddenTests {
    @Test("Circular gauges hide label and shrink height under labelsHidden()")
    func circularGaugesLabelsHidden() {
        for style in [AnyGaugeStyle(AccessoryCircularGaugeStyle()), AnyGaugeStyle(AccessoryCircularCapacityGaugeStyle())] {
            let gauge = Gauge(value: 0.5) { Text("Load") } currentValueLabel: { Text("50%") }
                .gaugeStyle(style)
            let context = makeBareRenderContext(width: 30, height: 10)
            let shown = renderToBuffer(gauge, context: context)
            let hidden = renderToBuffer(gauge.labelsHidden(), context: context)
            #expect(shown.lines.map(\.stripped).joined().contains("Load"))
            #expect(!hidden.lines.map(\.stripped).joined().contains("Load"), "labelsHidden() must hide circular gauge label")
            #expect(hidden.height == shown.height - 1, "shown \(shown.height) vs hidden \(hidden.height)")
        }
    }
}

private struct AnyGaugeStyle: GaugeStyle, Sendable {
    private let render: @MainActor (Configuration) -> AnyView

    init<S: GaugeStyle>(_ style: S) {
        render = { config in AnyView(style.makeBody(configuration: config)) }
    }

    func makeBody(configuration: Configuration) -> some View {
        render(configuration)
    }
}
