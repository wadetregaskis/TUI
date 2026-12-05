//  🖥️ TUI — A Terminal UI framework for Swift
//  ListHugMeasureTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport
@testable import TUIView

/// A hugging `List` — `.fixedSize(horizontal:)`, or the sidebar a
/// `NavigationSplitView` sizes — has to know how wide every row is, and it
/// used to find out by rendering every row, every frame, in a measure pass
/// the row memo could not serve: 93% of a split-view frame over a
/// 2,000-row list. It measures instead, and the second frame is served
/// from the size memo.
@MainActor
@Suite("A hugging list measures its rows rather than rendering them")
struct ListHugMeasureTests {

    /// A leaf that counts how it was asked. Fixed-size, so a row's width is
    /// its own and the hug has something to compare.
    private struct CountingCell: View, Renderable, Layoutable {
        let width: Int
        var body: Never { fatalError("CountingCell renders via Renderable") }
        func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
            unsafe Counters.measures += 1
            return ViewSize.fixed(width, 1)
        }
        func renderToBuffer(context: RenderContext) -> FrameBuffer {
            unsafe Counters.renders += 1
            return FrameBuffer(text: String(repeating: "x", count: width))
        }
    }

    private enum Counters {
        nonisolated(unsafe) static var measures = 0
        nonisolated(unsafe) static var renders = 0
        static func reset() {
            unsafe measures = 0
            unsafe renders = 0
        }
    }

    private struct Item: Identifiable, Equatable {
        let id: Int
        let width: Int
    }

    private static func context(width: Int = 60, height: Int = 8) -> RenderContext {
        RenderContext(availableWidth: width, availableHeight: height, tuiContext: TUIContext())
    }

    @Test("Hugging 200 rows renders none of them off-screen, and the width is still the widest row's")
    func hugMeasuresEveryRowAndRendersOnlyTheVisibleOnes() {
        let items = (0..<200).map { Item(id: $0, width: 5 + $0 % 17) }
        let list = List(items) { item in CountingCell(width: item.width) }
            .fixedSize(horizontal: true)
        let tui = TUIContext()
        let context = RenderContext(availableWidth: 60, availableHeight: 8, tuiContext: tui)
        Counters.reset()
        tui.stateStorage.beginRenderPass()
        let buffer = renderToBuffer(list, context: context)
        tui.stateStorage.endRenderPass()
        // The widest row is 5 + 16 = 21 cells, plus the gutters and the border.
        #expect(buffer.width < 60, "hugged, not filled")
        #expect(buffer.width >= 21)
        unsafe #expect(Counters.renders <= 8 + 2, "only the rows on screen render: \(Counters.renders)")
        // The rows on screen render before the hug walks, and answer it from
        // that render; every other row answers with a measure. So the two
        // together cover every row, and neither covers one twice over.
        unsafe #expect(
            Counters.measures + Counters.renders >= 200,
            "every row was measured or drawn for the hug: \(Counters.measures) + \(Counters.renders)")
        unsafe #expect(Counters.measures >= 200 - 10, "the off-screen rows measured: \(Counters.measures)")
    }

    /// An eager row's measure keeps its layout for the pass, for its draw
    /// (`HStackRowComposition.swift`); the hug measures every row and the
    /// frame draws the window's few, so a row the walk only sized kept one
    /// until the pass ended: kitchensink's 2,000-row sidebar held 2.7 MB.
    @Test("Hugging 200 eager rows keeps no layout for a row it only sized, and draws what it drew")
    func hugKeepsNoLayoutForRowsItOnlySized() {
        let items = (0..<200).map { Item(id: $0, width: 5 + $0 % 17) }
        func list() -> some View {
            List(items) { item in
                HStack {
                    Text("#\(item.id)")
                    Text(String(repeating: "x", count: item.width))
                }
            }
            .fixedSize(horizontal: true)
        }
        let tui = TUIContext()
        var context = RenderContext(availableWidth: 60, availableHeight: 8, tuiContext: tui)
        context.environment.installVolatileReadTracker(VolatileReadTracker())
        tui.stateStorage.beginRenderPass()
        tui.renderCache.beginRenderPass()
        let buffer = renderToBuffer(list(), context: context)
        tui.stateStorage.endRenderPass()
        // The window's eight rows and the walk's none.
        #expect(
            tui.renderCache.rowLayoutCounts.kept <= 8 + 2,
            "row layouts kept: \(tui.renderCache.rowLayoutCounts.kept)")
        #expect(tui.renderCache.keepsRowLayouts, "the walk's scope ended with it")
        let fresh = renderToBuffer(list(), context: Self.context())
        #expect(buffer.lines.map(\.stripped) == fresh.lines.map(\.stripped))
    }

    @Test("The second frame's hug is answered by the size memo, not by measuring again")
    func secondFrameIsServedFromTheSizeMemo() {
        let items = (0..<120).map { Item(id: $0, width: 4 + $0 % 9) }
        let list = List(items) { item in CountingCell(width: item.width) }
            .fixedSize(horizontal: true)
        let tui = TUIContext()
        let context = RenderContext(availableWidth: 60, availableHeight: 8, tuiContext: tui)
        for _ in 0..<2 {
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            _ = renderToBuffer(list, context: context)
            tui.renderCache.removeInactive()
            tui.stateStorage.endRenderPass()
        }
        Counters.reset()
        tui.stateStorage.beginRenderPass()
        tui.renderCache.beginRenderPass()
        _ = renderToBuffer(list, context: context)
        tui.stateStorage.endRenderPass()
        unsafe #expect(Counters.measures < 120, "the hug measured rows that the memo should have answered: \(Counters.measures)")
    }

    @Test("Unchanged data: the third frame's hug walks no rows at all; changed data walks them again")
    func hugIsMemoisedOnTheData() {
        let items = (0..<150).map { Item(id: $0, width: 4 + $0 % 9) }
        let tui = TUIContext()
        let context = RenderContext(availableWidth: 60, availableHeight: 8, tuiContext: tui)
        func frame(_ items: [Item]) -> FrameBuffer {
            let list = List(items) { item in CountingCell(width: item.width) }.fixedSize(horizontal: true)
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            let buffer = renderToBuffer(list, context: context)
            tui.renderCache.removeInactive()
            tui.stateStorage.endRenderPass()
            return buffer
        }
        _ = frame(items)
        _ = frame(items)
        Counters.reset()
        let steady = frame(items)
        // The rows on screen still draw (and measure by drawing); every row
        // beyond them is answered by the list's own memo, not by a walk.
        unsafe #expect(Counters.measures <= 10, "the hug was served from the list memo: \(Counters.measures)")
        #expect(steady.width >= 12 && steady.width < 60)

        var wider = items
        wider[100] = Item(id: 100, width: 30)
        Counters.reset()
        let changed = frame(wider)
        #expect(changed.width > steady.width, "a wider row widened the hug: \(changed.width) vs \(steady.width)")
        unsafe #expect(Counters.measures >= 100, "changed data walked the rows again: \(Counters.measures)")
    }

    /// Rows written out — a section — have no data a list can compare, and
    /// were walked whole at every ask; the tab view's sidebar was asked about
    /// ten times a frame (SIDEBAR-GRAD). Their builder can say what they draw
    /// (`_SignedListRows`), and the width is kept against that.
    @Test(
        "Written-out rows that say what they draw: the third frame's hug walks none; another signature walks again",
        arguments: [true, false])
    func signedRowsAreServed(signed: Bool) {
        let items = (0..<150).map { LooseItem(id: $0, width: 4 + $0 % 9) }
        let tui = TUIContext()
        let context = RenderContext(availableWidth: 60, availableHeight: 8, tuiContext: tui)
        func frame(_ items: [LooseItem]) -> FrameBuffer {
            let list = List {
                _SignedListRows(signature: signed ? AnyEquatableBox(items.map(\.width)) : nil) {
                    Section("Rows") {
                        ForEach(items) { item in CountingCell(width: item.width) }
                    }
                }
            }
            .fixedSize(horizontal: true)
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            let buffer = renderToBuffer(list, context: context)
            tui.renderCache.removeInactive()
            tui.stateStorage.endRenderPass()
            return buffer
        }
        _ = frame(items)
        _ = frame(items)
        Counters.reset()
        let steady = frame(items)
        if signed {
            unsafe #expect(Counters.measures <= 10, "the hug was served from the list memo: \(Counters.measures)")
        } else {
            unsafe #expect(Counters.measures >= 100, "precondition: unsigned rows are walked: \(Counters.measures)")
        }
        #expect(steady.width >= 12 && steady.width < 60)

        var wider = items
        wider[100] = LooseItem(id: 100, width: 30)
        Counters.reset()
        let changed = frame(wider)
        #expect(changed.width > steady.width, "a wider row widened the hug: \(changed.width) vs \(steady.width)")
        unsafe #expect(Counters.measures >= 100, "changed rows walked again: \(Counters.measures)")
    }

    /// Not `Equatable`, so no row memo answers for its rows: a walk measures
    /// every one of them.
    private struct LooseItem: Identifiable {
        let id: Int
        let width: Int
    }
}
