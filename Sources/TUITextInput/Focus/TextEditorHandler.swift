//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Text Editor Handler

/// The editing model behind ``TextEditor``: a two-dimensional cursor over a
/// multi-line string, persisted across renders so the cursor and scroll survive
/// re-render.
///
/// The text is stored in the bound `String` (lines joined by `\n`); this handler
/// keeps the cursor/scroll position, and the document's layout
/// (``EditorLayout``) for the text it last saw. Each edit reads the lines,
/// mutates them, and writes the string back with its lines, so nothing splits
/// the document again until the app replaces it.
final class TextEditorHandler: PersistedFocusable {
    var focusID: String

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    func repoint(focusID: String) { self.focusID = focusID }

    var canBeFocused: Bool
    /// The text the editor is bound to, read through ``boundText``.
    var text: EditorTextBinding

    /// The copy of ``text`` the editor reads where it is a bridged `String`.
    var bridgedCopy = BridgedTextCopy()

    // Decisions G3 L4.
    /// The `AttributedString` an editor bound to one edits, whose characters
    /// ``text`` is a binding over (``AttributedTextSource/plainText``), or
    /// `nil` for an editor bound to a `String`.
    var attributedSource: AttributedTextSource?

    /// What an attributed editor's lines' styles were last read under
    /// (``adoptAttributed(_:environment:)``).
    var attributedStyling: EditorAttributedStyling?

    /// When the editor first drew, for a flash of its scroll bar on appearing
    /// (`scrollIndicatorsFlash`).
    var indicatorFlash = ScrollIndicatorFlash()

    /// The scroll bar drawn last time, with the inputs it was drawn from, and
    /// its breath's runs (`ScrollbarMemo.vertical`): drawn again only when
    /// one of them moves.
    var scrollbarMemo: ScrollbarMemo<ClaimingColumn>?

    /// How many times ``scrollbarMemo`` answered — for the test that pins it
    /// answering.
    var scrollbarMemoHits = 0

    /// Whether the pointer is over the editor: under
    /// `.scrollIndicatorPlacement(.overContent)` its scroll bar is drawn over
    /// the text while it is, unless the editor holds the focus (then the bar
    /// is beside the text).
    var isPointerOver = false

    /// The last `(topLine, requestToken)` observed on
    /// `EnvironmentValues.textEditorScrollPosition`.
    var lastScrollPosition: (topLine: Int?, requestToken: UInt64)?

    /// Whether programmatic scroll-to-line may keep a line from the final
    /// screenful at the top row by allowing blank space past the end of text.
    var allowsTopOverscroll = false

    /// Whether the binding refused a write since ``watchForRefusedWrite()``
    /// (``write(_:)``).
    var refusedWrite = false

    /// The cursor line (0-based).
    var cursorLine = 0
    /// The cursor column, a character offset into the cursor line.
    var cursorColumn = 0
    /// The selection anchor, or nil when there is no selection. A drag, a
    /// Shift-click or a Shift-motion key sets it; the selection then spans
    /// anchor…cursor, and the next edit consumes it.
    var selectionAnchor: TextEditorPosition?

    /// The selected text being dragged to a new place, or nil
    /// (`TextEditorHandler+TextDrag.swift`). While it is, its span draws lit
    /// and the caret shows where it will land.
    var textDrag: TextDrag?

    /// A left drag held above or below the editor, which scrolls it a row a
    /// tick, or nil (`TextEditor+EdgeDrag.swift`).
    var edgeDrag: EditorEdgeDrag?

    /// A rectangular selection, an Option-drag's, in place of the selection
    /// between ``selectionAnchor`` and the caret (`TextEditorHandler+Block.swift`).
    var block: TextEditorBlock?

    /// Where the last plain press landed as a selection's end, for the drag
    /// that may follow it to anchor at
    /// (``selectionPosition(atScreenRow:column:in:)``): a wrapped row's first
    /// character included, which the caret the press placed cannot be on
    /// under `.upstream`. `nil` anchors a drag at the caret.
    var pressAnchor: TextEditorPosition?

    /// The run a double- or triple-click selected, and what it is a run of,
    /// for a drag after it to extend by (``extendRun(to:)``); `nil` after any
    /// other press.
    var multiClickRun: (
        granularity: TextSelectionGranularity, start: TextEditorPosition, end: TextEditorPosition
    )?

    /// A selection's head that a drag or a Shift-click put on a wrapped row's
    /// first character under `.upstream`, or on its end (after its last
    /// character) under any other affinity, while the head is still there;
    /// `nil` otherwise. The caret rule reads that offset on the row before, or
    /// after, but the head is on the row the pointer put it on, and is read
    /// there, by ``rowEdgeHeadAffinity`` (``caretAffinity``): read on the row
    /// before, it scrolled the editor up a row under the pointer, and
    /// Shift+Down from it stayed on its own row.
    var rowEdgeHead: TextEditorPosition?

    /// The affinity ``rowEdgeHead`` is read by: `.downstream` at a row's
    /// start, `.upstream` at its end.
    var rowEdgeHeadAffinity = TextSelectionAffinity.downstream

    /// The app's selection binding — `TextField(…selection:)`,
    /// `TextEditor(text:selection:)` — or `nil` for none. See
    /// ``_TextSelectionChannel``.
    var selectionChannel: _TextSelectionChannel?

    /// The app's selection binding of an editor bound to a ``TextBuffer``,
    /// in the buffer's indices, or `nil` for none.
    var bufferSelection: Binding<TextBufferSelection>?

    /// The affinity reported with each selection written to the app.
    var selectionAffinity: TextSelectionAffinity = .automatic

    /// Which row the caret leans to where its offset is both the end of a
    /// wrapped row and the start of the next, under `.automatic`, as the macOS
    /// text system keeps it per caret (``CaretLean``): upstream after an edit,
    /// Ctrl-E or a selection the app writes; downstream after an arrow key,
    /// Ctrl-A or a click. An editor whose affinity is `.upstream` or
    /// `.downstream` draws every caret by that.
    var caretLean: TextSelectionAffinity = .downstream

    // Decisions B81.
    /// Whether Ctrl-F goes on to the editor's find bar rather than moving
    /// forward a character: set by the editor where it has a
    /// bar to open. Right arrow moves forward a character still.
    var yieldsControlFToFind = false

    // Decisions B-ATTRED-13.
    /// The app's marks and the find bar's matches (``noteMarks(app:find:environment:)``),
    /// which the rows draw.
    var marks = EditorMarkStore()

    /// Where the find bar keeps its matches, while it is up: each of the
    /// editor's edits carries them (``writeReplacing(_:beforeWriting:)``), so
    /// the bar's next question costs no search.
    var findCache: FindMatchCache?

    /// The selection last exchanged with the app, as offsets in the units
    /// its binding counts in (``selectionOffsets``), so each side writes
    /// only a change.
    var exchangedSelection: Range<Int>?

    /// Whether the app's binding holds a selection that is not the editor's
    /// after an edit of the app's: the old text's, which the editor carried
    /// elsewhere, or one past the new text's end. Written back once the
    /// render is done (``exchangeSelectionWithApp(context:)``).
    var owesAppSelection = false

    /// The text the caret, the selection and a block are places in: the one
    /// the editor last wrote, or carried them into. A bound text that is not
    /// this one is an edit of the app's, which they are carried through
    /// (``followAppEdit()``).
    var selectionText: EditorStorage

    /// Whether a write of the editor's own is on its way through the binding
    /// (``write(_:)``). A binding that opens a transaction
    /// (`withAnimation`) has the views walked before it returns, and what that
    /// walk finds in the text isn't the app's doing: the caret isn't carried
    /// through it, nor a step of undo made of it.
    var isWriting = false

    /// The layout of ``selectionText`` the editor last drew, kept where the
    /// app's edit had the text laid out afresh before ``followAppEdit()``
    /// came to carry the selection from it.
    var layoutBeforeAppEdit: EditorLayout?

    /// The DISPLAY column vertical motion tries to preserve (so Up/Down
    /// through a short line don't lose the horizontal position). Display, not
    /// character, space: on tab-bearing lines the visual column runs ahead of
    /// the character index, and the caret should track visually — the macOS
    /// text system preserves the visual x the same way. In a wrapping editor
    /// it is the column in the caret's ROW.
    var desiredColumn = 0

    /// The render pass the editor last did a slice of its find bar's search
    /// in (`TextEditor+Slices.swift`): one a frame, however often the frame
    /// is walked.
    var searchedPass: UInt32?

    /// The width the editor last wrapped its rows at, or `nil` where it
    /// scrolls sideways instead — synced by the rendering core each frame, so
    /// the vertical keys move by the rows on screen.
    var wrapWidth: Int?

    /// The width an editor that scrolls sideways last drew its text in, or
    /// `nil` where it wraps — synced by the rendering core each frame, so a
    /// paragraph's alignment places its line where it was drawn
    /// (``alignmentCells(ofLine:characters:)``).
    var sidewaysWidth: Int?

    /// How tabs are laid out — synced from the environment by the rendering
    /// core each frame, so vertical motion and the renderer agree on where a
    /// tab puts the columns after it.
    var tabWidth: TabWidth = .periodic(4)

    /// One level of indentation, where the app asked the editor to indent as
    /// a code editor does (``View/textEditorIndentation(_:)``); `nil`, the
    /// default, where Tab moves the focus. Set from the environment each frame.
    var indentUnit: String?

    /// The characters the editor takes, from `.textContentType(_:)` — synced
    /// by the rendering core each frame (``admitted(_:)-(KeyEvent)``).
    var textContentType: TextContentType?

    /// What rings for input the content type turns away — synced by the
    /// rendering core each frame.
    var bell: TerminalBell?

    /// Remembers the cursor's display column for vertical motion.
    func syncDesiredColumn(_ lines: EditedLines? = nil) {
        if let rows = wrappedRows() {
            desiredColumn = caretScreenColumn(in: rows)
            return
        }
        // The column is the one drawn: a hidden text's glyphs, not its tabs
        // and wide characters. From the layout's sampled cells where the lines
        // are its own, not a walk of the line to the caret (H-88).
        guard !isSecure, let lines else {
            let drawn = isSecure ? displayLayout() : layout()
            guard cursorLine < drawn.lines.count else {
                desiredColumn = cursorColumn
                return
            }
            let line = drawn.lines[cursorLine]
            desiredColumn = drawn.cells(ofLine: cursorLine, tabWidth: tabWidth).column(of: cursorColumn, in: line)
                + alignmentCells(ofLine: cursorLine, characters: line)
            return
        }
        guard cursorLine < lines.count else {
            // Out-of-bounds cursor (stale state, normalised elsewhere): fall
            // back to the raw index rather than reading a missing line.
            desiredColumn = cursorColumn
            return
        }
        desiredColumn = TabLayout.displayColumn(ofCharIndex: cursorColumn, in: lines[cursorLine], tabWidth: tabWidth)
            + alignmentCells(ofLine: cursorLine, characters: lines[cursorLine])
    }

    /// Top visible line — the core advances it to follow the cursor.
    var scrollLine = 0
    /// In a wrapping editor, which of ``scrollLine``'s rows is the top one.
    var scrollRowInLine = 0
    /// How many blank rows below ``scrollRowInLine``'s text (or, where the
    /// editor scrolls sideways, ``scrollLine``'s) the top is: a paragraph's
    /// line height puts them there (``WrappedRows``, ``SidewaysRows``). Set
    /// with ``scroll(toRow:in:)`` and ``scrollSideways(toRow:in:)``.
    var scrollBlankRows = 0
    /// Where an editor that scrolls sideways is across its text
    /// (``scrollColumn``), as its horizontal scroll bar reads and drives it
    /// (``fitSidewaysAxis(widest:width:overflows:)``).
    let sidewaysAxis = ScrollAxis()
    /// The horizontal scroll bar drawn last time, and the frames it answered.
    var horizontalScrollbarMemo: ScrollbarMemo<ClaimingRow>?
    var horizontalScrollbarMemoHits = 0
    /// The caret offset in ``scrollLine`` that the top row starts at, as the
    /// last frame drew it: what names the top row whatever the width wraps the
    /// line at (``scrollChoice``).
    var topRowStart = 0
    // `Documentation/Scroll anchoring.md` §6.
    /// Where the person left the text, kept apart from where following the
    /// caret through a smaller size forced it, so a terminal shrunk and grown
    /// again shows it again (``resumeChosenScroll(width:height:in:)``).
    var chosenScroll = ChosenPosition<EditorScrollChoice, CellSize>()
    /// Whether the wheel, or the horizontal scroll bar, has scrolled the text
    /// since the caret last moved: the view then stays where that left it
    /// rather than following the caret, until a key or a click
    /// (``scrollByWheel(_:height:)``).
    var isWheelScrolled = false
    /// The rows of text on screen, a horizontal scroll bar's not among them,
    /// set by the core each render so Page Up / Page Down
    /// (and Ctrl-V) can move the cursor by a screenful.
    var viewportHeight = 1

    /// The last text removed by a kill command (Ctrl-K, or Ctrl-U, whose
    /// kill lives with the other stand-ins in `TextEditorHandler+Clipboard`),
    /// replayed by yank (Ctrl-Y) — a single-slot kill ring, matching the
    /// macOS text system.
    var killRing = ""

    /// Where the editor last drew its insertion point, in its own region's
    /// cells: set by each render pass (see
    /// ``TextInputFocusHandler/insertionPoint``).
    var insertionPoint: CellPoint?

    /// The clipboard Ctrl-C and Ctrl-X write: the one in the environment the
    /// editor was created in, and kept, as a field's is. Injectable, so a test
    /// never touches the real pasteboard; see ``ClipboardAccess``.
    var clipboard: ClipboardAccess

    // Decisions G3 and B-ATTRED-2.
    /// Where the styles of the lines drawn come from, given a line's index, or
    /// `nil` for a text drawn in the editor's own ink. Read
    /// once a line, for the lines drawn (``styles(ofLine:)``). One that changes
    /// is set with ``replaceLineStyler(_:)``, which forgets what the last read.
    private(set) var lineStyler: ((Int) -> [EditorStyledRun])?

    /// The styles read for the lines drawn, kept until an edit changes a line.
    var lineStyleCache = EditorLineStyleCache()

    // Decisions B-ATTRED-8, lane H1.
    /// The highlighting drawn over the text, or `nil` for none: set with
    /// ``replaceHighlightLayer(_:)``.
    var highlightLayer: EditorHighlightLayer?

    /// The highlighter whose session the layer's runs come from, or `nil`:
    /// set by the frame (``connectHighlighter(_:layout:)``).
    var highlightConnection: EditorHighlightConnection?

    /// The blank rows after each line's rows, from the line heights read so
    /// far (``lineGaps(for:)``), for that many lines; `nil` to be made again
    /// from ``lineStyleCache``.
    var keptLineGaps: (count: Int, gaps: [Int]?)?

    /// The rows of an editor that scrolls sideways, while its lines have
    /// blank rows after them (``sidewaysRows()``).
    var keptSidewaysRows: SidewaysRows?

    /// The rows each line of a run's paragraph takes: its `lineHeight`'s
    /// (`AttributedSubstring.drawnLineRows`). A test on a Mac before
    /// macOS 26, which has no line height, reads an attribute of its own.
    var lineRowsOfRun: (AttributedSubstring) -> Int = { $0.drawnLineRows }

    /// Sets where the lines' styles come from, forgetting those already read.
    func replaceLineStyler(_ styler: ((Int) -> [EditorStyledRun])?) {
        lineStyler = styler
        lineStyleCache.removeAll()
    }

    /// The styles `line` is drawn in: none for a text with no styler, or one
    /// hidden (``isSecure``), whose colours would show where its words are.
    ///
    /// With a highlighter, its runs drawn over them (``highlightedStyles(ofLine:in:)``).
    ///
    /// The app's marks drawn over both (``marked(_:ofLine:)``).
    func styles(ofLine line: Int) -> [EditorStyledRun] {
        guard !isSecure else { return [] }
        if let highlightLayer { return marked(highlightedStyles(ofLine: line, in: highlightLayer), ofLine: line) }
        guard let lineStyler else { return marked([], ofLine: line) }
        return marked(lineStyleCache.runs(ofLine: line, reading: lineStyler), ofLine: line)
    }

    /// The text and caret before each key that changed the text, for Ctrl-Z:
    /// the caret as a byte of its text (``caretByte``), so it moves with an
    /// app's edit the history keeps its steps through
    /// (`Transaction.preservesTextUndo`).
    var undoHistory = TextUndoHistory<EditorUndoText, Int>()

    /// The text as the undo history keeps it: the `String`, or the
    /// `AttributedString` of an editor bound to one.
    var undoText: EditorUndoText {
        attributedSource.map { .attributed($0.currentValue) } ?? EditorUndoText(boundText)
    }

    /// The app's undo manager, which the editor's edits are registered with —
    /// set each frame from `\.undoManager`; `nil` outside a running app.
    var undoManager: UndoManager?

    /// Where the editor leaves its steps when it goes away, for the next frame
    /// to take out of ``undoManager`` — set each frame with it.
    var departedUndoSteps: DepartedUndoSteps?

    init(
        focusID: String, text: EditorTextBinding, canBeFocused: Bool = true, clipboard: ClipboardAccess = .unavailable
    ) {
        self.focusID = focusID
        self.text = text
        self.canBeFocused = canBeFocused
        self.clipboard = clipboard
        self.selectionText = bridgedCopy.native(text.storage)
    }

    /// A handler of an editor bound to a `String`.
    convenience init(
        focusID: String, text: Binding<String>, canBeFocused: Bool = true, clipboard: ClipboardAccess = .unavailable
    ) {
        self.init(focusID: focusID, text: .string(text), canBeFocused: canBeFocused, clipboard: clipboard)
    }

    /// Whether the editor has left the screen with its steps in the app's
    /// undo manager, which keep it (``storageDidDrop()``): an undo then
    /// restores the text through the binding, and nothing of the caret.
    var isOffScreen = false

    /// An editor that goes away takes what steps it has left out of the app's
    /// undo manager — none, while they keep it alive
    /// (``AppUndoableText/stepsKeepControl``) — at the start of the next frame,
    /// as a field's do (``DepartedUndoSteps``).
    deinit {
        if let undoManager { departedUndoSteps?.add(undoHistory.allMarks, from: undoManager) }
    }

    // MARK: - Line access

    /// The document laid out, for the text it was laid out from.
    var cachedLayout: EditorLayout?

    /// The glyph the editor draws for every character while its text is
    /// hidden — redacted, or privacy-sensitive under privacy redaction — and
    /// `nil` while it is shown. Synced by the editor's render pass.
    var hidingGlyph: Character?

    // The owner, 2026-11-10: hidden text "should not reveal its contents in
    // any way".
    /// Whether the editor hides its text (``hidingGlyph``), and so behaves as
    /// a ``SecureField`` does for every way the text could get out, as a
    /// field does (``TextFieldHandler/isSecure``): no copy or cut, no kill
    /// kept for Ctrl-Y, every word motion and word deletion one character, a
    /// double-click selecting the whole line rather than a word. Hidden text
    /// reveals nothing of its contents.
    var isSecure: Bool { hidingGlyph != nil }

    /// The hidden text laid out as it is drawn, for the text and glyph it was
    /// made from (``displayLayout(of:)``).
    var cachedDisplayLayout: (text: EditorStorage, glyph: Character, layout: EditorLayout)?

    /// The layout of the text the binding holds now: the one kept, while the
    /// text is the one it was made from, and a new one otherwise.
    func layout() -> EditorLayout {
        layout(of: boundText)
    }

    /// The layout of `current`, kept as the handler's: what a measure asks
    /// with the text of the view being measured, which its render will hand
    /// the handler next.
    func layout(of current: EditorStorage) -> EditorLayout {
        let current = native(current)
        if let cachedLayout, cachedLayout.storage.hasSameBytes(as: current) {
            cachedLayout.adoptEqualStorage(current)
            return cachedLayout
        }
        // The layout of the text the caret is in, kept for the app's edit to
        // be carried from (``followAppEdit()``).
        if let cachedLayout, layoutBeforeAppEdit == nil, cachedLayout.storage.hasSameBytes(as: selectionText) {
            layoutBeforeAppEdit = cachedLayout
        }
        let fresh = laidOut(writing: current) ?? EditorLayout(storage: current)
        cachedLayout = fresh
        // A text replaced whole: its lines are not the ones styled.
        if drawsLineStyles { lineStyleCache.removeAll() }
        keptLineGaps = nil
        return fresh
    }

    /// The bound text as per-line character arrays (always at least one line).
    func readLines() -> EditorLines {
        layout().lines
    }

    /// The layout the editor DRAWS, wraps and maps the pointer by: the
    /// text's own (``layout()``), or, while it is hidden, a ``hidingGlyph``
    /// for every character with the line breaks kept, so no row breaks where
    /// a hidden word ends and no cell shows a character wide. One glyph a
    /// character keeps every line and column where the text's own are, so
    /// the caret, the selection and the edits need no mapping.
    func displayLayout() -> EditorLayout {
        displayLayout(of: boundText)
    }

    /// The display layout of `current` (``displayLayout()``), kept as the
    /// handler's, as ``layout(of:)`` keeps the text's.
    func displayLayout(of current: EditorStorage) -> EditorLayout {
        guard let glyph = hidingGlyph else { return layout(of: current) }
        let current = native(current)
        if let kept = keptDisplayLayout(of: current, hiddenBy: glyph) { return kept }
        // The text's own layout made first: where it splices in the app's
        // write, it carries the hidden one with it (``laidOut(writing:)``).
        _ = layout(of: current)
        if let kept = keptDisplayLayout(of: current, hiddenBy: glyph) { return kept }
        let fresh = EditorLayout(text: Self.hiding(current.string, with: glyph))
        cachedDisplayLayout = (current, glyph, fresh)
        return fresh
    }

    /// The lines as drawn (``displayLayout()``).
    func displayLines() -> EditorLines {
        displayLayout().lines
    }

    /// `text` with every character but a line break drawn as `glyph`
    /// (``TextFieldHandler/redactedDisplay(_:keepingLineBreaks:)``).
    nonisolated static func hiding(_ text: String, with glyph: Character) -> String {
        String(text.map { $0.isNewline ? $0 : glyph })
    }

    /// Writes `newText` to the bound text. Every edit the editor makes goes
    /// through here, so the undo history knows which text the editor produced
    /// and can tell it from a replacement by the app (see
    /// ``TextUndoHistory``).
    ///
    /// A binding that refuses the edit (it keeps the old text though handed
    /// another) marks ``refusedWrite``, and the key or insert that made it
    /// puts the caret and selection back (``restoreCaretIfRefused(_:)``).
    func write(_ newText: EditorStorage) {
        let previous = boundText
        // The caller's caret, put back: a walk made in the binding's setter
        // clamps it to the text there then, which may still be the old one.
        let placed = (cursor, selectionAnchor, block, desiredColumn)
        isWriting = true
        text.write(newText)
        isWriting = false
        (cursor, selectionAnchor, block, desiredColumn) = placed
        let kept = boundText
        if kept.hasSameBytes(as: previous), !newText.hasSameBytes(as: previous) {
            refusedWrite = true
        } else {
            // The text the caller puts the caret in: a binding that kept
            // something else edited it, from this (``followAppEdit()``).
            selectionText = newText
        }
        if let attributedSource {
            undoHistory.noteWritten(.attributed(attributedSource.value))
            // The app's selection was made in the value before: written anew
            // with the caret, however little it moved (``publishSelection()``).
            exchangedSelection = nil
        } else {
            undoHistory.noteWritten(EditorUndoText(kept))
            if !kept.hasSameBytes(as: previous) { exchangedSelection = nil }
        }
    }

    /// The number of logical lines.
    var lineCount: Int { readLines().count }

    /// Clamps the cursor into the current text — called each render because
    /// the bound string can change outside the editor, after carrying the
    /// caret and the selection through what the app changed
    /// (``followAppEdit()``). A selection anchor the
    /// text no longer contains is DROPPED, not clamped: clamping would
    /// manufacture a selection the user never made, and the next edit key
    /// would replace text they never selected. A collapsed (anchor == cursor)
    /// anchor is kept — a drag in progress anchors before its first movement.
    func clampCursor() {
        followAppEdit()
        let lines = readLines()
        cursorLine = min(max(0, cursorLine), lines.count - 1)
        cursorColumn = min(max(0, cursorColumn), lines[cursorLine].count)
        if let anchor = selectionAnchor, !isInBounds(anchor, lines: lines) {
            selectionAnchor = nil
        }
    }

    /// Whether `position` denotes a real place in `lines` (column may sit at
    /// the end-of-line insertion point).
    private func isInBounds(_ position: TextEditorPosition, lines: EditorLines) -> Bool {
        position.line >= 0 && position.line < lines.count
            && position.column >= 0 && position.column <= lines[position.line].count
    }

    /// Normalizes state that can go stale *between* key events: the bound text
    /// can change outside the editor, and an edit can leave a collapsed anchor
    /// behind whose position no longer means anything once lines have merged
    /// or split. Without this, an anchor left on a removed line becomes a
    /// phantom selection spanning past the end of the document, and the next
    /// edit key replaces text the user never selected.
    func normalizeStaleState() {
        followAppEdit()
        let lines = readLines()
        cursorLine = min(max(0, cursorLine), lines.count - 1)
        cursorColumn = min(max(0, cursorColumn), lines[cursorLine].count)
        if let anchor = selectionAnchor, !isInBounds(anchor, lines: lines) || anchor == cursor {
            selectionAnchor = nil
        }
    }

    // MARK: - Key handling

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        defer { publishSelection() }
        defer { forgetMovedRowEdgeHead() }
        let before = (text: boundText, caret: cursor)
        defer {
            caretLean = CaretLean.after(
                event, edited: !boundText.hasSameBytes(as: before.text), moved: cursor != before.caret,
                current: caretLean)
        }
        // Restores cursor/selection before `caretLean` and `publishSelection()` run.
        let saved = watchForRefusedWrite()
        defer { restoreCaretIfRefused(saved) }
        // A key brings a wheel-scrolled view back to the caret, as an
        // NSTextView's does — a modifier on its own included, which no
        // terminal reports.
        isWheelScrolled = false
        normalizeStaleState()
        // Before anything writes: the app's write since followed, so undo
        // never brings back text the app replaced.
        followAppWriteInHistory()
        let standIn = standInCommand(for: event)
        // Undo and redo are not edits to record: they move through the
        // records.
        if standIn == .undo {
            undo()
            return true
        }
        if standIn == .redo {
            redo()
            return true
        }
        // Any key that changes the text records what the text was, so Ctrl-Z
        // takes back one edit at a time, as it does in a field — a run of
        // typing being one (``TextUndoHistory``).
        let typing = standIn == nil && Self.isTyping(event)
        // Ctrl-O's newline joins the run before it, as the macOS text
        // system's does, but is not typing the next key can continue: there
        // the chord moves the caret back before the newline, which ends the
        // run ("ab", Ctrl-O, "cd" undo as "cd", then "ab" and the newline;
        // measured on macOS 15.8). Here the caret never left, so the run is
        // left where the key before it noted it, at a text it no longer has.
        let opensLine = standIn == nil && editingCommand(for: event) == .openLine
        return recordingUndoStep(
            typing: typing, continuingTyping: (typing || opensLine) && selectionRange == nil && block == nil
        ) {
            if let standIn { return perform(standIn) }
            return handleEditingKey(event)
        }
    }

    // Decisions-D1K B-D1K-6.
    /// Whether `event` is typing, as the macOS text system groups its undo:
    /// a character, a space, a newline, or Backspace, with neither Control
    /// nor Option, and Option-Tab's tab (measured on macOS 15.8, a plain-text
    /// `NSTextView`). The editor's other Control and
    /// Option chords that edit are commands — a deletion forward or by the
    /// word, a kill, a yank, a transpose — each a step of its own, as Delete,
    /// a word's deletion and a paste measured (the kill, yank and transpose
    /// unmeasured). Ctrl-O's newline joins a run without continuing it (see
    /// ``handleKeyEvent(_:)``).
    private static func isTyping(_ event: KeyEvent) -> Bool {
        if event.alt, !event.ctrl, case .tab = event.key { return true }
        guard !event.ctrl, !event.alt else { return false }
        switch event.key {
        case .character, .space, .enter, .backspace: return true
        default: return false
        }
    }

    /// Every key but the Command-key stand-ins
    /// (``standInCommand(for:)``).
    private func handleEditingKey(_ event: KeyEvent) -> Bool {
        // Ctrl-F opens the find bar where there is one: passed on before the
        // selection is touched, as an unbound chord is.
        if isFindChord(event, on: ["f", "F"]) { return false }
        // What the content type turns away goes no further, and leaves the
        // selection be: it is consumed, with a ring of the bell.
        guard let event = admitted(event) else { return true }
        // Shift with a motion key selects, and a plain Left or Right lands at
        // the selection's edge (`TextEditorHandler+KeyboardSelection.swift`).
        if handleSelectionKey(event) { return true }
        // Tab and Shift-Tab indent the selection's lines, where the editor
        // indents, so before the selection is typed over.
        if handleIndentationKey(event) { return true }
        // A selection, however it was made, is consumed by the next edit
        // (deleted or replaced), and dropped by any other key the editor has a
        // use for (``droppingSelection(for:_:)``).
        if let span = selectionRange {
            // Typed over, it gives what replaces it its first character's
            // attributes (B-ATTRED-16).
            if attributedSource != nil { holdTypingAttributes(over: span) }
            defer { attributedSource?.heldTypingAttributes = nil }
            if let handled = replace(removal(of: span), with: event) {
                return handled
            }
            if deletesSelection(event) {
                deleteSelection(span)
                return true
            }
        }
        // A block, likewise: its columns go from every row, and what is typed
        // goes in once, where its top-left corner was.
        if let block {
            if !event.ctrl, !event.alt, let handled = replace(removal(of: block), with: event.key) {
                return handled
            }
            if deletesSelection(event) {
                deleteBlock(block)
                return true
            }
        }
        return droppingSelection(for: event) { handleKeyAtCaret(event) }
    }

    /// Every key that is neither the selection's nor typed over it: the
    /// chords, the motions and the edits at the caret, and `false` for a key
    /// that is none of them.
    private func handleKeyAtCaret(_ event: KeyEvent) -> Bool {
        // Ctrl-modified keys map to the macOS/Emacs text-editing bindings (the
        // Cocoa `StandardKeyBinding.dict`), and Option-B / Option-F to
        // readline's word motions. Ctrl+letter arrives as
        // `.character(letter, ctrl: true)`; Ctrl-H / Ctrl-I / Ctrl-M are
        // pre-parsed to Backspace / Tab / Enter and handled below. An unbound
        // Control chord propagates.
        if event.ctrl || event.alt, case .character = event.key {
            if let command = editingCommand(for: event) {
                perform(command)
                return true
            }
            if event.ctrl { return false }
        }
        // Option/Alt-modified keys map to word-wise motion and deletion.
        if event.alt, handleAltKey(event) {
            return true
        }

        return handleBaseKey(event)
    }

    /// Whether `event` is a modified key that deletes, and so with a selection
    /// deletes the selection, as plain Backspace and Delete do: Option-Backspace
    /// and Option-Delete, the word's deletions, and Ctrl-D, the Delete key's
    /// chord. A field does the same (`TextFieldHandler.deleteWordBackward()`),
    /// as an `NSTextView` does. Not Ctrl-K, Ctrl-U or Ctrl-W: the kills are
    /// documented as acting at the caret, and the selection goes first.
    private func deletesSelection(_ event: KeyEvent) -> Bool {
        if event.alt, !event.ctrl {
            switch event.key {
            case .backspace, .delete: return true
            default: break
            }
        }
        return editingCommand(for: event) == .deleteForward
    }

    // A flat key table; splitting it further would fragment the mapping
    // without simplifying it. Block form keeps the doc comment adjacent to
    // the declaration.
    // swiftlint:disable cyclomatic_complexity
    /// Handles the unmodified navigation and editing keys.
    private func handleBaseKey(_ event: KeyEvent) -> Bool {
        switch event.key {
        case .character(let character):
            // A ctrl chord never reaches here (dispatched above); an unbound alt
            // chord must not type its letter.
            guard !event.alt, character.isTypedText else { return false }
            insert(String(character))
        case .space:
            insert(" ")
        case .enter:
            insertNewline()
        case .backspace:
            deleteBackward()
        case .delete:
            deleteForward()
        case .left:
            moveLeft()
        case .right:
            moveRight()
        case .up:
            moveVertical(by: -1)
        case .down:
            moveVertical(by: 1)
        case .home:
            // Mac convention: Home/End move to the start/end of the whole field
            // (the document), not the current line — Ctrl-A / Ctrl-E do lines.
            moveToStartOfDocument()
        case .end:
            moveToEndOfDocument()
        case .pageUp:
            movePage(by: -1)
        case .pageDown:
            movePage(by: 1)
        case .paste(let string):
            insert(string)
        default:
            return false
        }
        return true
    }
    // swiftlint:enable cyclomatic_complexity

    /// The command an Emacs chord names in the editor, from
    /// ``TextEditingCommand``, the table every text control shares: a
    /// Ctrl+letter chord (the Emacs-style Cocoa bindings), or Option-B or
    /// Option-F. Control is read first, so Option-Ctrl-B is Ctrl-B, back a
    /// character. `nil` for any other key.
    ///
    /// The key handling acts on this answer, so the input dispatcher's
    /// question about a chord (``givesWayToKeyboardShortcut(_:)``) gets the
    /// same one.
    func editingCommand(for event: KeyEvent) -> TextEditingCommand? {
        guard case .character(let character) = event.key else { return nil }
        if isFindChord(event, on: ["f", "F"]) { return nil }
        if event.ctrl { return TextEditingCommand(control: character, alt: event.alt) }
        if event.alt { return TextEditingCommand(option: character, shift: event.shift) }
        return nil
    }

    /// Carries out an Emacs-chord command on the editor's lines. The editor
    /// has every line a command can name, so it carries out all of them.
    ///
    /// The Shift forms of the word motions select, as Shift-Option-←/→ do,
    /// before a command is read (``handleSelectionKey(_:)``); one that reaches
    /// here, where Shift was not reported, moves as the plain one does.
    private func perform(_ command: TextEditingCommand) {
        switch command {
        case .moveToStartOfLine: moveToStartOfLine()
        case .moveToEndOfLine: moveToEndOfLine()
        case .moveBackward: moveLeft()
        case .moveForward: moveRight()
        case .moveToPreviousLine: moveVertical(by: -1)
        case .moveToNextLine: moveVertical(by: 1)
        case .deleteForward: deleteForward()
        case .killToEndOfLine: killToEndOfLine()
        case .yank: yank()
        case .transpose: transpose()
        case .openLine: openLine()
        case .selectAll: selectAll()
        case .moveWordBackward, .moveWordBackwardAndModifySelection: moveWordLeft()
        case .moveWordForward, .moveWordForwardAndModifySelection: moveWordRight()
        }
    }

    /// Handles an Option/Alt chord on a key that is not a letter: word-wise
    /// motion and deletion, and a literal tab. Returns `false` for an unbound
    /// chord so it can propagate.
    private func handleAltKey(_ event: KeyEvent) -> Bool {
        switch event.key {
        case .tab:
            // Plain Tab moves focus; Option-Tab types a literal tab, since a
            // multi-line editor legitimately needs tab characters.
            // Option-Shift-Tab (shift unchecked here) does the same: the
            // modifier superset shouldn't surprise, and macOS has no
            // established binding for it in plain-text editing.
            insert("\t")
        case .left:
            moveWordLeft()
        case .right:
            moveWordRight()
        case .backspace:
            deleteWordBackward()
        case .delete:
            deleteWordForward()
        default:
            return false
        }
        return true
    }

    // MARK: - Editing

    /// Inserts a string at the cursor, or in place of what `removal` takes
    /// out, in the one write (``TextEditorRemoval``), splitting into multiple
    /// lines on any line break.
    ///
    /// A terminal transmits a pasted line break the same way it transmits the
    /// Enter key — as CR (0x0D) — and clipboard content can carry CRLF, whose
    /// `\r\n` is a single Swift `Character`. Splitting on `"\n"` alone matched
    /// neither, so a multi-line paste collapsed onto one row with literal
    /// carriage returns baked into the bound string. Normalise every
    /// convention (CRLF, lone CR, lone LF) to `\n` before splitting.
    func insert(_ string: String, over removal: TextEditorRemoval? = nil) {
        let saved = watchForRefusedWrite()
        defer { restoreCaretIfRefused(saved) }
        insertWithoutRestore(string, over: removal)
    }

    private func insertWithoutRestore(_ string: String, over removal: TextEditorRemoval?) {
        let inserted = Self.insertedLines(of: string)
        guard !inserted.isEmpty else {
            if let removal { remove(removal) }
            return
        }
        let caret = removal?.caret ?? cursor
        if removal != nil { clearSelection() }
        placeCaret(after: inserted, following: readLines()[caret.line].characters(in: 0..<caret.column), at: caret)
        writeReplacing((removal?.replacements ?? []) + [TextEditorReplacement(from: caret, to: caret, with: inserted)])
        syncDesiredColumn()
    }

    /// `string` as the lines an insertion of it puts in, or none where it has
    /// nothing to insert (``isInsertable(_:)``).
    static func insertedLines(of string: String) -> [TextCharacters] {
        // Character-level: CRLF is ONE Character, so both it and a lone CR
        // compare directly. (No Foundation here, deliberately.)
        // Filter out control scalars (Cc), preserving \r, \n, and \t.
        var normalized = ""
        normalized.reserveCapacity(string.count)
        for character in string where Self.isInsertable(character) {
            normalized.append(character == "\r\n" || character == "\r" ? "\n" : character)
        }
        guard !normalized.isEmpty else { return [] }
        return normalized.split(separator: "\n", omittingEmptySubsequences: false).map { TextCharacters($0) }
    }

    /// Puts the caret after `inserted`, put in at `position`, where `before`
    /// is what its line has before it.
    ///
    /// The caret's column is as the string has the characters before it: a
    /// combining mark, a vowel sign or a skin-tone modifier typed or pasted
    /// merges into the character before it, and an array that kept it apart
    /// put the caret a column late. The lines themselves are written as their
    /// strings' characters (``EditorLayout/segmented(_:)``).
    func placeCaret(after inserted: [TextCharacters], following before: TextCharacters, at position: TextEditorPosition) {
        let last = inserted[inserted.count - 1]
        cursorLine = position.line + inserted.count - 1
        cursorColumn = inserted.count == 1 ? EditorLayout.segmented(before + last).count : last.count
    }

    /// Splits the line at the cursor, or where `removal` leaves it, in the one
    /// write.
    func insertNewline(over removal: TextEditorRemoval? = nil) {
        let caret = removal?.caret ?? cursor
        if removal != nil { clearSelection() }
        // Where the editor indents, the new line starts as indented as this.
        let indentation = carriedIndentation(of: readLines()[caret.line], breakingAt: caret.column)
        cursor = TextEditorPosition(line: caret.line + 1, column: indentation.count)
        desiredColumn = 0
        writeReplacing(
            (removal?.replacements ?? []) + [TextEditorReplacement(from: caret, to: caret, with: [[], indentation])])
        if !indentation.isEmpty { syncDesiredColumn() }
    }

    /// Deletes the character before the cursor, joining with the previous line
    /// at column 0.
    private func deleteBackward() {
        let end = cursor
        if cursorColumn > 0 {
            cursorColumn -= 1
        } else if cursorLine > 0 {
            cursorLine -= 1
            cursorColumn = readLines()[cursorLine].count
        } else {
            return
        }
        writeReplacing([TextEditorReplacement(from: cursor, to: end)])
        syncDesiredColumn()
    }

    /// Deletes the character at the cursor, joining with the next line at the
    /// line end.
    private func deleteForward() {
        let (length, count) = (readLines()[cursorLine].count, lineCount)
        let end: TextEditorPosition
        if cursorColumn < length {
            end = TextEditorPosition(line: cursorLine, column: cursorColumn + 1)
        } else if cursorLine < count - 1 {
            end = TextEditorPosition(line: cursorLine + 1, column: 0)
        } else {
            return
        }
        writeReplacing([TextEditorReplacement(from: cursor, to: end)])
        syncDesiredColumn()
    }

    func moveLeft() {
        if cursorColumn > 0 {
            cursorColumn -= 1
        } else if cursorLine > 0 {
            cursorLine -= 1
            cursorColumn = readLines()[cursorLine].count
        }
        syncDesiredColumn()
    }

    func moveRight() {
        let lines = readLines()
        if cursorColumn < lines[cursorLine].count {
            cursorColumn += 1
        } else if cursorLine < lines.count - 1 {
            cursorLine += 1
            cursorColumn = 0
        }
        syncDesiredColumn()
    }

    /// Moves the cursor up/down a line, preserving the desired column where the
    /// target line is long enough. Up from the first line goes to the start of
    /// the text, and Down from the last to its end, as over rows
    /// (``moveByRows(_:in:pastTheEnds:)``).
    func moveVertical(by delta: Int) {
        if let rows = wrappedRows() {
            moveByRows(delta, in: rows, pastTheEnds: true)
            return
        }
        let lines = displayLines()
        let target = cursorLine + delta
        guard target >= 0, target < lines.count else {
            cursorLine = target < 0 ? 0 : lines.count - 1
            cursorColumn = target < 0 ? 0 : readLines()[cursorLine].count
            syncDesiredColumn()
            return
        }
        cursorLine = target
        cursorColumn = characterIndex(atColumn: desiredColumn, inLine: target)
    }

    /// Moves the cursor up/down a screenful (Page Up / Page Down, Ctrl-V).
    func movePage(by pages: Int) {
        let step = max(1, viewportHeight - 1)
        if let rows = wrappedRows() {
            moveByRows(pages * step, in: rows, pastTheEnds: false)
            return
        }
        // A screenful of rows, a paragraph's blank rows among them.
        let rows = sidewaysRows()
        let target = rows.placement(ofRow: rows.row(ofLine: cursorLine) + pages * step).line
        cursorLine = target
        cursorColumn = characterIndex(atColumn: desiredColumn, inLine: target)
    }

    // MARK: - Line / document motion

    private func moveToStartOfLine() {
        cursorColumn = 0
        desiredColumn = 0
    }

    private func moveToEndOfLine() {
        cursorColumn = readLines()[cursorLine].count
        syncDesiredColumn()
    }

    func moveToStartOfDocument() {
        cursorLine = 0
        cursorColumn = 0
        desiredColumn = 0
    }

    func moveToEndOfDocument() {
        let lines = readLines()
        cursorLine = lines.count - 1
        cursorColumn = lines[cursorLine].count
        syncDesiredColumn()
    }

    // MARK: - Word motion

    /// The column to the left of `column` at the previous word boundary.
    /// See ``WordBoundary``, which `TextField` shares — the two used to
    /// disagree about the underscore. One column, where the text is hidden
    /// (``isSecure``), as a secure field's word motion goes.
    private func wordBoundaryLeft(_ line: TextCharacters, from column: Int) -> Int {
        isSecure ? max(0, column - 1) : WordBoundary.previous(in: line, from: column)
    }

    /// The column to the right of `column` at the next word boundary, or the
    /// next column where the text is hidden.
    private func wordBoundaryRight(_ line: TextCharacters, from column: Int) -> Int {
        isSecure ? min(line.count, column + 1) : WordBoundary.next(in: line, from: column)
    }

    func moveWordLeft() {
        if cursorColumn == 0 {
            moveLeft()  // cross to the end of the previous line
            return
        }
        cursorColumn = wordBoundaryLeft(readLines()[cursorLine], from: cursorColumn)
        syncDesiredColumn()
    }

    func moveWordRight() {
        let line = readLines()[cursorLine]
        if cursorColumn >= line.count {
            moveRight()  // cross to the start of the next line
            return
        }
        cursorColumn = wordBoundaryRight(line, from: cursorColumn)
        syncDesiredColumn()
    }

    private func deleteWordBackward() {
        if cursorColumn == 0 {
            deleteBackward()  // join with the previous line
            return
        }
        let end = cursorColumn
        cursorColumn = wordBoundaryLeft(readLines()[cursorLine], from: end)
        writeReplacing([TextEditorReplacement(line: cursorLine, columns: cursorColumn..<end)])
        syncDesiredColumn()
    }

    private func deleteWordForward() {
        let lines = readLines()
        if cursorColumn >= lines[cursorLine].count {
            deleteForward()  // pull up the next line
            return
        }
        let target = wordBoundaryRight(lines[cursorLine], from: cursorColumn)
        writeReplacing([TextEditorReplacement(line: cursorLine, columns: cursorColumn..<target)])
        syncDesiredColumn()
    }

    // MARK: - Kill / yank / transpose / open

    /// Ctrl-K: kills from the cursor to the end of the line into the kill ring;
    /// at the end of a line it kills the newline (joining the next line).
    private func killToEndOfLine() {
        let lines = readLines()
        let line = lines[cursorLine]
        if cursorColumn < line.count {
            // Hidden text is deleted, and none of it kept (``isSecure``).
            if !isSecure { killRing = line.string(in: cursorColumn..<line.count) }
            writeReplacing([TextEditorReplacement(line: cursorLine, columns: cursorColumn..<line.count)])
        } else if cursorLine < lines.count - 1 {
            if !isSecure { killRing = "\n" }
            writeReplacing([TextEditorReplacement(from: cursor, to: TextEditorPosition(line: cursorLine + 1, column: 0))])
        }
        syncDesiredColumn()
    }

    /// Ctrl-Y: inserts the most recently killed text at the cursor.
    func yank() {
        guard !killRing.isEmpty else { return }
        insert(killRing)
    }

    /// Ctrl-T: transposes the two characters around the cursor and steps
    /// forward; at the end of a line it transposes the last two characters.
    /// The swap itself is ``TextEditingCommand/transpose(in:at:)``.
    private func transpose() {
        var line = readLines()[cursorLine]
        guard let column = TextEditingCommand.transpose(in: &line, at: cursorColumn)
        else { return }
        // The two characters swapped, which end where the caret steps to.
        let swapped = (column - 2)..<column
        cursorColumn = column
        writeReplacing([TextEditorReplacement(line: cursorLine, columns: swapped, with: line.characters(in: swapped))])
        syncDesiredColumn()
    }

    /// Ctrl-O: splits the line at the cursor but leaves the cursor in place, so
    /// the text after it opens onto a new line below.
    private func openLine() {
        guard textContentType?.isAllowed("\n") ?? true else {
            bell?.ring()
            return
        }
        writeReplacing([TextEditorReplacement(from: cursor, to: cursor, with: [[], []])])
    }
}

// Its bar drawn over the text follows the pointer — see the protocol.
extension TextEditorHandler: ScrollIndicatorPointerTracking {}

// MARK: - Leaving the screen

extension TextEditorHandler: StateStorageDeparting {
    // Probe: `Tools/SwiftUIProbes/TextEditor undo after it leaves (FB4)/`;
    // bonsai's M4 feedback, item 2.
    /// The editor is no longer drawn, and its steps stay in the app's undo
    /// manager, keeping it, so an undo restores the text through the binding,
    /// which may well outlive the editor — a pane hidden in a split view — as
    /// SwiftUI's `TextEditor`'s steps stay in the window's undo manager after
    /// it leaves the window, and restore the text it was bound to (measured on
    /// macOS 15.8). It lets go of the layout, which only a
    /// drawn editor reads, and is asked as each frame ends whether its steps
    /// still mean something (``keepsStepsOffScreen()``).
    ///
    /// A field's steps leave with it (`TextFieldHandler`).
    func storageDidDrop() {
        isOffScreen = true
        cachedLayout = nil
        layoutBeforeAppEdit = nil
        cachedDisplayLayout = nil
        guard undoManager != nil, !undoHistory.allMarks.isEmpty else { return }
        departedUndoSteps?.keep(self)
    }
}
