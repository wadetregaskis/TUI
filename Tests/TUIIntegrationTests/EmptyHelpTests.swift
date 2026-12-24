//  🖥️ TUI — A Terminal UI framework for Swift
//  EmptyHelpTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
import TUIChrome
import TUIFoundation
import TUITesting

/// What a view's help says, which a test changes.
@MainActor @Observable
private final class Words {
    var text = ""
}

private struct Helped: View {
    let words: Words
    var trigger = TooltipTrigger.automatic

    var body: some View {
        VStack {
            Text("Target").help(words.text)
            Spacer()
        }
        .tooltips(trigger)
    }
}

@MainActor
@Suite("Empty help is no help")
struct EmptyHelpTests {
    @Test("Nothing is drawn for it, under the pointer or with every tooltip shown", arguments: [TooltipTrigger.automatic, .always])
    func drawsNothing(trigger: TooltipTrigger) throws {
        let app = TestApp(width: 40, height: 10) { Helped(words: Words(), trigger: trigger) }
        try app.hover(over: "Target")
        app.advance(by: .seconds(2))
        #expect(app.screen.text.filter { !$0.isWhitespace } == "Target", "\(app.screen)")
    }

    @Test("Given words while the pointer rests there, it shows them, and goes when they do")
    func wordsComeAndGo() throws {
        let words = Words()
        let app = TestApp(width: 40, height: 10) { Helped(words: words) }
        try app.hover(over: "Target")
        app.advance(by: .seconds(2))
        words.text = "Some help"
        app.advance(by: .seconds(1))
        #expect(app.screen.contains("Some help"), "\(app.screen)")
        words.text = ""
        app.advance(by: .seconds(1))
        #expect(app.screen.text.filter { !$0.isWhitespace } == "Target", "\(app.screen)")
    }
}
