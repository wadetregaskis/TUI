//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackMarginFocusTests.swift
//
//  Tab straight down a lazy stack of buttons, against an app whose render
//  cache is emptied before every frame. The frame Tab takes the focus to the
//  row just below the screen draws that row as the stack's one-row margin,
//  before the scroll view brings it into view. A focused control can never
//  be stored, as nothing in a memo's key sees the focus leave it, so nothing
//  around it may be stored either. The margin row was drawn under a
//  volatile-read tracker of its own, which hid that from every memo above
//  the stack: the page was stored without the button's focus registration,
//  and served on the next frame, so the focused button did not register.
//  The status bar lost its "activate" item, and the end of the frame handed
//  the focus to the next button, with no key pressed.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUIChrome
import TUICore
import TUIFoundation
import TUITesting

/// A header over a scroll view of a lazy stack of buttons, every row a stop.
/// A view of its own, with nothing but a count in it, so the render cache
/// memoizes the page whole, as it does an app's: that memo is the one that
/// stored the page without the focused button.
private struct ButtonColumn: View {
    let rows: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Buttons")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<rows, id: \.self) { index in
                        Button {} label: { Text(verbatim: "button \(index)") }
                    }
                }
            }
        }
    }
}

/// The page and a status bar, whose Return item the focused button names.
private struct ButtonColumnApp: App {
    init() {}

    var body: some Scene {
        WindowGroup {
            ButtonColumn(rows: 1_000).toolbar { ToolbarItem(placement: .bottomBar) { StatusBar() } }
        }
    }
}

@MainActor
@Suite("A focused row in a lazy stack's margin")
struct LazyStackMarginFocusTests {
    @Test("Tab down a lazy stack of buttons keeps the focus and the status bar as an uncached app does")
    func tabDownKeepsFocusAndStatusBar() {
        let warm = TestApp(ButtonColumnApp(), width: 40, height: 14)
        let cold = TestApp(ButtonColumnApp(), width: 40, height: 14)
        cold.clearsRenderCacheEachFrame = true
        var tick: Int64 = 0
        func frame() {
            tick += 1
            let now = AnimationClock.nanoseconds(atTick: tick)
            warm.frame(atNanos: now)
            cold.frame(atNanos: now)
        }
        frame()
        // Well past the screen's ten rows of buttons, so the focus goes off
        // its bottom and the scroll view follows it, a row a press.
        for press in 1...24 {
            warm.send(KeyEvent(key: .tab))
            cold.send(KeyEvent(key: .tab))
            frame()
            // The frames after it, with nothing pressed: the ones the cache
            // serves.
            for idle in 0..<3 {
                if idle > 0 { frame() }
                let screen = warm.screen.text
                #expect(warm.focusedID == cold.focusedID, "Tab \(press), frame \(idle): the focus moved")
                #expect(screen == cold.screen.text, "Tab \(press), frame \(idle):\n\(screen)")
                #expect(screen.contains("activate"), "Tab \(press), frame \(idle): no Return item:\n\(screen)")
            }
        }
        #expect(warm.screen.text.contains("button 24"), "the focus never went past the screen")
        #expect(warm.renderCache.rowWork.served > 0, "nothing was served, so this proved nothing")
    }
}
