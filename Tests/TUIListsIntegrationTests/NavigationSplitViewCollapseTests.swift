//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationSplitViewCollapseTests.swift
//
//  A split view in a horizontally compact size class collapses into a stack
//  (decisions A21, B3). SwiftUI's side is its own documentation, macOS never
//  being compact: "the navigation split view collapses all of its columns into
//  a stack, and shows the last column that displays useful information … the
//  list of departments to start, the employees in the department after someone
//  selects a department"; `preferredCompactColumn` "controls which column
//  appears on top when the view collapses", and back writes `.sidebar` to it;
//  "the split view ignores the visibility control when it collapses".
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUINavigation
import TUITables
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// What the pages read and the tests write.
@Observable
private final class SplitModel: @unchecked Sendable {
    var horizontal: UserInterfaceSizeClass = .compact
    var column: NavigationSplitViewColumn = .sidebar
    var visibility: NavigationSplitViewVisibility = .all
    var planet: String?
    var moon: String?
    /// Counts one on the counting column's `@State`, set when it appears.
    @ObservationIgnored var bump: (() -> Void)?
}

@MainActor
@Suite("A split view in a compact size class collapses into a stack")
struct NavigationSplitViewCollapseTests {
    // MARK: - Pages

    private struct TwoColumns: View {
        let model: SplitModel
        var body: some View {
            NavigationSplitView(
                columnVisibility: Binding(get: { model.visibility }, set: { model.visibility = $0 }),
                preferredCompactColumn: Binding(get: { model.column }, set: { model.column = $0 })
            ) {
                List(selection: Binding(get: { model.planet }, set: { model.planet = $0 })) {
                    ForEach(["Mercury", "Venus", "Earth"], id: \.self) { Text($0) }
                }
                .navigationTitle("Planets")
            } detail: {
                Detail(planet: model.planet)
            }
            .environment(\.horizontalSizeClass, model.horizontal)
        }
    }

    /// The detail column: its planet, and a button that dismisses.
    private struct Detail: View {
        let planet: String?
        @Environment(\.dismiss) private var dismiss
        var body: some View {
            VStack {
                Text("about \(planet ?? "nothing")")
                Button("Done") { dismiss() }
            }
            .navigationTitle(planet ?? "")
        }
    }

    private struct ThreeColumns: View {
        let model: SplitModel
        var body: some View {
            NavigationSplitView(preferredCompactColumn: Binding(get: { model.column }, set: { model.column = $0 })) {
                List(selection: Binding(get: { model.planet }, set: { model.planet = $0 })) {
                    ForEach(["Mars", "Jupiter"], id: \.self) { Text($0) }
                }
                .navigationTitle("Planets")
            } content: {
                List(selection: Binding(get: { model.moon }, set: { model.moon = $0 })) {
                    ForEach(["Phobos", "Deimos"], id: \.self) { Text("moon \($0)") }
                }
                .navigationTitle(model.planet ?? "")
            } detail: {
                Text("about \(model.moon ?? "nothing")").navigationTitle(model.moon ?? "")
            }
            .environment(\.horizontalSizeClass, model.horizontal)
        }
    }

    private struct Page: App {
        let content: AnyView
        init() { self.init(content: AnyView(EmptyView())) }
        init(content: AnyView) { self.content = content }
        var body: some Scene { WindowGroup { content } }
    }

    /// A headless app over `view`, with its frames 1/60 s apart.
    private final class Driver {
        let app: TestApp
        private var now: Int64 = 0

        @MainActor
        init(_ view: some View, width: Int = 50, height: Int = 12) {
            app = TestApp(Page(content: AnyView(view)), width: width, height: height)
            frame()
            frame()
        }

        @MainActor
        func frame() {
            now += 16_666_667
            app.frame(atNanos: now)
        }

        /// Sends `key`, then draws twice: one frame for the key's write, one
        /// for what it showed.
        @MainActor
        func press(_ key: Key) {
            app.send(KeyEvent(key: key))
            frame()
            frame()
        }

        @MainActor
        func shows(_ text: String) -> Bool {
            app.screen.contains(text)
        }
    }

    // MARK: - The column on top

    @Test("Collapsed, the sidebar is on top alone, at the full width; regular, both columns show")
    func sidebarOnTop() {
        let model = SplitModel()
        let driver = Driver(TwoColumns(model: model))
        #expect(driver.shows("Mercury"))
        #expect(!driver.shows("about"), "the detail is drawn in a collapsed split: \(driver.app.screen.styledLines)")
        model.horizontal = .regular
        driver.frame()
        driver.frame()
        #expect(driver.shows("Mercury") && driver.shows("about nothing"), "\(driver.app.screen.styledLines)")
    }

    @Test("Choosing a row selects it and shows the next column under a bar, writing the binding")
    func choosingShowsTheDetail() {
        let model = SplitModel()
        let driver = Driver(TwoColumns(model: model))
        driver.press(.down)
        driver.press(.enter)
        #expect(model.planet == "Venus")
        #expect(model.column == .detail)
        #expect(driver.shows("about Venus"), "\(driver.app.screen.styledLines)")
        #expect(!driver.shows("Mercury"), "the sidebar is drawn over the detail: \(driver.app.screen.styledLines)")
        // The bar names the way back: the trail of the columns' titles.
        #expect(driver.shows("Planets › Venus"), "\(driver.app.screen.styledLines)")
    }

    @Test("Escape goes back a column, writing .sidebar, and the row chosen before is chosen again, not cleared")
    func escapeGoesBack() {
        let model = SplitModel()
        let driver = Driver(TwoColumns(model: model))
        driver.press(.down)
        driver.press(.enter)
        driver.press(.escape)
        #expect(model.column == .sidebar)
        #expect(driver.shows("Mercury") && !driver.shows("about"), "\(driver.app.screen.styledLines)")
        // The list kept its cursor on Venus, and Return goes there again.
        driver.press(.enter)
        #expect(model.planet == "Venus")
        #expect(model.column == .detail)
        #expect(driver.shows("about Venus"), "\(driver.app.screen.styledLines)")
    }

    @Test("The binding puts a column on top from the start")
    func bindingDecides() {
        let model = SplitModel()
        model.planet = "Earth"
        model.column = .detail
        let driver = Driver(TwoColumns(model: model))
        #expect(driver.shows("about Earth") && !driver.shows("Mercury"), "\(driver.app.screen.styledLines)")
    }

    @Test("\\.dismiss in the column on top goes back a column")
    func dismissGoesBack() {
        let model = SplitModel()
        let driver = Driver(TwoColumns(model: model))
        driver.press(.enter)
        #expect(model.column == .detail)
        // The detail's section holds the keyboard; its one button has the focus.
        driver.press(.enter)
        #expect(model.column == .sidebar, "\(driver.app.screen.styledLines)")
    }

    @Test("Column visibility is ignored while collapsed, and the chords do not change it")
    func visibilityIgnored() {
        let model = SplitModel()
        model.visibility = .detailOnly
        let driver = Driver(TwoColumns(model: model))
        #expect(driver.shows("Mercury"), "\(driver.app.screen.styledLines)")
        driver.app.send(KeyEvent(key: .character("s"), ctrl: true))
        driver.frame()
        #expect(model.visibility == .detailOnly)
    }

    @Test("Three columns: the sidebar, then the content, then the detail, and back one at a time")
    func threeColumns() {
        let model = SplitModel()
        let driver = Driver(ThreeColumns(model: model))
        #expect(driver.shows("Mars") && !driver.shows("moon"), "\(driver.app.screen.styledLines)")
        driver.press(.enter)
        #expect(model.column == .content)
        #expect(driver.shows("moon Phobos") && !driver.shows("Jupiter"), "\(driver.app.screen.styledLines)")
        driver.press(.down)
        driver.press(.enter)
        #expect(model.column == .detail)
        #expect(driver.shows("about Deimos"), "\(driver.app.screen.styledLines)")
        #expect(driver.shows("Planets › Mars › Deimos"), "\(driver.app.screen.styledLines)")
        driver.press(.escape)
        #expect(model.column == .content)
        #expect(driver.shows("moon Deimos"), "\(driver.app.screen.styledLines)")
        driver.press(.escape)
        #expect(model.column == .sidebar)
        #expect(driver.shows("Jupiter"), "\(driver.app.screen.styledLines)")
    }

    @Test("The columns keep their state across a change of size class")
    func stateAcrossAChange() {
        let model = SplitModel()
        model.horizontal = .regular
        let driver = Driver(TwoColumns(model: model))
        // Regular: the list's cursor moves to Venus, and Space selects it.
        driver.press(.down)
        model.horizontal = .compact
        driver.frame()
        driver.frame()
        // The list collapsed with its cursor where it was.
        driver.press(.enter)
        #expect(model.planet == "Venus", "the sidebar list was made anew when the split collapsed")
        #expect(model.column == .detail)
    }

    /// A row of the table in the sidebar.
    private struct Dwarf: Identifiable, Sendable {
        let id: String
    }

    private struct TableSidebar: View {
        let model: SplitModel
        var body: some View {
            NavigationSplitView(preferredCompactColumn: Binding(get: { model.column }, set: { model.column = $0 })) {
                Table(
                    [Dwarf(id: "Ceres"), Dwarf(id: "Pluto")],
                    selection: Binding(get: { model.planet }, set: { model.planet = $0 })
                ) {
                    TableColumn("Name", value: \Dwarf.id)
                }
            } detail: {
                Text("about \(model.planet ?? "nothing")")
            }
            .environment(\.horizontalSizeClass, .compact)
        }
    }

    /// A detail column with a `@State` counter the test writes through the model.
    private struct CountingDetail: View {
        let model: SplitModel
        @State private var count = 0
        var body: some View {
            Text("count \(count)")
                .onAppear { model.bump = { count += 1 } }
        }
    }

    private struct CountingColumns: View {
        let model: SplitModel
        var body: some View {
            NavigationSplitView {
                Text("Planets").navigationTitle("Planets")
            } content: {
                CountingDetail(model: model)
            } detail: {
                Text("the detail")
            }
            .environment(\.horizontalSizeClass, model.horizontal)
        }
    }

    @Test("A split that collapses keeps the state of the columns ahead of the one on top")
    func columnsAheadKeepTheirState() throws {
        // Side by side, the content column's count is 3. Collapsed, the
        // sidebar is on top and the content column is ahead of it, not drawn;
        // its state used to be pruned there, and the split expanded again with
        // the count started over. Kept, as a hidden tab's is.
        let model = SplitModel()
        model.horizontal = .regular
        let driver = Driver(CountingColumns(model: model), width: 80)
        let bump = try #require(model.bump)
        for _ in 0..<3 { bump() }
        driver.frame()
        #expect(driver.shows("count 3"))

        model.horizontal = .compact
        driver.frame()
        driver.frame()
        #expect(!driver.shows("count"), "the column ahead is drawn: \(driver.app.screen.styledLines)")

        model.horizontal = .regular
        driver.frame()
        driver.frame()
        #expect(driver.shows("count 3"), "the column ahead lost its state: \(driver.app.screen.styledLines)")
    }

    private struct CountingDetailColumns: View {
        let model: SplitModel
        var body: some View {
            NavigationSplitView {
                Text("Planets").navigationTitle("Planets")
            } detail: {
                CountingDetail(model: model)
            }
        }
    }

    @Test("A split narrowed into its stack keeps its detail's state for when it widens")
    func detailKeepsItsStateAcrossANarrowing() throws {
        // By width alone, with no size class written: under the room for two
        // columns the split collapses with the sidebar on top. Regular size
        // classes in any terminal, so it is the width that collapses it.
        let model = SplitModel()
        let driver = Driver(CountingDetailColumns(model: model).inRegularSizeClasses(), width: 60)
        let bump = try #require(model.bump)
        for _ in 0..<3 { bump() }
        driver.frame()
        #expect(driver.shows("count 3"))

        driver.app.resize(width: 15, height: 12)
        driver.frame()
        driver.frame()
        #expect(!driver.shows("count"), "the detail is drawn: \(driver.app.screen.styledLines)")

        driver.app.resize(width: 60, height: 12)
        driver.frame()
        driver.frame()
        #expect(driver.shows("count 3"), "the detail lost its state: \(driver.app.screen.styledLines)")
    }

    @Test("A table's row is chosen the same way")
    func tableChooses() {
        let model = SplitModel()
        let driver = Driver(TableSidebar(model: model))
        driver.press(.down)
        driver.press(.enter)
        #expect(model.planet == "Pluto")
        #expect(model.column == .detail)
        #expect(driver.shows("about Pluto"), "\(driver.app.screen.styledLines)")
    }

    private struct Unselectable: View {
        let model: SplitModel
        var body: some View {
            NavigationSplitView(preferredCompactColumn: Binding(get: { model.column }, set: { model.column = $0 })) {
                List { Text("row") }
            } detail: {
                Text("detail")
            }
            .environment(\.horizontalSizeClass, .compact)
        }
    }

    @Test("A list with no selection goes nowhere")
    func noSelectionNoAdvance() {
        let model = SplitModel()
        let driver = Driver(Unselectable(model: model))
        driver.press(.enter)
        driver.press(.space)
        #expect(model.column == .sidebar)
    }

    // MARK: - Links (decisions A21, lane TOOLBARS)

    /// A sidebar of links, whose destination the sidebar declares, as an
    /// iPhone app's collapsed split pushes from.
    private struct LinkedSidebar: View {
        let model: SplitModel
        var body: some View {
            NavigationSplitView(preferredCompactColumn: Binding(get: { model.column }, set: { model.column = $0 })) {
                VStack {
                    NavigationLink("Mars", value: "Mars")
                    NavigationLink("Venus", value: "Venus")
                }
                .navigationTitle("Planets")
                .navigationDestination(for: String.self) { planet in
                    VStack {
                        Text("orbiting \(planet)")
                        NavigationLink("Moons of \(planet)", value: planet.count)
                    }
                    .navigationTitle(planet)
                    .navigationDestination(for: Int.self) { count in Text("moon count \(count)") }
                }
            } detail: {
                Text("detail placeholder")
            }
            .environment(\.horizontalSizeClass, model.horizontal)
        }
    }

    @Test("A link in the column on top pushes its destination onto the collapsed stack, and Escape comes back")
    func linkPushes() {
        let model = SplitModel()
        let driver = Driver(LinkedSidebar(model: model))
        #expect(driver.shows("Mars") && !driver.shows("orbiting"), "\(driver.app.screen.styledLines)")
        driver.press(.enter)
        #expect(driver.shows("orbiting Mars"), "\(driver.app.screen.styledLines)")
        #expect(driver.shows("Planets › Mars"), "the bar's trail goes back to the sidebar: \(driver.app.screen.styledLines)")
        #expect(model.column == .sidebar, "a link moves no column")
        #expect(!driver.shows("detail placeholder"), "\(driver.app.screen.styledLines)")
        driver.press(.escape)
        #expect(driver.shows("Mars") && driver.shows("Venus") && !driver.shows("orbiting"), "\(driver.app.screen.styledLines)")
    }

    /// A sidebar of links to a screen with `@State` of its own, a tap count,
    /// and a link on from it.
    private struct CountingLinkedSidebar: View {
        let model: SplitModel
        var body: some View {
            NavigationSplitView(preferredCompactColumn: Binding(get: { model.column }, set: { model.column = $0 })) {
                NavigationLink("Mars", value: "Mars")
                    .navigationTitle("Planets")
                    .navigationDestination(for: String.self) { planet in Tapped(planet: planet) }
            } detail: {
                Text("detail placeholder")
            }
            .environment(\.horizontalSizeClass, model.horizontal)
        }
    }

    private struct Tapped: View {
        let planet: String
        @State private var taps = 0
        var body: some View {
            VStack {
                Button("\(planet) tapped \(taps)") { taps += 1 }
                NavigationLink("Moons of \(planet)", value: planet.count)
            }
            .navigationTitle(planet)
            .navigationDestination(for: Int.self) { count in Text("moon count \(count)") }
        }
    }

    @Test("A linked screen keeps its state while another is pushed over it")
    func linkedScreenKeepsItsState() {
        // Every linked screen rendered at one identity, and a covered one did
        // not render, so its `@State` was pruned while it was covered.
        let model = SplitModel()
        let driver = Driver(CountingLinkedSidebar(model: model))
        driver.press(.enter)
        driver.press(.enter)
        #expect(driver.shows("Mars tapped 1"), "\(driver.app.screen.styledLines)")
        driver.press(.down)
        driver.press(.enter)
        #expect(driver.shows("moon count 4"), "\(driver.app.screen.styledLines)")
        driver.press(.escape)
        #expect(driver.shows("Mars tapped 1"), "the covered screen lost its state: \(driver.app.screen.styledLines)")
    }

    @Test("A link in a linked screen pushes again, and each Escape goes back one")
    func linksStack() {
        let model = SplitModel()
        let driver = Driver(LinkedSidebar(model: model))
        driver.press(.down)
        driver.press(.enter)
        #expect(driver.shows("orbiting Venus"), "\(driver.app.screen.styledLines)")
        driver.press(.enter)
        #expect(driver.shows("moon count 5"), "\(driver.app.screen.styledLines)")
        driver.press(.escape)
        #expect(driver.shows("orbiting Venus"), "\(driver.app.screen.styledLines)")
        driver.press(.escape)
        #expect(driver.shows("Mars") && driver.shows("Venus"), "\(driver.app.screen.styledLines)")
    }
}
