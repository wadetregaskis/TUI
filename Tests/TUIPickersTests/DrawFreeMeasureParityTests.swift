//  🖥️ TUI — A Terminal UI framework for Swift
//  DrawFreeMeasureParityTests.swift
//
//  A radio group and a date field are measured by arithmetic, without drawing
//  them. The size that gives is the size they draw at, in every configuration
//  they have: orientation, disabled, the ASCII spelling, the stepper, and a
//  width too narrow for the content.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation
@testable import TUIPickers
@testable import TUITestSupport

@MainActor
@Suite("Draw-free measures match what is drawn")
struct DrawFreeMeasureParityTests {

    /// What a radio group is measured and drawn under.
    struct RadioCase: CustomTestStringConvertible, Sendable {
        let orientation: RadioButtonOrientation
        let disabled: Bool
        let ascii: Bool
        let width: Int

        var testDescription: String {
            "\(orientation), \(disabled ? "disabled" : "enabled"), \(ascii ? "ASCII" : "Unicode"), \(width) wide"
        }

        static let all: [Self] = [RadioButtonOrientation.vertical, .horizontal].flatMap { orientation in
            [false, true].flatMap { disabled in
                [false, true].flatMap { ascii in
                    [60, 14, 6].map { Self(orientation: orientation, disabled: disabled, ascii: ascii, width: $0) }
                }
            }
        }
    }

    @Test("A radio group is measured as it is drawn", arguments: RadioCase.all)
    func radioGroup(_ configuration: RadioCase) {
        let group = RadioButtonGroup(
            selection: .constant("b"), orientation: configuration.orientation, isDisabled: configuration.disabled
        ) {
            RadioButtonItem("a", "Alpha")
            RadioButtonItem("b", "Beta gamma delta")
            RadioButtonItem("c", "Zed").disabled()
        }
        let context = makeRenderContext(width: configuration.width, height: 20) { environment, _ in
            if configuration.ascii { environment.textSpelling = .ascii(.standard) }
        }
        let measured = measureChild(
            group, proposal: ProposedViewSize(width: configuration.width, height: 20), context: context)
        let drawn = renderToBuffer(group, context: context)
        #expect(measured.width == drawn.width, "measured \(measured.width), drew \(drawn.lines.map(\.stripped))")
        #expect(measured.height == drawn.height, "measured \(measured.height), drew \(drawn.lines.map(\.stripped))")
    }

    @Test(
        "A date field is measured as it is drawn, with its stepper and without",
        arguments: [(false, false), (false, true), (true, false), (true, true)], [60, 8, 3])
    func dateField(state: (stepper: Bool, disabled: Bool), width: Int) {
        let (stepper, disabled) = state
        var when = Date(timeIntervalSince1970: 1_700_000_000)
        let field = _DatePickerCore(
            selection: Binding(get: { when }, set: { when = $0 }),
            range: nil, displayedComponents: .date, focusID: nil, isDisabled: disabled, isStepperField: true)
        let context = makeRenderContext(width: width, height: 20) { environment, _ in
            environment.datePickerShowsStepper = stepper
        }
        let measured = measureChild(field, proposal: ProposedViewSize(width: width, height: 20), context: context)
        let drawn = renderToBuffer(field, context: context)
        #expect(measured.width == drawn.width, "measured \(measured.width), drew \(drawn.lines.map(\.stripped))")
        #expect(measured.height == drawn.height)
        if width == 60 {
            // The stepper is there to be counted: a field with one is wider by exactly what the stepper adds.
            let plain = makeRenderContext(width: width, height: 20) { environment, _ in
                environment.datePickerShowsStepper = false
            }
            let without = renderToBuffer(field, context: plain)
            #expect(drawn.width - without.width == (stepper ? _DatePickerCore.stepperWidth : 0))
        }
    }
}
