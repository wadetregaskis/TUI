//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutFocusOrderTests.swift
//
//  Tab goes through a custom `Layout`'s subviews by where they are placed: by
//  rows from the top, left to right in a row, whatever order the content has
//  them in or `placeSubviews` places them in. Each subview's own controls stay
//  together, and the framework's stack and grid layouts go in their content's
//  order, as the stacks and grids do.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIGrid
import TUITesting

// MARK: - Fixtures

/// Puts each subview at a point of its own, in the order `calls`, and leaves
/// the rest unplaced. 60 cells by 12.
private struct Points: Layout {
    var points: [CellPoint]
    var calls: [Int]
    var offer: ProposedViewSize

    init(_ points: [(Int, Int)], calls: [Int]? = nil, offering offer: ProposedViewSize = .unspecified) {
        self.offer = offer
        self.points = points.map { CellPoint(x: $0.0, y: $0.1) }
        self.calls = calls ?? Array(points.indices)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        ViewSize(width: 60, height: 12)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for index in calls where subviews.indices.contains(index) {
            subviews[index].place(
                at: CellPoint(x: bounds.x + points[index].x, y: bounds.y + points[index].y), proposal: offer)
        }
    }
}

/// Two columns, the first subview on the right, as tall as the taller.
private struct RightThenLeft: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        let half = ProposedViewSize(width: (proposal.width ?? 40) / 2, height: nil)
        return ViewSize(
            width: proposal.width ?? 40, height: subviews.map { $0.sizeThatFits(half).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let half = ProposedViewSize(width: bounds.width / 2, height: nil)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CellPoint(x: bounds.x + (index == 0 ? bounds.width / 2 : 0), y: bounds.y), proposal: half)
        }
    }
}

/// A button named `name`, `lines` tall.
private struct Stop: View {
    let name: String
    var lines = 1

    init(_ name: String, lines: Int = 1) {
        self.name = name
        self.lines = lines
    }

    var body: some View {
        Button {} label: { Text(verbatim: Array(repeating: name, count: lines).joined(separator: "\n")) }
            .focusID(name).buttonStyle(.plain)
    }
}

/// Every name stated, in the order reduced.
private struct Names: PreferenceKey {
    static let defaultValue: [String] = []
    static func reduce(value: inout [String], nextValue: () -> [String]) { value += nextValue() }
}

/// What a view's preferences were reduced to, by reference.
@MainActor
private final class Stated {
    var names: [String] = []
}

// MARK: - Tests

// What SwiftUI does, measured:
// `Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED, LAYOUT-ORDER)/layoutfocus.out` and
// `layoutfocus2d.out`.
@MainActor
@Suite("The order the focus goes through a Layout's subviews in")
struct LayoutFocusOrderTests {
    /// What has the focus as `view` appears, and after each Tab, `count` in all.
    private func visits(_ count: Int, height: Int = 12, @ViewBuilder _ view: @escaping () -> some View) -> String {
        let app = TestApp(width: 60, height: height, content: view)
        var visited = [app.focusedID ?? "none"]
        for _ in 1..<count {
            app.press(.tab)
            visited.append(app.focusedID ?? "none")
        }
        return visited.joined(separator: " ")
    }

    @Test(
        "A row goes from left to right, whatever order its views were placed in",
        arguments: [[0, 1, 2], [2, 1, 0], [1, 2, 0], []])
    func rowWhateverThePlacementOrder(calls: [Int]) {
        // Unplaced, all three are at the centre: one place, so the content's order.
        let order = calls.isEmpty ? "a b c a" : "c a b c"
        #expect(visits(4) { Points([(20, 0), (40, 0), (0, 0)], calls: calls) { Stop("a"); Stop("b"); Stop("c") } } == order)
    }

    /// The probe's two-dimensional cases, each field three lines tall.
    static let shapes: [(name: String, points: [(Int, Int)], order: String)] = [
        ("content down each of two columns", [(0, 0), (0, 5), (20, 0), (20, 5)], "a c b d"),
        ("the right column a line lower", [(0, 0), (0, 5), (20, 1), (20, 6)], "a c b d"),
        ("the right column clear of the left", [(0, 0), (0, 6), (20, 3), (20, 9)], "a c b d"),
        ("b left of a, and a line lower", [(20, 0), (0, 1), (0, 9)], "b a c"),
        ("b left of a, sharing its last line", [(20, 0), (0, 2), (0, 9)], "b a c"),
        ("b left of a, just below it", [(20, 0), (0, 3), (0, 9)], "a b c"),
        ("steps up to the right", [(0, 2), (20, 1), (40, 0)], "a b c"),
    ]

    @Test("Views that share any line are a row, and rows go from the top", arguments: 0..<7)
    func rows(index: Int) {
        let (name, points, order) = Self.shapes[index]
        let names = ["a", "b", "c", "d"].prefix(points.count)
        let visited = visits(points.count) {
            Points(points) { ForEach(names, id: \.self) { Stop($0, lines: 3) } }
        }
        #expect(visited == order, "\(name)")
    }

    @Test("A view as tall as two rows is in the first of them, and leaves them two")
    func tallBesideRows() {
        let left = visits(5) {
            Points([(20, 0), (20, 4), (40, 0), (40, 4), (0, 0)]) {
                Stop("a", lines: 3); Stop("b", lines: 3); Stop("c", lines: 3); Stop("d", lines: 3)
                Stop("tall", lines: 7)
            }
        }
        #expect(left == "tall a c b d")
        let right = visits(5) {
            Points([(40, 0), (0, 0), (0, 4), (20, 0), (20, 4)]) {
                Stop("tall", lines: 7)
                Stop("a", lines: 3); Stop("b", lines: 3); Stop("c", lines: 3); Stop("d", lines: 3)
            }
        }
        #expect(right == "a c tall b d")
    }

    // Unlike SwiftUI's, which goes along the rows of both: `layoutfocus2d.out`, "a custom layout of two VStacks".
    @Test("A subview's own controls stay together", arguments: [false, true])
    func subviewsStayWhole(sections: Bool) {
        let visited = visits(4) {
            Points([(20, 0), (0, 0)]) {
                if sections {
                    VStack { Stop("a"); Stop("b") }.focusSection()
                    VStack { Stop("c"); Stop("d") }.focusSection()
                } else {
                    VStack { Stop("a"); Stop("b") }
                    VStack { Stop("c"); Stop("d") }
                }
            }
        }
        #expect(visited == "c d a b")
    }

    @Test("A view shorter than it is offered is in the rows it draws in, not the ones it was offered")
    func offeredMoreThanItTakes() {
        let visited = visits(4) {
            Points([(20, 0), (0, 0), (0, 4)], offering: ProposedViewSize(width: 10, height: 8)) {
                Stop("a"); Stop("b"); Stop("c")
            }
        }
        #expect(visited == "b a c b")
    }

    @Test("A view the layout leaves unplaced is visited where it is drawn, at the centre")
    func unplaced() {
        let visited = visits(3) {
            Points([(0, 0), (0, 0), (0, 11)], calls: [2, 0]) { Stop("a"); Stop("b"); Stop("c") }
        }
        #expect(visited == "a b c")
    }

    @Test("The stack and grid layouts go in their content's order, as the stacks and grids do")
    func frameworkLayoutsGoInContentOrder() {
        // Centred, the wide view starts further left than the narrow one before it.
        let layered = visits(2) { AnyLayout(ZStackLayout(alignment: .center)) { Stop("a"); Stop("wider") } }
        #expect(layered == visits(2) { ZStack(alignment: .center) { Stop("a"); Stop("wider") } })
        #expect(layered == "a wider")
        // `b` stands above `a` in their one row of cells.
        let grid = visits(3) {
            AnyLayout(GridLayout()) {
                GridRow {
                    Stop("a").gridCellAnchor(.bottom)
                    Stop("tall", lines: 5)
                    Stop("b").gridCellAnchor(.top)
                }
            }
        }
        #expect(grid == "a tall b")
    }

    @Test("A LazyHGrid goes along its rows, though its content goes down its columns")
    func lazyHGrid() {
        let visited = visits(4) {
            LazyHGrid(rows: [GridItem(.fixed(1)), GridItem(.fixed(1))]) {
                ForEach(["a", "b", "c", "d"], id: \.self) { Stop($0) }
            }
        }
        #expect(visited == "a c b d")
    }

    @Test("A preference is reduced in the content's order, whatever order the focus goes in")
    func preferencesReduceInContentOrder() {
        let stated = Stated()
        let app = TestApp(width: 60, height: 12) {
            Points([(40, 0), (0, 4), (0, 0)], calls: [1, 2, 0]) {
                Text("a").preference(key: Names.self, value: ["a"])
                Text("b").preference(key: Names.self, value: ["b"])
                Text("c").preference(key: Names.self, value: ["c"])
            }
            .onPreferenceChange(Names.self) { stated.names = $0 }
        }
        #expect(app.screen.contains("a"))
        #expect(stated.names == ["a", "b", "c"])
    }

    @Test("Holding a lazy stack in a scroll view, a layout goes as it does holding a plain one")
    func scrolledLazyStack() {
        func visited(lazily: Bool) -> String {
            visits(6, height: 6) {
                ScrollView {
                    RightThenLeft {
                        if lazily {
                            LazyVStack { ForEach(0..<40, id: \.self) { Stop("r\($0)") } }
                        } else {
                            VStack { ForEach(0..<40, id: \.self) { Stop("r\($0)") } }
                        }
                        VStack { Stop("x"); Stop("y") }
                    }
                }
            }
        }
        #expect(visited(lazily: false) == "x y r0 r1 r2 r3")
        #expect(visited(lazily: true) == visited(lazily: false))
    }
}
