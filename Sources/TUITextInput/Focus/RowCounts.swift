//  🖥️ TUI — A Terminal UI framework for Swift
//  RowCounts.swift
//
//  Where each of a document's lines starts among its rows at one width,
//  counted as far as a question needs and on through the rest a slice a
//  frame: what lets a large document's first frame count the rows it draws,
//  not the document.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

/// The first row of each of a document's lines wrapped at one width, counted
/// from its first line as far as asked for (``start(ofLine:)``,
/// ``count(coveringRow:)``, ``rowCount(reaching:)``), and on through the
/// rest so many lines at a time (``countMore(lines:)``) until every line is
/// (``isComplete``).
///
/// Counted from the text's bytes and the lines' starts in bytes and in
/// characters where the lines are a text's (``Source``): a line whose bytes
/// are as many as its characters is ASCII, one that holds no tab, vertical
/// tab or form feed is one cell a character (`memchr` finds the few that do),
/// and such a line no longer than a row is one row, told without its bytes; a
/// longer one is counted from its bytes. Any other line is counted from its
/// characters (``SoftWrapLayout/rowCount(of:width:tabWidth:)``). A
/// ``TextBuffer``'s lines are counted so too, from its chunks' bytes
/// (``BufferRowCounter``). Counted
/// whole, 1.95 M lines of 100 MB of Markdown took 280 ms at a width, in a
/// debug build, on the main actor, in its first frame.
///
/// A `String`'s counts are an array of first rows, which an edit moves after
/// it. A buffer's are a tree of runs of lines (``RowRun``), which an edit
/// changes where it lies, so a key costs the same at any size.
///
/// A reference, so what one copy of a ``WrappedRows`` counts is counted for
/// the others; an edit (``WrappedRows/replaceLines(_:with:of:tabWidth:)``)
/// gives the value it changes counts of its own where they are shared.
final class RowCounts {
    /// What the rows are counted from: the lines, and where each starts in
    /// characters, a break one (empty where that is not known, and each line
    /// is counted from its characters).
    struct Source {
        let lines: EditorLines
        let characterStarts: [Int]
    }

    /// The cells a row may draw on, and how far a tab reaches.
    let width: Int
    let tabWidth: TabWidth

    /// The first row of each line counted, and one past the last counted
    /// line's last row: an array's own; a tree's made, as long as the lines
    /// are many.
    var starts: [Int] {
        guard let tree else { return array }
        var next = 0
        return [0] + tree.allRows.map { rows in
            next += Int(rows)
            return next
        }
    }

    /// The first row of each line counted, and one past the last counted
    /// line's last row: `array.count - 1` lines counted. `[0]` where the
    /// counts are ``tree``'s.
    private var array: [Int]

    /// The rows of each line counted, where the lines are a buffer's.
    private var tree: SummedTree<RowRun>?

    /// How many lines there are.
    private(set) var lineCount: Int

    /// The lines, while some are still to count; let go of while an edit is
    /// made (``releaseSource()``).
    private var source: Source?

    /// How many lines a question about the rows counts before it looks
    /// again whether it has counted far enough (``rowCount(reaching:)``).
    private static let linesBetweenLooks = 1_024

    /// The lines a frame counts of those not counted yet, before it draws
    /// (`TextEditor+Slices.swift`): a number of lines, not a time, so a
    /// frame draws the same rows, and the same scroll bar, on any machine
    /// however loaded, and a document of fewer lines is counted whole in its
    /// first frame, as it was before the rows were counted lazily. About
    /// 7 ms of a debug build's over galley's 100 MB of Markdown, whose
    /// 1.95 M lines it counts in 15 frames.
    static let linesPerFrame = 1 << 17

    /// The lines a frame counts where a test binds it, in place of
    /// ``linesPerFrame``.
    @TaskLocal static var linesPerSlice: Int?

    /// The lines a frame counts: a test's ``linesPerSlice``, or
    /// ``linesPerFrame``.
    static var sliceLines: Int { linesPerSlice ?? linesPerFrame }

    /// The lines of `source` at `width`, none counted yet.
    init(source: Source, width: Int, tabWidth: TabWidth) {
        self.width = width
        self.tabWidth = tabWidth
        self.source = source
        lineCount = source.lines.count
        array = [0]
        tree = source.lines.storage.isBuffer ? SummedTree() : nil
    }

    /// Lines counted already: `starts`, one more than the lines.
    init(starts: [Int], width: Int, tabWidth: TabWidth) {
        self.width = width
        self.tabWidth = tabWidth
        array = starts
        lineCount = starts.count - 1
    }

    /// The counts a tree holds, of `lineCount` lines.
    private init(tree: SummedTree<RowRun>?, array: [Int], lineCount: Int, width: Int, tabWidth: TabWidth) {
        self.width = width
        self.tabWidth = tabWidth
        self.tree = tree
        self.array = array
        self.lineCount = lineCount
    }

    /// A copy of these counts, sharing the lines: an edit's own.
    func copy() -> RowCounts {
        let copy = RowCounts(tree: tree, array: array, lineCount: lineCount, width: width, tabWidth: tabWidth)
        copy.source = source
        return copy
    }

    /// These counts with each line's rows what `rows` makes of them, every
    /// line counted: the rows of a line spaced out
    /// (``WrappedRows/spaced(by:)``).
    func mapped(_ rows: (_ line: Int, _ rows: Int) -> Int) -> RowCounts {
        complete()
        if let tree {
            let mapped = tree.allRows.enumerated().map { UInt32(clamping: rows($0.offset, Int($0.element))) }
            return RowCounts(
                tree: SummedTree(leaves: RowRun.runs(of: mapped)), array: [0], lineCount: lineCount, width: width,
                tabWidth: tabWidth)
        }
        var starts = array
        var next = 0
        for line in 0..<lineCount {
            starts[line] = next
            next += rows(line, array[line + 1] - array[line])
        }
        starts[lineCount] = next
        return RowCounts(starts: starts, width: width, tabWidth: tabWidth)
    }

    /// How many lines are counted.
    var counted: Int { tree?.summary.lines ?? array.count - 1 }

    /// The rows of the lines counted.
    private var countedRows: Int { tree?.summary.rows ?? array[array.count - 1] }

    /// Whether every line is counted.
    var isComplete: Bool { counted >= lineCount }

    /// The rows of the lines counted, and a row for each line not yet: every
    /// row while the counts are complete, and never more than there are, a
    /// line taking a row at least.
    var knownRowCount: Int { countedRows + (lineCount - counted) }

    /// The rows there are, guessed while the counts are not complete: the
    /// lines not yet counted taken to wrap as the counted ones did, never
    /// fewer than ``knownRowCount``. What a scroll bar is drawn to.
    var estimatedRowCount: Int {
        guard !isComplete, counted > 0 else { return knownRowCount }
        let perLine = Double(countedRows) / Double(counted)
        return max(knownRowCount, countedRows + Int(cells: (perLine * Double(lineCount - counted)).rounded()))
    }

    /// The first row of `line`, counting the lines before it that are not
    /// yet; `line` may be the line count, for one past the last row.
    func start(ofLine line: Int) -> Int {
        if line > counted { countLines(counted..<min(line, lineCount)) }
        if let tree { return tree.rows(beforeLine: min(line, counted)) }
        return array[min(line, counted)]
    }

    /// The line `row` is in and that line's first row, counting the lines up
    /// to it that are not counted yet: the last line, for a row past them all.
    func line(ofRow row: Int) -> (line: Int, start: Int) {
        count(coveringRow: row)
        if let tree {
            let (line, start) = tree.line(ofRow: row)
            return (line, start)
        }
        // The last line starting at or before `row`, among those counted.
        var low = 0
        var high = min(lineCount, array.count) - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if array[middle] <= row { low = middle } else { high = middle - 1 }
        }
        return (low, array[low])
    }

    /// Counts lines until one starts after `row`, or every line is counted:
    /// so the line `row` belongs to is counted.
    func count(coveringRow row: Int) {
        while !isComplete, countedRows <= row {
            // A line takes a row at least: so many more lines reach `row`.
            countLines(counted..<min(lineCount, counted + max(64, row - countedRows + 1)))
        }
    }

    /// The rows there are where they are fewer than `needed`, else a number
    /// of them at least `needed`: counting only as far as it takes to know
    /// which. What a clamp to the last row asks, where it moves nothing that
    /// is `needed` rows or fewer from the start.
    func rowCount(reaching needed: Int) -> Int {
        while !isComplete, knownRowCount < needed {
            countLines(counted..<(counted + min(lineCount - counted, Self.linesBetweenLooks)))
        }
        return knownRowCount
    }

    /// Counts every line not yet counted.
    func complete() {
        countLines(counted..<lineCount)
    }

    /// The render pass these rows last counted a frame's slice in
    /// (``countMore(lines:inPass:)``).
    private var slicedPass: UInt32?

    /// Counts the next `quota` lines not counted yet, or the rest where
    /// fewer are left: once in render pass `pass`, however often the frame
    /// is walked, where a pass is given.
    ///
    /// - Returns: Whether every line is counted.
    @discardableResult
    func countMore(lines quota: Int, inPass pass: UInt32? = nil) -> Bool {
        guard pass == nil || slicedPass != pass else { return isComplete }
        slicedPass = pass
        countLines(counted..<(counted + min(lineCount - counted, max(1, quota))))
        return isComplete
    }

    /// Lets go of the lines while an edit is made, so the layout making it
    /// holds the only reference to its arrays and splices them in place
    /// (``EditorLayout/laidOut(_:reusingStorage:)``); the edit hands the
    /// lines it leaves back (``replace(_:with:source:)``). A line left to
    /// count meanwhile is taken as a row.
    func releaseSource() {
        source = nil
    }

    /// The lines `replaced` given way to lines whose counts are `rows` (one
    /// each), the lines after them moved by as many rows as that adds or
    /// takes away, and `source` the lines to count the rest from.
    ///
    /// Where the lines replaced reach past those counted, the counts stop
    /// before them, and the lines in their place are counted with the rest.
    func replace(_ replaced: Range<Int>, with rows: [Int], source: Source) {
        let lineShift = rows.count - replaced.count
        lineCount += lineShift
        self.source = source
        if tree != nil {
            if replaced.upperBound <= counted {
                tree?.replaceRows(ofLines: replaced, with: rows.map { UInt32(clamping: $0) })
            } else if replaced.lowerBound < counted {
                tree?.replace(replaced.lowerBound..<counted, with: SummedTree())
            }
            return
        }
        guard replaced.upperBound <= counted else {
            array.removeSubrange(min(array.count, replaced.lowerBound + 1)...)
            return
        }
        var ends: [Int] = []
        ends.reserveCapacity(rows.count)
        var next = array[replaced.lowerBound]
        for count in rows {
            next += count
            ends.append(next)
        }
        let shift = next - array[replaced.upperBound]
        // A line's row ends are the next line's starts: those of the lines
        // replaced give way to the new lines', and the rest move.
        array.replaceSubrange((replaced.lowerBound + 1)..<(replaced.upperBound + 1), with: ends)
        EditorLayout.shift(&array, from: replaced.lowerBound + 1 + ends.count, by: shift)
    }

    /// The lines `replaced` given way to `replacement` of `source`, counted
    /// without building per-line `SoftWrapLayout`s: from the buffer's chunks or
    /// the text's bytes where available, otherwise via
    /// ``SoftWrapLayout/rowCount(of:width:tabWidth:)``.
    func replace(_ replaced: Range<Int>, withLines replacement: Range<Int>, source: Source) {
        let lineShift = replacement.count - replaced.count
        let wasCounted = replaced.upperBound <= counted
        lineCount += lineShift
        self.source = source
        if tree != nil {
            if wasCounted {
                tree?.replaceRows(ofLines: replaced, with: rows(ofBufferLines: replacement))
            } else if replaced.lowerBound < counted {
                tree?.replace(replaced.lowerBound..<counted, with: SummedTree())
            }
            return
        }
        guard wasCounted else {
            array.removeSubrange(min(array.count, replaced.lowerBound + 1)...)
            return
        }
        var ends = [Int](repeating: 0, count: replacement.count)
        let startRow = array[replaced.lowerBound]
        if !replacement.isEmpty {
            let lines = source.lines
            let fromBytes: Bool? =
                lines.isReadFromText && source.characterStarts.count == lineCount && lines.count == lineCount
                ? unsafe lines.storage.withContiguousBytes { bytes in
                    ends.withUnsafeMutableBufferPointer { out in
                        unsafe countLines(
                            replacement, in: bytes, source: source, startingAt: startRow,
                            into: out, destinationOffset: 0)
                    }
                    return true
                } : nil
            if fromBytes == nil {
                let budget = max(1, width)
                var next = startRow
                for (offset, line) in replacement.enumerated() {
                    next += SoftWrapLayout.rowCount(of: lines.uncached(line), width: budget, tabWidth: tabWidth)
                    ends[offset] = next
                }
            }
        }
        let endRow = ends.last ?? startRow
        let shift = endRow - array[replaced.upperBound]
        array.replaceSubrange((replaced.lowerBound + 1)..<(replaced.upperBound + 1), with: ends)
        EditorLayout.shift(&array, from: replaced.lowerBound + 1 + ends.count, by: shift)
    }

    /// Counts the lines `range`, the next after those counted.
    private func countLines(_ range: Range<Int>) {
        guard !range.isEmpty else { return }
        assert(range.lowerBound == counted, "lines are counted in order")
        if tree != nil {
            tree?.append(rows: rows(ofBufferLines: range))
            return
        }
        let first = array.count
        // An array's, not `repeatElement`'s: a debug build appended that an
        // element at a time through its iterator, 60% of a slice.
        array.append(contentsOf: [Int](repeating: 0, count: range.count))
        guard let source else {
            // No lines to read, while an edit is made: a row each.
            for (offset, line) in range.enumerated() { array[first + offset] = array[line] + 1 }
            return
        }
        let lines = source.lines
        let startRow = array[range.lowerBound]
        let fromBytes: Bool? =
            lines.isReadFromText && source.characterStarts.count == lineCount && lines.count == lineCount
            ? unsafe lines.storage.withContiguousBytes { bytes in
                array.withUnsafeMutableBufferPointer { out in
                    unsafe countLines(
                        range, in: bytes, source: source, startingAt: startRow,
                        into: out, destinationOffset: range.lowerBound + 1)
                }
                return true
            } : nil
        guard fromBytes == nil else { return }
        let budget = max(1, width)
        var rows = startRow
        for line in range {
            rows += SoftWrapLayout.rowCount(of: lines.uncached(line), width: budget, tabWidth: tabWidth)
            array[line + 1] = rows
        }
    }

    /// The rows of each of a buffer's lines `range`, counted from its chunks'
    /// bytes; a row each, with no lines to read, while an edit is made.
    private func rows(ofBufferLines range: Range<Int>) -> [UInt32] {
        guard let lines = source?.lines, case .buffer(let buffer) = lines.storage, lines.count == lineCount else {
            return [UInt32](repeating: 1, count: range.count)
        }
        return BufferRowCounter(width: width, tabWidth: tabWidth).rows(ofLines: range, in: buffer)
    }

    /// ``countLines(_:)`` from the text's bytes, `bytes`, writing cumulative
    /// row ends starting at `destinationOffset` in `out`.
    private func countLines(
        _ range: Range<Int>,
        in bytes: UnsafeBufferPointer<UInt8>,
        source: Source,
        startingAt initialRows: Int,
        into out: UnsafeMutableBufferPointer<Int>,
        destinationOffset: Int
    ) {
        let count = lineCount
        let total = bytes.count
        let budget = SoftWrapLayout.budget(ofWidth: width)
        let lines = source.lines
        // The bytes of the lines counted: no tab looked for past them.
        let byteEnd = range.upperBound < count ? lines.starts[range.upperBound] : total
        /// The offset of the first `byte` from `start` on, or `byteEnd`.
        func next(_ byte: UInt8, from start: Int) -> Int {
            guard start < byteEnd, let base = bytes.baseAddress,
                let found = unsafe memchr(base + start, Int32(byte), byteEnd - start)
            else { return byteEnd }
            return unsafe UnsafeRawPointer(base).distance(to: UnsafeRawPointer(found))
        }
        let firstByte = lines.starts[range.lowerBound]
        // The next tab, vertical tab and form feed: never before the line
        // being counted.
        var (tab, verticalTab, formFeed) = (next(0x09, from: firstByte), next(0x0B, from: firstByte), next(0x0C, from: firstByte))
        var rows = initialRows
        // Through the arrays' buffers: subscripted, each read a call and a
        // check in a debug build.
        lines.starts.withUnsafeBufferPointer { lineStarts in
            source.characterStarts.withUnsafeBufferPointer { characterStarts in
                var line = range.lowerBound
                var dest = destinationOffset
                while line < range.upperBound {
                    let start = unsafe lineStarts[line]
                    let nextStart = line + 1 < count ? unsafe lineStarts[line + 1] : total
                    var end = nextStart
                    let characters: Int
                    if line + 1 < count {
                        end -= unsafe Self.breakLength(endingAt: nextStart, from: start, in: bytes)
                        characters = unsafe characterStarts[line + 1] - characterStarts[line] - 1
                    } else {
                        characters = lines.uncached(line).count
                    }
                    if end - start == characters, tab >= end, verticalTab >= end, formFeed >= end {
                        if characters <= budget {
                            rows += 1
                        } else {
                            rows += unsafe SoftWrapLayout.rowCount(
                                ofPlain: UnsafeBufferPointer(rebasing: bytes[start..<end]), budget: budget)
                        }
                    } else {
                        rows += SoftWrapLayout.rowCount(of: lines.uncached(line), width: width, tabWidth: tabWidth)
                    }
                    unsafe out[dest] = rows
                    if tab < nextStart { tab = next(0x09, from: nextStart) }
                    if verticalTab < nextStart { verticalTab = next(0x0B, from: nextStart) }
                    if formFeed < nextStart { formFeed = next(0x0C, from: nextStart) }
                    line += 1
                    dest += 1
                }
            }
        }
    }

    /// The bytes of the line break that ends at `end`, in a line that starts
    /// at `start`: a CRLF's two, or a lone CR's or LF's one.
    private static func breakLength(endingAt end: Int, from start: Int, in bytes: UnsafeBufferPointer<UInt8>) -> Int {
        guard end - 2 >= start, unsafe bytes[end - 1] == 0x0A else { return 1 }
        return unsafe bytes[end - 2] == 0x0D ? 2 : 1
    }
}
