//  🖥️ TUI — A Terminal UI framework for Swift
//  BufferRowTreeTests.swift
//
//  The rows of a `TextBuffer`'s lines, kept in a tree of runs, against the
//  array of first rows a `String`'s are kept in: every question the editor
//  asks of them, over the same random edits, with some, all or none of the
//  lines counted.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@_spi(TextBuffer) @testable import TUITextInput

/// A test's document wrapped at one width over each kind of text, edited as
/// one.
@MainActor
struct TwinRows {
    /// Over the array of a `String`'s rows, and over the tree of a buffer's.
    private(set) var string: WrappedRows
    private(set) var buffer: WrappedRows
    /// The lines, as each step left them.
    private(set) var lines: [String]
    let width: Int

    init(_ lines: [String], width: Int) {
        self.lines = lines
        self.width = width
        let layouts = Self.layouts(of: lines)
        string = WrappedRows(counting: layouts.string.rowCountSource, width: width, tabWidth: .periodic(4))
        buffer = WrappedRows(counting: layouts.buffer.rowCountSource, width: width, tabWidth: .periodic(4))
    }

    private static func layouts(of lines: [String]) -> (string: EditorLayout, buffer: EditorLayout) {
        let text = lines.joined(separator: "\n")
        return (EditorLayout(text: text), EditorLayout(buffer: TextBuffer(text)))
    }

    /// Replaces the lines `range` with `new` in both, as an edit's layout does.
    mutating func replace(_ range: Range<Int>, with new: [String]) {
        lines.replaceSubrange(range, with: new)
        let layouts = Self.layouts(of: lines)
        let replacement = range.lowerBound..<(range.lowerBound + new.count)
        string.releaseLines()
        buffer.releaseLines()
        string.replaceLines(range, with: replacement, of: layouts.string.rowCountSource, tabWidth: .periodic(4))
        buffer.replaceLines(range, with: replacement, of: layouts.buffer.rowCountSource, tabWidth: .periodic(4))
    }

    /// Counts a frame's slice of so many lines in both.
    func count(_ quota: Int) -> (string: Bool, buffer: Bool) {
        (string.countMore(lines: quota), buffer.countMore(lines: quota))
    }
}

@MainActor
@Suite("Rows of a TextBuffer's lines, in a tree")
struct BufferRowTreeTests {
    /// `count` lines of up to a few rows each.
    static func lines(_ random: inout SplitMix64, _ count: Int) -> [String] {
        (0..<count).map { _ in
            Int.random(in: 0..<30, using: &random) == 0
                ? "\ttab é 日本語 " + String(repeating: "w ", count: Int.random(in: 0..<90, using: &random))
                : String(repeating: "word ", count: Int.random(in: 0..<12, using: &random))
        }
    }

    /// Checks one set of rows against the other at `rows` and `lines`, asking
    /// nothing that counts more lines than it must.
    static func check(_ string: WrappedRows, _ buffer: WrappedRows, _ random: inout SplitMix64, _ label: String) {
        let comment = Comment(rawValue: label)
        #expect(buffer.countedLines == string.countedLines, comment)
        #expect(buffer.isCounted == string.isCounted, comment)
        #expect(buffer.estimatedRowCount == string.estimatedRowCount, comment)
        let known = string.estimatedRowCount
        for row in [0, 1, known / 2, Int.random(in: 0...known, using: &random)] {
            #expect(buffer.placement(ofRow: row) == string.placement(ofRow: row), "\(label): row \(row)")
            #expect(buffer.contains(row: row) == string.contains(row: row), "\(label): row \(row)")
            #expect(buffer.clampedTop(row, height: 20) == string.clampedTop(row, height: 20), "\(label): row \(row)")
            #expect(buffer.textRow(atOrAfter: row) == string.textRow(atOrAfter: row), "\(label): row \(row)")
        }
        let line = Int.random(in: 0..<string.lines.count, using: &random)
        #expect(buffer.row(line: line, rowInLine: 1) == string.row(line: line, rowInLine: 1), "\(label): line \(line)")
        #expect(buffer.textRowCount(ofLine: line) == string.textRowCount(ofLine: line), "\(label): line \(line)")
        #expect(buffer.countedLines == string.countedLines, comment)
    }

    @Test(
        "Every question about the rows has one answer over both, through random edits",
        arguments: [(UInt64(1), 0), (2, 40), (3, 700), (4, 6_000), (5, 6_000)])
    func randomEdits(seed: UInt64, count: Int) {
        var random = SplitMix64(seed: seed)
        var twins = TwinRows([""] + Self.lines(&random, count), width: 24)
        for step in 0..<150 {
            let label = "seed \(seed), step \(step)"
            let total = twins.lines.count
            let start = Int.random(in: 0..<total, using: &random)
            switch Int.random(in: 0..<12, using: &random) {
            case 0:
                // Many lines gone, runs of them whole.
                twins.replace(start..<min(total, start + Int.random(in: 1..<1_500, using: &random)), with: [""])
            case 1:
                twins.replace(start..<(start + 1), with: Self.lines(&random, Int.random(in: 1..<1_500, using: &random)))
            case 2, 3:
                let counted = twins.count(Int.random(in: 1..<900, using: &random))
                #expect(counted.string == counted.buffer, "\(label)")
            case 4, 5, 6:
                let end = min(total, start + Int.random(in: 1..<4, using: &random))
                twins.replace(start..<end, with: Self.lines(&random, Int.random(in: 1..<4, using: &random)))
            default:
                twins.replace(start..<(start + 1), with: Self.lines(&random, 1))
            }
            if step.isMultiple(of: 3) { Self.check(twins.string, twins.buffer, &random, label) }
        }
        #expect(twins.buffer.rowStarts == twins.string.rowStarts, "seed \(seed)")
        #expect(twins.buffer.rowCount == twins.string.rowCount, "seed \(seed)")
        let laidOut = twins.lines.map { SoftWrapLayout(TextCharacters($0), width: 24, tabWidth: .periodic(4)).rowCount }
        #expect(zip(twins.buffer.rowStarts.dropFirst(), twins.buffer.rowStarts).map { $0 - $1 } == laidOut, "seed \(seed)")
    }

    @Test("Rows spaced by their lines' gaps, and spaced again, are the same over both")
    func spaced() {
        var random = SplitMix64(seed: 9)
        let twins = TwinRows(Self.lines(&random, 2_000), width: 24)
        let gaps = (0..<2_000).map { $0.isMultiple(of: 7) ? 2 : 0 }
        var (string, buffer) = (twins.string.spaced(by: gaps), twins.buffer.spaced(by: gaps))
        for label in ["spaced", "spaced again", "spaced by none"] {
            #expect(buffer.rowStarts == string.rowStarts, "\(label)")
            for _ in 0..<20 { Self.check(string, buffer, &random, label) }
            #expect(buffer.placement(ofRow: string.rowCount + 5) == string.placement(ofRow: string.rowCount + 5), "\(label)")
            string = string.spaced(by: label == "spaced" ? gaps.reversed() : nil)
            buffer = buffer.spaced(by: label == "spaced" ? gaps.reversed() : nil)
        }
    }

    @Test("Runs of lines are never too long, nor too short beside others, whatever is taken out and put in", arguments: UInt64(1)...4)
    func runsStayFilled(seed: UInt64) {
        var random = SplitMix64(seed: seed)
        var tree = SummedTree<RowRun>()
        var rows: [UInt32] = []
        for step in 0..<400 {
            // As often growing as shrinking, by a few lines or by runs.
            let most = Int.random(in: 0..<8, using: &random) == 0 ? 3_000 : 60
            let lower = Int.random(in: 0...rows.count, using: &random)
            let upper = min(rows.count, lower + Int.random(in: 0..<most, using: &random))
            let new = (0..<Int.random(in: 0..<most, using: &random)).map { _ in UInt32.random(in: 1...5, using: &random) }
            rows.replaceSubrange(lower..<upper, with: new)
            tree.replaceRows(ofLines: lower..<upper, with: new)
            var runs: [Int] = []
            var cursor = SummedTree<RowRun>.LeafCursor(root: tree.root, at: 0)
            while let (run, _) = cursor.next() { runs.append(run.rows.count) }
            #expect(runs.allSatisfy { $0 <= RowRun.maximumLines }, "seed \(seed), step \(step): \(runs)")
            #expect(runs.count < 2 || runs.allSatisfy { $0 >= RowRun.minimumLines }, "seed \(seed), step \(step): \(runs)")
            #expect(tree.summary.rows == rows.reduce(0) { $0 + Int($1) }, "seed \(seed), step \(step)")
        }
        #expect(tree.allRows == rows)
    }

    @Test("A line changed leaves the runs of lines around it the ones they were")
    func anEditSharesTheRest() throws {
        var random = SplitMix64(seed: 3)
        var tree = SummedTree<RowRun>()
        tree.append(rows: (0..<40_000).map { _ in UInt32.random(in: 1...3, using: &random) })
        let before = tree
        tree.replaceRows(ofLines: 20_000..<20_001, with: [9])
        #expect(tree.summary.lines == 40_000)
        #expect(tree.rows(beforeLine: 20_001) - tree.rows(beforeLine: 20_000) == 9)
        let shared = zip(before.root.children, tree.root.children).count { $0.node === $1.node }
        #expect(tree.root.children.count >= 2)
        #expect(shared == tree.root.children.count - 1)
    }
}
