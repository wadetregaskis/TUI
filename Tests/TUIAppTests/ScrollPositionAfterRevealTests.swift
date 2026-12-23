//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollPositionAfterRevealTests.swift
//
//  A bound scroll position names the row at the top after Tab has scrolled the
//  view, with no other event to draw a frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
import TUICore
import TUIFoundation
import TUITesting
import TUIView

private struct FollowedButtons: View {
    @State private var top: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("top \(top.map { "\($0)" } ?? "none").")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<30, id: \.self) { row in
                        Button("row \(row).") {}.buttonStyle(.plain)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $top)
        }
    }
}

@MainActor
@Suite("A bound scroll position after Tab scrolls the view")
struct ScrollPositionAfterRevealTests {
    @Test("It names the row at the top")
    func namesTheTopRow() throws {
        let app = TestApp(width: 24, height: 7) { FollowedButtons() }
        app.scroll(.down, at: CellPoint(x: 2, y: 3))
        app.advance(by: .seconds(1))
        #expect(!app.screen.contains("top none."), "\(app.screen)")
        for _ in 0..<12 {
            app.press(.tab)
            // The next frame reports where the view has come to.
            app.advance(by: .milliseconds(17))
            let first = try #require(app.screen.lines.dropFirst().first { $0.contains("row ") })
            let row = first.filter(\.isNumber)
            #expect(app.screen.contains("top \(row)."), "\(app.screen)")
        }
    }
}
