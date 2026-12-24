//  🖥️ TUI — A Terminal UI framework for Swift
//  NumericControlOverflowAndTrackPaddingTests.swift
//
//  Verifies Stepper NaN/Int128 bounds, .threeSegment wide-glyph padding,
//  Slider Float16 ticks and IndeterminateRenderer stop clamping.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUINumericControls
import TUIStyling
@testable import TUITestSupport
import TUIView

@MainActor
@Suite("Numeric control bounds, Float16 ticks and threeSegment padding")
struct NumericControlOverflowAndTrackPaddingTests {
    @Test("Stepper handles initial NaN, Int128 overflow saturation, and huge shift multiplier")
    func stepperNaNInt128AndHugeMultiplier() {
        var nanValue = Double.nan
        let nanHandler = StepperHandler(
            focusID: "nan", value: Binding(get: { nanValue }, set: { nanValue = $0 }),
            bounds: 1.0...10.0, step: 1.0)
        _ = nanHandler.handleKeyEvent(KeyEvent(key: .right))
        #expect(nanValue == 2.0, "a step from NaN starts at the lower bound, got \(nanValue)")

        var huge = Int128.max
        let int128Handler = StepperHandler(
            focusID: "i128", value: Binding(get: { huge }, set: { huge = $0 }),
            bounds: nil, step: 1)
        _ = int128Handler.handleKeyEvent(KeyEvent(key: .right))
        #expect(huge == Int128.max)

        var clamped = 5
        let clampedHandler = StepperHandler(
            focusID: "clamped", value: Binding(get: { clamped }, set: { clamped = $0 }),
            bounds: 0...10, step: 1)
        var env = EnvironmentValues()
        env.shiftStepMultiplier = .max
        #expect(env.shiftStepMultiplier == Int.statedLengthLimit)
        clampedHandler.shiftStepMultiplier = env.shiftStepMultiplier
        _ = clampedHandler.handleKeyEvent(KeyEvent(key: .right, shift: true))
        #expect(clamped == 10)
    }

    @Test("TrackRenderer threeSegment maintains exact cell width when wide glyphs straddle fill boundary")
    func threeSegmentWideGlyphPadsToExactWidth() {
        let trackStyle = TrackStyle.threeSegment(leading: "🌕", middle: "🌕", trailing: "🌕", backgroundPattern: "-")
        for width in [6, 7, 8] {
            for fraction in stride(from: 0.0, through: 1.0, by: 0.1) {
                let row = TrackRenderer.render(
                    fraction: fraction, width: width, style: trackStyle,
                    fillColor: .white, backgroundColor: .gray, accentColor: .cyan,
                    palette: SystemPalette.green)
                #expect(
                    row.text.strippedLength == width,
                    "fraction \(fraction), width \(width) drew '\(row.text.stripped)' (len \(row.text.strippedLength))")
            }
        }
    }

    @Test("Slider Float16 ticks above 65504 stay finite and IndeterminateRenderer handles extreme stops")
    func sliderFloat16TicksAndIndeterminateExtremeStops() {
        let ticks = Slider<Text, EmptyView>.ticks(in: Float16(0)...Float16(32_768), step: Float16(0.5)) {
            SliderTick($0)
        }
        #expect(!ticks.isEmpty)
        #expect(ticks.allSatisfy { $0.value.isFinite }, "ticks should stay finite: \(ticks.map(\.value))")

        let extreme = Gradient(stops: [
            .init(color: .red, location: -.greatestFiniteMagnitude),
            .init(color: .blue, location: .nan),
            .init(color: .green, location: .greatestFiniteMagnitude),
        ])
        let resolved = IndeterminateRenderer.resolvable(in: extreme)
        #expect(resolved.allSatisfy { $0.location.isFinite })
        let cycled = IndeterminateRenderer.cyclic(extreme, palette: SystemPalette.green)
        #expect(cycled.stops.allSatisfy { $0.location.isFinite })
    }
}
