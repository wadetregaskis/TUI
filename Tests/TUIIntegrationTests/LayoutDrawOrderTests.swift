//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutDrawOrderTests.swift
//
//  A custom `Layout`'s overlapping subviews are drawn, and clicked, by
//  `zIndex` first and in the order of the layout's content within one,
//  whatever order `placeSubviews` placed them in: the order of the `place`
//  calls sets where each subview goes and nothing else.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIGestures
import TUITesting

// MARK: - Fixtures

/// Places the subviews whose positions are in `calls`, in that order, each
/// `step` cells right of the one before it in the content, and leaves the rest
/// unplaced. As wide as `width`, one line tall.
private struct Fanned: Layout {
    var calls: [Int]
    var step = 2
    var width = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        ViewSize(width: width, height: 1)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for index in calls where subviews.indices.contains(index) {
            subviews[index].place(at: CellPoint(x: bounds.x + index * step, y: bounds.y), proposal: .unspecified)
        }
    }
}

/// A layout of the size it is given that places none of its subviews.
private struct PlacesNone: Layout {
    var width: Int
    var height: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        ViewSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
}

// MARK: - Tests

// What SwiftUI does, measured:
// `Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED, LAYOUT-ORDER)/layoutplace.out` (the drawing) and
// `layoutfocus.out` (Tab).
@MainActor
@Suite("The order a Layout's overlapping subviews are drawn in")
struct LayoutDrawOrderTests {
    /// The one line `Fanned` draws three overlapping texts on, placed in the
    /// order `calls`, each at its z-index in `levels`.
    private func fan(_ calls: [Int], levels: [Double] = [0, 0, 0]) -> String {
        let app = TestApp(width: 12, height: 1) {
            Fanned(calls: calls) {
                Text("AAAA").zIndex(levels[0])
                Text("BBBB").zIndex(levels[1])
                Text("CCCC").zIndex(levels[2])
            }
        }
        return app.screen.lines.first ?? ""
    }

    @Test(
        "A later subview is drawn over an earlier one, whatever order they were placed in",
        arguments: [[0, 1, 2], [2, 1, 0], [1, 2, 0], [2, 0, 1]])
    func contentOrderWhateverThePlacementOrder(calls: [Int]) {
        // A at 0, B at 2, C at 4, four cells each.
        #expect(fan(calls) == "AABBCCCC")
    }

    @Test("zIndex comes first, and content order within one", arguments: [[0, 1, 2], [2, 1, 0], [1, 2, 0]])
    func zIndexFirst(calls: [Int]) {
        // The first raised: over the others, which keep their order.
        #expect(fan(calls, levels: [1, 0, 0]) == "AAAACCCC")
        // The last lowered: under the others, which keep their order.
        #expect(fan(calls, levels: [0, 0, -1]) == "AABBBBCC")
        // The middle one lowered: the first is over it, and the last.
        #expect(fan(calls, levels: [0, -1, 0]) == "AAAACCCC")
        // One level that is not zero is one level: content order again.
        #expect(fan(calls, levels: [2, 2, 2]) == "AABBCCCC")
        // Two on a level above the third keep their order between them.
        #expect(fan(calls, levels: [1, 1, 0]) == "AABBBBCC")
    }

    @Test("A subview left unplaced is drawn in its turn, under a later one that was placed")
    func unplacedTakesItsContentTurn() {
        // "aa" is unplaced, so centred: at 5 of 12. The twelve Bs are placed at the origin, and are later.
        let over = TestApp(width: 12, height: 1) {
            Fanned(calls: [1], step: 0) {
                Text("aa")
                Text("BBBBBBBBBBBB")
            }
        }
        #expect(over.screen.lines == ["BBBBBBBBBBBB"])
        // The other way round, the unplaced one is the later, and is drawn over the placed.
        let under = TestApp(width: 12, height: 1) {
            Fanned(calls: [0], step: 0) {
                Text("BBBBBBBBBBBB")
                Text("aa")
            }
        }
        #expect(under.screen.lines == ["BBBBBaaBBBBB"])
        // Between two that were placed backwards: over the first, under the last.
        let between = TestApp(width: 12, height: 1) {
            Fanned(calls: [2, 0], step: 3) {
                Text("AAAAAA")
                Text("bb")
                Text("CCCCCC")
            }
        }
        // A at 0..<6, b centred at 5..<7, C at 6..<12.
        #expect(between.screen.lines == ["AAAAAbCCCCCC"])
    }

    // The same probe: a 0 × 0 layout between two views of a `VStack`, its unplaced subview over the one before it
    // and under the one after.
    @Test("Unplaced in a layout of no rows in a column, it is drawn over the view before and under the view after")
    func unplacedInALayoutOfNoRows() {
        var appeared = 0
        let app = TestApp(width: 12, height: 3) {
            VStack(alignment: .leading, spacing: 0) {
                Text("AAAAAAAAAAAA")
                Text("BBBBBBBBBBBB")
                PlacesNone(width: 12, height: 0) {
                    // Two rows: centred on the edge between the Bs and the Cs.
                    VStack(spacing: 0) {
                        Text("xx")
                        Text("yy")
                    }
                    .onAppear { appeared += 1 }
                }
                Text("CCCCCCCCCCCC")
            }
        }
        #expect(app.screen.lines == ["AAAAAAAAAAAA", "BBBBBxxBBBBB", "CCCCCCCCCCCC"])
        #expect(appeared == 1)
    }

    @Test("Unplaced in a layout of no columns in a row, it is drawn over the view before and under the view after")
    func unplacedInALayoutOfNoColumns() {
        let app = TestApp(width: 8, height: 1) {
            HStack(spacing: 0) {
                Text("AAAA")
                PlacesNone(width: 0, height: 1) { Text("wxyz") }
                Text("BBBB")
            }
        }
        #expect(app.screen.lines == ["AAwxBBBB"])
    }

    @Test("Unplaced in a layout of no size, it takes the clicks where it is drawn")
    func unplacedPastTheLayoutIsClicked() {
        var tapped: [String] = []
        let app = TestApp(width: 8, height: 1) {
            HStack(spacing: 0) {
                Text("AAAA").onTapGesture { tapped.append("A") }
                PlacesNone(width: 0, height: 1) { Text("wx").onTapGesture { tapped.append("w") } }
            }
        }
        #expect(app.screen.lines == ["AAAwx"])
        app.click(at: CellPoint(x: 2, y: 0))
        app.click(at: CellPoint(x: 3, y: 0))
        app.click(at: CellPoint(x: 4, y: 0))
        #expect(tapped == ["A", "w", "w"])
    }

    @Test("A click where two overlap goes to the one drawn on top", arguments: [[0, 1], [1, 0]])
    func clickGoesToTheOneOnTop(calls: [Int]) {
        var tapped: [String] = []
        let app = TestApp(width: 12, height: 1) {
            Fanned(calls: calls) {
                Text("AAAA").onTapGesture { tapped.append("A") }
                Text("BBBB").onTapGesture { tapped.append("B") }
            }
        }
        #expect(app.screen.lines == ["AABBBB"])
        app.click(at: CellPoint(x: 1, y: 0))
        app.click(at: CellPoint(x: 2, y: 0))
        app.click(at: CellPoint(x: 3, y: 0))
        #expect(tapped == ["A", "B", "B"])
    }

    @Test("A click where two overlap goes to the raised one, placed first or last", arguments: [[0, 1], [1, 0]])
    func clickGoesToTheRaisedOne(calls: [Int]) {
        var tapped: [String] = []
        let app = TestApp(width: 12, height: 1) {
            Fanned(calls: calls) {
                Text("AAAA").onTapGesture { tapped.append("A") }.zIndex(1)
                Text("BBBB").onTapGesture { tapped.append("B") }
            }
        }
        #expect(app.screen.lines == ["AAAABB"])
        app.click(at: CellPoint(x: 3, y: 0))
        app.click(at: CellPoint(x: 4, y: 0))
        #expect(tapped == ["A", "B"])
    }

    // Tab is not part of this: it goes through a layout's subviews in the
    // order they were placed, as it did (SwiftUI's goes by where they are).
    @Test("Tab still visits the subviews in the order they were placed", arguments: [[0, 1, 2], [2, 1, 0], [1, 2, 0]])
    func tabOrderIsThePlacementOrder(calls: [Int]) {
        let app = TestApp(width: 30, height: 1) {
            Fanned(calls: calls, step: 8, width: 30) {
                Button("a") {}.focusID("a")
                Button("b") {}.focusID("b")
                Button("c") {}.focusID("c")
            }
        }
        var visited = [app.focusedID ?? "none"]
        for _ in 0..<2 {
            app.press(.tab)
            visited.append(app.focusedID ?? "none")
        }
        #expect(visited == calls.map { ["a", "b", "c"][$0] })
    }
}
