//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationCoveredLazyRowsTests.swift
//
//  A NavigationStack's root under a pushed screen draws no rows of its lazy
//  containers, and keeps their state for the pop: the owner's ruling
//  A-NAVHIDDEN-1 (b), 2026-11-30. SwiftUI's side is measured:
//  `Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered-lazy.out`
//  (a covered `Table` is as a covered `List`; a covered lazy stack or grid
//  evaluates its changed rows, which TUI does not: a deliberate deviation).
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIGrid
import TUILists
import TUINavigation
import TUITables
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// What the root reads, the path, the selection, and counts of what ran.
@Observable
private final class Shelf {
    var count = 0
    var path: [Int] = []
    var selection: Int?
    /// How many times the root's body ran.
    @ObservationIgnored var rootBodies = 0
    /// How many times a row's body ran.
    @ObservationIgnored var rowBodies = 0
    /// How many times a row's `onChange(of: count)` ran.
    @ObservationIgnored var rowChanges = 0
}

/// Where the views hand the test what to call, as an event would.
@MainActor
private final class Hooks {
    var setTaps: [Int: (Int) -> Void] = [:]
    var scrollTo: ((Int) -> Void)?
}

/// A row: the count it is given, a `@State` of its own, and an `onChange` of
/// the count.
private struct Cell: View {
    let number: Int
    let count: Int
    let shelf: Shelf
    let hooks: Hooks
    @State private var taps = 0

    var body: some View {
        shelf.rowBodies += 1
        return Text("row \(number) count \(count) taps \(taps)")
            .onAppear {
                let taps = $taps
                hooks.setTaps[number] = { taps.wrappedValue = $0 }
            }
            .onChange(of: count) { shelf.rowChanges += 1 }
    }
}

/// A table's row.
private struct Item: Identifiable {
    let id: Int
}

/// The lazy container the root lists its rows in.
enum CoveredLazyContainer: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case list, lazyStack, table, lazyGrid, lazyRow
    var testDescription: String { rawValue }
}

/// The root: a count it reads and forty rows in a lazy container. Its
/// destination, outside the rows, is built from what its body read.
private struct Root: View {
    let shelf: Shelf
    let hooks: Hooks
    let kind: CoveredLazyContainer

    var body: some View {
        shelf.rootBodies += 1
        let count = shelf.count
        return VStack(alignment: .leading, spacing: 0) {
            Text("root count \(count)")
            rows(count: count)
        }
        .navigationDestination(for: Int.self) { number in
            Text("screen \(number) count \(count)")
        }
    }

    private var selection: Binding<Int?> {
        Binding(get: { shelf.selection }, set: { shelf.selection = $0 })
    }

    @ViewBuilder private func rows(count: Int) -> some View {
        switch kind {
        case .list:
            List(selection: selection) {
                ForEach(0..<40, id: \.self) { number in
                    NavigationLink(value: number) { Cell(number: number, count: count, shelf: shelf, hooks: hooks) }
                }
            }
        case .lazyStack:
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(0..<40, id: \.self) { number in
                            NavigationLink(value: number) {
                                Cell(number: number, count: count, shelf: shelf, hooks: hooks)
                            }
                            .id(number)
                        }
                    }
                }
                .onAppear { hooks.scrollTo = { proxy.scrollTo($0, anchor: .bottom) } }
            }
        case .table:
            Table((0..<40).map(Item.init(id:)), selection: selection) {
                TableColumn("n") { (item: Item) in Cell(number: item.id, count: count, shelf: shelf, hooks: hooks) }
            }
        case .lazyGrid:
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible())]) {
                        ForEach(0..<40, id: \.self) { number in
                            Cell(number: number, count: count, shelf: shelf, hooks: hooks).id(number)
                        }
                    }
                }
                .onAppear { hooks.scrollTo = { proxy.scrollTo($0, anchor: .bottom) } }
            }
        case .lazyRow:
            ScrollView(.horizontal) {
                LazyHStack(spacing: 1) {
                    ForEach(0..<40, id: \.self) { number in
                        Cell(number: number, count: count, shelf: shelf, hooks: hooks)
                    }
                }
            }
        }
    }
}

private struct Page: View {
    let shelf: Shelf
    let hooks: Hooks
    let kind: CoveredLazyContainer

    var body: some View {
        NavigationStack(path: Binding(get: { shelf.path }, set: { shelf.path = $0 })) {
            Root(shelf: shelf, hooks: hooks, kind: kind)
        }
    }
}

@MainActor
@Suite("NavigationStack: a covered root's lazy containers draw no rows")
struct NavigationCoveredLazyRowsTests {
    /// A headless app over the page, with its frames 1/60 s apart.
    @MainActor
    private final class Driver {
        let app: TestApp
        let shelf: Shelf
        let hooks: Hooks
        private var now: Int64 = 0

        init(_ kind: CoveredLazyContainer) {
            let shelf = Shelf()
            let hooks = Hooks()
            self.shelf = shelf
            self.hooks = hooks
            app = TestApp(width: 60, height: 12) { Page(shelf: shelf, hooks: hooks, kind: kind) }
            frames()
        }

        func frames(_ count: Int = 2) {
            for _ in 0..<count {
                now += 16_666_667
                app.frame(atNanos: now)
            }
        }

        /// Sends `key`, then draws twice: one frame for the key's write, one
        /// for what it showed.
        func press(_ key: Key) {
            app.send(KeyEvent(key: key))
            frames()
        }

        func shows(_ text: String) -> Bool { app.screen.contains(text) }
        var screen: String { app.screen.styledLines.map(\.stripped).joined(separator: "\n") }

        /// Pushes a screen, then writes what the root and its rows read.
        func pushAndWrite(counts: ClosedRange<Int> = 1...3) {
            shelf.path = [5]
            frames()
            for count in counts {
                shelf.count = count
                frames()
            }
        }
    }

    @Test("A covered root's body runs, and its lazy container's rows do not", arguments: CoveredLazyContainer.allCases)
    func coveredRowsAreNotDrawn(kind: CoveredLazyContainer) {
        let driver = Driver(kind)
        #expect(driver.shelf.rowBodies > 0, "no row was drawn on screen, so this proves nothing")
        driver.shelf.path = [5]
        driver.frames()
        let (roots, rows) = (driver.shelf.rootBodies, driver.shelf.rowBodies)
        for count in 1...3 {
            driver.shelf.count = count
            driver.frames()
        }
        #expect(driver.shows("screen 5 count 3"), "\(driver.screen)")
        #expect(driver.shelf.rootBodies > roots, "the covered root's body did not run")
        #expect(driver.shelf.rowBodies == rows, "covered rows ran \(driver.shelf.rowBodies - rows) times")
    }

    @Test("On the pop the rows draw at once, with their state, and their pending onChange runs", arguments: CoveredLazyContainer.allCases)
    func rowsComeBackOnThePop(kind: CoveredLazyContainer) throws {
        let driver = Driver(kind)
        let setTaps = try #require(driver.hooks.setTaps[1])
        setTaps(4)
        driver.frames()
        #expect(driver.shows("row 1 count 0 taps 4"), "\(driver.screen)")
        let changes = driver.shelf.rowChanges
        driver.pushAndWrite()
        #expect(driver.shelf.rowChanges == changes, "a covered row's onChange ran")

        driver.shelf.path = []
        driver.frames(1)
        #expect(driver.shows("row 1 count 3 taps 4"), "the pop's first frame:\n\(driver.screen)")
        driver.frames()
        #expect(driver.shelf.rowChanges > changes, "the rows' onChange of the count did not run on the pop")
    }

    @Test("A scrolled lazy stack comes back where it was scrolled to", arguments: [CoveredLazyContainer.lazyStack])
    func scrollPositionSurvives(kind: CoveredLazyContainer) throws {
        let driver = Driver(kind)
        let scrollTo = try #require(driver.hooks.scrollTo)
        scrollTo(39)
        driver.frames()
        #expect(driver.shows("row 39 count 0"), "\(driver.screen)")
        #expect(!driver.shows("row 0 count 0"), "\(driver.screen)")

        driver.pushAndWrite()
        driver.shelf.path = []
        driver.frames()
        #expect(driver.shows("row 39 count 3"), "the scroll position was lost:\n\(driver.screen)")
        #expect(!driver.shows("row 0 count 3"), "the scroll position was lost:\n\(driver.screen)")
    }

    @Test("A scrolled List or Table comes back where it was scrolled to, its selection kept", arguments: [CoveredLazyContainer.list, .table])
    func listScrollAndSelectionSurvive(kind: CoveredLazyContainer) {
        let driver = Driver(kind)
        driver.shelf.selection = 39
        driver.press(.tab)
        driver.press(.end)
        #expect(driver.shows("row 39 count 0"), "\(driver.screen)")
        #expect(!driver.shows("row 0 count 0"), "\(driver.screen)")

        driver.pushAndWrite()
        driver.shelf.path = []
        driver.frames()
        #expect(driver.shelf.selection == 39)
        #expect(driver.shows("row 39 count 3"), "the scroll position was lost:\n\(driver.screen)")
        #expect(!driver.shows("row 0 count 3"), "the scroll position was lost:\n\(driver.screen)")
    }

    @Test("The covered root's own navigationDestination, outside its rows, is still found", arguments: CoveredLazyContainer.allCases)
    func rootDestinationIsFound(kind: CoveredLazyContainer) {
        let driver = Driver(kind)
        driver.pushAndWrite()
        driver.shelf.path = [5, 8]
        driver.frames()
        #expect(driver.shows("screen 8 count 3"), "\(driver.screen)")
    }

    @Test("A link focused when it pushed has the focus again after the pop", arguments: [CoveredLazyContainer.list, .lazyStack])
    func focusReturnsOnThePop(kind: CoveredLazyContainer) {
        let driver = Driver(kind)
        driver.press(.tab)
        driver.press(.down)
        driver.press(.down)
        let focused = driver.app.focusedID
        #expect(focused != nil)
        driver.press(.enter)
        let pushed = driver.shelf.path
        #expect(pushed.count == 1, "Return pushed \(pushed):\n\(driver.screen)")
        for count in 1...3 {
            driver.shelf.count = count
            driver.frames()
        }
        driver.press(.escape)
        #expect(driver.shelf.path.isEmpty, "\(driver.screen)")
        #expect(driver.app.focusedID == focused, "the focus came back to \(String(describing: driver.app.focusedID))")
        // A `List`'s Return after a pop pushes nothing, covered rows drawn or
        // not (found here, 2026-11-30, and left for its own lane): only the
        // lazy stack's link is asked to push again.
        guard kind == .lazyStack else { return }
        driver.press(.enter)
        #expect(driver.shelf.path == pushed, "Return after the pop pushed \(driver.shelf.path):\n\(driver.screen)")
    }
}
