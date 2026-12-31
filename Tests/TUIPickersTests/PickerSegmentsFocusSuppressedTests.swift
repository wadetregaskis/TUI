//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerSegmentsFocusSuppressedTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUIPickers
@testable import TUITestSupport

private final class SegmentChoice: @unchecked Sendable {
    var value: Int
    init(_ value: Int = 1) { self.value = value }
    var binding: Binding<Int> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

private final class PressCount: @unchecked Sendable {
    var count = 0
}

@MainActor
@Suite("Segmented Picker respects focusable(false) on pointer interaction")
struct PickerSegmentsFocusSuppressedTests {
    private func harnessView(_ choice: SegmentChoice, _ presses: PressCount) -> some View {
        VStack(alignment: .leading) {
            Picker("Mode", selection: choice.binding) {
                Text("First").tag(1)
                Text("Second").tag(2)
            }
            .focusID("suppressed-segments")
            .pickerStyle(.segmented)
            .labelsHidden()
            .focusable(false)

            Button("Action") { presses.count += 1 }
                .focusID("action-button")
        }
    }

    @Test("Clicking a focus-suppressed segmented Picker selects without publishing focus regions or queuing focus")
    func clickDoesNotStealOrQueueFocus() throws {
        let choice = SegmentChoice(1)
        let presses = PressCount()
        let harness = InputChainHarness(width: 40, height: 4)
        let buffer = harness.frame(harnessView(choice, presses))

        // No focus hit-test region may be published for a focus-suppressed segmented picker.
        #expect(buffer.hitTestRegions.allSatisfy { $0.focusID != "suppressed-segments" })

        let line = try #require(buffer.lines.first?.stripped)
        let secondStart = try #require(line.range(of: "Second")?.lowerBound)
        let column = line.distance(from: line.startIndex, to: secondStart)
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: column, y: 0))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: column, y: 0))

        #expect(choice.value == 2)
        #expect(harness.focusManager.isFocused(id: "action-button"))
        #expect(harness.focusManager.pendingFocusID == nil)

        harness.play([KeyEvent(key: .enter)]) { harnessView(choice, presses) }
        #expect(presses.count == 1)
    }

    private func radioHarnessView(_ choice: SegmentChoice, _ presses: PressCount) -> some View {
        VStack(alignment: .leading) {
            RadioButtonGroup(selection: choice.binding) {
                RadioButtonItem(1, "First")
                RadioButtonItem(2, "Second")
            }
            .focusID("suppressed-radio")
            .focusable(false)

            Button("Action") { presses.count += 1 }
                .focusID("action-button")
        }
    }

    @Test("Clicking a focus-suppressed RadioButtonGroup selects without publishing focus regions or stealing focus")
    func radioClickDoesNotStealOrQueueFocus() throws {
        let choice = SegmentChoice(1)
        let presses = PressCount()
        let harness = InputChainHarness(width: 40, height: 5)
        let buffer = harness.frame(radioHarnessView(choice, presses))

        #expect(buffer.hitTestRegions.allSatisfy { $0.focusID != "suppressed-radio" })

        let lineIndex = try #require(buffer.lines.firstIndex { $0.stripped.contains("Second") })
        let line = buffer.lines[lineIndex].stripped
        let secondStart = try #require(line.range(of: "Second")?.lowerBound)
        let column = line.distance(from: line.startIndex, to: secondStart)
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: column, y: lineIndex))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: column, y: lineIndex))

        #expect(choice.value == 2)
        #expect(harness.focusManager.isFocused(id: "action-button"))
        #expect(harness.focusManager.pendingFocusID == nil)

        harness.play([KeyEvent(key: .enter)]) { radioHarnessView(choice, presses) }
        #expect(presses.count == 1)
    }
}
