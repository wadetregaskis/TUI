//  🖥️ TUI — A Terminal UI framework for Swift
//  FindCurrentMatchTests.swift
//
//  The find bar's current match is the one selected in the editor, wherever
//  an edit has moved it among the others: the app's write of a match above
//  it carried the selection down a match, while the bar kept the index it
//  last stepped to, so Return selected the same match again, the count named
//  the one before it, and Replace replaced a match the person had not been
//  shown (HUNT-EDITOR-WRITES).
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
@Suite("The find bar's current match through an edit")
struct FindCurrentMatchTests {
    private final class Model {
        var text = "one one one"
        var selection: TextSelection?
    }

    /// An editor of `model`'s text with its find bar up, "one" searched for
    /// and the second match stepped to.
    @MainActor
    private struct Rig {
        let model = Model()
        let harness = InputChainHarness(width: 50, height: 8)

        func view() -> some View {
            let model = model
            return TextEditor(
                text: Binding(get: { model.text }, set: { model.text = $0 }),
                selection: Binding(get: { model.selection }, set: { model.selection = $0 })
            ).findNavigator(isPresented: .constant(true))
        }

        @discardableResult
        func frame() -> [String] { harness.frame(view()).lines.map(\.stripped) }

        init() {
            frame()
            frame()
            for character in "one" {
                harness.press(KeyEvent(character: character))
                frame()
            }
            harness.press(KeyEvent(key: .enter))
            frame()
        }

        /// The editor's selection, as the app's binding last read it, in
        /// characters.
        var selected: Range<Int>? {
            guard case .selection(let range)? = model.selection?.indices else { return nil }
            let text = model.text
            return text.distance(from: text.startIndex, to: range.lowerBound)
                ..< text.distance(from: text.startIndex, to: range.upperBound)
        }

        /// The count the bar shows.
        var counter: String? {
            frame().first?.split(separator: " ").first { $0.contains("/") }.map(String.init)
        }

        /// Clicks the bar's Replace button.
        func clickReplace() throws {
            let lines = frame()
            let row = try #require(lines.firstIndex { $0.contains("Replace All") })
            let all = try #require(lines[row].range(of: "Replace All"))
            let button = try #require(lines[row][..<all.lowerBound].range(of: "Replace", options: .backwards))
            let column = lines[row].distance(from: lines[row].startIndex, to: button.lowerBound) + 2
            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: column, y: row))
            frame()
            harness.mouse(MouseEvent(button: .left, phase: .released, x: column, y: row))
            frame()
        }
    }

    @Test("After the app writes a match above the current one, the count and Return go on from the one selected")
    func stepsFromTheSelectedMatch() {
        let rig = Rig()
        #expect(rig.selected == 4..<7)
        #expect(rig.counter == "2/3")
        rig.model.text = "one, " + rig.model.text
        rig.frame()
        // The editor carried its selection with the match: the third of four now.
        // (Not "one " before it: that is " one" after it too, which leaves the
        // selection be, as an append does.)
        #expect(rig.counter == "3/4")
        rig.harness.press(KeyEvent(key: .enter))
        rig.frame()
        #expect(rig.selected == 13..<16, "Return selects the match after the one shown")
        #expect(rig.counter == "4/4")
    }

    @Test("After the app writes a match above the current one, Ctrl-G goes on from the one selected")
    func controlGFromTheSelectedMatch() {
        let rig = Rig()
        rig.model.text = "one, " + rig.model.text
        rig.frame()
        rig.harness.press(KeyEvent(key: .character("g"), ctrl: true))
        rig.frame()
        #expect(rig.selected == 13..<16)
    }

    @Test("After the app writes a match above the current one, Replace replaces the one selected")
    func replacesTheSelectedMatch() throws {
        let rig = Rig()
        rig.model.text = "one, " + rig.model.text
        rig.frame()
        try rig.clickReplace()
        #expect(rig.model.text == "one, one  one", "the third match, the one shown, replaced")
    }

    /// A wheel tick stops the view following the caret until a key or a click
    /// in the text, and the bar's step is neither: the count went up, and the
    /// match selected stayed off the screen.
    @Test("Return in the bar shows the match it selects, after the wheel has scrolled the text")
    func nextMatchIsShownAfterTheWheel() throws {
        let model = Model()
        model.text = (0..<100).map { $0.isMultiple(of: 10) ? "x \($0)" : "line \($0)" }.joined(separator: "\n")
        let harness = InputChainHarness(width: 50, height: 10)
        func frame() -> [String] {
            harness.frame(
                TextEditor(
                    text: Binding(get: { model.text }, set: { model.text = $0 }),
                    selection: Binding(get: { model.selection }, set: { model.selection = $0 })
                ).findNavigator(isPresented: .constant(true))
            ).lines.map(\.stripped)
        }
        _ = frame()
        _ = frame()
        harness.press(KeyEvent(character: "x"))
        let found = frame()
        #expect(found.contains { $0.contains("x 0") })
        let row = try #require(found.firstIndex { $0.contains("line 2") })
        harness.mouse(MouseEvent(button: .scrollDown, phase: .scrolled, x: 2, y: row))
        let wheeled = frame()
        #expect(!wheeled.contains { $0.contains("x 0") }, "the wheel did not scroll the text")
        #expect(!wheeled.contains { $0.contains("x 10") })

        harness.press(KeyEvent(key: .enter))
        #expect(frame().contains { $0.contains("x 10") }, "the match selected is off the screen")
    }
}
