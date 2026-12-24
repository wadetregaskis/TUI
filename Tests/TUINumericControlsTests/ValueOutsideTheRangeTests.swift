//  🖥️ TUI — A Terminal UI framework for Swift
//  ValueOutsideTheRangeTests.swift
//
//  A slider or a stepper leaves a value outside its range as the app has it,
//  until a person moves it. SwiftUI's do (measured:
//  Tools/SwiftUIProbes/Slider and stepper value outside the range).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUINumericControls
@testable import TUITestSupport
import TUIView

@MainActor
@Suite("A slider or a stepper shown over a value outside its range")
struct ValueOutsideTheRangeTests {
    @Test("A position outlives a range that isn't known yet")
    func rangeKnownLater() {
        var position = 95.0
        let binding = Binding(get: { position }, set: { position = $0 })
        let context = makeRenderContext(width: 40, height: 1)
        _ = renderToBuffer(Slider(value: binding, in: 0...0.1), context: context)
        #expect(position == 95, "drawn while the duration was still 0: \(position)")
        _ = renderToBuffer(Slider(value: binding, in: 0...200), context: context)
        #expect(position == 95)
    }

    @Test("Drawing and measuring a stepper, bounded below and above, write nothing", arguments: [12, -3])
    func stepper(value start: Int) {
        var value = start, writes = 0
        let binding = Binding(get: { value }, set: { value = $0; writes += 1 })
        let stepper = Stepper("Count", value: binding, in: 1...10)
        _ = measureChild(stepper, proposal: .unspecified, context: makeRenderContext(width: 40, height: 1))
        _ = renderToBuffer(stepper, context: makeRenderContext(width: 40, height: 1))
        #expect(value == start)
        #expect(writes == 0)
    }

    @Test("A value that isn't a number is left alone, and drawn at the start")
    func notANumber() {
        var value = Double.nan, writes = 0
        let binding = Binding(get: { value }, set: { value = $0; writes += 1 })
        let drawn = renderToBuffer(Slider(value: binding, in: 0...1), context: makeRenderContext(width: 40, height: 1))
        #expect(writes == 0)
        #expect(drawn.lines[0].stripped.contains("0%"), "\(drawn.lines)")
    }
}
