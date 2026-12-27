//  🖥️ TUI — A Terminal UI framework for Swift
//  SliderHandlerTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

@MainActor
@Suite("SliderHandler Tests")
struct SliderHandlerTests {

    // MARK: - Initialization

    @Test("Handler initializes with correct values")
    func initializesCorrectly() {
        var value = 0.5
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = SliderHandler(
            focusID: "test",
            value: binding,
            bounds: 0...1,
            step: 0.1
        )

        #expect(handler.focusID == "test")
        #expect(handler.value.wrappedValue == 0.5)
        #expect(handler.bounds == 0...1)
        #expect(handler.step == 0.1)
        #expect(handler.canBeFocused == true)
    }

    // MARK: - Increment/Decrement

    struct KeyCase: Sendable, CustomTestStringConvertible {
        let description: String
        let initial: Double
        let key: Key
        let handled: Bool
        let expected: Double
        var testDescription: String { description }
    }

    @Test(
        "Key handling steps, clamps, jumps to bounds, and ignores unhandled keys",
        arguments: [
            KeyCase(description: "right arrow increments", initial: 0.5, key: .right, handled: true, expected: 0.6),
            KeyCase(description: "left arrow decrements", initial: 0.5, key: .left, handled: true, expected: 0.4),
            KeyCase(description: "plus increments", initial: 0.5, key: .character("+"), handled: true, expected: 0.6),
            KeyCase(description: "minus decrements", initial: 0.5, key: .character("-"), handled: true, expected: 0.4),
            KeyCase(description: "increment clamps at upper bound", initial: 0.95, key: .right, handled: true, expected: 1.0),
            KeyCase(description: "decrement clamps at lower bound", initial: 0.05, key: .left, handled: true, expected: 0.0),
            KeyCase(description: "home jumps to minimum", initial: 0.5, key: .home, handled: true, expected: 0.0),
            KeyCase(description: "end jumps to maximum", initial: 0.5, key: .end, handled: true, expected: 1.0),
            KeyCase(description: "unhandled character returns false", initial: 0.5, key: .character("x"), handled: false, expected: 0.5),
            KeyCase(description: "enter is not handled", initial: 0.5, key: .enter, handled: false, expected: 0.5),
        ]
    )
    func singleKeyHandling(_ testCase: KeyCase) {
        var value = testCase.initial
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = SliderHandler(
            focusID: "test",
            value: binding,
            bounds: 0...1,
            step: 0.1
        )

        let handled = handler.handleKeyEvent(KeyEvent(key: testCase.key))

        #expect(handled == testCase.handled)
        #expect(value == testCase.expected)
    }

    @Test("Shift+arrow steps by 5× the normal amount")
    func shiftArrowStepsByFive() {
        var value = 0.5
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = SliderHandler(focusID: "test", value: binding, bounds: 0...1, step: 0.05)

        #expect(handler.handleKeyEvent(KeyEvent(key: .right, shift: true)) == true)
        #expect(abs(value - 0.75) < 1e-9, "0.5 + 5×0.05 = 0.75, got \(value)")

        #expect(handler.handleKeyEvent(KeyEvent(key: .left, shift: true)) == true)
        #expect(abs(value - 0.5) < 1e-9, "0.75 − 5×0.05 = 0.5, got \(value)")

        // A plain arrow (no Shift) still moves by a single step.
        _ = handler.handleKeyEvent(KeyEvent(key: .right))
        #expect(abs(value - 0.55) < 1e-9, "single step, got \(value)")
    }

    // MARK: - Custom Range

    @Test("Works with custom range 0 to 100")
    func worksWithCustomRange() {
        var value = 50.0
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = SliderHandler(
            focusID: "test",
            value: binding,
            bounds: 0...100,
            step: 5
        )

        _ = handler.handleKeyEvent(KeyEvent(key: .right))
        #expect(value == 55.0)

        _ = handler.handleKeyEvent(KeyEvent(key: .left))
        #expect(value == 50.0)

        _ = handler.handleKeyEvent(KeyEvent(key: .end))
        #expect(value == 100.0)

        _ = handler.handleKeyEvent(KeyEvent(key: .home))
        #expect(value == 0.0)
    }

    // MARK: - A value outside the range

    @Test("A step starts from the nearer bound where the value is outside the range",
        arguments: [(15.0, Key.left, 9.0), (15, .right, 10), (-5, .right, 1), (-5, .left, 0), (.nan, .right, 1)])
    func stepFromOutsideTheRange(start: Double, key: Key, expected: Double) {
        var value = start
        let handler = SliderHandler(
            focusID: "test", value: Binding(get: { value }, set: { value = $0 }), bounds: 0...10, step: 1)
        _ = handler.handleKeyEvent(KeyEvent(key: key))
        #expect(value == expected)
    }
}
