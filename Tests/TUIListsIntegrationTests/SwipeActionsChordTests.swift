//  🖥️ TUI — A Terminal UI framework for Swift
//  SwipeActionsChordTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import Testing

import TUICore
import TUIFoundation
import TUILists
import TUITesting

@MainActor
@Observable
private final class SwipeChordModel {
    var deleted = 0
}

@MainActor
@Suite("SwipeActionsModifier ignores modified command/control/option chords")
struct SwipeActionsChordTests {

    @Test("Modified Space/Return chords do not activate revealed swipe actions, while Ctrl+T performs full swipe")
    func modifiedChordsDoNotActivateAndControlTFullSwipes() {
        let model = SwipeChordModel()
        let app = TestApp(width: 40, height: 8) {
            List {
                Text(verbatim: "Row A")
                    .swipeActions(edge: .trailing) {
                        Button("Delete") { model.deleted += 1 }
                    }
            }
        }

        #expect(app.screen.contains("Row A"))
        // Reveal trailing swipe actions via Shift+Left (default trailing swipe key).
        app.press(KeyEvent(key: .left, shift: true))
        #expect(app.screen.contains("Delete"), "precondition: trailing swipe action is revealed:\n\(app.screen)")

        // Modified Space/Return chords must NOT activate the highlighted swipe action.
        app.press(KeyEvent(key: .space, alt: true))
        app.press(KeyEvent(key: .enter, ctrl: true))
        app.press(KeyEvent(key: .enter, alt: true))
        app.press(KeyEvent(key: .enter, command: true))
        #expect(model.deleted == 0, "modified chord wrongly activated revealed swipe action")
        #expect(app.screen.contains("Delete"), "modified chord wrongly dismissed revealed swipe action")

        // Pressing Ctrl+T while trailing actions are revealed performs the full swipe.
        app.press(KeyEvent(key: .character("t"), ctrl: true))
        #expect(model.deleted == 1, "second Ctrl+T did not trigger full swipe")
        #expect(!app.screen.contains("Delete"), "full swipe did not dismiss swipe strip")
    }
}
