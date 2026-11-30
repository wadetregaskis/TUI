//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationHiddenRootTests.swift
//
//  A NavigationStack's root while a screen is pushed over it: what it reads
//  still reaches the destination it declared, its state and its rows' state
//  outlive the push, and its rows, links to values, are re-checked rather than
//  drawn again when nothing they draw changed (NAV-HIDDEN). SwiftUI's side is
//  measured: `Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered.out`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUINavigation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// What the root reads, and the path.
@Observable
private final class Notebook {
    var count = 0
    var path: [Int] = []
    /// How many times the root's body ran.
    @ObservationIgnored var rootBodies = 0
}

/// Where the views hand the test their state, to write as an event would.
/// Setters rather than bindings: a row holding a class that holds a `Binding`
/// is not re-checked (the type walk refuses a source reader), and the rows
/// here hold this.
@MainActor
private final class Sink {
    var setLocal: ((Int) -> Void)?
    var setTaps: [Int: (Int) -> Void] = [:]
}

/// A row's label, with state of its own. Equal by its number: the state is
/// the walk's, not the value's.
private struct Row: View, @MainActor Equatable {
    let number: Int
    let sink: Sink
    @State private var taps = 0

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.number == rhs.number }

    var body: some View {
        Text("row \(number) taps \(taps)")
            .onAppear {
                let taps = $taps
                sink.setTaps[number] = { taps.wrappedValue = $0 }
            }
    }
}

/// The root: a count it reads, a `@State` of its own, and a link per row. Its
/// destination is built from what the body read, as an app's is.
private struct Root: View {
    let book: Notebook
    let sink: Sink
    @State private var local = 0

    var body: some View {
        book.rootBodies += 1
        let count = book.count
        let captured = local
        let binding = $local
        return VStack(alignment: .leading, spacing: 0) {
            Text("count \(count) local \(captured)")
            ForEach(0..<6, id: \.self) { number in
                NavigationLink(value: number) { Row(number: number, sink: sink) }
            }
        }
        .onAppear { sink.setLocal = { binding.wrappedValue = $0 } }
        .navigationDestination(for: Int.self) { number in
            Text("screen \(number) count \(count) local \(captured)")
        }
    }
}

private struct Page: View {
    let book: Notebook
    let sink: Sink

    var body: some View {
        NavigationStack(path: Binding(get: { book.path }, set: { book.path = $0 })) {
            Root(book: book, sink: sink)
        }
    }
}

/// Which type the one link's value is: `1` or `1.0`, which `AnyHashable`'s
/// `==` calls equal and the stack routes to different destinations.
@Observable
private final class Routes {
    var asDouble = false
}

/// A root of one link whose value's type follows `routes`, its label the same
/// either way.
private struct TypedRoot: View {
    let routes: Routes

    var body: some View {
        let value: AnyHashable = routes.asDouble ? AnyHashable(1.0) : AnyHashable(1)
        return VStack(alignment: .leading, spacing: 0) {
            Text("typed root")
            ForEach(0..<1, id: \.self) { _ in
                NavigationLink(value: value) { Text("open") }
            }
        }
        .navigationDestination(for: Int.self) { Text(verbatim: "int screen \($0)") }
        .navigationDestination(for: Double.self) { Text(verbatim: "double screen \($0)") }
    }
}

@MainActor
@Suite("NavigationStack: the root under a pushed screen")
struct NavigationHiddenRootTests {
    /// A headless app over the page, with its frames 1/60 s apart.
    @MainActor
    private final class Driver {
        let app: TestApp
        private var now: Int64 = 0

        init(_ book: Notebook, _ sink: Sink) {
            app = TestApp(width: 60, height: 12) { Page(book: book, sink: sink) }
            frames(2)
        }

        func frames(_ count: Int = 2) {
            for _ in 0..<count {
                now += 16_666_667
                app.frame(atNanos: now)
            }
        }

        func shows(_ text: String) -> Bool { app.screen.contains(text) }
        var screen: String { app.screen.styledLines.map(\.stripped).joined(separator: "\n") }
    }

    @Test("What the covered root reads after the push reaches the destination it declared")
    func destinationSeesWhatTheRootReadWhileCovered() {
        let book = Notebook()
        let driver = Driver(book, Sink())
        book.path = [2]
        driver.frames()
        #expect(driver.shows("screen 2 count 0"), "\(driver.screen)")

        book.count = 5
        driver.frames()
        #expect(driver.shows("screen 2 count 5"), "the destination kept what the root read before:\n\(driver.screen)")
        book.count = 6
        driver.frames()
        #expect(driver.shows("screen 2 count 6"), "\(driver.screen)")
    }

    @Test("The covered root's own @State, written, reaches the destination it declared")
    func destinationSeesTheRootsStateWrittenWhileCovered() throws {
        let book = Notebook()
        let sink = Sink()
        let driver = Driver(book, sink)
        book.path = [3]
        driver.frames()
        let setLocal = try #require(sink.setLocal)
        setLocal(9)
        driver.frames()
        #expect(driver.shows("screen 3 count 0 local 9"), "\(driver.screen)")
    }

    @Test("The root's state and its rows' state outlive a push and pop while what the root reads changes")
    func stateSurvivesWhileCovered() throws {
        let book = Notebook()
        let sink = Sink()
        let driver = Driver(book, sink)
        let setLocal = try #require(sink.setLocal)
        let setTaps = try #require(sink.setTaps[4])
        setLocal(7)
        setTaps(3)
        driver.frames()
        #expect(driver.shows("row 4 taps 3"), "\(driver.screen)")

        book.path = [1]
        driver.frames()
        for count in 1...5 {
            book.count = count
            driver.frames()
        }
        #expect(driver.shows("screen 1 count 5 local 7"), "\(driver.screen)")

        book.path = []
        driver.frames()
        #expect(driver.shows("count 5 local 7"), "the root lost its state:\n\(driver.screen)")
        #expect(driver.shows("row 4 taps 3"), "a row lost its state:\n\(driver.screen)")
    }

    @Test("Under a write that changes none of them, the covered root's links are re-checked, not drawn again")
    func coveredLinksAreRechecked() {
        let book = Notebook()
        let driver = Driver(book, Sink())
        book.path = [2]
        driver.frames()
        let bodies = book.rootBodies
        let rechecked = driver.app.renderCache.revalidation.counts.rechecked
        book.count = 1
        driver.frames()
        #expect(book.rootBodies > bodies, "the root's body did not run under the write, so this proved nothing")
        #expect(
            driver.app.renderCache.revalidation.counts.rechecked >= rechecked + 6,
            "the six links were drawn again rather than re-checked")
        #expect(driver.shows("screen 2 count 1"), "\(driver.screen)")
    }

    @Test("A focused link served from its re-check still pushes its value on Return")
    func recheckedLinkStillPushes() {
        let book = Notebook()
        let driver = Driver(book, Sink())
        driver.app.send(KeyEvent(key: .tab))
        driver.frames()
        let rechecked = driver.app.renderCache.revalidation.counts.rechecked
        book.count = 1
        driver.frames()
        #expect(driver.app.renderCache.revalidation.counts.rechecked > rechecked, "nothing was re-checked")
        driver.app.send(KeyEvent(key: .enter))
        driver.frames()
        #expect(book.path.count == 1, "Return on the focused link pushed nothing:\n\(driver.screen)")
        #expect(driver.shows("screen \(book.path.first ?? -1) count 1"), "\(driver.screen)")
    }

    @Test("A link whose value becomes an equal value of another type is drawn again, and pushes the new one")
    func linkValueOfAnotherTypeIsNotServed() throws {
        let routes = Routes()
        let app = TestApp(width: 40, height: 6) { NavigationStack { TypedRoot(routes: routes) } }
        var now: Int64 = 0
        func frames() {
            for _ in 0..<2 {
                now += 16_666_667
                app.frame(atNanos: now)
            }
        }
        frames()
        // `1.0` is `==` to `1` as an `AnyHashable`: compared by that alone,
        // the row was served and replayed the push of `1` it was drawn with.
        // Clicked, not focused and pressed: a focused row is drawn afresh
        // every frame, so only an unfocused one is served, with the mouse
        // handler it registered when it was drawn.
        routes.asDouble = true
        frames()
        #expect(app.renderCache.revalidation.counts.unequalValues > 0, "the link was not re-checked")
        try app.click("open")
        frames()
        let screen = app.screen.styledLines.map(\.stripped).joined(separator: "\n")
        #expect(screen.contains("double screen 1.0"), "the link pushed the value it was drawn with:\n\(screen)")
    }
}
