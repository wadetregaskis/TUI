//  🖥️ TUI — A Terminal UI framework for Swift
//  TableLoopElementDropTests.swift
//
//  A loop of table rows whose elements make several rows each, or none, with
//  `.dropDestination(for:action:)`. The action's index is an offset into the
//  loop's collection; it was the place among the loop's ROWS. Two orders of
//  two rows gave 4 for a drop after the last row, where the
//  `insert(contentsOf:at:)` the index is for traps, and 2 for a drop between
//  the two orders.
//
//  A loop of one row an element, where the two are one number, is
//  `TableRowDragAndDropTests`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUIDragAndDrop
@testable import TUIFoundation
import TUITables
@testable import TUITestSupport

@MainActor
@Suite("A drop among a table loop's elements of several rows lands at an element's offset")
struct TableLoopElementDropTests {
    private struct Line: Identifiable {
        let id: String
        var text: String { id }
    }

    private struct Order: Identifiable {
        let id: String
        var isOpen = true
    }

    /// How the orders are drawn.
    private enum Shape {
        /// A summary row and a total row from each order.
        case pairs
        /// The same, beneath an open branch.
        case branch
        /// A summary row from each open order, and none from a closed one.
        case openOnly
    }

    @TableRowBuilder<Line>
    private static func rows(of order: Order, _ shape: Shape) -> some TableRowContent<Line> {
        if shape == .openOnly {
            if order.isOpen { TableRow(Line(id: order.id + " sum")) }
        } else {
            TableRow(Line(id: order.id + " sum"))
            TableRow(Line(id: order.id + " total"))
        }
    }

    /// Drags a chip from above the table to the row drawing `target` (or the
    /// line `below` it), lets the gap settle, drops, and answers the indices
    /// the loop was handed and the lines drawn at rest and while the drag
    /// hovered.
    private func drop(
        on target: String, below: Int = 0, _ orders: [Order], _ shape: Shape
    ) -> (indices: [Int], resting: [String], hovering: [String]) {
        var indices: [Int] = []
        let harness = InputChainHarness(width: 30, height: 18)
        func build() -> some View {
            VStack(alignment: .leading, spacing: 0) {
                Text("CHIP").draggable("seed")
                Table(of: Line.self) {
                    TableColumn("Text", value: \.text)
                } rows: {
                    if shape == .branch {
                        DisclosureTableRow(Line(id: "root"), isExpanded: .constant(true)) {
                            ForEach(orders) { Self.rows(of: $0, shape) }
                                .dropDestination(for: String.self) { _, index in indices.append(index) }
                        }
                    } else {
                        ForEach(orders) { Self.rows(of: $0, shape) }
                            .dropDestination(for: String.self) { _, index in indices.append(index) }
                    }
                }
            }
        }
        let resting = harness.frame(build())
        let row = (resting.lines.firstIndex { $0.stripped.contains(target) } ?? -1) + below
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 1, y: 0))
        harness.frame(build())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 2, y: row))
        harness.frame(build())
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 3, y: row))
        let hovering = harness.frame(build())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 3, y: row))
        harness.frame(build())
        return (indices, resting.lines.map(\.stripped), hovering.lines.map(\.stripped))
    }

    private let two = [Order(id: "a"), Order(id: "b")]

    @Test("After the last row, the index is the number of elements")
    func afterTheLastRow() {
        #expect(drop(on: "b total", below: 1, two, .pairs).indices == [2], "two orders, four rows")
    }

    @Test("On an element's first row, the index is that element's")
    func betweenTwoElements() {
        #expect(drop(on: "b sum", two, .pairs).indices == [1])
    }

    @Test("On an element's second row, the drop lands before that element, and the gap opens above it")
    func insideAnElement() {
        let dropped = drop(on: "b total", two, .pairs)
        #expect(dropped.indices == [1])
        // The element's first row moves down a line for the gap above it. (Its
        // second is under the picture the drag carries, and is not looked for.)
        let resting = dropped.resting.firstIndex { $0.contains("b sum") } ?? -1
        let hovering = dropped.hovering.firstIndex { $0.contains("b sum") } ?? -1
        #expect(hovering == resting + 1, "the gap did not open above the element: \(dropped.hovering)")
        #expect(dropped.hovering.firstIndex { $0.contains("a total") } == resting - 1, "\(dropped.hovering)")
    }

    @Test("Beneath a branch, the index counts the loop's elements too")
    func beneathABranch() {
        #expect(drop(on: "b sum", two, .branch).indices == [1])
        #expect(drop(on: "b total", below: 1, two, .branch).indices == [2])
    }

    @Test("An element that makes no row is counted")
    func elementsOfNoRow() {
        let orders = [Order(id: "a"), Order(id: "b", isOpen: false), Order(id: "c")]
        #expect(drop(on: "c sum", orders, .openOnly).indices == [2], "a and the closed b come before it")
        #expect(drop(on: "c sum", below: 1, orders, .openOnly).indices == [3], "three orders, two rows")
    }
}
