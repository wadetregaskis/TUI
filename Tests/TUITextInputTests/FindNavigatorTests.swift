//  🖥️ TUI — A Terminal UI framework for Swift
//  FindNavigatorTests.swift
//
//  The find and replace bar a `TextEditor` draws: presented by
//  `findNavigator(isPresented:)` or Ctrl-F, finding and replacing in the text,
//  and kept away by `findDisabled` and `replaceDisabled`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("The find navigator")
struct FindNavigatorTests {

    /// Mutable state the views bind to, kept outside the view values.
    private final class Model {
        var text = "one two one"
        var presented = true
        var offsets: Range<Int>?
    }

    private typealias Offsets = FindMatchSetTests

    @Test("Matches are found without regard to case, as character offsets")
    func matching() {
        #expect(Offsets.offsets("one", in: "One two ONE") == [0..<3, 8..<11] as [Range<Int>])
        #expect(Offsets.offsets("", in: "anything").isEmpty)
        #expect(FindMatches.replacing([4..<7], in: "one two one", with: "2") == "one 2 one")
    }

    @Test("The options: case, a word's start, a whole word, a word's end")
    func matchingOptions() {
        let text = "One bone ONE one_two"
        #expect(Offsets.offsets("one", in: text) == [0..<3, 5..<8, 9..<12, 13..<16] as [Range<Int>])
        var options = FindOptions()
        options.ignoresCase = false
        #expect(Offsets.offsets("one", in: text, options: options) == [5..<8, 13..<16] as [Range<Int>])
        options = FindOptions()
        options.placement = .startsWith
        // "bone" contains it mid-word; "one_two" starts with it.
        #expect(Offsets.offsets("one", in: text, options: options) == [0..<3, 9..<12, 13..<16] as [Range<Int>])
        options.placement = .fullWord
        // An underscore is part of a word, as in an identifier.
        #expect(Offsets.offsets("one", in: text, options: options) == [0..<3, 9..<12] as [Range<Int>])
        options.placement = .endsWith
        // "bone" ends with it; "one_two" doesn't.
        #expect(Offsets.offsets("one", in: text, options: options) == [0..<3, 5..<8, 9..<12] as [Range<Int>])
    }

    @Test("Typing a query selects the first match; Return the next; Escape closes the bar")
    func findAndClose() {
        let model = Model()
        var selection: TextSelection?
        let text = Binding(get: { model.text }, set: { model.text = $0 })
        let selectionBinding = Binding<TextSelection?>(
            get: { selection },
            set: { selection = $0 })
        let presented = Binding(get: { model.presented }, set: { model.presented = $0 })
        let harness = InputChainHarness(width: 50, height: 8)
        func view() -> some View {
            TextEditor(text: text, selection: selectionBinding)
                .findNavigator(isPresented: presented)
        }
        func offsets() -> Range<Int>? {
            guard case .selection(let range)? = selection?.indices else { return nil }
            return model.text.distance(from: model.text.startIndex, to: range.lowerBound)
                ..< model.text.distance(from: model.text.startIndex, to: range.upperBound)
        }
        harness.frame(view())
        harness.frame(view())
        for character in "one" {
            harness.press(KeyEvent(character: character))
            harness.frame(view())
        }
        #expect(offsets() == 0..<3)
        harness.press(KeyEvent(key: .enter))
        harness.frame(view())
        #expect(offsets() == 8..<11)
        harness.press(KeyEvent(key: .escape))
        harness.frame(view())
        #expect(model.presented == false)
    }

    @Test("The bar draws above the text, a blank row between, with a replace row unless replace is disabled")
    func barRows() {
        func lines(_ view: some View) -> [String] {
            let harness = InputChainHarness(width: 60, height: 8)
            harness.frame(view)
            return harness.frame(view).lines.map(\.stripped)
        }
        let text = Binding.constant("one two")
        let withReplace = lines(TextEditor(text: text).findNavigator(isPresented: .constant(true)))
        #expect(withReplace.contains { $0.contains("Replace All") }, "\(withReplace)")
        // A blank row between the bar and the text, which starts below it.
        let replaceRow = withReplace.firstIndex { $0.contains("Replace All") } ?? 0
        let textRow = withReplace.firstIndex { $0.contains("one two") } ?? 0
        #expect(textRow == replaceRow + 2, "\(withReplace)")
        #expect(withReplace[replaceRow + 1].allSatisfy { $0 == " " }, "\(withReplace)")
        let findOnly = lines(TextEditor(text: text).replaceDisabled().findNavigator(isPresented: .constant(true)))
        #expect(!findOnly.contains { $0.contains("Replace All") } && findOnly.contains { $0.contains("Done") })
        // The modifier closer to the editor wins, as SwiftUI documents.
        let disabledInside = lines(TextEditor(text: text).findDisabled().findNavigator(isPresented: .constant(true)))
        #expect(!disabledInside.contains { $0.contains("Done") }, "\(disabledInside)")
        let disabledOutside = lines(TextEditor(text: text).findNavigator(isPresented: .constant(true)).findDisabled())
        #expect(disabledOutside.contains { $0.contains("Done") })
    }

    @Test("The placements are segments where the bar has room, else a button that steps through them")
    func placementSegments() {
        func lines(width: Int) -> [String] {
            let harness = InputChainHarness(width: width, height: 8)
            let view = TextEditor(text: .constant("one two")).findNavigator(isPresented: .constant(true))
            harness.frame(view)
            return harness.frame(view).lines.map(\.stripped)
        }
        let wide = lines(width: 80).joined(separator: "\n")
        for placement in ["Contains", "Starts With", "Full Word", "Ends With"] {
            #expect(wide.contains(placement), "\(wide)")
        }
        let narrow = lines(width: 40).joined(separator: "\n")
        #expect(narrow.contains("Contains") && !narrow.contains("Ends With"), "\(narrow)")
    }

    @Test("Ctrl-F in an editor with no binding presents the bar; the editor does not take it")
    func controlFPresents() {
        var text = "one two"
        let binding = Binding(get: { text }, set: { text = $0 })
        let harness = InputChainHarness(width: 50, height: 8)
        harness.frame(TextEditor(text: binding))
        let before = harness.frame(TextEditor(text: binding)).lines.map(\.stripped)
        #expect(!before.contains { $0.contains("Done") })
        harness.press(KeyEvent(key: .character("f"), ctrl: true))
        let after = harness.frame(TextEditor(text: binding)).lines.map(\.stripped)
        #expect(after.contains { $0.contains("Done") }, "\(after)")
        // Where find is disabled the chord is the editor's own again.
        let disabled = InputChainHarness(width: 50, height: 8)
        disabled.frame(TextEditor(text: binding).findDisabled())
        disabled.press(KeyEvent(key: .character("f"), ctrl: true))
        let still = disabled.frame(TextEditor(text: binding).findDisabled()).lines.map(\.stripped)
        #expect(!still.contains { $0.contains("Done") }, "\(still)")
    }

    @Test("After Ctrl-F the keys type into the search field, not the text")
    func controlFFocusesTheQuery() {
        let model = Model()
        model.text = "one two"
        var selection: TextSelection?
        let text = Binding(get: { model.text }, set: { model.text = $0 })
        let selectionBinding = Binding<TextSelection?>(get: { selection }, set: { selection = $0 })
        let harness = InputChainHarness(width: 50, height: 8)
        func view() -> some View { TextEditor(text: text, selection: selectionBinding) }
        func offsets() -> Range<Int>? {
            guard case .selection(let range)? = selection?.indices else { return nil }
            return model.text.distance(from: model.text.startIndex, to: range.lowerBound)
                ..< model.text.distance(from: model.text.startIndex, to: range.upperBound)
        }
        harness.frame(view())
        harness.frame(view())
        harness.press(KeyEvent(key: .character("f"), ctrl: true))
        harness.frame(view())
        for character in "two" {
            harness.press(KeyEvent(character: character))
            harness.frame(view())
        }
        #expect(model.text == "one two", "the query was typed into the text")
        #expect(offsets() == 4..<7)
    }

    @Test("The find state compares what it was set with, not what its binding says now")
    func stateComparesItsSnapshot() {
        var presented = false
        let binding = Binding(get: { presented }, set: { presented = $0 })
        var closed = FindNavigatorState()
        closed.isPresented = binding
        presented = true
        var open = FindNavigatorState()
        open.isPresented = binding
        // Read live, both said `true` now, and a state kept from the render
        // with the bar closed compared equal to this one.
        #expect(closed != open)
        var openAgain = FindNavigatorState()
        openAgain.isPresented = binding
        #expect(open == openAgain)
    }

    @Test("Ctrl-G finds the next match with the bar closed, and Shift-Ctrl-G the previous")
    func controlGSteps() {
        let model = Model()
        model.text = "one two one two one"
        var selection: TextSelection?
        let text = Binding(get: { model.text }, set: { model.text = $0 })
        let selectionBinding = Binding<TextSelection?>(get: { selection }, set: { selection = $0 })
        let presented = Binding(get: { model.presented }, set: { model.presented = $0 })
        let harness = InputChainHarness(width: 50, height: 8)
        func view() -> some View {
            TextEditor(text: text, selection: selectionBinding).findNavigator(isPresented: presented)
        }
        func offsets() -> Range<Int>? {
            guard case .selection(let range)? = selection?.indices else { return nil }
            return model.text.distance(from: model.text.startIndex, to: range.lowerBound)
                ..< model.text.distance(from: model.text.startIndex, to: range.upperBound)
        }
        harness.frame(view())
        harness.frame(view())
        for character in "one" {
            harness.press(KeyEvent(character: character))
            harness.frame(view())
        }
        #expect(offsets() == 0..<3)
        harness.press(KeyEvent(key: .escape))
        harness.frame(view())
        #expect(model.presented == false)
        // The bar closed on a query: Ctrl-G goes on through its matches, wrapping.
        harness.press(KeyEvent(key: .character("g"), ctrl: true))
        harness.frame(view())
        #expect(offsets() == 8..<11)
        harness.press(KeyEvent(key: .character("g"), ctrl: true))
        harness.frame(view())
        #expect(offsets() == 16..<19)
        harness.press(KeyEvent(key: .character("g"), ctrl: true))
        harness.frame(view())
        #expect(offsets() == 0..<3)
        // Shift, where the terminal reports it, steps back.
        harness.press(KeyEvent(key: .character("g"), ctrl: true, shift: true))
        harness.frame(view())
        #expect(offsets() == 16..<19)
        #expect(model.presented == false, "Ctrl-G with a query leaves the bar closed")
    }

    @Test("Every match is tinted while the bar is up, the current one selected over it")
    func everyMatchIsTinted() {
        ColorDepth.withCurrent(.truecolor) {
            let model = Model()
            model.text = "one two one"
            var selection: TextSelection?
            let text = Binding(get: { model.text }, set: { model.text = $0 })
            let selectionBinding = Binding<TextSelection?>(get: { selection }, set: { selection = $0 })
            let harness = InputChainHarness(width: 50, height: 8)
            func view() -> some View {
                TextEditor(text: text, selection: selectionBinding).findNavigator(isPresented: .constant(true))
            }
            harness.frame(view())
            harness.frame(view())
            for character in "one" {
                harness.press(KeyEvent(character: character))
                harness.frame(view())
            }
            let lines = harness.frame(view()).lines
            // The text is the line after the bar's two rows; its fields at the first
            // match (selected), between the matches, and at the second (tinted).
            guard let row = lines.first(where: { $0.stripped.hasPrefix("one two one") }) else {
                Issue.record("no text row: \(lines.map { $0.stripped })")
                return
            }
            let selected = row.ansiSGRStateAt(visibleColumn: 0).renderedBackground
            let between = row.ansiSGRStateAt(visibleColumn: 5).renderedBackground
            let tinted = row.ansiSGRStateAt(visibleColumn: 9).renderedBackground
            #expect(tinted != between, "the second match is not tinted: \(row.debugDescription)")
            #expect(tinted != selected, "the second match is drawn as the selection: \(row.debugDescription)")
        }
    }

    @Test("The find context reports the modifiers above")
    func findContext() {
        var environment = EnvironmentValues()
        #expect(environment.findContext?.supportsReplace == true)
        environment.findNavigator.isReplaceDisabled = true
        #expect(environment.findContext?.supportsReplace == false)
        environment.findNavigator.isFindDisabled = true
        #expect(environment.findContext == nil)
    }

    @Test("Find bar Replace All can be undone in one step and preserves earlier undo history")
    func replaceAllCanBeUndone() {
        ColorDepth.withCurrent(.truecolor) {
            let manager = UndoManager()
            manager.groupsByEvent = false
            let model = Model()
            model.text = ""
            let text = Binding(get: { model.text }, set: { model.text = $0 })
            var isPresented = false
            let presented = Binding(get: { isPresented }, set: { isPresented = $0 })
            let harness = InputChainHarness(width: 60, height: 10, undoManager: manager)
            func view() -> some View {
                TextEditor(text: text)
                    .findNavigator(isPresented: presented)
            }

            // 1. Initial frame, focus the editor and type "first cat and cat"
            harness.frame(view())
            harness.frame(view())
            for ch in "first cat and cat" {
                harness.press(KeyEvent(character: ch))
                harness.frame(view())
            }
            #expect(model.text == "first cat and cat")

            // 2. Present find bar and search for "cat"
            isPresented = true
            harness.frame(view())
            harness.frame(view())
            for ch in "cat" {
                harness.press(KeyEvent(character: ch))
                harness.frame(view())
            }

            // 3. Click Replace All
            let frame = harness.frame(view())
            guard let lineIndex = frame.lines.firstIndex(where: { $0.stripped.contains("Replace All") }) else {
                Issue.record("No Replace All row in \(frame.lines.map { $0.stripped })")
                return
            }
            let stripped = frame.lines[lineIndex].stripped
            guard let range = stripped.range(of: "Replace All") else {
                Issue.record("Replace All button text not found")
                return
            }
            let col = stripped.distance(from: stripped.startIndex, to: range.lowerBound) + 2
            let y = lineIndex

            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: col, y: y))
            harness.frame(view())
            harness.mouse(MouseEvent(button: .left, phase: .released, x: col, y: y))
            harness.frame(view())

            #expect(model.text == "first  and ")
            #expect(manager.canUndo)

            // 4. Undo Replace All -> restores "first cat and cat" in one step
            manager.undo()
            harness.frame(view())
            #expect(model.text == "first cat and cat")

            // 5. Earlier undo history is preserved -> can continue undoing earlier typing
            #expect(manager.canUndo)
            while manager.canUndo {
                manager.undo()
                harness.frame(view())
            }
            #expect(model.text.isEmpty)
        }
    }

    @Test("Find bar Replace can be undone")
    func replaceCurrentCanBeUndone() {
        ColorDepth.withCurrent(.truecolor) {
            let manager = UndoManager()
            manager.groupsByEvent = false
            let model = Model()
            model.text = "one two one"
            let text = Binding(get: { model.text }, set: { model.text = $0 })
            let harness = InputChainHarness(width: 60, height: 10, undoManager: manager)
            func view() -> some View {
                TextEditor(text: text)
                    .findNavigator(isPresented: .constant(true))
            }

            harness.frame(view())
            harness.frame(view())
            for ch in "one" {
                harness.press(KeyEvent(character: ch))
                harness.frame(view())
            }

            // Click Replace (the first match, distinct from "Replace with" and "Replace All")
            let frame = harness.frame(view())
            guard let lineIndex = frame.lines.firstIndex(where: { $0.stripped.contains("Replace All") }) else {
                Issue.record("No Replace row in \(frame.lines.map { $0.stripped })")
                return
            }
            let stripped = frame.lines[lineIndex].stripped
            guard let allRange = stripped.range(of: "Replace All"),
                  let replaceRange = stripped[..<allRange.lowerBound].range(of: "Replace", options: .backwards)
            else {
                Issue.record("Replace button text not found")
                return
            }
            let col = stripped.distance(from: stripped.startIndex, to: replaceRange.lowerBound) + 2
            let y = lineIndex

            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: col, y: y))
            harness.frame(view())
            harness.mouse(MouseEvent(button: .left, phase: .released, x: col, y: y))
            harness.frame(view())

            #expect(model.text == " two one")
            #expect(manager.canUndo)

            manager.undo()
            harness.frame(view())
            #expect(model.text == "one two one")
        }
    }

    // MARK: - The count, kept

    /// The bar's counter on `lines`, `3/7`, or `nil` where none is drawn.
    private static func counter(_ lines: [String]) -> String? {
        guard let row = lines.first(where: { $0.contains("Done") }) else { return nil }
        return row.split(separator: " ").first { word in
            word.contains("/") && word.allSatisfy { $0.isNumber || $0 == "/" }
        }.map(String.init)
    }

    @Test(
        "The bar's count and current match follow the app's edit, the editor's, a new query and new options",
        arguments: [false, true])
    func countFollowsEditsQueryAndOptions(attributed: Bool) {
        let plain = FindMatchSetTests.Box("One one bone\none_two ONE")
        let rich = FindMatchSetTests.Box(AttributedString(plain.value))
        let harness = InputChainHarness(width: 60, height: 10)
        @ViewBuilder func view() -> some View {
            if attributed {
                TextEditor(text: rich.binding).findNavigator(isPresented: .constant(true))
            } else {
                TextEditor(text: plain.binding).findNavigator(isPresented: .constant(true))
            }
        }
        func count() -> String? { Self.counter(harness.frame(view()).lines.map(\.stripped)) }
        func press(_ key: KeyEvent) {
            harness.press(key)
            harness.frame(view())
        }
        harness.frame(view())
        harness.frame(view())
        guard let handler = harness.focusManager.activeSection?.focusables.compactMap({ $0 as? TextEditorHandler }).first
        else {
            Issue.record("the editor has no handler")
            return
        }
        // The selection: its anchor's line and column, then the caret's.
        func selected() -> [Int] {
            [handler.selectionAnchor?.line ?? -1, handler.selectionAnchor?.column ?? -1, handler.cursorLine, handler.cursorColumn]
        }
        for character in "one" { press(KeyEvent(character: character)) }
        // One, one, b-one, one_two, ONE.
        #expect(count() == "1/5")
        #expect(selected() == [0, 0, 0, 3])
        press(KeyEvent(key: .enter))
        #expect(count() == "2/5")
        #expect(selected() == [0, 4, 0, 7])
        // A new query starts from the first match again.
        press(KeyEvent(key: .backspace))
        #expect(count() == "1/5")
        #expect(selected() == [0, 0, 0, 2])
        press(KeyEvent(character: "e"))
        // The app's edit: a match added at the end.
        if attributed { rich.value.append(AttributedString(" one")) } else { plain.value += " one" }
        #expect(count() == "1/6")
        // The editor's: another, typed at the end.
        handler.moveCursor(toLine: 1, column: 15)
        handler.selectionAnchor = nil
        for character in " one" { _ = handler.handleKeyEvent(KeyEvent(key: .character(character))) }
        #expect(count() == "1/7")
        // Case: Tab past the arrows and Done to the toggle. one, bone,
        // one_two and the two added; the first selected.
        for _ in 0..<4 { press(KeyEvent(key: .tab)) }
        press(KeyEvent(key: .space))
        #expect(count() == "1/5")
        #expect(selected() == [0, 4, 0, 7])
        // A word's start: bone's is not; then a whole word: one_two is not.
        press(KeyEvent(key: .tab))
        press(KeyEvent(key: .space))
        #expect(count() == "1/4")
        press(KeyEvent(key: .space))
        #expect(count() == "1/3")
        #expect(selected() == [0, 4, 0, 7] as [Int])
    }
}
