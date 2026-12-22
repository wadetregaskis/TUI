//  🖥️ TUI — A Terminal UI framework for Swift
//  OverlapClearCellsTests.swift
//
//  A child a negative gap pulls over the one before it covers it only where it
//  draws, as in SwiftUI (`Tools/SwiftUIProbes/Overlapping children in a stack
//  (OVERLAP-CLEAR)/overlapclear.out`): in a column, a row, their lazy twins,
//  scrolled or not, and beside a `safeAreaInset`. `StackClearCellsTests` asks
//  the same of a `ZStack`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("A child pulled over another covers it only where it draws")
struct OverlapClearCellsTests {
    private func draw(_ view: some View) -> FrameBuffer {
        renderToBuffer(
            view,
            context: RenderContext(availableWidth: 12, availableHeight: 5, tuiContext: TUIContext())
                .isolatingRenderCache())
    }

    private func rows(_ view: some View) -> [String] { draw(view).lines.map(\.stripped) }

    /// Three rows of letters, and as many with an X and a Y in the middle one.
    private var ground: some View { Text(verbatim: "abcdef\nabcdef\nabcdef") }
    private var mark: some View { Text(verbatim: "X  Y").frame(width: 6, height: 3, alignment: .center) }

    @Test("In a column, eager or lazy")
    func column() {
        let expected = ["abcdef", "abcdef", "aXcdYf", "      "]
        #expect(rows(VStack(spacing: -2) { ground; mark }) == expected)
        #expect(rows(LazyVStack(spacing: -2) { ground; mark }) == expected)
    }

    @Test("In a row, eager or lazy")
    func row() {
        let expected = ["abcdef  ", "abcXef Y", "abcdef  "]
        let pulled = Text(verbatim: "X   Y").frame(width: 6, height: 3, alignment: .trailing)
        #expect(rows(HStack(spacing: -4) { ground; pulled }) == expected)
        #expect(rows(LazyHStack(spacing: -4) { ground; pulled }) == expected)
    }

    @Test("In a scrolled column and row")
    func scrolled() {
        let column = rows(ScrollView { LazyVStack(spacing: -2) { ground; mark } }.scrollIndicators(.hidden))
        #expect(column.prefix(3).map { $0.trimmingCharacters(in: [" "]) } == ["abcdef", "abcdef", "aXcdYf"])
        let eager = rows(ScrollView { VStack(spacing: -2) { ground; mark } }.scrollIndicators(.hidden))
        #expect(eager.prefix(3).map { $0.trimmingCharacters(in: [" "]) } == ["abcdef", "abcdef", "aXcdYf"])
    }

    @Test("In a lazy column's section")
    func section() {
        let column = LazyVStack(spacing: -2) { Section { ground; mark } }
        #expect(rows(column).prefix(3) == ["abcdef", "abcdef", "aXcdYf"])
    }

    /// Whatever is off screen, the rows on it are the unscrolled column's —
    /// measured one by one, placed by a common height, or, past 256 rows of
    /// different heights, outward from the one on screen.
    @Test(
        "In a column scrolled to its end",
        arguments: [(count: 6, uneven: true), (count: 40, uneven: false), (count: 300, uneven: true)])
    func scrolledToTheEnd(count: Int, uneven: Bool) {
        let cards = ForEach(0..<count, id: \.self) { card in
            Text(verbatim: "\(card)abcde\n\(card % 10)    \(card % 10)\n  \(card % 7)")
                .frame(width: 9, height: 3 + (uneven ? card % 2 : 0))
        }
        let whole = renderToBuffer(
            VStack(spacing: -2) { cards }.frame(width: 9),
            context: RenderContext(availableWidth: 12, availableHeight: 1_000, tuiContext: TUIContext())
                .isolatingRenderCache()
        ).lines.map(\.stripped)
        #expect(whole.count == 2 + count + (uneven ? count / 2 : 0), "each two lines over the one before")
        let trimmed = { (line: String) in line.trimmingCharacters(in: [" "]) }
        for lazy in [false, true] {
            let content = lazy ? AnyView(LazyVStack(spacing: -2) { cards }) : AnyView(VStack(spacing: -2) { cards })
            let page = ScrollView { content }.defaultScrollAnchor(.bottom).scrollIndicators(.hidden)
            let context = RenderContext(availableWidth: 12, availableHeight: 5, tuiContext: TUIContext())
                .isolatingRenderCache()
            // A lazy column learns its rows' heights as it draws them.
            var shown: [String] = []
            for _ in 0..<4 { shown = renderToBuffer(page, context: context).lines.map(\.stripped) }
            #expect(shown.map(trimmed) == whole.suffix(5).map(trimmed), "\(lazy ? "lazy" : "eager")")
        }
    }

    @Test("Beside a safe-area inset")
    func safeAreaInset() {
        let inset = ground.fixedSize().safeAreaInset(edge: .bottom, spacing: -3) { mark }
        #expect(rows(inset) == ["abcdef", "aXcdYf", "abcdef"])
    }

    @Test("Each child of many shows the ones under it")
    func chain() {
        let row = HStack(spacing: -5) {
            Text(verbatim: "abcdef")
            Text(verbatim: "1    2")
            Text(verbatim: "3    4")
        }
        #expect(rows(row) == ["a13def24"])
    }
}
