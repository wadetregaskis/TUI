//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldHandler+Vertical.swift
//
//  The keys of a vertical text field — `TextField(…, axis: .vertical)` —
//  where they differ from a field on one line: moving by a row, the newline
//  keys, and the commands about the line the caret is on.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// A vertical field is a text field that wraps, and keeps a text field's keys:
// SwiftUI's is the same AppKit field editor as a field on one line, measured on
// macOS 15.8 — Return and Shift-Return submit, and the Emacs chords follow
// the text field's table. So it is built on this handler, with its character
// offsets, rather than on the editor's lines and columns. What changes is what
// a field on one line has no use for:
//
// | Key | Action in a vertical field |
// |-----|----------------------------|
// | Up / Down, Ctrl-P / Ctrl-N | Move a row, keeping the column; from the first row Up goes to the start, from the last Down to the end |
// | Shift+Up / Shift+Down | Extend the selection a row |
// | Option+Return | Insert a newline (macOS's `insertNewlineIgnoringFieldEditor:`) |
// | Ctrl-J | Insert a newline (LF, which every terminal sends for it; Return sends CR) |
// | Ctrl-O | Insert a newline in front of the caret (Cocoa's open line) |
// | Ctrl-A / Ctrl-E | The start / end of the caret's line |
// | Ctrl-K | Kill to the end of the line, or the newline at its end |
// | A paste | Its line breaks break rows (a field on one line keeps them too, drawn as marks) |
//
// Option+Return needs a terminal that sends Option as Meta (ESC before the
// key); without it the terminal sends a plain Return, which submits. Ctrl-O
// and Ctrl-J arrive on every terminal. macOS's Ctrl-Return, which inserts a line
// separator, arrives as a plain Return from every terminal that does not
// speak an extended keyboard protocol, so it submits.

extension TextFieldHandler {
    /// Whether the field is vertical: its text wraps over rows.
    var isVertical: Bool { wrapWidth != nil }

    /// What a vertical field draws for `character`: a tab as one space, since a
    /// raw tab would move the terminal's cursor to its next tab stop, and any
    /// other control character, or a character with no width of its own, as a
    /// replacement character `\u{FFFD}` (``displayCharacter(_:)``).
    nonisolated static func verticalDisplayCharacter(_ character: Character) -> Character {
        displayCharacter(character)
    }

    // EDMEM-2: the property lookup was the hottest leaf.
    /// `displayCharacter(_:)` of the character `byte` is, an ASCII one,
    /// told from the byte: a tab a space, a C0 control or DEL (the ASCII
    /// characters whose category is `control`) `\u{FFFD}`. An editor's row of
    /// ASCII is drawn through this, without a property lookup a character,
    /// which was the hottest leaf of drawing one.
    nonisolated static func displayCharacter(ascii byte: UInt8) -> Character {
        if byte == 0x09 { return " " }
        if byte < 0x20 || byte == 0x7F { return "\u{FFFD}" }
        return TextCharacters.character(ascii: byte)
    }

    /// The cells a vertical field gives `character`, at least one.
    nonisolated static func verticalCellWidth(_ character: Character) -> Int {
        max(1, verticalDisplayCharacter(character).terminalWidth)
    }

    /// The field's text laid out in rows at its wrap width, from the live text,
    /// or `nil` for a field on one line.
    ///
    /// Cached by `(text bytes, wrapWidth, isSecure)` so consecutive queries and
    /// renders on unchanged text reuse one layout while any edit misses cleanly.
    func softWrapLayout() -> SoftWrapLayout? {
        guard let wrapWidth else { return nil }
        let current = text.wrappedValue
        if let cached = cachedVerticalWrap,
           cached.width == wrapWidth, cached.isSecure == isSecure, TextEdit.sameBytes(cached.text, current)
        {
            return cached.layout
        }
        let layout = SoftWrapLayout(verticalField: layoutCharacters, width: wrapWidth)
        cachedVerticalWrap = (current, wrapWidth, isSecure, layout)
        return layout
    }

    /// Reuses ``cachedVerticalWrap`` for an unredacted, non-prompt vertical
    /// render when `current` and `width` match.
    func verticalLayout(forPlainText current: String, characters: TextCharacters, width: Int) -> SoftWrapLayout {
        if let cached = cachedVerticalWrap,
           cached.width == width, !cached.isSecure, TextEdit.sameBytes(cached.text, current)
        {
            return cached.layout
        }
        let layout = SoftWrapLayout(verticalField: characters, width: width)
        cachedVerticalWrap = (current, width, false, layout)
        return layout
    }

    /// The characters the field lays out: its text, or, while it hides it
    /// (``isSecure``), a glyph a character with its line breaks kept, so the
    /// rows the keys move by break where the drawn mask does
    /// (``redactedDisplay(_:keepingLineBreaks:)``), not where a hidden word does.
    private var layoutCharacters: TextCharacters {
        guard isSecure else { return TextCharacters(text.wrappedValue) }
        return TextCharacters(text.wrappedValue.lazy.map { $0.isNewline ? $0 : TerminalSymbols.maskBullet })
    }

    // Decisions B62.
    /// Scrolls a vertical field showing `rowCount` rows by `delta` of them,
    /// down for a positive one; the caret stays where it is, and the field
    /// stops following it (``isWheelScrolled``), as a Mac text view does
    /// under the wheel.
    ///
    /// - Returns: Whether the rows moved. A tick that cannot — the field at
    ///   its end already, or showing all its text — goes on to a scroll view
    ///   around it.
    func scrollByWheel(_ delta: Int, rowCount: Int) -> Bool {
        guard let layout = softWrapLayout() else { return false }
        let moved = max(0, min(scrollRow + delta, layout.rows.count - rowCount))
        guard moved != scrollRow else { return false }
        scrollRow = moved
        isWheelScrolled = true
        return true
    }

    /// Whether the caret is on the field's last row — always, on one line.
    var isCaretOnLastRow: Bool {
        guard let layout = softWrapLayout() else { return true }
        return layout.row(of: cursorPosition, affinity: caretAffinity) == layout.rows.count - 1
    }

    /// The affinity the caret's row is read by: the field's — under
    /// `.automatic`, the caret's own lean (``caretLean``) — except for a
    /// selection's head the pointer put on a wrapped row's first character or
    /// its end (``rowEdgeHead``), which is read on that row.
    var caretAffinity: TextSelectionAffinity {
        if rowEdgeHead == cursorPosition { return rowEdgeHeadAffinity }
        return selectionAffinity == .automatic ? caretLean : selectionAffinity
    }

    /// Leans the caret as the key that just ran leaves it (``caretLean``,
    /// ``CaretLean``).
    func noteCaretLean(after event: KeyEvent, from before: (text: String, caret: Int)) {
        caretLean = CaretLean.after(
            event, edited: text.wrappedValue != before.text, moved: cursorPosition != before.caret,
            current: caretLean)
    }

    /// Ends ``rowEdgeHead``'s reading once a key has moved the head off
    /// the row edge the pointer put it on, or left it the end of no
    /// selection — Backspace deleting a backward selection leaves the caret
    /// on its head: an offset the keys come back to is read by the caret
    /// rule, and so is a plain caret, by the field's affinity like every
    /// other.
    func forgetMovedRowEdgeHead() {
        if rowEdgeHead != cursorPosition || !hasSelection { rowEdgeHead = nil }
    }

    /// Moves a selection's head — a drag's, a Shift-click's end — to
    /// `offset`, which the pointer found on `row`, and reads it on that row.
    /// Under `.upstream` that can be a wrapped row's first character, which
    /// the caret rule reads on the row before, and under any other its end,
    /// which it reads on the row after: the head is kept as ``rowEdgeHead``
    /// while it stays there.
    func placeSelectionHead(at offset: Int, onRow row: Int) {
        cursorPosition = offset
        rowEdgeHead = nil
        guard let layout = softWrapLayout(), layout.row(of: offset, affinity: selectionAffinity) != row,
            let affinity = layout.edgeAffinity(of: offset, onRow: row)
        else { return }
        (rowEdgeHead, rowEdgeHeadAffinity) = (offset, affinity)
    }

    /// `text` with every line break — CRLF, a lone CR or LF — as one newline.
    nonisolated static func normalizingLineBreaks(_ text: String) -> String {
        var normalized = ""
        normalized.reserveCapacity(text.count)
        for character in text {
            normalized.append(character == "\r\n" || character == "\r" ? "\n" : character)
        }
        return normalized
    }

    // MARK: - Keys

    /// A vertical field's own keys, or `nil` for a key it handles as a field
    /// on one line does.
    @MainActor
    func handleVerticalKeyEvent(_ event: KeyEvent) -> Bool? {
        guard isVertical else { return nil }
        switch event.key {
        case .up:
            guard let layout = softWrapLayout() else { return nil }
            moveRow(by: -1, extending: event.shift, in: layout)
        case .down:
            guard let layout = softWrapLayout() else { return nil }
            moveRow(by: 1, extending: event.shift, in: layout)
        // Ctrl-Return as itself, which only the kitty keyboard protocol
        // delivers, and only once the app's keys and a context menu have
        // passed it by: a line separator, as the macOS text system's
        // `insertLineBreak:` puts in. It breaks the row as a newline does.
        case .enter where event.ctrl:
            insertCharacter("\u{2028}")
        case .enter where event.alt:
            insertCharacter("\n")
        // Ctrl-J, the newline the terminal sends LF for on every host:
        // Return is CR, so the two are told apart in raw mode, and this is
        // the newline key that needs no Option sent as Meta. A field on one
        // line lets it fall through, and nothing taking it, it acts as Return.
        case .character("j") where event.ctrl && !event.alt && !event.shift:
            insertCharacter("\n")
        default:
            return nil
        }
        return true
    }

    /// A vertical field's own reading of a command about lines, or `nil` where
    /// the field is on one line or the command is not one: Ctrl-A, Ctrl-E and
    /// Ctrl-K on the caret's line, Ctrl-P and Ctrl-N a row up and down, and
    /// Ctrl-O opening a line. Paging down stays the page's.
    @MainActor
    func performOnLines(_ command: TextEditingCommand) -> Bool? {
        guard isVertical else { return nil }
        switch command {
        case .moveToStartOfLine: moveToParagraphStart()
        case .moveToEndOfLine: moveToParagraphEnd()
        case .killToEndOfLine: killToEnd(at: lineKillEnd())
        case .moveToPreviousLine:
            guard let layout = softWrapLayout() else { return nil }
            moveRow(by: -1, extending: false, in: layout)
        case .moveToNextLine:
            guard let layout = softWrapLayout() else { return nil }
            moveRow(by: 1, extending: false, in: layout)
        case .openLine: openLine()
        default: return nil
        }
        return true
    }

    /// Moves the caret `delta` rows, to the column the caret was at — or, in a
    /// run of Up and Down presses, the one the run started from. Past the
    /// first row the caret goes to the start of the text, and past the last
    /// to its end, as macOS's does.
    func moveRow(by delta: Int, extending: Bool, in layout: SoftWrapLayout) {
        if extending { startOrExtendSelection() } else { clearSelection() }
        let row = layout.row(of: cursorPosition, affinity: caretAffinity)
        let column =
            verticalAnchor.flatMap { $0.caret == cursorPosition ? $0.column : nil }
            ?? layout.column(of: cursorPosition, inRow: row)
        let target = row + delta
        if target < 0 {
            cursorPosition = 0
        } else if target >= layout.rows.count {
            cursorPosition = layout.characterCount
        } else {
            cursorPosition = layout.offset(inRow: target, atColumn: column, affinity: selectionAffinity)
            if delta > 0, target > row, layout.rows[target].start == cursorPosition {
                caretLean = .downstream
            }
        }
        verticalAnchor = (column, cursorPosition)
    }

    /// Ctrl-O: inserts a newline and leaves the caret in front of it, opening
    /// the rest of the line onto a new one below.
    @MainActor
    func openLine() {
        guard textContentType?.isAllowed("\n") ?? true else {
            bell?.ring()
            return
        }
        // Where the newline goes: the caret, or the start of the selection it
        // replaces.
        let start =
            block.flatMap { active in !active.columns.isEmpty ? blockSpans(active).first?.lowerBound : nil }
            ?? selectionRange?.lowerBound ?? cursorPosition
        insertCharacter("\n")
        cursorPosition = start
    }

    // MARK: - Lines

    /// The offset where the caret's line starts: just after the newline before
    /// the caret, or the start of the text.
    private func lineStart() -> Int {
        let characters = TextCharacters(text.wrappedValue)
        var offset = min(cursorPosition, characters.count)
        while offset > 0, !characters[offset - 1].isNewline { offset -= 1 }
        return offset
    }

    /// The offset where the caret's line ends: at the newline after the caret,
    /// or the end of the text.
    private func lineEnd() -> Int {
        let characters = TextCharacters(text.wrappedValue)
        var offset = min(cursorPosition, characters.count)
        while offset < characters.count, !characters[offset].isNewline { offset += 1 }
        return offset
    }

    /// Ctrl-A in a vertical field: the start of the caret's line.
    func moveToParagraphStart() {
        clearSelection()
        cursorPosition = lineStart()
    }

    /// Ctrl-E in a vertical field: the end of the caret's line.
    func moveToParagraphEnd() {
        clearSelection()
        cursorPosition = lineEnd()
    }

    /// Where Ctrl-U stops: the start of the caret's line in a vertical field,
    /// and the start of the text in a field on one line, whose whole text is
    /// its line even where the app bound one with a line break in it.
    func lineKillStart() -> Int {
        isVertical ? lineStart() : 0
    }

    /// Where Ctrl-K stops: the end of the caret's line, or, with the caret
    /// already there, just past the newline that ends it.
    func lineKillEnd() -> Int {
        let end = lineEnd()
        return end == cursorPosition && end < text.wrappedValue.count ? end + 1 : end
    }
}
