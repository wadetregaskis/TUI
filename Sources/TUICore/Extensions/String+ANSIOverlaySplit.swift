//  🖥️ TUI — A Terminal UI framework for Swift
//  String+ANSIOverlaySplit.swift
//
//  A styled line cut for compositing: the cells before an overlay, the cells
//  after it, and the state in force at each seam, from one scan
//  (`ansiOverlaySplit`). Split out of String+ANSISplitting.swift, whose other
//  cuts share its escape rules.
//
//  Created by LAYERED.work
//  License: MIT

extension String {
    // The whole-line walk was hunt 11-20's CORE1-5.
    /// Everything ``FrameBuffer``'s overlay insertion needs about a line, from
    /// ONE scan and with no intermediate array.
    ///
    /// The five calls it replaces — ``ansiAwarePrefixWithWidth(visibleCount:)``,
    /// ``ansiAwareSuffix(droppingVisible:)``, ``ansiStateBefore(visibleColumn:)``
    /// and two ``strippedLength`` reads — each walked the line through
    /// ``ansiSegments()``, which materialises one enum case per character.
    /// Compositing a child into a row therefore rescanned (and re-allocated) the
    /// whole line five times over, and a row's line grows with every styled child
    /// already written into it. An Instruments trace of a custom `Layout` placing
    /// 160 children put `insertOverlay` at 66.9% of the run, `ansiSegments` alone
    /// at 37.9%.
    ///
    /// The semantics of each field are exactly those of the function it replaces,
    /// including the ones that look like quirks and are not:
    /// - the prefix STOPS at the first visible character that would overrun
    ///   `prefixColumns`, and takes no further ANSI after that point — nor does
    ///   it close what it leaves open there, as a clip does: the overlay is
    ///   spliced in after it, and the style before the suffix restated;
    /// - the suffix keeps everything — ANSI included — from the first character
    ///   at or beyond `suffixDropColumns`, and nothing before it;
    /// - `styleBeforeSuffix` is the NETTED state at that column, not the
    ///   escapes concatenated. Concatenating is also correct — a terminal nets
    ///   an open/reset pair itself — but the answer is written back INTO the
    ///   line, so the next child's replay would contain this one's and the row
    ///   would double per child. See ``SGRState``.
    ///
    /// The walk counts cells only as far as both cuts: the first cell past
    /// `prefixColumns`, and the cell that reaches `suffixDropColumns`. The two
    /// pieces are the line's own bytes either side of them, taken as two copies
    /// — the prefix the head up to its cut (and the link close it owes), the
    /// suffix the tail from its start — so the cells after the overlay are never
    /// decoded. It walked the whole line Character by Character, a `String` per
    /// visible run and an append per cell, for every row of every overlay, every
    /// animation tick and every opacity splice: a 3-cell label spliced at column
    /// 10 of a 200-cell row decoded all 200 (25.8% of Stress `canvas-labels`).
    /// Only the line's whole width needs the rest of it: a caller that knows the
    /// width says so (`knownTotalWidth`), and without it
    /// the suffix is measured as ``strippedLength`` measures it, which reads a
    /// run of scalars that stand alone without clustering it.
    ///
    /// - Parameters:
    ///   - prefixColumns: Visible columns to keep at the front.
    ///   - suffixDropColumns: Visible columns to drop before the suffix begins.
    ///   - knownTotalWidth: The line's visible width (its ``strippedLength``),
    ///     where the caller knows it — a buffer's row, which it pads to a width
    ///     it holds — so nothing past the cuts is read. `nil` measures the
    ///     suffix.
    ///   - notingFields: Whether to note each column inside the span where the
    ///     field changes (``ANSIOverlaySplit/fieldsUnderOverlay``). Only a caller
    ///     that paints the overlay over them reads them; the two splices whose
    ///     overlay already states every field — the animation tick's and the
    ///     opacity resolution's — pass `false`, and the second runs once per step
    ///     of every cycling fade.
    /// - Returns: Everything ``FrameBuffer/insertOverlay(base:overlay:atColumn:overlayIsPainted:)``
    ///   needs from this line, in one scan — see ``ANSIOverlaySplit``.
    func ansiOverlaySplit(
        prefixColumns: Int, suffixDropColumns: Int, knownTotalWidth: Int? = nil, notingFields: Bool = true,
        terminalForeground: () -> SGRState.Colour? = { nil }
    ) -> ANSIOverlaySplit {
        let split = utf8.withContiguousStorageIfAvailable { bytes in
            var scan = OverlaySplitScan(
                prefixColumns: prefixColumns, suffixDropColumns: suffixDropColumns, notingFields: notingFields)
            let stop = unsafe scan.walk(bytes, terminalForeground: terminalForeground)
            return scan.split(
                of: self, byteCount: bytes.count, walkedToEnd: stop == bytes.count, knownTotalWidth: knownTotalWidth,
                terminalForeground: terminalForeground)
        }
        if let split { return split }
        // A lazily bridged string with no contiguous UTF-8, which this framework
        // does not make: made contiguous once, and split.
        var contiguous = self
        contiguous.makeContiguousUTF8()
        return contiguous.ansiOverlaySplit(
            prefixColumns: prefixColumns, suffixDropColumns: suffixDropColumns, knownTotalWidth: knownTotalWidth,
            notingFields: notingFields, terminalForeground: terminalForeground)
    }
}

extension String {
    // The terminal's own background under an overlay: "Opacity as composition" §107.
    /// The field a cell in `state` SHOWS, `slot` being what its background slot holds
    /// as a row still to be written reads it: that, unless the cell is reversed.
    ///
    /// Under reverse video a cell shows the ink the 7 exchanges its field with — the
    /// colour a reversed row or caret is filled with — wherever that has a spelling as
    /// a field. Read off the background slot, an overlay over a list's reversed cursor
    /// row was drawn on the row's INK. The terminal's own foreground has no such
    /// spelling — only a 7 draws it as a field — so it is held as a field of its own
    /// kind (``SGRState/Colour/terminalForegroundField``), which the painter draws by
    /// reversing the cell laid on it, or as the RGB the terminal reported for it, where
    /// the caller knows one (`terminalForeground`, asked only then). Read off the slot
    /// there too, an overlay over it took the terminal's own background.
    static func shownField(
        of state: SGRState, slot: SGRState.Colour?, terminalForeground: () -> SGRState.Colour?
    ) -> SGRState.Colour? {
        guard state.reversesVideo else { return slot }
        guard let ink = state.foregroundColour else {
            return terminalForeground() ?? SGRState.Colour.terminalForegroundField
        }
        return ink.asFieldFromInk ?? slot
    }
}

// MARK: - The split itself

/// One line cut for compositing, from a single scan.
///
/// A struct rather than a tuple because there are eight answers and they are
/// not interchangeable; the fields carry the names the call site reads.
struct ANSIOverlaySplit {
    /// The visible columns before the overlay, with their styling.
    let prefix: String
    /// How wide ``prefix`` actually came out — short of the requested column
    /// when a wide character straddles it.
    let prefixWidth: Int
    /// Everything from the first character at or past the overlay's right edge.
    let suffix: String
    /// How wide ``suffix`` is.
    let suffixWidth: Int
    /// The NETTED styling where the suffix begins, ready to re-emit — a stated
    /// `ESC[49m` in force there included, which netting alone would drop.
    let styleBeforeSuffix: String
    /// The field in force where the overlay lands — `""` for none, which the row
    /// builder puts the page under, and `ESC[49m` for the terminal's own — what
    /// an overlay cell that names none is drawn over, where
    /// ``fieldsUnderOverlay`` is uniform.
    let backgroundUnderOverlay: String
    /// The field under each column the overlay covers: the one it lands on, and
    /// every column where it changes — or the first alone, uniform, for a split
    /// asked not to note them.
    let fieldsUnderOverlay: FieldsUnderOverlay
    /// The line's whole visible width.
    let totalWidth: Int

    /// The column the suffix was dropped from — the overlay's end, so a
    /// caller holding the split need not measure the overlay again.
    let suffixDropColumns: Int
}

// MARK: - The walk

/// ``String/ansiOverlaySplit(prefixColumns:suffixDropColumns:knownTotalWidth:notingFields:terminalForeground:)``'s
/// walk of a line's UTF-8: where each cut falls, as byte offsets, and the state
/// the escapes before the suffix net to.
///
/// Cells are counted as the line's own visible runs cluster — each run between
/// two escapes on its own, never across one — without copying a run out to
/// cluster it where it need not be: a scalar that stands alone
/// (``Character/isStandaloneClusterScalar(_:)``, or any ASCII) next to another
/// that does is a cluster by itself, which is nearly every cell of a row. Where
/// that cannot be proven, the stretch up to the next point where it can is
/// clustered as a `String`: both of its ends are breaks, so it clusters as the
/// run did.
private struct OverlaySplitScan {
    let prefixColumns: Int
    let suffixDropColumns: Int
    let notingFields: Bool

    /// The cells counted so far.
    private var total = 0
    /// Whether the prefix is still taking what the walk passes.
    private var prefixOpen: Bool
    /// The bytes and the cells the prefix keeps.
    private var prefixEnd = 0
    private var prefixWidth = 0
    /// The byte the suffix begins at, once the walk has reached it, and the
    /// cells before it.
    private var suffixStart: Int?
    private var widthBeforeSuffix = 0
    private var style = SGRState()
    // The FIELD, as a row still to be written reads one — none after a reset,
    // where the row builder puts the page back; a stated `ESC[49m`, the
    // terminal's own (`.named(49)`); or a colour — and not `style`'s
    // background, which nets a reset and a 49 into one `nil`. That is exact
    // for bytes that go to the terminal as they are, and in a row the writer
    // has yet to finish the two are two fields (`Opacity as composition`
    // §94): read as none, a stated 49 in the base put an overlay's bare cells,
    // and the cells after the overlay, on the page where the base shows the
    // terminal's own. Tracked beside `style` from what each sequence says
    // about the background (`applyReportingBackground`), which is the same
    // parse `apply` makes, so nothing is netted twice — netting twice made
    // compositing a `Layout`'s children quadratic in escapes all over again,
    // which is the very thing this one-scan split exists to have fixed.
    private var field: SGRState.Colour?
    // The state where the overlay LANDS, with `field` at its column, and the
    // field a cell there shows, read from it once, when first asked.
    private var stateUnder: (style: SGRState, field: SGRState.Colour?) = (SGRState(), nil)
    private var readUnder: SGRState.Colour??
    // And where that field CHANGES under the overlay: an escape between its
    // first and its last column moves the field under every cell after it.
    // `style` has just applied it, so noting one costs a comparison, and only
    // an escape inside the span is noted at all. Under nearly every overlay
    // none of them moves the field, and nothing is kept. Nor is anything
    // noted for a caller that will not paint the overlay (`notingFields`).
    private var changes = FieldsUnderOverlay.Recorder()
    // Two scans, because the two halves are cut at different columns: the
    // prefix ends at `prefixColumns` and owes a close there, the suffix
    // begins at `suffixDropColumns` and owes the opening sequence. One
    // scan could only ever be right about one of them.
    private var prefixLink = HyperlinkScan()
    private var suffixLink = HyperlinkScan()

    init(prefixColumns: Int, suffixDropColumns: Int, notingFields: Bool) {
        self.prefixColumns = prefixColumns
        self.suffixDropColumns = suffixDropColumns
        self.notingFields = notingFields
        prefixOpen = prefixColumns > 0
        suffixStart = suffixDropColumns <= 0 ? 0 : nil
    }

    /// Whether both cuts are found: nothing after this point changes the
    /// split but the line's width.
    private var isSettled: Bool { !prefixOpen && suffixStart != nil }

    /// Walks `bytes` and returns the offset it stopped at: the first point the
    /// split is settled, or the end.
    mutating func walk(_ bytes: UnsafeBufferPointer<UInt8>, terminalForeground: () -> SGRState.Colour?) -> Int {
        var index = 0
        while index < bytes.count, !isSettled {
            guard unsafe bytes[index] == 0x1B else {
                index = unsafe visibleRun(bytes, from: index)
                continue
            }
            let sequence = unsafe String.escapeSequenceEnd(startingAt: index, in: bytes)
            // The byte rules end an `ESC (` family at its final BYTE, and the scalar
            // walk this split was at its final scalar: the two differ only for a
            // final outside ASCII, whose continuation bytes are taken with it.
            var end = sequence.end
            while end < bytes.count, unsafe bytes[end] & 0xC0 == 0x80 { end += 1 }
            unsafe escape(bytes, from: index, to: end, isSGR: sequence.isSGR, terminalForeground: terminalForeground)
            index = end
        }
        return index
    }

    /// One escape sequence, `bytes[start..<end]`: the prefix's while it is open,
    /// and netted while the suffix has not begun.
    private mutating func escape(
        _ bytes: UnsafeBufferPointer<UInt8>, from start: Int, to end: Int, isSGR: Bool,
        terminalForeground: () -> SGRState.Colour?
    ) {
        let nets = suffixStart == nil
        let notesPrefixLink = prefixOpen && !isSGR
        if prefixOpen { prefixEnd = end }
        guard nets || notesPrefixLink else { return }
        // A string only for a link's scan, which is of an escape that isn't an
        // SGR: a true-colour one is past what a string holds in place, so each
        // was an allocation.
        guard isSGR else {
            let text = unsafe Self.text(bytes, start..<end)
            if notesPrefixLink { prefixLink.note(text) }
            if nets { suffixLink.note(text) }
            return
        }
        switch unsafe style.applyReportingBackground(utf8: UnsafeBufferPointer(rebasing: bytes[start..<end])) {
        case .reset: field = nil
        case .terminalDefault: field = SGRState.Colour.statedTerminalField
        case .colour: field = style.backgroundColour
        case nil: break
        }
        // What a cell there SHOWS as its field (`shownField`) — read only
        // where a cell under the overlay is in it: the last state before the
        // overlay's first column, read once it is known to be the last, and
        // each change inside the span for a caller that notes them. Read at
        // every escape before the overlay, and at every one inside it for a
        // caller that notes none, it asked the caller for the terminal's
        // foreground at each of them while a reversal in the terminal's own
        // ink was in force, where only the last before the overlay is under it.
        if total <= prefixColumns {
            stateUnder = (style, field)
        } else if notingFields {
            let shown = String.shownField(of: style, slot: field, terminalForeground: terminalForeground)
            let first = fieldUnder(terminalForeground: terminalForeground)
            changes.note(shown, at: total, first: first)
        }
    }

    /// One cell, `width` wide, whose bytes end at `end`.
    private mutating func cell(width: Int, endingAt end: Int) {
        if prefixOpen {
            // The cut. An overlay is composited straight after the prefix, so a
            // link left open would run underneath it: `split` closes it.
            if prefixWidth + width > prefixColumns {
                prefixOpen = false
            } else {
                prefixEnd = end
                prefixWidth += width
            }
        }
        total += width
        if suffixStart == nil, total >= suffixDropColumns {
            suffixStart = end
            widthBeforeSuffix = total
        }
    }

    /// The cells of the visible run that begins at `start`, up to the next escape,
    /// the end, or the point the split is settled; returns where it stopped.
    private mutating func visibleRun(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
        var cursor = start
        while cursor < bytes.count, unsafe bytes[cursor] != 0x1B, !isSettled {
            let scalar = unsafe String.scalar(at: cursor, in: bytes)
            let next = cursor + scalar.length
            if scalar.value == Unicode.Scalar.terminalImagePlaceholder.value,
                let end = unsafe Self.pictureCellEnd(marksFrom: next, in: bytes)
            {
                cell(width: 1, endingAt: end)
                cursor = end
                continue
            }
            guard Self.standsAlone(scalar.value), unsafe Self.breaks(after: scalar.value, at: next, in: bytes) else {
                cursor = unsafe clusters(bytes, from: cursor)
                continue
            }
            let width =
                if scalar.value >= 0x20, scalar.value <= 0x7E { 1 } else {
                    Unicode.Scalar(scalar.value)?.loneTerminalWidth ?? 0
                }
            cell(width: width, endingAt: next)
            cursor = next
        }
        return cursor
    }

    /// The clusters from `start`, a break, to the next point that is provably one,
    /// counted as the standard library clusters them; returns where it stopped.
    private mutating func clusters(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
        let end = unsafe Self.nextProvenBreak(after: start, in: bytes)
        let stretch = unsafe Self.text(bytes, start..<end)
        var cursor = start
        for character in stretch {
            if isSettled { return cursor }
            cursor += character.utf8.count
            cell(width: character.terminalWidth, endingAt: cursor)
        }
        return cursor
    }

    /// The end of a picture's cell whose placeholder ends at `start`, past the
    /// row and column marks on it; or `nil` where what follows them might join
    /// its cluster. `String.pictureCellEnd(from:)`, in bytes.
    private static func pictureCellEnd(marksFrom start: Int, in bytes: UnsafeBufferPointer<UInt8>) -> Int? {
        var cursor = start
        while cursor < bytes.count, unsafe bytes[cursor] >= 0x80 {
            let scalar = unsafe String.scalar(at: cursor, in: bytes)
            if scalar.value == Unicode.Scalar.terminalImagePlaceholder.value { return cursor }
            guard let mark = Unicode.Scalar(scalar.value), KittyGraphics.isRowColumnDiacritic(mark) else { return nil }
            cursor += scalar.length
        }
        return cursor
    }

    /// The first offset after `start` with a cluster break provably before it — two
    /// scalars that stand alone, not CR LF, or one and a picture's cell — or the run's
    /// end.
    private static func nextProvenBreak(after start: Int, in bytes: UnsafeBufferPointer<UInt8>) -> Int {
        var previous = unsafe String.scalar(at: start, in: bytes)
        var cursor = start + previous.length
        while cursor < bytes.count, unsafe bytes[cursor] != 0x1B {
            let scalar = unsafe String.scalar(at: cursor, in: bytes)
            if standsAlone(previous.value), breaksFromStandalone(scalar.value), !(previous.value == 0x0D && scalar.value == 0x0A) {
                return cursor
            }
            previous = scalar
            cursor += scalar.length
        }
        return cursor
    }

    /// Whether there is a cluster break between a scalar that stands alone,
    /// `value`, and what begins at `next`: the run's end, or another that does.
    private static func breaks(after value: UInt32, at next: Int, in bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        guard next < bytes.count else { return true }
        let byte = unsafe bytes[next]
        if byte == 0x1B { return true }
        if byte < 0x80 { return !(value == 0x0D && byte == 0x0A) }
        return breaksFromStandalone(unsafe String.scalar(at: next, in: bytes).value)
    }

    /// Whether `value` begins a cluster after a scalar that stands alone: another
    /// such, or the placeholder a picture's cell opens with.
    private static func breaksFromStandalone(_ value: UInt32) -> Bool {
        standsAlone(value) || value == Unicode.Scalar.terminalImagePlaceholder.value
    }

    /// A scalar that is a cluster of its own beside another such: any ASCII — two
    /// always break but CR LF, and a control breaks from anything — or one
    /// ``Character/isStandaloneClusterScalar(_:)`` names.
    private static func standsAlone(_ value: UInt32) -> Bool {
        value < 0x80 || Character.isStandaloneClusterScalar(value)
    }

    /// `bytes[range]` as a `String`, for an escape to net or a stretch to
    /// cluster; `range` begins and ends at scalar boundaries.
    private static func text(_ bytes: UnsafeBufferPointer<UInt8>, _ range: Range<Int>) -> String {
        // The lint rule is about `Data`, and there is none.
        // swiftlint:disable:next optional_data_string_conversion
        unsafe String(decoding: UnsafeBufferPointer(rebasing: bytes[range]), as: UTF8.self)
    }

    /// The field a cell where the overlay lands shows, read once.
    private mutating func fieldUnder(terminalForeground: () -> SGRState.Colour?) -> SGRState.Colour? {
        if let read = readUnder { return read }
        let read = String.shownField(
            of: stateUnder.style, slot: stateUnder.field, terminalForeground: terminalForeground)
        readUnder = .some(read)
        return read
    }

    /// The split of `line`, whose UTF-8 (`byteCount` bytes) this walked to the end
    /// or to where the split is settled, and which is `knownTotalWidth` cells wide
    /// where the caller knows.
    mutating func split(
        of line: String, byteCount: Int, walkedToEnd: Bool, knownTotalWidth: Int?,
        terminalForeground: () -> SGRState.Colour?
    ) -> ANSIOverlaySplit {
        // The line's own bytes, two copies of them: every offset here is a scalar
        // boundary, so the view's slice is a `String` without decoding it again.
        func bytes(_ range: Range<Int>) -> String {
            if range.count == byteCount { return line }
            let utf8 = line.utf8
            let lower = utf8.index(utf8.startIndex, offsetBy: range.lowerBound)
            let upper = utf8.index(lower, offsetBy: range.count)
            // Never `nil` (both ends are scalar boundaries); decoded if it were. The
            // lint rule is about `Data`, and there is none.
            // swiftlint:disable:next optional_data_string_conversion
            return String(utf8[lower..<upper]) ?? String(decoding: utf8[lower..<upper], as: UTF8.self)
        }
        // A line SHORTER than the overlay's column never reaches the cut, so its
        // link is still open at its end — and the overlay is composited straight
        // after it either way.
        let close = prefixLink.closingIfOpen
        let prefix = close.isEmpty ? bytes(0..<prefixEnd) : bytes(0..<prefixEnd) + close
        // The suffix begins inside whatever link the dropped columns opened,
        // and carries no width, so it goes in front of the content rather than
        // into a field of its own: `suffixWidth` is unchanged by construction.
        let reopening = suffixLink.reopening
        let tail = suffixStart.map { bytes($0..<byteCount) } ?? ""
        // Settled short of the end, the suffix has begun, and its cells are the rest
        // of the line's: it starts at a break in a run, and the rest of the run
        // clusters from a break as the run did.
        let totalWidth =
            if walkedToEnd { total } else { knownTotalWidth ?? widthBeforeSuffix + tail.strippedLength }
        let suffix = reopening.isEmpty ? tail : reopening + tail
        // What the suffix begins in goes back after the overlay's reset, a stated
        // 49 included: netted away, the cells after the overlay took the page.
        var restored = style
        if field == SGRState.Colour.statedTerminalField { restored.setBackground(field) }
        let under = fieldUnder(terminalForeground: terminalForeground)

        return ANSIOverlaySplit(
            prefix: prefix, prefixWidth: prefixWidth, suffix: suffix,
            suffixWidth: suffixStart == nil ? 0 : totalWidth - widthBeforeSuffix,
            styleBeforeSuffix: restored.rendered,
            // No escape spells the terminal's own foreground as a field; a caller
            // meets it in `fieldsUnderOverlay` and reverses the cells laid on it.
            backgroundUnderOverlay: under.flatMap {
                $0 == SGRState.Colour.terminalForegroundField ? nil : SGRState.backgroundEscape($0)
            } ?? "",
            fieldsUnderOverlay: FieldsUnderOverlay(
                column: prefixColumns, first: under, changes: changes.changes),
            totalWidth: totalWidth,
            suffixDropColumns: suffixDropColumns)
    }
}

extension String {
    /// The scalar whose UTF-8 begins at `index`, and how many bytes it takes. A
    /// `String`'s bytes are valid UTF-8, so the continuation bytes are there.
    @inline(__always)
    static func scalar(at index: Int, in bytes: UnsafeBufferPointer<UInt8>) -> (value: UInt32, length: Int) {
        let lead = UInt32(unsafe bytes[index])
        if lead < 0x80 { return (lead, 1) }
        let second = UInt32(unsafe bytes[index + 1]) & 0x3F
        if lead < 0xE0 { return ((lead & 0x1F) << 6 | second, 2) }
        let third = UInt32(unsafe bytes[index + 2]) & 0x3F
        if lead < 0xF0 { return ((lead & 0x0F) << 12 | second << 6 | third, 3) }
        let fourth = UInt32(unsafe bytes[index + 3]) & 0x3F
        return ((lead & 0x07) << 18 | second << 12 | third << 6 | fourth, 4)
    }
}
