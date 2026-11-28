//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderLoopResizeTests.swift
//
//  A frame drawn at a size the loop has not yet been signalled about: the
//  render reads the terminal's size itself, so a resize can reach it before
//  `SIGWINCH` does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

/// A line at the top and one at the bottom, with nothing between them.
private struct TopAndBottomApp: App {
    init() {}

    var body: some Scene {
        WindowGroup {
            VStack {
                Text("TOP")
                Spacer()
                Text("BOTTOM")
            }
        }
    }
}

@MainActor
@Suite("Render loop: a resize the render sees first")
struct RenderLoopResizeTests {
    /// The window dragged shorter between the loop's look at its signal and
    /// the frame's look at the size. The terminal's rows are not where the
    /// last frame left them, so the frame owes every row; and a row past the
    /// new bottom is no row at all: an erase sent there lands on the last one.
    @Test("Every row is written at the new size, and nothing is erased under the last")
    func shorterBeforeTheSignal() {
        let harness = RenderLoopHarness()
        harness.terminal.size = (40, 10)
        let loop = harness.loop(TopAndBottomApp())
        _ = loop.render()
        let before = harness.terminal.allOutput.count

        // No `invalidateDiffCache()`: that is the signal's, and it has not come.
        harness.terminal.size = (40, 8)
        _ = loop.render()
        var screen = VTScreenModel(width: 40, height: 8)
        screen.feed(String(harness.terminal.allOutput.dropFirst(before)))

        let shown = loop.diffWriter.shownLines.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
        let drawn = screen.cells.map { row in
            String(String.UnicodeScalarView(row.map(\.scalar))).trimmingCharacters(in: .whitespaces)
        }
        #expect(shown.count == 8)
        #expect(shown.contains("TOP") && shown.contains("BOTTOM"))
        #expect(drawn == shown)
    }
}
