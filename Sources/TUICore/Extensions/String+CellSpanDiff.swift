//  🖥️ TUI — A Terminal UI framework for Swift
//  String+CellSpanDiff.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Cell Span Diff

/// One contiguous run of a row that has to be rewritten, ready to write.
///
/// See ``String/ansiCellDiff(replacing:width:mergingGapsUpTo:)``.
package struct ANSICellSpan: Equatable, Sendable {
    /// The 0-based visible column the run starts at. Move the cursor there
    /// (`column + 1` in the terminal's 1-based coordinates) before writing.
    package let column: Int

    /// The bytes to write once the cursor is at ``column``: the styling this run
    /// needs, then its cells.
    ///
    /// Spans are written **in the order they appear** and carry SGR state
    /// between them, so a span's opening escape is a delta from where the
    /// previous one left the terminal. Writing them out of order, or writing
    /// anything else in between, breaks that chain.
    ///
    /// Who ends the chain with a reset depends on which entry point built these.
    /// ``String/ansiCellDiff(replacing:width:mergingGapsUpTo:)`` plans one
    /// row in isolation and closes it; ``ANSIRowCells/diff(replacing:mergingGapsUpTo:continuing:)``
    /// hands the running state back so a caller writing many rows can keep it,
    /// and that caller owes the terminal the closing reset.
    package let content: String

    /// How many visible single-column cells ``content`` writes, so a writer
    /// emitting a later span on the same row knows where the cursor landed.
    package let cellCount: Int

    package init(column: Int, content: String, cellCount: Int = 0) {
        self.column = column
        self.content = content
        self.cellCount = cellCount
    }
}

/// What a row needs written to bring it from one frame to the next.
package enum ANSICellDiff: Equatable, Sendable {
    /// The two rows paint the same cells in the same styling. Nothing to write —
    /// which is not the same as the two strings being equal, since two different
    /// escape spellings can land the terminal in the same place.
    case identical

    /// Rewrite these runs, in this order, and nothing else.
    case spans([ANSICellSpan])

    /// Column accounting is not reliable for one of these rows, so only a
    /// whole-line rewrite is safe. See the bail-outs in
    /// ``String/ansiCellDiff(replacing:width:mergingGapsUpTo:)``.
    case wholeLine

    /// This plan with a reset added to its last span, when `emitted` says the
    /// spans leave the terminal styled.
    ///
    /// The reset is load-bearing exactly as it is on the whole-line path: it is
    /// what stops this row's styling leaking into whatever is drawn next. What
    /// changes with ``ANSIRowCells/diff(replacing:mergingGapsUpTo:continuing:)``
    /// is only WHEN it is owed — once at the end of a run of rows rather than
    /// once per row.
    package func closingStyling(from emitted: SGRState?) -> Self {
        guard case .spans(var spans) = self, let last = spans.last,
            emitted?.isDefault == false
        else { return self }
        spans[spans.count - 1] = ANSICellSpan(
            column: last.column, content: last.content + "\u{1B}[0m", cellCount: last.cellCount)
        return .spans(spans)
    }
}

extension String {

    // The measured divergences: `Documentation/Terminals/Terminal compatibility survey.md`.
    /// What has to be written to turn the row `previous` currently on screen
    /// into this one — as the **cell runs that actually differ**, rather than
    /// the whole row.
    ///
    /// ## Why
    ///
    /// `FrameDiffWriter` diffs by ROW: a row that differs anywhere is rewritten
    /// end to end. That is already the difference between repainting the screen
    /// and repainting a line, and for a spinner ticking on an otherwise still
    /// page it is the whole answer. It is a poor answer for a gesture that
    /// disturbs many rows a little — dragging a `NavigationSplitView` divider
    /// moves a boundary and shifts two panes, and measured at 140×42 that is
    /// **393 changed cells expressed in 10,747 bytes**: 28 rows rewritten in
    /// full, 3,906 cells written to say 393. Writes to a terminal block, so the
    /// frame rate a drag achieves is the terminal's drain rate divided by this
    /// number.
    ///
    /// ## What it compares
    ///
    /// Cells, not text: the pair `(character, netted SGR in force)` at each
    /// visible column. A pulsing cursor or a hover tint changes no character at
    /// all — only the styling — so a text diff would report the rows identical,
    /// and a byte diff would report a difference without being able to say
    /// where.
    ///
    /// Styling is compared by what it PAINTS, not by what it says: a cell
    /// holding a space shows its background and whatever draws ink on an empty
    /// cell, and nothing else — see
    /// ``SGRState/paintsBlankCellsIdentically(to:)``. Most of a
    /// terminal UI is blank cells, and comparing them strictly reports a row
    /// dirty for a foreground colour nobody can see.
    ///
    /// ## When it declines
    ///
    /// ``ANSICellDiff/wholeLine`` is returned rather than a wrong answer
    /// whenever the columns cannot be trusted:
    ///
    /// - **A cursor-moving escape.** The per-host emoji compensation injects
    ///   `CUF` into rows whose glyphs under-advance (see
    ///   `String+CursorCompensation.swift`), and a cursor move means a column's
    ///   identity no longer follows from counting characters. Only SGR and a
    ///   leading erase are tolerated.
    /// - **An erase anywhere but the head.** `ESC[2K` opens every built row and
    ///   is harmless there — the row is padded to its full width, so every
    ///   column is written explicitly afterwards. Mid-row it would clear cells
    ///   this diff has no way to account for.
    /// - **Any character this row claims more than one cell for.** This is the
    ///   important one, and it is not about splitting a wide glyph — that is
    ///   handled below. It is that a whole-row rewrite re-anchors at column 1
    ///   every time, so a terminal that advances a glyph differently from our
    ///   claim corrupts only that row, only until it next changes. A span write
    ///   has no anchor: it trusts our column count to say where the cursor
    ///   goes, and if the terminal disagrees the span lands in the wrong place
    ///   and the row never recovers. Every divergence measured so far is of
    ///   exactly this shape — a 2-cell claim meeting a 1-cell advance (bare
    ///   pictographs, lone regional indicators, SF-Symbol PUA glyphs, the
    ///   VS-15 chrome glyphs, skin-tone clusters) — so declining every
    ///   multi-cell claim declines every one of them, including on hosts whose model we have not measured. Single-cell
    ///   characters are NOT free of disagreement everywhere: box drawing,
    ///   arrows, `●`, Greek, Cyrillic and much of accented Latin-1 are East
    ///   Asian Ambiguous, which every measured host advances one cell with its
    ///   default settings and advances two where it is set to draw ambiguous
    ///   characters wide (iTerm2's "Ambiguous characters are double-width",
    ///   Apple Terminal's and GNOME Terminal's equivalents). A span on such a
    ///   host lands left of where the row was drawn, and the row stays garbled
    ///   until it is next written whole. This walk accepts them regardless,
    ///   because they are the ordinary row; the app asks the terminal at
    ///   startup whether it draws them wide, and there its frame writer
    ///   writes whole rows only (`TerminalAmbiguousWidthQuery`,
    ///   `FrameDiffWriter.writesSpans`). See the survey's "Ambiguous
    ///   characters drawn wide: the startup probe".
    /// - **A row that does not decompose to exactly `width` columns** — an empty
    ///   row against a full one, most often.
    /// - **A picture's cell to write in the column before the last.** After it
    ///   the cursor is on the last column with the cell's marks still to come,
    ///   and a terminal with autowrap off may give them to what the last
    ///   column holds. A whole row erases that column first.
    ///
    /// - Parameters:
    ///   - previous: The row currently on screen.
    ///   - width: The terminal width both rows are built to.
    ///   - gap: How many unchanged columns may sit inside one span. Bridging a
    ///     short gap is cheaper than closing a span and opening another, which
    ///     costs a cursor move and a fresh statement of styling.
    package func ansiCellDiff(
        replacing previous: String,
        width: Int,
        mergingGapsUpTo gap: Int
    ) -> ANSICellDiff {
        guard width > 0,
            let new = ANSIRowCells(decomposing: self, width: width),
            let old = ANSIRowCells(decomposing: previous, width: width)
        else { return .wholeLine }
        // One row, planned on its own: nothing precedes it that we may assume,
        // and nothing follows it that will clean up — so it states itself from a
        // reset and closes with one.
        var emitted: SGRState?
        return new.diff(replacing: old, mergingGapsUpTo: gap, continuing: &emitted)
            .closingStyling(from: emitted)
    }
}
