//  🖥️ TUI — A Terminal UI framework for Swift
//  LabeledButtonRowTests.swift
//
//  A label beside a large bordered button sits on the button's label row, the
//  middle of its three-row face, in a `LabeledContent` and in a `.columns`
//  form, as it does in a row aligned on a text baseline.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIForms
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("A label beside a large button")
struct LabeledButtonRowTests {
    /// `view`'s rows, stripped of their styling.
    private func lines(_ view: some View) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: 40, height: 12)).lines.map(\.stripped)
    }

    /// Whether `Name` and `Apple` are drawn on one row, the face's second.
    private func onTheLabelRow(_ lines: [String]) -> Bool {
        let name = lines.firstIndex { $0.contains("Name") }
        return name == 1 && name == lines.firstIndex { $0.contains("Apple") }
    }

    private func labeled() -> some View {
        LabeledContent("Name") {
            Button("Apple") {}.buttonStyle(.bordered)
        }
    }

    @Test("In a LabeledContent the label is on the button's label row")
    func labeledContent() {
        let drawn = lines(labeled().controlSize(.large))
        #expect(onTheLabelRow(drawn), "\(drawn)")
    }

    @Test("In a .columns form the label is on the button's label row")
    func columnsForm() {
        let drawn = lines(Form { labeled() }.formStyle(.columns).controlSize(.large))
        let name = drawn.firstIndex { $0.contains("Name") }
        #expect(name != nil && name == drawn.firstIndex { $0.contains("Apple") }, "\(drawn)")
    }
}
