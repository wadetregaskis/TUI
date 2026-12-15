//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonToggleMarkTests.swift
//
//  A `.button` toggle says whether it is on by more than colour: the
//  checkbox's mark in both states on a face, bold (and underlined where the
//  terminal may not draw bold) under the blank control style.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

@MainActor
@Suite("A button toggle's state is told by more than colour")
struct ButtonToggleMarkTests {
    private func drawn(_ view: some View) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: 30, height: 5)).lines
    }

    private func toggle(_ isOn: Bool) -> some View {
        Toggle("Wifi", isOn: .constant(isOn)).toggleStyle(.button)
    }

    /// The SGR attributes `line` sets: each parameter, its `:` sub-parameters
    /// dropped, and a colour's arguments (`38;2;r;g;b`, `48;5;n`) skipped.
    private func parameters(_ line: String) -> Set<String> {
        var found: Set<String> = []
        var rest = Substring(line)
        while let start = rest.range(of: "\u{1B}[") {
            rest = rest[start.upperBound...]
            guard let end = rest.firstIndex(of: "m") else { break }
            var list = rest[..<end].split(separator: ";", omittingEmptySubsequences: false).map {
                String($0.split(separator: ":").first ?? "")
            }[...]
            while let parameter = list.popFirst() {
                if parameter == "38" || parameter == "48" || parameter == "58" {
                    list = list.dropFirst(list.first == "2" ? 4 : 2)
                } else {
                    found.insert(parameter)
                }
            }
            rest = rest[rest.index(after: end)...]
        }
        return found
    }

    @Test("On a face, the mark for each state stands before the label, and the label stays put")
    func faceMarks() throws {
        let on = drawn(toggle(true)).map(\.stripped)
        let off = drawn(toggle(false)).map(\.stripped)
        let onRow = try #require(on.first { $0.contains("Wifi") })
        let offRow = try #require(off.first { $0.contains("Wifi") })
        #expect(onRow.contains("\u{25A0} Wifi"), "\(on)")
        #expect(offRow.contains("\u{25A1} Wifi"), "\(off)")
        #expect(onRow.firstRange(of: "Wifi")?.lowerBound.utf16Offset(in: onRow)
            == offRow.firstRange(of: "Wifi")?.lowerBound.utf16Offset(in: offRow), "\(on) \(off)")
    }

    @Test("The marks follow the toggle glyph set")
    func asciiMarks() {
        let on = drawn(toggle(true).toggleCharacterSet(.ascii)).map(\.stripped).joined()
        let off = drawn(toggle(false).toggleCharacterSet(.ascii)).map(\.stripped).joined()
        #expect(on.contains("[x] Wifi"), "\(on)")
        #expect(off.contains("[ ] Wifi"), "\(off)")
    }

    @Test("Under the blank style, no mark: on is bold, and underlined too where bold may not show",
          arguments: [true, false])
    func blank(drawsBold: Bool) throws {
        TerminalClient.$drawsBoldPin.withValue(drawsBold) {
            let on = drawn(toggle(true).controlStyle(.blank))
            let off = drawn(toggle(false).controlStyle(.blank))
            let onRow = on.first { $0.stripped.contains("Wifi") } ?? ""
            let offRow = off.first { $0.stripped.contains("Wifi") } ?? ""
            #expect(!onRow.stripped.contains("\u{25A0}") && !offRow.stripped.contains("\u{25A1}"), "\(on) \(off)")
            #expect(parameters(onRow).contains("1"), "on is bold: \(onRow.debugDescription)")
            #expect(parameters(onRow).contains("4") == !drawsBold, "\(onRow.debugDescription)")
            #expect(!parameters(offRow).contains("4"), "\(offRow.debugDescription)")
        }
    }
}
