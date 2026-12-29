//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusableContextMenuTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUICore
import TUIFoundation
import TUIMenus
import TUITesting

@MainActor
@Suite("Focusable + contextMenu")
struct FocusableContextMenuTests {
    @Test("Combining .focusable() and .contextMenu creates a single Tab stop in both orders")
    func focusableAndContextMenuShareOneStop() {
        for focusableInside in [true, false] {
            var arrowCount = 0
            var otherActivated = false
            let app = TestApp(width: 40, height: 12) {
                VStack {
                    if focusableInside {
                        Text("graph")
                            .focusable()
                            .onKeyPress(.rightArrow) {
                                arrowCount += 1
                                return .handled
                            }
                            .contextMenu { Button("Copy") {} }
                    } else {
                        Text("graph")
                            .contextMenu { Button("Copy") {} }
                            .focusable()
                            .onKeyPress(.rightArrow) {
                                arrowCount += 1
                                return .handled
                            }
                    }
                    Button("Other") { otherActivated = true }
                }
            }

            // Launch focuses graph (first stop); arrow key and Shift+F10 both work on it.
            app.press(.right)
            #expect(arrowCount == 1, "focusableInside=\(focusableInside) arrow key should fire on shared stop")

            app.press(.f10, modifiers: .shift)
            #expect(
                app.screen.text.contains("Copy"),
                "focusableInside=\(focusableInside) Shift+F10 should open context menu on shared stop:\n\(app.screen.text)"
            )
            app.press(.escape)
            #expect(!app.screen.text.contains("Copy"))

            // Next Tab moves directly to Other — no second Tab stop on graph.
            app.press(.tab)
            app.press(.enter)
            #expect(otherActivated, "focusableInside=\(focusableInside) second Tab should reach Other button")
        }
    }

    @Test("A menu on a container has a stop of its own, whichever views in it can be focused")
    func menuOnAContainer() {
        var chartKeys = 0
        let app = TestApp(width: 40, height: 12) {
            VStack {
                Text("chart").focusable().onKeyPress("x") {
                    chartKeys += 1
                    return .handled
                }
                Text("legend").focusable()
                Button("Refresh") {}
            }
            .contextMenu { Button("Export") {} }
        }
        // Each stop in turn: whether it is the chart's, and whether Shift-F10 opens the menu there.
        var stops: [String?: (isChart: Bool, opens: Bool)] = [:]
        for _ in 0..<4 {
            let before = chartKeys
            app.press(.character("x"))
            let isChart = chartKeys > before
            app.press(.f10, modifiers: .shift)
            let opens = app.screen.contains("Export")
            stops[app.focusedID] = (isChart, opens)
            if opens { app.press(.escape) }
            app.press(.tab)
        }
        #expect(stops.count == 4, "\(stops)")
        #expect(stops.values.contains { $0.isChart && !$0.opens }, "\(stops)")
        #expect(stops.values.contains { !$0.isChart && $0.opens }, "\(stops)")
    }

    /// The containers of one view a menu may be on.
    enum Holder: CaseIterable { case stack, lazyStack, layout, scrollView }

    @Test("A container of one focusable view is still a container", arguments: Holder.allCases)
    func menuOnAContainerOfOne(_ holder: Holder) {
        let app = TestApp(width: 40, height: 12) {
            let chart = Text("chart").focusable()
            Group {
                switch holder {
                case .stack: VStack { chart }
                case .lazyStack: LazyVStack { chart }
                case .layout: AnyLayout(VStackLayout()) { chart }
                case .scrollView: ScrollView { chart }
                }
            }
            .contextMenu { Button("Export") {} }
        }
        var opening: [String?: Bool] = [:]
        for _ in 0..<3 {
            app.press(.f10, modifiers: .shift)
            opening[app.focusedID] = app.screen.contains("Export")
            if app.screen.contains("Export") { app.press(.escape) }
            app.press(.tab)
        }
        #expect(opening.count == 2, "\(opening)")
        #expect(opening.values.count { $0 } == 1, "\(opening)")
    }
}
