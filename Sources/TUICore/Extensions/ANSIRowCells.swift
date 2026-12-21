//  🖥️ TUI — A Terminal UI framework for Swift
//  ANSIRowCells.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Row Decomposition

/// A built row taken apart into terminal cells: one entry per visible COLUMN,
/// with the netted styling in force where each is drawn.
///
/// Deliberately column-indexed rather than character-indexed. The question this
/// answers is "does the terminal show the same thing here as it did last
/// frame", and the terminal's unit for *here* is a column.
///
/// Public so a caller rendering frame after frame can take each row apart ONCE:
/// this frame's new row is next frame's previous row, and decomposing both sides
/// every frame doubles the work for no new information. Nothing about the
/// contents is exposed — the type exists to be handed back in.
package struct ANSIRowCells: Sendable {
    /// The scalar drawn at each column — exactly one per column, and exactly
    /// one scalar per character, because a row carrying anything that combines
    /// or claims more than one cell is declined outright.
    ///
    /// Scalars rather than `Character`s so the per-column comparison is a
    /// `UInt32` compare with no reference counting, and so the walk that builds
    /// this never has to segment the row into grapheme clusters.
    private var cells: [Unicode.Scalar] = []

    /// Which entry of ``styles`` is in force at each column.
    private var styleRun: [Int] = []

    /// The distinct styles the row passes through, in the order it reaches
    /// them. Indices into this, rather than a style per column: a row has a
    /// handful of runs and a hundred-odd columns.
    private var styles: [SGRState] = []

    /// Takes a built row apart, or returns `nil` when its columns cannot be
    /// trusted. See the bail-outs documented on
    /// ``String/ansiCellDiff(replacing:width:mergingGapsUpTo:)``.
    public init?(decomposing line: String, width: Int) {
        guard width > 0 else { return nil }
        cells.reserveCapacity(width)
        styleRun.reserveCapacity(width)
        var state = SGRState()
        styles.append(state)
        var currentRun = 0
        var stateChanged = false

        let scalars = line.unicodeScalars
        var index = scalars.startIndex

        while index < scalars.endIndex {
            let scalar = scalars[index]
            guard scalar.value == 0x1B else {
                // One scalar per column, taken without segmenting the row: a
                // scalar that ``Character/isStandaloneClusterScalar(_:)``
                // accepts is guaranteed to be its own grapheme cluster, so its
                // lone width IS its width. A scalar that might combine is an
                // emoji, a mark, a jamo or a flag — exactly the contentious
                // class this diff declines anyway — so the fast path is the
                // whole path, and the row bails rather than falling back to
                // segmentation. Anything not exactly one cell bails too: zero
                // belongs to no column, and more than one is a claim some
                // terminal may not honour with no way for a span to recover.
                guard Character.isStandaloneClusterScalar(scalar.value),
                    scalar.loneTerminalWidth == 1
                else { return nil }
                if stateChanged {
                    styles.append(state)
                    currentRun = styles.count - 1
                    stateChanged = false
                }
                cells.append(scalar)
                styleRun.append(currentRun)
                index = scalars.index(after: index)
                continue
            }
            let escapeStart = index
            index = scalars.index(after: index)
            var final: UInt32 = 0
            // A string-terminated sequence — an OSC 8 hyperlink is the one this
            // framework emits — declines the row outright, and the `nil` is
            // deliberate rather than the fall-through it would otherwise be.
            // A hyperlink is state that spans cells, and a span write lands the
            // cursor in the MIDDLE of a row: writing three changed cells out of
            // a linked run would put them on screen outside the link that
            // covers them, so the run would have to be re-opened per span and
            // closed after it, and the previous frame's link state consulted
            // for every span that is not one. Declining costs a whole-row
            // rewrite on the rows that carry a link and only when they change;
            // `computeChangedRows` still skips a row whose bytes did not move.
            if index < scalars.endIndex,
                String.isStringFamilyIntroducer(scalars[index].value)
            {
                return nil
            }
            if index < scalars.endIndex, scalars[index].value == 0x5B {  // '['
                index = scalars.index(after: index)
                while index < scalars.endIndex, String.isCSIBodyByte(scalars[index].value) {
                    index = scalars.index(after: index)
                }
                if index < scalars.endIndex, String.isCSIFinalByte(scalars[index].value) {
                    final = scalars[index].value
                    index = scalars.index(after: index)
                }
            }
            switch final {
            case 0x6D:  // 'm' — styling, which is what we are here to track
                state.apply(utf8: line.utf8[escapeStart..<index])
                stateChanged = true
            case 0x4B where cells.isEmpty:  // 'K' — the erase every row opens with
                break
            default:
                return nil  // a cursor move, or an erase we cannot account for
            }
        }
        guard cells.count == width else { return nil }
    }

    /// What has to be written to turn `previous` into this row, **given the
    /// styling the terminal is already in**. See
    /// ``String/ansiCellDiff(replacing:width:mergingGapsUpTo:)``, whose
    /// documentation this shares.
    ///
    /// `emitted` is the state this pass has left the terminal in — `nil` when
    /// that is not known, which is the only case where a span has to state
    /// itself from a reset. It is updated to whatever these spans leave behind,
    /// so a caller writing row after row can hand it straight back: rows are
    /// written in ascending order with only cursor moves between them, and a
    /// cursor move is not styling. Nothing is written to close the chain — see
    /// ``ANSICellDiff/closingStyling(from:)``, and note that a caller which
    /// writes anything else between rows must close it itself.
    public func diff(
        replacing previous: Self, mergingGapsUpTo gap: Int, continuing emitted: inout SGRState?
    ) -> ANSICellDiff {
        let width = cells.count
        guard previous.cells.count == width else { return .wholeLine }

        var differs: [Bool] = []
        forEachDifference(from: previous, columns: 0..<width) { column in
            if differs.isEmpty { differs = [Bool](repeating: false, count: width) }
            differs[column] = true
        }
        guard !differs.isEmpty else { return .identical }
        return .spans(
            spans(covering: differs, width: width, mergingGapsUpTo: gap, emitted: &emitted))
    }

    /// Calls `body` with each column in `columns` that shows something different
    /// from the same column of `previous`, in order.
    @inline(__always)
    private func forEachDifference(from previous: Self, columns: Range<Int>, _ body: (Int) -> Void) {
        // Style comparisons repeat for every column of a run, so the last
        // answer is kept: a row passes through a handful of distinct styles, not
        // one per cell. Two answers per pair, because what counts as the same
        // styling depends on whether the cell has a glyph in it —
        // ``SGRState/paintsBlankCellsIdentically(to:)``.
        var lastPair = (-1, -1)
        var lastPairEqual = true
        var lastPairBlankEqual = true
        for column in columns {
            if cells[column] != previous.cells[column] {
                body(column)
                continue
            }
            let pair = (styleRun[column], previous.styleRun[column])
            if pair != lastPair {
                lastPair = pair
                lastPairEqual = styles[pair.0] == previous.styles[pair.1]
                lastPairBlankEqual =
                    lastPairEqual
                    || styles[pair.0].paintsBlankCellsIdentically(to: previous.styles[pair.1])
            }
            // A space shows only what its styling PAINTS, which is much less
            // than what its styling says. Most of a terminal UI is blank cells
            // carrying a foreground colour nobody can see.
            let same = cells[column] == " " ? lastPairBlankEqual : lastPairEqual
            if !same { body(column) }
        }
    }

    /// The runs to write, from the columns that differ: consecutive differing
    /// columns, with runs less than `gap` apart joined into one.
    private func spans(
        covering differs: [Bool], width: Int, mergingGapsUpTo gap: Int, emitted: inout SGRState?
    ) -> [ANSICellSpan] {
        var bounds: [(lower: Int, upper: Int)] = []
        var column = 0
        while column < width {
            guard differs[column] else {
                column += 1
                continue
            }
            var upper = column
            var probe = column
            while probe < width {
                if differs[probe] {
                    upper = probe
                } else if probe - upper > gap {
                    break
                }
                probe += 1
            }
            bounds.append((column, upper))
            column = upper + 1
        }

        var spans: [ANSICellSpan] = []
        spans.reserveCapacity(bounds.count)
        // Spans are written back to back with only cursor moves between them,
        // and a cursor move is not styling — so the terminal's state carries
        // from one to the next and each opens by saying only what changed. The
        // caller's `emitted` extends that across rows for the same reason; only
        // a state nobody has established has to be stated from a reset.
        //
        // Each span is spelled as UTF-8 and made a String once: spelled as
        // Strings, a change of style at nearly every cell of a canvas's row was
        // 10% of a frame (Stress app-shapes/pixel-timeline-scroll, 200 × 50).
        var content: [UInt8] = []
        for (lower, upper) in bounds {
            content.removeAll(keepingCapacity: true)
            var run = -1
            for column in lower...upper {
                if styleRun[column] != run {
                    run = styleRun[column]
                    let style = styles[run]
                    if let emitted {
                        style.appendRendered(changingFrom: emitted, to: &content)
                    } else {
                        style.appendFromAReset(to: &content)
                    }
                    emitted = style
                }
                UTF8.encode(cells[column]) { content.append($0) }
            }
            // swiftlint:disable:next optional_data_string_conversion - no `Data`; whole scalars of valid UTF-8
            spans.append(ANSICellSpan(column: lower, content: String(decoding: content, as: UTF8.self)))
        }
        return spans
    }
}

// MARK: - Comparing with a row somewhere else

extension ANSIRowCells {
    /// A scalar no row holds, so a column holding it differs from every other:
    /// a cell a scroll exposed, whose contents nobody should rely on.
    private static let unknownCell = Unicode.Scalar(UInt32(0xFFFF)) ?? " "

    /// Adds one to `counts[column]` for each column that differs from `previous`.
    package func addDifferences(from previous: Self, to counts: inout [Int32]) {
        guard previous.cells.count == cells.count, counts.count == cells.count else { return }
        forEachDifference(from: previous, columns: 0..<cells.count) { counts[$0] += 1 }
    }

    /// A hash of the text in `columns`, styling aside: a row whose highlight
    /// moved still says where it came from.
    package func textSignature(columns: Range<Int>) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for column in columns where column < cells.count {
            hash = (hash ^ UInt64(cells[column].value)) &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// About what ``diff(replacing:mergingGapsUpTo:continuing:)`` would write in
    /// `columns`, without building it: each span's move, each style change on
    /// the way, and the cells, gaps bridged as the diff bridges them.
    package func estimatedWriteBytes(
        replacing previous: Self, columns: Range<Int>, mergingGapsUpTo gap: Int
    ) -> Int {
        guard previous.cells.count == cells.count else { return Int.max / 4 }
        var bytes = 0
        var last = Int.min / 2
        // What a span says of its styling is a delta from the last thing written,
        // carried from span to span and from row to row, so a run in the style
        // already in force costs nothing, and a row's first run is given the
        // benefit of the doubt: the rows of a band are mostly in one style.
        var inForce: SGRState?
        var run = -1
        forEachDifference(from: previous, columns: columns) { column in
            if column - last > gap + 1 {
                bytes += 8  // ESC [ row ; col H
            } else {
                for bridged in (last + 1)..<column {
                    bytes += UTF8.width(cells[bridged])
                }
            }
            if styleRun[column] != run {
                run = styleRun[column]
                if let inForce, inForce != styles[run] { bytes += 12 }
                inForce = styles[run]
            }
            bytes += UTF8.width(cells[column])
            last = column
        }
        return bytes
    }

    /// This row with `columns` replaced by the same columns of `source`, or by
    /// unknown cells where it is `nil`: the row on screen after a band moved.
    package func splicing(columns: Range<Int>, from source: Self?) -> Self {
        var spliced = self
        let limit = min(columns.upperBound, spliced.cells.count)
        guard columns.lowerBound < limit else { return spliced }
        var remap = source.map { [Int](repeating: -1, count: $0.styles.count) } ?? []
        for column in columns.lowerBound..<limit {
            if let source, column < source.cells.count {
                spliced.cells[column] = source.cells[column]
                let oldRun = source.styleRun[column]
                var newRun = remap[oldRun]
                if newRun < 0 {
                    newRun = spliced.styles.count
                    spliced.styles.append(source.styles[oldRun])
                    remap[oldRun] = newRun
                }
                spliced.styleRun[column] = newRun
            } else {
                spliced.cells[column] = Self.unknownCell
            }
        }
        return spliced
    }
}
