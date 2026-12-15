//  🖥️ TUI — A Terminal UI framework for Swift
//  BellsRungTests.swift
//
//  `TestApp.bellsRung`: an app's test sees the bell its refusals ring, as it
//  sees `desktopNotifications`. Written as an app's tests are, with no
//  `@testable`, so the API is shown to be public.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUITesting

private struct Refuser: View {
    @Environment(\.ringBell) private var ringBell

    var body: some View {
        Button("Rename") { ringBell() }
    }
}

@MainActor
@Suite("Counting the bells an app rings")
struct BellsRungTests {
    @Test("Each refusal rings once, and nothing rings before one")
    func counts() {
        let app = TestApp(width: 30, height: 4) { Refuser() }
        #expect(app.bellsRung == 0)
        app.press(.space)
        #expect(app.bellsRung == 1)
        app.press(.space)
        #expect(app.bellsRung == 2)
    }
}
