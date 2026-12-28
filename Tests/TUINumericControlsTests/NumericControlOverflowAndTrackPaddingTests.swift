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

    @Test("Unsigned and narrow-signed Stepper decrements step accurately instead of teleporting to min")
    func stepperUnsignedAndWideStepSaturation() {
        var unsignedValue: UInt = 50
        let unsignedHandler = StepperHandler(
            focusID: "uint", value: Binding(get: { unsignedValue }, set: { unsignedValue = $0 }),
            bounds: 0...100, step: 1)
        _ = unsignedHandler.handleKeyEvent(KeyEvent(key: .left))
        #expect(unsignedValue == 49, "decrementing UInt(50) by 1 must land on 49, not 0")
        _ = unsignedHandler.handleKeyEvent(KeyEvent(key: .right))
        #expect(unsignedValue == 50)

        var u8: UInt8 = 2
        let u8Handler = StepperHandler(
            focusID: "u8", value: Binding(get: { u8 }, set: { u8 = $0 }),
            bounds: nil, step: 5)
        _ = u8Handler.handleKeyEvent(KeyEvent(key: .left))
        #expect(u8 == 0, "underflowing UInt8 saturates to 0")

        var i8: Int8 = 100
        let i8Handler = StepperHandler(
            focusID: "i8", value: Binding(get: { i8 }, set: { i8 = $0 }),
            bounds: nil, step: 200)
        _ = i8Handler.handleKeyEvent(KeyEvent(key: .left))
        #expect(i8 == -100, "Int8(100) - 200 fits in Int8 as -100")
        _ = i8Handler.handleKeyEvent(KeyEvent(key: .right))
        #expect(i8 == 100, "Int8(-100) + 200 fits in Int8 as 100")
    }

    @Test("Slider handles non-finite/non-positive step and extreme bounds without sticking or jumping")
    func sliderNonFiniteStepAndExtremeBounds() {
        #expect(SliderHandler<Double>.stepped(5.0, by: 1, step: .nan, origin: 0) == 5.0)
        #expect(SliderHandler<Double>.stepped(5.0, by: 1, step: 0, origin: 0) == 5.0)
        #expect(SliderHandler<Double>.stepped(5.0, by: 1, step: -1, origin: 0) == 5.0)
        #expect(SliderHandler<Double>.stepped(5.0, by: 1, step: .infinity, origin: 0) == 5.0)

        // Tiny step where (value - origin) / stride overflows to +infinity:
        // decrementing must fall back cleanly instead of producing NaN/infinity.
        let tiny = SliderHandler<Double>.stepped(1.0, by: -1, step: .leastNonzeroMagnitude, origin: 0)
        #expect(tiny.isFinite)

        // Extreme bounds whose upper - lower overflows to +infinity: 0 is still
        // their midpoint. The read-out compared whole, since "0%" and "100%"
        // both contain "0%".
        var extremeVal = 0.0
        let extremeSlider = Slider(
            value: Binding(get: { extremeVal }, set: { extremeVal = $0 }),
            in: -Double.greatestFiniteMagnitude...Double.greatestFiniteMagnitude)
        let buffer = renderToBuffer(extremeSlider, context: makeBareRenderContext(width: 30, height: 1))
        let readOut = buffer.lines.first?.stripped.split(separator: " ").last.map(String.init)
        #expect(readOut == "50%", "\(buffer.lines.first?.stripped ?? "no row")")
    }
}
