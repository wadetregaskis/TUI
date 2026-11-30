//  🖥️ TUI — A Terminal UI framework for Swift
//  HStackRowCompositionTests.swift
//
//  An eager row lays its children out in its measure, and its draw, which
//  follows at the same width, takes that layout where the per-pass measure
//  memo would have served it the same sizes (`HStackRowComposition.swift`):
//  under whatever environment asks, as the memo serves it; at the measure's
//  height, or any height a natural layout holds at; and for the same
//  children. A row whose children state its gaps or guides is not kept.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("An eager row's draw takes the layout its measure made")
struct HStackRowCompositionTests {
    /// The render loop's shape: an isolated cache, state storage, and the
    /// volatile-read tracker whose presence turns the pass's memos on.
    private func memoisedContext(width: Int = 40, height: Int = 30) -> RenderContext {
        var context = makeRenderContext(width: width, height: height)
        let storage = StateStorage()
        context.environment.stateStorage = storage
        context.stateStorage = storage
        context.environment.installVolatileReadTracker(VolatileReadTracker())
        return context
    }

    private func row() -> some View {
        HStack {
            Text("#1").foregroundStyle(.secondary)
            Text("slug")
            Spacer()
            Text("bar")
        }
    }

    /// What the same row draws with nothing kept: the picture each case must
    /// match.
    private func freshPicture<V: View>(_ view: V, width: Int, height: Int) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: height)).lines.map(\.stripped)
    }

    @Test("Measured and drawn in one pass, a row is laid out once")
    func measureThenDrawShareOneLayout() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        let view = row()
        let size = measureChild(view, proposal: .unspecified, context: context)
        let lookups = cache.measureMemoTotals.hits + cache.measureMemoTotals.misses
        var drawContext = context
        drawContext.availableHeight = size.height
        let drawn = renderToBuffer(view, context: drawContext)

        #expect(cache.rowLayoutCounts.kept == 1)
        #expect(cache.rowLayoutCounts.served == 1)
        #expect(
            cache.measureMemoTotals.hits + cache.measureMemoTotals.misses == lookups,
            "the draw measured no child again")
        #expect(drawn.lines.map(\.stripped) == freshPicture(view, width: 40, height: size.height))
    }

    @Test("Drawn under a scroll view's window it was measured without, the row still takes its layout")
    func theScrollWindowIsLeftOut() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        let view = row()
        _ = measureChild(view, proposal: .unspecified, context: context)
        var drawContext = context
        drawContext.environment.scrollContentWindow = ScrollContentWindow(offset: 0, viewportHeight: 8)
        let drawn = renderToBuffer(view, context: drawContext)

        #expect(cache.rowLayoutCounts.served == 1)
        #expect(drawn.lines.map(\.stripped) == freshPicture(view, width: 40, height: 30))
    }

    @Test("A row whose children may state their gaps keeps nothing")
    func statedGapsKeepNothing() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        // The inner row leads with a spacer, so it states its leading edge to
        // the outer one, which asks it in its context.
        let view = HStack {
            Text("a")
            HStack {
                Spacer()
                Text("b")
            }
        }
        _ = measureChild(view, proposal: .unspecified, context: context)
        let drawn = renderToBuffer(view, context: context)

        // The inner row's alone, and that one serves nothing: it is drawn at
        // the width the outer row deals it, not the one it was measured at.
        #expect(cache.rowLayoutCounts.kept == 1)
        #expect(cache.rowLayoutCounts.served == 0)
        #expect(drawn.lines.map(\.stripped) == freshPicture(view, width: 40, height: 30))
    }

    @Test("A row squeezed below its children's widths is served only at the height it was measured at")
    func aSqueezedRowHoldsOnlyAtItsOwnHeight() throws {
        let view = HStack {
            Text("aaaaaaaaaaaa")
            Text("bbbbbbbbbbbb")
        }
        // Measured at 30 rows, drawn in one: the squeeze measured the texts at
        // widths short of their ideal, answers the layout's naturalness does
        // not cover, so a draw at another height lays out afresh.
        let shorter = memoisedContext(width: 10, height: 30)
        let shorterCache = try #require(shorter.renderCache)
        _ = measureChild(view, proposal: .unspecified, context: shorter)
        var oneRow = shorter
        oneRow.availableHeight = 1
        let squeezed = renderToBuffer(view, context: oneRow)
        #expect(shorterCache.rowLayoutCounts.served == 0)
        #expect(squeezed.lines.map(\.stripped) == freshPicture(view, width: 10, height: 1))

        // At the height it was measured at, the layout is the one the draw
        // would make.
        let same = memoisedContext(width: 10, height: 30)
        let sameCache = try #require(same.renderCache)
        _ = measureChild(view, proposal: .unspecified, context: same)
        let drawn = renderToBuffer(view, context: same)
        #expect(sameCache.rowLayoutCounts.served == 1)
        #expect(drawn.lines.map(\.stripped) == freshPicture(view, width: 10, height: 30))
    }

    @Test("A row measured at another width than its context's keeps nothing")
    func aProposedWidthKeepsNothing() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        _ = measureChild(row(), proposal: ProposedViewSize(width: 20, height: nil), context: context)
        #expect(cache.rowLayoutCounts.kept == 0)
    }

    @Test("Content of views that are each one child is its elements; an if, a loop or an erased view is not")
    func contentIsItsElementsByType() {
        #expect(contentIsItsElements(Text.self))
        #expect(contentIsItsElements(TupleView<Text, Spacer, Text>.self))
        #expect(contentIsItsElements(OneText.self), "a view of the app's own whose body is one view")
        #expect(!contentIsItsElements(TupleView<Text, Text?>.self))
        #expect(!contentIsItsElements(TupleView<Text, AnyView>.self))
        #expect(!contentIsItsElements(TupleView<Text, EmptyView>.self))
        #expect(!contentIsItsElements(TupleView<Text, TwoTexts>.self), "a body of several views is taken apart")
        #expect(!contentIsItsElements(ForEach<Range<Int>, Int, Text>.self))
    }

    @Test("A row holding an if resolves its own children in the draw, and takes the layout made for them")
    func aRowWithAnIfResolvesInTheDraw() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        let view = ConditionalRow(shows: true)
        _ = measureChild(view, proposal: .unspecified, context: context)
        let lookups = cache.measureMemoTotals.hits + cache.measureMemoTotals.misses
        let drawn = renderToBuffer(view, context: context)

        #expect(cache.rowLayoutCounts.served == 1)
        #expect(cache.measureMemoTotals.hits + cache.measureMemoTotals.misses == lookups)
        #expect(drawn.lines.map(\.stripped) == freshPicture(view, width: 40, height: 30))
    }

    @Test("A new pass lays the row out again")
    func aNewPassLaysOutAgain() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        let view = row()
        _ = measureChild(view, proposal: .unspecified, context: context)
        cache.beginRenderPass()
        _ = renderToBuffer(view, context: context)
        #expect(cache.rowLayoutCounts.served == 0)
    }
}

/// A view of the app's own whose body is one view: one child, itself.
private struct OneText: View {
    var body: some View { Text("one") }
}

/// A view of the app's own whose body is two views, which a container takes
/// apart.
private struct TwoTexts: View {
    var body: some View {
        Text("a")
        Text("b")
    }
}

/// A row whose content holds an `if`/`else`, which records the arm it draws.
private struct ConditionalRow: View {
    let shows: Bool

    var body: some View {
        HStack {
            Text("lead")
            if shows { Text("shown") } else { Text("hidden").bold() }
        }
    }
}
