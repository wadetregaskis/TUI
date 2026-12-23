//  🖥️ TUI — A Terminal UI framework for Swift
//  FormGroupedNarrowRowTests.swift
//
//  A grouped form's row gave its label all the width it asked for, so in a
//  narrow form a long label pushed the control off the row. The label now
//  wraps in what the control leaves it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIForms
@testable import TUIFoundation
@testable import TUITestSupport
import TUITextInput

@MainActor
@Suite("A grouped form's long label leaves room for its control")
struct FormGroupedNarrowRowTests {
    private static let label = "Check for updates when the computer wakes"

    private func lines(_ view: some View, width: Int) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: 30)).lines.map(\.stripped)
    }

    /// The words of the label that `lines` does not show whole.
    private func missing(from lines: [String]) -> [Substring] {
        let drawn = lines.joined(separator: " ")
        return Self.label.split(separator: " ").filter { !drawn.contains($0) }
    }

    @Test("A toggle's box is on screen, and its label's words with it", arguments: 20...60)
    func toggle(_ width: Int) throws {
        let box = try #require(lines(Toggle("", isOn: .constant(true)).labelsHidden(), width: 20).first)
            .trimmingCharacters(in: .whitespaces)
        let drawn = lines(
            Form { Toggle(Self.label, isOn: .constant(true)) }.formStyle(.grouped), width: width)
        #expect(drawn.contains { $0.contains(box) }, "no \(box) at \(width): \(drawn)")
        #expect(missing(from: drawn).isEmpty, "\(missing(from: drawn)) missing at \(width): \(drawn)")
    }

    @Test("So is a value", arguments: 20...60)
    func value(_ width: Int) {
        let drawn = lines(
            Form { LabeledContent(Self.label, value: "Alice") }.formStyle(.grouped), width: width)
        #expect(drawn.contains { $0.contains("Alice") }, "no value at \(width): \(drawn)")
        #expect(missing(from: drawn).isEmpty, "\(missing(from: drawn)) missing at \(width): \(drawn)")
    }

    @Test("So is a text field, with room for a few letters", arguments: 20...60)
    func field(_ width: Int) {
        let drawn = lines(
            Form { LabeledContent(Self.label) { TextField("", text: .constant("alice")) } }.formStyle(.grouped),
            width: width)
        #expect(drawn.contains { $0.contains("alice") }, "no field at \(width): \(drawn)")
        #expect(missing(from: drawn).isEmpty, "\(missing(from: drawn)) missing at \(width): \(drawn)")
    }

    @Test("A short label keeps its place beside a value that wraps")
    func shortLabelStays() throws {
        let drawn = lines(
            Form { LabeledContent("Address", value: "1 Infinite Loop Cupertino California") }.formStyle(.grouped),
            width: 30)
        let row = try #require(drawn.first { $0.contains("Address") }, "\(drawn)")
        #expect(row.contains("Infinite"), "\(drawn)")
    }
}
