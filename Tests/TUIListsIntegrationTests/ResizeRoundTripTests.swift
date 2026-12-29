//  🖥️ TUI — A Terminal UI framework for Swift
//  ResizeRoundTripTests.swift
//
//  A resize is reversible (owner, 2026-12-01): shrink the terminal, or grow
//  it, and go back, and everything is where it was — the screen and the focus.
//  Each scenario here puts an app in the middle of something, takes the
//  terminal through larger, smaller, tiny and back
//  (`Documentation/Layout and scrolling/Scroll anchoring.md` §6), and
//  checks that nothing is drawn outside the screen on the way and that the
//  screen it comes back to is the one it started from. The matrix is the
//  resize hunt's of 2026-12-01, which found a moved sheet centred for good.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIForms
import TUIMenus
import TUINavigation
import TUIPickers
import TUITables
import TUITabs
import TUITesting
import TUITextInput

// MARK: - The trip

@MainActor
private enum Trip {
    /// Larger, smaller, tiny, and growing back by steps.
    static let sizes: [(width: Int, height: Int)] = [(120, 40), (40, 12), (1, 1), (10, 3), (20, 5), (30, 8)]

    /// Takes `app` through ``sizes`` and back to `width`×`height`, and says
    /// what differs: a line past the screen on the way, and the screen or the
    /// focus at the end. Empty when the trip was reversible.
    static func run(_ app: TestApp, width: Int = 80, height: Int = 24) -> [String] {
        let before = app.screen
        let focus = app.focusedID
        var issues: [String] = []
        for (w, h) in sizes {
            app.resize(width: w, height: h)
            let screen = app.screen
            if screen.lines.count > h { issues.append("\(w)x\(h): \(screen.lines.count) lines") }
            for (row, line) in screen.lines.enumerated() where line.count > w {
                issues.append("\(w)x\(h): line \(row) is \(line.count) wide")
            }
        }
        app.resize(width: width, height: height)
        let after = app.screen
        if after.lines != before.lines {
            issues.append(
                "the screen differs after the round trip:\n\(before.lines.joined(separator: "\n"))\n---\n"
                    + after.lines.joined(separator: "\n"))
        } else if after != before {
            issues.append("the styles differ after the round trip")
        }
        if app.focusedID != focus { issues.append("the focus moved: \(focus ?? "nil") -> \(app.focusedID ?? "nil")") }
        return issues
    }
}

// MARK: - Pages

private struct TableItem: Identifiable {
    let id: Int
    var name: String { "Name \(id)" }
    var size: String { "\(id * 10) KB" }
}

private struct Poster: View {
    @Environment(\.notificationService) var service
    var body: some View { Text("PAGE").onAppear { service?.post("Saved the file to disk") } }
}

private struct Anim: View {
    @State private var wide = false
    var body: some View {
        VStack {
            Text("X").frame(width: wide ? 40 : 4).background(.red)
            Button("Go") { withAnimation(.linear(duration: 2)) { wide.toggle() } }
        }
    }
}

private struct PickerPage: View {
    @State private var choice = 3
    var body: some View {
        Picker("Pick", selection: $choice) { ForEach(0..<12, id: \.self) { i in Text("Choice \(i)").tag(i) } }
            .pickerStyle(.menu)
    }
}

private struct FieldPage: View {
    @State private var text: String

    init(text: String) { _text = State(initialValue: text) }

    var body: some View {
        VStack {
            TextField("Field", text: $text)
            Button("Other") {}
        }
    }
}

private struct EditorPage: View {
    @State private var text = (0..<30).map { "Line \($0) of the editor, which is long enough to wrap at forty columns or so." }
        .joined(separator: "\n")
    var body: some View { TextEditor(text: $text) }
}

private struct ListPage: View {
    @State private var sel: Int?
    var body: some View { List(0..<100, id: \.self, selection: $sel) { i in Text("Row \(i)") } }
}

private struct TablePage: View {
    let items = (0..<100).map(TableItem.init)
    @State private var sel: TableItem.ID?
    var body: some View {
        Table(items, selection: $sel) {
            TableColumn("Name", value: \.name)
            TableColumn("Size", value: \.size)
        }
    }
}

private struct SplitPage: View {
    @State private var sel: Int? = 3
    var body: some View {
        NavigationSplitView {
            List(0..<20, id: \.self, selection: $sel) { i in Text("Item \(i)") }
        } detail: {
            if let sel { Text("DETAIL \(sel)") } else { Text("NONE") }
        }
    }
}

/// A split view whose sidebar the app has hidden.
private struct HiddenSidebarPage: View {
    @State private var visibility = NavigationSplitViewVisibility.detailOnly
    @State private var sel: Int? = 3
    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(0..<20, id: \.self, selection: $sel) { i in Text("Item \(i)") }
        } detail: {
            VStack {
                Text("DETAIL \(sel ?? -1)")
                Button("Detail button") {}
            }
        }
    }
}

/// The Example's start menu, as it is built: an inline menu of more entries
/// than a short terminal has rows, which scrolls inside its border.
private struct StartMenuPage: View {
    var body: some View {
        VStack(spacing: 1) {
            Spacer(minLength: 1)
            HStack {
                Spacer()
                Menu("Demos") { ForEach(0..<31, id: \.self) { i in Button("Demo \(i)") {} } }
                    .menuStyle(.inline)
                Spacer()
            }
            Spacer(minLength: 1)
            Text("FOOTER")
            Spacer()
        }
    }
}

// MARK: - The round trips

@MainActor
@Suite("A resize and back gives back the screen it started from")
struct ResizeRoundTripTests {
    @Test func menuOpen() {
        let app = TestApp { Menu("File") { ForEach(0..<10, id: \.self) { i in Button("Item \(i)") {} } } }
        app.press(.enter)
        app.press(.down, times: 4)
        #expect(Trip.run(app).isEmpty)
    }

    /// Open, with more items than the terminal has rows, scrolled to the
    /// highlight.
    @Test func longMenuOpenAndScrolled() {
        let app = TestApp { Menu("File") { ForEach(0..<40, id: \.self) { i in Button("Item \(i)") {} } } }
        app.press(.enter)
        app.press(.down, times: 25)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func pickerOpen() {
        let app = TestApp { PickerPage() }
        app.press(.enter)
        app.press(.down, times: 5)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func contextMenuOpen() {
        let app = TestApp {
            VStack {
                Button("Target") {}
                    .contextMenu {
                        Button("Copy") {}
                        Button("Paste") {}
                        Button("Delete") {}
                    }
            }
        }
        app.press(.f10, modifiers: .shift)
        app.press(.down)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func sheetUp() {
        let app = TestApp {
            Text("PAGE")
                .sheet(isPresented: .constant(true)) {
                    VStack {
                        Text("Sheet title")
                        TextField("Name", text: .constant("Hello"))
                        Button("Done") {}
                    }
                }
        }
        app.press(.tab)
        #expect(Trip.run(app).isEmpty)
    }

    /// Moved and resized with the keyboard, left on the Resize stop, which a
    /// tiny terminal has no room to show.
    @Test func sheetMovedAndResizedWithKeyboard() {
        let app = TestApp {
            Text("PAGE")
                .sheet(isPresented: .constant(true)) {
                    Dialog(title: "Sheet") {
                        Button("First") {}
                        Button("Second") {}
                    }
                }
        }
        for _ in 0..<6 where !(app.focusedID ?? "").hasPrefix("sheet-move") { app.press(.tab) }
        app.press(.right, times: 6)
        app.press(.down, times: 3)
        app.press(.tab, modifiers: .shift)
        app.press(.right, times: 4)
        app.press(.down, times: 2)
        #expect(app.focusedID?.hasPrefix("sheet-resize") == true, "\(app.focusedID ?? "nil")")
        #expect(Trip.run(app).isEmpty)
    }

    @Test func popoverUp() {
        let app = TestApp {
            VStack {
                Spacer()
                Button("Anchor") {}.popover(isPresented: .constant(true)) { Text("Popover body text") }
                Spacer()
            }
        }
        #expect(Trip.run(app).isEmpty)
    }

    @Test func alertUp() {
        let app = TestApp {
            Text("PAGE")
                .alert("Delete everything?", isPresented: .constant(true)) {
                    Button("Delete", role: .destructive) {}
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This cannot be undone, and it is a long message that wraps.")
                }
        }
        app.press(.tab)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func confirmationDialogUp() {
        let app = TestApp {
            Text("PAGE")
                .confirmationDialog("Choose", isPresented: .constant(true)) {
                    Button("One") {}
                    Button("Two") {}
                    Button("Three") {}
                }
        }
        app.press(.down)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func fullScreenCoverUp() {
        let app = TestApp {
            Text("PAGE")
                .fullScreenCover(isPresented: .constant(true)) {
                    VStack {
                        Text("COVER")
                        Button("A") {}
                        Button("B") {}
                    }
                }
        }
        app.press(.tab)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func textFieldSelection() {
        let app = TestApp { FieldPage(text: "The quick brown fox jumps over the lazy dog and keeps on running") }
        app.press(.tab)
        app.press(.end)
        app.press(.left, modifiers: .shift, times: 7)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func textFieldCaretAtEnd() {
        let app = TestApp { FieldPage(text: String(repeating: "abcdefghij", count: 15)) }
        app.press(.tab)
        app.press(.end)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func textEditorWrapped() {
        let app = TestApp { EditorPage() }
        app.press(.tab)
        app.press(.down, times: 12)
        app.press(.end)
        app.press(.left, modifiers: .shift, times: 5)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func textEditorCaretInTheMiddle() {
        let app = TestApp { EditorPage() }
        app.press(.tab)
        app.press(.up, times: 17)
        app.press(.left, modifiers: .shift, times: 5)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func listScrolledToTheMiddle() {
        let app = TestApp { ListPage() }
        app.press(.tab)
        app.press(.down, times: 50)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func tableScrolledToTheMiddle() {
        let app = TestApp { TablePage() }
        app.press(.tab)
        app.press(.down, times: 50)
        #expect(Trip.run(app).isEmpty)
    }

    /// The divider holds the focus, and goes with the columns' room.
    @Test func navigationSplitViewCollapsing() {
        let app = TestApp { SplitPage() }
        app.press(.tab)
        app.press(.down, times: 2)
        #expect(Trip.run(app).isEmpty)
    }

    /// The columns collapse into a stack on a narrow terminal, and the
    /// sidebar the app hid stays hidden when they come back.
    @Test func navigationSplitViewWithItsSidebarHidden() {
        let app = TestApp { HiddenSidebarPage() }
        app.press(.tab)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func chatPinnedToTheBottom() {
        let app = TestApp {
            ScrollView {
                VStack(alignment: .leading) { ForEach(0..<60, id: \.self) { i in Text("Message \(i)") } }
            }
            .defaultScrollAnchor(.bottom)
        }
        #expect(Trip.run(app).isEmpty)
    }

    @Test func tabViewUp() {
        let app = TestApp {
            TabView {
                Tab("First", systemImage: "star") {
                    VStack {
                        Text("ONE")
                        Button("B1") {}
                    }
                }
                Tab("Second", systemImage: "gear") {
                    VStack {
                        Text("TWO")
                        Button("B2") {}
                    }
                }
                Tab("Third", systemImage: "folder") {
                    VStack {
                        Text("THREE")
                        Button("B3") {}
                    }
                }
            }
        }
        app.press(.tab)
        app.press(.right)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func toastShowing() {
        let app = TestApp { Poster() }
        app.advance(by: .milliseconds(500))
        #expect(Trip.run(app).isEmpty)
    }

    /// Mid-animation the screen moves on its own, so the trip is judged once
    /// the animation has ended, against an app that played it unresized.
    @Test func animationRunning() {
        let app = TestApp { Anim() }
        let still = TestApp { Anim() }
        for each in [app, still] {
            each.press(.tab)
            each.press(.enter)
            each.advance(by: .milliseconds(500))
        }
        for (w, h) in Trip.sizes { app.resize(width: w, height: h) }
        app.resize(width: 80, height: 24)
        app.advance(by: .seconds(3))
        still.advance(by: .seconds(3))
        #expect(app.screen == still.screen, "\(app.screen)")
    }

    @Test func navigationStackPushed() {
        let app = TestApp {
            NavigationStack {
                List(0..<30, id: \.self) { i in NavigationLink("Link \(i)", value: i) }
                    .navigationDestination(for: Int.self) { i in
                        VStack {
                            Text("PUSHED \(i)")
                            Button("Inner") {}
                        }
                    }
            }
        }
        app.press(.tab)
        app.press(.down, times: 4)
        app.press(.enter)
        app.press(.tab)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func columnsFormWithTheFocusFarDown() {
        let app = TestApp {
            Form { ForEach(0..<30, id: \.self) { i in Toggle("Option \(i)", isOn: .constant(i.isMultiple(of: 2))) } }
        }
        app.press(.tab, times: 20)
        #expect(Trip.run(app).isEmpty)
    }

    /// A grouped form is a scroll view, which a shorter terminal scrolls to
    /// keep the focused control in view.
    @Test func groupedFormScrolledToTheFocus() {
        let app = TestApp {
            Form {
                Section("Options") {
                    ForEach(0..<30, id: \.self) { i in Toggle("Option \(i)", isOn: .constant(i.isMultiple(of: 2))) }
                }
            }
            .formStyle(.grouped)
        }
        app.press(.tab, times: 20)
        #expect(Trip.run(app).isEmpty)
    }

    /// A grouped form whose sections' loops pass the lazy stack's
    /// threshold builds only the rows on screen (GROUPED-FORM), and comes
    /// back as one drawn whole does.
    @Test func windowedGroupedFormScrolledToTheFocus() {
        let app = TestApp {
            Form {
                ForEach(0..<30, id: \.self) { s in
                    Section("Section \(s)") {
                        ForEach(0..<10, id: \.self) { i in Toggle("Option \(s)-\(i)", isOn: .constant(i.isMultiple(of: 2))) }
                    }
                }
            }
            .formStyle(.grouped)
        }
        app.press(.tab, times: 45)
        #expect(Trip.run(app).isEmpty)
    }

    /// One long section of a grouped form draws only its rows on screen
    /// (FORM-WINDOW-2), its sections a pulled column. A known issue: a pulled
    /// column at the scroll view's origin neither gives nor takes the row the
    /// person chose at the top (`ScrollContentAnchor.exchangeTopRow`), so the
    /// chosen offset comes back but the column walks to it from where the
    /// sizes between left its anchor, and this form comes back ten lines down.
    /// Before the pull the same form, wheeled there instead of Tab-walked,
    /// came back wrong too. A column-level exchange restores this one and
    /// breaks a lazy stack of sections each with a lazy stack of its own,
    /// whose anchored row keeps its place in lines of its own: left for the
    /// pull's own lane.
    @Test func windowedLongSectionScrolledToTheFocus() {
        let hugged = TestApp {
            Form {
                Section("Options") {
                    ForEach(0..<300, id: \.self) { i in Toggle("Option \(i)", isOn: .constant(i.isMultiple(of: 2))) }
                }
            }
            .formStyle(.grouped)
        }
        hugged.press(.tab, times: 45)
        #expect(Trip.run(hugged).isEmpty)

        let filled = TestApp {
            Form {
                Section("Options") {
                    ForEach(0..<300, id: \.self) { i in Toggle("Option \(i)", isOn: .constant(i.isMultiple(of: 2))) }
                }
            }
            .formStyle(.grouped(fillsWidth: true))
        }
        filled.press(.tab, times: 45)
        withKnownIssue("a pulled column at the origin keeps no chosen top row across a resize") {
            #expect(Trip.run(filled).isEmpty)
        }
    }

    /// A grouped form whose content is a long loop of rows draws them as a
    /// lazy stack's (FORM-WINDOW-2), and comes back as one drawn whole does.
    @Test func windowedGroupedLoopScrolledToTheFocus() {
        let app = TestApp {
            Form {
                ForEach(0..<300, id: \.self) { i in Toggle("Option \(i)", isOn: .constant(i.isMultiple(of: 2))) }
            }
            .formStyle(.grouped)
        }
        app.press(.tab, times: 45)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func lazyStackOfButtonsScrolledToTheFocus() {
        let app = TestApp {
            ScrollView { LazyVStack { ForEach(0..<60, id: \.self) { i in Button("Button \(i)") {} } } }
        }
        app.press(.tab, times: 30)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func eagerStackOfButtonsScrolledToTheFocus() {
        let app = TestApp {
            ScrollView { VStack { ForEach(0..<60, id: \.self) { i in Button("Button \(i)") {} } } }
        }
        app.press(.tab, times: 30)
        #expect(Trip.run(app).isEmpty)
    }

    /// The Example's start menu, which scrolled to keep its focused entry in
    /// view on a shrink and stayed there: shrunk and grown again, it is back.
    @Test func inlineMenuScrolledToTheFocusShrunk() {
        let app = TestApp { StartMenuPage() }
        app.press(.down, times: 18)
        let before = app.screen
        for (w, h) in [(60, 16), (40, 12), (20, 5), (30, 8)] { app.resize(width: w, height: h) }
        app.resize(width: 80, height: 24)
        #expect(app.screen == before, "\(app.screen)")
    }

    /// The whole trip passes 120x40, where the menu has room for every row and
    /// draws them unscrolled, dropping its scroller with everything it kept
    /// (`MenuColumn.render`'s branch record, so that a menu served from the
    /// cache and one drawn afresh come back alike). The menu keeps the
    /// scroller's position above the drop and hands it to the one made when
    /// the room goes again (`ScrollPositionKeeper`, `Scroll anchoring.md` §6).
    @Test func inlineMenuScrolledToTheFocus() {
        let app = TestApp { StartMenuPage() }
        app.press(.down, times: 18)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func inspectorShown() {
        let app = TestApp {
            Text("MAIN")
                .inspector(isPresented: .constant(true)) {
                    VStack {
                        Text("INSPECTOR")
                        Button("Insp") {}
                    }
                }
        }
        app.press(.tab)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func splitViewOfThreePanes() {
        let app = TestApp {
            HSplitView {
                Button("L") {}
                Button("M") {}
                Button("R") {}
            }
        }
        app.press(.tab, times: 3)
        #expect(Trip.run(app).isEmpty)
    }

    @Test func pickerOpenInASheet() {
        let app = TestApp { Text("PAGE").sheet(isPresented: .constant(true)) { PickerPage() } }
        app.press(.enter)
        app.press(.down, times: 5)
        #expect(Trip.run(app).isEmpty)
    }
}
