//  🖥️ TUI — A Terminal UI framework for Swift
//  NotificationTextSelectionTests.swift
//
//  A notification's text is selected by a drag over it, and copied; and the
//  copy key copies the whole of it while the notification has the focus.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
import TUIChrome
import TUICore
import TUIFoundation
import TUIPresentation
import TUITesting

/// What the page's own commands did.
@MainActor
private final class Ran {
    var copies = 0
    var undos = 0
}

/// Rows under a notification posted as they appear, and a button that posts
/// another over it.
private struct Page: View {
    var message = "Saved the omega report"
    var actions: [String] = []
    var ownsCopy = false
    var draws = false
    var sheet = false
    let ran: Ran
    @Environment(\.notificationService) private var notifications

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<6, id: \.self) { row in
                Text(verbatim: "row \(row) " + String(repeating: "x", count: 60))
            }
            Button("More") { notifications?.post("Another", duration: 60) }
            if ownsCopy { Button("Own Copy") { ran.copies += 1 }.keyboardShortcut("c", modifiers: .control) }
        }
        .onAppear {
            let actions = actions.map { NotificationAction($0) { ran.undos += 1 } }
            if draws {
                notifications?.post(style: .success, duration: 4) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Upload finished")
                        Text("omega.zip")
                    }
                }
            } else {
                notifications?.post(
                    message, style: .success, duration: 4, layer: .abovePresentations, actions: actions)
            }
        }
        .sheet(isPresented: .constant(sheet)) { Text("sheet text") }
    }
}

@MainActor
@Suite("A notification's text, selected and copied")
struct NotificationTextSelectionTests {
    private static let offToasts = CellPoint(x: 1, y: 14)

    private func launched(_ page: Page) -> TestApp {
        let app = TestApp(width: 80, height: 16) { page }
        _ = app.screen
        app.advance(by: .milliseconds(500))
        return app
    }

    private func press(_ character: Character, in app: TestApp) {
        app.press(KeyEvent(key: .character(character), ctrl: true))
        app.advance(by: .milliseconds(40))
    }

    @Test("A drag over its words selects them, highlighted there, and Control-C copies them")
    func dragAndCopy() throws {
        let app = launched(Page(ran: Ran()))
        let start = try #require(app.screen.location(of: "omega"), "\(app.screen)")
        let plain = app.screen.style(at: start)
        app.drag(from: start, to: CellPoint(x: start.x + 4, y: start.y))
        app.advance(by: .milliseconds(40))
        #expect(app.screen.style(at: start) != plain, "highlighted on the notification:\n\(app.screen)")
        #expect(app.screen.style(at: CellPoint(x: start.x + 5, y: start.y))?.background == plain?.background)
        press("c", in: app)
        #expect(app.clipboard == "omega")
        #expect(app.screen.contains("omega"), "and it's still up")
    }

    @Test("A drag off it takes none of the page, nor its glyph, its border or its buttons")
    func keepsToTheText() throws {
        let app = launched(Page(actions: ["Undo"], ran: Ran()))
        let start = try #require(app.screen.location(of: "Saved"), "\(app.screen)")
        app.drag(from: start, to: Self.offToasts)
        press("c", in: app)
        #expect(app.clipboard == "Saved the omega report")
        // From the glyph, a drag starts at the text.
        app.drag(from: CellPoint(x: start.x - 2, y: start.y), to: CellPoint(x: start.x + 4, y: start.y))
        press("c", in: app)
        #expect(app.clipboard == "Saved")
        // A double-click takes the word, as anywhere.
        let word = CellPoint(x: start.x + 7, y: start.y)
        app.click(at: word)
        app.click(at: word)
        press("c", in: app)
        #expect(app.clipboard == "the")
    }

    @Test("Focused with F6, Control-C copies the whole message as it was written, wrapped or not")
    func copiesTheWhole() {
        let message = "A message that is quite a bit longer than one line of a notification can be, and so wraps"
        let app = launched(Page(message: message, ran: Ran()))
        #expect(!app.screen.contains(message), "precondition: it wraps")
        press("c", in: app)
        #expect(app.clipboard == nil, "not without the focus")
        app.press(.f6)
        press("c", in: app)
        #expect(app.clipboard == message)
    }

    @Test("One with a button copies whole too, with the focus on its button, and the button still works")
    func copiesTheWholeFromAButton() {
        let ran = Ran()
        let app = launched(Page(actions: ["Undo"], ran: ran))
        app.press(.f6)
        press("c", in: app)
        #expect(app.clipboard == "Saved the omega report")
        #expect(ran.undos == 0)
        app.press(.enter)
        #expect(ran.undos == 1)
    }

    @Test("One that draws views copies the text they draw")
    func copiesViews() throws {
        let app = launched(Page(draws: true, ran: Ran()))
        app.press(.f6)
        press("c", in: app)
        #expect(app.clipboard == "Upload finished\nomega.zip")
        let start = try #require(app.screen.location(of: "omega"))
        app.drag(from: start, to: CellPoint(x: start.x + 5, y: start.y))
        press("c", in: app)
        #expect(app.clipboard == "omega.")
    }

    @Test("With part of it selected and the focus on it, Control-C copies the part")
    func selectionBeforeTheWhole() throws {
        let app = launched(Page(ran: Ran()))
        app.press(.f6)
        let start = try #require(app.screen.location(of: "omega"))
        app.drag(from: start, to: CellPoint(x: start.x + 4, y: start.y))
        press("c", in: app)
        #expect(app.clipboard == "omega")
    }

    @Test("The app's own Control-C is the app's, but while a notification has the focus")
    func appsOwnCopy() {
        let ran = Ran()
        let app = launched(Page(ownsCopy: true, ran: ran))
        press("c", in: app)
        #expect(ran.copies == 1 && app.clipboard == nil)
        app.press(.f6)
        press("c", in: app)
        #expect(ran.copies == 1 && app.clipboard == "Saved the omega report")
        app.press(.f6)
        press("c", in: app)
        #expect(ran.copies == 2, "and again once the focus has left it")
    }

    @Test("Selected, it stays past its time with the pointer elsewhere, and goes once the selection does")
    func staysWhileSelected() throws {
        let app = launched(Page(ran: Ran()))
        let start = try #require(app.screen.location(of: "omega"))
        // The drag still going, the pointer off it.
        app.mouse(MouseEvent(button: .left, phase: .pressed, x: start.x, y: start.y))
        app.mouse(MouseEvent(button: .left, phase: .dragged, x: Self.offToasts.x, y: Self.offToasts.y))
        app.advance(by: .seconds(20))
        #expect(app.screen.contains("omega"), "gone mid-drag:\n\(app.screen)")
        app.mouse(MouseEvent(button: .left, phase: .released, x: Self.offToasts.x, y: Self.offToasts.y))
        app.advance(by: .seconds(20))
        #expect(app.screen.contains("omega"), "gone while selected:\n\(app.screen)")
        app.press(.escape)
        app.advance(by: .seconds(10))
        #expect(!app.screen.contains("omega"), "held after:\n\(app.screen)")
    }

    @Test("A selection stays on its text as another notification moves it")
    func movesWithIt() throws {
        let app = launched(Page(ran: Ran()))
        let start = try #require(app.screen.location(of: "omega"))
        app.drag(from: start, to: CellPoint(x: start.x + 4, y: start.y))
        app.advance(by: .milliseconds(40))
        let selected = try #require(app.screen.style(at: start))
        app.press(.enter)
        app.advance(by: .milliseconds(500))
        let moved = try #require(app.screen.location(of: "omega"), "\(app.screen)")
        #expect(moved.y > start.y, "precondition: the new one is above it:\n\(app.screen)")
        #expect(app.screen.style(at: moved)?.background == selected.background, "\(app.screen)")
        press("c", in: app)
        #expect(app.clipboard == "omega")
    }

    @Test("A click on it does what it did: nothing, or its button's action")
    func clicks() throws {
        let ran = Ran()
        let app = launched(Page(actions: ["Undo"], ran: ran))
        try app.click("omega")
        app.advance(by: .milliseconds(500))
        #expect(app.screen.contains("omega") && ran.undos == 0)
        press("c", in: app)
        #expect(app.clipboard == nil, "a click selects nothing")
        try app.click("Undo")
        #expect(ran.undos == 1)
    }

    @Test("A right-click on the highlight opens Copy over the notification")
    func copyMenu() throws {
        let app = launched(Page(ran: Ran()))
        let start = try #require(app.screen.location(of: "omega"))
        app.drag(from: start, to: CellPoint(x: start.x + 4, y: start.y))
        app.advance(by: .milliseconds(40))
        app.click(at: CellPoint(x: start.x + 1, y: start.y), button: .right)
        app.advance(by: .milliseconds(40))
        #expect(app.screen.contains("Copy"), "\(app.screen)")
        try app.click("Copy")
        #expect(app.clipboard == "omega")
    }

    @Test("Over a sheet, its text selects, and so does the sheet's own beside it")
    func overASheet() throws {
        let app = launched(Page(sheet: true, ran: Ran()))
        let start = try #require(app.screen.location(of: "omega"), "\(app.screen)")
        app.drag(from: start, to: CellPoint(x: start.x + 4, y: start.y))
        press("c", in: app)
        #expect(app.clipboard == "omega")
        let text = try #require(app.screen.location(of: "sheet text"))
        app.drag(from: text, to: CellPoint(x: text.x + 4, y: text.y))
        press("c", in: app)
        #expect(app.clipboard == "sheet")
    }

    @Test("The page's own selection is untouched by a notification over it")
    func pageSelection() throws {
        let app = launched(Page(ran: Ran()))
        let start = try #require(app.screen.location(of: "row 5"), "\(app.screen)")
        app.drag(from: start, to: CellPoint(x: start.x + 4, y: start.y))
        app.advance(by: .seconds(10))
        #expect(!app.screen.contains("omega"), "precondition: it has gone, unheld")
        press("c", in: app)
        #expect(app.clipboard == "row 5")
    }
}
