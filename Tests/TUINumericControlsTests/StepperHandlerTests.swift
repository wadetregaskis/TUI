//  🖥️ TUI — A Terminal UI framework for Swift
//  StepperHandlerTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

@MainActor
@Suite("StepperHandler Tests")
struct StepperHandlerTests {

    // MARK: - Initialization

    @Test("Handler initializes with correct values")
    func initializesCorrectly() {
        var value = 5
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = StepperHandler(
            focusID: "test",
            value: binding,
            bounds: 0...10,
            step: 1
        )

        #expect(handler.focusID == "test")
        #expect(handler.value.wrappedValue == 5)
        #expect(handler.bounds == 0...10)
        #expect(handler.step == 1)
        #expect(handler.canBeFocused == true)
    }

    // MARK: - Increment/Decrement

    struct KeyCase: Sendable, CustomTestStringConvertible {
        let description: String
        let initial: Int
        let bounds: ClosedRange<Int>?
        let step: Int
        let key: Key
        let handled: Bool
        let expected: Int
        var testDescription: String { description }
    }

    @Test(
        "Key handling steps, clamps, jumps to bounds, and ignores unhandled keys",
        arguments: [
            KeyCase(description: "right arrow increments", initial: 5, bounds: 0...10, step: 1, key: .right, handled: true, expected: 6),
            KeyCase(description: "left arrow decrements", initial: 5, bounds: 0...10, step: 1, key: .left, handled: true, expected: 4),
            KeyCase(description: "plus increments", initial: 5, bounds: 0...10, step: 1, key: .character("+"), handled: true, expected: 6),
            KeyCase(description: "minus decrements", initial: 5, bounds: 0...10, step: 1, key: .character("-"), handled: true, expected: 4),
            KeyCase(description: "increment clamps at upper bound", initial: 9, bounds: 0...10, step: 2, key: .right, handled: true, expected: 10),
            KeyCase(description: "decrement clamps at lower bound", initial: 1, bounds: 0...10, step: 2, key: .left, handled: true, expected: 0),
            KeyCase(description: "home jumps to minimum", initial: 5, bounds: 0...10, step: 1, key: .home, handled: true, expected: 0),
            KeyCase(description: "end jumps to maximum", initial: 5, bounds: 0...10, step: 1, key: .end, handled: true, expected: 10),
            KeyCase(description: "home does nothing without bounds", initial: 5, bounds: nil, step: 1, key: .home, handled: false, expected: 5),
            KeyCase(description: "end does nothing without bounds", initial: 5, bounds: nil, step: 1, key: .end, handled: false, expected: 5),
            KeyCase(description: "unhandled character returns false", initial: 5, bounds: 0...10, step: 1, key: .character("x"), handled: false, expected: 5),
            KeyCase(description: "enter is not handled", initial: 5, bounds: 0...10, step: 1, key: .enter, handled: false, expected: 5),
        ]
    )
    func singleKeyHandling(_ testCase: KeyCase) {
        var value = testCase.initial
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = StepperHandler(
            focusID: "test",
            value: binding,
            bounds: testCase.bounds,
            step: testCase.step
        )

        let handled = handler.handleKeyEvent(KeyEvent(key: testCase.key))

        #expect(handled == testCase.handled)
        #expect(value == testCase.expected)
    }

    @Test("Shift+arrow steps by the multiplier, clamping to bounds")
    func shiftArrowAccelerates() {
        var value = 10
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = StepperHandler(focusID: "test", value: binding, bounds: 0...100, step: 1)
        handler.shiftStepMultiplier = 5

        _ = handler.handleKeyEvent(KeyEvent(key: .right, shift: true))
        #expect(value == 15, "Shift+Right adds 5 steps: \(value)")

        _ = handler.handleKeyEvent(KeyEvent(key: .left, shift: true))
        #expect(value == 10, "Shift+Left subtracts 5 steps: \(value)")

        // A plain `+` still steps once even though Shift would on an arrow.
        _ = handler.handleKeyEvent(KeyEvent(key: .character("+")))
        #expect(value == 11, "the + key keeps the single step: \(value)")

        // Near the bound, the accelerated step clamps rather than overshooting.
        value = 98
        _ = handler.handleKeyEvent(KeyEvent(key: .right, shift: true))
        #expect(value == 100, "clamps to the upper bound: \(value)")
    }

    // MARK: - Custom Step Size

    @Test("Works with custom step size")
    func worksWithCustomStep() {
        var value = 50
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = StepperHandler(
            focusID: "test",
            value: binding,
            bounds: 0...100,
            step: 10
        )

        _ = handler.handleKeyEvent(KeyEvent(key: .right))
        #expect(value == 60)

        _ = handler.handleKeyEvent(KeyEvent(key: .left))
        #expect(value == 50)
    }

    // MARK: - No Bounds

    @Test("Works without bounds")
    func worksWithoutBounds() {
        var value = 0
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = StepperHandler(
            focusID: "test",
            value: binding,
            bounds: nil,
            step: 1
        )

        _ = handler.handleKeyEvent(KeyEvent(key: .right))
        #expect(value == 1)

        _ = handler.handleKeyEvent(KeyEvent(key: .left))
        _ = handler.handleKeyEvent(KeyEvent(key: .left))
        #expect(value == -1)
    }

    // MARK: - Custom Callbacks

    @Test("Custom onIncrement callback is called")
    func customOnIncrementCalled() {
        var incrementCalled = false
        let handler = StepperHandler<Int>(
            focusID: "test",
            onIncrement: { incrementCalled = true },
            onDecrement: nil
        )

        _ = handler.handleKeyEvent(KeyEvent(key: .right))

        #expect(incrementCalled == true)
    }

    @Test("Custom onDecrement callback is called")
    func customOnDecrementCalled() {
        var decrementCalled = false
        let handler = StepperHandler<Int>(
            focusID: "test",
            onIncrement: nil,
            onDecrement: { decrementCalled = true }
        )

        _ = handler.handleKeyEvent(KeyEvent(key: .left))

        #expect(decrementCalled == true)
    }

    // MARK: - Out-of-range value clamping

    @Test("Increment starts from the lower bound where the value is below it")
    func incrementClampsValueBelowLowerBound() {
        var value = -5  // Below lower bound of 0...10
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = StepperHandler(
            focusID: "test",
            value: binding,
            bounds: 0...10,
            step: 1
        )

        _ = handler.handleKeyEvent(KeyEvent(key: .right))

        #expect(value == 1, "one up from the nearer bound, as in SwiftUI")
    }

    @Test("Decrement starts from the upper bound where the value is above it")
    func decrementClampsValueAboveUpperBound() {
        var value = 15  // Above upper bound of 0...10
        let binding = Binding(get: { value }, set: { value = $0 })
        let handler = StepperHandler(
            focusID: "test",
            value: binding,
            bounds: 0...10,
            step: 1
        )

        _ = handler.handleKeyEvent(KeyEvent(key: .left))

        #expect(value == 9, "one down from the nearer bound, as in SwiftUI")
    }
}
