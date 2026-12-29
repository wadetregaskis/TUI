//  🖥️ TUI — A Terminal UI framework for Swift
//  VerticalFieldInARowTests.swift
//
//  A growing text field beside another view is as tall as its text is at the
//  width the row leaves it, and not at the whole row's.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
import TUITextInput

@MainActor
@Suite("A vertical text field in a row")
struct VerticalFieldInARowTests {
    private func row(_ length: Int) -> some View {
        HStack {
            TextField("Message", text: .constant(String(repeating: "word ", count: length / 5)), axis: .vertical)
            Text("Send").frame(width: 8)
        }
    }

    @Test("It is as tall as its text at the width it is given", arguments: [(50, 1), (75, 2), (150, 3)])
    func height(length: Int, rows: Int) {
        let context = makeRenderContext(width: 80, height: 10)
        let measured = measureChild(row(length), proposal: .unspecified, context: context)
        let drawn = renderToBuffer(row(length), context: context)
        #expect(drawn.height == rows, "\(drawn.lines.map(\.stripped))")
        #expect(measured.height == drawn.height)
        #expect(measured.width == drawn.width)
    }
}
