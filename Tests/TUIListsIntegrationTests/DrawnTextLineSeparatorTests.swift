//  🖥️ TUI — A Terminal UI framework for Swift
//  DrawnTextLineSeparatorTests.swift
//
//  U+2028 and U+2029, which a text field makes for Control-Return and a paste
//  keeps, are line breaks where a view spells the text, and never reach the
//  terminal as a cell of text.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
import TUITables
@testable import TUITestSupport
import TUITextInput

@MainActor
@Suite("Line and paragraph separators in drawn text")
struct DrawnTextLineSeparatorTests {
    private struct Row: Identifiable {
        let id: Int
        let name: String
    }

    nonisolated static let separators = ["\u{2028}", "\u{2029}"]

    /// The rows as the terminal is handed them: each through the write
    /// boundary's own step (`sanitizedForTerminalRow`).
    private func written(_ view: some View, width: Int = 40, height: Int = 8) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: height)).lines
            .map { $0.sanitizedForTerminalRow() }
    }

    private func expectNone(in rows: [String], _ what: String) {
        for separator in Self.separators {
            #expect(!rows.contains { $0.contains(separator) }, "\(what): \(rows)")
        }
    }

    @Test("A Text breaks the line at each, as at a line feed", arguments: separators)
    func textBreaksTheLine(separator: String) {
        let text = Text(verbatim: "a\(separator)b")
        let context = makeRenderContext(width: 10, height: 4)
        let buffer = renderToBuffer(text, context: context)
        #expect(buffer.lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) } == ["a", "b"])
        let size = measureChild(text, proposal: ProposedViewSize(width: 10, height: 4), context: context)
        #expect(size.height == buffer.height && size.width == buffer.width, "measured as drawn: \(size)")
        let feed = renderToBuffer(Text(verbatim: "a\nb"), context: context)
        #expect(buffer.lines == feed.lines)
    }

    @Test("A Text measures as it draws among other views", arguments: separators)
    func textMeasuresAsDrawnInAStack(separator: String) {
        let stack = VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "one\(separator)two")
            Text("three")
        }
        let rows = written(stack, width: 12, height: 6).map { $0.stripped.trimmingCharacters(in: .whitespaces) }
        #expect(rows == ["one", "two", "three"], "\(rows)")
    }

    @Test("A table's cell, a button and a field hand the terminal neither", arguments: separators)
    func otherViewsHandNoneOn(separator: String) {
        let text = "a\(separator)b"
        expectNone(in: written(Table([Row(id: 0, name: text)]) { TableColumn("Name", value: \Row.name) }), "Table")
        expectNone(in: written(Button(text) {}), "Button")
        expectNone(in: written(TextField("Name", text: .constant(text))), "TextField")
        expectNone(in: written(TextField("Name", text: .constant(text), axis: .vertical)), "vertical TextField")
        expectNone(in: written(TextEditor(text: .constant(text))), "TextEditor")
    }
}
