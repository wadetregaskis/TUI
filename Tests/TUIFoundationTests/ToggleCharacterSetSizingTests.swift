//  🖥️ TUI — A Terminal UI framework for Swift
//  ToggleCharacterSetSizingTests.swift
//
//  A checkbox toggle declares the size it draws at in every character set:
//  the bracketed one (`[x]`) measured its brackets twice.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Toggle sizes, by character set")
struct ToggleCharacterSetSizingTests {
    nonisolated static let sets: [(name: String, set: ToggleCharacterSet)] = [
        ("unicode", .unicode), ("emoji", .emoji), ("ascii", .ascii),
        ("custom", ToggleCharacterSet(onMark: "on", offMark: "o", openBracket: "<", closeBracket: ">")),
    ]

    private func expectMeasuredAsDrawn(_ view: some View, width: Int, _ what: String) {
        let context = makeRenderContext(width: width, height: 6)
        let size = measureChild(view, proposal: ProposedViewSize(width: width, height: 6), context: context)
        let buffer = renderToBuffer(view, context: context)
        #expect(size.width == buffer.width && size.height == buffer.height, "\(what): \(size) for \(buffer.lines)")
    }

    @Test("A checkbox measures as it draws, on and off", arguments: 0..<sets.count, [true, false])
    func checkbox(index: Int, isOn: Bool) {
        let (name, set) = Self.sets[index]
        let toggle = Toggle("Wrap lines", isOn: .constant(isOn)).toggleStyle(.checkbox).toggleCharacterSet(set)
        expectMeasuredAsDrawn(toggle, width: 40, "\(name), \(isOn)")
        // Just enough room, and one cell too few: the label wraps in both or
        // in neither.
        let natural = renderToBuffer(toggle, context: makeRenderContext(width: 40, height: 6)).width
        expectMeasuredAsDrawn(toggle, width: natural, "\(name), \(isOn), at its width")
        expectMeasuredAsDrawn(toggle, width: natural - 1, "\(name), \(isOn), a cell short")
    }

    @Test("So does a switch", arguments: 0..<sets.count, [true, false])
    func switchToggle(index: Int, isOn: Bool) {
        let (name, set) = Self.sets[index]
        let toggle = Toggle("Wrap lines", isOn: .constant(isOn)).toggleStyle(.switch).toggleCharacterSet(set)
        expectMeasuredAsDrawn(toggle, width: 40, "\(name), \(isOn)")
    }

    @Test("The bracketed checkbox is three cells and its label")
    func asciiWidth() {
        let toggle = Toggle("Wrap", isOn: .constant(true)).toggleStyle(.checkbox).toggleCharacterSet(.ascii)
        let context = makeRenderContext(width: 40, height: 6)
        #expect(measureChild(toggle, proposal: ProposedViewSize(width: 40, height: 6), context: context).width == 8)
        #expect(renderToBuffer(toggle, context: context).lines.first?.stripped == "[x] Wrap")
    }
}
