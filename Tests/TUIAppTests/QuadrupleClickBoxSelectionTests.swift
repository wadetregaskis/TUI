//  🖥️ TUI — A Terminal UI framework for Swift
//  QuadrupleClickBoxSelectionTests.swift
//
//  Quadruple-clicking inside a bordered container selects the container's
//  entire interior (without its border or enclosing page text), while
//  quadruple-clicking outside a box continues selecting a single row.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Quadruple-click box interior selection")
struct QuadrupleClickBoxSelectionTests {

    struct CardPage: View {
        var body: some View {
            VStack(alignment: .leading) {
                Text("above the card")
                HStack(spacing: 2) {
                    VStack(alignment: .leading) {
                        Text("Ada Lovelace")
                        Text("Analytical Engine")
                        Text("London")
                    }
                    .border()
                    Text("beside the card")
                }
                Text("below the card")
            }
        }
    }

    struct NestedBoxesPage: View {
        var body: some View {
            VStack(alignment: .leading) {
                Text("above the boxes")
                VStack(alignment: .leading) {
                    VStack(alignment: .leading) {
                        Text("Ada Lovelace")
                        Text("London")
                    }
                    .border()
                    Text("outer line one")
                    Text("outer line two")
                    Text("outer line three")
                }
                .border()
                Text("outside page row")
            }
        }
    }

    func harness(_ page: some View) -> InputChainHarness {
        let harness = InputChainHarness(width: 50, height: 18)
        harness.frame(page)
        harness.frame(page)
        return harness
    }

    func find(_ needle: String, in harness: InputChainHarness, _ page: some View) throws -> (x: Int, y: Int) {
        let lines = harness.frame(page).lines.map(\.stripped)
        let row = try #require(lines.firstIndex { $0.contains(needle) })
        let prefix = try #require(lines[row].range(of: needle)).lowerBound
        return (lines[row][..<prefix].count, row)
    }

    func click(_ harness: InputChainHarness, _ page: some View, at point: (x: Int, y: Int), count: Int) {
        for _ in 0..<count {
            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: point.x, y: point.y))
            harness.frame(page)
            harness.mouse(MouseEvent(button: .left, phase: .released, x: point.x, y: point.y))
            harness.frame(page)
        }
    }

    func selected(_ harness: InputChainHarness) -> String? {
        harness.tui.screenSelection.current?.text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0.reversed().drop { $0 == " " }.reversed()) }
            .joined(separator: "\n")
    }

    @Test("Quadruple-click inside a bordered box selects all interior lines without border or outside text")
    func boxInteriorSelected() throws {
        let page = CardPage()
        let harness = harness(page)
        let ada = try find("Ada", in: harness, page)
        click(harness, page, at: (ada.x + 2, ada.y), count: 4)
        let selection = try #require(harness.tui.screenSelection.current)
        #expect(selection.unit == .box)
        let text = try #require(selected(harness))
        #expect(text == "Ada Lovelace\nAnalytical Engine\nLondon")
        #expect(!text.contains("beside") && !text.contains("above") && !text.contains("below"))
        #expect(!text.contains("│") && !text.contains("─"))
    }

    @Test("Quadruple-click inside nested boxes selects the inner box first and widens cleanly")
    func nestedBoxAndWidening() throws {
        let page = NestedBoxesPage()
        let harness = harness(page)
        let london = try find("London", in: harness, page)
        let three = try find("outer line three", in: harness, page)

        // Three quick clicks followed by a 4th press-drag-release starts with
        // the inner box selected (clickCount 4 -> .box) and widens on drag.
        click(harness, page, at: (london.x + 1, london.y), count: 3)
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: london.x + 1, y: london.y))
        harness.frame(page)
        #expect(harness.tui.screenSelection.current?.unit == .box)
        let inner = try #require(selected(harness))
        #expect(inner == "Ada Lovelace\nLondon")
        #expect(!inner.contains("outer line"))

        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: three.x + 4, y: three.y))
        harness.frame(page)
        harness.mouse(MouseEvent(button: .left, phase: .released, x: three.x + 4, y: three.y))
        harness.frame(page)

        let widened = try #require(selected(harness))
        #expect(widened.contains("Ada Lovelace"))
        #expect(widened.contains("outer line three"))
        #expect(!widened.contains("outside page row"))
    }

    @Test("Quadruple-click outside any bordered box selects only that row")
    func outsideBoxSelectsRow() throws {
        let page = CardPage()
        let harness = harness(page)
        let beside = try find("beside", in: harness, page)
        click(harness, page, at: (beside.x + 1, beside.y), count: 4)
        let selection = try #require(harness.tui.screenSelection.current)
        #expect(selection.unit == .row)
        let text = try #require(selected(harness))
        #expect(text.contains("beside the card"))
        #expect(!text.contains("above the card") && !text.contains("below the card"))
    }
}
