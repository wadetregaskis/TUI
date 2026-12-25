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
}
