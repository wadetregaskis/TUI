//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditor.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - TextEditor

// The owner's ruling EDITOR-UNDO (2026-12-06): undo and the app's writes;
// Deliberate deviations T18.
// The owner's ruling A-DISED-1 (2026-11-19): a disabled editor fades everything
// it draws; Deliberate deviations T13.
// The owner's ruling O-28 (a) (2026-11-22): the selection moves through the
// app's change.
// The owner's ruling EDITOR-FOLLOW (a) (2026-12-06): the editor follows a caret
// the app's change carries off the screen; Deliberate deviations T17.
/// A control for editing multi-line text, mirroring SwiftUI's `TextEditor`.
///
/// It fills the space it is given and edits the bound string in place. When
/// focused it shows a block cursor. The key bindings follow the macOS text
/// system (Cocoa's `StandardKeyBinding.dict`), so the usual navigation,
/// Emacs-style control chords, and word-wise Option chords all apply:
///
/// | Key | Action |
/// |-----|--------|
/// | Any printable | Insert at the cursor |
/// | Enter | Split the line (insert a newline) |
/// | Backspace / Delete | Delete before / at the cursor (join lines at edges) |
/// | Left / Right | Move by a character, wrapping across lines |
/// | Up / Down | Move by a row, keeping the column where possible; from the first row to the start, from the last to the end |
/// | Home / End | Start / end of the whole field (the document) |
/// | Page Up / Down | Move a screenful up / down |
/// | Ctrl-A / Ctrl-E | Start / end of the current line (the whole paragraph, however many rows it wraps over) |
/// | Option-Ctrl-A | Select the whole document |
/// | Ctrl-B / Ctrl-F | Back / forward one character |
/// | Ctrl-P / Ctrl-N | Previous / next row |
/// | Ctrl-D | Delete forward (the selection, if there is one) |
/// | Ctrl-K | Kill to end of line (yank with Ctrl-Y) |
/// | Ctrl-U | Kill to start of line, as readline's `unix-line-discard` (yank with Ctrl-Y) |
/// | Ctrl-W | Kill the word before the cursor, as readline's `unix-word-rubout` (yank with Ctrl-Y) |
/// | Ctrl-Y | Yank the last kill |
/// | Ctrl-T | Transpose the two characters around the cursor |
/// | Ctrl-O | Open a new line after the cursor |
/// | Ctrl-V | Paste |
/// | Ctrl-C / Ctrl-X | Copy / cut the selection (with nothing selected, the key passes on) |
/// | Ctrl-Z | Undo the last change |
/// | Ctrl-Shift-Z | Redo, where the terminal tells it from Ctrl-Z (the kitty keyboard protocol) |
/// | Option-← / → | Move by a word |
/// | Option-B / F | Move by a word (Emacs) |
/// | Option-Backspace / Delete | Delete the word before / after the cursor (the selection, if there is one) |
/// | Option-Tab | Insert a literal tab (plain Tab moves focus) |
/// | Tab / Shift-Tab | Indent / outdent the line or the selected lines, where ``View/textEditorIndentation(_:)`` asks; Return then keeps the line's indentation |
///
/// ``TextField`` and ``SecureField`` read the Emacs chords from the same
/// table, and they differ where a field is one line with a keyboard selection.
/// There, Ctrl-U kills everything before the caret, and Ctrl-O, Ctrl-P and Ctrl-N do nothing. Ctrl-D
/// deletes the selection in both, as Delete does, and so do Option-Backspace and
/// Option-Delete. Ctrl-Y replaces a field's selection, where the editor drops
/// its selection before the other Emacs chords and acts at the cursor. A field
/// reads Option first, so Option-Ctrl-B and F move by a word in a field and by
/// a character here.
///
/// Ctrl-C, Ctrl-X, Ctrl-V and Ctrl-Z stand in for ⌘C, ⌘X, ⌘V and ⌘Z, which a
/// terminal app never receives, as they do in a field. Copy and cut act on the
/// selection; with nothing selected they pass the key on, so an app's ⌘C or ⌘X
/// fires, or `QuitShortcut.ctrlC` quits. Ctrl-V pastes the clipboard over the
/// selection, and the terminal's own paste arrives as well. Each change is registered with the app's
/// undo manager (``EnvironmentValues/undoManager``), so Ctrl-minus and the
/// status bar's "undo" take it back from anywhere, and Ctrl-Z is the app's
/// undo, as ⌘Z is a window's on macOS. Each event's changes are one step there;
/// outside a running app Ctrl-Z takes back one key's change at a time from the
/// editor's own history, from the last 50. The steps stay in the undo manager
/// after the editor leaves the screen — a pane a split view hides — and undo
/// restores the text through the binding, as SwiftUI's editor's steps stay in
/// the window's.
///
/// Undo steps back through time, and never brings back a text that never was.
/// When the app writes the bound text, the write is one of four things
/// (`Transaction/preservesTextUndo` has an example of each): an `onChange`
/// rewriting the person's edit is folded into it, so undo gives back the
/// text before the key; a write for
/// which the app registered a step of its own with `\.undoManager` in that
/// update is that step, undone before the person's; a write under
/// `Transaction.preservesTextUndo` keeps the steps, moved around it; and any
/// other write is a barrier undo and redo stop at. SwiftUI's editor differs:
/// it keeps its steps unmoved through any write, and undoes the wrong text or
/// ends the app.
///
/// An app's own keyboard shortcut beats most of the Emacs chords. Under the
/// default ``EnvironmentValues/commandKey`` a SwiftUI ⌘ shortcut arrives as a
/// Control chord, so `.keyboardShortcut("f")` (Find) is Ctrl-F, and the editor
/// gives the chord up: the shortcut fires and the editor does nothing. The same
/// goes for Option-B and Option-F, where ⌘B and ⌘F arrive under
/// `.commandKey(.option)`. Ctrl-A and Ctrl-E keep the key, because Home and End
/// go to the ends of the document here and leave them the only keys for the
/// ends of a line, and so does Option-Ctrl-A, the only way to select
/// everything, and so do copy, cut and undo. See <doc:KeyboardShortcuts>.
///
/// Literal tabs are laid out against tab *stops* — by default every 4 columns
/// (a tab advances to the next multiple of 4, so its visual width varies),
/// matching how the macOS text system, terminals and code editors treat tabs.
/// Configure the interval, or switch to a constant advance, for a subtree with
/// ``View/tabWidth(_:)``:
///
/// ```swift
/// TextEditor(text: $source)
///     .tabWidth(.periodic(8))   // classic terminal stops
/// // or .tabWidth(.fixed(2))    // every tab exactly two cells
/// ```
///
/// > Note: Option chords require the terminal to *send* Option as Meta
/// > (`ESC` + key). Terminal.app ships with **Use Option as Meta Key**
/// > disabled — enable it in Settings → Profiles → Keyboard (iTerm2: set the
/// > Option key to "Esc+"). Without it the terminal sends the plain key —
/// > Option-Tab arrives byte-identical to Tab, so focus moves; TUI never
/// > sees the modifier.
///
/// ```swift
/// @State private var notes = ""
/// TextEditor(text: $notes)
///     .frame(height: 6)
/// ```
///
/// It renders with a subtle field background by default so it reads as a text
/// field (like ``TextField``), not a box; add `.border()` for a boxed look. A
/// vertical scroll indicator appears in the trailing column when the text is
/// taller than the view, so it's clear there's content out of view.
///
/// The text is drawn in the ``View/foregroundStyle(_:)-(S)`` in force, as
/// SwiftUI's is, or the palette's foreground; a gradient or other paint gives
/// its one representative colour. In an editor over an `AttributedString`, a
/// run's own `foregroundColor` wins over it, as in a ``Text`` of the value. The
/// selection, the caret and the find bar's matches keep their own colours, and
/// a disabled editor draws its text in the palette's tertiary tier, as a
/// disabled ``TextField`` draws its own.
///
/// **A disabled editor fades everything it draws** — a deliberate deviation
/// from SwiftUI, whose disabled `TextEditor` fades nothing (see
/// <doc:DifferencesFromSwiftUI>). A run with colours of its own, in an editor
/// over an `AttributedString` or one with highlighting, keeps its hue, faded
/// toward the page as a disabled `Slider`'s accent is: its ink, its
/// background and its lines' colours. A terminal draws no greyed-out chrome,
/// so the text is what says the editor is off, and runs left at full strength
/// read as live. Enabled again, they are drawn as stated.
///
/// Long lines **wrap** at the editor's width, as SwiftUI's do, by the macOS
/// text system's rules: a row breaks
/// after a run of spaces or a tab, which hangs at the end of the row it breaks,
/// or between the characters of a word too long for a row, and a tab's stop is
/// counted from the start of its row. The last cell of a row is kept for the
/// caret, so text wraps one cell short of the edge — a vertical ``TextField``
/// wraps the same way. Up and Down, Ctrl-P and Ctrl-N, and Page Up and Page
/// Down move by rows, keeping the caret's column through short ones; Up from
/// the first row goes to the start of the text and Down from the last to its
/// end, as an `NSTextView`'s do. The view scrolls vertically, by rows, to follow
/// the caret. Where a wrap would break up columns — code, a log, a table in
/// plain text — ``View/textEditorWrapsLines(_:)`` with `false` keeps each line
/// on one row and scrolls sideways to follow the caret instead, as many terminal
/// editors do, with a horizontal scroll bar where a line is wider than the
/// editor; Up and Down then move by lines, and past the first or last go to the
/// text's start or end.
///
/// ## Text the app changes
///
/// When the app changes the bound text — lines appended to a log, another
/// user's edit synced in, a reformat — the selection moves through the change
/// as an `NSTextView`'s does: a change before it shifts it, one after it
/// leaves it, and one that touches it leaves a caret at the end of the text
/// put in, so a text replaced whole leaves a caret at its end. The change is
/// what lies between the old and new texts' common start and end. A selection
/// the app writes in the same update wins. SwiftUI's `TextEditor(text:)` puts the
/// caret at the end on any change, and with a selection binding keeps the
/// selection's numbers, trapping where they no longer fit: a deliberate
/// deviation.
///
/// The editor keeps its top line through the app's change, and **follows a
/// caret the change carries off the screen**, as it follows the caret after
/// anything but the wheel, so a log whose caret sits at its end keeps its tail
/// in view. An `NSTextView`, and SwiftUI's `TextEditor` over it, never move the
/// scroll on the app's change: a deliberate deviation (see
/// <doc:DifferencesFromSwiftUI>).
///
/// ## The selection and the caret where the terminal decides the colours
///
/// A selection is a tint of the palette's accent over the editor's well, and a
/// block caret is the caret's own colour with the character punched out of it.
/// Where the palette names colours the terminal decides — its own foreground or
/// background, or one of its sixteen slots — and the terminal has not said what
/// it paints for them, there is no tint between them to draw. Selected cells
/// then draw in **reverse video**, exchanging the cell's own ink and field, and
/// a block caret flips whatever the cell under it does: a plain cell is
/// reversed, a cell already reversed by the selection is drawn plain. A
/// blinking caret alternates the two; a pulsing one holds. A bar or underscore
/// caret is unaffected, as is a palette that states ordinary colours, on any
/// terminal. ``TextField`` draws the same way.
public struct TextEditor {
    let text: EditorTextBinding
    var focusID: String?
    var isDisabled: Bool

    /// The app's selection binding, as the editor reads and writes it, or
    /// `nil` for none.
    var selection: _TextSelectionChannel?

    /// The bindings of an editor made over an `AttributedString`, or `nil`
    /// for one over a `String`; ``text`` is then a binding over the
    /// characters of its value.
    var attributed: AttributedTextBinding?

    /// The app's selection binding of an editor bound to a ``TextBuffer``,
    /// or `nil` for none (`TextEditor+TextBuffer.swift`).
    var bufferSelection: Binding<TextBufferSelection>?

    /// Creates a text editor over a string binding.
    ///
    /// - Parameter text: The multi-line text to edit.
    public init(text: Binding<String>) {
        self.text = .string(text)
        self.focusID = nil
        self.isDisabled = false
    }

    /// Creates a plain text editor that captures the current selection —
    /// mirrors SwiftUI's `init(text:selection:)`.
    ///
    /// The editor writes its caret and selection to `selection` as they move,
    /// and a selection the app writes moves them. An editor selects one range,
    /// so a multiple selection selects its first. Text the app writes without
    /// a selection carries the editor's through the change, as described
    /// under "Text the app changes" above, and the binding is told at the
    /// next key or click.
    ///
    /// - Parameters:
    ///   - text: The multi-line text to edit.
    ///   - selection: The current selection.
    public init(text: Binding<String>, selection: Binding<TextSelection?>) {
        self.init(text: text)
        self.selection = _TextSelectionChannel(selection, text: text)
    }

    @Environment(\.textEditorStyle) private var style
    @Environment(\.findNavigator) private var find
    /// Why the editor's text is hidden, if it is: hidden text has no find bar,
    /// whose matches would light up where a word is (``findIsOff``).
    @Environment(\.effectiveRedactionReasons) private var redaction
    /// The app's shortcuts, and the focus they are scoped by: an app's own Find
    /// takes the find bar's keys (``appShortcutTakes(_:)``).
    @Environment(\.keyboardShortcutRegistry) private var shortcuts
    @Environment(\.focusManager) private var focusManager

    /// Whether the find bar is up when no ``View/findNavigator(isPresented:)``
    /// says: the editor's own Ctrl-F presents it.
    @State private var isFindShownLocally = false
    @State private var findQuery = ""
    @State private var findReplacement = ""
    @State private var findMatch = 0
    @State private var findOptions = FindOptions()
    /// The find bar's matches, found once for a query and a text, and carried
    /// through the editor's edits (``FindMatchCache``).
    @State private var findCache = FindMatchCache()
    /// Where the editor's context menu finds its handler — see ``TextField``.
    @State private var menuTarget = TextEditingMenuTarget()

    /// The views that make up this one.
    @ViewBuilder @MainActor public var body: some View {
        // The two built-in styles are drawn by the core, which reads which one
        // is in force; a custom style draws its body in the editor's place.
        if style is AutomaticTextEditorStyle || style is PlainTextEditorStyle {
            let presented = isFindPresented
            VStack(alignment: .leading, spacing: 0) {
                if presented {
                    _FindBar(
                        text: text, searched: { searchedText() }, query: $findQuery,
                        replacement: $findReplacement, current: $findMatch,
                        options: $findOptions, supportsReplace: !find.isReplaceDisabled && !isDisabled,
                        menuTarget: menuTarget, cache: findCache,
                        select: { selectMatch($1, of: $0) }, selected: { selectedMatch(in: $0) },
                        close: { setFindPresented(false) })
                    // A blank row between the bar and the text, as a Mac's
                    // find bar has a rule: without it the last field ran
                    // into the text's background.
                    .padding(.bottom, 1)
                }
                _TextEditorCore(
                    text: text, focusID: focusID, isDisabled: isDisabled,
                    selection: selection, bufferSelection: bufferSelection, menuTarget: menuTarget, attributed: attributed,
                    opensFindOnControlF: !findIsOff,
                    // Every match tinted while the bar is up, the current one
                    // selected over it, as macOS's find bar marks them.
                    find: presented ? FindRequest(query: findQuery, options: findOptions, cache: findCache) : nil
                ).textEditingMenu(menuTarget, isDisabled: isDisabled)
            }
            .onKeyPress(keys: ["f", "F", "g", "G"]) { press in
                // ⌘F and ⌘G, as Control chords (decisions B81): Ctrl-F presents
                // the find bar; Ctrl-G finds the next match, bar up or not, and
                // Shift-Ctrl-G the previous one where the terminal tells Shift
                // apart (the kitty protocol; elsewhere it is Ctrl-G). With no
                // query yet, Ctrl-G presents the bar.
                guard press.modifiers.contains(.control), press.modifiers.isDisjoint(with: [.option, .command]),
                    !findIsOff,
                    !appShortcutTakes(press)
                else { return .ignored }
                if press.key == "f" || press.key == "F" || findQuery.isEmpty {
                    setFindPresented(true)
                } else {
                    stepFind(by: press.modifiers.contains(.shift) || press.key == "G" ? -1 : 1)
                }
                return .handled
            }
            // The Edit menu's Find… and Find Next are enabled while an editor
            // with a find bar has the focus, and only then (`TextFinding`).
            .focusedValue(\.textFinding, findIsOff ? nil : TextFinding())
            .paintingScrollContentBackground()
        } else {
            style.makeAnyBody(configuration: TextEditorStyleConfiguration())
                .disabled(isDisabled)
        }
    }
}
extension TextEditor: View {}

// MARK: - Find

@MainActor extension TextEditor {
    /// Whether the find bar is up: as the app's binding says, or as Ctrl-F and
    /// Done left it.
    private var isFindPresented: Bool {
        guard !findIsOff else { return false }
        return find.isPresented?.wrappedValue ?? isFindShownLocally
    }

    // The owner's ruling (2026-11-10): no find bar over redacted text.
    /// Whether the editor has no find bar: the app turned it off
    /// (``View/findDisabled(_:)``), or the text is hidden, where a match lit
    /// up would show where a word is.
    private var findIsOff: Bool { find.isFindDisabled || redaction.replacesContent }

    private func setFindPresented(_ presented: Bool) {
        if let binding = find.isPresented {
            binding.wrappedValue = presented
        } else {
            isFindShownLocally = presented
        }
    }

    /// Selects match `index` of `matches` in the editor, through its handler
    /// (``TextEditorHandler/select(characters:)``), which hands the selection
    /// to the app's binding of whichever kind; before the editor has drawn,
    /// in the app's `String` selection, if it has one.
    private func selectMatch(_ index: Int, of matches: FindMatchSet) {
        let handler = menuTarget.handler as? TextEditorHandler
        // A buffer's matches are selected by their bytes: its layout counts
        // no characters, and its selection binding counts bytes.
        if case .buffer(let buffer) = text.storage {
            let match = matches.matches[index]
            if let handler {
                handler.select(utf8: match)
            } else {
                bufferSelection?.wrappedValue = TextBufferSelection(
                    range: buffer.index(atUTF8Offset: match.lowerBound)..<buffer.index(atUTF8Offset: match.upperBound))
            }
            return
        }
        let offsets = matches.characterOffsets(of: index, layout: handler?.layout())
        if let handler {
            handler.select(characters: offsets)
        } else {
            selection?.write(offsets, text.storage.string, .automatic, WalkedCharacterOffsets())
        }
    }

    // H-80: two passes over the document on every evaluation of the bar.
    /// The text the find bar and Ctrl-G search: the app's. An attributed
    /// editor's is read through its handler's source, which keeps the
    /// characters of the value it last took or wrote, the very `String` its
    /// layout and the matches are of, and gives it again while the app's
    /// value is that one, in the same storage. Read through ``text``, it is a
    /// new `String` made of the whole value, which the matches' cache then
    /// told from its own byte for byte: two passes over the document on every
    /// evaluation of the bar. Read as the core's `layout(context:)`
    /// reads it for a measure. Before the editor has drawn, ``text``.
    private func searchedText() -> EditorStorage {
        if let attributed, let source = (menuTarget.handler as? TextEditorHandler)?.attributedSource {
            return .string(source.string(for: attributed.text.wrappedValue))
        }
        return (menuTarget.handler as? TextEditorHandler)?.native(text.storage) ?? text.storage
    }

    /// Whether an app shortcut is on `press`'s chord, and takes it from the
    /// find bar: Ctrl-F and Ctrl-G are ⌘F's and ⌘G's Control chords, and an
    /// app's own Find wins over the editor's, as a menu's key equivalent does
    /// on macOS and as the editor's other chords give way
    /// (``TextEditorHandler/givesWayToKeyboardShortcut(_:)``). Asked here
    /// because `onKeyPress` hears the key before the input chain asks the
    /// focused editor whether it gives way; asked the input chain's way, of
    /// the pane and section that have the focus.
    private func appShortcutTakes(_ press: KeyPress) -> Bool {
        guard let shortcuts else { return false }
        let event = KeyEvent(
            key: .character(press.key.character), ctrl: true, shift: press.modifiers.contains(.shift))
        return shortcuts.hasAppShortcut(
            for: event, activePane: focusManager?.activePaneID,
            reachesPage: !(focusManager?.activeSectionIsModal ?? false))
    }

    /// Selects the next (`delta` 1) or previous (-1) match of the query, wrapping:
    /// Ctrl-G's, with the bar up or not.
    private func stepFind(by delta: Int) {
        let first = findCache.matches(of: findQuery, options: findOptions, in: searchedText())
        let index = selectedMatch(in: first) ?? findMatch
        let matches = _FindBar.searched(for: delta, from: index, in: findCache) {
            findCache.matches(of: findQuery, options: findOptions, in: searchedText())
        }
        guard !matches.isEmpty else { return }
        findMatch = FindMatches.index(from: selectedMatch(in: matches) ?? findMatch, by: delta, among: matches.count)
        selectMatch(findMatch, of: matches)
    }

    // HUNT-EDITOR-WRITES: the stale match index after an app write.
    /// Which of `matches` the editor's selection is, where it is one: the
    /// current match, wherever an edit has moved it among the others since
    /// the bar or Ctrl-G stepped to it. The app's write of a line with a match
    /// above it carries the selection down a match, and the index the bar
    /// last stepped to then named the match before it: Return selected the
    /// match already selected again, the count said 2/4 of the third, and
    /// Replace replaced a match the person had not been shown
    /// Typing a match above it did the same. `nil`
    /// where the selection is no match, or the editor's layout is of another
    /// text than the matches', and the index last stepped to stands.
    private func selectedMatch(in matches: FindMatchSet) -> Int? {
        guard !matches.isEmpty, let handler = menuTarget.handler as? TextEditorHandler else { return nil }
        // The app's write carried first, as a key carries it: the bar asks
        // before the editor's render has.
        handler.followAppEdit()
        guard let span = handler.selectionRange else { return nil }
        let layout = handler.layout()
        guard layout.storage.hasSameBytes(as: matches.text) else { return nil }
        let bytes = layout.utf8Offset(of: span.start)..<layout.utf8Offset(of: span.end)
        let index = matches.matches.firstIndex(startingAtOrAfter: bytes.lowerBound)
        return index < matches.count && matches.matches[index] == bytes ? index : nil
    }
}

// MARK: - Modifiers

extension TextEditor {
    /// Disables editing. Disabled once, it stays disabled: as with
    /// `View.disabled(_:)`, a later `.disabled(false)` does not enable it again.
    public func disabled(_ disabled: Bool = true) -> TextEditor {
        var copy = self
        copy.isDisabled = isDisabled || disabled
        return copy
    }

    /// Sets a custom focus identifier.
    public func focusID(_ id: String) -> TextEditor {
        var copy = self
        copy.focusID = id
        return copy
    }
}

// MARK: - Internal Core

private enum TextEditorStateIndex {
    static let handler = 0
    static let focusID = 1
    /// A count written when a line on screen changed its highlighting, so
    /// the editor draws again (`TextEditor+Highlighting.swift`).
    static let highlights = 2
    /// A tracked value, not a box: the layout a measure makes before the
    /// handler exists (`TextEditor+FirstLayout.swift`). In the reserved
    /// table (`StateStorage.StateKey`), as tracked values of modifiers
    /// sharing the identity count from 0.
    static let firstLayout = -240
}

/// Renders the editor: a windowed view of the text with a block cursor,
/// scrolling to follow the cursor. Greedy on both axes.
struct _TextEditorCore: View, Renderable, Layoutable {
    let text: EditorTextBinding
    let focusID: String?
    let isDisabled: Bool
    var selection: _TextSelectionChannel?
    /// A buffer's selection binding (``TextEditor/bufferSelection``).
    var bufferSelection: Binding<TextBufferSelection>?
    /// Where the editor's context menu finds the handler.
    let menuTarget: TextEditingMenuTarget
    /// An attributed editor's bindings (``TextEditor/attributed``).
    var attributed: AttributedTextBinding?
    /// Whether the editor has a find bar for Ctrl-F to open
    /// (``TextEditorHandler/yieldsControlFToFind``).
    var opensFindOnControlF = false
    /// What the find bar is looking for, and where it keeps the matches,
    /// which the rows tint: `nil` while the bar is down.
    var find: FindRequest?
    /// Set on the copy a pulled editor draws its band with
    /// (`TextEditor+Pulled.swift`): the first row the band holds, which the
    /// editor draws from, with no bar and no wheel of its own, whatever it
    /// last scrolled itself to.
    var pulledTop: Int?

    private typealias StateIndex = TextEditorStateIndex

    /// The handler's slot, for the pull (`TextEditor+Pulled.swift`).
    static var handlerStateIndex: Int { StateIndex.handler }

    /// The first frame's layout's slot (`TextEditor+FirstLayout.swift`).
    static var firstLayoutStateIndex: Int { StateIndex.firstLayout }

    /// The focus id's slot (`TextEditor+Sideways.swift`).
    static var focusIDStateIndex: Int { StateIndex.focusID }

    /// The highlighting's slot (`TextEditor+Highlighting.swift`).
    static var highlightsStateIndex: Int { StateIndex.highlights }

    var body: Never {
        fatalError("_TextEditorCore renders via Renderable")
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let width = context.fillingWidth(proposal: proposal)
        // In a horizontal scroll view's content, which proposes its own height
        // (A-SCROLLFIT-2), asked how tall it would be with nothing to stop it:
        // the height it is offered, flexibly, so the measuring ladder reads it
        // as filling the view's height, as a `List` and a `Table` answer there.
        // Its rows' height instead, under the ladder's first rung, drew an
        // editor of 60 lines whole and had the view scroll it.
        if proposal.height == nil, context.hasExplicitHeight, context.environment.asksWholeContentWidth,
            NaturalExtent.isBudget(context.availableHeight)
        {
            return ViewSize(width: width, height: context.availableHeight, isWidthFlexible: true, isHeightFlexible: true)
        }
        // A wrapping editor is as tall as its rows at the width it is given.
        // Given no width — the ideal-width ask, whose answer is 0 as SwiftUI's
        // editor's is — it is as tall as its lines: wrapping at one cell would
        // lay out a row per character to answer a question about nothing.
        // Pulled, its rows' height, held (`TextEditor+Pulled.swift`).
        // Offered no height and not pulled, its rows' height too
        // (`answersNaturalHeight`).
        let isPulled = notePulled(context: context)
        if isPulled || answersNaturalHeight(proposal: proposal, context: context) {
            // Not pulled, with a row more for the horizontal bar it will draw,
            // or that row would come out of the text.
            let contentHeight =
                contentRowCount(width: width, context: context) + (isPulled ? 0 : naturalBarRows(width: width, context: context))
            return ViewSize(width: width, height: contentHeight, isWidthFlexible: true, isHeightFlexible: false)
        }
        // Its rows counted only where the answer reads them, and no further
        // than it reads: a measure that wrapped the whole text at the width
        // it was offered kept it wrapped there, beside the narrower width a
        // scroll bar leaves, which the render draws at.
        let available = max(1, context.availableHeight)
        let height = proposal.height ?? min(contentRowCount(width: width, context: context, upTo: available), available)
        return ViewSize(width: width, height: height, isWidthFlexible: true, isHeightFlexible: true)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Pulled, a band of its rows (`TextEditor+Pulled.swift`).
        if pulledTop == nil, let band = renderPulled(context: context) { return band }
        // Under `.scrollIndicatorPlacement(.overContent)`, the bar is beside
        // the text while the editor holds the focus: decided before the text is
        // wrapped, so the frame the focus arrives on wraps it narrower.
        let context = context.placingScrollIndicators(explicitFocusID: focusID, focusIDIndex: StateIndex.focusID)
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let palette = context.environment.palette
        let stateStorage = context.requiredStateStorage
        let width = max(1, context.availableWidth)
        let height = max(1, context.availableHeight)

        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context, explicitFocusID: focusID,
            defaultPrefix: "texteditor", propertyIndex: StateIndex.focusID)

        let handlerKey = StateStorage.StateKey(
            identity: context.identity, propertyIndex: StateIndex.handler)
        let handlerBox: StateBox<TextEditorHandler> = stateStorage.storage(
            for: handlerKey,
            default: TextEditorHandler(
                focusID: persistedFocusID, text: text, canBeFocused: !isDisabled,
                clipboard: context.environment.clipboardAccess))
        let handler = handlerBox.value
        handler.adopt(text: text, attributed: attributed, environment: context.environment)
        handler.canBeFocused = !isDisabled
        // Redacted, the editor hides its text as a SecureField does
        // (``TextEditorHandler/isSecure``).
        handler.hidingGlyph = Self.hidingGlyph(in: context)
        // A handler made just now draws the layout this frame's measures made.
        adoptFirstLayout(into: handler, context: context)
        menuTarget.handler = handler
        // The app's undo manager, which the editor's edits are registered with,
        // and where the editor leaves them when it goes away.
        handler.undoManager = context.environment.undoManager
        handler.departedUndoSteps = context.environment.departedUndoSteps
        handler.isOffScreen = false
        if !context.isMeasuring {
            // The first render pass is when the editor appeared, where a flash
            // of its bar on appearing starts.
            if handler.indicatorFlash.appearedAtNanos == nil {
                handler.indicatorFlash.noteAppearance(atNanos: context.environment.frameNowNanos)
            }
        }
        // The height a page key steps by is the one drawn, never a measure's
        // probe (as the wrap width and the scroll are, in `window`): a
        // container that measures by rendering, after the editor's real
        // render, left Page Down stepping by the probe's rows.
        if !context.isMeasuring { handler.viewportHeight = height }
        // Synced each render so the handler's vertical motion preserves the
        // same *visual* column the renderer draws the caret at.
        let tabWidth = context.environment.tabWidth
        handler.tabWidth = tabWidth
        handler.textContentType = context.environment.textContentType
        handler.bell = context.environment.terminalBell
        // The channel first: carrying the selection through an edit of the
        // app's asks it whether the app wrote a selection of its own too.
        (handler.selectionChannel, handler.bufferSelection) = (selection ?? handler.attributedSelectionChannel, bufferSelection)
        handler.clampCursor()
        // The app's write followed, after the caret, which a run of typing
        // the write was folded into goes on from; the steps behind a barrier
        // taken out of the manager.
        if !context.isMeasuring { handler.followAppWriteInHistory(drawnInPass: stateStorage.currentPass, under: context.environment.transaction) }
        handler.selectionAffinity = context.environment.textSelectionAffinity
        // The app's selection is taken by the render that draws it: a measure
        // moves no caret.
        if !context.isMeasuring { handler.exchangeSelectionWithApp(context: context) }

        FocusRegistration.register(
            context: context, handler: handler, focusID: persistedFocusID)
        let isFocused = FocusRegistration.isFocused(context: context, focusID: persistedFocusID)

        // A drag held above or below steps before the window follows.
        driveEdgeDrag(handler, context: context)
        // The lines as drawn, and the layout that keeps their cells.
        let drawnLayout = handler.displayLayout()
        let displayLines = drawnLayout.lines
        // Whether a bar is drawn over the text, for the pointer, rather than
        // beside it (`TextEditor+OverlaidIndicators.swift`): it takes no room.
        // Never while the editor holds the focus (`placingScrollIndicators`).
        let barOverText = context.environment.scrollIndicatorsOverlayContent
        handler.noteFind(opensOnControlF: opensFindOnControlF)
        handler.noteMarks(
            app: context.environment.textEditorMarks, find: handler.findMatches(for: find), environment: context.environment)
        let window = window(
            handler, layout: drawnLayout, width: width, height: height,
            drawingIn: context.isMeasuring ? nil : stateStorage.currentPass,
            barWidth: barOverText ? 0 : context.environment.scrollbarWidth, context: context)
        // The rows and columns of text, the bars' left out.
        let (contentWidth, textHeight) = (window.contentWidth, window.height)
        // The widths this frame asked for are the ones to keep (see
        // `EditorLayout.endFrame()`); a measure is not the end of a frame.
        // And where the caret is, for the run loop to park the terminal's cursor on.
        if !context.isMeasuring {
            handler.viewportHeight = textHeight
            endFrame(handler, context: context)
            handler.insertionPoint = handler.drawnInsertionPoint(
                column: window.caretColumn, rows: window.rows, width: contentWidth, height: textHeight)
            syncHighlighter(handler, window: window, height: textHeight, context: context)
            reportScrollPosition(handler, window: window, height: textHeight, context: context)
        }

        // A subtle field background so the editor reads as a text field (like
        // TextField's chrome) rather than plain text — no full box. Opt into the
        // boxed look with `.border()`. The palette's field surface keeps it
        // readable on light and dark palettes alike (the old fixed accent-dim
        // tint multiplied toward black — dark grey behind black text on Basic).
        // `.textEditorStyle(.plain)` draws no surface: the text sits on whatever
        // is behind the editor, as a plain text field's does.
        let fieldBackground: Color? = isDisabled || context.environment.textEditorStyle is PlainTextEditorStyle
            ? nil
            : (context.environment.surfaceBackground.map { palette.fieldBackground(on: $0) }
                ?? palette.fieldBackground).resolve(with: palette)

        // In the `.foregroundStyle(_:)` in force (``RowStyling/init(in:isDisabled:background:)``).
        let styling = RowStyling(in: context.environment, isDisabled: isDisabled, background: fieldBackground)

        // The caret, drawn only while focused — see `rowCaret(column:styling:background:context:)`.
        let caret = isFocused
            ? rowCaret(column: window.caretColumn, styling: styling, background: fieldBackground, context: context) : nil

        let rows =
            window.rows.map {
                renderWrappedRows(
                    $0, lines: displayLines, handler: handler, height: textHeight, tabWidth: tabWidth,
                    caret: caret, styling: styling)
            }
            ?? renderRows(
                drawnLayout, handler: handler, width: contentWidth, height: textHeight,
                tabWidth: tabWidth, caret: caret, styling: styling)
        // Under a bold legibility weight the text is a tier heavier, as a
        // field's is (`TextFieldContentRenderer.weighted(_:)`): the rows and
        // the caret's frames, before the bar, which is not text, joins them.
        let drawsBold = context.environment.legibilityWeight.drawsPlainBold
        var drawn = _EditorDrawnRows(
            lines: drawsBold ? rows.lines.map(ANSIRenderer.applyPersistentBold) : rows.lines,
            claims: rows.claims, caret: drawsBold ? rows.caret?.drawnBold() : rows.caret)

        let bar = appendScrollbar(
            to: &drawn, window: window, overText: barOverText, isFocused: isFocused, handler: handler, context: context)

        var buffer = FrameBuffer(lines: drawn.lines)
        // Disjoint by construction: every row stops at the bar's column — so
        // concatenated rather than merged.
        buffer.opacityRegions += drawn.claims + bar.claims
        // Never from a measure pass: its buffer describes a size being tried
        // on, not cells on screen, and a run outliving its cells repaints — on
        // a clock — over whatever took their place.
        if !context.isMeasuring {
            buffer.animatedCells += bar.runs
            if let caret = drawn.caret { buffer.animatedCells.append(caret) }
        }
        let horizontalBar = appendHorizontalScrollbar(
            to: &buffer, window: window, barColumn: bar.column, isFocused: isFocused, handler: handler, context: context)
        registerMouse(
            context: context, buffer: &buffer, handler: handler, window: window, horizontalBar: horizontalBar,
            focusID: persistedFocusID, isDisabled: isDisabled)
        return buffer.fadedTextInput(if: isDisabled, text: styling.stated, runsDrawAsLive: styling.runFade?.drawsAsLive == true, context: context)
    }

    /// The caret a focused editor draws at `column` of its line or row.
    ///
    /// The caret honours `.textCursor(_:)` exactly like TextField: same
    /// shape, same blink/pulse animation, same speed — one setting styles
    /// every text input. And through the same `caretSetup`, so both carets
    /// agree about what a faded palette's caret SPENDS: the editor built its
    /// own colours and handed the translucent well and text to the emitter.
    ///
    /// The whole cycle, not this tick's frame. A caret that sampled the live
    /// clock re-rendered the WHOLE screen 20 times a second to blink one
    /// cell — 6.7% of a core on the Example's Text Input page against 0.2%
    /// for the TextField two screens above it, which had already been
    /// converted. Computed only while focused: even reading the cycle's
    /// `step` is pointless work for an editor with no caret to draw.
    private func rowCaret(
        column: Int, styling: RowStyling, background: Color?, context: RenderContext
    ) -> RowCaret {
        let cursorStyle = context.environment.textCursorStyle
        let setup = TextFieldContentRenderer.caretSetup(
            palette: context.environment.palette, background: background, textForeground: styling.text,
            cursorStyle: cursorStyle,
            speed: context.environment.indicatorAnimationSpeeds.speed(for: .textCursor),
            cursorTimer: context.environment.cursorTimer,
            timing: context.environment.indicatorCycleTiming,
            appearsActive: context.environment.appearsActive)
        return RowCaret(
            column: column, cycle: .init(shape: cursorStyle.shape, cursor: setup.cycle, colors: setup.colors))
    }

    /// Appends a vertical scroll indicator — one column, or two for a
    /// double-width bar (`View.scrollbarWidth(_:)`) — to each row, where the
    /// text is taller than the view, and returns the column it is at, the
    /// animation runs its cells earn and the claims its colours owe.
    ///
    /// Converted WITH the caret rather than after it. The bar's pulse and the
    /// caret's blink shared one cause — a frame that read the live clock — so
    /// converting only the caret would have left the editor still re-rendering
    /// for the bar, and converting only the bar would have left the bar's runs
    /// replaying over a screen the caret was still repainting. Either half
    /// alone looks correct in a screenshot and is wrong over time.
    private func appendScrollbar(
        to drawn: inout _EditorDrawnRows, window: Window, overText: Bool, isFocused: Bool,
        handler: TextEditorHandler, context: RenderContext
    ) -> (column: Int?, runs: [AnimatedCellRun], claims: [OpacityRegion]) {
        guard window.hasVerticalOverflow, let barColumn = scrollbarColumn(
            clearing: &drawn, contentWidth: window.contentWidth, overText: overText, handler: handler, context: context)
        else { return (nil, [], []) }
        let height = window.height
        // Pulses the accent while the editor is focused — the shared
        // focus-indicator convention (ScrollbarColors.focusIndicating). The
        // editor's bar is not a mouse target (it registers no region of its
        // own), so there is no hovered cell to answer.
        //
        // Kept on the handler with everything it is drawn from, as a scroll
        // view's is (`ScrollbarMemo.vertical`): a key rarely moves the scroll,
        // and drawn afresh every frame — the bar, then the bar again for each
        // colour of its breath, every cell spelled in SGR — it was 16.7% of a
        // key in a 3.2 MB document (`Stress --session bigtext`).
        let memo = ScrollbarMemo.vertical(
            remembered: &handler.scrollbarMemo, hits: &handler.scrollbarMemoHits,
            length: height, extent: window.extent, viewport: height, offset: window.offset,
            arrows: .none, proportional: true,
            // Drawing only — see `RenderContext.indicatesFocus(_:)`. The bar's
            // breath is a focus indication and goes with the effect; the caret
            // is the insertion point and reads the raw `isFocused`.
            isFocused: context.indicatesFocus(isFocused), hoveredCell: nil,
            flash: handler.indicatorFlash.strength(context: context), context: context)
        var bar = memo.bar
        // One cell per row the editor drew — an unpainted space past the bar's
        // end, as it always was — so no claim outlives the row it was for.
        let rows = min(height, drawn.lines.count)
        bar.fit(toCount: rows, field: nil)
        for index in 0..<rows { drawn.lines[index] += bar.lines[index] }
        // A flashing bar is still: the breath's runs would paint over the
        // flash, so the memo has none for it.
        return (barColumn, memo.runs.map { $0.shifted(byX: barColumn, y: 0) }, bar.claims(atColumn: barColumn))
    }

    /// What a frame draws its rows from: how wide they are and how many, a
    /// horizontal scroll bar's left out; whether a scroll bar takes the last
    /// column, and whether a line is wider than the editor; the vertical bar's
    /// extent and offset (in lines, or in rows where the editor wraps), the
    /// caret's column in its line or row, and the rows themselves where it wraps.
    struct Window {
        let contentWidth: Int
        let height: Int
        let hasVerticalOverflow: Bool
        let hasHorizontalOverflow: Bool
        let extent: Int
        let offset: Int
        let caretColumn: Int
        let rows: WrappedRows?
    }

    /// The frame's window onto the document, its scroll moved to follow the
    /// caret — in lines and display columns where the editor scrolls sideways
    /// (``sidewaysWindow(_:layout:width:height:barWidth:follows:context:)``),
    /// in rows where it wraps. Moving the scroll is persistent state, so it is
    /// done only in a render pass, `pass`, never while measuring (`pass` nil).
    ///
    /// When the text is taller than the view, the trailing column is reserved
    /// for a scroll indicator, so the user can see there is content out of
    /// view — the total width is unchanged, so measure == render still holds.
    /// A wrapping editor then lays its text out a cell narrower, as a scroll
    /// view lays out its content once a bar arrives. It wraps at the full
    /// width only to learn whether it overflows, and not at all where it has
    /// more lines than the view has rows; what it wraps at stays in the
    /// layout, so it is not laid out again the next frame.
    private func window(
        _ handler: TextEditorHandler, layout: EditorLayout, width: Int, height: Int, drawingIn pass: UInt32?,
        barWidth: Int, context: RenderContext
    ) -> Window {
        let follows = pass != nil
        let (tabWidth, wraps) = (context.environment.tabWidth, context.environment.textEditorWrapsLines)
        if let pulledTop {
            return pulledWindow(
                handler, top: pulledTop, layout: layout, width: width, height: height, tabWidth: tabWidth,
                wraps: wraps, follows: follows)
        }
        let lines = layout.lines
        guard wraps else {
            return sidewaysWindow(
                handler, layout: layout, width: width, height: height, barWidth: barWidth, follows: follows,
                context: context)
        }
        // Taller than the view at once where it has more lines than the view
        // has rows, a line taking a row at least: then the text is wrapped
        // only at the width it is drawn at. Wrapped at the full width too, to
        // find that it overflows, the document was kept wrapped at both, a
        // third of what an editor of a large text held (measured 2026-11-22:
        // 10 MB of 30-byte lines, 889 B a line, of which 168 that wrapping).
        let overflows =
            lines.count > height || handler.wrappedRows(width: width, tabWidth: tabWidth).rowCount(reaching: height + 1) > height
        let contentWidth = overflows ? max(1, width - barWidth) : width
        var rows = handler.wrappedRows(width: contentWidth, tabWidth: tabWidth)
        // This frame's slice of the rows not counted yet, before it draws
        // them and sizes its scroll bar to them: all of a small document's.
        if follows { countSlice(layout: layout, pass: pass) }
        // The width the keys move by: the one drawn, never a measure's probe,
        // which would leave the keys between frames moving by rows at a width
        // nobody sees.
        if follows {
            handler.wrapWidth = contentWidth
            handler.sidewaysWidth = nil
            // From where the person left it, where a size forced another
            // scroll on an earlier frame and this one is at a new size: the
            // same character at the top, wherever this width wraps its line.
            handler.resumeChosenScroll(width: contentWidth, height: height, in: rows)
            applyScrollPositionRequest(to: handler, lineCount: lines.count, context: context)
            // Followed again while the lines the scroll brought on screen,
            // read now (`TextEditorHandler.lineGaps(for:)`), add blank rows.
            for _ in 0..<3 {
                if handler.isWheelScrolled {
                    handler.clampWheelScroll(height: height, in: rows)
                } else {
                    handler.followCaretRow(in: rows, height: height)
                }
                let read = handler.wrappedRows(width: contentWidth, tabWidth: tabWidth)
                guard read.gaps != rows.gaps else { break }
                rows = read
            }
            handler.settleChosenScroll(in: rows)
        }
        return Window(
            contentWidth: contentWidth, height: height, hasVerticalOverflow: overflows, hasHorizontalOverflow: false,
            extent: rows.estimatedRowCount, offset: handler.topRow(in: rows),
            caretColumn: handler.caretColumnInRow(in: rows), rows: rows)
    }

    /// The layout of the text THIS view's binding holds, kept by the editor's
    /// handler where it has one — a measure before the first render has not
    /// made it yet, and keeps the layout for the frame's other measures and
    /// the render instead (``firstLayout(of:hidingWith:context:)``).
    ///
    /// Never the handler's own binding: that is the one the LAST render handed
    /// it (`handler.text = text`), and a measure runs before this frame's
    /// render. A binding that is not a live reference — `$notes[selected]`,
    /// whose index was captured when it was made, a `.constant`, a
    /// `Binding(get:)` over a loop's element — measured last frame's document:
    /// switching `selected` from a one-line note to a six-line one sized the
    /// editor one row and drew six lines into it.
    func layout(context: RenderContext) -> EditorLayout {
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.handler)
        let box: StateBox<TextEditorHandler>? = context.stateStorage?.existingStorage(for: key)
        // An attributed editor's characters as its source keeps them, while
        // they are this view's value's: no reading them again.
        let current =
            attributed.flatMap { attributed in
                box?.value.attributedSource.map { EditorStorage.string($0.string(for: attributed.text.wrappedValue)) }
            } ?? text.storage
        // As drawn: a hidden text's glyphs (``TextEditorHandler/displayLayout(of:)``).
        let glyph = Self.hidingGlyph(in: context)
        if let handler = box?.value {
            handler.hidingGlyph = glyph
            return handler.displayLayout(of: current)
        }
        return firstLayout(of: current, hidingWith: glyph, context: context)
    }

    /// The glyph a redacted editor draws for each character, or `nil` where
    /// its text is shown.
    static func hidingGlyph(in context: RenderContext) -> Character? {
        let reasons = context.environment.effectiveRedactionReasons
        return reasons.replacesContent ? reasons.glyph : nil
    }

    /// Advances the handler's scroll offsets so the cursor stays visible.
    /// Horizontal scrolling is in display columns (`cursorDisplayColumn` —
    /// the caret's on-screen cell, which runs ahead of the character index
    /// on tab-bearing lines).
    func followCursor(
        _ handler: TextEditorHandler, cursorDisplayColumn: Int, caretCells: Int = 1, width: Int, height: Int
    ) {
        handler.allowsTopOverscroll = false
        // In rows: each line one, a paragraph's line height's blank rows after it.
        let rows = handler.sidewaysRows()
        var top = handler.sidewaysTopRow(in: rows)
        let caret = rows.row(ofLine: handler.cursorLine)
        if caret < top {
            top = caret
        } else if caret >= top + height {
            top = caret - height + 1
        }
        handler.scrollSideways(toRow: max(0, min(top, max(0, rows.rowCount - height))), in: rows)

        let w = max(1, width)
        if cursorDisplayColumn < handler.scrollColumn {
            handler.scrollColumn = cursorDisplayColumn
        } else if cursorDisplayColumn + min(caretCells, w) > handler.scrollColumn + w {
            handler.scrollColumn = cursorDisplayColumn + min(caretCells, w) - w
        }
        handler.scrollColumn = max(0, handler.scrollColumn)
    }

    /// A single wide region: a left-click focuses the editor and drops the
    /// caret at the clicked line/column (mapping the click through the current
    /// scroll offsets), and dragging extends a selection from the press point.
    /// Shift-click extends the existing selection instead of starting a new one.
    /// A double-click selects the word clicked and a triple-click the line,
    /// with its line break (``TextEditorHandler/range(of:around:)``), and a
    /// drag after either extends by words or lines.
    @MainActor
    private func registerMouse(
        context: RenderContext, buffer: inout FrameBuffer, handler: TextEditorHandler,
        window: Window, horizontalBar: Int?, focusID: String, isDisabled: Bool
    ) {
        guard !isDisabled, !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        else { return }
        // Drag reporting is needed for click-and-drag selection, and the
        // wheel's for scrolling.
        mouseDispatcher.requestFeature(.drag, in: context)
        mouseDispatcher.requestFeature(.scrolling, in: context)
        let focusManager = context.environment.focusManager
        let linesPerTick = context.environment.mouseWheelScrollLines
        let drawing = HandlerDrawing(context)

        let height = window.height
        let pointer = EditorPointer(
            handler: handler, contentWidth: window.contentWidth, height: height, tabWidth: context.environment.tabWidth)
        func placeCursor(at event: MouseEvent, asSelectionEnd: Bool = false) {
            pointer.placeCursor(at: event, asSelectionEnd: asSelectionEnd)
        }

        // Weakly: a capture whose release was lost keeps this closure.
        let handlerID = mouseDispatcher.register(in: context) { [weak mouseDispatcher] event in
            defer { handler.publishSelection() }
            switch event.phase {
            // Ctrl-click is a secondary click, the editor's context menu's.
            case .pressed where event.button == .left && !event.ctrl:
                focusManager?.focus(id: focusID)
                handler.isWheelScrolled = false
                handler.multiClickRun = nil
                // A caret a click puts down is on the row clicked
                // (`TextEditorHandler.caretLean`).
                handler.caretLean = .downstream
                // Every press starts afresh: a block goes with the rest.
                handler.block = nil
                handler.edgeDrag = nil
                pointer.press(event)
                return true
            // Only the left button's: a press of another is never the
            // editor's, so neither is its drag, wherever the dispatcher
            // routes it from (a right-drag from the screen selection's
            // highlight moved the selection, decisions-D4X).
            case .dragged where event.button == .left:
                pointer.drag(event)
                // Held above or below, it scrolls on a clock: not in a pulled
                // editor, whose scroll view scrolls it.
                if pulledTop == nil { pointer.noteEdgeDrag(event, press: mouseDispatcher?.leftPressHeld) }
                return true
            case .released where event.button == .left:
                handler.edgeDrag = nil
                if handler.endTextDrag(clickedAt: pointer.textPosition(at: event)) { return true }
                handler.finishBlock()
                // A drag or a Shift-click that ends on its own anchor leaves no
                // selection, and its head is a caret. Where the head is a
                // wrapped row's first character or its end (`rowEdgeHead`, drawn
                // on that row while it ended a selection), the caret goes
                // where a click there puts it, read by the editor's affinity
                // like every caret, rather than staying drawn where no caret
                // can be.
                if handler.selectionRange == nil, handler.rowEdgeHead == handler.cursor {
                    placeCursor(at: event)
                    handler.clearSelection()
                }
                return true
            // The wheel scrolls the text and leaves the caret, as an
            // NSTextView's does; a tick it cannot take goes on outward. A
            // pulled editor's every tick does: the scroll view scrolls it.
            case .scrolled where pulledTop != nil:
                return false
            // Across, where a line is wider than the editor.
            case .scrolled where handler.takesSidewaysWheel(event):
                return drawing.reportingChanges(
                    to: { handler.scrollColumn }, around: { handler.scrollSideways(byWheel: event) })
            case .scrolled where event.button == .scrollUp:
                return handler.scrollByWheel(-linesPerTick, height: height)
            case .scrolled where event.button == .scrollDown:
                return handler.scrollByWheel(linesPerTick, height: height)
            default:
                return false
            }
        }
        // The I-beam over it, where TUI's controls set their own shapes.
        mouseDispatcher.fileControlPointerShape(.text, for: handlerID, in: context)
        buffer.hitTestRegions.append(
            HitTestRegion(
                offsetX: 0, offsetY: 0, width: buffer.width, height: buffer.height,
                handlerID: handlerID, focusID: focusID))
        attachHorizontalScrollbar(
            length: horizontalBar, to: &buffer, handler: handler, focusID: focusID,
            context: context)
        // Dropped text, focused or not, as SwiftUI's editor takes it
        // (`TextDrop`): at the cell the pointer let go over, as a click there
        // puts the caret, and with the focus left where it was.
        TextDrop.install(on: &buffer, context: context, focusID: focusID, takesUnfocused: true) { text, cell in
            let position = cell.map { pointer.textPosition(at: MouseEvent(button: .left, phase: .released, x: $0.x, y: $0.y)) }
            return handler.dropText(text, at: position)
        }
        // The pointer's coming and going, for a bar drawn over the text: in
        // front of the editor's own region, which would otherwise hide it.
        // The vertical bar is the editor's own, shown whenever the text
        // overflows; the horizontal one is shown as a scroll view's is, beside
        // the text or over it.
        let environment = context.environment
        let showsAcross =
            window.hasHorizontalOverflow
            && (environment.showsHorizontalScrollbar(overflowing: true)
                || environment.overlaidHorizontalScrollbar(overflowing: true, hovered: true))
        buffer.observePointerForOverlaidIndicators(
            of: handler, showsIndicators: window.hasVerticalOverflow || showsAcross, context: context)
    }
}

// MARK: - Environment without reflection

@MainActor extension TextEditor: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _style.resolveEnvironment(environment)
        _find.resolveEnvironment(environment)
        _redaction.resolveEnvironment(environment)
        _shortcuts.resolveEnvironment(environment)
        _focusManager.resolveEnvironment(environment)
    }
}

// MARK: - Inside a border

@MainActor extension TextEditor {
    // The owner's ruling (2026-11-17): `.border()` puts no blank cell inside.
    /// Its field reaches its edges, so the framework's bordered chrome (a
    /// `GroupBox`) draws its line on them, with no blank cell of page between.
    /// `.border()` puts none round any view.
    nonisolated public static var _paintsToItsEdges: Bool { true }
}
