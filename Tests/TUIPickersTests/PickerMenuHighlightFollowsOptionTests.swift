//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerMenuHighlightFollowsOptionTests.swift
//
//  An open `Picker` drop-down kept its highlight by position, so an option
//  that arrived above the highlighted one put the highlight, and Return, on
//  its neighbour.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIPickers
@testable import TUITestSupport

@MainActor
@Suite("An open Picker's highlight stays on its option")
struct PickerMenuHighlightFollowsOptionTests {
    private final class City {
        var name = "Bergen"
        var binding: Binding<String> { Binding(get: { self.name }, set: { self.name = $0 }) }
    }

    /// What Return chooses once Down has gone from Bergen to Oslo and the
    /// options have become `cities`.
    private func chosen(after cities: [String]) -> String {
        let city = City()
        var options = ["Bergen", "Oslo"]
        let harness = InputChainHarness(width: 30, height: 12)
        let build = {
            Picker("City", selection: city.binding) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
        }
        harness.play([KeyEvent(key: .enter), KeyEvent(key: .down)], build)
        options = cities
        harness.frame(build())
        harness.press(KeyEvent(key: .enter))
        return city.name
    }

    @Test("An option that arrives above it moves the highlight down with its option")
    func insertedAbove() {
        #expect(chosen(after: ["Alta", "Bergen", "Oslo"]) == "Oslo")
    }

    @Test("Options in another order take the highlight with them")
    func reordered() {
        #expect(chosen(after: ["Oslo", "Bergen", "Alta"]) == "Oslo")
    }

    @Test("An option that goes leaves the highlight at the nearest left")
    func removed() {
        #expect(chosen(after: ["Alta", "Bergen"]) == "Bergen")
    }
}
