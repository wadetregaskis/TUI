//  🖥️ TUI — A Terminal UI framework for Swift
//  FormStaticRowMemoTests.swift
//
//  Verifies that static Form rows (written outside ForEach) are memoised across
//  unrelated frames while updating immediately on @State/@Observable writes and
//  if/else branch flips.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
@testable import TUIAppTestSupport
@testable import TUIForms
import TUIFoundation
import TUITesting
@testable import TUITestSupport
import TUIView

@MainActor
@Suite("Static Form row memoisation")
struct FormStaticRowMemoTests {
    @Observable
    final class Model {
        var label = "Initial"
        var enabled = false
        var showAlternate = false
        var unrelated = 0
    }

    private final class BodyCounter: @unchecked Sendable {
        var count = 0
    }

    private struct CountedValue: View {
        let counter: BodyCounter

        var body: some View {
            counter.count += 1
            return Text("value")
        }
    }

    private struct TestFormView: View {
        let model: Model
        let counter: BodyCounter

        var body: some View {
            VStack {
                Text("Tick \(model.unrelated)")
                Form {
                    LabeledContent("Static") {
                        CountedValue(counter: counter)
                    }
                    LabeledContent("Dynamic") {
                        Text(model.label)
                    }
                    Toggle("Enabled", isOn: Binding(get: { model.enabled }, set: { model.enabled = $0 }))
                    if model.showAlternate {
                        LabeledContent("Branch") {
                            Text("Alternate")
                        }
                    } else {
                        LabeledContent("Branch") {
                            Text("Primary")
                        }
                    }
                }
            }
        }
    }

    @Test("Static rows update on @Observable writes and if/else flips")
    func staticRowsUpdateOnWritesAndBranchFlips() {
        let model = Model()
        let counter = BodyCounter()
        let app = TestApp(width: 60, height: 16) {
            TestFormView(model: model, counter: counter)
        }

        #expect(app.screen.contains("Initial"))
        #expect(app.screen.contains("Primary"))
        #expect(!app.screen.contains("Alternate"))

        model.label = "Updated"
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("Updated"))
        #expect(!app.screen.contains("Initial"))

        model.showAlternate = true
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("Alternate"))
        #expect(!app.screen.contains("Primary"))

        model.showAlternate = false
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("Primary"))
        #expect(!app.screen.contains("Alternate"))
    }

    @Test("Unchanged static rows are served from memo on Tab focus moves")
    func unchangedStaticRowsAreMemoisedOnTab() {
        let model = Model()
        let counter = BodyCounter()
        let app = TestApp(width: 60, height: 16) {
            TestFormView(model: model, counter: counter)
        }

        #expect(app.screen.contains("Static"))
        let afterOpen = counter.count
        #expect(afterOpen > 0)

        // Pressing Space toggles the checkbox (mutating `model.enabled`, not
        // `CountedRow`), and Tab moves focus: the static `CountedRow` should
        // not re-run its body on unrelated Tab frames when the walk is unchanged.
        app.press(.tab)
        app.advance(by: .milliseconds(50))
        let afterFirstTab = counter.count
        app.press(.tab)
        app.advance(by: .milliseconds(50))
        #expect(counter.count == afterFirstTab, "static row body should not re-run when walk is unchanged")
    }

    private struct StatefulFormRow: View {
        @State private var clicks = 0

        var body: some View {
            Button("RowClicks \(clicks)") { clicks += 1 }
        }
    }

    @Test("Static form row @State survives walk memoisation turning off after consecutive renewals")
    func staticRowStateSurvivesMemoTransition() throws {
        let model = Model()
        let app = TestApp(width: 60, height: 16) {
            VStack {
                Form {
                    LabeledContent("Dynamic") { Text(model.label) }
                    StatefulFormRow()
                }
            }
        }

        try app.click("RowClicks 0")
        #expect(app.screen.contains("RowClicks 1"))

        // Four consecutive mutations renew walkVersion > 2 times, flipping
        // `walk.memoisesRows` from true to false; the row's @State must survive.
        for step in 1...4 {
            model.label = "Step \(step)"
            app.advance(by: .milliseconds(50))
            #expect(app.screen.contains("Step \(step)"))
            #expect(app.screen.contains("RowClicks 1"), "row @State lost at step \(step): \(app.screen)")
        }
    }

    // MARK: A form rebuilt with no state write

    /// Where a click lands, outside the views.
    private final class Box: @unchecked Sendable {
        var value = 0
    }

    /// Clicks the first row of `buffer` that draws `title`, at the title's
    /// first column.
    private func click(_ title: String, in buffer: FrameBuffer, _ harness: InputChainHarness) async {
        let rows = buffer.lines.map(\.stripped)
        guard let y = rows.firstIndex(where: { $0.contains(title) }), let range = rows[y].range(of: title) else {
            Issue.record("no \(title) in \(rows)")
            return
        }
        let x = rows[y].distance(from: rows[y].startIndex, to: range.lowerBound)
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: x, y: y))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: x, y: y))
        await yieldToSpawnedWork()
    }

    // The harness draws each root value it is given through one context and
    // clears nothing between them: the shape in which only the form's content
    // comparison (`_FormLayout.walkVersion(context:)`) can renew a static row.
    @Test("A static row's action is the rebuilt form's, where nothing was written between the frames")
    func rebuiltFormRunsItsNewAction() async {
        let box = Box()
        let harness = InputChainHarness(width: 40, height: 6)
        func form(_ value: Int) -> some View {
            Form { Button("Go") { box.value = value } }
        }
        harness.frame(form(1))
        let second = harness.frame(form(2))
        await click("Go", in: second, harness)
        #expect(box.value == 2, "the row kept the action it was first drawn with")
    }

    @Test("A static row under a modifier follows the modifier's value, where nothing was written between the frames")
    func rebuiltFormFollowsAModifierOutsideItsRows() async {
        let box = Box()
        let harness = InputChainHarness(width: 40, height: 6)
        func form(disabled: Bool) -> some View {
            Form { Group { Button("Go") { box.value += 1 } }.disabled(disabled) }
        }
        harness.frame(form(disabled: true))
        let enabled = harness.frame(form(disabled: false))
        await click("Go", in: enabled, harness)
        #expect(box.value == 1, "the row stayed disabled, as it was first drawn")
        let disabled = harness.frame(form(disabled: true))
        await click("Go", in: disabled, harness)
        #expect(box.value == 1, "the row stayed enabled, as it was last drawn")
    }
}
