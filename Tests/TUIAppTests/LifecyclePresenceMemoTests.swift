//  🖥️ TUI — A Terminal UI framework for Swift
//  LifecyclePresenceMemoTests.swift
//
//  A view with `.onAppear` or `.onDisappear` is kept by the render memo like
//  any other: its presence is said again on every hit, so neither action runs
//  while its cells are served, and each runs once as the view comes and goes.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// What the page shows, for a test to change between frames.
@Observable
@MainActor
private final class Page {
    var isThere = true
    var tick = 0
}

/// How many times a row's body ran, and its actions.
@MainActor
private final class Counts {
    var bodies = 0
    var appears = 0
    var disappears = 0
}

/// A row memoized by its value alone, that says when it comes and goes.
private struct Row: View, @MainActor Equatable {
    let title: String
    let counts: Counts

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.title == rhs.title }

    var body: some View {
        counts.bodies += 1
        return Text(title)
            .onAppear { [counts] in counts.appears += 1 }
            .onDisappear { [counts] in counts.disappears += 1 }
    }
}

private struct PageApp<Content: View>: App {
    let page: @MainActor () -> Content
    /// `App`'s requirement; these apps are built with ``init(_:)``.
    init() { self.page = { fatalError("built with init(_:)") } }
    init(@ViewBuilder _ page: @escaping @MainActor () -> Content) { self.page = page }
    var body: some Scene { WindowGroup { page() } }
}

@MainActor
@Suite("A view with appear and disappear actions is served from the render memo")
struct LifecyclePresenceMemoTests {
    @Test("Served on later frames, neither action runs; gone, it disappears once; back, it appears once")
    func servedRowKeepsItsPresence() {
        let page = Page()
        let counts = Counts()
        let app = HeadlessApp(
            PageApp {
                VStack(spacing: 0) {
                    Text("tick \(page.tick)")
                    if page.isThere { Row(title: "Lamplighter", counts: counts).equatable() }
                }
            }, width: 20, height: 4)
        app.frame(atNanos: 0)
        #expect(counts.appears == 1)

        // The frame after the first draws it once more, as it does any view
        // whose first frame was not kept; from then on it is served.
        page.tick = 1
        app.frame(atNanos: 17_000_000)
        let bodies = counts.bodies
        for frame in 2...4 {
            page.tick = frame
            app.frame(atNanos: Int64(frame) * 17_000_000)
        }
        #expect(counts.bodies == bodies, "the row was served from the memo")
        #expect(app.screen.contains { $0.contains("Lamplighter") })
        #expect(counts.appears == 1, "a served row doesn't appear again")
        #expect(counts.disappears == 0, "nor disappear while it's on screen")

        page.isThere = false
        app.frame(atNanos: 100_000_000)
        app.frame(atNanos: 117_000_000)
        #expect(counts.disappears == 1, "gone, it disappears once")

        page.isThere = true
        app.frame(atNanos: 133_000_000)
        #expect(counts.appears == 2, "back, it appears once more")
        #expect(counts.disappears == 1)
    }
}
