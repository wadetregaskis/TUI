//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldContentRenderer+Rows.swift
//
//  A vertical text field's rows: each one a field line, drawn by the same
//  builders a field on one line uses, from the rows its text wraps into.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension TextFieldContentRenderer {
    /// What a vertical field shows: the rows its text — or, while the text is
    /// empty, its prompt — wraps into, the window of them it draws, and where
    /// the caret and selection are.
    struct Rows {
        /// The text or prompt, laid out at ``width``.
        let layout: SoftWrapLayout

        /// The characters ``layout`` laid out.
        let characters: TextCharacters

        /// Whether ``characters`` are the prompt's, drawn as a placeholder.
        let isPrompt: Bool

        /// The caret's character offset.
        let caret: Int

        /// The selected character offsets, if anything is selected.
        let selection: Range<Int>?

        /// A rectangular Option-drag selection, if active.
        var block: TextEditorBlock?

        /// Which row an offset where a row wrapped is drawn on.
        let affinity: TextSelectionAffinity

        /// The first row drawn.
        let firstRow: Int

        /// How many rows are drawn — past the text's last, blank ones.
        let count: Int

        /// The cells each row is drawn in.
        var width: Int { layout.width }
    }

    /// The prompt's text, paragraph by paragraph, for a field that draws it over
    /// several rows — or `""` for none — spelled as `spelling` says, as the
    /// field's own context would spell it: the prompt is drawn in a context of
    /// its own, at its natural size (``NaturalExtent/render(_:context:)``), so
    /// no paragraph is broken before the field wraps it at its own width, and
    /// none is lost however many there are.
    static func promptParagraphs(
        _ prompt: Text?, spelling: TextSpelling, environment: EnvironmentValues? = nil
    ) -> String {
        guard let prompt else { return "" }
        // No extent of its own: the prompt is measured for one.
        let context = promptContext(from: environment, spelling: spelling, availableHeight: 0)
        let buffer = NaturalExtent.render(prompt, context: context)
        return buffer.lines.map(\.stripped).joined(separator: "\n")
    }

    /// Each drawn row of a vertical field, every one exactly the rows' width:
    /// its line, its caret's run when the caret is on it, and its claims, all
    /// in the row's own frame — the caller knows where the row goes.
    ///
    /// A row is a field line, built by the very builders a field on one line
    /// uses: an unfocused row as unfocused text, a focused one with its part of
    /// the selection and, on the caret's row, the caret. So a selection, a
    /// caret and a faded palette draw in a vertical field exactly as they do
    /// in a single line.
    func buildRows(
        _ rows: Rows, isFocused: Bool, palette: any Palette, cursorStyle: TextCursorStyle,
        cursorTimer: CursorTimer?, cursorTiming: IndicatorCycleTiming?
    ) -> [FieldContent] {
        let layout = rows.layout
        let caretRow = isFocused ? layout.row(of: rows.caret, affinity: rows.affinity) : nil

        func unweighted(_ index: Int) -> FieldContent {
            guard index < layout.rows.count else {
                return buildTextContent(text: "", palette: palette, background: surface, width: rows.width)
            }
            let row = layout.rows[index]
            let text = rows.characters.string(in: row.start..<row.end)
            if rows.isPrompt {
                guard index == caretRow else {
                    return buildPromptContent(palette: palette, background: surface, width: rows.width, text: text)
                }
                return buildTextWithCursor(
                    text: text, cursorPosition: 0, selectionRange: nil, palette: palette,
                    cursorStyle: cursorStyle, cursorTimer: cursorTimer, cursorTiming: cursorTiming,
                    background: surface, width: rows.width,
                    foregroundOverride: Self.promptColor(palette: palette, on: surface),
                    displayOverride: { $0 })
            }
            guard isFocused else {
                return buildTextContent(text: text, palette: palette, background: surface, width: rows.width)
            }
            if let activeBlock = rows.block, !activeBlock.columns.isEmpty {
                let selectedColumns = activeBlock.rows.contains(index) ? activeBlock.columns : nil
                let insertion =
                    index == caretRow
                    ? layout.cells(inRow: index, before: row.start + Self.caretOnRow(index, of: rows)) : nil
                return buildBlockRow(
                    text: text, selectedColumns: selectedColumns, insertionColumn: insertion,
                    palette: palette, background: surface, width: rows.width)
            }
            return buildTextWithCursor(
                text: text,
                cursorPosition: index == caretRow ? Self.caretOnRow(index, of: rows) : nil,
                selectionRange: rows.selection.flatMap { Self.selection($0, onRow: row) },
                palette: palette, cursorStyle: cursorStyle, cursorTimer: cursorTimer,
                cursorTiming: cursorTiming, background: surface, width: rows.width)
        }

        // Each row weighted as a single-line field's content is (`weighted(_:)`).
        return (rows.firstRow..<(rows.firstRow + rows.count)).map { index in weighted(unweighted(index)) }
    }

    /// The caret's offset within `row`, moved back until it is drawn inside the
    /// width: a caret further into a run of hanging spaces than the margin is
    /// drawn on the margin, as ``SoftWrapLayout`` describes.
    private static func caretOnRow(_ row: Int, of rows: Rows) -> Int {
        let layout = rows.layout
        let start = layout.rows[row].start
        var offset = min(max(start, rows.caret), layout.rows[row].end)
        while offset > start, layout.cells(inRow: row, before: offset) > layout.width - 1 {
            offset -= 1
        }
        return offset - start
    }

    /// The part of `selection` on `row`, as offsets within the row.
    private static func selection(_ selection: Range<Int>, onRow row: SoftWrapLayout.Row) -> Range<Int>? {
        let lower = max(selection.lowerBound, row.start)
        let upper = min(selection.upperBound, row.end)
        return lower < upper ? (lower - row.start)..<(upper - row.start) : nil
    }

    /// Draws one row while a rectangular Option-drag block is active, lighting
    /// up every cell in `selectedColumns` (including trailing pad cells on rows
    /// shorter than the rectangle, matching `TextEditor`) and hiding the caret.
    private func buildBlockRow(
        text: String,
        selectedColumns: Range<Int>?,
        insertionColumn: Int?,
        palette: any Palette,
        background: Color?,
        width: Int
    ) -> FieldContent {
        let textForeground = (contentForeground ?? palette.foreground).resolve(with: palette)
        let selection = Self.selectionColors(palette: palette, background: background, ink: textForeground)
        var runs = RunAccumulator(ink: textForeground, field: background)
        var column = 0
        for source in text {
            let char = displayCharacter(source)
            let cells = max(1, char.terminalWidth)
            if column + cells > width { break }
            let isSelected = selectedColumns?.contains(column) ?? false
            runs.append(
                char,
                ink: isSelected ? selection.foreground : textForeground,
                field: isSelected ? selection.background : background,
                reversed: isSelected && selection.isReversed,
                atColumn: column)
            column += cells
        }
        while column < width {
            let isSelected = selectedColumns?.contains(column) ?? false
            runs.append(
                " ",
                ink: isSelected ? selection.foreground : textForeground,
                field: isSelected ? selection.background : background,
                reversed: isSelected && selection.isReversed,
                atColumn: column)
            column += 1
        }
        runs.flush(atColumn: column)
        return FieldContent(
            line: runs.line, caret: nil, claims: runs.claims,
            insertionColumn: insertionColumn, scrollStart: 0)
    }

    // MARK: - Windowed Single-Line Metrics & Walk

    struct WindowMetrics {
        /// `nil` when `text` is pure printable ASCII with identity display (every cell width is 1).
        let widths: [Int]?
        let characterCount: Int
        let clampedPosition: Int?
        let scrollStart: Int
        let windowEnd: Int
    }

    nonisolated private static func isPrintableASCII(_ text: String) -> Bool {
        for byte in text.utf8 where byte < 0x20 || byte > 0x7E {
            return false
        }
        return true
    }

    func scrollWindow(
        text: String, cursorPosition: Int?, width: Int, keptScroll: Int?,
        displayOverride: ((Character) -> Character)?
    ) -> WindowMetrics {
        if displayOverride == nil, isIdentityASCII, Self.isPrintableASCII(text) {
            let characterCount = text.utf8.count
            let clampedPosition = cursorPosition.map { max(0, min($0, characterCount)) }
            let scrollStart = Self.scrollCells(
                cursorCellX: clampedPosition ?? 0, caretCells: 1, width: width,
                textCells: characterCount, keeping: keptScroll)
            return WindowMetrics(
                widths: nil, characterCount: characterCount, clampedPosition: clampedPosition,
                scrollStart: scrollStart, windowEnd: scrollStart + width)
        }
        let displayCharacter = displayOverride ?? self.displayCharacter
        let widths = Self.displayCellWidths(of: text, displayCharacter: displayCharacter)
        let characterCount = widths.count
        let clampedPosition = cursorPosition.map { max(0, min($0, characterCount)) }
        let pos = clampedPosition ?? 0
        let cursorCellX = widths[0..<pos].reduce(0, +)
        let caretCells: Int
        if pos < characterCount {
            let char = text[text.index(text.startIndex, offsetBy: pos)]
            caretCells = char == "\t" ? 1 : widths[pos]
        } else {
            caretCells = 1
        }
        let textCells = cursorCellX + widths[pos...].reduce(0, +)
        let scrollStart = Self.scrollCells(
            cursorCellX: cursorCellX, caretCells: caretCells, width: width, textCells: textCells,
            keeping: keptScroll)
        return WindowMetrics(
            widths: widths, characterCount: characterCount, clampedPosition: clampedPosition,
            scrollStart: scrollStart, windowEnd: scrollStart + width)
    }

    @inline(__always)
    func walkWindowedCharacters(
        text: String,
        metrics: WindowMetrics,
        selectionRange: Range<Int>?,
        displayCharacter: (Character) -> Character,
        currentCellX: () -> Int,
        emitCaret: (Int, Character, Bool) -> Void,
        emitChar: (Character, Int, Bool) -> Void
    ) {
        if let widths = metrics.widths {
            let stopAfter = metrics.clampedPosition ?? -1
            for (index, source) in text.enumerated() {
                if currentCellX() >= metrics.windowEnd && index > stopAfter { break }
                let isSelected = selectionRange.map { index >= $0.lowerBound && index < $0.upperBound } ?? false
                let char = displayCharacter(source)
                if index == metrics.clampedPosition {
                    emitCaret(widths[index], char, isSelected)
                    continue
                }
                emitChar(char, widths[index], isSelected)
            }
            return
        }
        let startIndex = min(metrics.scrollStart, metrics.characterCount)
        let endIndex = min(metrics.windowEnd, metrics.characterCount)
        var utf8Index = text.utf8.index(text.utf8.startIndex, offsetBy: startIndex)
        for index in startIndex..<endIndex {
            let byte = text.utf8[utf8Index]
            text.utf8.formIndex(after: &utf8Index)
            let char = Character(UnicodeScalar(byte))
            let isSelected = selectionRange.map { index >= $0.lowerBound && index < $0.upperBound } ?? false
            if index == metrics.clampedPosition {
                emitCaret(1, char, isSelected)
                continue
            }
            emitChar(char, 1, isSelected)
        }
    }
}
