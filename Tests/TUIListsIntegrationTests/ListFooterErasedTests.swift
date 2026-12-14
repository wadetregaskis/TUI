//  🖥️ TUI — A Terminal UI framework for Swift
//  ListFooterErasedTests.swift
//
//  A `List`'s footer is erased (`ListFooter`), so a list with a footer is the
//  same type as one without, and so is a list with a footer of another type.
//  Where they were three types, a view that chose among them drew three views,
//  each at a place of its own; now it is one list at one place, which gains a
//  footer, changes the footer's type and loses it again, and the footer's
//  state goes and comes with the footer.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
import TUIApp
import TUILists
import TUITesting
import TUIView

/// Which footer the list has, written by a test.
@MainActor
@Observable
private final class FooterChoice {
    var mode = 0
}

/// The times the stateful footer appeared. A global, so the footer holds
/// nothing that compares unequal.
@MainActor private var appearances = 0

/// A 60 Hz timeline, so the plain memo takes the list beside it.
private struct Loop: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            Color.clear.onChange(of: timeline.date) { _, _ in }
        }
        .frame(width: 1, height: 1)
    }
}

/// A footer with state of its own, counting its appearances.
private struct CountingFooter: View {
    @State private var count = 0
    var body: some View {
        Text(verbatim: "count \(count)")
            .onAppear {
                appearances += 1
                count += 1
            }
    }
}

private struct Page: View {
    let choice: FooterChoice
    let timeline: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if timeline { Loop() }
            list.frame(width: 30, height: 8)
        }
    }

    /// One list, whichever footer it has: the same type every way.
    private var list: List<Never, ForEach<[String], String, Text>> {
        let rows = { ForEach(["alpha", "bravo", "charlie"], id: \.self) { Text(verbatim: $0) } }
        return switch choice.mode {
        case 1: List(content: rows) { CountingFooter() }
        case 2: List(content: rows) { Text("plain foot") }
        default: List(content: rows)
        }
    }
}

@MainActor
@Suite("One List gains, changes and loses its footer", .serialized)
struct ListFooterErasedTests {
    @Test("The footer's state goes and comes with it", arguments: [false, true])
    func footerComesAndGoes(timeline: Bool) {
        appearances = 0
        let choice = FooterChoice()
        let app = TestApp(width: 34, height: 10) { Page(choice: choice, timeline: timeline) }
        _ = app.screen
        app.advance(by: .milliseconds(100))

        choice.mode = 1
        app.advance(by: .milliseconds(300))
        #expect(app.screen.contains("count 1"), "\(app.screen)")

        choice.mode = 2
        app.advance(by: .milliseconds(100))
        #expect(app.screen.contains("plain foot"), "\(app.screen)")
        #expect(!app.screen.contains("count"), "\(app.screen)")

        // Back again: a new footer, whose state starts afresh.
        choice.mode = 1
        app.advance(by: .milliseconds(100))
        #expect(app.screen.contains("count 1"), "\(app.screen)")
        #expect(appearances == 2)

        choice.mode = 0
        app.advance(by: .milliseconds(100))
        #expect(!app.screen.contains("count"), "\(app.screen)")
        #expect(!app.screen.contains("plain foot"), "\(app.screen)")
        #expect(app.screen.contains("charlie"), "\(app.screen)")
    }
}
