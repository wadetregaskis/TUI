//  🖥️ TUI — A Terminal UI framework for Swift
//  SuggestionHighlightFollowsTests.swift
//
//  The highlight in a text field's open suggestions stays on the suggestion it
//  is on when the list changes under it, so Return fills the field with what
//  was chosen.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUITesting
import TUITextInput

@MainActor
@Observable
private final class Cities {
    var matches = ["Paris", "Parma", "Perth"]
    var city = ""
}

private struct CityField: View {
    @Bindable var cities: Cities

    var body: some View {
        VStack(alignment: .leading) {
            TextField("City", text: $cities.city)
                .textInputSuggestions { ForEach(cities.matches, id: \.self) { Text($0) } }
        }
    }
}

@MainActor
@Suite("The highlighted suggestion, when the list changes")
struct SuggestionHighlightFollowsTests {
    /// Opens the menu, puts the highlight on Parma, and changes the list.
    private func choose(after matches: [String]) -> String {
        let cities = Cities()
        let app = TestApp(width: 30, height: 12) { CityField(cities: cities) }
        app.press(.down, times: 2)
        cities.matches = matches
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        return cities.city
    }

    @Test("Return fills the field with the one highlighted, wherever it now is")
    func moved() {
        #expect(choose(after: ["Paris", "Parma", "Perth"]) == "Parma")
        #expect(choose(after: ["Padua", "Paris", "Parma", "Perth"]) == "Parma")
        #expect(choose(after: ["Parma"]) == "Parma")
    }

    @Test("One that has gone leaves none highlighted, and Return fills nothing")
    func gone() {
        #expect(choose(after: ["Padua", "Paris", "Perth"]).isEmpty)
    }
}
