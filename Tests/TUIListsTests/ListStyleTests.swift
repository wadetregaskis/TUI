//  🖥️ TUI — A Terminal UI framework for Swift
//  ListStyleTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@Suite("List Style Tests")
struct ListStyleTests {
    // MARK: - Plain List Style Tests

    @Test("PlainListStyle has no border")
    func testPlainListStyleNoBorder() {
        let style = PlainListStyle()
        #expect(!style.showsBorder)
    }

    @Test("PlainListStyle has zero padding")
    func testPlainListStyleZeroPadding() {
        let style = PlainListStyle()
        #expect(style.rowPadding == EdgeInsets(all: 0))
    }

    @Test("PlainListStyle has no alternating rows")
    func testPlainListStyleNoAlternating() {
        let style = PlainListStyle()
        #expect(!style.alternatingRowColors)
    }

    // MARK: - Inset Grouped List Style Tests

    @Test("InsetGroupedListStyle has border")
    func testInsetGroupedListStyleHasBorder() {
        let style = InsetGroupedListStyle()
        #expect(style.showsBorder)
    }

    @Test("InsetGroupedListStyle has no container padding")
    func testInsetGroupedListStylePadding() {
        // Row padding is handled internally by List's renderRow() method,
        // not by ContainerView, so row backgrounds extend to the borders.
        let style = InsetGroupedListStyle()
        let expectedPadding = EdgeInsets(all: 0)
        #expect(style.rowPadding == expectedPadding)
    }

    @Test("InsetGroupedListStyle has no alternating rows by default")
    func testInsetGroupedListStyleAlternating() {
        let style = InsetGroupedListStyle()
        #expect(!style.alternatingRowColors)
    }

    // MARK: - Direct Instantiation Tests

    @Test("PlainListStyle instantiation works")
    func testPlainInstantiation() {
        let style = PlainListStyle()
        #expect(!style.showsBorder)
        #expect(!style.alternatingRowColors)
    }

    @Test("InsetGroupedListStyle instantiation works")
    func testInsetGroupedInstantiation() {
        let style = InsetGroupedListStyle()
        #expect(style.showsBorder)
        #expect(!style.alternatingRowColors)
    }

    // MARK: - Environment Integration

    @Test("List style stores in environment")
    func testListStyleEnvironmentStorage() {
        var env = EnvironmentValues()
        let style = PlainListStyle()
        env.listStyle = style
        #expect(!env.listStyle.showsBorder)
    }

    @Test("Environment list style default is InsetGroupedListStyle")
    func testEnvironmentListStyleDefault() {
        let env = EnvironmentValues()
        #expect(env.listStyle.showsBorder)
        #expect(!env.listStyle.alternatingRowColors)
    }

    @Test("List style environment can be changed")
    func testChangeListStyleEnvironment() {
        var env = EnvironmentValues()
        env.listStyle = PlainListStyle()
        #expect(!env.listStyle.showsBorder)
        env.listStyle = InsetGroupedListStyle()
        #expect(env.listStyle.showsBorder)
    }

    // MARK: - Unfocused Selection Visibility Environment Tests

    @Test("Unfocused selection visibility defaults to .automatic")
    func testUnfocusedSelectionVisibilityDefault() {
        let env = EnvironmentValues()
        #expect(env.unfocusedSelectionVisibility == .automatic)
    }

    @Test("Unfocused selection visibility can be changed")
    func testUnfocusedSelectionVisibilityChange() {
        var env = EnvironmentValues()
        env.unfocusedSelectionVisibility = .hidden
        #expect(env.unfocusedSelectionVisibility == .hidden)
        env.unfocusedSelectionVisibility = .visible
        #expect(env.unfocusedSelectionVisibility == .visible)
    }

    // MARK: - Sendable Tests

    @Test("PlainListStyle is Sendable")
    func testPlainListStyleSendable() {
        let style: any Sendable = PlainListStyle()
        #expect(style is PlainListStyle)
    }

    @Test("InsetGroupedListStyle is Sendable")
    func testInsetGroupedListStyleSendable() {
        let style: any Sendable = InsetGroupedListStyle()
        #expect(style is InsetGroupedListStyle)
    }

    // MARK: - Border rendering (plain vs. bordered)

    /// The box-drawing glyphs a bordered container draws — none of which a
    /// borderless (`.plain`) list may emit.
    private static let borderGlyphs: Set<Character> = [
        "┌", "┐", "└", "┘", "├", "┤", "│", "─",
        "╭", "╮", "╰", "╯",
        "╔", "╗", "╚", "╝", "║", "═",
        "┏", "┓", "┗", "┛", "┃", "━",
    ]

    @MainActor
    private func renderedListLines<S: ListStyle>(_ style: S, stripped: Bool = true) -> [String] {
        let list = List {
            ForEach(["Alpha", "Bravo", "Charlie"], id: \.self) { name in
                Text(name)
            }
        }
        .listStyle(style)
        .frame(height: 6)
        let lines = renderToBuffer(list, context: makeRenderContext(width: 30, height: 8)).lines
        return stripped ? lines.map { $0.stripped } : lines
    }

    @Test("PlainListStyle renders no border glyphs")
    @MainActor
    func plainListStyleDrawsNoBorder() {
        let lines = renderedListLines(PlainListStyle())
        let joined = lines.joined()
        let offending = Set(joined).intersection(Self.borderGlyphs)
        #expect(offending.isEmpty, "plain list must draw no border glyphs, found \(offending) in \(lines)")
        // The rows are still rendered (content survives the borderless path).
        #expect(joined.contains("Alpha") && joined.contains("Bravo") && joined.contains("Charlie"))
    }

    @Test("InsetGroupedListStyle renders border glyphs")
    @MainActor
    func insetGroupedListStyleDrawsBorder() {
        let lines = renderedListLines(InsetGroupedListStyle())
        let joined = lines.joined()
        let present = Set(joined).intersection(Self.borderGlyphs)
        #expect(!present.isEmpty, "inset-grouped list must draw a border, found none in \(lines)")
        // Side walls specifically: every interior row is flanked by `│`.
        #expect(joined.contains("│"), "bordered list draws vertical side walls")
        #expect(joined.contains("Alpha") && joined.contains("Charlie"))
    }

    // MARK: - Grouped: the inset grouped style without its box

    @Test("GroupedListStyle is InsetGroupedListStyle without the border")
    func groupedIsInsetGroupedWithoutTheBorder() {
        let grouped: GroupedListStyle = .grouped
        let inset = InsetGroupedListStyle()
        #expect(!grouped.showsBorder && inset.showsBorder)
        #expect(grouped.rowPadding == inset.rowPadding)
        #expect(grouped.alternatingRowColors == inset.alternatingRowColors)
        #expect(grouped == GroupedListStyle())
    }

    @Test("A grouped list's rows run to its edges, where an inset grouped list's sit in a box")
    @MainActor
    func groupedRowsRunToTheEdges() {
        let grouped = renderedListLines(GroupedListStyle())
        let inset = renderedListLines(InsetGroupedListStyle())
        let offending = Set(grouped.joined()).intersection(Self.borderGlyphs)
        #expect(offending.isEmpty, "a grouped list draws no box: \(grouped)")
        // The same row, one cell further left: the box's wall is gone, and
        // the row's own gutter is all that is before its text.
        let groupedRow = grouped.first { $0.contains("Alpha") } ?? ""
        let insetRow = inset.first { $0.contains("Alpha") } ?? ""
        #expect(groupedRow.hasPrefix(" Alpha"), "'\(groupedRow)'")
        #expect(insetRow.hasPrefix("│ Alpha"), "'\(insetRow)'")
        #expect(groupedRow.strippedLength == 30, "the row is the list's whole width: '\(groupedRow)'")
    }

    @Test("A grouped list's sections draw their headers as an inset grouped list's do")
    @MainActor
    func groupedSectionsDrawTheirHeaders() {
        func lines(_ style: some ListStyle) -> [String] {
            let list = List {
                Section("Fruit") {
                    Text("Apple")
                    Text("Pear")
                }
                Section("Nuts") { Text("Almond") }
            }
            .listStyle(style)
            .frame(height: 9)
            return renderToBuffer(list, context: makeRenderContext(width: 24, height: 10)).lines.map(\.stripped)
        }
        let grouped = lines(GroupedListStyle())
        let inset = lines(InsetGroupedListStyle())
        // The inset grouped list's lines with the box taken off are the
        // grouped list's: the same headers and rows, on the same lines.
        let unboxed = inset.dropFirst().dropLast().map { String($0.dropFirst().dropLast()) }
        func trimmed(_ lines: some Sequence<String>) -> [String] {
            lines.map { $0.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) }
                .filter { !$0.isEmpty }
        }
        #expect(trimmed(grouped) == trimmed(unboxed), "grouped: \(grouped)\ninset grouped: \(inset)")
        #expect(grouped.contains { $0.contains("Fruit") } && grouped.contains { $0.contains("Almond") })
    }

    @Test("Under a hairline look, the grouped styles show no separator unless asked")
    func groupedStylesHideSeparatorsByDefault() {
        func shows(_ style: some ListStyle) -> Bool {
            var environment = EnvironmentValues()
            environment.listSeparatorStyle = .hairline
            environment.listStyle = style
            return environment.listSeparatorsShowByDefault
        }
        #expect(!shows(GroupedListStyle()))
        #expect(!shows(InsetGroupedListStyle()))
        #expect(shows(PlainListStyle()), "the control: a plain list shows them")
    }

    @Test("A grouped list's rows take the foreground style and the disabled state written on it")
    @MainActor
    func groupedListTakesTheEnvironment() {
        func lines(_ view: some View) -> [String] {
            renderToBuffer(view.frame(height: 6), context: makeRenderContext(width: 30, height: 8)).lines
        }
        func list() -> some View {
            List {
                ForEach(["Alpha", "Bravo"], id: \.self) { Text($0) }
            }
            .listStyle(.grouped)
        }
        let plain = lines(list())
        let styled = lines(list().foregroundStyle(.red))
        let disabled = lines(list().disabled(true))
        func alpha(_ lines: [String]) -> String { lines.first { $0.stripped.contains("Alpha") } ?? "" }
        #expect(alpha(styled) != alpha(plain), "the style reaches the row: '\(alpha(styled))'")
        #expect(alpha(styled).stripped == alpha(plain).stripped, "and changes its colour alone")
        #expect(alpha(disabled) != alpha(plain), "disabled, the row is drawn faint: '\(alpha(disabled))'")
    }

    // MARK: - Alternating row backgrounds

    /// A style that turns alternating rows on — which neither built-in style
    /// does, so this is the only way to reach the code that draws them.
    private struct ZebraListStyle: ListStyle {
        let alternatingRowColors: Bool
        var showsBorder: Bool { false }
        var rowPadding: EdgeInsets { EdgeInsets(all: 0) }
    }

    /// A style with row padding either side — which no built-in style had, so
    /// the widths ignored it and the container's padding pushed the rows' last
    /// cells past the border.
    private struct PaddedListStyle: ListStyle {
        var showsBorder: Bool { true }
        var rowPadding: EdgeInsets { EdgeInsets(top: 0, leading: 2, bottom: 0, trailing: 2) }
        var alternatingRowColors: Bool { false }
    }

    @Test("A style's row padding comes out of the rows' width, not off their trailing cells")
    @MainActor
    func rowPaddingIsInTheWidths() {
        let list = List {
            HStack { Text("left"); Spacer(); Text("RIGHT") }
        }
        .listStyle(PaddedListStyle())
        .frame(height: 5)
        let lines = renderToBuffer(list, context: makeRenderContext(width: 30, height: 6)).lines.map(\.stripped)
        let row = lines.first { $0.contains("left") } ?? ""
        #expect(row.contains("RIGHT"), "the trailing view survives: \(lines)")
        #expect(row.hasSuffix("│") && row.strippedLength == 30, "the row ends at the border: '\(row)'")
        #expect(row.contains("RIGHT   │"), "two cells of padding before the border's own: '\(row)'")
    }

    @Test("A hugging list's width counts its style's row padding")
    @MainActor
    func huggedWidthCountsRowPadding() {
        let list = List { Text("abcdef") }
            .listStyle(PaddedListStyle())
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: 4)
        let lines = renderToBuffer(list, context: makeRenderContext(width: 40, height: 5)).lines.map(\.stripped)
        let row = lines.first { $0.contains("abcdef") } ?? ""
        // Border, two cells of padding, the gutter, six cells, the right gutter,
        // two cells of padding, border.
        #expect(row.strippedLength == 2 + 4 + 6 + 2, "'\(row)' in \(lines)")
    }

    /// The style decides WHETHER rows alternate; the palette decides which
    /// colour. `ListStyle` used to declare an `alternatingColorPair` for a
    /// style to name its own two colours, but nothing ever read it — even
    /// rows always took the palette accent and odd rows always took nothing —
    /// so the pair is gone and this pins the behaviour that remains.
    @Test("alternatingRowColors tints rows, and it is a background only")
    @MainActor
    func alternatingRowColorsTintsRows() {
        let flat = renderedListLines(ZebraListStyle(alternatingRowColors: false), stripped: false)
        let zebra = renderedListLines(ZebraListStyle(alternatingRowColors: true), stripped: false)

        #expect(flat != zebra, "the tint is the only difference between them, and it must show")
        #expect(
            flat.map { $0.stripped } == zebra.map { $0.stripped },
            "a background changes no text: \(zebra.map { $0.stripped })")
    }
}
