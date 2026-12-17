//  🖥️ TUI — A Terminal UI framework for Swift
//  SwipeActionsMutationTests.swift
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
private final class SwipeRowsModel {
    var rows: [String] = ["Alpha", "Beta", "Gamma"]
}

@MainActor
@Suite("List revealed swipe actions follow row identity across insertions, deletions, and empty state")
struct SwipeActionsMutationTests {

    @Test("Inserting above keeps reveal on same row; deleting revealed row clears reveal")
    func revealFollowsIdentityAndClearsOnDelete() {
        let model = SwipeRowsModel()
        let app = TestApp(width: 40, height: 10) {
            List {
                ForEach(model.rows, id: \.self) { row in
                    Text(verbatim: row)
                        .swipeActions(edge: .trailing) {
                            Button("Act-\(row)") {}
                        }
                }
            }
        }

        #expect(app.screen.contains("Alpha"))
        // Move cursor to "Beta" (row 1) and reveal its trailing swipe action via Shift+Left.
        app.press(.down)
        app.press(KeyEvent(key: .left, shift: true))
        #expect(app.screen.contains("Act-Beta"), "precondition: Beta swipe action revealed:\n\(app.screen)")

        // Inserting above shifts Beta to index 2; Beta must keep its swipe action revealed.
        model.rows.insert("Zero", at: 0)
        #expect(app.screen.contains("Act-Beta"), "inserting above dropped Beta's swipe reveal:\n\(app.screen)")

        // Deleting Beta itself must NOT transfer the swipe reveal onto Gamma.
        model.rows.removeAll { $0 == "Beta" }
        #expect(!app.screen.contains("Act-Gamma"), "deleting Beta wrongly revealed Gamma's swipe action:\n\(app.screen)")
        #expect(!app.screen.contains("Act-Beta"))

        // Emptying the list and repopulating must not resurrect a stale reveal.
        app.press(KeyEvent(key: .left, shift: true))
        #expect(app.screen.contains("Act-Gamma"), "precondition: Gamma swipe action revealed:\n\(app.screen)")
        model.rows = []
        #expect(!app.screen.contains("Act-Gamma"))
        model.rows = ["Fresh"]
        #expect(!app.screen.contains("Act-Fresh"), "stale reveal leaked after empty list:\n\(app.screen)")
    }
}
