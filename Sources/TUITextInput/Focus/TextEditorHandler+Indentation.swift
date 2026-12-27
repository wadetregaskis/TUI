//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+Indentation.swift
//
//  A code editor's indenting, where an app asks for it
//  (`View/textEditorIndentation(_:)`): Tab and Shift-Tab indent and outdent
//  the lines the caret or the selection touches, and Return carries the
//  line's indentation to the next.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension TextEditorHandler {
    /// Indents or outdents on Tab or Shift-Tab, where the editor indents
    /// (``indentUnit``). Returns whether it took the key: not without an
    /// indent, nor with a modifier but Shift (Option-Tab types a tab, and
    /// Ctrl-Tab moves the focus).
    func handleIndentationKey(_ event: KeyEvent) -> Bool {
        guard let indentUnit, case .tab = event.key, !event.ctrl, !event.alt, !event.command else { return false }
        block = nil
        let lines = readLines()
        let span = selectionRange
        let first = span?.start.line ?? cursorLine
        var last = span?.end.line ?? cursorLine
        // A selection ending at a line's start doesn't take that line in.
        if let span, span.end.line > span.start.line, span.end.column == 0 { last -= 1 }
        let unit = TextCharacters(indentUnit)
        var change: [Int: Int] = [:]
        var replacements: [TextEditorReplacement] = []
        // Descending line order so EditedLines and AttributedTextSource take
        // their O(n) single-pass path (`TextEditorReplacement.areDescending`).
        for line in stride(from: last, through: first, by: -1) {
            if event.shift {
                let width = outdentWidth(of: lines[line], unit: unit)
                guard width > 0 else { continue }
                change[line] = -width
                replacements.append(TextEditorReplacement(
                    from: TextEditorPosition(line: line, column: 0), to: TextEditorPosition(line: line, column: width)))
            } else {
                // A blank line among several is left as it is, as code editors leave them.
                guard !(lines[line].isEmpty && first < last) else { continue }
                change[line] = unit.count
                let start = TextEditorPosition(line: line, column: 0)
                replacements.append(TextEditorReplacement(from: start, to: start, with: [unit]))
            }
        }
        guard !replacements.isEmpty else {
            // Nothing to outdent: refused, as a key a field turns away is.
            bell?.ring()
            return true
        }
        func moved(_ position: TextEditorPosition) -> TextEditorPosition {
            guard let by = change[position.line] else { return position }
            return TextEditorPosition(line: position.line, column: max(0, position.column + by))
        }
        selectionAnchor = selectionAnchor.map(moved)
        cursor = moved(cursor)
        writeReplacing(replacements)
        syncDesiredColumn()
        return true
    }

    /// How much indentation Shift-Tab takes from the start of `line`: one
    /// `unit`, where it starts with one; else a tab; else as many spaces as
    /// there are, up to the unit's width (a tab's, for a tab).
    private func outdentWidth(of line: TextCharacters, unit: TextCharacters) -> Int {
        if line.count >= unit.count, line.characters(in: 0..<unit.count) == unit { return unit.count }
        guard !line.isEmpty else { return 0 }
        if line[0] == "\t" { return 1 }
        let width = unit.string == "\t" ? tabWidth.advance(from: 0) : unit.count
        var spaces = 0
        while spaces < min(width, line.count), line[spaces] == " " { spaces += 1 }
        return spaces
    }

    /// The indentation a new line takes where Return breaks `line` at
    /// `column`: the line's leading tabs and spaces, up to the caret. Empty
    /// where the editor doesn't indent.
    func carriedIndentation(of line: TextCharacters, breakingAt column: Int) -> TextCharacters {
        guard indentUnit != nil else { return TextCharacters() }
        var end = 0
        while end < min(column, line.count), line[end] == " " || line[end] == "\t" { end += 1 }
        return line.characters(in: 0..<end)
    }
}

/// An editor that indents keeps Tab and Shift-Tab, so the status bar names F7
/// as the way to the next control.
extension TextEditorHandler: TabClaimingFocusHandler {
    var takesTab: Bool { indentUnit != nil }
}
