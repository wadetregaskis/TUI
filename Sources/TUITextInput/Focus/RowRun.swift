//  🖥️ TUI — A Terminal UI framework for Swift
//  RowRun.swift
//
//  How many rows each line of a large document wraps into, in runs of lines
//  in a `SummedTree` (B-CHUNK-4): so an edit changes the run its lines are in
//  and the path to it, and moves nothing after it.
//
//  Created by Wade Tregaskis
//  License: MIT

/// A run of a document's lines, as the rows each takes: a leaf of the tree
/// ``RowCounts`` keeps a ``TextBuffer``'s rows in.
struct RowRun: SummedTreeLeaf {
    /// What the tree adds up: the lines, which a run is sliced by, and
    /// their rows.
    struct Summary: SummedTreeSummary {
        /// Lines: the tree's base measure.
        var lines = 0
        /// The lines' rows.
        var rows = 0

        static let zero = Self()

        var length: Int { lines }

        static func + (lhs: Self, rhs: Self) -> Self { Self(lines: lhs.lines + rhs.lines, rows: lhs.rows + rhs.rows) }

        static func - (lhs: Self, rhs: Self) -> Self { Self(lines: lhs.lines - rhs.lines, rows: lhs.rows - rhs.rows) }

        static func += (lhs: inout Self, rhs: Self) { lhs = lhs + rhs }
    }

    /// Shorter than this, a run is merged with a neighbour.
    static let minimumLines = 128
    /// Longer than this, a run is split.
    static let maximumLines = 512
    /// How long a run is made when many lines are counted at once: lines put
    /// into it later split it only after a while.
    static let filledLines = 384

    /// Each line's rows: at least one each, in 32 bits, which more rows than
    /// a line can have fit.
    private(set) var rows: [UInt32]
    /// The counts of ``rows``.
    private(set) var summary: Summary

    init() {
        rows = []
        summary = .zero
    }

    /// A run of lines of so many rows each.
    init(_ rows: [UInt32]) {
        self.rows = rows
        summary = Self.summary(of: rows[...])
    }

    private static func summary(of rows: ArraySlice<UInt32>) -> Summary {
        Summary(lines: rows.count, rows: rows.reduce(0) { $0 + Int($1) })
    }

    var isWellFilled: Bool { rows.count >= Self.minimumLines }

    var isOverfull: Bool { rows.count > Self.maximumLines }

    func slice(_ range: Range<Int>) -> Self { Self(Array(rows[range])) }

    mutating func absorb(_ next: Self) -> Self? {
        rows += next.rows
        summary += next.summary
        guard isOverfull else { return nil }
        let half = rows.count / 2
        let rest = Self(Array(rows[half...]))
        self = Self(Array(rows[..<half]))
        return rest
    }

    mutating func splitOverfull() -> [Self] {
        var runs = Self.runs(of: rows, atMost: Self.maximumLines)
        self = runs.removeFirst()
        return runs
    }

    /// The rows of the lines `range` given way to `replacement`'s.
    mutating func replace(_ range: Range<Int>, with replacement: [UInt32]) {
        summary = summary - Self.summary(of: rows[range]) + Self.summary(of: replacement[...])
        rows.replaceSubrange(range, with: replacement)
    }

    /// The rows of the lines before line `line` of the run.
    func rows(before line: Int) -> Int { Self.summary(of: rows[..<line]).rows }

    /// The line of the run that holds its row `row`, or its last line, and
    /// the rows before that line.
    func line(ofRow row: Int) -> (line: Int, rowsBefore: Int) {
        var before = 0
        for (line, count) in rows.enumerated() {
            if row < before + Int(count) || line == rows.count - 1 { return (line, before) }
            before += Int(count)
        }
        return (0, 0)
    }

    /// `rows` in as few runs of at most `length` lines as hold them, as even
    /// as they can be.
    static func runs(of rows: [UInt32], atMost length: Int = filledLines) -> [Self] {
        let count = (rows.count + length - 1) / length
        guard count > 1 else { return rows.isEmpty ? [] : [Self(rows)] }
        return (0..<count).map { Self(Array(rows[(rows.count * $0 / count)..<(rows.count * ($0 + 1) / count)])) }
    }
}

extension SummedTree<RowRun> {
    /// Adds lines of so many rows each after the last.
    mutating func append(rows: [UInt32]) {
        replace(summary.lines..<summary.lines, with: Self(leaves: RowRun.runs(of: rows)))
    }

    /// The rows of the lines `range` given way to `rows`: in the run that
    /// holds them all, where one does and is left long enough to stand.
    mutating func replaceRows(ofLines range: Range<Int>, with rows: [UInt32]) {
        let isOnlyRun = root.height == 0
        let lower = range.lowerBound
        let isReplaced = modifyLeaf(where: { $0.lines > lower }, { (run: inout RowRun, before: RowRun.Summary) -> Bool in
            let local = (range.lowerBound - before.lines)..<(range.upperBound - before.lines)
            guard local.upperBound <= run.rows.count else { return false }
            guard isOnlyRun || run.rows.count - local.count + rows.count >= RowRun.minimumLines else { return false }
            run.replace(local, with: rows)
            return true
        })
        guard !isReplaced else { return }
        replace(range, with: Self(leaves: RowRun.runs(of: rows)))
    }

    /// The rows of the lines before line `line`, which may be one past the
    /// last.
    func rows(beforeLine line: Int) -> Int {
        let (run, before) = leaf { $0.lines > line }
        return before.rows + run.rows(before: line - before.lines)
    }

    /// The line that holds row `row`, or the last line, and the rows before
    /// it.
    func line(ofRow row: Int) -> (line: Int, rowsBefore: Int) {
        let (run, before) = leaf { $0.rows > row }
        let local = run.line(ofRow: row - before.rows)
        return (before.lines + local.line, before.rows + local.rowsBefore)
    }

    /// Every line's rows, in order.
    var allRows: [UInt32] {
        var rows: [UInt32] = []
        rows.reserveCapacity(summary.lines)
        var cursor = LeafCursor(root: root, at: 0)
        while let (run, _) = cursor.next() { rows += run.rows }
        return rows
    }
}
