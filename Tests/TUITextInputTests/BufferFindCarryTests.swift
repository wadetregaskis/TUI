//  🖥️ TUI — A Terminal UI framework for Swift
//  BufferFindCarryTests.swift
//
//  The find bar's matches in a `TextBuffer`, held in a tree and carried
//  through edits: the matches a `String` of the edited text has, for queries
//  with line breaks too, whether or not the search had reached the edit; and
//  a key that leaves the runs of matches it did not reach the ones they were.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@_spi(TextBuffer) @testable import TUITextInput

@MainActor
@Suite("Find over a TextBuffer: the matches carried")
struct BufferFindCarryTests {
    /// The matches in `buffer`'s tree.
    static func tree(_ set: FindMatchSet) throws -> SummedTree<FindMatchRun> {
        guard case .tree(let tree) = set.matches else {
            Issue.record("a buffer's matches are not in a tree")
            throw CancellationError()
        }
        return tree
    }

    /// Checks `found`, a buffer's matches as far as they are searched for,
    /// against a search of its text as one `String`: every match that starts
    /// before the search's reach, and each question asked of them.
    static func check(_ found: FindMatchSet, _ random: inout SplitMix64, _ label: String) throws {
        let comment = Comment(rawValue: label)
        let text = found.text.string
        let expected = FindMatchSet(query: found.query, options: found.options, text: text).utf8
        let reached = found.isComplete ? expected : Array(expected.prefix { $0.upperBound <= found.searched })
        #expect(found.utf8 == reached, comment)
        #expect(found.count == reached.count, comment)
        #expect(expected.count == reached.count || expected[reached.count].lowerBound >= found.searched, comment)
        #expect(try tree(found).summary.bytes == found.searched, comment)
        let list = FindMatchList.array(reached)
        for _ in 0..<8 {
            let offset = Int.random(in: 0...text.utf8.count, using: &random)
            #expect(found.matches.firstIndex(startingAtOrAfter: offset) == list.firstIndex(startingAtOrAfter: offset), "\(label): at \(offset)")
            let bytes = offset..<(offset + Int.random(in: 0..<300, using: &random))
            #expect(Array(found.matches.touching(bytes)) == Array(list.touching(bytes)), "\(label): in \(bytes)")
            if let index = reached.indices.randomElement(using: &random) {
                #expect(found.matches[index] == reached[index], "\(label): match \(index)")
            }
        }
    }

    /// Checks the shape of `tree`: no run too long, or too short beside others.
    static func expectSound(_ tree: SummedTree<FindMatchRun>, _ label: String) {
        var runs: [Int] = []
        var cursor = SummedTree<FindMatchRun>.LeafCursor(root: tree.root, at: 0)
        while let (run, _) = cursor.next() {
            runs.append(run.matches.count)
            #expect(run.matches.allSatisfy { $0.lowerBound >= 0 && $0.upperBound <= run.summary.bytes }, "\(label)")
        }
        #expect(runs.allSatisfy { $0 <= FindMatchRun.maximumMatches }, "\(label): \(runs)")
        #expect(runs.count < 2 || runs.allSatisfy { $0 >= FindMatchRun.minimumMatches }, "\(label): \(runs)")
    }

    @Test(
        "Matches carried through random edits are the edited text's, however far the search had reached",
        arguments: ["a", "ab", "é", "a\nb", "\n\n", "\n", "b\n\na"], [Int.max, 2])
    func randomEdits(query: String, slices: Int) throws {
        var random = SplitMix64(seed: UInt64(query.utf8.reduce(7) { $0 &* 31 &+ Int($1) }))
        // Runs of line breaks for a query that has one, so that an edit moves
        // where the matches after it fall.
        let isRuns = query.contains("\n")
        let text =
            isRuns
            ? (0..<9_000).map { _ in ["a", "b", "\n", "\n\n\n", "\n\n\n\n"].randomElement(using: &random)! }.joined()
            : BufferFindTests.text(&random, length: 24_000, endings: ["\n"], isPlain: true)
        let editor = SeamEditor(EditorLayout(buffer: TextBuffer(text)))
        let options = FindMatchASCIITests.allOptions.randomElement(using: &random)!
        editor.find(query, options: options, bytes: 5_000, slices: slices)
        for step in 0..<120 {
            let total = editor.layout.storage.utf8Count
            // About where the search has reached, a third of the time.
            let isNear = Int.random(in: 0..<3, using: &random) == 0
            let reached = (editor.found?.searched ?? 0) + Int.random(in: -30...30, using: &random)
            let place = isNear ? reached : Int.random(in: 0...total, using: &random)
            let long = Int.random(in: 0..<10, using: &random) == 0 ? 6_000 : 4
            let ends = [place, place + Int.random(in: 0..<long, using: &random)].map { offset -> Int in
                editor.moveCaret(to: offset)
                return editor.caret
            }
            let run = (0..<long).map { _ in ["a", "b", "ab", " ", "\n", "é"].randomElement(using: &random)! }.joined()
            let typed = ["", "a", "b", "ab", "\n", "\n\n", "a\nb", "é", "x", run]
            editor.replace(ends[0]..<max(ends[0], ends[1]), with: typed.randomElement(using: &random)!)
            if step.isMultiple(of: 30) { editor.searchOn(bytes: 3_000, slices: 1) }
            let found = try #require(editor.found)
            let label = "\(query.debugDescription) \(options), step \(step)"
            if step.isMultiple(of: 4) { try Self.check(found, &random, label) }
            Self.expectSound(try Self.tree(found), label)
        }
        editor.searchOn(bytes: 5_000)
        try Self.check(try #require(editor.found), &random, "\(query.debugDescription), at the end")
    }

    /// An edit is told by the bytes the two texts do not share, so a break
    /// typed into a run of them is one put in at the run's end: what moves
    /// the pairs after an edit is what lies between two runs.
    @Test("What parts two runs of line breaks taken out, or put in, moves every pair after it", arguments: [8_000, 8_001])
    func pairsShift(length: Int) throws {
        var random = SplitMix64(seed: 1)
        let run = String(repeating: "\n", count: length)
        let text = "one" + run + "\nx" + run + "y" + run + "z\n\n"
        for query in ["\n\n", "\n\n\n"] {
            let editor = SeamEditor(EditorLayout(buffer: TextBuffer(text)))
            editor.find(query, bytes: 1_000)
            let place = 4 + length
            let steps: [(Range<Int>, String)] = [
                (place..<(place + 1), ""), (place..<place, "\n"), (place..<place, "ab"), (place..<(place + 2), "\n"),
                (10..<13, ""), (0..<4, "\n"),
            ]
            for (range, replacement) in steps {
                editor.replace(range, with: replacement)
                try Self.check(
                    try #require(editor.found), &random,
                    "\(query.debugDescription), \(range) to \(replacement.debugDescription)")
            }
        }
    }

    @Test("A key leaves the runs of matches it did not reach the ones they were, before it and after")
    func aKeySharesTheRest() throws {
        let editor = SeamEditor(EditorLayout(buffer: TextBuffer(String(repeating: "a line, ok\n", count: 40_000))))
        editor.find("ok", bytes: 1 << 20)
        let before = try Self.tree(try #require(editor.found))
        #expect(before.root.children.count > 1)
        editor.moveCaret(to: 220_000)
        editor.type("ok")
        let after = try Self.tree(try #require(editor.found))
        #expect(after.summary.matches == 40_001)
        #expect(after.root.children.count == before.root.children.count)
        let shared = zip(before.root.children, after.root.children).count { $0.node === $1.node }
        #expect(shared == before.root.children.count - 1)
    }
}
