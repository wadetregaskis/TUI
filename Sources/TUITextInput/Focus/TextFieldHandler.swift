//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldHandler.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

// Shortcuts take every chord: the owner, 2026-10-29, no exceptions.
// Option+Left / Alt+b as one binding: commits `e9fc5b38` and `ac33ebbd`,
// both 2026-05-26.
/// A focus handler for text field components.
///
/// `TextFieldHandler` manages text editing state and keyboard input for
/// `TextField`. It handles:
/// - Character insertion at cursor position
/// - Backspace/delete for removing characters
/// - Cursor navigation (left/right/home/end, and by word with Option/Alt)
/// - Text selection with Shift+Arrow keys
/// - Copy/Cut/Paste via system clipboard
/// - Submit action on Enter
///
/// ## Usage
///
/// ```swift
/// // In TextField's renderToBuffer:
/// let handler = TextFieldHandler(
///     focusID: focusID,
///     text: textBinding,
///     canBeFocused: !isDisabled
/// )
/// handler.onSubmit = submitAction
/// focusManager.register(handler, inSection: sectionID)
/// ```
///
/// ## Keyboard Controls
///
/// | Key | Action |
/// |-----|--------|
/// | Any printable | Insert character at cursor (replaces selection) |
/// | Backspace | Delete selection or character before cursor |
/// | Delete | Delete selection or character at cursor |
/// | Option+Backspace | Delete selection or back to the previous word boundary |
/// | Option+Delete | Delete selection or forward to the next word boundary |
/// | Left | Move cursor left (clears selection) |
/// | Right | Move cursor right (clears selection) |
/// | Option+Left / Alt+b | Move to the previous word boundary (clears selection) |
/// | Option+Right / Alt+f | Move to the next word boundary (clears selection) |
/// | Home / Up | Move cursor to start (clears selection) |
/// | End / Down | Move cursor to end (clears selection) |
/// | Shift+Left | Extend selection left |
/// | Shift+Right | Extend selection right |
/// | Shift+Option+Left / Shift+Alt+b | Extend selection to the previous word boundary |
/// | Shift+Option+Right / Shift+Alt+f | Extend selection to the next word boundary |
/// | Shift+Up | Select to start of text |
/// | Shift+Down | Select to end of text |
/// | Shift+Home | Select to start of text |
/// | Shift+End | Select to end of text |
/// | Ctrl+A | Start of line (clears selection) |
/// | Ctrl+E | End of line (clears selection) |
/// | Ctrl+B / Ctrl+F | Back / forward a character, as Left / Right |
/// | Ctrl+D | Delete forward, as Delete (a selection goes with it) |
/// | Ctrl+K | Kill from the caret to the end (clears selection) |
/// | Ctrl+Y | Yank the last kill at the caret (replaces selection) |
/// | Ctrl+T | Transpose the characters around the caret (clears selection) |
/// | Ctrl+U | Erase the field — ALL of it, not just back to the caret |
/// | Option+Ctrl+A | Select all text |
/// | Ctrl+C | Copy selection to clipboard; with nothing selected the key passes on |
/// | Ctrl+X | Cut selection to clipboard; with nothing selected the key passes on |
/// | Ctrl+V | Paste from clipboard |
/// | Ctrl+Z | Undo last change (see ``TextUndoHistory``: one step per edit, a run of typing being one; the app's write to the text folded into the typing it rewrote, a step of the app's own, or a barrier undo stops at) |
/// | Enter | Trigger the submit action — with no `onSubmit` the field declines Return, so a dialog's default button fires |
///
/// Ctrl+A, E, B, F, D, K, Y and T, Option+Ctrl+A and Alt+b / Alt+f come from
/// ``TextEditingCommand``, the table ``TextEditorHandler`` reads too, so the
/// same chord names the same command in both. What the command does can
/// differ, because a field is one line with a keyboard selection:
///
/// - Ctrl+V is paste here, and the editor's page down. Ctrl+O, Ctrl+P and
///   Ctrl+N are the editor's open-a-line, previous line and next line; a
///   field declines them and they propagate.
/// - Ctrl+D deletes the selection in both, as Delete does. A field's Ctrl+Y
///   replaces it, as a paste does, where the editor drops its selection before
///   the other Emacs chords and acts at the caret. Ctrl+K and Ctrl+T drop it
///   in both.
/// - A field reads Option before Control, so Option+Ctrl+B and F move by a
///   word here, and by a character in the editor.
/// - Each field keeps its own kill, apart from the editor's and from the
///   clipboard. A ``SecureField`` keeps no kill, and its word motions go one
///   character (see ``isSecure``).
///
/// An app's keyboard shortcut on the same chord takes every one of these from
/// the field, with no exceptions; Home, End, Left, Right,
/// Delete and Option+Left / Right do the same things, and a kill, yank or
/// transpose can be done by selecting and typing. See
/// ``TextEditingCommand/givesWayToKeyboardShortcuts``.
///
/// Option+Left and Alt+b are one binding, not two — likewise Option+Right and
/// Alt+f: macOS Terminal sends the readline escapes `ESC b` / `ESC f` when
/// Option is held with an arrow, in addition to the modified-arrow CSI
/// sequences, so both spellings have to mean the same thing. And a field
/// carrying `textInputSuggestions` takes Down at the caret to open its pop-up,
/// then the arrows — and, once a row is highlighted, the paging and jump keys
/// too — plus Enter and Escape to drive it, before any row above applies; that
/// half of the map is documented on the modifier.
///
/// A vertical field (`TextField(…, axis: .vertical)`) changes a few rows: Up
/// and Down move by a row, Option+Return and Ctrl+O insert a newline, the
/// line commands work on the line the caret is on, and a pasted line break
/// breaks a row (every field keeps one). See `TextFieldHandler+Vertical.swift`.
final class TextFieldHandler: PersistedFocusable {
    /// The unique identifier for this focusable element.
    var focusID: String

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    func repoint(focusID: String) { self.focusID = focusID }

    /// The binding to the text content.
    var text: Binding<String>

    /// Whether this element can currently receive focus.
    var canBeFocused: Bool

    /// Whether the focus manager leaves the field alone when it chooses the
    /// focus by itself: a `.searchable`'s field (``AutomaticFocusDeclining``).
    var declinesAutomaticFocus = false

    // The owner, 2026-11-10: hidden text "should not reveal its contents in
    // any way".
    /// Whether the field masks its contents, i.e. is a ``SecureField``.
    ///
    /// `SecureField` reuses this handler because the key handling really is
    /// identical — except here. SwiftUI's `SecureField` documents that it
    /// "prevents anyone from cutting or copying the field's contents", which
    /// is also what AppKit's `NSSecureTextField` does, so ``copySelection()``
    /// and ``cutSelection()`` refuse while this is set. Masking alone does
    /// not do it: the bullets are drawn at render time and the handler holds
    /// the real string, so a copy would have put the password on the system
    /// pasteboard. Pasting IN stays allowed — the promise is one-directional.
    ///
    /// It changes two more things, both as `NSSecureTextField` does them
    /// (measured on macOS 15.8, through a window's key path): Ctrl-K deletes
    /// without keeping the kill, so there is nothing for Ctrl-Y to yank; and
    /// every word motion and word deletion goes one character (see
    /// ``wordBoundary(forward:)``), so none shows where the hidden text's words
    /// break. Synced by the field's render pass.
    ///
    /// A ``TextField`` whose text is redacted — `.redacted(reason:)`, or
    /// `.privacySensitive()` under `.privacy` — sets it too, and is masked as
    /// a secure field is (``redactedDisplay(_:keepingLineBreaks:)``): hidden
    /// text reveals nothing of its contents, and a secure field is the
    /// control that already hides it.
    var isSecure: Bool = false

    /// Where this field's focus-log lines go (``logFocus(_:)``): `nil`, the
    /// focus log, written only under `TUI_DEBUG_FOCUS=1`; a path, that file,
    /// always, so a test can read what the field logs.
    var focusLogDestination: String?

    /// The clipboard this field reads and writes: the one in the environment
    /// the field was created in — the running app's ``ClipboardWriter`` — and
    /// kept from then on. Injectable so a test can see what would have been
    /// copied without a real pasteboard — see ``ClipboardAccess`` for why that
    /// is not a convenience.
    var clipboard: ClipboardAccess

    /// The bell this field rings for a character its ``textContentType``
    /// turns away, typed or pasted: its environment's when it was created
    /// (the running app's), so a refusal is never silent; `nil` for a handler
    /// made with none.
    var bell: TerminalBell?

    /// The cursor position (character index where next input will be inserted).
    var cursorPosition: Int

    /// The selection anchor position (where selection started).
    /// When nil, there is no active selection.
    /// When set, the selection spans from `selectionAnchor` to `cursorPosition`.
    var selectionAnchor: Int?

    /// Where the last plain press landed as a selection's end, for the drag
    /// that may follow it to anchor at — a vertical field's wrapped row's
    /// first character included, which the caret the press placed cannot be
    /// on under `.upstream`. `nil` anchors a drag at the caret.
    var pressAnchor: Int?

    /// The run a double- or triple-click selected, and what it is a run of,
    /// for a drag after it to extend by (``extendRun(to:)``); `nil` after any
    /// other press.
    var multiClickRun: (granularity: TextSelectionGranularity, range: Range<Int>)?

    /// A selection's head that a drag or a Shift-click put on a vertical
    /// field's wrapped row's first character under `.upstream`, or on its end
    /// (after its last character) under any other affinity, while the head is
    /// still there; `nil` otherwise. The caret rule reads that offset on the
    /// row before, or after, but the head is on the row the pointer put it on,
    /// and is read there, by ``rowEdgeHeadAffinity`` (``caretAffinity``): read
    /// on the row before, it scrolled a `lineLimit` field up a row under the
    /// pointer, and Shift+Down from it stayed on its own row.
    var rowEdgeHead: Int?

    /// The affinity ``rowEdgeHead`` is read by: `.downstream` at a row's
    /// start, `.upstream` at its end.
    var rowEdgeHeadAffinity = TextSelectionAffinity.downstream

    /// The app's selection binding — `TextField(…selection:)`,
    /// `TextEditor(text:selection:)` — or `nil` for none. See
    /// ``_TextSelectionChannel``.
    var selectionChannel: _TextSelectionChannel?

    /// The affinity reported with each selection written to the app.
    var selectionAffinity: TextSelectionAffinity = .automatic

    /// Which row the caret leans to where its offset is both the end of a
    /// wrapped row and the start of the next, under `.automatic`, as the macOS
    /// text system keeps it per caret (``CaretLean``): upstream after an edit,
    /// Ctrl-E or a selection the app writes; downstream after an arrow key,
    /// Ctrl-A or a click. A field whose affinity is `.upstream` or
    /// `.downstream` draws every caret by that.
    var caretLean: TextSelectionAffinity = .downstream

    /// The selection last exchanged with the app, as character offsets, so
    /// each side writes only a change.
    var exchangedSelection: Range<Int>?

    /// The text the caret and the selection are places in: the one the field
    /// last wrote, or carried them into. A bound text that is not this one is
    /// an edit of the app's, which they are carried through
    /// (``followAppEdit()``).
    var selectionText: String

    /// The cells a vertical field's text wraps in, or `nil` for a field on
    /// one line. Synced by the field's render pass; the vertical field's keys
    /// lay the text out at it (``softWrapLayout()``).
    var wrapWidth: Int?

    /// The column Up and Down keep to in a vertical field, and the caret
    /// offset it was taken at: a run of Up and Down presses goes back to the
    /// column it started from through rows too short to hold it. Any other
    /// move of the caret leaves the offset behind, and the column with it.
    var verticalAnchor: (column: Int, caret: Int)?

    /// The first row a vertical field shows, advanced by its render pass to
    /// keep the caret in view.
    var scrollRow = 0
    /// Whether the wheel has scrolled a vertical field since the caret last
    /// moved: it then shows the rows the wheel left it at rather than the
    /// caret's, until a key or a click (``scrollByWheel(_:rowCount:)``).
    var isWheelScrolled = false

    /// Callback triggered when the user presses Enter.
    var onSubmit: (() -> Void)?

    /// What Enter does first, whether or not there is an ``onSubmit``: a
    /// value field's commit of its draft (``TextField/returnCommitAction``).
    var onReturnCommit: (() -> Void)?

    /// The last text Ctrl-K killed, for Ctrl-Y to yank back: a single-slot
    /// kill ring, as ``TextEditorHandler`` keeps. It belongs to this field
    /// alone and is never the clipboard. A ``SecureField`` keeps nothing here
    /// (see ``isSecure``).
    var killRing = ""

    /// Where the field last drew its insertion point, in its own region's
    /// cells: set by each render pass (see
    /// ``TextInputFocusHandler/insertionPoint``).
    var insertionPoint: CellPoint?

    /// The horizontal scroll offset, in cells, that was drawn on the field's
    /// last render pass. Used by ``characterIndex`` to map click coordinates to
    /// characters according to what the user actually saw on screen, before
    /// the press focuses the field.
    var drawnScrollCells: Int?

    /// The text content type used for input character filtering.
    ///
    /// When set, both typed characters and pasted text are filtered against
    /// the allowed character set of the content type. Synced from the
    /// environment during each render pass.
    var textContentType: TextContentType?

    /// The text and cursor position before each edit, for Ctrl-Z.
    private var undoHistory = TextUndoHistory<String, Int>()

    /// The caret as a byte of the text, as the undo history keeps it, so it
    /// moves with an app's edit the history keeps its steps through
    /// (`Transaction.preservesTextUndo`).
    private var caretByte: Int {
        Self.utf8Offset(ofCharacter: cursorPosition, in: text.wrappedValue)
    }

    /// The app's undo manager, which the field's edits are registered with —
    /// set each frame from `\.undoManager`; `nil` outside a running app and in
    /// a ``SecureField``, where Ctrl-Z undoes the field's own history only.
    var undoManager: UndoManager?

    /// Where the field leaves its steps when it goes away, for the next frame
    /// to take out of ``undoManager`` — set each frame with it.
    var departedUndoSteps: DepartedUndoSteps?

    // MARK: Input suggestions (``View/textInputSuggestions(_:)``)

    /// What each of the field's current suggestions does when chosen, in menu
    /// order (options only — dividers are not navigable). Synced by the
    /// field's render pass; empty when the field has no suggestions.
    var suggestionChoices: [TextSuggestionChoice] = []

    /// The highlighted suggestion, and every gesture that moves it — shared
    /// with the `Picker` drop-down and the pop-up `Menu`, so all three answer
    /// the same key with the same movement. See ``MenuHighlight/suggestions()``
    /// for why this one clamps and is entered by arrows alone.
    let suggestionHighlighting = MenuHighlight.suggestions()

    /// The highlighted suggestion (an index into ``suggestionChoices``),
    /// or `nil` while the keyboard is editing the field text.
    var suggestionHighlight: Int? {
        get { suggestionHighlighting.ordinal }
        set { suggestionHighlighting.move(to: newValue) }
    }

    /// Whether the suggestions pop-up is showing. Opt-IN: the menu opens
    /// only on an explicit request — the Down key, or a click on the field's
    /// `▾` disclosure — and closes on Escape, a second disclosure click,
    /// accepting a suggestion, or focus loss. Gaining focus does NOT open
    /// it, and typing neither opens nor closes it (the combo-box field is a
    /// text field first).
    var suggestionsOpen = false

    /// Fired with `true` when the field gains focus and `false` when it
    /// loses it — the classic SwiftUI `TextField(_:text:onEditingChanged:)`
    /// signal. `false` is the "editing ended" commit point: a combo box
    /// records its recents there, not just on Enter. Re-synced by the
    /// field's render pass.
    var onEditingChanged: ((Bool) -> Void)?

    /// The suggestions menu's window scroll (see ``DropdownMenu``).
    let suggestionScroll = ScrollAxis()

    /// How many suggestion rows a Shift-accelerated Up/Down jumps in the open
    /// pop-up. Synced from `environment.shiftStepMultiplier` during the field's
    /// render (default 5), matching the Picker drop-down and radio group; a
    /// plain arrow still moves one. See ``View/shiftStepMultiplier(_:)``.
    var shiftStepMultiplier: Int = 5

    /// Creates a text field handler.
    ///
    /// - Parameters:
    ///   - focusID: The unique focus identifier.
    ///   - text: The binding to the text content.
    ///   - canBeFocused: Whether this element can receive focus. Defaults to `true`.
    ///   - cursorPosition: The initial cursor position. Defaults to end of text.
    ///   - clipboard: What copies and pastes go through. A field passes its
    ///     environment's; the default, for a handler made by hand, is
    ///     ``ClipboardAccess/unavailable``: no clipboard at all.
    ///   - bell: What rings for input the content type turns away. A field
    ///     passes its environment's; `nil` rings nothing.
    init(
        focusID: String,
        text: Binding<String>,
        canBeFocused: Bool = true,
        cursorPosition: Int? = nil,
        clipboard: ClipboardAccess = .unavailable,
        bell: TerminalBell? = nil
    ) {
        self.focusID = focusID
        self.text = text
        self.canBeFocused = canBeFocused
        self.clipboard = clipboard
        self.bell = bell
        self.cursorPosition = cursorPosition ?? text.wrappedValue.count
        self.selectionAnchor = nil
        self.selectionText = text.wrappedValue
    }

    /// A field that goes away takes its steps out of the app's undo manager,
    /// which would otherwise offer undos that change nothing anyone can see —
    /// at the start of the next frame, because a deinitialiser promises no
    /// isolation and the manager is the main actor's (``DepartedUndoSteps``).
    /// A field that leaves the screen has done so already, at the end of the
    /// frame that stopped drawing it (``storageDidDrop()``), and this takes
    /// out nothing more; this is for a handler no view kept.
    deinit {
        if let undoManager { departedUndoSteps?.add(undoHistory.allMarks, from: undoManager) }
    }
}

extension TextFieldHandler: AutomaticFocusDeclining {}

// MARK: - Leaving the screen

extension TextFieldHandler: StateStorageDeparting {
    /// The field is no longer drawn: its steps leave the app's undo manager at
    /// the end of this frame, before the next key, so a row's edit field closed
    /// by Escape leaves the next ⌃Z to undo the app's last step. Left to the
    /// deinitialiser, they stayed until the frame after, which only something
    /// else's change would draw.
    func storageDidDrop() {
        if let undoManager { departedUndoSteps?.add(undoHistory.allMarks, from: undoManager) }
    }
}

// MARK: - Selection

extension TextFieldHandler {
    /// Returns the current selection range, or nil if no selection.
    ///
    /// The range is always normalized (start < end) regardless of
    /// whether the user selected left-to-right or right-to-left.
    var selectionRange: Range<Int>? {
        guard let anchor = selectionAnchor else { return nil }
        guard anchor != cursorPosition else { return nil }  // Empty selection
        let start = min(anchor, cursorPosition)
        let end = max(anchor, cursorPosition)
        return start..<end
    }

    /// Returns true if there is an active text selection.
    var hasSelection: Bool {
        selectionRange != nil
    }

    /// Clears the current selection without moving the cursor.
    func clearSelection() {
        selectionAnchor = nil
    }

    /// Starts or extends a selection from the current cursor position.
    ///
    /// If no selection exists, sets the anchor at `start` — a drag's press
    /// (``pressAnchor``) — or else at the current cursor position. If a
    /// selection exists, the anchor stays where it is.
    func startOrExtendSelection(from start: Int? = nil) {
        if selectionAnchor == nil {
            selectionAnchor = start.map { min(max(0, $0), text.wrappedValue.count) } ?? cursorPosition
        }
    }

    /// Maps a click column — measured from the content area's left edge, 0-based
    /// — to a character index, inverting the horizontal-scroll math in
    /// ``TextFieldContentRenderer`` `buildTextWithCursor`. The scroll offset is
    /// derived from the *current* cursor position, exactly as the renderer
    /// derives it, so a click lands where the user sees the caret land. Columns
    /// left of the text clamp to the start of the visible window; columns past
    /// the end clamp to the text length; and a column past the content area's
    /// RIGHT edge — the closing cap, or a combo box's disclosure — clamps into
    /// its last cell.
    ///
    /// The mapping is in CELLS: `displayWidths` carries each character's
    /// display width (see ``TextFieldContentRenderer/displayCellWidths(of:displayCharacter:)``
    /// — a `SecureField` bullet is one cell however wide the hidden character
    /// is), so a click on either cell of a wide character lands on that
    /// character.
    func characterIndex(forColumn column: Int, contentWidth: Int, displayWidths: [Int]) -> Int {
        let count = displayWidths.count
        let scrollStart: Int
        if let drawn = drawnScrollCells {
            scrollStart = drawn
        } else {
            let clamped = max(0, min(cursorPosition, count))
            let cursorCellX = displayWidths[0..<clamped].reduce(0, +)
            let caretCells: Int
            if clamped < count {
                let str = text.wrappedValue
                if clamped < str.count {
                    let char = str[str.index(str.startIndex, offsetBy: clamped)]
                    caretCells = char == "\t" ? 1 : displayWidths[clamped]
                } else {
                    caretCells = displayWidths[clamped]
                }
            } else {
                caretCells = 1
            }
            scrollStart = TextFieldContentRenderer.scrollCells(
                cursorCellX: cursorCellX, caretCells: caretCells, width: contentWidth)
        }
        // Valid content columns are 0..<contentWidth. A column past the right
        // edge — the closing cap, or a combo box's ▾ — must clamp INTO the
        // window: without this it landed on the first OFF-SCREEN character, and
        // the caret-anchored scroll then shifted the field a column (three with
        // a disclosure) on every cap click, so holding the mouse there walked
        // the text sideways. Mirrors the TextEditor's own placeCursor clamp.
        //
        // In CELLS, so a wide character straddling the right edge still
        // resolves to that character rather than to its left neighbour.
        let targetCell = scrollStart + max(0, min(column, contentWidth - 1))
        var cellX = 0
        for (index, cellWidth) in displayWidths.enumerated() {
            if targetCell < cellX + cellWidth { return index }
            cellX += cellWidth
        }
        return count
    }

    // H-48: a character standing alone with no width. Measured: Terminal
    // compatibility survey, "Zero-width characters a text input holds".
    /// What a text field draws for `character`: a tab as one space (since a
    /// raw tab would move the terminal's cursor to its next tab stop), any
    /// other control character as a replacement character `\u{FFFD}` so escape
    /// injection and raw control characters cannot reach the screen, and a
    /// character that takes no cell of its own as `\u{FFFD}` too.
    ///
    /// That last is a character standing ALONE with no width — a ZWSP pasted
    /// from a web page, a file's BOM, a soft hyphen, a bidi mark, a combining
    /// mark with no base before it. Every text input counts each
    /// character as at least one cell (a caret needs one to sit on, and a
    /// layout walk must advance), so written raw it was counted a cell the
    /// terminal did not give it: on Ghostty 1.4.0 a ZWSP or a BOM advances
    /// nothing, and the row came out a cell short, the editor's scroll bar and
    /// the field's closing cap drawn a column to the left and a caret on it
    /// drawing nothing; Apple Terminal 455.1 advances both one cell, so the
    /// same row was right there by accident (`advance_probe.py`'s
    /// `zerowidth_` rows). The stand-in takes one cell on every host. A mark or joiner merged into the character before it is part of
    /// THAT character, whose width is its base's, so `"e\u{301}"` and a ZWJ
    /// emoji sequence are drawn as they are.
    ///
    /// An ASCII character is told from its byte (``displayCharacter(ascii:)``):
    /// none is zero-width, and the byte path asks no property of it.
    nonisolated static func displayCharacter(_ character: Character) -> Character {
        if let byte = character.asciiValue { return displayCharacter(ascii: byte) }
        if character.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
            return "\u{FFFD}"
        }
        if character.terminalWidth == 0 { return "\u{FFFD}" }
        return character
    }

    // The owner, 2026-11-10: typed text shows no more than its length.
    /// How a text input draws its text while `reasons` hide it, or `nil`
    /// where they hide nothing: every character as ONE cell of the
    /// redaction's glyph, as a ``SecureField`` draws a bullet for each.
    ///
    /// Not ``RedactionReasons/redacting(_:)``, which a `Text` draws through:
    /// that keeps the spaces and gives a wide character two glyphs, so a
    /// skeleton keeps the shape of its sentence. Typed text is the user's,
    /// and its shape is part of what is hidden — where its words break, which
    /// characters are wide — so it shows no more than a secure field's does,
    /// its length. A line break stays one where
    /// `keepingLineBreaks`, for an input of several lines, whose rows are its
    /// layout rather than its words.
    nonisolated static func redactedDisplay(
        _ reasons: RedactionReasons, keepingLineBreaks: Bool = false
    ) -> ((Character) -> Character)? {
        guard reasons.replacesContent else { return nil }
        let glyph = reasons.glyph
        return { character in keepingLineBreaks && character.isNewline ? character : glyph }
    }

    /// Deletes the text in the given range and positions cursor at start.
    ///
    /// Pushes the current state to the undo stack before deleting.
    ///
    /// - Parameter range: The range of characters to delete.
    @MainActor
    func deleteRange(_ range: Range<Int>) {
        pushUndoState()
        deleteRangeWithoutUndo(range)
    }

    /// Deletes the text in the given range without pushing to undo stack.
    ///
    /// Used internally when undo state has already been pushed.
    ///
    /// - Parameter range: The range of characters to delete.
    func deleteRangeWithoutUndo(_ range: Range<Int>) {
        var current = text.wrappedValue
        let startIndex = current.index(current.startIndex, offsetBy: range.lowerBound)
        let endIndex = current.index(current.startIndex, offsetBy: range.upperBound)
        current.removeSubrange(startIndex..<endIndex)
        if write(current) { cursorPosition = range.lowerBound }
    }

    /// Extends selection one character to the left.
    func extendSelectionLeft() {
        startOrExtendSelection()
        if cursorPosition > 0 {
            cursorPosition -= 1
        }
    }

    /// Extends selection one character to the right.
    func extendSelectionRight() {
        startOrExtendSelection()
        if cursorPosition < text.wrappedValue.count {
            cursorPosition += 1
        }
    }

    /// Extends selection to the start of the text.
    func extendSelectionToStart() {
        startOrExtendSelection()
        cursorPosition = 0
    }

    /// Extends selection to the end of the text.
    /// Puts the caret at the very start, dropping any selection.
    ///
    /// One definition, called by Home, by Up, and by Ctrl-A — the same
    /// twin-divergence lesson the list and table pair taught, in miniature: two
    /// copies of "go to the start" is two places for it to stop meaning the
    /// same thing.
    func moveToStart() {
        clearSelection()
        cursorPosition = 0
    }

    /// Puts the caret at the very end, dropping any selection.
    func moveToEnd() {
        clearSelection()
        cursorPosition = text.wrappedValue.count
    }

    func extendSelectionToEnd() {
        startOrExtendSelection()
        cursorPosition = text.wrappedValue.count
    }

    /// Steps the caret back a character, dropping any selection. One
    /// definition for plain Left and Ctrl-B, for the same reason as
    /// ``moveToStart()``.
    func moveBackward() {
        clearSelection()
        moveCursorLeft()
    }

    /// Steps the caret forward a character, dropping any selection: plain
    /// Right, and Ctrl-F.
    func moveForward() {
        clearSelection()
        moveCursorRight()
    }

    /// Moves the caret back to the previous word boundary, dropping any
    /// selection. One definition for Option-Left and Option-B, for the same
    /// reason as ``moveToStart()``.
    func moveWordBackward() {
        clearSelection()
        moveCursorToPreviousWordBoundary()
    }

    /// Moves the caret forward to the next word boundary, dropping any
    /// selection: Option-Right and Option-F.
    func moveWordForward() {
        clearSelection()
        moveCursorToNextWordBoundary()
    }

    /// Extends selection to the start of the current (or previous) word.
    ///
    /// Same boundary semantics as ``moveCursorToPreviousWordBoundary()`` —
    /// the cursor moves to the start of the word it's inside, or, if it's
    /// already at the start of a word, to the start of the word before.
    func extendSelectionToPreviousWordBoundary() {
        startOrExtendSelection()
        moveCursorToPreviousWordBoundary()
    }

    /// Extends selection to the end of the current (or next) word.
    ///
    /// Same boundary semantics as ``moveCursorToNextWordBoundary()``.
    func extendSelectionToNextWordBoundary() {
        startOrExtendSelection()
        moveCursorToNextWordBoundary()
    }
}

// MARK: - Key Event Handling

extension TextFieldHandler {
    @MainActor
    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        defer { publishSelection() }
        defer { forgetMovedRowEdgeHead() }
        let before = (text: text.wrappedValue, caret: cursorPosition)
        defer { noteCaretLean(after: event, from: before) }
        normalizeStaleState()
        // A key brings a wheel-scrolled field back to the caret, as the
        // editor's does.
        isWheelScrolled = false
        if let handled = handleSuggestionKeyEvent(event) {
            return handled
        }
        if let handled = handleVerticalKeyEvent(event) {
            return handled
        }
        switch event.key {
        case .space:
            insertCharacter(" ")
            return true

        case .character(let char):
            return handleCharacterEvent(char, event: event)

        case .backspace, .delete:
            handleDeletion(event)
            return true

        case .left:
            handleHorizontalArrow(direction: .left, event: event)
            return true

        case .right:
            handleHorizontalArrow(direction: .right, event: event)
            return true

        case .up, .home:
            // A single-line text field has nowhere "up" to go, so Up and
            // Home both jump to the start; Shift+Up / Shift+Home extend the
            // selection there instead.
            if event.shift {
                extendSelectionToStart()
            } else {
                moveToStart()
            }
            return true

        case .down, .end:
            // Symmetric: Down / End jump to the end; Shift extends.
            if event.shift {
                extendSelectionToEnd()
            } else {
                moveToEnd()
            }
            return true

        case .enter:
            // A field with a submit action consumes Return; without one it
            // lets Return fall through — so in a dialog, Return pressed while
            // typing triggers the `.keyboardShortcut(.defaultAction)` button
            // (the macOS text-system behaviour). A value field commits what was
            // typed either way, so the button reads the value.
            committing(onReturnCommit ?? {})
            guard let onSubmit else { return false }
            onSubmit()
            return true

        case .paste(let text):
            insertText(text)
            return true

        default:
            return false
        }
    }

    /// Direction enum for `handleHorizontalArrow`.
    fileprivate enum ArrowDirection {
        case left, right
    }

    /// Backspace and Delete: a character, or with Option a word, as in the
    /// editor. Either takes a selection instead when there is one.
    @MainActor
    fileprivate func handleDeletion(_ event: KeyEvent) {
        switch (event.key, event.alt) {
        case (.backspace, false): deleteBackward()
        case (.backspace, true): deleteWordBackward()
        case (.delete, false): deleteForward()
        case (.delete, true): deleteWordForward()
        default: break
        }
    }

    /// Handles a `.character(c)` event: a chord (``TextFieldChord``, where
    /// the order Option and Control are read in is written down), else the
    /// character typed.
    ///
    /// Extracted from ``handleKeyEvent(_:)`` to keep the top-level switch's
    /// cyclomatic complexity manageable.
    @MainActor
    fileprivate func handleCharacterEvent(_ char: Character, event: KeyEvent) -> Bool {
        if let chord = TextFieldChord(event) {
            return perform(chord)
        }
        // A Control or Option chord nothing binds propagates rather than
        // typing its letter, as in the editor: under `.commandKey(.option)` an
        // app's ⌘S arrives as Option-S, and a field that typed an "s" kept it
        // from the shortcut. (A terminal that composes Option-S sends "ß",
        // which arrives without `alt` and is typed.)
        if event.ctrl || event.alt {
            return false
        }
        // Anything but a control character (``Character/isTypedText``): a
        // mark or a joiner typed after its base included.
        guard char.isTypedText else { return false }
        insertCharacter(char)
        return true
    }

    /// Handles `.left` / `.right` with the four modifier combinations
    /// (Shift+Option, Option, Shift, plain).
    fileprivate func handleHorizontalArrow(direction: ArrowDirection, event: KeyEvent) {
        switch (direction, event.alt, event.shift) {
        case (.left, true, true):
            extendSelectionToPreviousWordBoundary()
        case (.left, true, false):
            moveWordBackward()
        case (.left, false, true):
            extendSelectionLeft()
        case (.left, false, false):
            moveBackward()
        case (.right, true, true):
            extendSelectionToNextWordBoundary()
        case (.right, true, false):
            moveWordForward()
        case (.right, false, true):
            extendSelectionRight()
        case (.right, false, false):
            moveForward()
        }
    }
}

// MARK: - Input Suggestions

extension TextFieldHandler {
    /// True while the suggestions menu is showing: the field has suggestions
    /// (synced by its render pass) and one of the open gestures showed the
    /// pop-up. Only consulted while focused — that's the only time key
    /// events arrive.
    var suggestionsActive: Bool {
        !suggestionChoices.isEmpty && suggestionsOpen
    }

    /// Opens or closes the suggestions menu — the disclosure-click gesture.
    /// Opening highlights the row matching the field's current text (the ✓
    /// row), so the menu comes up "at" the field's value like NSComboBox.
    func toggleSuggestionsOpen() {
        guard !suggestionChoices.isEmpty else { return }
        if suggestionsOpen {
            suggestionsOpen = false
            suggestionHighlight = nil
        } else {
            openSuggestions(preferFirstRow: false)
        }
    }

    /// Shows the menu, highlighting the current value's row when there is
    /// one. A keyboard open (Down) falls back to the first row — the key
    /// expresses "into the menu" — while a pointer open leaves the highlight
    /// at the caret for the mouse to take over.
    private func openSuggestions(preferFirstRow: Bool) {
        suggestionsOpen = true
        // Opened by the keyboard, a pointer resting over the menu takes no row
        // until it moves (`MenuHighlight.noteOpened(byKeyboard:)`).
        suggestionHighlighting.noteOpened(byKeyboard: preferFirstRow)
        suggestionHighlighting.adopt(count: suggestionChoices.count)
        let current = text.wrappedValue
        suggestionHighlighting.move(
            to: suggestionChoices.firstIndex { $0.completion == current }
                ?? (preferFirstRow ? 0 : nil))
    }

    /// Handles the keys the suggestions menu consumes. Returns `nil` when
    /// the event is not menu interaction, so normal field handling proceeds
    /// — typing always keeps editing the field.
    @MainActor
    private func handleSuggestionKeyEvent(_ event: KeyEvent) -> Bool? {
        guard !suggestionChoices.isEmpty, !event.alt, !event.ctrl else { return nil }
        guard suggestionsOpen else {
            // Closed: Down is the open gesture (the NSComboBox convention);
            // every other key is ordinary field editing. In a vertical field
            // Down moves the caret a row until it is on the last.
            if event.key == .down, !event.shift, isCaretOnLastRow {
                openSuggestions(preferFirstRow: true)
                return true
            }
            return nil
        }

        // The arrows and the jump gestures, through the walk every menu in
        // TUI shares — Home/End, PageUp/PageDown and Shift+Up/Down included,
        // with a page being a page of the scrolling pop-up.
        //
        // The combo box's field/menu duality is CONFIGURATION on
        // `suggestionHighlighting` rather than code here: the menu clamps at
        // both ends (the field sits above the first row, so wrapping past it
        // would read as a jump — and Up used to fall back out to the caret from
        // row 0, which combined with the entry rule into a ring that only
        // turned one way), and from the caret only a plain arrow enters it, so
        // Home/End still move the caret and Shift+arrow still extends the
        // selection while nothing is highlighted.
        suggestionHighlighting.adopt(count: suggestionChoices.count)
        if suggestionHighlighting.handle(
            event, multiplier: shiftStepMultiplier,
            pageSize: max(1, suggestionScroll.viewportHeight))
        {
            return true
        }
        // Any other shifted key is field editing (e.g. Shift+Enter), never menu
        // interaction — the plain-key switch below must not see it.
        guard !event.shift else { return nil }

        switch event.key {
        case .enter:
            guard let highlight = suggestionHighlight else {
                // Enter at the caret submits as usual; the menu closes so
                // the committed field isn't left with a dangling pop-up.
                suggestionsOpen = false
                return nil
            }
            acceptSuggestion(at: highlight)
            return true
        case .escape:
            suggestionsOpen = false
            suggestionHighlight = nil
            return true
        default:
            return nil
        }
    }

    /// Fills the field with the given completion, closes the menu, and fires
    /// the submit action — picking from the list commits a value, the
    /// combo-box (NSComboBox) convention. (SwiftUI's `textInputSuggestions`
    /// doesn't document its submit behaviour; the terminal combo-box reads
    /// better when a pick acts immediately.)
    ///
    /// A token suggestion empties the field and adds its token: SwiftUI's
    /// `searchCompletion(_:)` given a token replaces "the partial text being
    /// currently edited" with it, and a suggested token is the same choice
    /// offered by the searchable itself.
    @MainActor
    func acceptSuggestion(at index: Int) {
        guard suggestionChoices.indices.contains(index) else { return }
        pushUndoState()
        switch suggestionChoices[index] {
        case .completion(let completion):
            write(completion)
        case .token(let choose):
            write("")
            choose()
        }
        cursorPosition = text.wrappedValue.count
        clearSelection()
        suggestionHighlight = nil
        suggestionsOpen = false
        onSubmit?()
    }

    /// Any edit returns the keyboard to the caret. The menu's open state is
    /// deliberately untouched — opening and closing are explicit gestures
    /// (Down/disclosure and Escape/disclosure), not side effects of typing.
    func resetSuggestionNavigation() {
        suggestionHighlight = nil
    }
}

// MARK: - Text Editing

extension TextFieldHandler {
    /// Inserts a character at the current cursor position.
    ///
    /// If text is selected, the selection is replaced with the character.
    ///
    /// - Parameter char: The character to insert.
    @MainActor
    func insertCharacter(_ char: Character) {
        guard textContentType?.isAllowed(char) ?? true else {
            bell?.ring()
            return
        }

        resetSuggestionNavigation()
        // Typing: at the caret the last key left, the same undo step
        // (``TextUndoHistory``); over a selection, a new one.
        pushUndoState(continuingTyping: selectionRange == nil)
        defer { noteTyped() }

        // Replace selection if present
        if let range = selectionRange {
            deleteRangeWithoutUndo(range)
            clearSelection()
        }

        // Note: `current` retains the pre-write value via copy-on-
        // write; we only mutate `updated`. Diagnostic logging below
        // takes advantage of that to report the before/after pair
        // without an extra capture.
        let current = text.wrappedValue
        var updated = current
        let index = updated.index(updated.startIndex, offsetBy: min(cursorPosition, updated.count))
        // Counted, not +1: a combining mark, a vowel sign or a skin-tone
        // modifier merges into the character before it, as a paste's does.
        let prefixLength = (updated[..<index] + String(char)).count
        updated.insert(char, at: index)
        if write(updated) { cursorPosition = prefixLength }

        // Diagnostic (TUI_DEBUG_FOCUS=1): identify which @State
        // we actually wrote through. Bindings don't carry identity,
        // but the wrappedValue pair is enough to spot the wrong-
        // field-receiving-input class of bug.
        // Hidden text is logged as a fixed word (``focusLogText(_:)``).
        logFocus("""
            insertCharacter \(isSecure ? Self.hiddenInFocusLog : "'\(char)'") into handler \(focusID)
              pre wrappedValue: \(focusLogText(current))
              post wrappedValue: \(focusLogText(updated))
            """)
    }

    /// Deletes the character before the cursor (backspace).
    ///
    /// If text is selected, the entire selection is deleted.
    @MainActor
    func deleteBackward() {
        resetSuggestionNavigation()
        // Delete selection if present: a new undo step, which typing goes on
        // (``TextUndoHistory``).
        if let range = selectionRange {
            pushUndoState()
            deleteRangeWithoutUndo(range)
            clearSelection()
            noteTyped()
            return
        }

        guard cursorPosition > 0 else { return }
        // Backspace is typing: the same undo step as the keys before it.
        pushUndoState(continuingTyping: true)
        defer { noteTyped() }
        var current = text.wrappedValue
        let index = current.index(current.startIndex, offsetBy: cursorPosition - 1)
        current.remove(at: index)
        if write(current) { cursorPosition -= 1 }
    }

    /// Deletes the character at the cursor position (delete key).
    ///
    /// If text is selected, the entire selection is deleted.
    @MainActor
    func deleteForward() {
        resetSuggestionNavigation()
        // Delete selection if present
        if let range = selectionRange {
            pushUndoState()
            deleteRangeWithoutUndo(range)
            clearSelection()
            return
        }

        var current = text.wrappedValue
        guard cursorPosition < current.count else { return }
        pushUndoState()
        let index = current.index(current.startIndex, offsetBy: cursorPosition)
        current.remove(at: index)
        write(current)
    }

    /// Option-Backspace: deletes back to where Option-Left moves
    /// (``wordBoundary(forward:)``: the word boundary the editor's
    /// Option-Backspace uses too, or one character in a ``SecureField``), as
    /// one undoable edit. A selection goes instead, as for plain Backspace.
    @MainActor
    func deleteWordBackward() {
        guard !hasSelection else {
            deleteBackward()
            return
        }
        let target = wordBoundary(forward: false)
        guard target < cursorPosition else { return }
        resetSuggestionNavigation()
        deleteRange(target..<cursorPosition)
    }

    /// Option-Delete: deletes forward to where Option-Right moves, as one
    /// undoable edit. A selection goes instead, as for plain Delete.
    @MainActor
    func deleteWordForward() {
        guard !hasSelection else {
            deleteForward()
            return
        }
        let target = wordBoundary(forward: true)
        guard target > cursorPosition else { return }
        resetSuggestionNavigation()
        deleteRange(cursorPosition..<target)
    }
}

// MARK: - Cursor Navigation

extension TextFieldHandler {
    /// Moves the cursor one position to the left.
    func moveCursorLeft() {
        if cursorPosition > 0 {
            cursorPosition -= 1
        }
    }

    /// Moves the cursor one position to the right.
    func moveCursorRight() {
        if cursorPosition < text.wrappedValue.count {
            cursorPosition += 1
        }
    }

    /// Moves the cursor to the start of the current word, or, if the cursor is
    /// already at the start of a word, to the start of the previous word.
    ///
    /// "Word" here matches the readline convention — runs of alphanumeric or
    /// underscore characters separated by anything else. See ``WordBoundary``,
    /// which `TextEditor` shares.
    func moveCursorToPreviousWordBoundary() {
        cursorPosition = wordBoundary(forward: false)
    }

    /// Moves the cursor to the end of the current word, or, if the cursor is
    /// already at the end of a word, to the end of the next word.
    func moveCursorToNextWordBoundary() {
        cursorPosition = wordBoundary(forward: true)
    }

    /// Where a word motion or a word deletion from the caret stops: the
    /// previous or next word boundary (``WordBoundary``), or, in a
    /// ``SecureField``, one character along.
    ///
    /// AppKit's `NSSecureTextField` goes one character for every word command,
    /// so a word motion cannot show where the words of the hidden text break.
    /// Measured on macOS 15.8 through an `NSWindow`'s key path, from the end of
    /// "hunter2 abc.def ghi": Option-Left stopped at 18 where a plain field
    /// stopped at 16, Option-Right from 0 at 1 not 7, Option-Backspace and
    /// Option-Delete removed one character, and `moveWordBackward:` sent to the
    /// field editor directly moved one.
    func wordBoundary(forward: Bool) -> Int {
        let count = text.wrappedValue.count
        if isSecure {
            return forward ? min(cursorPosition + 1, count) : max(cursorPosition - 1, 0)
        }
        let characters = TextCharacters(text.wrappedValue)
        return forward
            ? WordBoundary.next(in: characters, from: cursorPosition)
            : WordBoundary.previous(in: characters, from: cursorPosition)
    }

    /// Ensures the cursor position and selection anchor are within valid
    /// bounds, after carrying them through what the app changed
    /// (``followAppEdit()``).
    func clampCursorPosition() {
        followAppEdit()
        let maxPos = text.wrappedValue.count
        cursorPosition = max(0, min(cursorPosition, maxPos))
        // A stale anchor (the bound text shrank underneath it) is DROPPED, not
        // clamped: clamping would manufacture a selection the user never made,
        // and the next edit key would then delete text they never selected. A
        // collapsed (anchor == cursor) anchor is kept - a drag in progress
        // anchors before its first movement.
        if let anchor = selectionAnchor, anchor < 0 || anchor > maxPos {
            selectionAnchor = nil
        }
    }

    /// Normalizes state that can go stale *between* key events: the bound text
    /// can change outside the handler, and an edit can leave a collapsed
    /// anchor behind whose index no longer means anything once the text has
    /// shifted. Without this, a collapsed anchor left at the old end of the
    /// text becomes a phantom selection after a backspace (anchor 11, cursor
    /// 10) and the next delete indexes past the end of the string - a crash.
    func normalizeStaleState() {
        followAppEdit()
        let maxPos = text.wrappedValue.count
        cursorPosition = max(0, min(cursorPosition, maxPos))
        if let anchor = selectionAnchor,
            anchor < 0 || anchor > maxPos || anchor == cursorPosition
        {
            selectionAnchor = nil
        }
    }
}

// MARK: - Undo

extension TextFieldHandler {
    /// Writes `newText` to the bound text. Every edit the field makes goes
    /// through here, so the undo history knows which text the field produced
    /// and can tell it from a replacement by the app (see
    /// ``TextUndoHistory``).
    ///
    /// Answers whether the binding took the change. A binding may refuse an
    /// edit — a digits-only setter that keeps the old text when handed a
    /// letter — and then the caret must stay where it was, as in an AppKit
    /// field whose delegate rejects it: every edit moves the caret only when
    /// this answers `true`. A binding that keeps something else than it was
    /// handed (one that upper-cases) took the change.
    @discardableResult
    func write(_ newText: String) -> Bool {
        let previous = text.wrappedValue
        text.wrappedValue = newText
        let kept = text.wrappedValue
        undoHistory.noteWritten(kept)
        let took = kept != previous || newText == previous
        // The text the caller puts the caret in: a binding that kept something
        // else edited it, from this (``followAppEdit()``).
        if took { selectionText = newText }
        return took
    }

    /// Pushes the current state onto the undo stack, after following any
    /// write the app has made to the text since the field last wrote it. Every edit calls this before it writes.
    ///
    /// In a running app the step is registered with the app's undo manager
    /// too (``TextUndoBridge``), so Ctrl-minus and the status bar undo it.
    ///
    /// - Parameter continuingTyping: Whether the edit is typing — a
    ///   character, or Backspace — with no selection, which continues the
    ///   undo step of the typing before it when made where that left the
    ///   caret (``TextUndoHistory/record(text:caret:continuingTyping:)``).
    @MainActor
    func pushUndoState(continuingTyping: Bool = false) {
        followAppWriteInHistory()
        if continuingTyping { undoHistory.endTypingRun(unlessNewestIn: undoManager) }
        if let mark = undoHistory.record(
            text: text.wrappedValue, caret: caretByte, continuingTyping: continuingTyping,
            canReuseLastStep: undoHistory.lastStepIsNewest(in: undoManager)),
            let undoManager
        {
            TextUndoBridge.registerEdit(of: self, mark: mark, on: undoManager)
        }
        forgetDroppedSteps()
    }

    /// Notes the state a typing edit has just left, so the next typed key
    /// made from it continues its undo step.
    private func noteTyped() {
        undoHistory.noteTyped(text: text.wrappedValue, caret: caretByte)
    }

    /// Follows the write the app has made to the text since the field last
    /// wrote it, if it has (``TextUndoHistory/followAppWrite(to:drawnInPass:preserving:in:caret:)``:
    /// folded into the typing, a barrier, a step of the app's own, or moved
    /// around), and takes out of the app's undo manager the steps the history
    /// let go of.
    ///
    /// The field's render calls this every frame, after carrying the caret
    /// through the edit, with the pass it draws in and the transaction it
    /// draws under, which may set `Transaction.preservesTextUndo`: an `onChange` that rewrites the typing
    /// is drawn in the pass that first drew the typing. A barrier (a field
    /// cleared on submit) takes the field's steps out of the manager before
    /// the status bar is built and before the next key: the manager does not
    /// go on offering undos that do nothing. Every edit, undo and redo of the
    /// field's own calls it too, for the write made since that frame.
    @MainActor
    func followAppWriteInHistory(drawnInPass pass: UInt32? = nil, under transaction: Transaction? = nil) {
        undoHistory.followAppWrite(
            to: text.wrappedValue, drawnInPass: pass, preserving: transaction?.preservesTextUndo == true,
            in: undoManager, caret: self.caretByte)
        forgetDroppedSteps()
    }

    /// Takes the steps of the states the history let go of out of the app's
    /// undo manager, so it never offers an undo that does nothing.
    @MainActor
    private func forgetDroppedSteps() {
        let dropped = undoHistory.takeDroppedMarks()
        if let undoManager { TextUndoBridge.forget(dropped, on: undoManager) }
    }

    /// Ctrl-Z, the stand-in for ⌘Z: undoes the app's newest step where there
    /// is an app, as ⌘Z undoes the window's on macOS — the field's own last
    /// edit, unless the app registered something since — and the field's own
    /// last edit where there is not. After the app has replaced the text there
    /// is nothing of the field's to restore: the history described the text
    /// that was replaced.
    @MainActor
    func undo() {
        followAppWriteInHistory()
        if let undoManager {
            _ = UndoCommand.undo.perform(on: undoManager)
        } else {
            _ = undoOwnStep(mark: nil)
        }
    }

    /// Ctrl-Shift-Z, the stand-in for ⇧⌘Z, where the terminal tells it from
    /// Ctrl-Z: redoes, as ``undo()`` undoes.
    @MainActor
    func redo() {
        followAppWriteInHistory()
        if let undoManager {
            _ = UndoCommand.redo.perform(on: undoManager)
        } else {
            _ = redoOwnStep(mark: nil)
        }
    }

    /// Restores `state`, as an undo or a redo does.
    private func restore(_ state: (text: String, caret: Int)) {
        resetSuggestionNavigation()
        write(state.text)
        cursorPosition = Self.characterOffset(ofUTF8: state.caret, in: state.text)
        clearSelection()
    }
}

// MARK: - AppUndoableText

extension TextFieldHandler: AppUndoableText {
    func undoOwnStep(mark: TextUndoMark?) -> Bool {
        // No forgetting of registered steps here: this runs inside the undo
        // manager's own undo, and `NSUndoManager` left an emptied step
        // behind for good when a handler took others out (measured on macOS
        // 15). A replacement is normally seen at the render before this runs;
        // one made in the same burst of input is seen here, has nothing to
        // undo, and the steps it drops leave the manager at the next frame.
        undoHistory.followAppWrite(to: text.wrappedValue)
        guard let previous = undoHistory.undo(from: (text.wrappedValue, caretByte), mark: mark) else {
            return false
        }
        restore((previous.text, previous.caret))
        return true
    }

    func redoOwnStep(mark: TextUndoMark?) -> Bool {
        undoHistory.followAppWrite(to: text.wrappedValue)
        guard let next = undoHistory.redo(from: (text.wrappedValue, caretByte), mark: mark) else {
            return false
        }
        restore((next.text, next.caret))
        return true
    }
}
