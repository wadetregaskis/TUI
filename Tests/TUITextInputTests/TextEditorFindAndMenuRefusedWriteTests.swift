//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorFindAndMenuRefusedWriteTests.swift
//
//  Reproduces two editing bugs: `_FindBar` capturing stale matches in `body`
//  across back-to-back Return presses, and `replace` / `performMenuCommand`
//  dropping selection or publishing mutated carets when writes are refused.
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
@Suite("TextEditor find bar fresh matches and refused write preservation")
struct TextEditorFindAndMenuRefusedWriteTests {

    private final class Model {
        var text: String
        var selection: TextSelection?
        init(text: String) { self.text = text }
    }

    private func offsets(in model: Model) -> Range<Int>? {
        guard case .selection(let range)? = model.selection?.indices else { return nil }
        return model.text.distance(from: model.text.startIndex, to: range.lowerBound)
            ..< model.text.distance(from: model.text.startIndex, to: range.upperBound)
    }

    @Test("Back-to-back Enter presses in the Replace field requery fresh match offsets")
    func batchedReplaceCurrentUsesFreshMatches() {
        let model = Model(text: "foo bar foo")
        let textBinding = Binding(get: { model.text }, set: { model.text = $0 })
        let harness = InputChainHarness(width: 60, height: 10)
        func view() -> some View {
            TextEditor(text: textBinding)
                .findNavigator(isPresented: .constant(true))
        }

        harness.frame(view())
        harness.frame(view())
        for ch in "foo" {
            harness.press(KeyEvent(character: ch))
            harness.frame(view())
        }

        // Click the "Replace with" field on the Replace row and type "x".
        let frame = harness.frame(view())
        guard let lineIndex = frame.lines.firstIndex(where: { $0.stripped.contains("Replace All") }) else {
            Issue.record("No Replace row in \(frame.lines.map { $0.stripped })")
            return
        }
        let stripped = frame.lines[lineIndex].stripped
        guard let promptRange = stripped.range(of: "Replace") else {
            Issue.record("No Replace field prompt in \(stripped)")
            return
        }
        let fieldCol = stripped.distance(from: stripped.startIndex, to: promptRange.lowerBound) + 1
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: fieldCol, y: lineIndex))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: fieldCol, y: lineIndex))
        harness.frame(view())
        harness.press(KeyEvent(character: "x"))
        harness.frame(view())

        // Send two Enter presses without an intermediate render frame.
        harness.press(KeyEvent(key: .enter))
        harness.press(KeyEvent(key: .enter))
        harness.frame(view())

        #expect(model.text == "x bar x")
    }

    @Test("Refused Replace and Replace All preserve the selected match range and current match")
    func refusedReplacePreservesSelectionAndCurrentMatch() {
        let model = Model(text: "one two one")
        let selectionBinding = Binding<TextSelection?>(
            get: { model.selection },
            set: { model.selection = $0 })
        let harness = InputChainHarness(width: 60, height: 10)
        func view() -> some View {
            TextEditor(text: .constant(model.text), selection: selectionBinding)
                .findNavigator(isPresented: .constant(true))
        }

        harness.frame(view())
        harness.frame(view())
        for ch in "one" {
            harness.press(KeyEvent(character: ch))
            harness.frame(view())
        }
        #expect(offsets(in: model) == 0..<3)

        let frame = harness.frame(view())
        guard let lineIndex = frame.lines.firstIndex(where: { $0.stripped.contains("Replace All") }) else {
            Issue.record("No Replace row in \(frame.lines.map { $0.stripped })")
            return
        }
        let stripped = frame.lines[lineIndex].stripped
        guard let promptRange = stripped.range(of: "Replace") else {
            Issue.record("Replace field not found in \(stripped)")
            return
        }

        // Enter a non-empty replacement so advancing after a replace would jump to "one" at 8..<11.
        let fieldCol = stripped.distance(from: stripped.startIndex, to: promptRange.lowerBound) + 1
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: fieldCol, y: lineIndex))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: fieldCol, y: lineIndex))
        harness.frame(view())
        harness.press(KeyEvent(character: "x"))
        harness.frame(view())

        let updatedFrame = harness.frame(view())
        guard let updatedLine = updatedFrame.lines.firstIndex(where: { $0.stripped.contains("Replace All") }) else {
            Issue.record("No Replace row after typing")
            return
        }
        let updatedStripped = updatedFrame.lines[updatedLine].stripped
        guard let updatedAllRange = updatedStripped.range(of: "Replace All"),
              let updatedReplaceRange = updatedStripped[..<updatedAllRange.lowerBound].range(
                  of: "Replace", options: .backwards)
        else {
            Issue.record("Replace buttons missing after typing in \(updatedStripped)")
            return
        }

        let replaceCol = updatedStripped.distance(from: updatedStripped.startIndex, to: updatedReplaceRange.lowerBound) + 2
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: replaceCol, y: updatedLine))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: replaceCol, y: updatedLine))
        harness.frame(view())
        #expect(offsets(in: model) == 0..<3, "refused Replace altered selection to \(String(describing: offsets(in: model)))")

        let allCol = updatedStripped.distance(from: updatedStripped.startIndex, to: updatedAllRange.lowerBound) + 2
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: allCol, y: updatedLine))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: allCol, y: updatedLine))
        harness.frame(view())
        #expect(offsets(in: model) == 0..<3, "refused Replace All altered selection to \(String(describing: offsets(in: model)))")
    }

    @Test("Refused context-menu Cut and Yank preserve selection and record no undo steps")
    func refusedContextMenuCutAndYankPreserveSelection() {
        let model = Model(text: "hello")
        let manager = UndoManager()
        manager.groupsByEvent = false
        let handler = TextEditorHandler(
            focusID: "editor",
            text: .constant(model.text),
            clipboard: FakeClipboard().access)
        handler.selectionChannel = _TextSelectionChannel(
            Binding(get: { model.selection }, set: { model.selection = $0 }),
            text: .constant(model.text))
        handler.undoManager = manager

        // Kill text on a copy? No: Ctrl-K on a constant binding still records killRing even if the write is refused.
        // Instead select "ell" (1..<4) directly and seed killRing before testing refused menu commands.
        handler.killRing = "xyz"
        _ = handler.handleKeyEvent(KeyEvent(key: .right))
        for _ in 0..<3 {
            _ = handler.handleKeyEvent(KeyEvent(key: .right, shift: true))
        }
        #expect(offsets(in: model) == 1..<4)

        handler.performMenuCommand(.cut)
        #expect(offsets(in: model) == 1..<4, "refused menu Cut dropped selection")
        #expect(manager.canUndo == false, "refused menu Cut recorded an undo step")

        handler.performMenuCommand(.yank)
        #expect(offsets(in: model) == 1..<4, "refused menu Yank dropped selection")
        #expect(manager.canUndo == false, "refused menu Yank recorded an undo step")
    }

    @Test("Before the editor draws, Replace steps on through a binding that normalises the text")
    func replaceStepsThroughANormalisingBinding() throws {
        // No editor, so no handler: Replace writes the bound text itself.
        final class Bar {
            var text = "foo bar foo"
            var query = "foo"
            var replacement = "x"
            var current = 0
            var options = FindOptions()
            var selections: [Int] = []
        }
        let bar = Bar()
        let cache = FindMatchCache()
        let harness = InputChainHarness(width: 60, height: 10)
        func view() -> some View {
            _FindBar(
                // Takes every edit, in capitals: a change, so no refusal.
                text: .string(Binding(get: { bar.text }, set: { bar.text = $0.uppercased() })),
                searched: { .string(bar.text) },
                query: Binding(get: { bar.query }, set: { bar.query = $0 }),
                replacement: Binding(get: { bar.replacement }, set: { bar.replacement = $0 }),
                current: Binding(get: { bar.current }, set: { bar.current = $0 }),
                options: Binding(get: { bar.options }, set: { bar.options = $0 }),
                supportsReplace: true, cache: cache,
                select: { _, index in bar.selections.append(index) }, selected: { _ in nil },
                close: {})
        }

        harness.frame(view())
        let frame = harness.frame(view())
        let row = try #require(frame.lines.firstIndex { $0.stripped.contains("Replace All") })
        let line = frame.lines[row].stripped
        let all = try #require(line.range(of: "Replace All"))
        let replace = try #require(line[..<all.lowerBound].range(of: "Replace", options: .backwards))
        let x = line.distance(from: line.startIndex, to: replace.lowerBound) + 2
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: x, y: row))
        harness.frame(view())
        harness.mouse(MouseEvent(button: .left, phase: .released, x: x, y: row))
        harness.frame(view())

        #expect(bar.text == "X BAR FOO")
        #expect(bar.selections == [0], "Replace did not go on to the next match")
    }
}
