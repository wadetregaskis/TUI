//  🖥️ TUI — A Terminal UI framework for Swift
//  CollapsedSplitLinkedDestinationTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import Testing

import TUINavigation
import TUITesting

@MainActor
@Observable
private final class CollapsedSplitModel {
    var column: NavigationSplitViewColumn = .detail
    var tick = 0
}

@MainActor
@Suite("Collapsed NavigationSplitView preserves linked screen destination depths and forgets popped ones")
struct CollapsedSplitLinkedDestinationTests {

    @Test("Nested destination neither overwrites outer same-type builder nor leaks after popping")
    func chainedLinkedDestinationInCollapsedSplit() {
        let model = CollapsedSplitModel()
        let app = TestApp(width: 28, height: 12) {
            NavigationSplitView(
                preferredCompactColumn: Binding(get: { model.column }, set: { model.column = $0 })
            ) {
                Text(verbatim: "Sidebar")
            } detail: {
                VStack(alignment: .leading, spacing: 0) {
                    NavigationLink("Go One", value: 1)
                    NavigationLink("Stale", value: "after-pop")
                }
                .navigationDestination(for: Int.self) { number in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: "Level \(number) t\(model.tick)")
                        NavigationLink("Go Two", value: "second")
                    }
                    .navigationDestination(for: Int.self) { inner in
                        Text(verbatim: "Overwritten \(inner)")
                    }
                    .navigationDestination(for: String.self) { label in
                        Text(verbatim: "Leaf \(label)")
                    }
                }
            }
            .environment(\.horizontalSizeClass, .compact)
        }

        #expect(app.screen.contains("Go One"), "precondition: detail link visible in collapsed split:\n\(app.screen)")
        app.press(.enter)
        #expect(app.screen.contains("Level 1 t0"), "first link destination should appear:\n\(app.screen)")

        // Re-rendering Level 1 must NOT resolve Int.self against Level 1's own inner Int builder.
        model.tick = 1
        #expect(app.screen.contains("Level 1 t1"), "nested Int destination overwrote outer column's Int builder:\n\(app.screen)")
        #expect(!app.screen.contains("Overwritten 1"))

        // Push second destination declared on Level 1, then pop back twice to Detail.
        app.press(.enter)
        #expect(app.screen.contains("Leaf second"), "chained linked destination rendered blank:\n\(app.screen)")
        app.press(.escape)
        #expect(app.screen.contains("Level 1 t1"), "popping chained destination should return to Level 1:\n\(app.screen)")
        app.press(.escape)
        #expect(app.screen.contains("Go One"), "popping Level 1 should return to Detail:\n\(app.screen)")

        // Pushing String.self from Detail after Level 1 popped must NOT render Level 1's forgotten String destination.
        app.press(.tab)
        app.press(.enter)
        #expect(!app.screen.contains("Leaf after-pop"), "popped screen's navigationDestination leaked:\n\(app.screen)")
    }
}
