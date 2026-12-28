//  🖥️ TUI — A Terminal UI framework for Swift
//  DropdownScrollbarHoverTests.swift
//
//  A drop-down menu too long for the screen has a scroll bar, whose arrows
//  light under the pointer as every other bar's do.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUICore
import TUIFoundation
import TUIPickers
import TUITesting

private struct LongPicker: View {
    @State private var number = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("Number", selection: $number) {
                ForEach(0..<40, id: \.self) { Text(verbatim: "option \($0)").tag($0) }
            }
            .pickerStyle(.menu)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

@MainActor
@Suite("A drop-down menu's scroll bar under the pointer")
struct DropdownScrollbarHoverTests {
    private func move(_ app: TestApp, to place: CellPoint) {
        app.mouse(MouseEvent(button: .none, phase: .moved, x: place.x, y: place.y))
    }

    private func open(_ app: TestApp) throws -> CellPoint {
        if app.screen.location(of: "option 3") == nil { app.press(.enter) }
        if app.screen.location(of: "option 3") == nil {
            app.press(.tab)
            app.press(.enter)
        }
        return try #require(app.screen.location(of: "▲"), "the open menu has a bar: \(app.screen)")
    }

    @Test("The arrow under the pointer lights, and goes back when the pointer leaves")
    func arrowLights() throws {
        let app = TestApp(width: 40, height: 14) { LongPicker() }
        let arrow = try open(app)
        // The bar's middle: over the bar, where nothing lights, and no row does either.
        let middle = CellPoint(x: arrow.x, y: arrow.y + 4)
        func drawn() -> TestScreen.CellStyle? { app.screen.style(at: arrow) }
        move(app, to: middle)
        let resting = try #require(drawn())
        move(app, to: arrow)
        #expect(drawn() != resting, "the arrow lit")
        move(app, to: middle)
        #expect(drawn() == resting)
    }

    @Test("A menu closed with its arrow lit opens again with it at rest")
    func closedWhileLit() throws {
        let app = TestApp(width: 40, height: 14) { LongPicker() }
        let arrow = try open(app)
        func drawn() -> TestScreen.CellStyle? { app.screen.style(at: arrow) }
        let resting = try #require(drawn())
        move(app, to: arrow)
        #expect(drawn() != resting)
        app.press(.escape)
        #expect(app.screen.location(of: "▲") == nil)
        move(app, to: CellPoint(x: 39, y: 13))
        _ = try open(app)
        #expect(drawn() == resting)
    }
}
