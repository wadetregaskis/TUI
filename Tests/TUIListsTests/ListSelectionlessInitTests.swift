//  🖥️ TUI — A Terminal UI framework for Swift
//  ListSelectionlessInitTests.swift
//
//  A `List`'s type is SwiftUI's, `List<SelectionValue, Content>`, and a
//  selectionless list's `SelectionValue` is `Never`, as SwiftUI declares it: so
//  SwiftUI code that names the type compiles and applies as it does there.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUILists
import TUITesting
@testable import TUIView

/// What only a selectionless list has, as SwiftUI code writes such an extension.
extension List where SelectionValue == Never {
    fileprivate func probe() -> String { "selectionless" }
}

@MainActor
private final class Picked {
    var value: Int?
}

private struct Item: Identifiable {
    let id: Int
    let name: String
}

/// A list with a selection, named by its type, as a SwiftUI helper returns one.
@MainActor
private func pickable(
    _ items: [Item], selection: Binding<Int?>
) -> List<Int, ForEach<[Item], Int, Text>> {
    List(selection: selection) {
        ForEach(items) { item in Text(verbatim: item.name) }
    }
}

@MainActor
@Suite("Which selectionless List initializer a call takes")
struct ListSelectionlessInitTests {
    /// The selection type a list was made with.
    private func selectionType<S, C>(_: List<S, C>) -> S.Type { S.self }

    @Test("A bare list's selection type is Never, as in SwiftUI")
    func bareAndTyped() {
        #expect(selectionType(List { Text("a") }) == Never.self)
        #expect(selectionType(List(content: { Text("a") })) == Never.self)
        let typed: List<Never, Text> = List { Text("a") }
        #expect(selectionType(typed) == Never.self)
    }

    @Test("A titled list keeps its forms: a literal title is a key, a String title is shown as written")
    func titled() {
        let title = "Plain"
        #expect(selectionType(List("Title") { Text("a") }) == Never.self)
        #expect(selectionType(List(title) { Text("a") }) == Never.self)
        #expect(List("Title") { Text("a") }.titleSource != nil)
        #expect(List(title) { Text("a") }.titleSource == nil)
    }

    @Test("An extension where SelectionValue == Never applies to a selectionless list")
    func neverExtension() {
        #expect(List { Text("a") }.probe() == "selectionless")
        #expect(List("Title") { Text("a") }.probe() == "selectionless")
        #expect(List([Item(id: 1, name: "a")]) { Text(verbatim: $0.name) }.probe() == "selectionless")
        #expect(List { Text("a") } footer: { Text("f") }.probe() == "selectionless")
    }

    @Test("A list with a selection named by its type draws and selects")
    func namedTypeWithSelection() {
        let items = [Item(id: 1, name: "alpha"), Item(id: 2, name: "bravo")]
        let picked = Picked()
        picked.value = 2
        let binding = Binding(get: { picked.value }, set: { picked.value = $0 })
        #expect(selectionType(pickable(items, selection: binding)) == Int.self)
        let app = TestApp(width: 20, height: 6) { pickable(items, selection: binding) }
        #expect(app.screen.contains("alpha"))
        #expect(app.screen.contains("bravo"))
        // The cursor starts on the selected row; Space selects the row it moves to.
        app.press(.up)
        app.press(.space)
        #expect(picked.value == 1)
    }

    @Test("A footered list's type is the same two parameters as one without")
    func footerKeepsTheType() {
        let plain: List<Never, Text> = List { Text("a") }
        let footered: List<Never, Text> = List { Text("a") } footer: { Text("f") }
        #expect(type(of: plain) == type(of: footered))
    }

    @Test("A footered list still compares as the view it holds, for the plain memo")
    func footerCompares() {
        let plans = ValueHashPlans()
        let comparison = plans.comparison(for: List<Never, Text>.self)
        #expect(comparison != nil)
        let one = List { Text("a") } footer: { Text("f") }
        let same = List { Text("a") } footer: { Text("f") }
        let other = List { Text("a") } footer: { Text("g") }
        #expect(comparison?.equal(one, same, strict: false, plans: plans) == true)
        #expect(comparison?.equal(one, other, strict: false, plans: plans) == false)
    }
}
