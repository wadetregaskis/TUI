//  🖥️ TUI — A Terminal UI framework for Swift
//  ListSpacingTests.swift
//
//  `listRowSpacing(_:)` and `listSectionSpacing(_:)`: blank lines of the list's
//  own between its rows, and between its sections, in whole rows.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIFoundation
@testable import TUILists
import TUITesting
@testable import TUITestSupport

/// The selection a test's list writes, by reference, so the binding a frame
/// built reaches it.
private final class Chosen {
    var one: String?
}

@MainActor
@Suite("List row and section spacing")
struct ListSpacingTests {
    /// `list` drawn plain — no box, no gutter mark — its lines stripped and
    /// trimmed of trailing spaces, blank lines kept.
    private func lines(_ list: some View, height: Int = 12) -> [String] {
        let drawn = renderToBuffer(
            list.listStyle(.plain).frame(height: height), context: makeRenderContext(width: 20, height: height))
        let trimmed = drawn.lines.map {
            $0.stripped.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
        }
        // The rows from the first drawn to the last, without the blank lines a
        // frame taller than the list leaves below it.
        guard let last = trimmed.lastIndex(where: { !$0.isEmpty }) else { return [] }
        return Array(trimmed[...last])
    }

    private func rows() -> some View {
        List {
            ForEach(["Alpha", "Bravo", "Charlie"], id: \.self) { Text($0) }
        }
    }

    private func sections() -> some View {
        List {
            Section("Fruit") {
                Text("Apple")
                Text("Pear")
            }
            Section("Nuts") { Text("Almond") }
        }
    }

    // MARK: - Rows

    @Test("listRowSpacing puts blank lines between rows, and none after the last")
    func rowSpacingSeparatesRows() {
        #expect(lines(rows()) == [" Alpha", " Bravo", " Charlie"] as [String], "the control: no spacing of its own")
        #expect(lines(rows().listRowSpacing(1)) == [" Alpha", "", " Bravo", "", " Charlie"] as [String])
        #expect(lines(rows().listRowSpacing(2)) == [" Alpha", "", "", " Bravo", "", "", " Charlie"] as [String])
    }

    @Test("nil, zero and a negative spacing are the list's own: none")
    func noRowSpacing() {
        let plain = lines(rows())
        #expect(lines(rows().listRowSpacing(nil)) == plain)
        #expect(lines(rows().listRowSpacing(0)) == plain)
        #expect(lines(rows().listRowSpacing(-3)) == plain)
    }

    @Test("Row spacing goes between a section's rows, not round its header, nor between sections")
    func rowSpacingStaysInsideSections() {
        let spaced = lines(sections().listRowSpacing(1))
        let apple = spaced.firstIndex { $0.contains("Apple") }
        let pear = spaced.firstIndex { $0.contains("Pear") }
        let fruit = spaced.firstIndex { $0.contains("Fruit") }
        let nuts = spaced.firstIndex { $0.contains("Nuts") }
        #expect(apple.map { $0 - 1 } == fruit, "the header is right above its first row: \(spaced)")
        #expect(pear.map { $0 - 2 } == apple, "a blank line between the rows: \(spaced)")
        #expect(nuts.map { $0 - 1 } == pear, "and none between the sections: \(spaced)")
    }

    // MARK: - Sections

    @Test("listSectionSpacing puts blank lines between sections")
    func sectionSpacingSeparatesSections() {
        let plain = lines(sections())
        let spaced = lines(sections().listSectionSpacing(.custom(2)))
        #expect(spaced.count == plain.count + 2, "\(spaced)")
        let pear = spaced.firstIndex { $0.contains("Pear") }
        let nuts = spaced.firstIndex { $0.contains("Nuts") }
        #expect(nuts.map { $0 - 3 } == pear, "two blank lines after the first section: \(spaced)")
        #expect(spaced.last?.contains("Almond") == true, "and none after the last: \(spaced)")
        #expect(lines(sections().listSectionSpacing(2)) == spaced, "the number is custom(_:)")
    }

    @Test("default and compact section spacing are the list's own, which is none")
    func defaultAndCompactSectionSpacing() {
        let plain = lines(sections())
        #expect(lines(sections().listSectionSpacing(.default)) == plain)
        #expect(lines(sections().listSectionSpacing(.compact)) == plain)
        #expect(lines(sections().listSectionSpacing(-1)) == plain)
    }

    @Test("Written on a section, the spacing is after that section alone")
    func sectionSpacingOnOneSection() {
        let list = List {
            Section("One") { Text("A") }
                .listSectionSpacing(.custom(1))
            Section("Two") { Text("B") }
            Section("Three") { Text("C") }
        }
        let drawn = lines(list)
        #expect(drawn == [" One", " A", "", " Two", " B", " Three", " C"] as [String], "\(drawn)")
    }

    @Test("A section's footer ends it: the gap is under the footer")
    func sectionSpacingUnderTheFooter() {
        let list = List {
            Section {
                Text("A")
            } header: {
                Text("One")
            } footer: {
                Text("Notes")
            }
            Section("Two") { Text("B") }
        }
        .listSectionSpacing(.custom(1))
        let drawn = lines(list)
        let notes = drawn.firstIndex { $0.contains("Notes") }
        let two = drawn.firstIndex { $0.contains("Two") }
        #expect(two.map { $0 - 2 } == notes, "\(drawn)")
    }

    // MARK: - The gap is the list's

    @Test("A selected row's highlight stops at its own last line, short of the gap")
    func highlightStopsShortOfTheGap() {
        let chosen = Chosen()
        chosen.one = "Alpha"
        let list = List(selection: Binding(get: { chosen.one }, set: { chosen.one = $0 })) {
            ForEach(["Alpha", "Bravo"], id: \.self) { Text($0).tag($0) }
        }
        .listStyle(.plain)
        .listRowSpacing(1)
        .frame(height: 6)
        let drawn = renderToBuffer(list, context: makeRenderContext(width: 20, height: 6)).lines
        guard let alpha = drawn.firstIndex(where: { $0.stripped.contains("Alpha") }), alpha + 1 < drawn.count
        else {
            Issue.record("no Alpha row: \(drawn.map(\.stripped))")
            return
        }
        #expect(drawn[alpha].contains("\u{1B}[48"), "the selected row is filled: \(drawn[alpha].debugDescription)")
        #expect(drawn[alpha + 1].stripped.allSatisfy { $0 == " " }, "the gap is blank")
        #expect(!drawn[alpha + 1].contains("\u{1B}[48"), "and on the list's ground: \(drawn[alpha + 1].debugDescription)")
    }

    @Test("The rows of a spaced list take the foreground style and the disabled state written on it")
    func spacedListTakesTheEnvironment() {
        func drawn(_ view: some View) -> [String] {
            renderToBuffer(view.listStyle(.plain).frame(height: 6), context: makeRenderContext(width: 20, height: 6)).lines
        }
        let plain = drawn(rows().listRowSpacing(1))
        let styled = drawn(rows().listRowSpacing(1).foregroundStyle(.red))
        let disabled = drawn(rows().listRowSpacing(1).disabled(true))
        #expect(styled.map(\.stripped) == plain.map(\.stripped), "the same lines, the gaps among them")
        #expect(styled[0] != plain[0], "in the style written on the list")
        #expect(disabled.map(\.stripped) == plain.map(\.stripped) && disabled[0] != plain[0], "and faint, disabled")
    }

    // MARK: - Through the keyboard and the pointer

    @Test("The cursor steps from row to row over the gaps, and a click on a row selects it")
    func keyboardAndPointerSkipTheGaps() throws {
        let chosen = Chosen()
        let app = TestApp(width: 20, height: 10) {
            List(selection: Binding(get: { chosen.one }, set: { chosen.one = $0 })) {
                ForEach(["Alpha", "Bravo", "Charlie"], id: \.self) { Text($0).tag($0) }
            }
            .listStyle(.plain)
            .listRowSpacing(1)
        }
        app.press(.tab)
        app.press(.down)
        app.press(.space)
        #expect(chosen.one == "Bravo", "one Down is one row, whatever the gap")
        try app.click("Charlie")
        #expect(chosen.one == "Charlie")
    }
}
