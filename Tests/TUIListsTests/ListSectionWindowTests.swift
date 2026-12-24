//  🖥️ TUI — A Terminal UI framework for Swift
//  ListSectionWindowTests.swift
//
//  A `List` of `Section`s makes only the rows it draws, and draws, moves,
//  selects, scrolls and edits exactly as it does with every row made at once.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
import TUITesting
@testable import TUITestSupport

/// A row's data: its name, and the same name with its type erased.
private struct Item: Equatable {
    let name: String
    var erased: AnyHashable { AnyHashable(name) }
}

@MainActor
@Observable
private final class Model {
    var first: [Item]
    var second: [Item]
    var third: [Item]
    var groups: [[Item]]
    var chosen: String?
    @ObservationIgnored var proxy: ScrollViewProxy?

    init(count: Int) {
        func items(_ letter: String, _ count: Int) -> [Item] { (0..<count).map { Item(name: "\(letter)\($0)") } }
        first = items("a", count)
        second = items("b", count)
        third = items("c", count)
        groups = [items("x", 3), [], items("z", 4)]
    }

    /// Every name left, in the rows' order.
    var names: [String] { (first + second + third + groups.flatMap(\.self)).map(\.name) }
}

/// Sections of every kind the list tells apart: a header with actions, a
/// footer, neither, none of its own rows, a modifier round one, sections a
/// loop makes, and a row beside them all.
///
/// Its loops' ids are `id`'s. By the name the list, whose selection is a
/// `String`, knows from the types that it can name every row, and makes the
/// rows it draws; by the erased name it cannot know until it has asked each
/// row, and so makes them all, as it did for both before: the two draw and do
/// the same.
private struct Page<ID: Hashable>: View {
    let model: Model
    let id: KeyPath<Item, ID>
    /// Whether the sections state separators and spacing of their own.
    var spaced = false

    var body: some View {
        @Bindable var model = model
        ScrollViewReader { reader in
            // swiftlint:disable:next redundant_discardable_let
            let _ = model.proxy = reader
            List(selection: $model.chosen) {
                Section {
                    ForEach(model.first, id: id) { Text(verbatim: $0.name) }
                        .onDelete { model.first.remove(atOffsets: $0) }
                } header: {
                    Text(verbatim: "First")
                }
                .sectionActions { Button("Add") {} }
                Section {
                    ForEach(model.second, id: id) { item in
                        Text(verbatim: item.name)
                            .badge(item.name.hasSuffix("4") ? 4 : 0)
                            .deleteDisabled(item.name.hasSuffix("2"))
                            .selectionDisabled(item.name.hasSuffix("7"))
                    }
                    .onDelete { model.second.remove(atOffsets: $0) }
                    .onMove { model.second.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text(verbatim: "Second")
                } footer: {
                    Text(verbatim: "The end of the second")
                }
                .listSectionSeparator(spaced ? .visible : .automatic)
                .listSectionSpacing(spaced ? 2 : 0)
                Text(verbatim: "by hand").tag("by hand")
                Section { ForEach(model.third, id: id) { Text(verbatim: $0.name) } }
                    .listSectionSeparator(spaced ? .visible : .automatic)
                    .listSectionSpacing(spaced ? 1 : 0)
                    .padding(.leading, 2)
                ForEach(0..<model.groups.count, id: \.self) { group in
                    Section {
                        ForEach(model.groups[group], id: id) { Text(verbatim: $0.name) }
                            .onDelete { model.groups[group].remove(atOffsets: $0) }
                    } header: {
                        Text(verbatim: "Group \(group)")
                    }
                    .listSectionSpacing(spaced ? 1 : 0)
                }
            }
            .listRowSeparator(spaced ? .visible : .automatic)
        }
    }
}

@MainActor
@Suite("A list of sections makes only the rows it draws", .rendersEnglishUI)
struct ListSectionWindowTests {
    private func app<ID: Hashable>(_ model: Model, id: KeyPath<Item, ID>, spaced: Bool = false) -> TestApp {
        TestApp(width: 40, height: 14) { Page(model: model, id: id, spaced: spaced) }
    }

    /// The rows `app` lists over a few wheel steps and keys.
    private func listed(_ app: TestApp) -> Int {
        _ = app.screen
        let before = app.headless.renderCache.rowWork.listed
        app.scroll(.down, by: 3)
        app.scroll(.down, by: 40)
        app.press(.pageDown, times: 2)
        app.press(.down, times: 3)
        app.press(.space)
        return app.headless.renderCache.rowWork.listed - before
    }

    /// Seen failing without the sections' loops windowed: every section made
    /// a box for every row on each pass.
    @Test("the rows a frame lists do not grow with the sections' rows")
    func listedIndependentOfRows() {
        let few = listed(app(Model(count: 200), id: \.name))
        let many = listed(app(Model(count: 2_000), id: \.name))
        #expect(few == many, "the same steps list the same rows")
        #expect(few < 500, "a screenful or so a step, not the sections: \(few)")
        // The twin the tests below compare with makes them all.
        #expect(listed(app(Model(count: 200), id: \.erased)) > 4_000)
    }

    /// Plays `steps` on the list and on its twin with every row made at once,
    /// comparing their screens, selections and data after each.
    private func twins(
        count: Int = 60, _ steps: [(String, (TestApp, Model) -> Void)], sourceLocation: SourceLocation = #_sourceLocation
    ) {
        for spaced in [false, true] {
            let models = [Model(count: count), Model(count: count)]
            let apps = [
                app(models[0], id: \.name, spaced: spaced), app(models[1], id: \.erased, spaced: spaced),
            ]
            #expect(apps[0].screen.contains("a3"), "\(apps[0].screen)", sourceLocation: sourceLocation)
            #expect(apps[0].screen == apps[1].screen, "at first", sourceLocation: sourceLocation)
            for (name, step) in steps {
                for (app, model) in zip(apps, models) { step(app, model) }
                #expect(
                    apps[0].screen == apps[1].screen,
                    "after \(name), spaced \(spaced):\n\(apps[0].screen)\nagainst\n\(apps[1].screen)",
                    sourceLocation: sourceLocation)
                #expect(models[0].chosen == models[1].chosen, "selection after \(name)", sourceLocation: sourceLocation)
                #expect(models[0].names == models[1].names, "rows after \(name)", sourceLocation: sourceLocation)
            }
        }
    }

    @Test("scrolled anywhere it draws what the twin does: headers pinned, footers, separators and spacing")
    func drawsAsEager() {
        twins(
            (0..<40).map { step in ("\(step + 1) wheel steps", { app, _ in app.scroll(.down, by: 2) }) }
                + [
                    ("to the end", { app, _ in app.scroll(.down, by: 500) }),
                    ("back up a little", { app, _ in app.scroll(.up, by: 9) }),
                    ("back to the top", { app, _ in app.scroll(.up, by: 500) }),
                ])
    }

    @Test("a gradient down the whole list colours each row as in the twin")
    func rampsAsEager() {
        func app<ID: Hashable>(_ id: KeyPath<Item, ID>) -> TestApp {
            TestApp(width: 40, height: 14) {
                Page(model: Model(count: 30), id: id, spaced: true)
                    .foregroundStyle(LinearGradient(colors: [.red, .blue], startPoint: .top, endPoint: .bottom))
                    .gradientExtent(.subtree)
            }
        }
        let apps = [app(\.name), app(\.erased)]
        for step in 0..<12 {
            #expect(apps[0].screen == apps[1].screen, "after \(step) steps down")
            for app in apps { app.scroll(.down, by: 3) }
        }
    }

    @Test("a list with no selection makes only the rows it draws too, whatever its ids are")
    func selectionless() {
        func listed(_ count: Int) -> Int {
            let app = TestApp(width: 40, height: 14) {
                List {
                    Section("First") { ForEach((0..<count).map { "a\($0)" }, id: \.self) { Text(verbatim: $0) } }
                    Section("Second") { ForEach((0..<count).map { "b\($0)" }, id: \.self) { Text(verbatim: $0) } }
                }
            }
            _ = app.screen
            app.press(.down, times: 3)
            app.scroll(.down, by: 3)
            return app.headless.renderCache.rowWork.listed
        }
        #expect(listed(200) == listed(2_000))
    }

    /// Select All asks every row whether it refuses, drawn or not, each by its
    /// place in the list, which a row far down the second section knows only
    /// from where its section stands.
    @Test("Select All takes every row but those that refuse, whichever section they are in")
    func selectsAll() {
        let chosen = MainActorBox(Set<String>())
        let app = TestApp(width: 40, height: 14) {
            List(selection: Binding(get: { chosen.value }, set: { chosen.value = $0 })) {
                Section("First") { ForEach(0..<50, id: \.self) { Text(verbatim: "a\($0)").tag("a\($0)") } }
                Section("Second") {
                    ForEach((0..<50).map { "b\($0)" }, id: \.self) {
                        Text(verbatim: $0).selectionDisabled($0.hasSuffix("7"))
                    }
                }
                Section { ForEach((0..<50).map { "c\($0)" }, id: \.self) { Text(verbatim: $0) } }
            }
        }
        _ = app.screen
        app.press(.character("a"), modifiers: .control)
        let every = ["a", "b", "c"].flatMap { letter in (0..<50).map { "\(letter)\($0)" } }
        let refused = Set([7, 17, 27, 37, 47].map { "b\($0)" })
        #expect(chosen.value == Set(every).subtracting(refused))
    }

    @Test("the keys move, select and find rows as in the twin")
    func movesAsEager() {
        twins([
            ("Down", { app, _ in app.press(.down, times: 3) }),
            ("Space", { app, _ in app.press(.space) }),
            ("Page Down", { app, _ in app.press(.pageDown, times: 5) }),
            ("Down over a header", { app, _ in app.press(.down, times: 12) }),
            ("Space in the second section", { app, _ in app.press(.space) }),
            ("Up", { app, _ in app.press(.up, times: 4) }),
            ("End", { app, _ in app.press(.end) }),
            ("Space at the end", { app, _ in app.press(.space) }),
            ("Up from the end", { app, _ in app.press(.up, times: 6) }),
            ("type select", { app, _ in app.type("c17") }),
            ("Space there", { app, _ in app.press(.space) }),
            ("Home", { app, _ in app.press(.home) }),
        ])
    }

    @Test("Delete and a move edit the row's own section, wherever it was scrolled to, and a row that refuses refuses")
    func editsAsEager() {
        twins([
            ("Delete in the first", { app, _ in app.press(.down, times: 2); app.press(.delete) }),
            ("Delete far down the second", { app, _ in app.type("b33"); app.press(.delete) }),
            ("Delete on a row that refuses", { app, _ in app.type("b42"); app.press(.delete) }),
            ("Delete in a section with no action", { app, _ in app.type("c12"); app.press(.delete) }),
            ("Delete the last of a group", { app, _ in app.type("z3"); app.press(.delete) }),
            ("Delete the last again", { app, _ in app.press(.delete) }),
        ])
        // And not merely alike: the rows the keys named are the rows gone.
        let model = Model(count: 60)
        let app = app(model, id: \.name)
        _ = app.screen
        app.type("b33")
        app.press(.delete)
        #expect(model.second.count == 59 && !model.second.contains(Item(name: "b33")), "\(model.second.map(\.name))")
        app.type("b42")
        app.press(.delete)
        #expect(model.second.contains(Item(name: "b42")), "b42 refuses to be deleted")
        #expect(model.first.count == 60 && model.third.count == 60)
    }

    @Test("scrollTo reaches a row no frame has made, and a hugging list is as wide")
    func scrollsToAsEager() {
        twins(count: 300, [
            ("the second section's 250th", { _, model in model.proxy?.scrollTo("b250", anchor: .center) }),
            ("a frame on", { app, _ in app.press(.down) }),
            ("the third's last", { _, model in model.proxy?.scrollTo("c299", anchor: .top) }),
            ("a row by hand", { _, model in model.proxy?.scrollTo("by hand", anchor: .top) }),
        ])
        let widths = [
            TestApp(width: 40, height: 14) {
                Page(model: Model(count: 120), id: \.name).fixedSize(horizontal: true, vertical: false).border()
            }.screen,
            TestApp(width: 40, height: 14) {
                Page(model: Model(count: 120), id: \.erased).fixedSize(horizontal: true, vertical: false).border()
            }.screen,
        ]
        #expect(widths[0] == widths[1], "\(widths[0])\nagainst\n\(widths[1])")
    }
}
