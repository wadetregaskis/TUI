//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewPageTurnFromInsideTests.swift
//
//  A paging tab view's ← and → from inside its page: an arrow the focused
//  control lets go turns the page, with the dots hidden or shown.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUINumericControls
import TUITabs
import TUITesting
import TUITextInput

/// The page the tab view shows, and the buttons pressed, read by the tests.
@Observable
private final class PagerLog: @unchecked Sendable {
    var page = 0
    var pressed: [String] = []
}

/// What a page holds besides its title.
private enum PageHolds {
    case button, twoButtons, field, slider, nothing
}

/// Pages holding what `holds` says, in the paging style.
private struct InsidePager: View {
    let log: PagerLog
    let holds: [PageHolds]
    var indexDisplayMode = PageTabViewStyle.IndexDisplayMode.never
    var disabledPages: Set<Int> = []

    @State private var text = "abc"
    @State private var value = 0.5

    var body: some View {
        @Bindable var log = log
        TabView(selection: $log.page) {
            ForEach(holds.indices, id: \.self) { index in
                Tab("Title\(index)", value: index) {
                    VStack {
                        Text("PAGE \(index)")
                        controls(holds[index], index)
                    }
                }
                .disabled(disabledPages.contains(index))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: indexDisplayMode))
    }

    @ViewBuilder
    private func controls(_ holds: PageHolds, _ index: Int) -> some View {
        switch holds {
        case .button:
            Button("Go\(index)") { log.pressed.append("Go\(index)") }
        case .twoButtons:
            HStack {
                Button("A\(index)") { log.pressed.append("A\(index)") }
                Button("B\(index)") { log.pressed.append("B\(index)") }
            }
        case .field:
            TextField("Name", text: $text)
        case .slider:
            Slider(value: $value)
        case .nothing:
            EmptyView()
        }
    }
}

@MainActor
@Suite("A paging tab view turns its page with an arrow the focused control on it lets go")
struct TabViewPageTurnFromInsideTests {
    private func app(_ pager: InsidePager) -> TestApp {
        TestApp(width: 40, height: 8) { pager }
    }

    /// Brings the focus to the first control, by Tab where the first did not
    /// take it by itself.
    private func enter(_ app: TestApp) {
        if app.focusedID == nil { app.press(.tab) }
    }

    /// Presses Return, and answers which button it pressed.
    private func pressedByReturn(_ app: TestApp, _ log: PagerLog) -> String? {
        let before = log.pressed.count
        app.press(.enter)
        return log.pressed.count > before ? log.pressed.last : nil
    }

    @Test("→ from a button turns the page, and the focus lands on the new page's first control")
    func buttonTurnsThePage() {
        let log = PagerLog()
        let app = app(InsidePager(log: log, holds: [.twoButtons, .twoButtons, .button]))
        enter(app)
        #expect(pressedByReturn(app, log) == "A0")
        app.press(.tab)
        #expect(pressedByReturn(app, log) == "B0")
        app.press(.right)
        #expect(log.page == 1)
        #expect(app.screen.contains("PAGE 1"), "\(app.screen.text)")
        #expect(pressedByReturn(app, log) == "A1", "the focus did not land on the new page's first control")
        app.press(.left)
        #expect(log.page == 0)
        #expect(pressedByReturn(app, log) == "A0")
    }

    @Test("A text field keeps its arrows, and the page stays", arguments: [false, true])
    func textFieldKeepsTheArrows(atTheEnd: Bool) {
        let log = PagerLog()
        let app = app(InsidePager(log: log, holds: [.field, .button]))
        enter(app)
        #expect(app.focusedID != nil)
        // At the end of its text as well as within it: a field takes the
        // arrow even where its caret cannot move.
        app.press(atTheEnd ? .end : .home)
        app.press(.right, times: atTheEnd ? 1 : 2)
        app.press(.left)
        #expect(log.page == 0, "a text field's arrow turned the page")
    }

    @Test("A horizontal slider keeps its arrows, and the page stays")
    func sliderKeepsTheArrows() {
        let log = PagerLog()
        let app = app(InsidePager(log: log, holds: [.slider, .button]))
        enter(app)
        #expect(app.focusedID != nil)
        app.press(.right, times: 3)
        app.press(.left)
        #expect(log.page == 0, "a slider's arrow turned the page")
    }

    @Test("The first and the last page stop the arrows, which the page still takes")
    func endsStop() {
        let log = PagerLog()
        let app = app(InsidePager(log: log, holds: [.twoButtons, .twoButtons]))
        enter(app)
        app.press(.left)
        #expect(log.page == 0)
        #expect(pressedByReturn(app, log) == "A0", "← at the first page moved the focus")
        app.press(.right, times: 3)
        #expect(log.page == 1)
        #expect(pressedByReturn(app, log) == "A1", "→ at the last page moved the focus")
    }

    @Test("The arrows step over a disabled page")
    func disabledPageIsSteppedOver() {
        let log = PagerLog()
        let app = app(InsidePager(log: log, holds: [.button, .button, .button], disabledPages: [1]))
        enter(app)
        app.press(.right)
        #expect(log.page == 2)
        #expect(pressedByReturn(app, log) == "Go2")
    }

    @Test("The selection binding follows the turns, and turns the page the arrows then turn from")
    func bindingFollows() {
        let log = PagerLog()
        let app = app(InsidePager(log: log, holds: [.button, .button, .button]))
        enter(app)
        app.press(.right)
        #expect(log.page == 1)
        log.page = 0
        #expect(app.screen.contains("PAGE 0"), "\(app.screen.text)")
        enter(app)
        app.press(.right, times: 2)
        #expect(log.page == 2)
    }

    @Test("A disabled tab view turns nothing")
    func disabledTabView() {
        let log = PagerLog()
        let app = TestApp(width: 40, height: 8) {
            InsidePager(log: log, holds: [.button, .button]).disabled(true)
        }
        app.press(.tab)
        #expect(app.focusedID == nil, "focused \(String(describing: app.focusedID))")
        app.press(.right)
        #expect(log.page == 0)
    }

    @Test("Hidden, the dots are not drawn while a control on the page has the focus")
    func neverDrawsNoDots() {
        let log = PagerLog()
        let app = app(InsidePager(log: log, holds: [.button, .button]))
        enter(app)
        app.press(.right)
        #expect(log.page == 1)
        #expect(!app.screen.contains("●") && !app.screen.contains("○"), "\(app.screen.text)")
    }

    @Test("Turning onto a page with nothing to focus gives the focus to the tab view, which turns on")
    func emptyPageTakesTheTabView() {
        let log = PagerLog()
        let app = app(InsidePager(log: log, holds: [.button, .nothing, .button]))
        enter(app)
        app.press(.right)
        #expect(log.page == 1)
        #expect(app.focusedID != nil, "the focus left the pages")
        #expect(app.screen.contains("○ ● ○"), "the tab view's focus is not drawn:\n\(app.screen.text)")
        app.press(.right)
        #expect(log.page == 2)
        #expect(pressedByReturn(app, log) == "Go2", "the focus did not move onto the new page's control")
    }

    @Test(
        "With the dots shown the arrows turn the page from inside it too",
        arguments: [PageTabViewStyle.IndexDisplayMode.automatic, .always])
    func dotsShownTurnFromInside(mode: PageTabViewStyle.IndexDisplayMode) {
        let log = PagerLog()
        let app = app(InsidePager(log: log, holds: [.twoButtons, .twoButtons, .nothing], indexDisplayMode: mode))
        enter(app)
        #expect(pressedByReturn(app, log) == "A0")
        app.press(.right)
        #expect(log.page == 1)
        #expect(pressedByReturn(app, log) == "A1")
        #expect(app.screen.contains("○ ● ○"), "\(app.screen.text)")
        // Onto a page with nothing to focus: the dots take the focus, as a
        // control's page turning away from under it gives it to them.
        app.press(.right)
        #expect(log.page == 2)
        app.press(.left)
        #expect(log.page == 1)
    }
}
