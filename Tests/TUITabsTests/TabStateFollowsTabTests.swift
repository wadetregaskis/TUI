//  🖥️ TUI — A Terminal UI framework for Swift
//  TabStateFollowsTabTests.swift
//
//  A tab view built without a selection selects a tab by its place, and used
//  to keep each tab's state by its place too. Closing the first of three
//  documents then gave the third tab the second's draft, and the second the
//  first's. A tab's state now stays with the tab: with where it is written,
//  and for a loop's tabs with the element's id.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIFoundation
import TUITabs
import TUITesting

/// What the tabs are made from, changed by the test between frames.
@Observable
@MainActor
private final class Documents {
    var names = ["Ann", "Bob", "Cat"]
    var showsWelcome = true
    var selected = "Ann"
}

/// Where each tab's content hands the test its draft, by the tab's name.
@MainActor
private final class Drafts {
    var bindings: [String: Binding<String>] = [:]

    /// Writes `text` into the draft the tab named `name` last handed over.
    func write(_ text: String, into name: String) throws {
        try #require(bindings[name], "the tab \(name) has not been drawn").wrappedValue = text
    }
}

/// A tab's content: a draft kept in `@State`, drawn beside the tab's name.
private struct DraftView: View {
    let name: String
    let drafts: Drafts
    @State private var draft = "blank"

    var body: some View {
        drafts.bindings[name] = $draft
        return Text(verbatim: "\(name) holds \(draft)")
    }
}

/// A tab view without a selection, a tab for each document.
private struct LoopedTabs: View {
    let documents: Documents
    let drafts: Drafts

    var body: some View {
        TabView {
            ForEach(documents.names, id: \.self) { name in
                Tab(name, systemImage: "doc") { DraftView(name: name, drafts: drafts) }
            }
        }
    }
}

/// A tab view without a selection, whose first tab comes and goes.
private struct WelcomeTabs: View {
    let documents: Documents
    let drafts: Drafts

    var body: some View {
        TabView {
            if documents.showsWelcome {
                Tab("Welcome", systemImage: "hand.wave") { DraftView(name: "Welcome", drafts: drafts) }
            }
            Tab("Notes", systemImage: "note") { DraftView(name: "Notes", drafts: drafts) }
            Tab("Tasks", systemImage: "list.bullet") { DraftView(name: "Tasks", drafts: drafts) }
        }
    }
}

/// The looped tabs with a selection, each tab selected by its document's name.
private struct ValuedTabs: View {
    let documents: Documents
    let drafts: Drafts

    var body: some View {
        let documents = self.documents
        return TabView(selection: Binding(get: { documents.selected }, set: { documents.selected = $0 })) {
            ForEach(documents.names, id: \.self) { name in
                Tab(name, value: name) { DraftView(name: name, drafts: drafts) }
            }
        }
    }
}

/// Tabs of different heights, under a line that shows where the tab view ends.
private struct TallAndShortTabs: View {
    let documents: Documents

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TabView {
                ForEach(documents.names, id: \.self) { name in
                    Tab(name, systemImage: "doc") {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(0..<(name == "Ann" ? 6 : 1), id: \.self) { line in
                                Text(verbatim: "\(name) line \(line)")
                            }
                        }
                    }
                }
            }
            Text(verbatim: "END OF TABS")
        }
    }
}

@MainActor
@Suite("A tab's state stays with the tab when the tabs before it change")
struct TabStateFollowsTabTests {

    @Test("Removing the first of a loop's tabs leaves the others their own state")
    func removingALoopedTabKeepsTheOthersState() throws {
        let documents = Documents()
        let drafts = Drafts()
        let app = TestApp(width: 60, height: 10) { LoopedTabs(documents: documents, drafts: drafts) }
        #expect(app.screen.contains("Ann holds blank"), "\(app.screen)")

        // The second of three, by the strip's own key.
        app.press(.right)
        #expect(app.screen.contains("Bob holds blank"), "\(app.screen)")
        try drafts.write("for Bob", into: "Bob")
        #expect(app.screen.contains("Bob holds for Bob"), "\(app.screen)")

        documents.names.removeFirst()
        // Bob's tab is still the one shown, and his draft is in it.
        #expect(app.screen.contains("Bob holds for Bob"), "Bob's tab isn't shown, or lost his draft:\n\(app.screen)")

        // Cat's, one along, took nothing of his.
        app.press(.right)
        #expect(app.screen.contains("Cat holds blank"), "Bob's draft is under Cat's tab:\n\(app.screen)")
    }

    @Test("A tab in an `if` that goes away leaves the tabs after it their own state, and comes back afresh")
    func aTabInAnIfComesAndGoes() throws {
        let documents = Documents()
        let drafts = Drafts()
        let app = TestApp(width: 60, height: 10) { WelcomeTabs(documents: documents, drafts: drafts) }
        #expect(app.screen.contains("Welcome holds blank"), "\(app.screen)")

        app.press(.right)
        try drafts.write("kept", into: "Notes")
        #expect(app.screen.contains("Notes holds kept"), "\(app.screen)")

        documents.showsWelcome = false
        #expect(app.screen.contains("Notes holds kept"), "Notes isn't shown, or lost its draft:\n\(app.screen)")
        app.press(.right)
        #expect(app.screen.contains("Tasks holds blank"), "the tab after took another's state:\n\(app.screen)")
        app.press(.left)

        documents.showsWelcome = true
        // Notes is one along now, and still shown.
        #expect(app.screen.contains("Notes holds kept"), "\(app.screen)")
        // Welcome had gone, so it starts afresh.
        app.press(.left)
        #expect(
            app.screen.contains("Welcome holds blank"), "the tab that came back took another's state:\n\(app.screen)")
    }

    @Test("A tab that takes another's place is measured for itself")
    func aTabInAnothersPlaceIsMeasuredAfresh() {
        let documents = Documents()
        let app = TestApp(width: 60, height: 16) { TallAndShortTabs(documents: documents) }
        app.press(.right)
        #expect(app.screen.contains("Bob line 0"), "\(app.screen)")
        documents.names.removeFirst()

        // What an app that never had the tall tab draws, once its strip has
        // the focus as this one's has.
        let fresh = Documents()
        fresh.names = ["Bob", "Cat"]
        let other = TestApp(width: 60, height: 16) { TallAndShortTabs(documents: fresh) }
        other.press(.right)
        other.press(.left)
        #expect(other.screen.contains("Bob line 0"), "\(other.screen)")

        #expect(
            app.screen.lines == other.screen.lines,
            """
            the tab view kept the removed tab's height under the place it left:
            \(app.screen)
            — and an app that never had it —
            \(other.screen)
            """)
    }

    @Test("The first tab stays shown when another comes in before it, whether or not it was chosen")
    func theFirstTabStaysShown() {
        let documents = Documents()
        documents.showsWelcome = false
        let app = TestApp(width: 60, height: 10) { WelcomeTabs(documents: documents, drafts: Drafts()) }
        #expect(app.screen.contains("Notes holds blank"), "\(app.screen)")
        documents.showsWelcome = true
        #expect(app.screen.contains("Notes holds blank"), "\(app.screen)")
    }

    @Test("Closing the shown tab shows the one that takes its place, or the last one left")
    func closingTheShownTab() {
        let documents = Documents()
        let app = TestApp(width: 60, height: 10) { LoopedTabs(documents: documents, drafts: Drafts()) }
        app.press(.right)
        #expect(app.screen.contains("Bob holds blank"), "\(app.screen)")
        documents.names.remove(at: 1)
        #expect(app.screen.contains("Cat holds blank"), "\(app.screen)")
        documents.names.removeLast()
        #expect(app.screen.contains("Ann holds blank"), "\(app.screen)")
        // Back again, they are not chosen in place of the one shown since.
        documents.names = ["Ann", "Bob", "Cat"]
        #expect(app.screen.contains("Ann holds blank"), "\(app.screen)")
    }

    @Test("A tab with a value keeps its state by its value wherever it moves")
    func valuedTabsKeepTheirStateByValue() throws {
        let documents = Documents()
        let drafts = Drafts()
        let app = TestApp(width: 60, height: 10) { ValuedTabs(documents: documents, drafts: drafts) }
        documents.selected = "Bob"
        #expect(app.screen.contains("Bob holds blank"), "\(app.screen)")
        try drafts.write("for Bob", into: "Bob")

        documents.names.removeFirst()
        #expect(app.screen.contains("Bob holds for Bob"), "\(app.screen)")
        documents.names = ["Cat", "Bob"]
        #expect(app.screen.contains("Bob holds for Bob"), "\(app.screen)")
        documents.selected = "Cat"
        #expect(app.screen.contains("Cat holds blank"), "\(app.screen)")
    }

    @Test("Tabs that do not change keep their state from tab to tab and frame to frame")
    func unchangingTabsKeepTheirState() throws {
        let documents = Documents()
        let drafts = Drafts()
        let app = TestApp(width: 60, height: 10) { WelcomeTabs(documents: documents, drafts: drafts) }
        #expect(app.screen.contains("Welcome holds blank"), "\(app.screen)")
        try drafts.write("first", into: "Welcome")
        app.press(.right)
        try drafts.write("second", into: "Notes")
        app.press(.right)
        #expect(app.screen.contains("Tasks holds blank"), "\(app.screen)")
        app.press(.left)
        #expect(app.screen.contains("Notes holds second"), "\(app.screen)")
        app.press(.left)
        #expect(app.screen.contains("Welcome holds first"), "\(app.screen)")
    }
}
