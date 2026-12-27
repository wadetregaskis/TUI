//  🖥️ TUI — A Terminal UI framework for Swift
//  ImplicitTabHiddenTests.swift
//
//  A tab view built without a selection, whose shown tab is hidden: it shows
//  the next tab from where that one was, as it does when the tab is taken out
//  of its tabs. It showed the first.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIFoundation
import TUITabs
import TUITesting

@Observable
@MainActor
private final class Mailbox {
    var hidesDrafts = false
}

private struct Mail: View {
    let mailbox: Mailbox
    var firstIsDisabled = false

    var body: some View {
        TabView {
            Tab("Inbox", systemImage: "tray") { Text("inbox page") }.disabled(firstIsDisabled)
            Tab("Drafts", systemImage: "doc") { Text("drafts page") }.hidden(mailbox.hidesDrafts)
            Tab("Sent", systemImage: "paperplane") { Text("sent page") }
        }
    }
}

@MainActor
@Suite("Hiding the shown tab of a tab view without a selection")
struct ImplicitTabHiddenTests {
    @Test("It shows the next tab, and stays there when the tab comes back", arguments: [false, true])
    func hidingShowsTheNeighbour(firstIsDisabled: Bool) throws {
        let mailbox = Mailbox()
        let app = TestApp(width: 50, height: 10) { Mail(mailbox: mailbox, firstIsDisabled: firstIsDisabled) }
        try app.click("Drafts")
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("drafts page"))
        mailbox.hidesDrafts = true
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("sent page"), "\(app.screen)")
        #expect(!app.screen.contains("inbox page"))
        mailbox.hidesDrafts = false
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("sent page"), "\(app.screen)")
    }
}
