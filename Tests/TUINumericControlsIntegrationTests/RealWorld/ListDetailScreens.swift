//  🖥️ TUI — A Terminal UI framework for Swift
//  ListDetailScreens.swift
//
//  Real-world screens: a list beside its detail. A List in a NavigationSplitView's
//  sidebar choosing what its detail shows, a long sidebar whose last row must
//  be reachable, and three columns. The detail must follow the selection, and
//  the columns must not overlap or leave the screen at any size: too narrow
//  for them side by side, the split is a stack.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
import TUILists
import TUINavigation
import TUITesting
import TUITestSupport

private struct Contact: Identifiable, Hashable, Sendable {
    let id: Int
    var name: String { "Contact \(id)" }
    var phone: String { "555-01\(id < 10 ? "0" : "")\(id)" }
}

/// Contacts in a sidebar list, the chosen one's card in the detail.
private struct ContactsPage: View {
    let count: Int
    @State private var selection: Int?

    var body: some View {
        NavigationSplitView {
            List((1...count).map(Contact.init), selection: $selection) { contact in
                Text("#\(contact.id)")
            }
            .focusID("contacts")
        } detail: {
            if let selection {
                VStack(alignment: .leading) {
                    Text("Card of Contact \(selection)").bold()
                    Text("Phone: \(Contact(id: selection).phone)")
                    Button("Call") {}.focusID("call")
                }
            } else {
                Text("No contact chosen")
            }
        }
    }
}

/// Mailboxes, the messages in the chosen one, and the chosen message.
private struct MailPage: View {
    @State private var mailbox: String? = "Inbox"
    @State private var message: Int?

    var body: some View {
        NavigationSplitView {
            List(["Inbox", "Sent", "Archive"], id: \.self, selection: $mailbox) { Text($0) }
                .focusID("mailboxes")
        } content: {
            List(1...(mailbox == "Inbox" ? 30 : 4), id: \.self, selection: $message) { Text("M\($0)") }
                .focusID("messages")
        } detail: {
            Text(message.map { "Reading mail \($0)" } ?? "Nothing to read")
        }
    }
}

@MainActor
@Suite("Real world: a list beside its detail")
struct ListDetailScreens {
    @Test("Choosing a contact with Down shows its card in the detail", arguments: TerminalSize.all)
    func detailFollowsSelection(size: TerminalSize) {
        let app = TestApp(width: size.width, height: size.height) { ContactsPage(count: 8) }
        LayoutSanity.check(app, "launch")
        for _ in 0..<4 where app.focusedID != "contacts" { app.press(.tab) }
        #expect(app.focusedID == "contacts")
        app.press(.down)
        app.press(.down)
        app.press(.enter)
        LayoutSanity.check(app, "a contact chosen")
        if size.width >= 40 {
            #expect(app.screen.contains("Card of"), "the detail does not show the card:\n\(app.screen)")
        }
    }

    @Test("A sidebar of 60 contacts: End reaches the last, the wheel too", arguments: TerminalSize.all)
    func longSidebar(size: TerminalSize) {
        let app = TestApp(width: size.width, height: size.height) { ContactsPage(count: 60) }
        for _ in 0..<4 where app.focusedID != "contacts" { app.press(.tab) }
        LayoutSanity.reach("#60", in: app, by: .end, limit: 2)
        let wheeled = TestApp(width: size.width, height: size.height) { ContactsPage(count: 60) }
        LayoutSanity.reach("#60", in: wheeled, by: .wheelDown(over: "#1"), limit: 80)
    }

    @Test("Three columns: Tab reaches each, the long middle one scrolls to its end", arguments: TerminalSize.all)
    func threeColumns(size: TerminalSize) {
        // Under 80 columns the horizontal size class is compact, from the
        // terminal's size, and the split collapses into a stack, as on an
        // iPhone. `threeColumnsSideBySide` holds the columns side by side
        // there, in a regular class.
        threeColumns(size: size, regular: false)
    }

    @Test("Three columns side by side in a regular class, at 40 columns", arguments: [TerminalSize(width: 40, height: 12)])
    func threeColumnsSideBySide(size: TerminalSize) {
        threeColumns(size: size, regular: true)
    }

    /// Tab reaches each column of the mail page at `size`, its size classes
    /// regular or the terminal's, and End the long middle one's last row.
    private func threeColumns(size: TerminalSize, regular: Bool) {
        let app = TestApp(width: size.width, height: size.height) {
            if regular { MailPage().inRegularSizeClasses() } else { MailPage() }
        }
        LayoutSanity.check(app, "launch")
        var seen: Set<String> = []
        for step in 0..<6 {
            if let focused = app.focusedID { seen.insert(focused) }
            app.press(.tab)
            LayoutSanity.check(app, "Tab ×\(step + 1)")
        }
        if size.width < 32 || (!regular && size.width < 80) {
            // Too narrow for three columns side by side, or horizontally
            // compact, the split is a stack with the mailboxes on top, and
            // choosing one shows its messages. Before, the columns drew 32
            // wide, and Tab reached a divider past the screen's edge.
            for _ in 0..<6 where app.focusedID != "mailboxes" { app.press(.tab) }
            app.press(.enter)
            LayoutSanity.check(app, "a mailbox chosen")
            for _ in 0..<6 where app.focusedID != "messages" { app.press(.tab) }
            if let focused = app.focusedID { seen.insert(focused) }
        }
        #expect(seen.isSuperset(of: ["mailboxes", "messages"]), "Tab visited only \(seen.sorted())")
        for _ in 0..<6 where app.focusedID != "messages" { app.press(.tab) }
        LayoutSanity.reach("M30", in: app, by: .end, limit: 2)
    }
}
