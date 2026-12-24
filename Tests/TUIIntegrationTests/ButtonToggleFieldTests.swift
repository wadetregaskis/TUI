//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonToggleFieldTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
import TUIChrome
import TUIFoundation
import TUITesting

@MainActor
@Suite("A button toggle's field lies behind its whole label")
struct ButtonToggleFieldTests {
    @Test("Every cell between the caps is on one colour, focused or not, at each step of the breath", arguments: [true, false], [true, false])
    func oneFieldThroughout(isOn: Bool, isFocused: Bool) throws {
        let app = TestApp(width: 40, height: 6) {
            VStack {
                if !isFocused { Button("First") {} }
                Toggle(isOn: .constant(isOn)) { Text(verbatim: "Hide Preview") }.toggleStyle(.button)
            }
        }
        for step in 0..<12 {
            let screen = app.screen
            let start = try #require(screen.location(of: isOn ? "■" : "□"), "\(screen)")
            // What shows behind each cell: in reverse video, its ink.
            let fields = (-1..<15).map { column in
                let style = screen.style(at: CellPoint(x: start.x + column, y: start.y))
                return style?.isReversed == true ? style?.foreground : style?.background
            }
            #expect(fields.allSatisfy { $0 == fields[0] } && fields[0] != nil, "step \(step): \(fields)")
            app.advance(by: .milliseconds(150))
        }
    }
}
