//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldEdgeDragTests.swift
//
//  A drag selection held past either end of a text field on one line scrolls
//  it and carries on into the text out of sight, and ends with the press.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUITesting
import TUITextInput

private struct Probe: View {
    @State private var text = (0..<60).map { String($0 % 10) }.joined()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Path", text: $text).frame(width: 20)
            // Unselectable, so a press on it is taken by nothing at all.
            Text(verbatim: "count=\(text.count)").textSelection(.disabled)
        }
    }
}

@MainActor
@Suite("A drag held past a text field's end")
struct TextFieldEdgeDragTests {
    private let app = TestApp(width: 40, height: 4) { Probe() }

    private func send(_ phase: MousePhase, x: Int, y: Int = 0) {
        app.mouse(MouseEvent(button: .left, phase: phase, x: x, y: y))
    }

    /// How many characters the text has: typing over the selection takes them out.
    private var count: Int? {
        app.screen.line(containing: "count=").flatMap { Int($0.split(separator: "=").last ?? "") }
    }

    @Test("Held past the end, the selection reaches the text's end, a character a tick")
    func pastTheEnd() {
        app.press(.home)
        send(.pressed, x: 4)
        send(.dragged, x: 30)
        app.advance(by: .seconds(1))
        send(.released, x: 30)
        app.type("X")
        // From the fourth character past the last one shown at first, by about 15 a second: neither
        // stopped at the field's end nor all the way to the text's.
        let taken = count.map { 61 - $0 }
        #expect(taken.map { (20...45).contains($0) } == true, "\(taken as Int?): \(app.screen)")
    }

    @Test("Held before the start of a scrolled field, it goes back to the text's start")
    func beforeTheStart() {
        app.press(.end)
        send(.pressed, x: 10)
        send(.dragged, x: 0)
        app.advance(by: .seconds(6))
        send(.released, x: 0)
        app.type("X")
        #expect(app.screen.lines.first?.contains("X") == true, "\(app.screen)")
        #expect(count.map { $0 < 20 } == true, "\(app.screen)")
    }

    @Test("Back over the field, and at the release, it stops")
    func stops() {
        for end in [MousePhase.dragged, .released] {
            app.press(.home)
            send(.pressed, x: 4)
            send(.dragged, x: 30)
            send(end, x: end == .dragged ? 8 : 30)
            let after = app.screen.lines.first
            app.advance(by: .seconds(1))
            #expect(app.screen.lines.first == after, "\(end): \(app.screen)")
            send(.released, x: 30)
        }
    }

    @Test("A press on the closing cap moves no text")
    func capPress() {
        app.press(.home)
        let before = app.screen.lines.first
        app.click(at: CellPoint(x: 19, y: 0))
        #expect(app.screen.lines.first == before, "\(app.screen)")
    }
}
