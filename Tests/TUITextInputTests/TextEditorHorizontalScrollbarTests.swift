//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHorizontalScrollbarTests.swift
//
//  The horizontal scroll bar of a TextEditor that doesn't wrap: when there is
//  one, the row it takes, where its thumb is, and what the pointer and the
//  wheel do with it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("TextEditor: its horizontal scroll bar")
struct TextEditorHorizontalScrollbarTests {
    final class Box: @unchecked Sendable {
        var value: String
        init(_ value: String) { self.value = value }
    }

    /// An editor at the frame's top left, with a button below it to hold the
    /// focus where `focusesButton`.
    struct Page: View {
        let text: Box
        var size = CellSize(width: 16, height: 6)
        var wraps = false
        var placement = ScrollIndicatorPlacement.besideContent
        var visibility = ScrollIndicatorVisibility.automatic
        var focusesButton = false
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                TextEditor(text: Binding(get: { text.value }, set: { text.value = $0 }))
                    .focusID("editor")
                    .frame(width: size.width, height: size.height)
                    .textEditorWrapsLines(wraps)
                    .scrollIndicatorPlacement(placement)
                    .scrollIndicators(visibility, axes: .horizontal)
                Button("b") {}.focusID("button").disabled(!focusesButton)
            }
        }
    }

    static let long = "0123456789abcdefghijklmnopqrstuvwxyzABCD"

    /// `page`'s editor, drawn twice so what holds the focus holds it.
    func editor(_ page: Page) throws -> (InputChainHarness, TextEditorHandler) {
        let harness = InputChainHarness(width: 40, height: 20)
        harness.frame(page)
        harness.focusManager.focus(id: "editor")
        harness.frame(page)
        let handler = try #require(harness.focusManager.currentFocused as? TextEditorHandler)
        if page.focusesButton {
            harness.focusManager.focus(id: "button")
            harness.frame(page)
        }
        return (harness, handler)
    }

    /// The editor's rows as text, a thumb's cells drawn as shades.
    func rows(_ harness: InputChainHarness, _ page: Page) -> [String] {
        withColorDepth(.noColor) {
            harness.frame(page).lines.prefix(page.size.height).map { String($0.stripped.prefix(page.size.width)) }
        }
    }

    /// The columns of the editor's last row a thumb covers; `nil` where the
    /// row is no bar.
    func thumb(_ harness: InputChainHarness, _ page: Page) -> [Int]? {
        let bar = Array(rows(harness, page).last ?? "")
        guard bar.first == "◀" else { return nil }
        return bar.indices.filter { "░▒█".contains(bar[$0]) || "▏▎▍▌▋▊▉▐▕".contains(bar[$0]) }
    }

    func wheel(_ button: MouseButton, shift: Bool = false, y: Int = 1) -> MouseEvent {
        MouseEvent(button: button, phase: .scrolled, x: 3, y: y, shift: shift)
    }

    // MARK: When there is one

    @Test("A line wider than the editor gives it a bar, on a row of its own")
    func barTakesARow() throws {
        let page = Page(text: Box((["\(Self.long)"] + (1..<5).map { "line \($0)" }).joined(separator: "\n")))
        let (harness, handler) = try editor(page)
        let drawn = rows(harness, page)
        #expect(thumb(harness, page) != nil, "\(drawn)")
        // Five lines in the five rows left: no vertical bar.
        #expect(drawn[1..<5].map { $0.trimmingCharacters(in: .whitespaces) } == (1..<5).map { "line \($0)" })
        #expect(drawn[5].last == "▶")
        #expect(handler.viewportHeight == 5)
    }

    @Test("Lines as wide as the editor, or narrower, give it none")
    func noBarWhereEverythingFits() throws {
        for text in ["", "short\nlines", String(Self.long.prefix(16))] {
            let page = Page(text: Box(text))
            let (harness, handler) = try editor(page)
            #expect(thumb(harness, page) == nil, "\(text)")
            #expect(handler.viewportHeight == 6)
        }
    }

    @Test("A wrapping editor has none")
    func noBarWhileWrapping() throws {
        let page = Page(text: Box(Self.long), wraps: true)
        let (harness, handler) = try editor(page)
        #expect(!rows(harness, page).joined().contains("◀"))
        #expect(handler.viewportHeight == 6)
    }

    @Test("Hidden horizontal indicators leave the text every row, and the wheel still scrolls it")
    func hiddenIndicators() throws {
        let page = Page(text: Box(Self.long), visibility: .hidden)
        let (harness, handler) = try editor(page)
        #expect(thumb(harness, page) == nil)
        #expect(handler.viewportHeight == 6)
        harness.mouse(wheel(.scrollRight))
        #expect(handler.scrollColumn > 0)
    }

    @Test("Where both bars show they meet at a corner, and every row is as wide")
    func corner() throws {
        let page = Page(text: Box(([Self.long] + (1..<30).map { "line \($0)" }).joined(separator: "\n")))
        let (harness, handler) = try editor(page)
        let drawn = rows(harness, page)
        #expect(drawn.allSatisfy { $0.count == 16 }, "\(drawn)")
        #expect(Array(drawn[5])[14] == "▶" && Array(drawn[5])[15] == " ", "\(drawn)")
        #expect(handler.sidewaysWidth == 15)
    }

    /// Six lines fill the six rows, until the bar takes one.
    @Test("The row a bar takes can make the text overflow downwards too")
    func barBringsTheOther() throws {
        let page = Page(text: Box(([Self.long] + (1..<6).map { "line \($0)" }).joined(separator: "\n")))
        let (harness, handler) = try editor(page)
        #expect(thumb(harness, page) != nil)
        #expect(handler.sidewaysWidth == 15)
        #expect(handler.viewportHeight == 5)
    }

    // MARK: Its thumb

    @Test("The thumb is at the bar's start at a line's start, and at its end at the widest line's end")
    func thumbFollowsTheCaret() throws {
        let page = Page(text: Box(Self.long))
        let (harness, handler) = try editor(page)
        let start = try #require(thumb(harness, page))
        #expect(start.first == 1)
        #expect(start.count < 14)
        handler.moveCursor(toLine: 0, column: 40)
        harness.frame(page)
        let end = try #require(thumb(harness, page))
        #expect(end.last == 14)
    }

    @Test("A wider line coming into view makes the thumb shorter, and it stays so")
    func widestGrows() throws {
        let lines = [Self.long] + (1..<30).map { "line \($0)" } + [String(repeating: "w", count: 200)]
        let page = Page(text: Box(lines.joined(separator: "\n")))
        let (harness, handler) = try editor(page)
        let before = try #require(thumb(harness, page)).count
        handler.moveCursor(toLine: 30, column: 0)
        harness.frame(page)
        let after = try #require(thumb(harness, page)).count
        #expect(after < before)
        handler.moveCursor(toLine: 0, column: 0)
        harness.frame(page)
        #expect(thumb(harness, page)?.count == after)
    }

    @Test("Typing on another line leaves the thumb where it is")
    func typingElsewhereKeepsTheThumb() throws {
        let page = Page(text: Box("\(Self.long)\nshort"))
        let (harness, handler) = try editor(page)
        let before = thumb(harness, page)
        handler.moveCursor(toLine: 1, column: 5)
        for letter in "abc" {
            harness.press(KeyEvent(key: .character(letter)))
            #expect(thumb(harness, page) == before)
        }
    }

    @Test("The bar goes when its line is made to fit")
    func barGoes() throws {
        let page = Page(text: Box("\(Self.long)\nshort"))
        let (harness, handler) = try editor(page)
        #expect(thumb(harness, page) != nil)
        handler.moveCursor(toLine: 0, column: 10)
        harness.press(KeyEvent(key: .character("k"), ctrl: true))
        harness.frame(page)
        #expect(thumb(harness, page) == nil)
        #expect(handler.viewportHeight == 6)
    }

    // MARK: The rows above it

    @Test("The caret's row is never the bar's, and Page Down goes by the rows left")
    func caretAndPages() throws {
        let page = Page(text: Box(([Self.long] + (1..<30).map { "line \($0)" }).joined(separator: "\n")))
        let (harness, handler) = try editor(page)
        harness.press(KeyEvent(key: .pageDown))
        #expect(handler.cursorLine == 4, "a page of five rows, less one kept")
        handler.moveCursor(toLine: 29, column: 0)
        harness.frame(page)
        let drawn = rows(harness, page)
        #expect(drawn[4].hasPrefix("line 29"), "\(drawn)")
        #expect(handler.insertionPoint == CellPoint(x: 0, y: 4))
    }

    @Test("A click on the last row of text puts the caret there; one on the bar leaves it")
    func clicks() throws {
        let page = Page(text: Box(([Self.long] + (1..<30).map { "line \($0)" }).joined(separator: "\n")))
        let (harness, handler) = try editor(page)
        for phase in [MousePhase.pressed, .released] {
            harness.mouse(MouseEvent(button: .left, phase: phase, x: 2, y: 4))
        }
        #expect(handler.cursor == TextEditorPosition(line: 4, column: 2))
        harness.frame(page)
        for phase in [MousePhase.pressed, .released] {
            harness.mouse(MouseEvent(button: .left, phase: phase, x: 12, y: 5))
        }
        #expect(handler.cursor == TextEditorPosition(line: 4, column: 2))
    }

    // MARK: Over the text

    @Test("Placed over the text, it shows while the pointer is over the editor, and takes no row")
    func overContent() throws {
        let page = Page(
            text: Box((["\(Self.long)"] + (1..<6).map { "line \($0)" }).joined(separator: "\n")),
            placement: .overContent, focusesButton: true)
        let (harness, handler) = try editor(page)
        #expect(rows(harness, page)[5].hasPrefix("line 5"))
        #expect(handler.viewportHeight == 6)
        harness.mouse(MouseEvent(button: .none, phase: .moved, x: 3, y: 2))
        #expect(thumb(harness, page) != nil)
        #expect(handler.viewportHeight == 6)
        harness.mouse(MouseEvent(button: .none, phase: .moved, x: 3, y: 5))
        #expect(thumb(harness, page) != nil, "the pointer over the bar is over the editor")
        harness.mouse(MouseEvent(button: .none, phase: .moved, x: 30, y: 15))
        #expect(rows(harness, page)[5].hasPrefix("line 5"))
    }

    // MARK: The pointer and the wheel

    @Test("Its arrow and its track scroll the text, the caret stays, and a key brings the view back")
    func arrowAndTrack() throws {
        let page = Page(text: Box(Self.long))
        let (harness, handler) = try editor(page)
        func click(_ x: Int) {
            for phase in [MousePhase.pressed, .released] {
                harness.mouse(MouseEvent(button: .left, phase: phase, x: x, y: 5))
            }
            harness.frame(page)
        }
        click(15)
        #expect(handler.scrollColumn == 1)
        #expect(rows(harness, page)[0].hasPrefix("123"))
        click(13)
        #expect(handler.scrollColumn == 17, "a page on")
        #expect(handler.cursor == TextEditorPosition(line: 0, column: 0))
        harness.press(KeyEvent(key: .right))
        harness.frame(page)
        #expect(handler.scrollColumn <= 1)
    }

    @Test("Its thumb drags to the end, and no further")
    func dragsTheThumb() throws {
        let page = Page(text: Box(Self.long))
        let (harness, handler) = try editor(page)
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 2, y: 5))
        harness.frame(page)
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 14, y: 5))
        harness.frame(page)
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 14, y: 5))
        harness.frame(page)
        // Forty cells and the caret's, in sixteen.
        #expect(handler.scrollColumn == 25)
        #expect(thumb(harness, page)?.last == 14)
    }

    @Test("A sideways wheel and Shift with the wheel scroll it sideways, the wheel alone down")
    func wheels() throws {
        let page = Page(text: Box(([Self.long] + (1..<30).map { "line \($0)" }).joined(separator: "\n")))
        let (harness, handler) = try editor(page)
        let step = harness.context.environment.mouseWheelScrollLines
        #expect(harness.mouse(wheel(.scrollRight)))
        #expect(handler.scrollColumn == step)
        harness.mouse(wheel(.scrollDown, shift: true))
        #expect(handler.scrollColumn == 2 * step)
        harness.frame(page)
        #expect(handler.scrollColumn == 2 * step, "it stays where the wheel left it")
        harness.mouse(wheel(.scrollLeft))
        harness.mouse(wheel(.scrollUp, shift: true))
        #expect(handler.scrollColumn == 0)
        #expect(handler.scrollLine == 0)
        harness.mouse(wheel(.scrollDown))
        #expect(handler.scrollLine == step)
        #expect(handler.scrollColumn == 0)
        // Over the bar as over the text.
        harness.frame(page)
        harness.mouse(wheel(.scrollRight, y: 5))
        #expect(handler.scrollColumn == step)
    }

    @Test("Scrolled across by the wheel, the view comes back when the app's new text ends before it")
    func shorterTextBringsItBack() throws {
        let page = Page(text: Box(Self.long))
        let (harness, handler) = try editor(page)
        for _ in 0..<20 { harness.mouse(wheel(.scrollRight)) }
        harness.frame(page)
        #expect(handler.scrollColumn == 25)
        page.text.value = String(Self.long.prefix(20))
        harness.frame(page)
        // Twenty cells and the caret's, in sixteen.
        #expect(handler.scrollColumn == 5)
        #expect(handler.isWheelScrolled)
    }

    @Test("Shift with the wheel scrolls down, as before, where every line fits")
    func shiftWheelWithNothingAcross() throws {
        let page = Page(text: Box((0..<30).map { "line \($0)" }.joined(separator: "\n")))
        let (harness, handler) = try editor(page)
        harness.mouse(wheel(.scrollDown, shift: true))
        #expect(handler.scrollLine > 0)
    }

    // MARK: Small sizes

    @Test("At any size the text keeps a row, and nothing is drawn past the editor")
    func smallSizes() throws {
        for placement in [ScrollIndicatorPlacement.besideContent, .overContent] {
            for (width, height) in (1...4).flatMap({ width in (1...4).map { (width, $0) } }) {
                let page = Page(
                    text: Box("abcdefgh\nabc\na\nabcdefgh\nab"), size: CellSize(width: width, height: height),
                    placement: placement, focusesButton: placement == .overContent)
                let (harness, handler) = try editor(page)
                for event in [KeyEvent(key: .end), KeyEvent(key: .home), KeyEvent(key: .pageDown)] {
                    harness.press(event)
                    harness.frame(page)
                }
                harness.mouse(MouseEvent(button: .none, phase: .moved, x: 0, y: 0))
                handler.moveCursor(toLine: 0, column: 0)
                harness.frame(page)
                harness.press(KeyEvent(key: .down, shift: true))
                let drawn = rows(harness, page)
                #expect(drawn.count == height && drawn.allSatisfy { $0.count == width }, "\(width)×\(height): \(drawn)")
                #expect(!drawn[0].contains("◀"), "\(width)×\(height): \(drawn)")
            }
        }
    }

    // MARK: Its natural height

    @Test("As tall as its text, it has a row more for the bar, and no vertical one")
    func naturalHeight() throws {
        let box = Box("\(Self.long)\nline 1\nline 2")
        let harness = InputChainHarness(width: 40, height: 20)
        func page() -> some View {
            VStack(alignment: .leading, spacing: 0) {
                TextEditor(text: Binding(get: { box.value }, set: { box.value = $0 }))
                    .textEditorWrapsLines(false)
                    .scrollIndicatorPlacement(.besideContent)
                    .frame(width: 16)
                    .fixedSize(horizontal: false, vertical: true)
                Text("after")
            }
        }
        harness.frame(page())
        let drawn = withColorDepth(.noColor) { harness.frame(page()).lines.map(\.stripped) }
        #expect(drawn[2].hasPrefix("line 2"), "\(drawn)")
        #expect(drawn[3].hasPrefix("◀"), "\(drawn)")
        #expect(drawn.last?.hasPrefix("after") == true && drawn.count == 5, "\(drawn)")
    }
    // MARK: The widest line

    /// `layout` with line `line` replaced by `lines`.
    private func edited(_ layout: EditorLayout, line: Int, to lines: [String]) throws -> EditorLayout {
        let edit = try #require(
            layout.replacing(
                EditedLines(base: layout.lines, replacing: line..<(line + 1), with: lines.map { TextCharacters($0) })))
        return layout.laidOut(edit, reusingStorage: false)
    }

    @Test("The widest line drawn so far is kept through an edit, under its line's index")
    func widestThroughEdits() throws {
        let tabs = TabWidth.periodic(4)
        let layout = EditorLayout(text: "one\nthe widest\n\tthree\nfour, never drawn, is wider than any")
        #expect(layout.widestCells(tabWidth: tabs) == 0)
        layout.noteWidth(ofLines: 0...2, tabWidth: tabs)
        #expect(layout.widestCells(tabWidth: tabs) == 10)
        // Two lines above it: the same line, two further down.
        let moved = try edited(layout, line: 0, to: ["a", "b", "c"])
        #expect(moved.widestLine == .init(line: 3, cells: 10, tabWidth: tabs))
        // Itself shortened: the widest of the rest that were drawn, the tab's
        // four cells and "three".
        let shortened = try edited(moved, line: 3, to: ["x"])
        #expect(shortened.widestLine == .init(line: 4, cells: 9, tabWidth: tabs))
        // Another tab stop's cells are another width.
        #expect(shortened.widestCells(tabWidth: .periodic(8)) == 0)
    }

    @Test("A long text's lines off the screen are never read")
    func readsOnlyWhatIsDrawn() throws {
        let page = Page(text: Box(String(repeating: "\(Self.long)\n", count: 100_000)))
        let harness = InputChainHarness(width: 40, height: 20)
        final class Steps: @unchecked Sendable { var count = 0 }
        let steps = Steps()
        TabLayout.$walkReporter.withValue(TaskLocalReporter { steps.count += $0 }) {
            harness.frame(page)
            harness.frame(page)
        }
        #expect(steps.count >= Self.long.count, "the steps were counted")
        #expect(steps.count < 100 * Self.long.count, "two frames stepped over \(steps.count) characters")
    }
}
