//  🖥️ TUI — A Terminal UI framework for Swift
//  TextField.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - TextField

// The owner's ruling EDITOR-UNDO (2026-12-06): undo and the app's writes;
// Deliberate deviations T18.
// The owner's ruling O-28 (a) (2026-11-22): the selection moves through the
// app's change.
/// A box a person types a string into: on one line, or with a vertical axis,
/// over several.
///
/// Give it a title and a binding to a string, and the field writes each
/// change to the string as it is typed.
///
/// ## Rendering
///
/// The text field renders as `[ text content ]` with a visible cursor when focused.
/// When empty, it displays the prompt text in dim styling — or, with no prompt,
/// its title, as SwiftUI's field "uses either the prompt or label as
/// placeholder text, depending on whether the initialiser provided a prompt".
/// A form row written `LabeledContent("Name") { TextField("", text: $name) }`
/// has neither, and stays blank.
///
/// ```
/// Unfocused, empty:     [ Enter username... ]    (prompt in dim)
/// Unfocused, with text: [ john.doe           ]   (text in normal)
/// Focused, empty:       [ █                  ]   (cursor, brackets pulse)
/// Focused, with text:   [ john.d█e           ]   (cursor in text)
/// ```
///
/// The entered text is drawn in the ``View/foregroundStyle(_:)-(S)`` in force,
/// as SwiftUI's is (a gradient gives its one representative colour), or the
/// palette's foreground; a `.style(.control(.textField))` foreground wins over
/// it, as a cascade entry does over a ``Text``'s inherited style. The prompt,
/// the caret and the selection keep their own colours, as SwiftUI's prompt
/// does, and a disabled field still draws its text in the palette's tertiary
/// tier.
///
/// ## Keyboard Controls
///
/// | Key | Action |
/// |-----|--------|
/// | Any printable | Insert character at cursor |
/// | Backspace | Delete character before cursor |
/// | Delete | Delete character at cursor |
/// | Option+Backspace / Option+Delete | Delete the word before / after the cursor |
/// | Left / Right | Move cursor one character |
/// | Option+Left | Move cursor to the start of the current (or previous) word |
/// | Option+Right | Move cursor to the end of the current (or next) word |
/// | Home / End | Move cursor to start / end of text |
/// | Shift+Left / Shift+Right | Extend selection one character |
/// | Shift+Option+Left / Right | Extend selection to the previous / next word boundary |
/// | Ctrl+A / Ctrl+E | Start / end of line |
/// | Ctrl+B / Ctrl+F | Back / forward one character |
/// | Ctrl+D | Delete forward (the selection, if there is one) |
/// | Ctrl+K | Kill to the end (yank with Ctrl+Y) |
/// | Ctrl+Y | Yank the last kill (replacing the selection) |
/// | Ctrl+T | Transpose the two characters around the cursor |
/// | Option+Ctrl+A | Select all |
/// | Ctrl+C / Ctrl+X / Ctrl+V | Copy / cut the selection, paste (with nothing selected, Ctrl+C and Ctrl+X pass on to the app) |
/// | Ctrl+Z | Undo |
/// | Ctrl+Shift+Z | Redo, where the terminal tells it from Ctrl+Z (the kitty keyboard protocol) |
/// | Ctrl+U | Erase the entire field |
/// | Enter | Trigger onSubmit action |
///
/// Each change is registered with the app's undo manager
/// (``EnvironmentValues/undoManager``), so Ctrl-minus and the status bar's
/// "undo" take it back too, and Ctrl+Z is the app's undo, as ⌘Z is a window's
/// on macOS: it undoes the newest step in the app, which is the field's last
/// change unless the app registered something since. The app's undo manager
/// makes each event's changes one step — one key while keys arrive one at a
/// time, several when they arrive together (a fast typist, a burst over ssh);
/// outside a running app, Ctrl+Z takes back one key's change at a time from
/// the field's own history. Either way the last 50 are kept, and a change
/// older than that leaves the app's history too. The field's steps stay in
/// the app's history after it loses the focus, as its own history always
/// stayed, and leave it when the field leaves the screen.
///
/// Undo steps back through time, and never brings back a text that never was.
/// When the app writes the bound text, the write is one of four things
/// (`Transaction/preservesTextUndo` has an example of each): an `onChange`
/// rewriting the person's edit is folded into it, so undo gives back the
/// text before the key; a write for
/// which the app registered a step of its own with `\.undoManager` in that
/// update is that step, undone before the person's; a write under
/// `Transaction.preservesTextUndo` keeps the steps, moved around it; and any
/// other write is a barrier undo and redo stop at. SwiftUI's field differs:
/// its field editor's undo makes the app's write a step, and never reaches
/// the binding.
/// It never brings back text the field did not produce: when the app replaces
/// the bound text, clearing the field in `onSubmit` or loading other text into
/// it, the field forgets its history. A ``SecureField`` keeps its own history
/// and registers nothing with the app's.
///
/// A paste keeps its line breaks, in a field on one line too, as SwiftUI's
/// does: "ab", a newline and "cd" bind as `"ab\ncd"`, never `"abcd"`, and a
/// paste never submits. Each break is bound as one `"\n"`, whatever the
/// clipboard used (a terminal sends a pasted line break as CR, so that cannot
/// be told), and U+2028 and U+2029 as themselves. A field on one line draws
/// each line break as `\u{FFFD}` in one cell, so the text after it stays in
/// view; AppKit's draws only the first line. A tab is kept and drawn as a
/// space; other control characters are dropped from a paste.
///
/// The Emacs-style Control chords name the same commands as in ``TextEditor``,
/// read from one table, but a field is a single line with a keyboard
/// selection, so some do something else:
///
/// - Ctrl+V pastes, where the editor pages down. Ctrl+O, Ctrl+P and Ctrl+N,
///   the editor's open a line, previous line and next line, do nothing in a
///   field and pass on to the rest of the app.
/// - Ctrl+D deletes a selection, as Delete does, here and in the editor.
///   Ctrl+Y replaces one, as a paste does, where the editor drops its
///   selection first and acts at the cursor.
/// - Option is read before Control, so Option+Ctrl+B and F move by a word,
///   as Option+B and F do. In the editor they move by a character.
///
/// An app's own keyboard shortcut on Ctrl+A, E, B, F, D, K, Y or T, or on
/// Option+B or F, wins the chord: under the default
/// ``EnvironmentValues/commandKey``, `.keyboardShortcut("f")` (Find) is Ctrl+F,
/// and pressing it in a focused field runs Find and leaves the field alone.
/// The keys and arrows do what those chords do, and a kill, yank or transpose
/// can be done by selecting and typing. The field keeps Option+Ctrl+A, which
/// has no other key, its clipboard and undo chords, and Ctrl+U; Ctrl+C and
/// Ctrl+X only while text is selected, so with nothing selected an app's ⌘C
/// and ⌘X fire, and `QuitShortcut.ctrlC` quits. See <doc:KeyboardShortcuts>.
///
/// ## Vertical fields
///
/// `TextField("Notes", text: $notes, axis: .vertical)` wraps its text over
/// rows instead of scrolling one line sideways. It starts one row tall and
/// grows a row at a time as the text wraps or breaks, with no limit unless the
/// environment's line limit sets one; at the limit it stops growing and
/// scrolls to keep the caret in view. A range sets a floor as well:
///
/// ```swift
/// TextField("Notes", text: $notes, axis: .vertical)
///     .lineLimit(2...5)    // two rows to start, five at most
/// ```
///
/// The text wraps as the macOS text system wraps it: after a run of spaces,
/// which stays at the end of the row it breaks, or between the characters of
/// a word too long for a row, and always at a newline. The last cell of the
/// row is kept for the caret, so text wraps one cell short of the field's
/// edge. While the field is empty it grows to show its whole prompt.
///
/// It is still a text field, with a text field's keys — SwiftUI's vertical
/// field is the same field editor as one on a single line — so Return
/// submits, and these change:
///
/// | Key | Action |
/// |-----|--------|
/// | Up / Down, Ctrl+P / Ctrl+N | Move a row; from the first row Up goes to the start, from the last Down to the end |
/// | Shift+Up / Shift+Down | Extend the selection a row |
/// | Option+Return | Insert a newline |
/// | Ctrl+O | Insert a newline in front of the caret (open a line) |
/// | Ctrl+A / Ctrl+E | Start / end of the line the caret is on |
/// | Ctrl+K | Kill to the end of the line, or the newline at its end |
///
/// A paste keeps its line breaks, as it does on one line, and they break rows
/// here. Option+Return is the macOS key, and reaches
/// the field where the terminal sends Option as Meta (see the note on
/// ``TextEditor``); elsewhere it arrives as a plain Return and submits. Ctrl+O
/// is macOS's too, and arrives from every terminal. macOS's Ctrl+Return, which
/// inserts a line separator, arrives from a terminal as a plain Return.
///
/// ## Text the app changes
///
/// When the app changes the bound text — lines appended to a log, another
/// user's edit synced in, a reformat — the selection moves through the change
/// as an `NSTextView`'s does: a change before it shifts it, one after it
/// leaves it, and one that touches it leaves a caret at the end of the text
/// put in, so a text replaced whole leaves a caret at its end. The change is
/// what lies between the old and new texts' common start and end. A selection
/// the app writes in the same update wins. SwiftUI's `TextField(text:)` puts the
/// caret at the end on any change, and with a selection binding keeps the
/// selection's numbers, trapping where they no longer fit: a deliberate
/// deviation.
///
/// ## The selection and the caret where the terminal decides the colours
///
/// A selection is a tint of the palette's accent over the field, and a block
/// caret is the caret's own colour with the character punched out of it. A
/// palette may name colours the terminal decides instead — its own foreground
/// or background, or one of its sixteen slots — and until the terminal says
/// what it paints for those, there is no tint between them to draw: the
/// selection would be a solid accent under text nobody can check, or the field
/// itself, which marks nothing.
///
/// Selected cells then draw in **reverse video**, exchanging the cell's own ink
/// and field, and a block caret flips whatever the cell under it does — a plain
/// cell is reversed, and a cell already reversed by the selection is drawn
/// plain, so the caret marks itself the way a terminal's own block cursor does
/// over a selection. A blinking caret alternates the two; a pulsing one holds.
/// A bar or underscore caret is unaffected, as is a palette that states
/// ordinary colours, on any terminal. ``SecureField`` and ``TextEditor`` draw
/// the same way: the three share one renderer.
///
/// # Basic Example
///
/// ```swift
/// @State var username = ""
///
/// TextField("Username", text: $username)
/// ```
///
/// # With Prompt
///
/// ```swift
/// TextField("Email", text: $email, prompt: Text("you@example.com"))
/// ```
///
/// # With ViewBuilder Label
///
/// ```swift
/// TextField(text: $username, prompt: Text("Required")) {
///     Text("Username").bold()
/// }
/// ```
///
/// # With Submit Action
///
/// ```swift
/// TextField("Search", text: $query)
///     .onSubmit {
///         performSearch()
///     }
/// ```
public struct TextField<Label: View> {
    /// The label view describing the field's purpose.
    let label: Label

    /// The binding to the text content.
    let text: Binding<String>

    /// Optional prompt text shown when the field is empty.
    let prompt: Text?

    /// The unique focus identifier.
    var focusID: String?

    /// Whether the text field is disabled.
    var isDisabled: Bool

    /// Action to perform when the user submits (presses Enter).
    var onSubmitAction: (() -> Void)?

    /// Action fired when editing begins (`true`) and ends (`false`).
    var onEditingChangedAction: ((Bool) -> Void)?

    /// What Return does before any submit action, which runs whether or not
    /// the field has one: a value field's commit of its draft
    /// (``_FormattedFieldBody``). Not a submit action itself, so a field the
    /// app gave no `onSubmit` still lets Return go on to a default button,
    /// with the value already written for it to read.
    var returnCommitAction: (() -> Void)?

    /// Set when the field edits a typed value rather than a `String` — see
    /// ``init(value:format:prompt:label:)``. `text` is then unused: the string
    /// being edited is a draft the bridging view holds, not the caller's.
    var formatting: _FieldValueFormatting?

    /// The axis the field's text runs along when it does not fit: one line
    /// scrolling sideways, or rows growing downward — the `axis:` initialisers.
    var axis: Axis = .horizontal

    /// The app's selection binding, as the field reads and writes it, or `nil`
    /// for none — the `selection:` initialisers.
    var selection: _TextSelectionChannel?

    // Probe: Tools/SwiftUIProbes/Form rows/textfield-title.out.
    /// Whether the title stands in for a missing prompt while the field is
    /// empty (``fieldPrompt(_:title:titleIsPlaceholder:)``): `false` in a ``Form``, whose label
    /// column draws the title (``FormFieldControl``), so only a prompt is a
    /// placeholder there, as in SwiftUI's form (measured).
    var titleIsPlaceholder = true

    /// Where the field's context menu finds its handler — the same object
    /// frame after frame, so the menu and a memo of it see one value.
    @State private var menuTarget = TextEditingMenuTarget()

    /// The views that make up this one.
    @ViewBuilder
    @MainActor public var body: some View {
        if let formatting {
            _FormattedFieldBody(
                formatting: formatting,
                prompt: fieldPrompt(prompt, title: label, titleIsPlaceholder: titleIsPlaceholder),
                label: label,
                focusID: focusID,
                isDisabled: isDisabled,
                onSubmitAction: onSubmitAction,
                onEditingChangedAction: onEditingChangedAction
            )
        } else {
            _StyledFieldFrame(
                content: _TextFieldCore(
                    label: label,
                    text: text,
                    prompt: fieldPrompt(prompt, title: label, titleIsPlaceholder: titleIsPlaceholder),
                    focusID: focusID,
                    isDisabled: isDisabled,
                    onSubmitAction: onSubmitAction,
                    returnCommitAction: returnCommitAction,
                    onEditingChangedAction: onEditingChangedAction,
                    axis: axis,
                    selection: selection,
                    menuTarget: menuTarget
                )
            )
            .textEditingMenu(menuTarget, isDisabled: isDisabled)
        }
    }
}
extension TextField: View {}

/// What a field shows while it is empty: its prompt, or with none its title,
/// as SwiftUI's field does — "the text field uses either the prompt or label
/// as placeholder text, depending on whether the initialiser provided a
/// prompt". A title of the app's own views, or an empty one — the
/// `LabeledContent("Name") { TextField("", …) }` a form row is written with —
/// gives none, and so does any title where `titleIsPlaceholder` is `false`: in
/// a ``Form``, which draws the title in its label column.
@MainActor
func fieldPrompt<Title: View>(_ prompt: Text?, title: Title, titleIsPlaceholder: Bool = true) -> Text? {
    if let prompt { return prompt }
    guard titleIsPlaceholder, let title = title as? Text, !title.content.isEmpty else { return nil }
    return title
}

// MARK: - TextField Initializers (Label == Text)

extension TextField where Label == Text {
    /// Creates a text field with a localised label.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the field's title, describing its purpose.
    ///   - text: The string the field shows and edits.
    @inlinable
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>) {
        self.init(title: Text(titleKey), text: text, prompt: nil)
    }

    /// Creates a text field with a localised label and a prompt.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the field's title, describing its purpose.
    ///   - text: The string the field shows and edits.
    ///   - prompt: A `Text` providing guidance on what to type into the field.
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?) {
        self.init(title: Text(titleKey), text: text, prompt: prompt)
    }

    /// Creates a text field titled with a string, shown as written.
    ///
    /// Generic over `StringProtocol`, which is both SwiftUI's own spelling and
    /// what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey`` for why the concrete-`String` spelling does not.
    ///
    /// - Parameters:
    ///   - title: The field's title, which says what to type, shown as written.
    ///   - text: The string the field shows and edits.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, text: Binding<String>) {
        self.init(verbatimTitle: String(title), text: text, prompt: nil)
    }

    /// Creates a text field with a prompt.
    ///
    /// Generic over `StringProtocol` for the same reason as
    /// ``init(_:text:)-(S,_)``. Only the title is a key: `prompt` is already a
    /// ``Text``, which did its own lookup where it was written.
    ///
    /// - Parameters:
    ///   - title: The field's title, which says what to type, shown as written.
    ///   - text: The string the field shows and edits.
    ///   - prompt: A hint at what to type, shown dimmed while the field is
    ///     empty.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?) {
        self.init(verbatimTitle: String(title), text: text, prompt: prompt)
    }

    // Module split step A3.
    /// The text field every `Text`-labelled initialiser above makes: `title`
    /// drawn as it is, never looked up (the key initialisers look it up first).
    ///
    /// Concrete, so a generic or key initialiser that ends here builds the
    /// same field whatever string type it was given. The two key initialisers
    /// used to go through the generic ones, and the generic ones each spelled
    /// the fields out.
    ///
    /// `@usableFromInline` for the `@inlinable` ``init(_:text:)-(LocalizedStringKey,_)``.
    /// It is not inlinable itself: it writes every stored
    /// property, and those would all have to be exported.
    @usableFromInline
    init(verbatimTitle title: String, text: Binding<String>, prompt: Text?) {
        self.init(title: Text(verbatim: title), text: text, prompt: prompt)
    }

    // Measured 2026-10-18.
    /// The one initialiser the titled ones share: `title` is the field's
    /// label, and its placeholder where no prompt is given.
    ///
    /// A key's title is its `Text`, Markdown parsed as SwiftUI parses it
    /// (measured on macOS 15: `TextField("**Bold** and *it*", …)`
    /// shows the placeholder "Bold and it"), so the delimiters are gone; the
    /// placeholder draws its words in the prompt's colour, unstyled, as
    /// SwiftUI's plain placeholder string does.
    @usableFromInline
    init(title: Text, text: Binding<String>, prompt: Text?) {
        self.label = title
        self.text = text
        self.prompt = prompt
        // Auto-generated focusID from view identity (collision-free)
        self.focusID = nil
        self.isDisabled = false
        self.onSubmitAction = nil
        self.onEditingChangedAction = nil
        self.formatting = nil
    }

    /// Creates a text field with a preferred axis and a localised label.
    ///
    /// On `.vertical` the text wraps over rows, and the field grows a row at a
    /// time as it is typed, up to its ``View/lineLimit(_:)-(Int?)``, then scrolls —
    /// see "Vertical fields" on ``TextField``. `.horizontal` is the field on
    /// one line.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the field's title, describing its purpose.
    ///   - text: The string the field shows and edits.
    ///   - axis: `.vertical` to wrap the text over rows, growing the field;
    ///     `.horizontal` for the field on one line.
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, axis: Axis) {
        self.init(titleKey, text: text)
        self.axis = axis
    }

    /// Creates a text field on the axis given, titled with a string shown as
    /// written.
    ///
    /// - Parameters:
    ///   - title: The field's title, which says what to type, shown as written.
    ///   - text: The string the field shows and edits.
    ///   - axis: `.vertical` to wrap the text over rows, growing the field;
    ///     `.horizontal` for the field on one line.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, axis: Axis) {
        self.init(title, text: text)
        self.axis = axis
    }

    /// Creates a text field with a preferred axis, a localised label and a
    /// prompt.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the field's title, describing its purpose.
    ///   - text: The string the field shows and edits.
    ///   - prompt: A `Text` providing guidance on what to type into the field.
    ///     A vertical field grows to show all of it while the field is empty.
    ///   - axis: `.vertical` to wrap the text over rows, growing the field;
    ///     `.horizontal` for the field on one line.
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?, axis: Axis) {
        self.init(titleKey, text: text, prompt: prompt)
        self.axis = axis
    }

    /// Creates a text field on the axis given, with a prompt, titled with a
    /// string shown as written.
    ///
    /// - Parameters:
    ///   - title: The field's title, which says what to type, shown as written.
    ///   - text: The string the field shows and edits.
    ///   - prompt: A `Text` providing guidance on what to type into the field.
    ///   - axis: `.vertical` to wrap the text over rows, growing the field;
    ///     `.horizontal` for the field on one line.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?, axis: Axis) {
        self.init(title, text: text, prompt: prompt)
        self.axis = axis
    }

    /// Creates a text field with a binding to the current selection and a
    /// localised label.
    ///
    /// The field writes its caret and selection to `selection` as they move,
    /// and a selection the app writes moves them — a ``TextSelection`` whose
    /// range is empty is the caret. A field selects one range, so a multiple
    /// selection selects its first. Text the app writes without a selection
    /// carries the field's through the change, as described under "Text the
    /// app changes" above, and the binding is told at the next key or click.
    ///
    /// ```swift
    /// @State private var message = ""
    /// @State private var selection: TextSelection? = nil
    ///
    /// TextField("Message", text: $message, selection: $selection)
    /// ```
    ///
    /// - Parameters:
    ///   - titleKey: The key for the field's title, describing its purpose.
    ///   - text: The string the field shows and edits.
    ///   - selection: The current selection.
    ///   - prompt: A `Text` providing guidance on what to type into the field.
    ///   - axis: `.vertical` to wrap the text over rows, growing the field;
    ///     `.horizontal` or `nil` for the field on one line.
    public init(
        _ titleKey: LocalizedStringKey, text: Binding<String>, selection: Binding<TextSelection?>,
        prompt: Text? = nil, axis: Axis? = nil
    ) {
        self.init(titleKey, text: text, prompt: prompt, axis: axis ?? .horizontal)
        self.selection = _TextSelectionChannel(selection, text: text)
    }

    /// Creates a text field that shares its selection through a binding,
    /// titled with a string shown as written.
    ///
    /// - Parameters:
    ///   - title: The field's title, which says what to type, shown as written.
    ///   - text: The string the field shows and edits.
    ///   - selection: The current selection.
    ///   - prompt: A `Text` providing guidance on what to type into the field.
    ///   - axis: `.vertical` to wrap the text over rows, growing the field;
    ///     `.horizontal` or `nil` for the field on one line.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, text: Binding<String>, selection: Binding<TextSelection?>, prompt: Text? = nil,
        axis: Axis? = nil
    ) {
        self.init(title, text: text, prompt: prompt, axis: axis ?? .horizontal)
        self.selection = _TextSelectionChannel(selection, text: text)
    }
}

// MARK: - TextField Initializers (Generic Label)

extension TextField {
    /// Creates a text field with a prompt generated from a `Text` and a custom label.
    ///
    /// Use this initialiser when you need a custom label view instead of a simple string.
    ///
    /// # Example
    ///
    /// ```swift
    /// TextField(text: $username, prompt: Text("Required")) {
    ///     HStack {
    ///         Text("Username").bold()
    ///         Text("*").foregroundStyle(.red)
    ///     }
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - text: The string the field shows and edits.
    ///   - prompt: A hint at what to type, shown dimmed while the field is
    ///     empty.
    ///   - label: The field's label, which says what goes in it.
    public init(
        text: Binding<String>,
        prompt: Text? = nil,
        @ViewBuilder label: () -> Label
    ) {
        self.label = label()
        self.text = text
        self.prompt = prompt
        self.focusID = nil
        self.isDisabled = false
        self.onSubmitAction = nil
        self.onEditingChangedAction = nil
        self.formatting = nil
    }

    /// Creates a text field with a preferred axis, a prompt generated from a
    /// `Text`, and a custom label.
    ///
    /// - Parameters:
    ///   - text: The string the field shows and edits.
    ///   - prompt: A `Text` providing guidance on what to type into the field.
    ///   - axis: `.vertical` to wrap the text over rows, growing the field;
    ///     `.horizontal` for the field on one line.
    ///   - label: The field's label, which says what goes in it.
    public init(
        text: Binding<String>,
        prompt: Text? = nil,
        axis: Axis,
        @ViewBuilder label: () -> Label
    ) {
        self.init(text: text, prompt: prompt, label: label)
        self.axis = axis
    }

    /// Creates a text field with a binding to the current selection, a prompt
    /// generated from a `Text`, and a custom label.
    ///
    /// The field writes its caret and selection to `selection` as they move,
    /// and a selection the app writes moves them. A field selects one range,
    /// so a multiple selection selects its first.
    ///
    /// - Parameters:
    ///   - text: The string the field shows and edits.
    ///   - selection: The current selection.
    ///   - prompt: A `Text` providing guidance on what to type into the field.
    ///   - axis: `.vertical` to wrap the text over rows, growing the field;
    ///     `.horizontal` or `nil` for the field on one line.
    ///   - label: The field's label, which says what goes in it.
    public init(
        text: Binding<String>,
        selection: Binding<TextSelection?>,
        prompt: Text? = nil,
        axis: Axis? = nil,
        @ViewBuilder label: () -> Label
    ) {
        self.init(text: text, prompt: prompt, axis: axis ?? .horizontal, label: label)
        self.selection = _TextSelectionChannel(selection, text: text)
    }
}

// MARK: - TextField Modifiers

extension TextField {
    /// Creates a disabled version of this text field.
    ///
    /// Disabled once, it stays disabled: as with `View.disabled(_:)`, a later
    /// `.disabled(false)` does not enable it again.
    ///
    /// - Parameter disabled: Whether the text field is disabled.
    /// - Returns: A new text field with the disabled state.
    public func disabled(_ disabled: Bool = true) -> TextField {
        var copy = self
        copy.isDisabled = isDisabled || disabled
        return copy
    }

    /// Adds an action to perform when the user submits (presses Enter).
    ///
    /// Use this modifier to invoke an action when the user presses Enter
    /// while the text field has focus.
    ///
    /// # Example
    ///
    /// ```swift
    /// TextField("Search", text: $query)
    ///     .onSubmit {
    ///         performSearch()
    ///     }
    /// ```
    ///
    /// Applied more than once, every action runs, the first applied first, as
    /// SwiftUI runs every `.onSubmit` a submission reaches, the nearest first.
    ///
    /// - Parameter action: The action to perform on submit.
    /// - Returns: A text field that performs the action on submit.
    public func onSubmit(_ action: @escaping () -> Void) -> TextField {
        var copy = self
        copy.onSubmitAction = onSubmitAction.map { first in { first(); action() } } ?? action
        return copy
    }

    /// Adds an action fired when editing begins and ends: `true` as the
    /// field gains focus, `false` as it loses it.
    ///
    /// The `false` call is the "editing ended" commit point — a combo box
    /// records the entered value to its recents there, so a value that
    /// applied live isn't lost just because the user tabbed away instead of
    /// pressing Enter.
    ///
    /// (SwiftUI carries this signal as the classic
    /// `TextField(_:text:onEditingChanged:)` initialiser parameter; TUI
    /// exposes it as a modifier, per its modifier-first convention for
    /// options beyond the core SwiftUI signatures.)
    ///
    /// - Parameter action: Receives `true` when editing begins, `false` when
    ///   it ends.
    /// - Returns: A text field that reports editing transitions.
    public func onEditingChanged(_ action: @escaping (Bool) -> Void) -> TextField {
        var copy = self
        copy.onEditingChangedAction = action
        return copy
    }

    /// Sets a custom focus identifier for this text field.
    ///
    /// - Parameter id: The unique focus identifier.
    /// - Returns: A text field with the specified focus identifier.
    public func focusID(_ id: String) -> TextField {
        var copy = self
        copy.focusID = id
        return copy
    }
}

// MARK: - Internal Core View

/// StateStorage property indices for ``_TextFieldCore``.
/// Lifted out of the generic struct because Swift does not
/// allow static stored properties in generic types.
enum TextFieldStateIndex {
    static let handler = 0
    static let focusID = 1
    static let isHovered = 2
}

/// Internal view that handles the actual rendering of TextField.
struct _TextFieldCore<Label: View>: View, Renderable, Layoutable {
    let label: Label
    let text: Binding<String>
    /// The placeholder: the prompt, or the title where there is none
    /// (``fieldPrompt(_:title:)``). A `var` so that a live one — a title key
    /// with `\(date, style: .relative)` in it — is read at the frame's date
    /// before anything draws it (``withLivePromptRead(in:measuring:)``).
    var prompt: Text?
    let focusID: String?
    let isDisabled: Bool
    let onSubmitAction: (() -> Void)?
    /// See ``TextField/returnCommitAction``.
    let returnCommitAction: (() -> Void)?
    let onEditingChangedAction: ((Bool) -> Void)?

    /// `.vertical` for a field whose text wraps over rows — drawn by
    /// `TextField+Vertical.swift` — or `.horizontal` for one line.
    let axis: Axis

    /// The app's selection binding, or `nil` for none: set on the handler each
    /// render, which adopts what the app wrote there.
    let selection: _TextSelectionChannel?

    /// Where the field's context menu finds the handler, which the core
    /// writes there as it resolves it.
    let menuTarget: TextEditingMenuTarget

    /// `true` when backing a ``SecureField`` (masked bullets, no undo export,
    /// no suggestion combo box, `.secureField` style cascade).
    var isSecureField = false

    /// Minimum width for the text field content area. Small, so an explicit
    /// narrow `.frame(width:)` is honoured (e.g. a 0–255 / "100%" numeric field
    /// that only needs room for a few characters plus the cursor); fields without
    /// a frame still open at ``defaultContentWidth``.
    let minContentWidth = 3

    /// Default visible width for the text field content area when no proposal is given.
    let defaultContentWidth = 20

    var body: Never {
        fatalError("_TextFieldCore renders via Renderable")
    }

    /// Returns the size this text field needs.
    ///
    /// TextField is width-flexible: it has a minimum width but expands
    /// to fill available horizontal space in HStack.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        if axis == .vertical {
            if let read = withLivePromptRead(in: context, measuring: true) {
                return read.verticalSize(proposal: proposal, context: context)
            }
            return verticalSize(proposal: proposal, context: context)
        }
        // The rendered field is `openCap + content + closeCap`, so the total
        // width is the content width plus the two caps. Report that total so a
        // parent (e.g. HStack) allocates the field accurately. A `.plain` field
        // draws no caps, nor does any field at `.mini`, so they cost nothing —
        // the number comes from the style and the control size in both passes,
        // through the one helper, so they cannot disagree.
        let capWidth = FieldChrome.width(
            for: context.environment.textFieldStyle, drawsCaps: context.environment.controlSize.drawsEndCaps)
        let proposedTotal = proposal.width ?? (defaultContentWidth + capWidth)
        return ViewSize(
            width: max(minContentWidth + capWidth, proposedTotal),
            height: 1,
            isWidthFlexible: true,
            isHeightFlexible: false
        ).declaringAsTallAtAnyWidth()
    }

    typealias StateIndex = TextFieldStateIndex

    /// What Return does to this field, for the status bar — `nil` when neither
    /// the field nor an enclosing `.onSubmit` gave it anything to submit to,
    /// which is what suppresses the entry.
    ///
    /// A helper rather than inline in `renderToBuffer`: resolving it inline
    /// took that function past SwiftLint's 100-line ceiling, and gating on
    /// `isFocused` avoids looking up the localised verb on unfocused fields.
    func submitVerb(for handler: TextFieldHandler, isFocused: Bool, in context: RenderContext) -> String? {
        guard isFocused, !context.isMeasuring, handler.onSubmit != nil else { return nil }
        return context.environment.localizationService.frameworkReading(
            LocalizationKey.StatusBar.submit.rawValue, in: context.environment.stringLanguage
        ).text
    }

    // Measured in lane TEXTFMT.
    /// This field with its live placeholder read at the frame's date, having
    /// asked the run loop for a frame at its next change; `nil` when the
    /// placeholder is not live, which is one check of its runs. SwiftUI's
    /// placeholder stays live (measured on macOS 15.8).
    func withLivePromptRead(in context: RenderContext, measuring: Bool) -> Self? {
        guard let read = prompt?.readingLive(declaringIn: context, measuring: measuring) else { return nil }
        var copy = self
        copy.prompt = read
        return copy
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if let read = withLivePromptRead(in: context, measuring: false) { return read.renderToBuffer(context: context) }
        if axis == .vertical { return renderVertical(context: context) }
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let stateStorage = context.requiredStateStorage
        let palette = context.environment.palette
        let cursorStyle = context.environment.textCursorStyle

        // TextField expands to fill available width, less whatever chrome the
        // style draws (two cap cells, or none for `.plain`).
        let chrome = FieldChrome(isHovered: false, in: context.environment)
        let contentWidth = max(minContentWidth, context.availableWidth - chrome.width)

        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context, explicitFocusID: focusID,
            defaultPrefix: isSecureField ? "securefield" : "textfield", propertyIndex: StateIndex.focusID)

        let handler = resolveHandler(
            persistedFocusID: persistedFocusID,
            stateStorage: stateStorage,
            isDisabled: isDisabled,
            context: context)
        FocusRegistration.register(
            context: context, handler: handler, focusID: persistedFocusID)
        let isFocused = FocusRegistration.isFocused(context: context, focusID: persistedFocusID)
        FocusRegistration.publishActivationLabel(submitVerb(for: handler, isFocused: isFocused, in: context), context: context, isFocused: isFocused)

        // Hover state persists across renders; the dispatcher
        // flips it on .entered / .exited events synthesised from
        // motion. Disabled fields suppress the visual effect.
        let hoverKey = StateStorage.StateKey(
            identity: context.identity, propertyIndex: StateIndex.isHovered)
        let hoverBox: StateBox<Bool> = stateStorage.storage(
            for: hoverKey, default: false)
        let isHovered = !isDisabled && hoverBox.value

        // Diagnostic (TUI_DEBUG_FOCUS=1): on every render, log
        // what *this* field's binding is reading, what focus it
        // has, and its identity path. When the visible bug is
        // "I typed Z into Search but it's showing up in Input",
        // the per-field render lines for the surrounding frames
        // tell us immediately whether Input's binding is actually
        // reading searchQuery's @State value, or whether the value
        // is right but landing in the wrong screen position.
        if !context.isMeasuring {
            handler.logFocus("""
                TextField render
                  focusID: \(persistedFocusID)
                  text.wrappedValue: \(handler.focusLogText(text.wrappedValue))
                  isFocused: \(isFocused)
                  isMeasuring: \(context.isMeasuring)
                """)
        }

        handler.driveEdgeDrag(context: context)
        let currentText = text.wrappedValue

        // Input suggestions (``View/textInputSuggestions(_:)``): sync the
        // handler's completions and reserve two trailing columns for the ▾
        // affordance that marks the field as a combo box. Never on SecureField.
        let suggestionMenu =
            isSecureField
            ? nil
            : TextFieldSuggestions.prepare(
                isDisabled: isDisabled, handler: handler, currentText: currentText,
                isFocused: isFocused, context: context)
        let textWidth =
            suggestionMenu != nil ? max(minContentWidth, contentWidth - 2) : contentWidth

        // Build the text field content using shared renderer. The entered text
        // takes a `.style(.control(.textField))` (or `.secureField`) cascade
        // foreground, else the `.foregroundStyle(_:)` in force.
        let stated = TextFieldContentRenderer.statedContentForeground(
            for: isSecureField ? .secureField : .textField, in: context.environment)
        let renderer = TextFieldContentRenderer(
            prompt: prompt,
            isDisabled: isDisabled,
            displayCharacter: displayCharacter(in: context.environment),
            isIdentityASCII: !isSecureField && context.environment.effectiveRedactionReasons.isEmpty,
            surface: chrome.surface,
            contentForeground: stated,
            cursorSpeed: context.environment.indicatorAnimationSpeeds.speed(for: .textCursor),
            appearsActive: context.environment.appearsActive,
            legibilityWeight: context.environment.legibilityWeight,
            promptSpelling: context.textSpelling,
            promptEnvironment: currentText.isEmpty && prompt != nil ? context.environment : nil,
            promptRedaction: context.environment.effectiveRedactionReasons
        )

        let fieldContent = renderer.buildContent(
            text: currentText,
            cursorPosition: handler.cursorPosition,
            selectionRange: handler.selectionRange,
            isFocused: isFocused,
            palette: palette,
            cursorStyle: cursorStyle,
            cursorTimer: context.environment.cursorTimer,
            cursorTiming: context.environment.indicatorCycleTiming,
            contentWidth: textWidth,
            // The text stays where the last frame drew it, while the caret shows.
            keptScroll: isFocused ? handler.drawnScrollCells : nil
        )

        // The caps are half-block glyphs painted in the field surface — they
        // read as the field's rounded ends on any palette. Hover tints them
        // toward the accent so the affordance reads as "I'm clickable" without
        // mimicking the focused look (a focused field signals through its
        // caret, from the text renderer rather than the caps). A `.plain` field
        // has neither cap; `hoveredChrome` is the same chrome the width above
        // came from, re-derived with the hover tint.
        let hoveredChrome = FieldChrome(isHovered: isHovered, in: context.environment)

        // The ▾/▴ combo-box affordance sits inside the field surface, against
        // the trailing cap.
        let disclosure = Self.disclosureGlyph(
            isOpen: suggestionMenu?.isOpen, palette: palette, surface: chrome.surface)
        var buffer = FrameBuffer(
            text: hoveredChrome.open + fieldContent.line + disclosure.text
                + hoveredChrome.close)

        // The caret animates itself: its cells go to the run loop, which
        // repaints them on the cursor clock without re-rendering anything. Past
        // the opening cap, which is the only chrome before the content. See
        // ``AnimatedCellRun``.
        if !context.isMeasuring {
            if let caret = fieldContent.caret {
                buffer.animatedCells = [caret.shifted(byX: chrome.leadingCells, y: 0)]
            }
            handler.insertionPoint = fieldContent.insertionColumn.map { CellPoint(x: chrome.leadingCells + $0, y: 0) }
            handler.drawnScrollCells = fieldContent.scrollStart
        }

        Self.attachFieldClaims(
            to: &buffer, content: fieldContent.claims, chrome: hoveredChrome,
            disclosure: disclosure.claims, contentStart: chrome.leadingCells,
            textWidth: textWidth)

        // Mouse: click focuses the field and drops the caret at the clicked
        // column; dragging selects. Hover rides on the same region. Shared with
        // SecureField. No-op while measuring or disabled.
        if !isDisabled {
            attachMouse(
                to: &buffer, context: context, handler: handler,
                persistedFocusID: persistedFocusID, hoverBox: hoverBox, chrome: chrome,
                textWidth: textWidth, hasSuggestions: suggestionMenu != nil)
        }

        if let suggestionMenu, suggestionMenu.isOpen {
            TextFieldSuggestions.attach(
                menu: suggestionMenu, to: &buffer, handler: handler, context: context)
        }

        return buffer.fadedTextInput(if: isDisabled, text: stated, context: context)
    }

    /// Fetches (or creates) the persistent editing handler from StateStorage
    /// — it maintains the cursor position across renders — and syncs the
    /// per-frame bindings on it.
    /// Registers the click, drag and hover regions.
    ///
    /// The ▾ disclosure occupies the two cells between the content and the closing cap;
    /// clicks there toggle the menu, not the caret. Plus the cap itself, which is leeway
    /// rather than sloppiness: the arrow is ONE cell, the pad to its left already
    /// counts, and a pointer a single cell wide of a target that small has no way to see
    /// the miss coming. The cap is chrome with no click behaviour of its own, so nothing
    /// is taken from anything else — a press on it used to focus the field and drop the
    /// caret at the end, which is not what someone reaching for the arrow meant.
    /// How this field maps each character to its drawn glyph: mask bullets for
    /// `SecureField`, redacted glyphs when redacted, or single-line text display.
    private func displayCharacter(in environment: EnvironmentValues) -> (Character) -> Character {
        if isSecureField { return { _ in TerminalSymbols.maskBullet } }
        return TextFieldHandler.redactedDisplay(environment.effectiveRedactionReasons)
            ?? TextFieldHandler.singleLineDisplayCharacter
    }

    private func attachMouse(
        to buffer: inout FrameBuffer, context: RenderContext, handler: TextFieldHandler,
        persistedFocusID: String, hoverBox: StateBox<Bool>, chrome: FieldChrome,
        textWidth: Int, hasSuggestions: Bool
    ) {
        let leading = chrome.leadingCells
        let disclosureRange: Range<Int>? =
            hasSuggestions
            ? (leading + textWidth)..<(leading + textWidth + 2 + chrome.trailingCells) : nil
        TextFieldMouseHandler.register(
            buffer: &buffer,
            context: context,
            handler: handler,
            persistedFocusID: persistedFocusID,
            hoverBox: hoverBox,
            contentWidth: textWidth,
            displayCharacter: displayCharacter(in: context.environment),
            leadingCapWidth: leading,
            disclosureRange: disclosureRange)
    }

    // Opacity as composition §39: a surface stepped off a faded page is faded.
    /// Everything a field's line owes, in the line's own columns.
    ///
    /// Three sources, each in a different frame, which is the whole reason this is one
    /// function: the CONTENT's claims are in the content's own frame and shift by the
    /// opening cap (the only chrome before it — the same shift the caret takes); the
    /// CAPS' need the finished line's width, because the trailing one sits at its end;
    /// and the ▾'s sit past the content. A faded `.style(.control(.textField))` foreground, a
    /// theme that faded the field surface, and a faded page whose surface now carries
    /// its alpha all arrive here rather than being spent on the escape.
    static func attachFieldClaims(
        to buffer: inout FrameBuffer, content: [OpacityRegion], chrome: FieldChrome,
        disclosure: [OpacityRegion], contentStart: Int, textWidth: Int
    ) {
        buffer.opacityRegions += content.map { $0.shifted(byX: contentStart, y: 0) }
        buffer.opacityRegions += chrome.claims(lineWidth: buffer.width)
        buffer.opacityRegions += disclosure.map {
            $0.shifted(byX: contentStart + textWidth, y: 0)
        }
    }

    /// The combo box's ▾/▴ affordance, drawn inside the field surface against
    /// the trailing cap, or `""` when the field has no suggestion menu.
    static func disclosureGlyph(
        isOpen: Bool?, palette: any Palette, surface: Color?
    ) -> ClaimingRow {
        var row = ClaimingRow()
        guard let isOpen else { return row }
        let caret = isOpen ? DropdownMenu.openCaret : DropdownMenu.closedCaret
        // Two cells — a pad and the arrow — in one run, which is what it always
        // emitted; `ClaimingRow` adds the claim its colours owe and states them
        // opaquely. Both can be faded: the ink is `foregroundSecondary` and the field
        // is the derived field surface.
        row.append(
            " " + caret, cells: 2, ink: palette.foregroundSecondary, field: surface)
        return row
    }
    func resolveHandler(
        persistedFocusID: String,
        stateStorage: StateStorage,
        isDisabled: Bool,
        context: RenderContext
    ) -> TextFieldHandler {
        let handlerKey = StateStorage.StateKey(
            identity: context.identity, propertyIndex: StateIndex.handler)
        let handlerBox: StateBox<TextFieldHandler> = stateStorage.storage(
            for: handlerKey,
            default: TextFieldHandler(
                focusID: persistedFocusID,
                text: text,
                canBeFocused: !isDisabled,
                clipboard: context.environment.clipboardAccess,
                bell: context.environment.terminalBell
            )
        )
        let handler = handlerBox.value
        handler.text = text
        handler.canBeFocused = !isDisabled
        handler.declinesAutomaticFocus = context.environment.declinesAutomaticFocus
        // Redacted, the field hides its text, and then it behaves as a
        // SecureField does for every way the text could get out — no copy or
        // cut, no kill to yank, a word motion one character, a double-click
        // selecting all of it (the owner, 2026-11-10: hidden text "should not
        // reveal its contents in any way"; ``TextFieldHandler/isSecure``).
        handler.isSecure = isSecureField || context.environment.effectiveRedactionReasons.replacesContent
        menuTarget.handler = handler
        // Compose the per-field closure with any cascading `.onSubmit(of:)` in
        // scope that matches this field's role (.text by default). Stays nil when
        // there's nothing to run, so Return still falls through to a dialog's
        // default button.
        handler.onSubmit = combinedSubmitAction(
            perField: onSubmitAction,
            cascading: context.environment.submitActions,
            role: context.environment.submitTriggerRole)
        handler.onReturnCommit = returnCommitAction
        handler.onEditingChanged = onEditingChangedAction
        handler.textContentType = context.environment.textContentType
        // The app's undo manager, which the field's edits are registered with,
        // and where the field leaves them when it goes away. `SecureField`
        // leaves both nil: a secure field's typing is not something to undo from
        // elsewhere.
        handler.undoManager = isSecureField ? nil : context.environment.undoManager
        handler.departedUndoSteps = isSecureField ? nil : context.environment.departedUndoSteps
        handler.selectionAffinity = context.environment.textSelectionAffinity
        // One line until a vertical field's render says otherwise, so a field
        // that changes axis between frames does not keep the old one's keys.
        // A drawing render's to say: a measure's probe width would leave the
        // keys moving by rows nobody sees (`TextField+Vertical`).
        if !context.isMeasuring { handler.wrapWidth = nil }
        // The channel first: carrying the selection through an edit of the
        // app's asks it whether the app wrote a selection of its own too.
        handler.selectionChannel = selection
        handler.clampCursorPosition()
        // The app's write since the field wrote followed, after the caret,
        // which a run of typing the write was folded into goes on from. A
        // barrier (a field cleared on submit): its steps leave the manager
        // now, not at the field's next key, so the bar and the undo keys do
        // not go on offering undos that do nothing.
        if !context.isMeasuring { handler.followAppWriteInHistory(drawnInPass: stateStorage.currentPass, under: context.environment.transaction) }
        // The app's selection is taken by the render that draws it.
        if !isSecureField, !context.isMeasuring { handler.exchangeSelectionWithApp(context: context) }
        return handler
    }
}
