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

    /// Whatever is off screen, the rows on it are the unscrolled column's.
    @Test("In a column scrolled to its end")
    func scrolledToTheEnd() {
        let cards = ForEach(0..<6, id: \.self) { card in
            Text(verbatim: "\(card)abcde\n\(card)    \(card)\n  \(card)").frame(width: 6, height: 3 + card % 2)
        }
        let whole = renderToBuffer(
            VStack(spacing: -2) { cards }.frame(width: 6),
            context: RenderContext(availableWidth: 12, availableHeight: 40, tuiContext: TUIContext())
                .isolatingRenderCache()
        ).lines.map(\.stripped)
        #expect(whole.count == 11, "six cards, each two lines over the one before")
        let lazy = ScrollView { LazyVStack(spacing: -2) { cards } }
        let eager = ScrollView { VStack(spacing: -2) { cards } }
        let trimmed = { (line: String) in line.trimmingCharacters(in: [" "]) }
        for shown in [
            rows(lazy.defaultScrollAnchor(.bottom).scrollIndicators(.hidden)),
            rows(eager.defaultScrollAnchor(.bottom).scrollIndicators(.hidden)),
        ] {
            #expect(shown.map(trimmed) == whole.suffix(5).map(trimmed))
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
