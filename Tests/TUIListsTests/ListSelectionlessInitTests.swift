//  🖥️ TUI — A Terminal UI framework for Swift
//  ListSelectionlessInitTests.swift
//
//  Which selectionless `List` initializer a call takes. The generic
//  `init(content:)` is disfavored so that `List { … }` is type-checked once,
//  not once per form; these pin that no call changed form for it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUILists

@MainActor
@Suite("Which selectionless List initializer a call takes")
struct ListSelectionlessInitTests {
    /// The selection type a list was made with.
    private func selectionType<S, C, F>(_: List<S, C, F>) -> S.Type { S.self }

    @Test("A bare list takes the Int form; a list asked for by type takes the generic form")
    func bareAndTyped() {
        #expect(selectionType(List { Text("a") }) == Int.self)
        #expect(selectionType(List(content: { Text("a") })) == Int.self)
        #expect(selectionType(List<String, _, _> { Text("a") }) == String.self)
        let typed: List<String, Text, EmptyView> = List { Text("a") }
        #expect(selectionType(typed) == String.self)
    }

    @Test("A titled list keeps its forms: a literal title is a key, a String title is shown as written")
    func titled() {
        let title = "Plain"
        #expect(selectionType(List("Title") { Text("a") }) == Int.self)
        #expect(selectionType(List(title) { Text("a") }) == Int.self)
        #expect(selectionType(List<String, _, _>("Title") { Text("a") }) == String.self)
        #expect(List("Title") { Text("a") }.titleSource != nil)
        #expect(List<String, _, _>("Title") { Text("a") }.titleSource != nil)
        #expect(List(title) { Text("a") }.titleSource == nil)
    }
}
