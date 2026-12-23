//  🖥️ TUI — A Terminal UI framework for Swift
//  BreathingDemosTests.swift
//
//  The Animation and Layering pages' "Breathe" demos go on breathing when the
//  page is left and come back to.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Observation
import Testing

@testable import Example
import TUI
import TUITesting

@Observable
private final class Visit {
    var isElsewhere = false
}

/// `demo`, or another page in its place, kept as `ContentView` keeps its pages.
private struct Pages<Demo: View>: View {
    let visit: Visit
    @ViewBuilder let demo: Demo

    var body: some View {
        Group {
            if visit.isElsewhere { Text("elsewhere") } else { demo }
        }
        .keepsStateWhileHidden()
    }
}

@MainActor
@Suite("The Breathe demos go on breathing")
struct BreathingDemosTests {
    /// Draws `count` frames, `millis` apart, whether or not the page asks.
    private func draw(_ count: Int, millisApart millis: Int64 = 17, in app: TestApp) {
        for _ in 0..<count {
            app.headless.frame(atNanos: app.headless.lastFrameNanos + millis * 1_000_000)
        }
    }

    /// How many colours `text` is drawn in over the next second: one when it
    /// stands still.
    private func colours(of text: String, in app: TestApp) -> Int {
        var seen: Set<String> = []
        for _ in 0..<6 {
            draw(1, millisApart: 170, in: app)
            guard let ink = app.screen.style(of: text)?.foreground else { continue }
            seen.insert("\(ink)")
        }
        return seen.count
    }

    /// Turns the demo on, leaves its page for longer than an animation no one
    /// draws is kept, and comes back.
    private func roundTrip(_ demo: some View, toggle: String, text: String) throws {
        let visit = Visit()
        let app = TestApp(width: 120, height: 200) { Pages(visit: visit) { demo } }
        #expect(colours(of: text, in: app) == 1, "sanity: still until it is turned on: \(app.screen)")
        try app.click(toggle)
        #expect(colours(of: text, in: app) > 1, "sanity: breathing once it is")
        visit.isElsewhere = true
        draw(100, in: app)
        #expect(app.screen.contains("elsewhere"), "sanity: away: \(app.screen)")
        visit.isElsewhere = false
        draw(2, in: app)
        #expect(colours(of: text, in: app) > 1, "still on, and standing still")
    }

    @Test("The Animation page's, when the page is come back to")
    func animationPage() throws {
        try roundTrip(AnimationPage(), toggle: "page.animation.breathe", text: "page.animation.breathingText")
    }

    @Test("The Layering page's, when the page is come back to")
    func layeringPage() throws {
        try roundTrip(LayeringPage(), toggle: "page.layering.forever.toggle", text: "page.layering.forever.text")
    }
}

#endif
