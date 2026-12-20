//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLayout+Wrapping.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// Owner's ruling A-ATTRED-13: a paragraph's `lineHeight` as blank rows.
/// A document's lines wrapped into rows at one width: where each line's
/// rows start among all of them, and each line's ``SoftWrapLayout``, made
/// when it is first asked for.
///
/// An attributed editor's paragraph may take more rows a line (its
/// `lineHeight`): ``gaps`` blank rows after
/// each of its rows, which are rows here like any other, so the scroll, the
/// scroll bar and the screen count them, but which hold no text. A blank row
/// belongs to the text row above it (``location(ofRow:)``), the caret is never
/// on one (``row(ofLine:column:affinity:)``), and none follows the document's
/// last row (``rowCount``).
///
/// Only the rows are counted for every line, and a line of ASCII with no tab
/// is counted without being laid out (``SoftWrapLayout/rowCount(of:width:tabWidth:)``):
/// a line's layout, with its rows and its characters' widths, is made for the
/// lines a frame draws or the caret moves through (``WrappedLines``). Laid out
/// whole, 100 MB of Markdown took 19 s a width in a debug build, twice in its
/// first frame, and once again at every resize.
///
/// And the rows are counted only as far as a question about them needs
/// (``RowCounts``): the rest a slice a frame (``EditorLayout/countRows(lines:)``).
/// Until every line is counted, ``rowCount`` counts the rest to answer;
/// ``rowCount(reaching:)`` counts only as far as it must, and
/// ``estimatedRowCount``, what a scroll bar is drawn to, counts nothing.
struct WrappedRows {
    /// The cells a row may draw on.
    let width: Int

    /// Each line's layout, by line.
    private(set) var lines: WrappedLines

    /// Where each line's rows start, as far as they are counted.
    private var counts: RowCounts

    /// The first row of each line, and one past the last row at the end — so
    /// `rowStarts[line + 1] - rowStarts[line]` is a line's row count, its
    /// blank rows included: every line counted to make it.
    var rowStarts: [Int] {
        counts.complete()
        return counts.starts
    }

    /// The blank rows after each row of each line, by line, or `nil` where no
    /// line has any (``spaced(by:)``).
    private(set) var gaps: [Int]?

    /// Every row of the document: none after its last text row. Every line
    /// counted to answer.
    var rowCount: Int {
        counts.complete()
        return counts.knownRowCount - gap(ofLine: lines.count - 1)
    }

    /// The rows there are where they are fewer than `needed`, else a number
    /// at least `needed`: what a clamp to the last row asks, counting the
    /// lines only as far as it must to know which (``RowCounts/rowCount(reaching:)``).
    func rowCount(reaching needed: Int) -> Int {
        let known = counts.rowCount(reaching: needed)
        return counts.isComplete ? known - gap(ofLine: lines.count - 1) : known
    }

    /// The rows there are, guessed from the lines counted so far where some
    /// are not (``RowCounts/estimatedRowCount``): what a scroll bar is drawn
    /// to, which fills in as the rest are counted.
    var estimatedRowCount: Int {
        counts.isComplete ? counts.knownRowCount - gap(ofLine: lines.count - 1) : counts.estimatedRowCount
    }

    /// Whether every line's rows are counted.
    var isCounted: Bool { counts.isComplete }

    /// Whether `row` is one of the rows there are: counting only as far as
    /// it.
    func contains(row: Int) -> Bool {
        row >= 0 && row < rowCount(reaching: row + 1)
    }

    /// `row`, or the first or the last row where it is past them: counting
    /// only as far as it.
    func clampedRow(_ row: Int) -> Int {
        let row = max(0, row)
        return min(row, max(0, rowCount(reaching: row + 1) - 1))
    }

    /// `top`, or as near it as a view `height` rows tall from it shows no row
    /// past the last: counting only as far as its last row.
    func clampedTop(_ top: Int, height: Int) -> Int {
        max(0, min(top, max(0, rowCount(reaching: top + height) - height)))
    }

    /// How many lines' rows are counted: for a test.
    var countedLines: Int { counts.counted }

    /// Counts the next `quota` lines, once in render pass `pass`
    /// (``RowCounts/countMore(lines:inPass:)``).
    ///
    /// - Returns: Whether every line is counted.
    @discardableResult
    func countMore(lines quota: Int, inPass pass: UInt32? = nil) -> Bool {
        counts.countMore(lines: quota, inPass: pass)
    }

    /// The first row of `line`, or one past the last row for the line count.
    private func start(ofLine line: Int) -> Int {
        counts.start(ofLine: line)
    }

    /// The blank rows after each of `line`'s rows.
    func gap(ofLine line: Int) -> Int {
        guard let gaps, line >= 0, line < gaps.count else { return 0 }
        return gaps[line]
    }

    /// How many rows of text `line` wraps into, its blank rows not counted:
    /// read from the rows' starts, without laying the line out.
    func textRowCount(ofLine line: Int) -> Int {
        (start(ofLine: line + 1) - start(ofLine: line)) / (1 + gap(ofLine: line))
    }

    /// Wraps `lines` at `width`, tabs reaching their stops from each row's
    /// start: each line's rows counted, and none laid out.
    init(lines: EditorLines, width: Int, tabWidth: TabWidth) {
        self.init(
            lines: lines, rowStarts: Self.rowStarts(of: lines, width: width, tabWidth: tabWidth), width: width,
            tabWidth: tabWidth)
    }

    /// `lines` wrapped at `width`, their rows starting at `rowStarts`, as
    /// ``rowStarts(of:width:tabWidth:)`` counts them; none laid out.
    init(lines: EditorLines, rowStarts: [Int], width: Int, tabWidth: TabWidth) {
        self.width = max(1, width)
        self.lines = WrappedLines(source: lines, width: self.width, tabWidth: tabWidth)
        counts = RowCounts(starts: rowStarts, width: self.width, tabWidth: tabWidth)
    }

    /// `source`'s lines wrapped at `width`: none counted yet, and none laid
    /// out.
    init(counting source: RowCounts.Source, width: Int, tabWidth: TabWidth) {
        self.width = max(1, width)
        lines = WrappedLines(source: source.lines, width: self.width, tabWidth: tabWidth)
        counts = RowCounts(source: source, width: self.width, tabWidth: tabWidth)
    }

    /// The first row of each of `lines` wrapped at `width`, and one past the
    /// last row at the end: each line's rows counted, a line at a time.
    static func rowStarts(of lines: EditorLines, width: Int, tabWidth: TabWidth) -> [Int] {
        var starts: [Int] = [0]
        starts.reserveCapacity(lines.count + 1)
        var next = 0
        for line in lines {
            next += SoftWrapLayout.rowCount(of: line, width: max(1, width), tabWidth: tabWidth)
            starts.append(next)
        }
        return starts
    }

    /// These rows with `gaps[line]` blank rows after each of `line`'s
    /// (`nil` for none): the rows' starts made again, one pass over the
    /// lines, the wrapping kept.
    func spaced(by gaps: [Int]?) -> Self {
        guard gaps != nil || self.gaps != nil else { return self }
        var spaced = self
        spaced.gaps = gaps
        let old = rowStarts
        var starts = old
        var next = 0
        for line in lines.indices {
            starts[line] = next
            next += (old[line + 1] - old[line]) / (1 + gap(ofLine: line)) * (1 + spaced.gap(ofLine: line))
        }
        starts[lines.count] = next
        spaced.counts = RowCounts(starts: starts, width: width, tabWidth: counts.tabWidth)
        return spaced
    }

    /// Lets go of the lines these rows lay out and count, until
    /// ``replaceLines(_:with:of:tabWidth:)`` hands them the lines an edit
    /// leaves: so the layout making that edit holds the only reference to
    /// its arrays, and splices them in place
    /// (``EditorLayout/laidOut(_:reusingStorage:)``).
    mutating func releaseLines() {
        lines.releaseSource()
        counts.releaseSource()
    }

    /// Replaces the lines `replaced` with the lines `replacement` of
    /// `newLines`, wrapped, and moves the rows of the lines after them by as
    /// many rows as that adds or takes away: an edit's lines wrapped again,
    /// and no other (``EditorLayout/laidOut(_:reusingStorage:)``). In place,
    /// where the rows are this value's alone.
    ///
    /// Where the lines replaced reach past those counted, the lines in their
    /// place are counted with the rest, and not laid out.
    mutating func replaceLines(
        _ replaced: Range<Int>, with replacement: Range<Int>, of newLines: RowCounts.Source, tabWidth: TabWidth
    ) {
        // Only an unspaced wrapping is kept across an edit: its spaced rows
        // are made again from it (``spaced(by:)``).
        assert(gaps == nil, "an edit replaces the lines of unspaced rows")
        let isCounted = replaced.upperBound <= counts.counted
        let layouts =
            isCounted ? newLines.lines[replacement].map { SoftWrapLayout($0, width: width, tabWidth: tabWidth) } : []
        lines.replace(replaced, with: layouts, count: replacement.count, of: newLines.lines)
        if !isKnownUniquelyReferenced(&counts) { counts = counts.copy() }
        counts.replace(replaced, with: isCounted ? layouts.map(\.rowCount) : Array(repeating: 1, count: replacement.count), source: newLines)
    }

    /// The row a line's `rowInLine` is, among all of them.
    func row(line: Int, rowInLine: Int) -> Int {
        let line = min(max(0, line), lines.count - 1)
        return start(ofLine: line) + min(max(0, rowInLine), textRowCount(ofLine: line) - 1) * (1 + gap(ofLine: line))
    }

    /// The line `row` belongs to, and which of its rows it is: a blank row's
    /// is the text row above it.
    func location(ofRow row: Int) -> (line: Int, rowInLine: Int) {
        let place = placement(ofRow: row)
        return (place.line, place.rowInLine)
    }

    /// The line `row` belongs to, which of its rows it is, and how many rows
    /// below that row's text it is (0 for the text row itself, more for a
    /// blank row after it).
    func placement(ofRow row: Int) -> RowPlacement {
        var row = max(0, row)
        counts.count(coveringRow: row)
        if counts.isComplete { row = min(row, max(0, rowCount - 1)) }
        // The last line starting at or before `row`, among those counted.
        let starts = counts.starts
        var low = 0
        var high = min(lines.count, starts.count) - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= row { low = middle } else { high = middle - 1 }
        }
        let (rowInLine, blank) = (row - starts[low]).quotientAndRemainder(dividingBy: 1 + gap(ofLine: low))
        return RowPlacement(line: low, rowInLine: rowInLine, blank: blank)
    }

    /// The row after `place`: its next blank row, its line's next row, or the
    /// next line's first.
    func placement(after place: RowPlacement) -> RowPlacement {
        if place.blank < gap(ofLine: place.line) {
            return RowPlacement(line: place.line, rowInLine: place.rowInLine, blank: place.blank + 1)
        }
        if place.rowInLine + 1 < textRowCount(ofLine: place.line) {
            return RowPlacement(line: place.line, rowInLine: place.rowInLine + 1, blank: 0)
        }
        return RowPlacement(line: place.line + 1, rowInLine: 0, blank: 0)
    }

    /// `row` if it holds text, else the first row after it that does: where a
    /// motion down that lands among blank rows stops.
    func textRow(atOrAfter row: Int) -> Int {
        let place = placement(ofRow: row)
        guard place.blank > 0 else { return row }
        let next = row - place.blank + 1 + gap(ofLine: place.line)
        return min(next, max(0, rowCount(reaching: next + 1) - 1))
    }

    /// The row the caret at `column` of `line` is drawn on, among all of them:
    /// always a text row.
    func row(ofLine line: Int, column: Int, affinity: TextSelectionAffinity) -> Int {
        let line = min(max(0, line), lines.count - 1)
        return start(ofLine: line) + lines[line].row(of: column, affinity: affinity) * (1 + gap(ofLine: line))
    }

    /// The affinity that reads `column` of `line` on `row`, as
    /// ``SoftWrapLayout/edgeAffinity(of:onRow:)`` reads an offset on a row of
    /// one line's layout; `nil` where neither does.
    func edgeAffinity(ofLine line: Int, column: Int, onRow row: Int) -> TextSelectionAffinity? {
        [TextSelectionAffinity.downstream, .upstream].first { self.row(ofLine: line, column: column, affinity: $0) == row }
    }
}

/// Where a row of ``WrappedRows`` is: its line, which of the line's rows, and
/// how many blank rows below that row's text (0 for the text row itself).
struct RowPlacement: Equatable {
    var line: Int
    var rowInLine: Int
    var blank: Int
}

extension EditorLayout {
    /// The most wrappings kept at once: a bound on memory, not the rule. Each
    /// is the whole document laid out.
    static let wrappingLimit = 8

    /// The document wrapped at `width`, kept for the text this layout is of.
    ///
    /// Every width a frame asks for is kept until a frame asks for none of it
    /// (``endFrame()``), not a fixed number of the latest: an editor is laid
    /// out at as many widths a frame as its container measures it at. One
    /// whose text overflows wraps at its whole width and again a cell
    /// narrower, for the scroll bar's column; in an `HStack` it is measured
    /// first at the full width, then at the width it is given, so that is
    /// three widths a frame, and two kept meant the whole document wrapped
    /// three times on every idle frame.
    func wrapped(width: Int, tabWidth: TabWidth) -> WrappedRows {
        wrappings[wrappingIndex(width: width, tabWidth: tabWidth)].rows
    }

    /// The document wrapped at `width` with `gaps[line]` blank rows after each
    /// of `line`'s rows (an attributed editor's line heights;
    /// ``WrappedRows/spaced(by:)``), kept beside the wrapping while the gaps are
    /// the same: compared as arrays, which answer from their storage when they
    /// are the one array, as the handler hands the one it keeps.
    func wrapped(width: Int, tabWidth: TabWidth, gaps: [Int]?) -> WrappedRows {
        let index = wrappingIndex(width: width, tabWidth: tabWidth)
        guard let gaps else { return wrappings[index].rows }
        if let spaced = wrappings[index].spaced, spaced.gaps == gaps { return spaced.rows }
        let rows = wrappings[index].rows.spaced(by: gaps)
        wrappings[index].spaced = (gaps, rows)
        return rows
    }

    /// The index in ``wrappings`` of the document wrapped at `width`, wrapped
    /// now if no frame asked for it, and stamped as this frame's.
    private func wrappingIndex(width: Int, tabWidth: TabWidth) -> Int {
        let width = max(1, width)
        if let index = wrappings.firstIndex(where: { $0.rows.width == width && $0.tabWidth == tabWidth }) {
            wrappings[index].frame = frame
            return index
        }
        // Counted as far as the frame asks, and the rest a slice a frame
        // (``countRows(lines:)``).
        let rows = WrappedRows(counting: rowCountSource, width: width, tabWidth: tabWidth)
        wrapsMade += 1
        if wrappings.count >= Self.wrappingLimit {
            // The one asked for longest ago.
            if let stalest = wrappings.indices.min(by: { wrappings[$0].frame < wrappings[$1].frame }) {
                wrappings.remove(at: stalest)
            }
        }
        wrappings.append((rows, tabWidth, frame, nil))
        return wrappings.count - 1
    }

    /// Ends a drawn frame: forgets the widths it did not ask for, and stamps
    /// what the next frame asks for as the next frame's.
    ///
    /// Called by the editor at the end of its render — after this frame's
    /// measures and its own wraps, which are what the next frame will ask for
    /// again. The lines' cells are kept a frame longer: a sideways editor's
    /// rows ask for theirs after this, stamped with the next frame.
    func endFrame() {
        wrappings.removeAll { $0.frame != frame }
        for wrapping in wrappings { wrapping.rows.lines.endFrame() }
        if !lineCells.isEmpty { lineCells = lineCells.filter { frame &- $0.value.frame <= 1 } }
        frame &+= 1
    }
}
