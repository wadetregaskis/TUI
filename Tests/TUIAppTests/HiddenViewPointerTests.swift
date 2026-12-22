//  🖥️ TUI — A Terminal UI framework for Swift
//  HiddenViewPointerTests.swift
//
//  A hidden view can't be pointed at: a tap, a hover or a mouse handler
//  written round `.hidden()` hears nothing over it, as SwiftUI's hidden view
//  takes no interaction (and shows no tooltip, measured on macOS 15.8.3:
//  `Tools/SwiftUIProbes/What a hidden view keeps (Q-B)/`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIFoundation
@testable import TUIGestures
import TUITesting

/// What the pointer reached.
@MainActor
private final class Record {
    var heard: [String] = []
}

@MainActor
@Suite("A hidden view takes no pointer")
struct HiddenViewPointerTests {
    /// A shown line, and under it a text with a tap, a hover and a mouse
    /// handler written round it, hidden or not.
    private func app(hides: Bool, _ record: Record) -> TestApp {
        TestApp(width: 30, height: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "shown")
                Group {
                    if hides {
                        Text(verbatim: "ghost").hidden()
                    } else {
                        Text(verbatim: "ghost")
                    }
                }
                .onTapGesture { record.heard.append("tap") }
                .onHover { inside in record.heard.append(inside ? "enter" : "exit") }
                Spacer()
            }
        }
    }

    @Test("A tap or a hover round a hidden view hears nothing over it", arguments: [true, false])
    func pointer(hides: Bool) throws {
        let record = Record()
        let app = app(hides: hides, record)
        let shown = try #require(app.screen.location(of: "shown"), "\(app.screen.lines)")
        // Where "ghost" is drawn, or would be.
        let ghost = CellPoint(x: shown.x + 1, y: shown.y + 1)
        app.hover(at: ghost)
        app.click(at: ghost)
        // The control: shown, the text hears both.
        #expect(record.heard.contains("enter") == !hides, "\(record.heard)")
        #expect(record.heard.contains("tap") == !hides, "\(record.heard)")
    }
}
