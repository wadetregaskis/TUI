//  🖥️ TUI — A Terminal UI framework for Swift
//  ChildViewsPerPassTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// A stack resolves its children in `sizeThatFits` and again in
/// `renderToBuffer`, and a stack inside a `ScrollView` is measured several
/// times a frame — so a `ForEach` built its rows five times per frame. A
/// provider that says its children are worth remembering is resolved once
/// per pass, and afresh on the next.
@MainActor
@Suite("A stack's children are resolved once per pass", .serialized)
struct ChildViewsPerPassTests {

    /// Twenty rows, and a count of how often they were built.
    private struct CountingRows: View, ChildViewProvider {
        var body: Never { fatalError("CountingRows provides children") }
        func childViews(context: RenderContext) -> [ChildView] {
            unsafe Counters.resolutions += 1
            return (0..<20).map { ChildView(Text("row \($0)"), identityType: Text.self, childIndex: $0) }
        }
        var childViewsAreWorthMemoising: Bool { true }
    }

    private enum Counters {
        nonisolated(unsafe) static var resolutions = 0
    }

    private static func frame<V: View>(_ view: V, tui: TUIContext) -> FrameBuffer {
        let context = RenderContext(availableWidth: 40, availableHeight: 8, tuiContext: tui)
        tui.stateStorage.beginRenderPass()
        tui.renderCache.beginRenderPass()
        let buffer = renderToBuffer(view, context: context)
        tui.renderCache.removeInactive()
        tui.stateStorage.endRenderPass()
        return buffer
    }

    @Test("Inside a scroll view, one resolution per pass — and a fresh one next pass")
    func oncePerPass() throws {
        let tui = TUIContext()
        let view = VStack(alignment: .leading, spacing: 0) {
            Text("heading")
            ScrollView { VStack(alignment: .leading, spacing: 0) { CountingRows() } }
        }
        unsafe Counters.resolutions = 0
        let buffer = Self.frame(view, tui: tui)
        try #require(buffer.lines.count == 8)
        #expect(buffer.lines[1].stripped.hasPrefix("row 0"), "\(buffer.lines[1])")
        unsafe #expect(Counters.resolutions == 1, "resolved once for the whole pass: \(Counters.resolutions)")
        _ = Self.frame(view, tui: tui)
        unsafe #expect(Counters.resolutions == 2, "the memo is scratch for one pass: \(Counters.resolutions)")
    }

    @Test("A ForEach opts in from sixteen rows")
    func forEachOptsIn() {
        #expect(ForEach(0..<16, id: \.self) { Text("\($0)") }.childViewsAreWorthMemoising)
        #expect(!ForEach(0..<15, id: \.self) { Text("\($0)") }.childViewsAreWorthMemoising)
    }

    @Test("A memoised provider beside a sibling resolves once per pass with matching identities")
    func besideSiblingOncePerPass() throws {
        let tui = TUIContext()
        let view = ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("header")
                CountingRows()
            }
        }
        unsafe Counters.resolutions = 0
        let buffer = Self.frame(view, tui: tui)
        try #require(buffer.lines.count == 8)
        #expect(buffer.lines[0].stripped.hasPrefix("header"), "\(buffer.lines[0])")
        #expect(buffer.lines[1].stripped.hasPrefix("row 0"), "\(buffer.lines[1])")
        unsafe #expect(Counters.resolutions == 1, "resolved once for the whole pass: \(Counters.resolutions)")
        _ = Self.frame(view, tui: tui)
        unsafe #expect(Counters.resolutions == 2, "the memo is scratch for one pass: \(Counters.resolutions)")
    }

    @Test("Spliced ForEach memo keeps identical child identities to unmemoised splice")
    func splicedForEachPreservesIdentities() {
        let items = Array(0..<20)
        final class Collector { var paths: [String] = [] }
        struct SpyRow: View, Renderable {
            let label: String
            let collector: Collector
            var body: Never { fatalError("SpyRow is Renderable") }
            func renderToBuffer(context: RenderContext) -> FrameBuffer {
                if !context.isMeasuring { collector.paths.append(context.identity.path) }
                return FrameBuffer(lines: [label])
            }
        }
        func collect(withCache: Bool) -> [String] {
            let collector = Collector()
            let stack = VStack(alignment: .leading, spacing: 0) {
                Text("header")
                ForEach(items, id: \.self) { SpyRow(label: "item \($0)", collector: collector) }
            }
            if withCache {
                let tui = TUIContext()
                let ctx = RenderContext(availableWidth: 40, availableHeight: 24, tuiContext: tui)
                tui.renderCache.beginRenderPass()
                _ = resolveChildViews(from: stack.content, context: ctx)
                _ = renderToBuffer(stack, context: ctx)
            } else {
                var env = EnvironmentValues()
                env.stateStorage = StateStorage()
                let ctx = RenderContext(availableWidth: 40, availableHeight: 24, environment: env)
                _ = renderToBuffer(stack, context: ctx)
            }
            return collector.paths
        }
        let uncached = collect(withCache: false)
        let cached = collect(withCache: true)
        #expect(uncached.count == 20)
        #expect(cached == uncached)
    }
}
