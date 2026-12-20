//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyGridWindowingFocusTests.swift
//
//  A windowed `LazyVGrid` (`LayoutLineWindowing.swift`) is reached as the
//  same grid laid out whole is: Tab and the arrows move into rows not yet
//  built, Tab from outside walks past rows with nothing to focus however far
//  (LAZY-EDGE), `scrollTo` lands an item never built where the anchor asks,
//  and an item keeps its `@State` while its row is scrolled away.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIGrid
import TUITesting

/// Counts item bodies built.
@MainActor private final class Builds {
    var count = 0
}

/// A button that counts its presses in `@State`, in its title.
private struct Counter: View {
    let index: Int
    @State private var presses = 0

    var body: some View {
        let title = "c\(index):\(presses)"
        return Button(title) { presses += 1 }.focusID("b\(index)")
    }
}

/// A button above a scroll view of a grid of four columns, each item a button
/// where `focusable` says, a line of text otherwise.
private struct ButtonGridPage: View {
    let count: Int
    let focusable: @MainActor (Int) -> Bool
    var counters = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("top") {}.focusID("top")
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), alignment: .leading) {
                    ForEach(0..<count, id: \.self) { index in
                        if counters {
                            Counter(index: index)
                        } else if focusable(index) {
                            let title = "b\(index)"
                            Button(title) {}.focusID(title)
                        } else {
                            Text(verbatim: "x\(index)")
                        }
                    }
                }
            }
            .frame(height: 8)
        }
    }
}

/// A grid whose `j` key scrolls the reader's proxy to item `key` at `anchor`.
private struct SeekGridPage: View {
    let count: Int
    let key: Int
    let builds: Builds

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 7))]) {
                    ForEach(0..<count, id: \.self) { index in
                        builds.count += 1
                        return Text(verbatim: "a\(index)")
                    }
                }
            }
            .onKeyEvent(.character("j")) { proxy.scrollTo(key, anchor: .top) }
        }
    }
}

@MainActor
@Suite("A windowed LazyVGrid is reached by focus and scrollTo as the whole one is")
struct LazyGridWindowingFocusTests {
    private static func app(
        _ count: Int, whole: Bool = false, counters: Bool = false, focusable: @escaping @MainActor (Int) -> Bool
    ) -> TestApp {
        TestApp(width: 40, height: 10) {
            ButtonGridPage(count: count, focusable: focusable, counters: counters)
                .environment(\.drawsContainerRowsWhole, whole)
        }
    }

    /// What the focus lands on at each of `times` presses of `key`, each
    /// marked `!` when the control it names is not on screen.
    private static func walk(_ app: TestApp, _ key: Key, times: Int) -> [String] {
        (0..<times).map { _ in
            _ = app.press(key)
            guard let id = app.focusedID else { return "nothing" }
            guard id.hasPrefix("b") else { return id }
            return app.screen.lines.contains { $0.contains(id) } ? id : id + "!"
        }
    }

    @Test("Tab walks the grid's buttons in order into rows not yet built, each scrolled into view")
    func tabWalksIntoRowsNotBuilt() {
        let lazy = Self.walk(Self.app(1_000, focusable: { _ in true }), .tab, times: 60)
        let whole = Self.walk(Self.app(1_000, whole: true, focusable: { _ in true }), .tab, times: 60)
        #expect(lazy == whole)
        #expect(lazy == (0..<60).map { "b\($0)" }, "\(lazy)")
    }

    @Test("Down moves down a column into rows not yet built, each scrolled into view")
    func downWalksIntoRowsNotBuilt() {
        func walked(whole: Bool) -> [String] {
            let app = Self.app(1_000, whole: whole, focusable: { _ in true })
            app.arrowFocus = .geometric
            _ = app.press(.tab)
            _ = app.press(.tab)
            return Self.walk(app, .down, times: 30)
        }
        let lazy = walked(whole: false)
        #expect(lazy == walked(whole: true))
        #expect(lazy == (1...30).map { "b\(1 + 4 * $0)" }, "\(lazy)")
    }

    @Test("Tab from above walks past rows with nothing to focus to the first that has, as the whole grid")
    func tabFromOutsideWalksPastEmptyRows() {
        let lazy = Self.walk(Self.app(1_000, focusable: { $0 >= 700 }), .tab, times: 3)
        let whole = Self.walk(Self.app(1_000, whole: true, focusable: { $0 >= 700 }), .tab, times: 3)
        #expect(lazy == whole)
        #expect(lazy == ["b700", "b701", "b702"], "\(lazy)")
    }

    @Test("An item keeps its @State while its row is scrolled away and back")
    func stateSurvivesScrollingAway() {
        let app = Self.app(1_000, counters: true, focusable: { _ in true })
        _ = app.press(.tab)
        _ = app.press(.space)
        _ = app.press(.space)
        #expect(app.screen.contains("c0:2"), "\(app.screen)")
        _ = app.press(.end)
        #expect(!app.screen.contains("c0:"), "\(app.screen)")
        _ = app.press(.home)
        #expect(app.screen.contains("c0:2"), "\(app.screen)")
    }

    /// The items built by a `scrollTo` of item `key` among `count`, and the
    /// screen's first line after it.
    private static func seek(_ key: Int, among count: Int) -> (built: Int, top: String) {
        let builds = Builds()
        let app = TestApp(width: 30, height: 10) { SeekGridPage(count: count, key: key, builds: builds) }
        _ = app.screen
        builds.count = 0
        _ = app.press(.character("j"))
        return (builds.count, app.screen.lines.first ?? "")
    }

    @Test("scrollTo an item in a row never built puts its row at the top, building a screen of items")
    func scrollToAnItemNeverBuilt() {
        let tenThousand = Self.seek(7_000, among: 10_000)
        #expect(tenThousand.top.contains("a7000"), "\(tenThousand.top)")
        #expect(tenThousand.built < 100, "\(tenThousand.built)")
        let twoThousand = Self.seek(1_500, among: 2_000)
        #expect(twoThousand.top.contains("a1500"), "\(twoThousand.top)")
        #expect(twoThousand.built == tenThousand.built)
    }
}
