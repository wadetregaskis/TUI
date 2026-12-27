//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorPanelCancelUndoTests.swift
//
//  Cancel in a colour, gradient or curve editor put the opening value back and
//  left each edit in the app's undo manager, so the next Undo brought a
//  cancelled one back.
//
//  Here because it takes the colour editors and the curve editors both.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
import TUIColorPicker
import TUICurveEditors
@testable import TUIFoundation
import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("Undo after an editor panel is cancelled", .serialized, .rendersEnglishUI)
struct EditorPanelCancelUndoTests {
    enum Panel: CaseIterable, Sendable {
        case toneCurve, channelCurves, gradient, color
    }

    /// What the panels edit, and whether one is up.
    private final class Model {
        var stops = [
            ASCIIToneCurve.Stop(at: 0, to: .rgb(0, 0, 0)), ASCIIToneCurve.Stop(at: 1, to: .rgb(255, 255, 255)),
        ]
        var channels = ASCIIToneCurve.Channels.identity
        var gradient = Gradient(colors: [.rgb(200, 0, 0), .rgb(0, 0, 255)])
        var color = Color.rgb(200, 0, 0)
        var presented = true

        func binding<Value>(_ path: ReferenceWritableKeyPath<Model, Value>) -> Binding<Value> {
            Binding(get: { self[keyPath: path] }, set: { self[keyPath: path] = $0 })
        }
    }

    private struct Page: View {
        let panel: Panel
        let model: Model

        var body: some View {
            VStack {
                if model.presented {
                    switch panel {
                    case .toneCurve:
                        ToneCurveEditorPanel(stops: model.binding(\.stops), isPresented: model.binding(\.presented))
                    case .channelCurves:
                        ChannelCurveEditorPanel(
                            channels: model.binding(\.channels), isPresented: model.binding(\.presented))
                    case .gradient:
                        GradientEditorPanel(gradient: model.binding(\.gradient), isPresented: model.binding(\.presented))
                    case .color:
                        ColorPickerPanel(selection: model.binding(\.color), isPresented: model.binding(\.presented))
                    }
                }
            }
        }
    }

    @MainActor
    private final class Driver {
        let model = Model()
        let manager = UndoManager()
        let panel: Panel
        let harness: InputChainHarness
        var screen: [String] = []

        init(_ panel: Panel) {
            self.panel = panel
            manager.groupsByEvent = false
            harness = InputChainHarness(width: 90, height: 60, undoManager: manager)
        }

        func frame() {
            screen = harness.frame(Page(panel: panel, model: model)).lines.map(\.stripped)
        }

        /// Clicks `offset` cells past the start of `text` on the first line
        /// that shows it, and `other` if given.
        func click(_ text: String, beside other: String? = nil, offset: Int = 0) throws {
            frame()
            frame()
            let row = try #require(
                screen.firstIndex { $0.contains(text) && $0.contains(other ?? text) },
                "no \(text) in \(screen.joined(separator: "\n"))")
            let range = try #require(screen[row].range(of: text))
            let x = screen[row].distance(from: screen[row].startIndex, to: range.lowerBound) + offset
            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: x, y: row))
            frame()
            harness.mouse(MouseEvent(button: .left, phase: .released, x: x, y: row))
            frame()
        }

        /// Two edits, each a step.
        func edit() throws {
            switch panel {
            case .toneCurve, .channelCurves:
                try click("+", beside: "−")
                try click("+", beside: "−")
            case .gradient, .color:
                try click("R", beside: "0x", offset: 5)
                try click("G", beside: "0x", offset: 9)
            }
        }

        var value: AnyHashable {
            switch panel {
            case .toneCurve: AnyHashable(model.stops.map { "\($0)" })
            case .channelCurves: AnyHashable("\(model.channels)")
            case .gradient: AnyHashable("\(model.gradient)")
            case .color: AnyHashable(model.color)
            }
        }
    }

    @Test("Cancel leaves nothing of the panel's to undo or redo", arguments: Panel.allCases)
    func cancelLeavesNothing(_ panel: Panel) throws {
        let driver = Driver(panel)
        driver.frame()
        let opening = driver.value
        try driver.edit()
        try #require(driver.value != opening, "the panel was not edited")
        try #require(driver.manager.canUndo)
        try driver.click("Cancel", offset: 2)
        #expect(driver.value == opening)
        #expect(!driver.manager.canUndo, "a cancelled edit is still to be undone")
        #expect(!driver.manager.canRedo)
        var steps = 0
        let maxUndoSteps = 100
        while driver.manager.canUndo, steps < maxUndoSteps {
            steps += 1
            driver.manager.undo()
            #expect(driver.value == opening, "an undo brought a cancelled edit back")
        }
        #expect(!driver.manager.canUndo, "undo stack did not drain within \(maxUndoSteps) steps")
    }

    @Test("An edit undone in the panel is not there to be redone after Cancel", arguments: Panel.allCases)
    func cancelLeavesNoRedo(_ panel: Panel) throws {
        let driver = Driver(panel)
        driver.frame()
        try driver.edit()
        driver.manager.undo()
        try driver.click("Cancel", offset: 2)
        #expect(!driver.manager.canRedo, "a cancelled edit is still to be redone")
        #expect(!driver.manager.canUndo)
    }

    @Test("The app's own step from before the panel is the next to be undone", arguments: Panel.allCases)
    func appsStepSurvives(_ panel: Panel) throws {
        let driver = Driver(panel)
        var note = "after"
        driver.manager.registerRestoring(Binding(get: { note }, set: { note = $0 }), to: "before")
        driver.frame()
        try driver.edit()
        try driver.click("Cancel", offset: 2)
        driver.manager.undo()
        #expect(note == "before")
    }

    @Test("Done keeps the panel's steps", arguments: Panel.allCases)
    func doneKeepsSteps(_ panel: Panel) throws {
        let driver = Driver(panel)
        driver.frame()
        let opening = driver.value
        try driver.edit()
        try driver.click("Done", offset: 2)
        #expect(driver.value != opening)
        #expect(driver.manager.canUndo)
        var steps = 0
        let maxUndoSteps = 100
        while driver.manager.canUndo, steps < maxUndoSteps {
            steps += 1
            driver.manager.undo()
        }
        #expect(!driver.manager.canUndo, "undo stack did not drain within \(maxUndoSteps) steps")
        #expect(driver.value == opening)
    }
}
