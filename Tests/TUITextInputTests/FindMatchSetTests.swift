//  🖥️ TUI — A Terminal UI framework for Swift
//  FindMatchSetTests.swift
//
//  The find bar's matches found once and carried through the editor's edits
//  (TEXTIN-1), Replace All in one pass as one edit (TEXTIN-2), each match
//  replaced in its own attributes (TEXTIN-5), and the bar selecting through
//  the editor so an attributed editor's selection binding stays live
//  (TEXTIN-3).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("The find bar's matches, kept and carried")
struct FindMatchSetTests {
    final class Box<Value> {
        var value: Value
        init(_ value: Value) { self.value = value }
        var binding: Binding<Value> { Binding(get: { self.value }, set: { self.value = $0 }) }
    }

    /// The characters the random texts are made of: the query's letters in
    /// both cases, a word character, a space, line breaks, and an accented
    /// letter of two bytes.
    static let alphabet: [Character] = ["a", "b", "A", "B", "_", " ", "\n", "é", "a", "b"]

    /// Each match as character offsets.
    static func offsets(_ query: String, in text: String, options: FindOptions = FindOptions()) -> [Range<Int>] {
        FindMatches.matches(of: query, in: text, options: options).map {
            text.distance(from: text.startIndex, to: $0.lowerBound)..<text.distance(from: text.startIndex, to: $0.upperBound)
        }
    }

    // MARK: - Carrying

    /// `before` laid out, edited by `replacement`, and laid out again as the
    /// editor lays its edit out; and `set`, of `before`, carried through it.
    static func carry(
        _ set: FindMatchSet, through replacement: TextEditorReplacement
    ) -> (carried: FindMatchSet, text: String) {
        let before = EditorLayout(text: set.text.string)
        var lines = EditedLines(before.lines)
        lines.apply(replacement)
        guard let edit = before.replacing(lines) else {
            Issue.record("a text of one kind of line break did not splice")
            return (set, set.text.string)
        }
        let markEdit = EditorMarkEdit(edit, from: before)
        let after = before.laidOut(edit, reusingStorage: false)
        return (set.carried(through: markEdit, to: after), after.text)
    }

    @Test(
        "Matches carried through random edits are the matches found afresh",
        arguments: [
            ("ab", FindOptions(ignoresCase: true, placement: .contains)),
            ("ab", FindOptions(ignoresCase: false, placement: .contains)),
            ("a", FindOptions(ignoresCase: true, placement: .startsWith)),
            ("ab", FindOptions(ignoresCase: true, placement: .fullWord)),
            // Overlapping candidates: "aa" in "aaa" is one match, not two.
            ("aa", FindOptions(ignoresCase: true, placement: .contains)),
            ("é", FindOptions(ignoresCase: true, placement: .contains)),
            // A break in the query: searched for whole after every edit.
            ("b\na", FindOptions(ignoresCase: true, placement: .contains)),
        ])
    func carriedMatchesFreshSearch(query: String, options: FindOptions) {
        var random = SplitMix64(seed: UInt64(query.utf8.count) &* 7919 &+ (options.ignoresCase ? 1 : 0))
        var wrong: [String] = []
        for round in 0..<300 {
            let text = random.text(5 + random.below(40), from: Self.alphabet)
            let set = FindMatchSet(query: query, options: options, text: text)
            let lines = EditorLayout(text: text).lines
            // An edit anywhere, from a point to across a few lines, putting in
            // nothing, characters, or line breaks: before, inside and after a
            // match, and joining and splitting lines.
            let startLine = random.below(lines.count)
            let start = TextEditorPosition(line: startLine, column: random.below(lines[startLine].count + 1))
            let endLine = min(lines.count - 1, startLine + random.below(3))
            var end = TextEditorPosition(line: endLine, column: random.below(lines[endLine].count + 1))
            if end < start { end = start }
            let inserted = random.text(random.below(5), from: Self.alphabet)
            let replacement = TextEditorReplacement(
                from: start, to: end,
                with: inserted.split(separator: "\n", omittingEmptySubsequences: false).map { TextCharacters($0) })
            let (carried, after) = Self.carry(set, through: replacement)
            let fresh = FindMatchSet(query: query, options: options, text: after)
            if carried.utf8 != fresh.utf8 || carried.text.string != after {
                wrong.append("round \(round): \(text.debugDescription) → \(after.debugDescription): "
                    + "\(carried.utf8) where a search finds \(fresh.utf8)")
            }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(3))")
    }

    @Test("Edits before, inside and after a match, and across a line join and split")
    func namedEdits() {
        let set = FindMatchSet(query: "cat", options: FindOptions(), text: "a cat\nthe CAT sat\ncat")
        func carried(_ replacement: TextEditorReplacement) -> [Range<Int>] { Self.carry(set, through: replacement).carried.utf8 }
        #expect(set.utf8 == [2..<5, 10..<13, 18..<21] as [Range<Int>])
        // Before: everything after moves.
        #expect(carried(TextEditorReplacement(line: 0, columns: 0..<0, with: ["x"])) == [3..<6, 11..<14, 19..<22] as [Range<Int>])
        // Inside: the match is gone, the others stay or move.
        #expect(carried(TextEditorReplacement(line: 1, columns: 5..<5, with: ["x"])) == [2..<5, 19..<22] as [Range<Int>])
        // After, at the end of a match: it stays, its neighbour moves.
        #expect(carried(TextEditorReplacement(line: 1, columns: 7..<7, with: ["s"])) == [2..<5, 10..<13, 19..<22] as [Range<Int>])
        // A line split inside a match, and a join that makes one.
        #expect(carried(TextEditorReplacement(
            from: TextEditorPosition(line: 0, column: 3), to: TextEditorPosition(line: 0, column: 3), with: [[], []])) == [11..<14, 19..<22] as [Range<Int>])
        let joined = FindMatchSet(query: "cat", options: FindOptions(), text: "ca\nt")
        let join = Self.carry(
            joined, through: TextEditorReplacement(
                from: TextEditorPosition(line: 0, column: 2), to: TextEditorPosition(line: 1, column: 0)))
        #expect(join.text == "cat" && join.carried.utf8 == [0..<3])
    }

    @Test("Ten keys typed with the bar up search the document no more: the matches are carried")
    func keysWithTheBarUpDoNotSearch() {
        let text = Box(String(repeating: "one two three\n", count: 200))
        let harness = InputChainHarness(width: 50, height: 12)
        func view() -> some View { TextEditor(text: text.binding).findNavigator(isPresented: .constant(true)) }
        harness.frame(view())
        harness.frame(view())
        for character in "two" {
            harness.press(KeyEvent(character: character))
            harness.frame(view())
        }
        guard let handler = harness.focusManager.activeSection?.focusables.compactMap({ $0 as? TextEditorHandler }).first,
            let cache = handler.findCache
        else {
            Issue.record("the editor has no handler, or no find cache while the bar is up")
            return
        }
        let searches = cache.searches
        // Off the match the bar selected, which a key would replace.
        handler.moveCursor(toLine: 100, column: 4)
        handler.selectionAnchor = nil
        for character in "xtwo two " {
            _ = handler.handleKeyEvent(KeyEvent(key: .character(character)))
            harness.frame(view())
        }
        _ = handler.handleKeyEvent(KeyEvent(key: .enter))
        harness.frame(view())
        #expect(cache.searches == searches, "\(cache.searches - searches) whole searches for ten keys")
        let found = cache.matches(of: "two", options: FindOptions(), in: text.value)
        #expect(found.utf8 == FindMatchSet(query: "two", options: FindOptions(), text: text.value).utf8)
        #expect(found.count == 202, "the 200 lines' and the two typed")
        // "one xtwo two " and "two three", split by the Return.
        #expect(handler.findColumns(ofLine: 100) == [5..<8, 9..<12] as [Range<Int>])
        #expect(handler.findColumns(ofLine: 101) == [0..<3])
    }

    @Test("Ten keys in an attributed editor with the bar up neither search nor read the whole value")
    func attributedKeysWithTheBarUpDoNotReadTheValue() {
        let text = Box(AttributedString(String(repeating: "one two three\n", count: 200)))
        let harness = InputChainHarness(width: 50, height: 12)
        func view() -> some View { TextEditor(text: text.binding).findNavigator(isPresented: .constant(true)) }
        harness.frame(view())
        harness.frame(view())
        for character in "two" {
            harness.press(KeyEvent(character: character))
            harness.frame(view())
        }
        guard let handler = harness.focusManager.activeSection?.focusables.compactMap({ $0 as? TextEditorHandler }).first,
            let cache = handler.findCache
        else {
            Issue.record("the editor has no handler, or no find cache while the bar is up")
            return
        }
        let searches = cache.searches
        handler.moveCursor(toLine: 100, column: 4)
        handler.selectionAnchor = nil
        // Each whole read of the value's characters: the bar used to make a
        // `String` of it on every evaluation, and compare it with the
        // matches' text byte for byte (H-80).
        let reads = Mutex(0)
        AttributedTextSource.$readReporter.withValue(TaskLocalReporter { reads.withLock { $0 += 1 } }) {
            for character in "xtwo two " {
                _ = handler.handleKeyEvent(KeyEvent(key: .character(character)))
                harness.frame(view())
            }
            _ = handler.handleKeyEvent(KeyEvent(key: .enter))
            harness.frame(view())
        }
        #expect(reads.withLock { $0 } as Int == 0, "the value's characters read whole \(reads.withLock { $0 }) times in ten keys")
        #expect(cache.searches == searches, "\(cache.searches - searches) whole searches for ten keys")
        let characters = String(text.value.characters[...])
        let found = cache.matches(of: "two", options: FindOptions(), in: characters)
        #expect(found.utf8 == FindMatchSet(query: "two", options: FindOptions(), text: characters).utf8)
        #expect(found.count == 202, "the 200 lines' and the two typed")
        #expect(handler.findColumns(ofLine: 100) == [5..<8, 9..<12] as [Range<Int>])
        #expect(handler.findColumns(ofLine: 101) == [0..<3])
        // The app's own value, written whole, is searched once, and read by
        // the editor's source as it takes it. Not by the undo history, which
        // tells it from the text it last wrote by its length
        // (`EditorUndoText.sameContent`), nor by the bar, which read it twice
        // more, once in its body and once again after the walk (`BindingReads`).
        text.value = AttributedString("two\n" + characters)
        reads.withLock { $0 = 0 }
        AttributedTextSource.$readReporter.withValue(TaskLocalReporter { reads.withLock { $0 += 1 } }) {
            harness.frame(view())
        }
        #expect(reads.withLock { $0 } as Int == 1, "the app's value read \(reads.withLock { $0 }) times")
        #expect(cache.searches == searches + 1)
        #expect(cache.current?.count == 203)
    }

    // MARK: - Replacing

    @Test("Replace All in one pass makes the text a match at a time would")
    func replaceAllMatchesNaive() {
        var random = SplitMix64(seed: 0x5EED)
        for _ in 0..<200 {
            let text = random.text(random.below(60), from: Self.alphabet)
            let replacement = ["", "x", "ab", "é", "\n", "abab"][random.below(6)]
            let set = FindMatchSet(query: "ab", options: FindOptions(), text: text)
            var naive = text
            for match in set.utf8.reversed() {
                let view = naive.utf8
                naive.replaceSubrange(
                    view.index(view.startIndex, offsetBy: match.lowerBound)..<view.index(view.startIndex, offsetBy: match.upperBound),
                    with: replacement)
            }
            #expect(FindMatches.replacing(set.utf8, in: text, with: replacement) == naive, "\(text.debugDescription)")
        }
    }

    @Test("Replace All through the editor is the one-pass text, made without laying the document out again")
    func replaceAllThroughTheEditor() {
        // About a megabyte, twenty thousand matches.
        let line = String(repeating: "lorem ipsum dolor sit amet, ", count: 1) + "cat " + String(repeating: "z", count: 18)
        let text = Box(String(repeating: line + "\n", count: 20_000))
        let context = makeRenderContext(width: 40, height: 6)
        let view = TextEditor(text: text.binding).frame(width: 40, height: 6)
        _ = renderToBuffer(view, context: context)
        let handler = context.environment.focusManager!.activeSection!.focusables
            .compactMap { $0 as? TextEditorHandler }.first!
        let set = FindMatchSet(query: "cat", options: FindOptions(), text: text.value)
        #expect(set.count == 20_000)
        let expected = FindMatches.replacing(set.utf8, in: text.value, with: "dog")
        let layouts = Mutex(0)
        EditorLayout.$buildReporter.withValue(TaskLocalReporter { layouts.withLock { $0 += 1 } }, operation: {
            _ = handler.recordingUndoStep {
                handler.replace(set.utf8, with: "dog")
                return true
            }
            _ = renderToBuffer(view, context: context)
        })
        #expect(text.value == expected)
        #expect(layouts.withLock { $0 } as Int == 0, "the document was laid out whole again")
    }

    @Test("Replace All in an attributed editor keeps every run between its matches")
    func replaceAllKeepsRuns() {
        typealias Runs = SelectionTestText
        let text = Box(Runs.runs([("cat ", Runs.blue), ("RED", Runs.red), (" cat", Runs.green)]))
        let context = makeRenderContext(width: 30, height: 4)
        let view = TextEditor(text: text.binding).frame(width: 30, height: 4)
        _ = renderToBuffer(view, context: context)
        let handler = context.environment.focusManager!.activeSection!.focusables
            .compactMap { $0 as? TextEditorHandler }.first!
        let set = FindMatchSet(query: "cat", options: FindOptions(), text: String(text.value.characters))
        _ = handler.recordingUndoStep {
            handler.replace(set.utf8, with: "dog")
            return true
        }
        #expect(String(text.value.characters) == "dog RED dog")
        let inks = text.value.runs.flatMap { run in
            Array(repeating: run.foregroundColor, count: text.value[run.range].characters.count)
        }
        let (blue, red, green) = (Runs.blue, Runs.red, Runs.green)
        #expect(inks == [blue, blue, blue, blue, red, red, red, green, green, green, green], "\(inks)")
    }

    // MARK: - The selection binding

    @Test("An attributed editor's selection binding is written while the bar is up and after it closes")
    func attributedSelectionStaysLive() {
        typealias Runs = SelectionTestText
        let text = Box(Runs.runs([("cat ", Runs.blue), ("RED", Runs.red), (" cat", Runs.green)]))
        let selection = Box(AttributedTextSelection())
        let presented = Box(true)
        let harness = InputChainHarness(width: 40, height: 8)
        func view() -> some View {
            TextEditor(text: text.binding, selection: selection.binding).findNavigator(isPresented: presented.binding)
        }
        func selected() -> Range<Int>? {
            guard case .ranges(let ranges) = selection.value.indices(in: text.value), let range = ranges.ranges.first
            else { return nil }
            let characters = text.value.characters
            return characters.distance(from: characters.startIndex, to: range.lowerBound)
                ..< characters.distance(from: characters.startIndex, to: range.upperBound)
        }
        harness.frame(view())
        harness.frame(view())
        for character in "cat" {
            harness.press(KeyEvent(character: character))
            harness.frame(view())
        }
        #expect(selected() == 0..<3, "the bar's match is not in the app's selection")
        harness.press(KeyEvent(key: .escape))
        harness.frame(view())
        #expect(presented.value == false)
        guard let handler = harness.focusManager.activeSection?.focusables.compactMap({ $0 as? TextEditorHandler }).first
        else {
            Issue.record("no editor handler")
            return
        }
        for _ in 0..<2 { _ = handler.handleKeyEvent(KeyEvent(key: .right, shift: true)) }
        harness.frame(view())
        #expect(selected() == 0..<5, "the app's selection did not follow Shift-Right")
    }

    @Test("Canonically equivalent texts with shifted UTF-8 byte offsets do not reuse stale match offsets")
    func canonicalEquivalenceDoesNotReuseStaleByteOffsets() {
        // Same 8-byte UTF-8 length and canonically equal (`==`), but "x" sits
        // at byte 4..<5 in `nfdFirst` and byte 3..<4 in `nfcFirst`.
        let nfdFirst = "e\u{0301} x \u{00E9}"
        let nfcFirst = "\u{00E9} x e\u{0301}"
        #expect(nfdFirst.utf8.count == nfcFirst.utf8.count)
        #expect(nfdFirst == nfcFirst)
        #expect(!EditorMarkStore.isSameText(nfdFirst, nfcFirst))

        let cache = FindMatchCache()
        let first = cache.matches(of: "x", options: FindOptions(), in: nfdFirst)
        #expect(first.utf8 == [4..<5])
        let second = cache.matches(of: "x", options: FindOptions(), in: nfcFirst)
        #expect(second.utf8 == [3..<4])
        #expect(FindMatches.replacing(second.utf8, in: nfcFirst, with: "Y") == "\u{00E9} Y e\u{0301}")
    }
}
