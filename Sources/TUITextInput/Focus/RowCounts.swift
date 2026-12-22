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
    /// line's last row: `starts.count - 1` lines counted.
    private(set) var starts: [Int]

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
        starts = [0]
    }

    /// Lines counted already: `starts`, one more than the lines.
    init(starts: [Int], width: Int, tabWidth: TabWidth) {
        self.width = width
        self.tabWidth = tabWidth
        self.starts = starts
        lineCount = starts.count - 1
    }

    /// A copy of these counts, sharing the lines: an edit's own.
    func copy() -> RowCounts {
        let copy = RowCounts(starts: starts, width: width, tabWidth: tabWidth)
        copy.lineCount = lineCount
        copy.source = source
        return copy
    }

    /// How many lines are counted.
    var counted: Int { starts.count - 1 }

    /// Whether every line is counted.
    var isComplete: Bool { counted >= lineCount }

    /// The rows of the lines counted, and a row for each line not yet: every
    /// row while the counts are complete, and never more than there are, a
    /// line taking a row at least.
    var knownRowCount: Int { starts[counted] + (lineCount - counted) }

    /// The rows there are, guessed while the counts are not complete: the
    /// lines not yet counted taken to wrap as the counted ones did, never
    /// fewer than ``knownRowCount``. What a scroll bar is drawn to.
    var estimatedRowCount: Int {
        guard !isComplete, counted > 0 else { return knownRowCount }
        let perLine = Double(starts[counted]) / Double(counted)
        return max(knownRowCount, starts[counted] + Int(cells: (perLine * Double(lineCount - counted)).rounded()))
    }

    /// The first row of `line`, counting the lines before it that are not
    /// yet; `line` may be the line count, for one past the last row.
    func start(ofLine line: Int) -> Int {
        if line > counted { countLines(counted..<min(line, lineCount)) }
        return starts[min(line, counted)]
    }

    /// Counts lines until one starts after `row`, or every line is counted:
    /// so the line `row` belongs to is counted.
    func count(coveringRow row: Int) {
        while !isComplete, starts[counted] <= row {
            // A line takes a row at least: so many more lines reach `row`.
            countLines(counted..<min(lineCount, counted + max(64, row - starts[counted] + 1)))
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
        guard replaced.upperBound <= counted else {
            starts.removeSubrange(min(starts.count, replaced.lowerBound + 1)...)
            return
        }
        var ends: [Int] = []
        ends.reserveCapacity(rows.count)
        var next = starts[replaced.lowerBound]
        for count in rows {
            next += count
            ends.append(next)
        }
        let shift = next - starts[replaced.upperBound]
        // A line's row ends are the next line's starts: those of the lines
        // replaced give way to the new lines', and the rest move.
        starts.replaceSubrange((replaced.lowerBound + 1)..<(replaced.upperBound + 1), with: ends)
        EditorLayout.shift(&starts, from: replaced.lowerBound + 1 + ends.count, by: shift)
    }

    /// Counts the lines `range`, the next after those counted.
    private func countLines(_ range: Range<Int>) {
        guard !range.isEmpty else { return }
        assert(range.lowerBound == counted, "lines are counted in order")
        let first = starts.count
        // An array's, not `repeatElement`'s: a debug build appended that an
        // element at a time through its iterator, 60% of a slice.
        starts.append(contentsOf: [Int](repeating: 0, count: range.count))
        guard let source else {
            // No lines to read, while an edit is made: a row each.
            for (offset, line) in range.enumerated() { starts[first + offset] = starts[line] + 1 }
            return
        }
        let lines = source.lines
        if case .buffer(let buffer) = lines.storage, lines.isReadFromText, lines.count == lineCount {
            var rows = starts[range.lowerBound]
            let counter = BufferRowCounter(width: width, tabWidth: tabWidth)
            for (offset, count) in counter.rows(ofLines: range, in: buffer).enumerated() {
                rows += Int(count)
                starts[first + offset] = rows
            }
            return
        }
        let fromBytes: Bool? =
            lines.isReadFromText && source.characterStarts.count == lineCount && lines.count == lineCount
            ? unsafe lines.storage.withContiguousBytes { bytes in
                unsafe countLines(range, in: bytes, source: source)
                return true
            } : nil
        guard fromBytes == nil else { return }
        let budget = max(1, width)
        var rows = starts[range.lowerBound]
        for line in range {
            rows += SoftWrapLayout.rowCount(of: lines.uncached(line), width: budget, tabWidth: tabWidth)
            starts[line + 1] = rows
        }
    }

    /// ``countLines(_:)`` from the text's bytes, `bytes`.
    private func countLines(_ range: Range<Int>, in bytes: UnsafeBufferPointer<UInt8>, source: Source) {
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
        var rows = starts[range.lowerBound]
        // Through the arrays' buffers: subscripted, each read a call and a
        // check in a debug build.
        lines.starts.withUnsafeBufferPointer { lineStarts in
            source.characterStarts.withUnsafeBufferPointer { characterStarts in
                starts.withUnsafeMutableBufferPointer { out in
                    var line = range.lowerBound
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
                        unsafe out[line + 1] = rows
                        if tab < nextStart { tab = next(0x09, from: nextStart) }
                        if verticalTab < nextStart { verticalTab = next(0x0B, from: nextStart) }
                        if formFeed < nextStart { formFeed = next(0x0C, from: nextStart) }
                        line += 1
                    }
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
