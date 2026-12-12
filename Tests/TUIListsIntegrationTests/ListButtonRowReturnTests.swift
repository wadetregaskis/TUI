//  🖥️ TUI — A Terminal UI framework for Swift
//  ListButtonRowReturnTests.swift
//
//  Return on a `List` row that is a `Button` presses it (owner ruling
//  NR-BUTTONROW (b), 2026-11-30): a row whose only focusable control is a
//  button, with a selection or without one. SwiftUI's Return presses nothing
//  there (`Tools/SwiftUIProbes/Return on a List row that is a
//  Button/buttonrows.out`), a deliberate deviation (`Deliberate deviations from
//  SwiftUI.md`, V11). Before it, Return on such a row did nothing but select:
//  the button was reached by Tab alone.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUILists
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var pressed: [Int] = []
    var selection: Int?
    var selections: Set<Int> = []
    var flag = false
}

/// Rows of buttons in a list with no selection, a single one or a set.
private struct Buttons: View {
    enum Selection { case none, single, multiple }
    let model: Model
    let selection: Selection
    var disabledRow: Int?

    var body: some View {
        switch selection {
        case .none:
            List(0..<4, id: \.self) { row($0) }
        case .single:
            List(0..<4, id: \.self, selection: Binding(get: { model.selection }, set: { model.selection = $0 })) {
                row($0)
            }
        case .multiple:
            List(0..<4, id: \.self, selection: Binding(get: { model.selections }, set: { model.selections = $0 })) {
                row($0)
            }
        }
    }

    private func row(_ index: Int) -> some View {
        Button("row \(index)") { model.pressed.append(index) }.disabled(index == disabledRow)
    }
}

@MainActor
@Suite("Return on a List row that is a Button")
struct ListButtonRowReturnTests {
    private func app(_ view: some View) -> TestApp {
        TestApp(width: 40, height: 12) { view }
    }

    @Test("Return presses the row's button, in a list without a selection")
    func withoutSelection() {
        let model = Model()
        let app = app(Buttons(model: model, selection: .none))
        app.press(.down)
        app.press(.enter)
        #expect(model.pressed == [1], "\(app.screen)")
    }

    @Test("Return presses it and selects the row, in a list with a single selection")
    func singleSelection() {
        let model = Model()
        let app = app(Buttons(model: model, selection: .single))
        app.press(.down)
        app.press(.enter)
        #expect(model.pressed == [1], "\(app.screen)")
        #expect(model.selection == 1)
    }

    @Test("Return presses it and selects the row, in a list with a set selection")
    func multipleSelection() {
        let model = Model()
        let app = app(Buttons(model: model, selection: .multiple))
        app.press(.down)
        app.press(.enter)
        #expect(model.pressed == [1], "\(app.screen)")
        #expect(model.selections == [1])
    }

    @Test("Space only selects")
    func spaceOnlySelects() {
        let model = Model()
        let app = app(Buttons(model: model, selection: .single))
        app.press(.down)
        app.press(.space)
        #expect(model.pressed.isEmpty, "\(app.screen)")
        #expect(model.selection == 1)
    }

    @Test("A disabled button does nothing; the row is still selected")
    func disabledButton() {
        let model = Model()
        let app = app(Buttons(model: model, selection: .single, disabledRow: 1))
        app.press(.down)
        app.press(.enter)
        #expect(model.pressed.isEmpty, "\(app.screen)")
        #expect(model.selection == 1)
    }

    @Test("A button beside text and a spacer is the row's only control")
    func besideText() {
        let model = Model()
        let app = app(
            List(0..<3, id: \.self) { index in
                HStack {
                    Text("item \(index)")
                    Spacer()
                    Button("go") { model.pressed.append(index) }
                }
            })
        app.press(.down)
        app.press(.enter)
        #expect(model.pressed == [1], "\(app.screen)")
    }

    @Test("A row of two buttons presses neither")
    func twoButtons() {
        let model = Model()
        let app = app(
            List(0..<3, id: \.self) { index in
                HStack {
                    Button("a") { model.pressed.append(index) }
                    Button("b") { model.pressed.append(-index) }
                }
            })
        app.press(.down)
        app.press(.enter)
        #expect(model.pressed.isEmpty, "\(app.screen)")
    }

    @Test("A row of a button and a toggle presses nothing")
    func buttonAndToggle() {
        let model = Model()
        let app = app(
            List(0..<3, id: \.self) { index in
                HStack {
                    Button("a") { model.pressed.append(index) }
                    Toggle("on", isOn: Binding(get: { model.flag }, set: { model.flag = $0 }))
                }
            })
        app.press(.down)
        app.press(.enter)
        #expect(model.pressed.isEmpty, "\(app.screen)")
        #expect(!model.flag)
    }

    @Test("A row whose only control is a toggle is not pressed")
    func onlyAToggle() {
        let model = Model()
        let app = app(
            List(0..<3, id: \.self) { _ in
                Toggle("on", isOn: Binding(get: { model.flag }, set: { model.flag = $0 }))
            })
        app.press(.enter)
        #expect(!model.flag, "\(app.screen)")
    }

    @Test("The row is pressed when its rows are served from their memos")
    func servedRows() {
        let model = Model()
        let app = app(Buttons(model: model, selection: .none))
        for _ in 0..<5 { app.advance(by: .milliseconds(17)) }
        app.press(.down)
        app.press(.down)
        app.press(.enter)
        app.press(.enter)
        #expect(model.pressed == [2, 2], "\(app.screen)")
    }
}
