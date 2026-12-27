//  🖥️ TUI — A Terminal UI framework for Swift
//  DrawnTextDirectionalControlTests.swift
//
//  A bidi override in data (a file's name) reaches no terminal: every view
//  that spells its words drops the explicit directional controls with the
//  escape sequences, and a field shows one as it shows any control.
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
@Suite("Directional controls in drawn text")
struct DrawnTextDirectionalControlTests {
    private struct Row: Identifiable {
        let id: Int
        let name: String
    }

    nonisolated static let name = "photo\u{202E}gpj.exe"
    nonisolated static let controls = ["\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}"]

    private func drawn(_ view: some View) -> String {
        renderToBuffer(view, context: makeRenderContext(width: 40, height: 8)).lines.joined(separator: "\n")
    }

    private func expectNone(in output: String, _ what: String) {
        for control in Self.controls {
            #expect(!output.contains(control), "\(what): \(output.debugDescription)")
        }
    }

    @Test("A Text, a button and a table's cell draw the name without its override")
    func spelledWordsDropIt() {
        let text = drawn(Text(verbatim: Self.name))
        expectNone(in: text, "Text")
        #expect(text.stripped.contains("photogpj.exe"))
        expectNone(in: drawn(Button(Self.name) {}), "Button")
        let table = drawn(Table([Row(id: 0, name: Self.name)]) { TableColumn("Name", value: \Row.name) })
        expectNone(in: table, "Table")
        #expect(table.stripped.contains("photogpj.exe"))
    }

    @Test("Every one of them goes", arguments: controls)
    func everyControl(control: String) {
        let output = drawn(Text(verbatim: "a\(control)b"))
        expectNone(in: output, "Text")
        #expect(output.stripped.contains("ab"))
    }

    @Test("A text field shows none raw")
    func fieldShowsNoneRaw() {
        expectNone(in: drawn(TextField("Name", text: .constant(Self.name))), "TextField")
    }

    @Test(".textKeepsEscapeSequences() keeps one an app means")
    func optInKeepsIt() {
        #expect(drawn(Text(verbatim: Self.name).textKeepsEscapeSequences()).contains("\u{202E}"))
    }
}
