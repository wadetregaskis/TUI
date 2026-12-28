//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollbarAsksForMotionTests.swift
//
//  A scroll bar's arrow lights under the pointer, which the terminal reports
//  only if somebody asks for its motion. Each scrollable's bar asks for
//  itself, so it answers the pointer on a page where nothing else does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUILists
@testable import TUITables
@testable import TUITestSupport
@testable import TUIView

private struct Row: Identifiable {
    let id: Int
    var name: String { "row \(id)" }
}

/// A scrollable on its own: nothing on the page but it asks for anything.
enum LoneScroller: CaseIterable, Sendable {
    case scrollView, sidewaysScrollView, list, table, sidewaysTable

    @MainActor
    fileprivate func view(overflows: Bool) -> AnyView {
        let rows = (0..<(overflows ? 30 : 2)).map(Row.init)
        switch self {
        case .scrollView:
            return AnyView(ScrollView { VStack(spacing: 0) { ForEach(rows) { Text(verbatim: $0.name) } } })
        case .sidewaysScrollView:
            return AnyView(ScrollView(.horizontal) { Text(verbatim: String(repeating: "-", count: overflows ? 60 : 4)) })
        case .list:
            return AnyView(List(rows) { Text(verbatim: $0.name) })
        case .table:
            return AnyView(Table(rows) { TableColumn("Name") { (row: Row) in Text(verbatim: row.name) } })
        case .sidewaysTable:
            return AnyView(
                Table([Row(id: 1)]) {
                    TableColumn("Name") { (row: Row) in Text(verbatim: row.name) }.width(overflows ? 16 : 6)
                    TableColumn("Again") { (row: Row) in Text(verbatim: row.name) }.width(overflows ? 16 : 6)
                })
        }
    }
}

@MainActor
@Suite("A scroll bar asks for the pointer's motion itself")
struct ScrollbarAsksForMotionTests {
    /// Whether anything in `view`, drawn alone, asked for motion events.
    private func asksForMotion(_ view: AnyView) -> Bool {
        let tui = TUIContext()
        let focusManager = FocusManager()
        var environment = EnvironmentValues()
        environment.focusManager = focusManager
        environment.applyRuntimeServices(from: tui)
        let context = RenderContext(
            availableWidth: 24, availableHeight: 10, environment: environment, tuiContext: tui)
        // Twice: a scroll view learns its content's size in the first.
        for _ in 0..<2 {
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            tui.mouseEventDispatcher.beginRenderPass()
            focusManager.beginRenderPass()
            _ = renderToBuffer(view.scrollIndicatorPlacement(.besideContent), context: context)
            focusManager.endRenderPass()
            tui.stateStorage.endRenderPass()
            tui.renderCache.removeInactive()
        }
        return tui.mouseEventDispatcher.effectiveSupport(baseConfig: .disabled).motion
    }

    @Test("A bar asks, and the same view with nothing to scroll does not", arguments: LoneScroller.allCases)
    func barAsks(scroller: LoneScroller) {
        #expect(asksForMotion(scroller.view(overflows: true)))
        #expect(!asksForMotion(scroller.view(overflows: false)), "something besides the bar asks, so this proves nothing")
    }
}
