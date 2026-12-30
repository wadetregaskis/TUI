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
    /// or claims more than one cell is declined outright. A picture's cell is
    /// the one exception: its placeholder is here, and its marks in ``marks``.
    ///
    /// Scalars rather than `Character`s so the per-column comparison is a
    /// `UInt32` compare with no reference counting, and so the walk that builds
    /// this never has to segment the row into grapheme clusters.
    private var cells: [Unicode.Scalar] = []

    /// The three combining marks of each column's picture cell (a Kitty image
    /// placeholder: the cell's row, its column and the id's high byte), 21
    /// bits each, or 0 for a column that is no picture's; empty for a row with
    /// no picture in it, which is nearly every row.
    ///
    /// A picture cell names its image and its place in it whole, so it is
    /// drawn the same wherever a span writes it (`KittyGraphics.placeholderRows`,
    /// "Every cell names itself"). Diffed rather than declined since pictures
    /// were sent in tiles: a game board redrawn every frame changed a few of its
    /// tiles, and every row of them was written whole, nine bytes of ten of
    /// what a frame sent (fun's Flower Defence in Ghostty).
    private var marks: [UInt64] = []

    /// Which entry of ``styles`` is in force at each column.
    private var styleRun: [UInt16] = []

    /// The distinct styles the row passes through, in the order it reaches
    /// them. Indices into this, rather than a style per column: a row has a
    /// handful of runs and a hundred-odd columns.
    private var styles: [SGRState] = []

    private init() {}

    /// Takes a built row apart, or returns `nil` when its columns cannot be
    /// trusted. See the bail-outs documented on
    /// ``String/ansiCellDiff(replacing:width:mergingGapsUpTo:)``.
    package init?(decomposing line: String, width: Int) {
        guard width > 0 else { return nil }
        cells.reserveCapacity(width)
        styleRun.reserveCapacity(width)
        var line = line
        // `withUTF8` copies nothing for a String the framework built.
        guard line.withUTF8({ unsafe takeApart($0) }), cells.count == width else { return nil }
    }

    // Read as bytes, not by the String's index: escapes are most of a coloured row, and
    // each scalar of one was an index checked and a scalar decoded (Stress canvas-cells,
    // release, 2026-12-23: 7.9% of a frame in the initialiser).
    /// Files the cells of the row `bytes` spells; whether all of them can be trusted.
    private mutating func takeApart(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        var state = SGRState()
        styles.append(state)
        var currentRun: UInt16 = 0
        var stateChanged = false
        var index = 0
        while index < bytes.count {
            let byte = unsafe bytes[index]
            if byte == 0x1B {
                let start = index
                switch unsafe Self.final(ofEscapeAt: &index, in: bytes) {
                case 0x6D:  // 'm' — styling, which is what we are here to track
                    unsafe state.apply(utf8: UnsafeBufferPointer(rebasing: bytes[start..<index]))
                    stateChanged = true
                case 0x4B where cells.isEmpty:  // 'K' — the erase every row opens with
                    break
                default:
                    return false  // a cursor move, or an erase we cannot account for
                }
                continue
            }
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
            let scalar: Unicode.Scalar
            var mark: UInt64 = 0
            if byte >= 0x20, byte <= 0x7E {
                scalar = Unicode.Scalar(byte)
                index += 1
            } else {
                let read = unsafe String.scalar(at: index, in: bytes)
                guard let decoded = Unicode.Scalar(read.value) else { return false }
                index += read.length
                guard let carried = unsafe Self.cellMark(of: decoded, in: bytes, from: &index) else { return false }
                (scalar, mark) = (decoded, carried)
            }
            if stateChanged {
                guard styles.count <= Int(UInt16.max) else { return false }
                styles.append(state)
                currentRun = UInt16(styles.count - 1)
                stateChanged = false
            }
            cells.append(scalar)
            styleRun.append(currentRun)
            appendMark(mark)
        }
        return true
    }

    /// The final byte of the control sequence whose escape is at `index`, with
    /// `index` moved past it; 0 for anything else, which declines the row.
    ///
    /// A string-terminated sequence — an OSC 8 hyperlink is the one this
    /// framework emits — is among those, deliberately. A hyperlink is state
    /// that spans cells, and a span write lands the cursor in the MIDDLE of a
    /// row: writing three changed cells out of a linked run would put them on
    /// screen outside the link that covers them, so the run would have to be
    /// re-opened per span and closed after it, and the previous frame's link
    /// state consulted for every span that is not one. Declining costs a
    /// whole-row rewrite on the rows that carry a link and only when they
    /// change; `computeChangedRows` still skips a row whose bytes did not move.
    private static func final(ofEscapeAt index: inout Int, in bytes: UnsafeBufferPointer<UInt8>) -> UInt8 {
        guard index + 1 < bytes.count, unsafe bytes[index + 1] == 0x5B else { return 0 }  // '['
        index += 2
        while index < bytes.count, String.isCSIBodyByte(UInt32(unsafe bytes[index])) { index += 1 }
        guard index < bytes.count, String.isCSIFinalByte(UInt32(unsafe bytes[index])) else { return 0 }
        defer { index += 1 }
        return unsafe bytes[index]
    }

    /// What the cell `scalar` opens carries besides itself, for ``marks``,
    /// with `index`, just past `scalar`, moved past it: 0 for a cell of one
    /// scalar, or `nil` for a cell the diff declines.
    private static func cellMark(
        of scalar: Unicode.Scalar, in bytes: UnsafeBufferPointer<UInt8>, from index: inout Int
    ) -> UInt64? {
        // A picture's cell: the placeholder and exactly the three marks TUI writes. A bare one (a Sixel host's,
        // moved past as it is written) is declined, as before.
        if scalar == .terminalImagePlaceholder { return unsafe pictureMarks(of: bytes, from: &index) }
        guard Character.isStandaloneClusterScalar(scalar.value), scalar.loneTerminalWidth == 1 else { return nil }
        return 0
    }

    /// Records the marks of the cell just appended: ``marks`` stays empty
    /// until a row's first picture cell, which fills in the cells before it.
    private mutating func appendMark(_ mark: UInt64) {
        guard mark != 0 || !marks.isEmpty else { return }
        if marks.isEmpty { marks = [UInt64](repeating: 0, count: cells.count - 1) }
        marks.append(mark)
    }

    /// The three marks of the picture cell whose placeholder is just before
    /// `index`, packed for ``marks``, with `index` moved past them; `nil` for
    /// any other count of marks, or a mark that is not one of the protocol's.
    private static func pictureMarks(of bytes: UnsafeBufferPointer<UInt8>, from index: inout Int) -> UInt64? {
        /// The mark at `index` and its length, if there is one there.
        func nextMark() -> (value: UInt32, length: Int)? {
            guard index < bytes.count else { return nil }
            let read = unsafe String.scalar(at: index, in: bytes)
            guard let scalar = Unicode.Scalar(read.value), KittyGraphics.isRowColumnDiacritic(scalar) else { return nil }
            return read
        }
        var packed: UInt64 = 0
        for shift in [0, 21, 42] as [UInt64] {
            guard let mark = nextMark() else { return nil }
            packed |= UInt64(mark.value) << shift
            index += mark.length
        }
        // A fourth mark would be some other cluster: no cell TUI writes.
        return nextMark() == nil ? packed : nil
    }

    /// The marks of `column`'s picture cell, or 0.
    @inline(__always)
    private func mark(at column: Int) -> UInt64 {
        marks.isEmpty ? 0 : marks[column]
    }

    /// `column`'s cell as the terminal is sent it: its scalar, and its picture marks if it has any.
    @inline(__always)
    private func appendUTF8(of column: Int, to bytes: inout [UInt8]) {
        UTF8.encode(cells[column]) { bytes.append($0) }
        var packed = mark(at: column)
        while packed != 0 {
            if let scalar = Unicode.Scalar(UInt32(packed & 0x1F_FFFF)) { UTF8.encode(scalar) { bytes.append($0) } }
            packed >>= 21
        }
    }

    /// How many bytes `column`'s cell is, marks and all.
    @inline(__always)
    private func utf8Width(of column: Int) -> Int {
        var bytes = UTF8.width(cells[column])
        var packed = mark(at: column)
        while packed != 0 {
            bytes += Unicode.Scalar(UInt32(packed & 0x1F_FFFF)).map(UTF8.width) ?? 0
            packed >>= 21
        }
        return bytes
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
    package func diff(
        replacing previous: Self, mergingGapsUpTo gap: Int, continuing emitted: inout SGRState?
    ) -> ANSICellDiff {
        diff(replacing: previous, mergingGapsUpTo: gap, continuing: &emitted, guardLastColumnPicture: true)
    }

    private func diff(
        replacing previous: Self, mergingGapsUpTo gap: Int, continuing emitted: inout SGRState?,
        guardLastColumnPicture: Bool
    ) -> ANSICellDiff {
        let width = cells.count
        guard previous.cells.count == width else { return .wholeLine }

        var differs: [Bool] = []
        forEachDifference(from: previous, columns: 0..<width) { column in
            if differs.isEmpty { differs = [Bool](repeating: false, count: width) }
            differs[column] = true
        }
        guard !differs.isEmpty else { return .identical }
        guard let spans = spans(
            covering: differs, width: width, mergingGapsUpTo: gap, emitted: &emitted,
            guardLastColumnPicture: guardLastColumnPicture)
        else {
            return .wholeLine
        }
        return .spans(spans)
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
        var lastPair: UInt32 = .max
        var lastPairEqual = true
        var lastPairBlankEqual = true
        for column in columns {
            if cells[column] != previous.cells[column] || mark(at: column) != previous.mark(at: column) {
                body(column)
                continue
            }
            let run = styleRun[column]
            let previousRun = previous.styleRun[column]
            let pair = (UInt32(run) << 16) | UInt32(previousRun)
            if pair != lastPair {
                lastPair = pair
                lastPairEqual = styles[Int(run)] == previous.styles[Int(previousRun)]
                lastPairBlankEqual =
                    lastPairEqual
                    || styles[Int(run)].paintsBlankCellsIdentically(to: previous.styles[Int(previousRun)])
            }
            // A space shows only what its styling PAINTS, which is much less
            // than what its styling says. Most of a terminal UI is blank cells
            // carrying a foreground colour nobody can see.
            let same = cells[column] == " " ? lastPairBlankEqual : lastPairEqual
            if !same { body(column) }
        }
    }

    // Ghostty 1.3.1 and 1.4.0, read, not measured: the survey's "A picture's cell beside the last column".
    /// The runs to write, from the columns that differ: consecutive differing
    /// columns, with runs joined while the unchanged cells between them stay
    /// within both `gap` cells and the byte budget of a cursor move.
    ///
    /// `nil`, with `emitted` as it was, where a run would write a picture's
    /// cell in the column before the last. That leaves the cursor on the last
    /// column with the cell's marks still to come, and with autowrap off
    /// Ghostty gives them to whatever the last column holds. The row's erase
    /// empties that column first, so the row is written whole.
    private func spans(
        covering differs: [Bool], width: Int, mergingGapsUpTo gap: Int, emitted: inout SGRState?,
        guardLastColumnPicture: Bool = true
    ) -> [ANSICellSpan]? {
        var bounds: [(lower: Int, upper: Int)] = []
        var scratch: [UInt8] = []
        var column = 0
        while column < width {
            guard differs[column] else {
                column += 1
                continue
            }
            var upper = column
            var probe = column + 1
            while probe < width {
                if probe - upper - 1 > gap { break }
                if differs[probe] {
                    guard bridgeGapBytes(from: upper, to: probe, maxCells: gap, scratch: &scratch) != nil else { break }
                    upper = probe
                }
                probe += 1
            }
            bounds.append((column, upper))
            column = upper + 1
        }

        let beside = width - 2
        if guardLastColumnPicture, beside >= 0, mark(at: beside) != 0,
            bounds.contains(where: { $0.lower <= beside && beside <= $0.upper })
        {
            return nil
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
                let columnRun = Int(styleRun[column])
                if columnRun != run {
                    run = columnRun
                    let style = styles[run]
                    if let emitted {
                        style.appendRendered(changingFrom: emitted, to: &content)
                    } else {
                        style.appendFromAReset(to: &content)
                    }
                    emitted = style
                }
                appendUTF8(of: column, to: &content)
            }
            spans.append(
                ANSICellSpan(
                    column: lower, content: String.utf8Decoded(content), cellCount: upper - lower + 1))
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
            if !marks.isEmpty { hash = (hash ^ marks[column]) &* 0x0000_0100_0000_01b3 }
        }
        return hash
    }

    /// Exact net extra UTF-8 + SGR delta bytes to bridge unchanged cells
    /// `(last + 1)..<next` relative to jumping directly from `last` to `next`,
    /// or `nil` when bridging exceeds `gap` cells or the cursor-move byte budget.
    ///
    /// When `transitions <= 1`, bridging and splitting emit the exact same SGR
    /// delta, so only cell bytes are counted. When `transitions >= 2`, the exact
    /// difference between bridged and direct `SGRState.appendRendered` bytes is
    /// measured into `scratch` so splitting never emits more bytes than bridging.
    @inline(__always)
    private func bridgeGapBytes(
        from last: Int, to next: Int, maxCells gap: Int, scratch: inout [UInt8]
    ) -> Int? {
        guard last >= 0 else { return nil }
        let cellCount = next - last - 1
        guard cellCount <= gap else { return nil }
        if cellCount == 0 { return 0 }
        let colDigits = next + 1 >= 100 ? 3 : (next + 1 >= 10 ? 2 : 1)
        let budget = max(gap, 6 + colDigits)
        var cellBytes = 0
        var transitions = 0
        var prevRun = styleRun[last]
        for col in (last + 1)..<next {
            cellBytes += utf8Width(of: col)
            if cellBytes > budget { return nil }
            let colRun = styleRun[col]
            if colRun != prevRun {
                transitions += 1
                prevRun = colRun
            }
        }
        if styleRun[next] != prevRun { transitions += 1 }
        let extraStyleBytes = transitions >= 2 ? extraBridgedStyleBytes(from: last, to: next, scratch: &scratch) : 0
        let extraBytes = cellBytes + extraStyleBytes
        return extraBytes <= budget ? extraBytes : nil
    }

    private func extraBridgedStyleBytes(from last: Int, to next: Int, scratch: inout [UInt8]) -> Int {
        scratch.removeAll(keepingCapacity: true)
        var cur = Int(styleRun[last])
        for col in (last + 1)...next {
            let r = Int(styleRun[col])
            if r != cur {
                styles[r].appendRendered(changingFrom: styles[cur], to: &scratch)
                cur = r
            }
        }
        let bridgedBytes = scratch.count
        scratch.removeAll(keepingCapacity: true)
        let lastIdx = Int(styleRun[last])
        let nextIdx = Int(styleRun[next])
        if nextIdx != lastIdx {
            styles[nextIdx].appendRendered(changingFrom: styles[lastIdx], to: &scratch)
        }
        return bridgedBytes - scratch.count
    }

    /// About what ``diff(replacing:mergingGapsUpTo:continuing:)`` would write in
    /// `columns`, without building it: each span's move, each style change on
    /// the way, and the cells, gaps bridged as the diff bridges them.
    package func estimatedWriteBytes(
        replacing previous: Self, columns: Range<Int>, mergingGapsUpTo gap: Int
    ) -> Int {
        guard previous.cells.count == cells.count else { return Int.max / 4 }
        var bytes = 0
        var last = -1
        var scratch: [UInt8] = []
        // What a span says of its styling is a delta from the last thing written,
        // carried from span to span and from row to row, so a run in the style
        // already in force costs nothing, and a row's first run is given the
        // benefit of the doubt: the rows of a band are mostly in one style.
        var inForce: SGRState?
        var run = -1
        forEachDifference(from: previous, columns: columns) { column in
            if let bridged = bridgeGapBytes(from: last, to: column, maxCells: gap, scratch: &scratch) {
                bytes += bridged
            } else {
                bytes += 8  // ESC [ row ; col H
            }
            let columnRun = Int(styleRun[column])
            if columnRun != run {
                run = columnRun
                if let inForce, inForce != styles[run] { bytes += 12 }
                inForce = styles[run]
            }
            bytes += utf8Width(of: column)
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
        if spliced.marks.isEmpty, source?.marks.isEmpty == false {
            spliced.marks = [UInt64](repeating: 0, count: spliced.cells.count)
        }
        for column in columns.lowerBound..<limit {
            if !spliced.marks.isEmpty { spliced.marks[column] = 0 }
            if let source, column < source.cells.count {
                spliced.cells[column] = source.cells[column]
                if !spliced.marks.isEmpty { spliced.marks[column] = source.mark(at: column) }
                let oldRun = Int(source.styleRun[column])
                var newRun = remap[oldRun]
                if newRun < 0 {
                    guard spliced.styles.count <= Int(UInt16.max) else {
                        spliced.cells[column] = Self.unknownCell
                        continue
                    }
                    newRun = spliced.styles.count
                    spliced.styles.append(source.styles[oldRun])
                    remap[oldRun] = newRun
                }
                spliced.styleRun[column] = UInt16(newRun)
            } else {
                spliced.cells[column] = Self.unknownCell
            }
        }
        return spliced
    }
}

// MARK: - Prefix diff before multi-cell clusters

extension ANSIRowCells {
    /// Diffs the leading 1-cell-only prefix of `previousLine` and `newLine`
    /// when full-row decomposition declined (e.g. a half-block board beside an
    /// emoji sidebar) and the suffix starting at the first declined cluster or
    /// escape is byte-for-byte identical with matching entering SGR state.
    ///
    /// Returns `.wholeLine` whenever either prefix is empty, prefix widths or
    /// entering SGR states differ, or the suffix bytes differ.
    package static func prefixDiff(
        replacing previousLine: String, with newLine: String, width: Int,
        mergingGapsUpTo gap: Int, continuing emitted: inout SGRState?
    ) -> ANSICellDiff {
        guard let pair = matchingPrefixPair(previousLine, newLine, width: width) else { return .wholeLine }
        return pair.new.diff(
            replacing: pair.previous, mergingGapsUpTo: gap, continuing: &emitted,
            guardLastColumnPicture: false)
    }

    /// Whether `previousLine` and `newLine` share a non-empty 1-cell prefix of
    /// equal width followed by byte-identical suffix bytes and matching
    /// entering SGR state — i.e. ``prefixDiff(replacing:with:width:mergingGapsUpTo:continuing:)``
    /// will update only columns strictly before the unchanged suffix.
    package static func sharesUnchangedTailAfter1CellPrefix(
        _ previousLine: String, _ newLine: String, width: Int
    ) -> Bool {
        matchingPrefixPair(previousLine, newLine, width: width) != nil
    }

    private static func matchingPrefixPair(
        _ previousLine: String, _ newLine: String, width: Int
    ) -> (previous: ANSIRowCells, new: ANSIRowCells)? {
        guard width > 0 else { return nil }
        var prevStr = previousLine
        var newStr = newLine
        var prev = ANSIRowCells()
        var new = ANSIRowCells()
        let prevTail = prevStr.withUTF8 { unsafe prev.takeApartPrefix($0) }
        guard !prev.cells.isEmpty, prev.cells.count < width else { return nil }
        let newTail = newStr.withUTF8 { unsafe new.takeApartPrefix($0) }
        guard new.cells.count == prev.cells.count, prevTail.style == newTail.style else { return nil }
        let tailsMatch = prevStr.withUTF8 { prevBytes in
            newStr.withUTF8 { newBytes in
                unsafe Self.tailsEqual(prevBytes, from: prevTail.offset, newBytes, from: newTail.offset)
            }
        }
        return tailsMatch ? (prev, new) : nil
    }

    private static func tailsEqual(
        _ a: UnsafeBufferPointer<UInt8>, from aOffset: Int,
        _ b: UnsafeBufferPointer<UInt8>, from bOffset: Int
    ) -> Bool {
        let count = a.count - aOffset
        guard count > 0, count == b.count - bOffset else { return false }
        for offset in 0..<count where (unsafe a[aOffset + offset]) != (unsafe b[bOffset + offset]) {
            return false
        }
        return true
    }

    /// Files the leading 1-cell prefix of `bytes`, stopping at the first
    /// non-SGR escape or declined scalar, returning its byte offset and the
    /// SGR state entering the untouched tail.
    private mutating func takeApartPrefix(_ bytes: UnsafeBufferPointer<UInt8>) -> (offset: Int, style: SGRState) {
        var state = SGRState()
        styles.append(state)
        var currentRun: UInt16 = 0
        var stateChanged = false
        var index = 0
        while index < bytes.count {
            let start = index
            let byte = unsafe bytes[index]
            if byte == 0x1B {
                switch unsafe Self.final(ofEscapeAt: &index, in: bytes) {
                case 0x6D:  // 'm' — styling
                    unsafe state.apply(utf8: UnsafeBufferPointer(rebasing: bytes[start..<index]))
                    stateChanged = true
                case 0x4B where cells.isEmpty:  // 'K' — opening erase
                    break
                default:
                    return (start, state)
                }
                continue
            }
            let scalar: Unicode.Scalar
            var mark: UInt64 = 0
            if byte >= 0x20, byte <= 0x7E {
                scalar = Unicode.Scalar(byte)
                index += 1
            } else {
                let read = unsafe String.scalar(at: index, in: bytes)
                guard let decoded = Unicode.Scalar(read.value) else { return (start, state) }
                index += read.length
                guard let carried = unsafe Self.cellMark(of: decoded, in: bytes, from: &index) else {
                    return (start, state)
                }
                (scalar, mark) = (decoded, carried)
            }
            if stateChanged {
                guard styles.count <= Int(UInt16.max) else { return (start, state) }
                styles.append(state)
                currentRun = UInt16(styles.count - 1)
                stateChanged = false
            }
            cells.append(scalar)
            styleRun.append(currentRun)
            appendMark(mark)
        }
        return (bytes.count, state)
    }
}
