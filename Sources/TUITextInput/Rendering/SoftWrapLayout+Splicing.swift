//  🖥️ TUI — A Terminal UI framework for Swift
//  SoftWrapLayout+Splicing.swift
//
//  Incremental re-wrapping of a single edited line: rows before the edit cannot
//  change, and rows after it re-converge once a new row starts at an old row's
//  shifted start (a row's cells and tab stops count from its own start).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension SoftWrapLayout {
    /// The character ranges in `old` and `new` that differ, computed from their
    /// segmented UTF-8 storage via `memcmp` (block-at-a-time common prefix and
    /// suffix) so edits that merge or split grapheme clusters (combining marks,
    /// regional indicators, CRLF) include the affected boundary characters.
    static func changedSpan(from old: TextCharacters, to new: TextCharacters) -> (old: Range<Int>, new: Range<Int>) {
        var oldString = old.storage
        var newString = new.storage
        let (prefixBytes, suffixBytes): (Int, Int) = oldString.withUTF8 { oldBytes in
            newString.withUTF8 { newBytes in
                unsafe TextEdit.sharedEnds(oldBytes, newBytes)
            }
        }
        if old.isOneBytePerCharacter, new.isOneBytePerCharacter {
            let prefix = prefixBytes
            let suffix = min(suffixBytes, min(old.count, new.count) - prefix)
            return (prefix..<(old.count - suffix), prefix..<(new.count - suffix))
        }
        let prefix = commonPrefixCharacters(old: old, new: new, prefixBytes: prefixBytes)
        let suffix = commonSuffixCharacters(old: old, new: new, suffixBytes: suffixBytes, prefixChars: prefix)
        return (prefix..<(old.count - suffix), prefix..<(new.count - suffix))
    }

    private static func commonPrefixCharacters(
        old: TextCharacters, new: TextCharacters, prefixBytes: Int
    ) -> Int {
        var prefix = min(
            lastCharacterAtOrBefore(byteOffset: prefixBytes, in: old),
            lastCharacterAtOrBefore(byteOffset: prefixBytes, in: new))
        while prefix > 0, old.utf8Offset(of: prefix) != new.utf8Offset(of: prefix) {
            prefix -= 1
        }
        // Step back one character on non-ASCII lines so grapheme cluster
        // merges/splits at the boundary are always inside the changed span.
        return prefix > 0 ? prefix - 1 : 0
    }

    private static func commonSuffixCharacters(
        old: TextCharacters, new: TextCharacters, suffixBytes: Int, prefixChars: Int
    ) -> Int {
        let oldByteCount = old.storage.utf8.count
        let newByteCount = new.storage.utf8.count
        let oldStart = firstCharacterAtOrAfter(
            byteOffset: oldByteCount - suffixBytes, in: old, lowerBound: prefixChars)
        let newStart = firstCharacterAtOrAfter(
            byteOffset: newByteCount - suffixBytes, in: new, lowerBound: prefixChars)
        var suffix = min(old.count - oldStart, new.count - newStart)
        suffix = min(suffix, min(old.count, new.count) - prefixChars)
        while suffix > 0 {
            let oldDist = oldByteCount - old.utf8Offset(of: old.count - suffix)
            let newDist = newByteCount - new.utf8Offset(of: new.count - suffix)
            if oldDist == newDist { break }
            suffix -= 1
        }
        return suffix > 0 ? suffix - 1 : 0
    }

    /// Largest character index `i` in `0...chars.count` with `chars.utf8Offset(of: i) <= byteOffset`.
    private static func lastCharacterAtOrBefore(byteOffset: Int, in chars: TextCharacters) -> Int {
        var low = 0
        var high = chars.count
        while low < high {
            let mid = (low + high + 1) / 2
            if chars.utf8Offset(of: mid) <= byteOffset { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// Smallest character index `i` in `lowerBound...chars.count` with `chars.utf8Offset(of: i) >= byteOffset`.
    private static func firstCharacterAtOrAfter(
        byteOffset: Int, in chars: TextCharacters, lowerBound: Int
    ) -> Int {
        var low = lowerBound
        var high = chars.count
        while low < high {
            let mid = (low + high) / 2
            if chars.utf8Offset(of: mid) >= byteOffset { high = mid } else { low = mid + 1 }
        }
        return low
    }

    /// Updates this layout from `oldCharacters` to `newCharacters`, re-wrapping
    /// only from one row before the edited span until row starts re-converge.
    func splicing(
        from oldCharacters: TextCharacters, to newCharacters: TextCharacters, tabWidth: TabWidth
    ) -> SoftWrapLayout {
        let changed = Self.changedSpan(from: oldCharacters, to: newCharacters)
        return splicing(replacing: changed.old, with: changed.new, in: newCharacters, tabWidth: tabWidth)
    }

    /// Updates this layout where `oldChanged` in the old line was replaced by
    /// `newChanged` in `newCharacters`, producing a layout identical to
    /// `SoftWrapLayout(newCharacters, width: width, tabWidth: tabWidth)`.
    func splicing(
        replacing oldChanged: Range<Int>, with newChanged: Range<Int>,
        in newCharacters: TextCharacters, tabWidth: TabWidth
    ) -> SoftWrapLayout {
        if oldChanged.isEmpty, newChanged.isEmpty { return self }
        guard !isOneRow, laidOutRows.count > 2 else {
            return SoftWrapLayout(newCharacters, width: width, tabWidth: tabWidth)
        }
        let delta = newCharacters.count - characterCount
        let budget = max(1, width - 1)
        let editRow = row(of: oldChanged.lowerBound, affinity: .upstream)
        let startRowIndex = max(0, editRow - 1)
        let startOffset = laidOutRows[startRowIndex].start

        // Fast path: unit-width ASCII remaining unit-width ASCII.
        if isUnitWidth {
            let fast: SoftWrapLayout?? = unsafe newCharacters.withASCIIBytes { bytes in
                guard unsafe !Self.holdsTabOrBreak(bytes) else { return nil }
                return unsafe spliceUnitASCII(
                    bytes, startRowIndex: startRowIndex, startOffset: startOffset,
                    newChangedUpper: newChanged.upperBound, delta: delta, budget: budget)
            }
            if case let spliced?? = fast { return spliced }
        }

        // General path: ASCII with tabs, or non-ASCII UTF-8.
        let ascii: SoftWrapLayout?? = unsafe newCharacters.withASCIIBytes { bytes in
            unsafe spliceGeneral(
                bytes, measure: ASCIITabs(tabWidth: tabWidth), startRowIndex: startRowIndex,
                startOffset: startOffset, newChangedUpper: newChanged.upperBound, delta: delta, budget: budget)
        }
        if let ascii {
            return ascii ?? SoftWrapLayout(newCharacters, width: width, tabWidth: tabWidth)
        }
        let general = spliceGeneral(
            newCharacters,
            measure: CharacterAdvance { TabLayout.advance(from: $1, over: $0, tabWidth: tabWidth) },
            startRowIndex: startRowIndex, startOffset: startOffset,
            newChangedUpper: newChanged.upperBound, delta: delta, budget: budget)
        return general ?? SoftWrapLayout(newCharacters, width: width, tabWidth: tabWidth)
    }

    private func spliceUnitASCII(
        _ bytes: UnsafeBufferPointer<UInt8>, startRowIndex: Int, startOffset: Int,
        newChangedUpper: Int, delta: Int, budget: Int
    ) -> SoftWrapLayout {
        let end = bytes.count
        var newRows: [Row] = []
        var rowStart = startOffset
        var oldCursor = startRowIndex
        while true {
            let rowEnd = unsafe Self.unitASCIIRowBreak(
                bytes, from: rowStart, to: end, budget: budget, tabsHang: false)
            guard rowEnd < end else {
                newRows.append(Row(start: rowStart, end: end, endsParagraph: true))
                return Self(
                    unitWidthRows: splicedRows(
                        keepingBefore: startRowIndex, replacingWith: newRows, tailFrom: laidOutRows.count, delta: delta),
                    width: width)
            }
            newRows.append(Row(start: rowStart, end: rowEnd, endsParagraph: false))
            rowStart = rowEnd
            if rowStart >= newChangedUpper,
                let matched = matchingOldRow(forNewStart: rowStart, delta: delta, cursor: &oldCursor)
            {
                return Self(
                    unitWidthRows: splicedRows(
                        keepingBefore: startRowIndex, replacingWith: newRows, tailFrom: matched, delta: delta),
                    width: width)
            }
        }
    }

    /// General incremental splice over `text` with `measure`. Returns `nil` if
    /// an internal newline is encountered in the walked span, signalling the
    /// caller to fall back to a full layout.
    private func spliceGeneral<Text: RandomAccessCollection, Measure: SoftWrapMeasure>(
        _ text: Text, measure: Measure, startRowIndex: Int, startOffset: Int,
        newChangedUpper: Int, delta: Int, budget: Int
    ) -> SoftWrapLayout? where Text.Index == Int, Text.Element == Measure.Unit {
        let end = text.count
        var newRows: [Row] = []
        var widths = SliceWidthWriter(base: startOffset)
        var rowStart = startOffset
        var oldCursor = startRowIndex
        while true {
            guard let rowEnd = Self.rowBreakSplicing(
                text, from: rowStart, to: end, budget: budget, measure: measure, widths: &widths)
            else { return nil }
            guard rowEnd < end else {
                newRows.append(Row(start: rowStart, end: end, endsParagraph: true))
                widths.trim(toEnd: end)
                return assembledLayout(
                    startRowIndex: startRowIndex, startOffset: startOffset, newRows: newRows,
                    widths: widths, matchedOldRow: laidOutRows.count, oldTailStart: characterCount, delta: delta)
            }
            newRows.append(Row(start: rowStart, end: rowEnd, endsParagraph: false))
            rowStart = rowEnd
            if rowStart >= newChangedUpper,
                let matched = matchingOldRow(forNewStart: rowStart, delta: delta, cursor: &oldCursor)
            {
                widths.trim(toEnd: rowStart)
                return assembledLayout(
                    startRowIndex: startRowIndex, startOffset: startOffset, newRows: newRows,
                    widths: widths, matchedOldRow: matched, oldTailStart: rowStart - delta, delta: delta)
            }
        }
    }

    private func assembledLayout(
        startRowIndex: Int, startOffset: Int, newRows: [Row], widths: SliceWidthWriter,
        matchedOldRow: Int, oldTailStart: Int, delta: Int
    ) -> SoftWrapLayout {
        let rows = splicedRows(
            keepingBefore: startRowIndex, replacingWith: newRows, tailFrom: matchedOldRow, delta: delta)
        if isUnitWidth {
            if widths.allUnitWidth {
                return Self(unitWidthRows: rows, width: width)
            }
            let tailCount = characterCount - oldTailStart
            var narrow: [UInt8] = []
            narrow.reserveCapacity(startOffset + widths.narrow.count + tailCount)
            narrow.append(contentsOf: repeatElement(UInt8(1), count: startOffset))
            narrow.append(contentsOf: widths.narrow)
            narrow.append(contentsOf: repeatElement(UInt8(1), count: tailCount))
            var writer = WidthWriter(narrow: narrow)
            writer.wide = widths.wide
            return Self(rows: rows, widths: writer, width: width)
        }
        let tailCount = characterCount - oldTailStart
        var narrow: [UInt8] = []
        narrow.reserveCapacity(startOffset + widths.narrow.count + tailCount)
        narrow.append(contentsOf: narrowWidths[0..<startOffset])
        narrow.append(contentsOf: widths.narrow)
        narrow.append(contentsOf: narrowWidths[oldTailStart..<characterCount])
        var wide: [Int: Int] = [:]
        if !wideCells.isEmpty || !widths.wide.isEmpty {
            for (offset, cells) in wideCells {
                if offset < startOffset {
                    wide[offset] = cells
                } else if offset >= oldTailStart {
                    wide[offset + delta] = cells
                }
            }
            for (offset, cells) in widths.wide { wide[offset] = cells }
        }
        if wide.isEmpty, widths.allUnitWidth, narrow.allSatisfy({ $0 == 1 }) {
            return rows.count == 1
                ? Self(oneRow: narrow.count, width: width)
                : Self(unitWidthRows: rows, width: width)
        }
        var writer = WidthWriter(narrow: narrow)
        writer.wide = wide
        return Self(rows: rows, widths: writer, width: width)
    }

    private func matchingOldRow(forNewStart newStart: Int, delta: Int, cursor: inout Int) -> Int? {
        let target = newStart - delta
        let count = laidOutRows.count
        if cursor < count, laidOutRows[cursor].start < target {
            // Binary search from `cursor` so large deletions converge in O(log R).
            var low = cursor
            var high = count
            while low < high {
                let mid = (low + high) / 2
                if laidOutRows[mid].start < target { low = mid + 1 } else { high = mid }
            }
            cursor = low
        }
        guard cursor < count, laidOutRows[cursor].start == target else { return nil }
        return cursor
    }

    private func splicedRows(
        keepingBefore prefixCount: Int, replacingWith newRows: [Row], tailFrom tailIndex: Int, delta: Int
    ) -> [Row] {
        let tailCount = laidOutRows.count - tailIndex
        var rows: [Row] = []
        rows.reserveCapacity(prefixCount + newRows.count + tailCount)
        rows.append(contentsOf: laidOutRows[0..<prefixCount])
        rows.append(contentsOf: newRows)
        if tailCount > 0 {
            for index in tailIndex..<laidOutRows.count {
                let old = laidOutRows[index]
                rows.append(Row(start: old.start + delta, end: old.end + delta, endsParagraph: old.endsParagraph))
            }
        }
        return rows
    }

    /// `rowBreak` for incremental splicing: writes widths relative to
    /// `widths.base` and returns `nil` if a newline is encountered.
    private static func rowBreakSplicing<Text: RandomAccessCollection, Measure: SoftWrapMeasure>(
        _ text: Text, from start: Int, to end: Int, budget: Int, measure: Measure, widths: inout SliceWidthWriter
    ) -> Int? where Text.Index == Int, Text.Element == Measure.Unit {
        var cells = 0
        var hanging = 0
        var lastBreak: Int?
        var offset = start
        while offset < end {
            let unit = text[offset]
            if measure.isNewline(unit) { return nil }
            let column = cells + hanging
            let width = max(0, measure.advance(over: unit, from: column) - column)
            widths.write(width, at: offset)
            if measure.hangs(unit) {
                hanging += width
                offset += 1
                lastBreak = offset
                continue
            }
            if width >= 2, offset > start { lastBreak = offset }
            guard cells + hanging + width <= budget else {
                if let lastBreak, lastBreak > start { return lastBreak }
                return offset > start ? offset : offset + 1
            }
            cells += hanging + width
            hanging = 0
            offset += 1
            if width >= 2 { lastBreak = offset }
        }
        return end
    }
}

/// Writes character widths for a contiguous slice starting at `base`.
private struct SliceWidthWriter {
    let base: Int
    var narrow: [UInt8] = []
    var wide: [Int: Int] = [:]
    var allUnitWidth = true

    init(base: Int) {
        self.base = base
    }

    mutating func write(_ cells: Int, at offset: Int) {
        let local = offset - base
        if local >= narrow.count {
            narrow.append(contentsOf: repeatElement(UInt8(0), count: local - narrow.count + 1))
        }
        if cells != 1 { allUnitWidth = false }
        if cells >= Int(UInt8.max) {
            narrow[local] = .max
            wide[offset] = cells
        } else {
            if narrow[local] == .max { wide[offset] = nil }
            narrow[local] = UInt8(cells)
        }
    }

    /// Trims any lookahead widths written past the final converged `end` offset,
    /// and recomputes `allUnitWidth` if lookahead characters were trimmed.
    mutating func trim(toEnd end: Int) {
        let wanted = max(0, end - base)
        guard narrow.count > wanted else { return }
        narrow.removeSubrange(wanted...)
        if !wide.isEmpty {
            wide = wide.filter { $0.key < end }
        }
        if !allUnitWidth, wide.isEmpty {
            allUnitWidth = narrow.allSatisfy { $0 == 1 }
        }
    }
}
