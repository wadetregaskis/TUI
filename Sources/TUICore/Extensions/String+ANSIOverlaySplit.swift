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
    /// - Parameters:
    ///   - prefixColumns: Visible columns to keep at the front.
    ///   - suffixDropColumns: Visible columns to drop before the suffix begins.
    ///   - notingFields: Whether to note each column inside the span where the
    ///     field changes (``ANSIOverlaySplit/fieldsUnderOverlay``). Only a caller
    ///     that paints the overlay over them reads them; the two splices whose
    ///     overlay already states every field — the animation tick's and the
    ///     opacity resolution's — pass `false`, and the second runs once per step
    ///     of every cycling fade.
    /// - Returns: Everything ``FrameBuffer/insertOverlay(base:overlay:atColumn:overlayIsPainted:)``
    ///   needs from this line, in one scan — see ``ANSIOverlaySplit``.
    func ansiOverlaySplit(
        prefixColumns: Int, suffixDropColumns: Int, notingFields: Bool = true,
        terminalForeground: () -> SGRState.Colour? = { nil }
    ) -> ANSIOverlaySplit {
        var prefix = ""
        var prefixWidth = 0
        var prefixOpen = prefixColumns > 0
        var suffix = ""
        var suffixWidth = 0
        var style = SGRState()
        // The state where the overlay LANDS — what the covered cells are
        // painted on, so an overlay cell that states no background of its own
        // can keep this one.
        //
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
        var field: SGRState.Colour?
        // The state where the overlay LANDS, with `field` at its column, and the
        // field a cell there shows, read from it once, when first asked.
        var stateUnder: (style: SGRState, field: SGRState.Colour?) = (SGRState(), nil)
        var readUnder: SGRState.Colour??
        func fieldUnder() -> SGRState.Colour? {
            if let read = readUnder { return read }
            let read = Self.shownField(of: stateUnder.style, slot: stateUnder.field, terminalForeground: terminalForeground)
            readUnder = .some(read)
            return read
        }
        // And where that field CHANGES under the overlay: an escape between its
        // first and its last column moves the field under every cell after it.
        // `style` has just applied it, so noting one costs a comparison, and only
        // an escape inside the span is noted at all. Under nearly every overlay
        // none of them moves the field, and nothing is kept. Nor is anything
        // noted for a caller that will not paint the overlay (`notingFields`).
        var changes = FieldsUnderOverlay.Recorder()
        var total = 0
        // Two scans, because the two halves are cut at different columns: the
        // prefix ends at `prefixColumns` and owes a close there, the suffix
        // begins at `suffixDropColumns` and owes the opening sequence. One
        // scan could only ever be right about one of them.
        var prefixLink = HyperlinkScan()
        var suffixLink = HyperlinkScan()

        let scalars = unicodeScalars
        var index = scalars.startIndex
        var pending = Self.UnicodeScalarView()

        // Visible scalars are buffered so they can be grouped into Characters —
        // width is a per-CHARACTER property, and a grapheme may span scalars.
        func flushVisible() {
            guard !pending.isEmpty else { return }
            for character in String(pending) {
                let width = character.terminalWidth
                let keeping = total >= suffixDropColumns
                if prefixOpen {
                    if prefixWidth + width > prefixColumns {
                        // The cut. An overlay is composited straight after
                        // this, so a link left open would run underneath it.
                        prefix += prefixLink.closingIfOpen
                        prefixOpen = false
                    } else {
                        prefix.append(character)
                        prefixWidth += width
                    }
                }
                if keeping {
                    suffix.append(character)
                    suffixWidth += width
                }
                total += width
            }
            pending = Self.UnicodeScalarView()
        }

        while index < scalars.endIndex {
            guard scalars[index].value == 0x1B else {  // not ESC → visible
                pending.append(scalars[index])
                index = scalars.index(after: index)
                continue
            }
            flushVisible()
            let (end, isSGR) = Self.escapeSequenceEnd(startingAt: index, in: scalars)
            let text = String(scalars[index..<end])
            index = end
            if prefixOpen {
                prefix += text
                if !isSGR { prefixLink.note(text) }
            }
            if total >= suffixDropColumns {
                suffix += text
            } else if isSGR {
                switch style.applyReportingBackground(text) {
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
                    changes.note(
                        Self.shownField(of: style, slot: field, terminalForeground: terminalForeground), at: total,
                        first: fieldUnder())
                }
            } else {
                suffixLink.note(text)
            }
        }
        flushVisible()

        // A line SHORTER than the overlay's column never reaches the cut in
        // `flushVisible`, so its link is still open here — and the overlay is
        // composited straight after it either way.
        if prefixOpen { prefix += prefixLink.closingIfOpen }
        // The suffix begins inside whatever link the dropped columns opened,
        // and carries no width, so it goes in front of the content rather than
        // into a field of its own: `suffixWidth` is unchanged by construction.
        let resumedSuffix = suffixLink.reopening + suffix
        // What the suffix begins in goes back after the overlay's reset, a stated
        // 49 included: netted away, the cells after the overlay took the page.
        var restored = style
        if field == SGRState.Colour.statedTerminalField { restored.setBackground(field) }
        let under = fieldUnder()

        return ANSIOverlaySplit(
            prefix: prefix, prefixWidth: prefixWidth, suffix: resumedSuffix,
            suffixWidth: suffixWidth,
            styleBeforeSuffix: restored.rendered,
            // No escape spells the terminal's own foreground as a field; a caller
            // meets it in `fieldsUnderOverlay` and reverses the cells laid on it.
            backgroundUnderOverlay: under.flatMap {
                $0 == SGRState.Colour.terminalForegroundField ? nil : SGRState.backgroundEscape($0)
            } ?? "",
            fieldsUnderOverlay: FieldsUnderOverlay(
                column: prefixColumns, first: under, changes: changes.changes),
            totalWidth: total,
            suffixDropColumns: suffixDropColumns)
    }
}

extension String {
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
    /// there too, an overlay over it took the terminal's own background (`Opacity as
    /// composition` §107).
    fileprivate static func shownField(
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
