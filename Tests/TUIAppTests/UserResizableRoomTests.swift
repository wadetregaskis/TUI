//  🖥️ TUI — A Terminal UI framework for Swift
//  UserResizableRoomTests.swift
//
//  The arrows of a resizable view that was given all the room there is.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUICore
import TUIFoundation
import TUITesting
import TUIView

@MainActor
@Suite("Resizable views: after End")
struct UserResizableRoomTests {
    /// A box that fills its room, with no ceiling, and how wide it's drawn.
    private func box(width: Int) -> TestApp {
        TestApp(width: width, height: 6) {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).border().userResizable(width: 6..., height: 3...)
        }
    }

    private func drawnWidth(_ app: TestApp) -> Int { app.screen.lines[0].filter { !$0.isWhitespace }.count }

    @Test("After End, an arrow steps from the size on screen")
    func stepsAfterEnd() {
        let app = box(width: 30)
        app.press(.tab)
        app.press(.home)
        #expect(drawnWidth(app) == 6)
        app.press(.end)
        #expect(drawnWidth(app) == 30)
        // Up from End was past the largest number there is, which stopped the app.
        app.press(.right)
        app.press(.down)
        #expect(drawnWidth(app) == 30)
        app.press(.left)
        #expect(drawnWidth(app) == 29)
    }

    @Test("With a limit past the room there is, an arrow after End steps from the size on screen")
    func stepsAfterEndUnderALimit() {
        let app = TestApp(width: 30, height: 6) {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).border().userResizable(width: 6...200, height: 3...90)
        }
        app.press(.tab)
        app.press(.end)
        #expect(drawnWidth(app) == 30)
        app.press(.right)
        app.press(.left)
        #expect(drawnWidth(app) == 29)
        // Asked for more than there is, it takes what a larger terminal has.
        app.press(.end)
        app.resize(width: 50, height: 6)
        #expect(drawnWidth(app) == 50)
        app.resize(width: 40, height: 6)
        app.press(.left)
        #expect(drawnWidth(app) == 39)
    }

    @Test("In a stack, an arrow steps from the room the stack has, past which a limit reaches")
    func stepsInAStack() {
        let app = TestApp(width: 40, height: 6) {
            HStack(spacing: 0) {
                Text("ten cells ").fixedSize()
                Color.clear.frame(maxWidth: .infinity).frame(height: 1).border().userResizable(width: 4...200, height: 3...3)
            }
        }
        app.press(.tab)
        app.press(.end)
        #expect(drawnWidth(app) == 30)
        app.press(.left, times: 3)
        #expect(drawnWidth(app) == 27)
        app.press(.right)
        #expect(drawnWidth(app) == 28)
    }

    /// Content that grows by eights, as a game's board does by whole squares,
    /// in a stack, which gives it no more room than it took.
    @Test("Arrows add up until there's room for the content's next size")
    func addsUp() {
        let app = TestApp(width: 40, height: 6) {
            HStack(spacing: 0) {
                Eights().userResizable(width: 8..., height: 1...1)
                Spacer(minLength: 0)
            }
        }
        app.press(.tab)
        app.press(.home)
        #expect(drawnWidth(app) == 8)
        app.press(.right, times: 7)
        #expect(drawnWidth(app) == 8)
        app.press(.right)
        #expect(drawnWidth(app) == 16)
    }
}

/// A row of letters as wide as the most eights it has room for.
private struct Eights: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach([32, 24, 16, 8], id: \.self) { Text(String(repeating: "x", count: $0)).lineLimit(1) }
        }
    }
}
