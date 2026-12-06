//  🖥️ TUI — A Terminal UI framework for Swift
//  FlowLinesOncePerPassTests.swift
//
//  A long flow in scroll content measures every item to break its lines
//  (`FlowLayoutWindowing.swift`), and its draw broke them again, measuring
//  every item a second time for the lines the measure had just broken: for
//  `flow-10k`, 10,000 memo hits a frame. The lines are kept for the pass at
//  the flow's place and width, and the draw takes them (CHAT-SHAPES).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A windowed flow breaks its lines once a pass")
struct FlowLinesOncePerPassTests {
    /// Past the lazy stack's threshold, so the flow is windowed.
    private static let items = 300

    private static func page() -> some View {
        ScrollView {
            FlowLayout(spacing: 1) {
                ForEach(0..<items, id: \.self) { index in
                    Text(verbatim: "a\(index)" + String(repeating: "x", count: index % 4))
                }
            }
        }
    }

    /// The render loop's shape: the pass's tracker installed, the memos on.
    private static func memoised(_ tui: TUIContext) -> RenderContext {
        var context = RenderContext(availableWidth: 30, availableHeight: 12, tuiContext: tui)
        context.environment.installVolatileReadTracker(VolatileReadTracker())
        return context
    }

    private static func pass<T>(_ tui: TUIContext, _ body: () -> T) -> T {
        tui.stateStorage.beginRenderPass()
        tui.renderCache.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        return body()
    }

    @Test("Measured and drawn in one pass, a flow's draw takes the lines its measure broke")
    func drawTakesTheMeasuresLines() {
        let tui = TUIContext()
        let context = Self.memoised(tui)
        let cache = tui.renderCache
        let drawn = Self.pass(tui) { renderToBuffer(Self.page(), context: context) }
        #expect(cache.compositionCounts.kept >= 1)
        #expect(cache.compositionCounts.served >= 1, "the draw broke the lines again")

        // The picture of a flow drawn with nothing kept.
        let fresh = renderToBuffer(
            Self.page(), context: RenderContext(availableWidth: 30, availableHeight: 12, tuiContext: TUIContext()))
        #expect(drawn.lines.map(\.stripped) == fresh.lines.map(\.stripped))
    }

    @Test("A new pass breaks the lines again")
    func aNewPassBreaksThemAgain() {
        let tui = TUIContext()
        let context = Self.memoised(tui)
        let cache = tui.renderCache
        _ = Self.pass(tui) { renderToBuffer(Self.page(), context: context) }
        let first = cache.compositionCounts.kept
        _ = Self.pass(tui) { renderToBuffer(Self.page(), context: context) }
        #expect(cache.compositionCounts.kept == 2 * first)
    }
}
