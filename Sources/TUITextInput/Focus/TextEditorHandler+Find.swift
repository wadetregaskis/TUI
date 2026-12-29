//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+Find.swift
//
//  The editor's side of its find bar (decisions B81): a match selected, as
//  the app's selection is, and matches replaced as the editor's own edit.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension TextEditorHandler {
    // TEXTIN-3.
    /// Selects the characters `range`, as character offsets, as a selection
    /// the app writes is taken (``adoptSelectionFromApp()``), and hands it to
    /// the app's selection binding, whichever kind it is: what the find bar
    /// shows a match by. The bar used to swap the editor's selection channel
    /// for its own, which an attributed editor's binding lives outside of,
    /// and so cut it off from the moment the bar came up.
    @MainActor
    func select(characters range: Range<Int>) {
        let layout = layout()
        select(layout.position(ofCharacter: range.lowerBound)..<layout.position(ofCharacter: range.upperBound), in: layout)
    }

    /// Selects the bytes `range`, as UTF-8 offsets, as ``select(characters:)``
    /// selects characters: a find bar's match in a ``TextBuffer``, whose
    /// layout counts no characters.
    @MainActor
    func select(utf8 range: Range<Int>) {
        let layout = layout()
        let positions = layout.positions(ofUTF8: [range.lowerBound, range.upperBound])
        select(positions[0]..<positions[1], in: layout)
    }

    /// Selects `span` of `layout`'s lines, and hands it to the app.
    @MainActor
    private func select(_ span: Range<TextEditorPosition>, in layout: EditorLayout) {
        let caret = span.upperBound
        selectionAnchor = span.isEmpty ? nil : span.lowerBound
        (cursorLine, cursorColumn) = (caret.line, caret.column)
        block = nil
        // The match is shown, wherever the wheel left the text: the bar has
        // the focus, so no key or click of the editor's brings the view back.
        isWheelScrolled = false
        syncDesiredColumn(EditedLines(layout.lines))
        // As the macOS text system leans a selection set from outside it.
        caretLean = .upstream
        publishSelection()
    }

    // TEXTIN-5.
    /// Replaces each of `matches`, UTF-8 offsets into the text in order and
    /// apart, with `replacement`, as one edit: Replace All's, or Replace's of
    /// one match. Each is a replacement of its own (``writeReplacing(_:beforeWriting:)``),
    /// so an attributed editor gives each the attributes of the match it
    /// replaces rather than everything from the first match to the last one
    /// set, and the edit costs the lines it touches, not the
    /// document laid out again. A selection is dropped and the caret kept
    /// where it can be when the binding accepts the write; on a refused write
    /// the original selection and caret are restored before publishing.
    ///
    /// - Returns: Whether the binding accepted the replacement.
    @MainActor
    @discardableResult
    func replace(_ matches: [Range<Int>], with replacement: String) -> Bool {
        guard !matches.isEmpty else { return false }
        defer { publishSelection() }
        // LIFO `defer` order restores cursor/selection before publishing.
        let saved = watchForRefusedWrite()
        defer { restoreCaretIfRefused(saved) }
        let lines = writeReplacing(matches, with: replacement) { count, length in
            selectionAnchor = nil
            block = nil
            cursorLine = min(cursorLine, count - 1)
            cursorColumn = min(cursorColumn, length(cursorLine))
        }
        if !refusedWrite { syncDesiredColumn(lines) }
        return !refusedWrite
    }

    /// The replacements of `matches`, UTF-8 offsets into the text in order and
    /// apart, with `replacement`, by their lines and columns, the last first.
    func replacements(of matches: [Range<Int>], with replacement: String) -> [TextEditorReplacement] {
        let positions = layout().positions(ofUTF8: matches.flatMap { [$0.lowerBound, $0.upperBound] })
        let inserted = replacement.split(omittingEmptySubsequences: false) {
            $0 == "\n" || $0 == "\r\n" || $0 == "\r"
        }.map { TextCharacters($0) }
        return stride(from: matches.count - 1, through: 0, by: -1).map { index in
            TextEditorReplacement(from: positions[index * 2], to: positions[index * 2 + 1], with: inserted)
        }
    }
}
