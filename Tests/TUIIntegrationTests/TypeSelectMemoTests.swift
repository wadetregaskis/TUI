//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectMemoTests.swift
//
//  What type select reads of a list's rows during a typing burst is kept for
//  the burst's next key, and read again when the rows change (TYPESELECT-FAST).
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUI
import TUITesting

@Observable
private final class Items: @unchecked Sendable {
    var items = (0..<300).map { Item(id: $0, name: "name \($0)") }
    var selection: Int?
}

private struct Item: Identifiable, Equatable {
    let id: Int
    var name: String
}

@MainActor
@Suite("Type select keeps what a burst read")
struct TypeSelectMemoTests {
    private static let names = (0..<300).map { "name \($0)" }

    @Test("Typing on after a prefix no row starts with reads no row again; a pause starts afresh")
    func burstReadsOnce() {
        let model = TypeSelectNames(Self.names)
        let app = TestApp(width: 40, height: 12) { TypeSelectNamesList(model: model) }
        app.press(.tab)
        _ = app.screen
        model.builds = 0
        app.type("q")
        let first = model.builds
        #expect(first >= Self.names.count, "\(first)")
        model.builds = 0
        app.type("x")
        #expect(model.builds < 40, "the second key built \(model.builds) rows")
        app.advance(by: .seconds(2))
        model.builds = 0
        app.type("q")
        #expect(model.builds >= Self.names.count, "a new burst built \(model.builds) rows")
    }

    @Test("A row renamed during the burst is found by its new name")
    func renamedRowIsReadAgain() {
        let model = TypeSelectNames(Self.names)
        let app = TestApp(width: 40, height: 12) { TypeSelectNamesList(model: model) }
        app.press(.tab)
        app.type("z")
        #expect(model.selection == nil || model.selection == 0)
        model.names[200] = "zebra"
        app.type("e")
        #expect(model.selection == 200, "\(String(describing: model.selection))")
    }

    @Test("A row of a list's data renamed during the burst is found by its new name")
    func renamedItemIsReadAgain() {
        let model = Items()
        let app = TestApp(width: 40, height: 12) {
            List(selection: Binding(get: { model.selection }, set: { model.selection = $0 })) {
                ForEach(model.items) { TypeSelectNamedRow(name: $0.name) }
            }
            .selectionFollowsCursor()
        }
        app.press(.tab)
        app.type("z")
        model.items[150].name = "zulu"
        app.type("u")
        #expect(model.selection == 150, "\(String(describing: model.selection))")
    }
}
