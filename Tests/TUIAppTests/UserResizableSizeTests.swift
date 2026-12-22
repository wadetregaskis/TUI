//  🖥️ TUI — A Terminal UI framework for Swift
//  UserResizableSizeTests.swift
//
//  A resizable view whose size the app keeps: what it's told as the view is
//  resized by the pointer and by the keys, and what it can set. Without
//  `@testable`, as an app's tests are written.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUICore
import TUIFoundation
import TUITesting
import TUIView

/// What the app heard, in order: the edits' edges, and the size at each.
@MainActor
private final class Log {
    var size = ProposedViewSize.unspecified
    var heard: [String] = []
    var isDisabled = false
    var isShown = true

    var binding: Binding<ProposedViewSize> {
        Binding(get: { self.size }, set: { self.size = $0; self.heard.append(self.spelled) })
    }

    var spelled: String { "\(size.width.map(String.init) ?? "-")×\(size.height.map(String.init) ?? "-")" }
}

/// A box that fills its room, resizable, with a button before it.
private struct Page: View {
    let log: Log
    @State private var size = ProposedViewSize.unspecified
    @State private var frames = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("Reset") { size = .unspecified; log.size = .unspecified }
            Button("Set") { size = .fixed(12, 4); log.size = size }
            Button("Disable") { log.isDisabled = true; frames += 1 }.keyboardShortcut("d", modifiers: .control)
            Button("Remove") { log.isShown = false; frames += 1 }.keyboardShortcut("r", modifiers: .control)
            if log.isShown {
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).border()
                    .userResizable(
                        width: 6...30, height: 3...,
                        size: Binding(
                            get: { size },
                            set: {
                                size = $0
                                log.binding.wrappedValue = $0
                            })
                    ) { log.heard.append($0 ? "begin" : "end") }
                    .disabled(log.isDisabled)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

@MainActor
@Suite("Resizable views: a size the app keeps")
struct UserResizableSizeTests {
    private let log = Log()

    /// The page in a 40 × 14 window: four buttons, then the box, 30 × 10.
    private func app() -> TestApp { TestApp(width: 40, height: 14) { Page(log: log) } }

    /// The box's size on screen: its bottom right corner is the last thing
    /// drawn.
    private func boxSize(_ app: TestApp) -> [Int] {
        let lines = app.screen.lines
        let rows = lines.dropFirst(4).count { $0.contains { !$0.isWhitespace } }
        let top = lines.dropFirst(4).first ?? ""
        return [top.trimmingCharacters(in: .whitespaces).count, rows]
    }

    /// Puts the focus on the box, after its four buttons.
    private func focusBox(_ app: TestApp) { app.press(.tab, times: 4) }

    // MARK: The pointer

    @Test("A drag begins, tells the app each size, and ends")
    func drag() {
        let app = app()
        #expect(boxSize(app) == [30, 10])
        app.mouse(MouseEvent(button: .left, phase: .pressed, x: 29, y: 13))
        #expect(log.heard == ["begin"] as [String], "as it takes hold, before anything moves")
        app.mouse(MouseEvent(button: .left, phase: .dragged, x: 24, y: 11))
        app.mouse(MouseEvent(button: .left, phase: .dragged, x: 19, y: 10))
        #expect(boxSize(app) == [20, 7])
        app.mouse(MouseEvent(button: .left, phase: .released, x: 19, y: 10))
        #expect(log.heard == ["begin", "25×8", "20×7", "end"] as [String])
    }

    @Test("An edge's drag says nothing of the axis it doesn't move")
    func edge() {
        let app = app()
        app.drag(from: CellPoint(x: 29, y: 7), to: CellPoint(x: 19, y: 7))
        #expect(log.size == ProposedViewSize(width: 20, height: nil))
        #expect(boxSize(app) == [20, 10])
    }

    @Test("A click on an edge is an edit that changes nothing, and leaves the size the layout's")
    func click() {
        let app = app()
        app.click(at: CellPoint(x: 29, y: 13))
        #expect(log.heard == ["begin", "end"] as [String])
        #expect(log.size == .unspecified)
    }

    @Test("A drag past the largest size asks for no more than it")
    func pastTheRoom() {
        let app = app()
        app.drag(from: CellPoint(x: 29, y: 13), to: CellPoint(x: 19, y: 10))
        app.drag(from: CellPoint(x: 19, y: 10), to: CellPoint(x: 39, y: 13))
        #expect(log.size == .fixed(30, 10))
    }

    @Test("Escape during a drag puts back the size, and the rest of the drag moves nothing")
    func escapeDuringADrag() {
        let app = app()
        app.mouse(MouseEvent(button: .left, phase: .pressed, x: 29, y: 13))
        app.mouse(MouseEvent(button: .left, phase: .dragged, x: 19, y: 10))
        app.press(.escape)
        #expect(boxSize(app) == [30, 10])
        app.mouse(MouseEvent(button: .left, phase: .dragged, x: 15, y: 9))
        app.mouse(MouseEvent(button: .left, phase: .released, x: 15, y: 9))
        #expect(log.heard == ["begin", "20×7", "-×-", "end"] as [String])
    }

    // MARK: The keys

    @Test("The first arrow begins an edit, the next go on with it, and Return ends it")
    func keys() {
        let app = app()
        focusBox(app)
        #expect(log.heard.isEmpty, "arriving is not an edit")
        #expect(!app.press(.enter), "nor has Return anything to end")
        app.press(.left)
        app.press(.left)
        app.press(.up)
        #expect(log.heard == ["begin", "29×-", "28×-", "28×9"] as [String])
        #expect(app.press(.enter))
        #expect(log.heard.last == "end")
        #expect(boxSize(app) == [28, 9])
        app.press(.right)
        #expect(log.heard.suffix(2) == ["begin", "29×9"] as [String], "and the next is another edit")
    }

    @Test("Moving the focus on ends the edit, and keeps the size")
    func tabAway() {
        let app = app()
        focusBox(app)
        app.press(.left)
        app.press(.tab)
        #expect(log.heard == ["begin", "29×-", "end"] as [String])
    }

    @Test("Escape puts back the size the edit began from, and with none under way passes on")
    func escape() {
        let app = app()
        focusBox(app)
        app.press(.left, times: 3)
        app.press(.enter)
        app.press(.left, times: 3)
        #expect(boxSize(app) == [24, 10])
        #expect(app.press(.escape))
        #expect(log.size == ProposedViewSize(width: 27, height: nil), "not the layout's own")
        #expect(log.heard.last == "end")
        #expect(!app.press(.escape))
    }

    @Test("End is as large as the window, a size the app can use, and Home the smallest")
    func ends() {
        let app = app()
        focusBox(app)
        app.press(.home)
        #expect(log.size == .fixed(6, 3))
        app.press(.end)
        #expect(log.size == .fixed(30, 14), "its own largest, and the window's")
        #expect(boxSize(app) == [30, 10])
        app.press(.down)
        #expect(log.size == .fixed(30, 14), "there is no more")
        app.press(.up)
        #expect(boxSize(app) == [30, 9])
    }

    @Test("Disabling the view, or taking it away, ends an edit under way", arguments: ["d", "r"] as [Character])
    func goes(key: Character) {
        let app = app()
        focusBox(app)
        app.press(.left)
        app.press(.character(key), modifiers: .control)
        #expect(log.heard == ["begin", "29×-", "end"] as [String])
    }

    @Test("Asked for the size it already has, the layout's own stays the layout's")
    func alreadyThere() {
        let app = app()
        focusBox(app)
        app.press(.right)
        app.press(.end)
        #expect(log.size == .unspecified)
        #expect(log.heard == ["begin"] as [String])
    }

    // MARK: The app's own changes

    @Test("The app sets the size, and unspecified puts it back to the layout's")
    func set() throws {
        let app = app()
        try app.click("Set")
        #expect(boxSize(app) == [12, 4])
        focusBox(app)
        try app.click("Reset")
        #expect(boxSize(app) == [30, 10])
        #expect(log.heard.isEmpty, "its own changes are not edits")
    }

    @Test("A drag starts from the size the app set")
    func dragFromASetSize() throws {
        let app = app()
        try app.click("Set")
        app.drag(from: CellPoint(x: 11, y: 7), to: CellPoint(x: 13, y: 8))
        #expect(log.size == .fixed(14, 5))
        #expect(boxSize(app) == [14, 5])
    }
}
