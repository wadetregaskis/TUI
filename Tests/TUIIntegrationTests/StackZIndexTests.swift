//  🖥️ TUI — A Terminal UI framework for Swift
//  StackZIndexTests.swift
//
//  `.zIndex` orders the children of every container that lets them overlap,
//  not only a `ZStack`'s: SwiftUI's modifier "controls the display order of
//  overlapping views" (Apple's documentation of `View.zIndex(_:)`), and the
//  children of a row, a column or a `Layout` overlap wherever an `.offset`, a
//  negative padding or the layout's own placement puts them. A stack drew a
//  settled row or column in declaration order whatever the z-indices, as a
//  `Layout` drew its subviews in the order it placed them.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIGestures
import TUIGrid
import TUITesting

/// Every subview at the layout's origin, one over the next.
private struct Piled: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return ViewSize(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: CellPoint(x: bounds.x, y: bounds.y), proposal: .unspecified)
        }
    }
}

@MainActor
@Suite("zIndex in a stack and a Layout")
struct StackZIndexTests {
    @Test("A raised view in a row stays over a later sibling moved onto it")
    func rowKeepsTheRaisedViewOnTop() {
        let app = TestApp(width: 10, height: 1) {
            HStack(spacing: 0) {
                Text("AAAA").zIndex(1)
                Text("BBBB").offset(x: -2)
            }
        }
        #expect(app.screen.lines == ["AAAABB"])
    }

    @Test("A raised view moved onto a later sibling in a row is drawn over it")
    func rowDrawsARaisedOffsetViewOver() {
        let raised = TestApp(width: 10, height: 1) {
            HStack(spacing: 0) {
                Text("AAAA").offset(x: 2).zIndex(1)
                Text("BBBB")
            }
        }
        #expect(raised.screen.lines == ["  AAAABB"])
        // Not raised, the later sibling is drawn over it, as before.
        let flat = TestApp(width: 10, height: 1) {
            HStack(spacing: 0) {
                Text("AAAA").offset(x: 2)
                Text("BBBB")
            }
        }
        #expect(flat.screen.lines == ["  AABBBB"])
    }

    @Test("A raised view in a column stays over a later sibling moved onto it")
    func columnKeepsTheRaisedViewOnTop() {
        let app = TestApp(width: 10, height: 2) {
            VStack(alignment: .leading, spacing: 0) {
                Text("AAAA").zIndex(1)
                Text("BB").offset(y: -1)
            }
        }
        #expect(app.screen.lines == ["AAAA", ""])
    }

    @Test("A Layout draws its subviews in ascending z-index")
    func layoutDrawsByZIndex() {
        let app = TestApp(width: 10, height: 1) {
            Piled {
                Text("AAAA").zIndex(1)
                Text("BB")
            }
        }
        #expect(app.screen.lines == ["AAAA"])
    }

    @Test("A grid draws its cells in ascending z-index")
    func gridDrawsByZIndex() {
        let app = TestApp(width: 10, height: 1) {
            Grid(horizontalSpacing: 0) {
                GridRow {
                    Text("AAAA").zIndex(1)
                    Text("BBBB").offset(x: -2)
                }
            }
        }
        #expect(app.screen.lines == ["AAAABB"])
    }

    @Test("A raised row in a lazy column stays over a later row moved onto it")
    func lazyColumnKeepsTheRaisedRowOnTop() {
        let app = TestApp(width: 10, height: 2) {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("AAAA").zIndex(1)
                Text("BB").offset(y: -1)
            }
        }
        #expect(app.screen.lines == ["AAAA", ""])
        // Not raised, the later row is drawn over it, as before.
        let flat = TestApp(width: 10, height: 2) {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("AAAA")
                Text("BB").offset(y: -1)
            }
        }
        #expect(flat.screen.lines == ["BBAA", ""])
    }

    @Test("A raised row in a lazy column a scroll view windows stays on top, on every windowed path")
    func windowedLazyColumnKeepsTheRaisedRowOnTop() {
        // Two rows written out: the viewport's path.
        let written = TestApp(width: 10, height: 3) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("AAAA").zIndex(1)
                    Text("BB").offset(y: -1)
                }
            }
        }
        #expect(written.screen.lines.first?.hasPrefix("AAAA") == true, "\(written.screen.lines)")
        // A hundred rows of one height: the uniform window.
        let uniform = TestApp(width: 10, height: 3) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<100, id: \.self) { index in
                        Text(index == 0 ? "AAAA" : "BB\(index)")
                            .offset(y: index == 1 ? -1 : 0)
                            .zIndex(index == 0 ? 1 : 0)
                    }
                }
            }
        }
        #expect(uniform.screen.lines.first?.hasPrefix("AAAA") == true, "\(uniform.screen.lines)")
        // Hundreds of rows of differing heights: the anchored window.
        let anchored = TestApp(width: 10, height: 3) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<400, id: \.self) { index in
                        Text(index == 0 ? "AAAA" : index.isMultiple(of: 3) ? "C\(index)\nc" : "BB\(index)")
                            .offset(y: index == 1 ? -1 : 0)
                            .zIndex(index == 0 ? 1 : 0)
                    }
                }
            }
        }
        #expect(anchored.screen.lines.first?.hasPrefix("AAAA") == true, "\(anchored.screen.lines)")
    }

    @Test("A raised view in a lazy row stays over a later sibling moved onto it")
    func lazyRowKeepsTheRaisedViewOnTop() {
        let app = TestApp(width: 10, height: 1) {
            LazyHStack(spacing: 0) {
                Text("AAAA").zIndex(1)
                Text("BBBB").offset(x: -2)
            }
        }
        #expect(app.screen.lines == ["AAAABB"])
    }

    @Test("A click lands on the raised row of a lazy column where it is drawn over the next")
    func clickGoesToTheRaisedLazyRow() {
        var tapped: [String] = []
        let app = TestApp(width: 10, height: 2) {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("AAAA").onTapGesture { tapped.append("A") }.zIndex(1)
                Text("BB").onTapGesture { tapped.append("B") }.offset(x: 3, y: -1)
            }
        }
        app.click(at: CellPoint(x: 3, y: 0))
        app.click(at: CellPoint(x: 4, y: 0))
        #expect(tapped == ["A", "B"])
    }

    @Test("A click lands on the raised view where it is drawn over its sibling")
    func clickGoesToTheRaisedView() throws {
        var tapped: [String] = []
        let app = TestApp(width: 10, height: 1) {
            HStack(spacing: 0) {
                Text("AAAA").onTapGesture { tapped.append("A") }.zIndex(1)
                Text("BBBB").onTapGesture { tapped.append("B") }.offset(x: -2)
            }
        }
        app.click(at: CellPoint(x: 3, y: 0))
        app.click(at: CellPoint(x: 5, y: 0))
        #expect(tapped == ["A", "B"])
    }

    @Test("NaN zIndex normalizes to 0 and sorts cleanly with 16+ siblings including infinities")
    func nanAndInfiniteZIndexSortSafely() {
        let app = TestApp(width: 10, height: 1) {
            ZStack {
                ForEach(0..<16, id: \.self) { index in
                    Text("L\(index)").zIndex(Double(index - 8))
                }
                Text("NEG").zIndex(-.infinity)
                Text("NAN").zIndex(.nan)
                Text("INF").zIndex(.infinity)
            }
        }
        // Infinity draws last (on top of all finite and NaN layers).
        #expect(app.screen.lines.first?.hasPrefix("INF") == true, "\(app.screen.lines)")

        // With only NaN and a positive layer, NaN behaves as 0 (under zIndex 1).
        let under = TestApp(width: 10, height: 1) {
            ZStack {
                Text("NAN").zIndex(.nan)
                Text("ONE").zIndex(1)
            }
        }
        #expect(under.screen.lines == ["ONE"])

        // With only NaN and a negative layer, NaN behaves as 0 (over zIndex -1).
        let over = TestApp(width: 10, height: 1) {
            ZStack {
                Text("NAN").zIndex(.nan)
                Text("NEG").zIndex(-1)
            }
        }
        #expect(over.screen.lines == ["NAN"])
    }
}
