//  🖥️ TUI — A Terminal UI framework for Swift
//  ControlValueUndoTests.swift
//
//  Undo for the built-in controls that change a value (owner, 2026-10-26):
//  a change a person makes is a step in the app's undo manager — one per
//  change for a toggle or a picker, one per run for a slider or a stepper —
//  and a change the control makes itself, or the app makes, is none.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUICore
import TUICurveEditors
@testable import TUIFoundation
import TUIMenus
import TUINavigation
@testable import TUITestSupport

@MainActor
@Suite("Undo for the controls that change a value")
struct ControlValueUndoTests {

    private final class Box<Value> {
        var value: Value
        init(_ value: Value) { self.value = value }
        var binding: Binding<Value> { Binding(get: { self.value }, set: { self.value = $0 }) }
    }

    private func makeManager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        return manager
    }

    @Test("A toggle's flip is a step: undo flips it back, redo again")
    func toggle() {
        let manager = makeManager()
        let box = Box(false)
        let harness = InputChainHarness(undoManager: manager)
        harness.play([KeyEvent(key: .space)]) { Toggle("Wi-Fi", isOn: box.binding) }
        #expect(box.value)
        manager.undo()
        #expect(!box.value)
        manager.redo()
        #expect(box.value)
    }

    @Test("A change made after an undo is a step, though the run before it is the newest again")
    func runEndsAtAnUndo() {
        let manager = makeManager()
        let box = Box(0)
        let flag = Box(false)
        let undo = ControlValueUndo()
        let value = undo.binding(box.binding, coalescing: true, manager: manager)
        value.wrappedValue = 3
        value.wrappedValue = 5
        let flagUndo = ControlValueUndo()
        flagUndo.binding(flag.binding, coalescing: false, manager: manager).wrappedValue = true
        manager.undo()
        #expect(!flag.value && box.value == 5, "precondition")
        value.wrappedValue = 9
        #expect(!manager.canRedo)
        manager.undo()
        #expect(box.value == 5)
        manager.undo()
        #expect(box.value == 0)
    }

    @Test("Two flips are two steps")
    func toggleTwice() {
        let manager = makeManager()
        let box = Box(false)
        let harness = InputChainHarness(undoManager: manager)
        harness.play([KeyEvent(key: .space), KeyEvent(key: .space)]) { Toggle("Wi-Fi", isOn: box.binding) }
        #expect(!box.value)
        manager.undo()
        #expect(box.value, "the second flip undone")
        manager.undo()
        #expect(!box.value, "the first")
    }

    @Test("A run of slider moves is one step, back to where it began")
    func sliderRun() {
        let manager = makeManager()
        let box = Box(0.5)
        let harness = InputChainHarness(undoManager: manager)
        harness.play([KeyEvent(key: .right), KeyEvent(key: .right), KeyEvent(key: .right)]) {
            Slider(value: box.binding, in: 0...1, step: 0.1)
        }
        #expect(abs(box.value - 0.8) < 0.0001, "\(box.value)")
        manager.undo()
        #expect(abs(box.value - 0.5) < 0.0001, "\(box.value)")
        #expect(!manager.canUndo, "one step")
    }

    @Test("A step registered by anything else ends the slider's run")
    func sliderRunEnds() {
        let manager = makeManager()
        let box = Box(0.5)
        let harness = InputChainHarness(undoManager: manager)
        let slider = { Slider(value: box.binding, in: 0...1, step: 0.1) }
        harness.play([KeyEvent(key: .right)], slider)
        final class Flag { var on = true }
        let flag = Flag()
        manager.beginUndoGrouping()
        manager.registerUndo(withTarget: flag) { $0.on = false }
        manager.endUndoGrouping()
        harness.play([KeyEvent(key: .right)], slider)
        manager.undo()
        #expect(abs(box.value - 0.6) < 0.0001, "the second run undone alone: \(box.value)")
        manager.undo()
        #expect(!flag.on)
        manager.undo()
        #expect(abs(box.value - 0.5) < 0.0001, "\(box.value)")
    }

    @Test("A run of stepper presses is one step")
    func stepperRun() {
        let manager = makeManager()
        let box = Box(3)
        let harness = InputChainHarness(undoManager: manager)
        harness.play([KeyEvent(key: .right), KeyEvent(key: .right)]) {
            Stepper("Count", value: box.binding, in: 0...10)
        }
        #expect(box.value == 5)
        manager.undo()
        #expect(box.value == 3)
    }

    @Test("Each choice a segmented picker takes is a step")
    func segmentedPicker() {
        let manager = makeManager()
        let box = Box("a")
        let harness = InputChainHarness(undoManager: manager)
        // The arrows move along the segments; Space chooses.
        let keys = [KeyEvent(key: .right), KeyEvent(key: .space), KeyEvent(key: .right), KeyEvent(key: .space)]
        harness.play(keys) {
            Picker("Letter", selection: box.binding) {
                Text("A").tag("a")
                Text("B").tag("b")
                Text("C").tag("c")
            }
            .pickerStyle(.segmented)
        }
        #expect(box.value == "c")
        manager.undo()
        #expect(box.value == "b")
        manager.undo()
        #expect(box.value == "a")
    }

    @Test("A run of moves on the graphical calendar is one step")
    func calendarRun() {
        let manager = makeManager()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let box = Box(start)
        let harness = InputChainHarness(undoManager: manager)
        harness.play([KeyEvent(key: .right), KeyEvent(key: .right)]) {
            DatePicker("Day", selection: box.binding, displayedComponents: .date).datePickerStyle(.graphical)
        }
        #expect(box.value != start)
        manager.undo()
        #expect(box.value == start)
    }

    @Test("A tone curve's stop added by its + button is a step")
    func curveStopAdded() throws {
        let manager = makeManager()
        let box = Box([ASCIIToneCurve.Stop(at: 0, to: .black), ASCIIToneCurve.Stop(at: 1, to: .white)])
        let harness = InputChainHarness(width: 60, height: 30, undoManager: manager)
        let panel = { ToneCurveEditorPanel("Tone curve", stops: box.binding, isPresented: .constant(true)) }
        let drawn = harness.frame(panel()).lines.map(\.stripped)
        let row = try #require(drawn.firstIndex { $0.contains(" + ") || $0.hasPrefix("+") || $0.contains("[+]") })
        let column = try #require(drawn[row].firstIndex(of: "+")).utf16Offset(in: drawn[row])
        _ = harness.mouse(MouseEvent(button: .left, phase: .pressed, x: column, y: row))
        _ = harness.mouse(MouseEvent(button: .left, phase: .released, x: column, y: row))
        harness.frame(panel())
        #expect(box.value.count == 3, "\(box.value.count) stops")
        manager.undo()
        #expect(box.value.count == 2)
    }

    @Test("Drawing a value outside the range is no step, nor is the app's own write; undoing a move puts the value back")
    func valueOutsideTheRange() {
        let manager = makeManager()
        let box = Box(1.5)
        let harness = InputChainHarness(undoManager: manager)
        harness.play([]) { Slider(value: box.binding, in: 0...1) }
        box.value = 0.25
        harness.play([]) { Slider(value: box.binding, in: 0...1) }
        #expect(!manager.canUndo, "nothing a person did")
        box.value = 1.5
        harness.play([KeyEvent(key: .left)]) { Slider(value: box.binding, in: 0...1, step: 0.25) }
        #expect(box.value == 0.75)
        manager.undo()
        #expect(box.value == 1.5, "as the app had it")
    }

    @Test("Each choice a navigation-link picker or a menu-hosted picker makes is a step")
    func navigationLinkAndMenuPickers() {
        let navManager = makeManager()
        let navBox = Box("a")
        let navHarness = InputChainHarness(width: 40, height: 12, undoManager: navManager)
        navHarness.play([KeyEvent(key: .enter), KeyEvent(key: .down), KeyEvent(key: .enter)]) {
            NavigationStack {
                Picker("Letter", selection: navBox.binding) {
                    Text("Alpha").tag("a")
                    Text("Beta").tag("b")
                }
                .pickerStyle(.navigationLink)
            }
        }
        #expect(navBox.value == "b")
        navManager.undo()
        #expect(navBox.value == "a")
        navManager.redo()
        #expect(navBox.value == "b")

        let inlineManager = makeManager()
        let inlineBox = Box("a")
        let inlineHarness = InputChainHarness(width: 40, height: 12, undoManager: inlineManager)
        inlineHarness.play([KeyEvent(key: .enter), KeyEvent(key: .down), KeyEvent(key: .enter)]) {
            Menu("Options") {
                Picker("Letter", selection: inlineBox.binding) {
                    Text("Alpha").tag("a")
                    Text("Beta").tag("b")
                }
                .pickerStyle(.inline)
            }
        }
        #expect(inlineBox.value == "b")
        inlineManager.undo()
        #expect(inlineBox.value == "a")
        inlineManager.redo()
        #expect(inlineBox.value == "b")

        let submenuManager = makeManager()
        let submenuBox = Box("a")
        let submenuHarness = InputChainHarness(width: 50, height: 12, undoManager: submenuManager)
        submenuHarness.play([KeyEvent(key: .enter), KeyEvent(key: .right), KeyEvent(key: .down), KeyEvent(key: .enter)]) {
            Menu("Options") {
                Picker("Letter", selection: submenuBox.binding) {
                    Text("Alpha").tag("a")
                    Text("Beta").tag("b")
                }
            }
        }
        #expect(submenuBox.value == "b")
        submenuManager.undo()
        #expect(submenuBox.value == "a")
        submenuManager.redo()
        #expect(submenuBox.value == "b")
    }

    @Test("With no undo manager the controls change as they always did")
    func noManager() {
        let box = Box(false)
        let harness = InputChainHarness()
        harness.play([KeyEvent(key: .space)]) { Toggle("Wi-Fi", isOn: box.binding) }
        #expect(box.value)
    }
}
