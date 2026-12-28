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

/// A layout of the size it is given that places each subview `step` on from the one before, from its origin, at the
/// proposal it was handed.
private struct PlacesAll: Layout {
    var width: Int
    var height: Int
    var step = CellPoint(x: 0, y: 0)

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        ViewSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CellPoint(x: bounds.x + index * step.x, y: bounds.y + index * step.y), proposal: .unspecified)
        }
    }
}

/// A layout as big as it is offered, which stands each subview at its origin.
private struct TakesItsOffer: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        ViewSize(width: proposal.width ?? 6, height: proposal.height ?? 2)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: bounds.origin, proposal: .unspecified) }
    }
}

/// `text` on `count` rows.
private struct Column: View {
    let text: String
    let count: Int

    init(_ text: String, count: Int) {
        self.text = text
        self.count = count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<count, id: \.self) { _ in Text(verbatim: text) }
        }
    }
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

    // The same probe's "zero, placed" cases.
    @Test("Subviews placed in a layout of no size are drawn whole, over the view before and under the view after")
    func placedInALayoutOfNoSize() {
        let rows = TestApp(width: 6, height: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text("AAAAAA")
                PlacesAll(width: 6, height: 0, step: CellPoint(x: 3, y: 0)) {
                    Column("x", count: 2)
                    Column("y", count: 3)
                }
                Text("B")
            }
        }
        // From the row after the As, which the Bs' text is on too: the B is over the xs.
        #expect(rows.screen.lines == ["AAAAAA", "B  y", "x  y", "   y"])
        let columns = TestApp(width: 8, height: 1) {
            HStack(spacing: 0) {
                Text("AAAA")
                PlacesAll(width: 0, height: 1) { Text("wxyz") }
                Text("B")
            }
        }
        #expect(columns.screen.lines == ["AAAABxyz"])
        let alone = TestApp(width: 8, height: 2) {
            PlacesAll(width: 0, height: 0) { Text("wx") }.frame(width: 8, height: 2, alignment: .topLeading)
        }
        #expect(alone.screen.lines == ["wx", ""])
    }

    @Test("A layout of no size's subviews are cut where a view is clipped: by clipped(), and at a scroll view's edge")
    func placedPastTheLayoutIsClipped() {
        let clipped = TestApp(width: 6, height: 3) {
            VStack(alignment: .leading, spacing: 0) {
                Text("A")
                PlacesAll(width: 6, height: 0) { Column("x", count: 2) }.clipped()
            }
        }
        #expect(!clipped.screen.lines.joined().contains("x"))
        let framed = TestApp(width: 6, height: 3) {
            VStack(alignment: .leading, spacing: 0) {
                PlacesAll(width: 6, height: 0) { Column("x", count: 3) }
                    .frame(width: 6, height: 1, alignment: .topLeading).clipped()
                Text("A")
            }
        }
        #expect(framed.screen.lines.filter { $0.contains("x") }.count == 1)
        let scrolled = TestApp(width: 6, height: 4) {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        PlacesAll(width: 6, height: 0) { Column("x", count: 4) }
                        Text("  s")
                    }
                }
                .frame(width: 6, height: 2)
                Text("A")
            }
        }
        #expect(scrolled.screen.lines.filter { $0.contains("x") }.count == 2, "\(scrolled.screen.lines)")
    }

    /// A terminal out of rows squeezes a view to nothing, as a frame of no height does. The layout has a size of its
    /// own, and it is not drawn over the views below.
    @Test("A layout squeezed to no size is not drawn past it", arguments: [false, true])
    func squeezedToNothing(framed: Bool) {
        let app = TestApp(width: 6, height: 3) {
            VStack(alignment: .leading, spacing: 0) {
                Text("A")
                if framed {
                    TakesItsOffer { Column("x", count: 2) }.frame(height: 0)
                    VStackLayout(spacing: 0) { Text("x"); Text("x") }.frame(height: 0)
                    VStack(spacing: 0) { Text("x"); Text("x") }.frame(height: 0)
                } else {
                    TakesItsOffer { Column("x", count: 2) }
                    Column("B", count: 2).fixedSize()
                }
            }
        }
        #expect(!app.screen.lines.joined().contains("x"), "\(app.screen.lines)")
    }

    @Test("A Color in a layout of no size, offered nothing in particular, draws nothing")
    func fillerInALayoutOfNoSize() {
        let app = TestApp(width: 6, height: 2) {
            VStack(alignment: .leading, spacing: 0) {
                PlacesAll(width: 6, height: 0) { Color.red }
                PlacesNone(width: 6, height: 0) { Color.red }
                Text("A")
            }
        }
        let plain = TestApp(width: 6, height: 2) {
            VStack(alignment: .leading, spacing: 0) { Text("A") }
        }
        #expect(app.screen.styledLines == plain.screen.styledLines)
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
