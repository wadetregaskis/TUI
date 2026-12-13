//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollToTagInRowTests.swift
//
//  `ScrollViewProxy.scrollTo` finds a `.id(_:)` tag written on a `ForEach`
//  row's own view or inside it, in a `VStack`, a `LazyVStack` and a `List`,
//  as it finds a row by its element's id: the probe's nine cases
//  (`Tools/SwiftUIProbes/Scroll targets inside ForEach rows (LAZY-1206)`).
//  An element's id is still found without building a row to look inside.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
import TUILists
@testable import TUITestSupport
@testable import TUIView

private final class TagProxyBox: @unchecked Sendable {
    var proxy: ScrollViewProxy?
}

/// How many row bodies were evaluated. Not observed.
@MainActor
private final class TagRowLog {
    var bodies = 0
}

/// How many times a text asked its renderer for its size. Not observed.
@MainActor
private final class TextSizeLog {
    var sizes = 0
}

/// Draws a text as it is, and counts each time the text is measured.
private struct CountingSizes: TextRenderer {
    let log: TextSizeLog
    var animatableData = EmptyAnimatableData()

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for line in layout { ctx.draw(line) }
    }

    func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> ViewSize {
        MainActor.assumeIsolated { log.sizes += 1 }
        return text.sizeThatFits(proposal)
    }
}

/// Where a ``TagRow`` carries its tag `"t<index>"`.
enum TagPlace: String, CaseIterable {
    /// No tag: sought by the element's id.
    case element
    /// On the row's own view.
    case row
    /// On a `Text` inside the row's `HStack`.
    case inner
}

/// The container the rows are in.
enum TagShape: String, CaseIterable {
    case eager, lazy, list
}

private struct TagRow: View {
    let index: Int
    let place: TagPlace
    let log: TagRowLog

    var body: some View {
        log.bodies += 1
        return Group {
            switch place {
            case .inner:
                HStack(spacing: 1) {
                    Text(verbatim: "row")
                    Text(verbatim: "\(index)").id("t\(index)")
                }
            case .row:
                Text(verbatim: "row \(index)").id("t\(index)")
            case .element:
                Text(verbatim: "row \(index)")
            }
        }
    }
}

@MainActor
@Suite("scrollTo a tag on or in a ForEach row")
struct ScrollToTagInRowTests {
    /// One frame, with the render-pass hooks the real loop drives: its lines,
    /// trimmed.
    @discardableResult
    private func frame<V: View>(_ view: V, tui: TUIContext, focusManager: FocusManager) -> [String] {
        var environment = EnvironmentValues()
        environment.focusManager = focusManager
        environment.applyRuntimeServices(from: tui)
        let context = RenderContext(availableWidth: 30, availableHeight: 10, environment: environment, tuiContext: tui)
        tui.preferences.beginRenderPass()
        tui.stateStorage.beginRenderPass()
        tui.renderCache.beginRenderPass()
        focusManager.beginRenderPass()
        let buffer = renderToBuffer(view, context: context)
        focusManager.endRenderPass()
        tui.stateStorage.endRenderPass()
        tui.renderCache.removeInactive()
        return buffer.lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
    }

    /// `count` rows tagged at `place`, in `shape`, under a reader `box` keeps.
    private func page(
        _ shape: TagShape, _ place: TagPlace, count: Int, box: TagProxyBox, log: TagRowLog
    ) -> some View {
        page(shape, count: count, box: box) { TagRow(index: $0, place: place, log: log) }
    }

    /// `count` rows that `row` makes, in `shape`, under a reader `box` keeps.
    private func page<Row: View>(
        _ shape: TagShape, count: Int, box: TagProxyBox, row: @escaping (Int) -> Row
    ) -> some View {
        let rows = ForEach(0..<count, id: \.self) { row($0) }
        return ScrollViewReader { proxy in
            // swiftlint:disable:next redundant_discardable_let
            let _ = box.proxy = proxy
            switch shape {
            case .list: List { rows }
            case .lazy: ScrollView { LazyVStack(alignment: .leading, spacing: 0) { rows } }
            case .eager: ScrollView { VStack(alignment: .leading, spacing: 0) { rows } }
            }
        }
    }

    /// The first line that draws a row.
    private func topRow(_ lines: [String]) -> String {
        lines.first { $0.contains("row ") } ?? ""
    }

    @Test(
        "scrollTo finds a row by its element's id, a tag on its view, or a tag inside it",
        arguments: TagShape.allCases, TagPlace.allCases)
    func findsTheTag(shape: TagShape, place: TagPlace) {
        let box = TagProxyBox()
        let view = page(shape, place, count: 100, box: box, log: TagRowLog())
        let (tui, focusManager) = (TUIContext(), FocusManager())
        frame(view, tui: tui, focusManager: focusManager)
        #expect(topRow(frame(view, tui: tui, focusManager: focusManager)).contains("row 0"))
        if place == .element { box.proxy?.scrollTo(80, anchor: .top) } else { box.proxy?.scrollTo("t80", anchor: .top) }
        frame(view, tui: tui, focusManager: focusManager)
        let screen = frame(view, tui: tui, focusManager: focusManager)
        #expect(topRow(screen).contains("row 80"), "\(screen)")
    }

    @Test("An element's id is found without building the rows between", arguments: [TagShape.lazy, .list])
    func elementBuildsNoRowsToLook(shape: TagShape) {
        let box = TagProxyBox()
        let log = TagRowLog()
        let view = page(shape, .inner, count: 10_000, box: box, log: log)
        let (tui, focusManager) = (TUIContext(), FocusManager())
        frame(view, tui: tui, focusManager: focusManager)
        let before = log.bodies
        box.proxy?.scrollTo(9_000, anchor: .top)
        frame(view, tui: tui, focusManager: focusManager)
        let screen = frame(view, tui: tui, focusManager: focusManager)
        #expect(topRow(screen).contains("row 9000"), "\(screen)")
        #expect(log.bodies - before < 200, "\(log.bodies - before) rows built")
    }

    @Test("A list finds a row by its element's id without making the boxes of the rows before it")
    func elementMakesNoRowBoxes() {
        let box = TagProxyBox()
        let view = page(.list, .inner, count: 10_000, box: box, log: TagRowLog())
        let (tui, focusManager) = (TUIContext(), FocusManager())
        frame(view, tui: tui, focusManager: focusManager)
        let before = tui.renderCache.rowWork.listed
        box.proxy?.scrollTo(9_000, anchor: .top)
        frame(view, tui: tui, focusManager: focusManager)
        let screen = frame(view, tui: tui, focusManager: focusManager)
        #expect(topRow(screen).contains("row 9000"), "\(screen)")
        let made = tui.renderCache.rowWork.listed - before
        #expect(made < 200, "\(made) row boxes made")
    }

    @Test(
        "A tag inside a row is found among ten thousand, and a key no row holds misses, without laying the rows out",
        arguments: [TagShape.lazy, .list], ["t9000", "absent"])
    func missMeasuresNoText(shape: TagShape, key: String) {
        let box = TagProxyBox()
        let (log, sizes) = (TagRowLog(), TextSizeLog())
        let view = page(shape, count: 10_000, box: box) {
            TagRow(index: $0, place: .inner, log: log).textRenderer(CountingSizes(log: sizes))
        }
        let (tui, focusManager) = (TUIContext(), FocusManager())
        frame(view, tui: tui, focusManager: focusManager)
        let (bodies, measured, made) = (log.bodies, sizes.sizes, tui.renderCache.rowWork.listed)
        box.proxy?.scrollTo(key, anchor: .top)
        frame(view, tui: tui, focusManager: focusManager)
        let screen = frame(view, tui: tui, focusManager: focusManager)
        #expect(topRow(screen).contains(key == "absent" ? "row 0" : "row 9000"), "\(screen)")
        // Every row before the key is built to look inside it…
        #expect(log.bodies - bodies >= 9_000, "\(log.bodies - bodies) rows built")
        // …but no text in them is measured for it, and a list makes no box for it.
        #expect(sizes.sizes - measured < 500, "\(sizes.sizes - measured) texts measured")
        if shape == .list {
            #expect(tui.renderCache.rowWork.listed - made < 200, "\(tui.renderCache.rowWork.listed - made) row boxes made")
        }
    }
}
