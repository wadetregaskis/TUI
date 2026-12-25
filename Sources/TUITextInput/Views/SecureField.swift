//  🖥️ TUI — A Terminal UI framework for Swift
//  SecureField.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - SecureField

/// A control for secure text entry, where the display masks the user's input.
///
/// Use `SecureField` when you need to collect sensitive data like passwords.
/// The field behaves identically to `TextField` but displays bullet characters
/// (●) instead of the actual text.
///
/// ## Rendering
///
/// The secure field renders masked text with a visible cursor when focused.
/// When empty and unfocused, it displays the prompt text in dim styling.
///
/// ```
/// Unfocused, empty:     Enter password...       (prompt in dim)
/// Unfocused, with text: ●●●●●●●●                (bullets)
/// Focused, empty:       ❙ █                   ❙ (cursor, bars pulse)
/// Focused, with text:   ❙ ●●●●█●●●            ❙ (bullets + cursor)
/// ```
///
/// The bullets are drawn in the ``View/foregroundStyle(_:)-(S)`` in force, as
/// SwiftUI's are, by ``TextField``'s rules: a `.style(.control(.secureField))`
/// foreground wins over it, and the prompt, the caret and the selection keep
/// their own colours.
///
/// ## Keyboard Controls
///
/// | Key | Action |
/// |-----|--------|
/// | Any printable | Insert character at cursor |
/// | Backspace | Delete character before cursor |
/// | Delete | Delete character at cursor |
/// | Left | Move cursor left |
/// | Right | Move cursor right |
/// | Option+Left / Right, Option+B / F | Move one character — never a word |
/// | Option+Backspace / Delete | Delete one character — never a word |
/// | Home / Ctrl+A | Move cursor to start |
/// | End / Ctrl+E | Move cursor to end |
/// | Ctrl+B / Ctrl+F | Back / forward one character |
/// | Ctrl+D | Delete forward |
/// | Ctrl+K | Delete to the end, keeping nothing for Ctrl+Y |
/// | Ctrl+Y | Nothing: the field keeps no kill |
/// | Ctrl+T | Transpose the two characters around the cursor |
/// | Option+Ctrl+A | Select all |
/// | Ctrl+C / Ctrl+X | Nothing — see below. With nothing selected they pass on to the app |
/// | Ctrl+V | Paste at cursor |
/// | Ctrl+Z | Undo |
/// | Ctrl+U | Erase the entire field |
/// | Ctrl+W | Delete one character before the cursor — never a word |
/// | Enter | Trigger onSubmit action |
///
/// The Control chords are the ones ``TextField`` answers, and give way to an
/// app's keyboard shortcut the same way; the table there has the rest.
///
/// ## The contents never leave the field
///
/// Cut and copy are refused, as they are in SwiftUI ("prevents anyone from
/// cutting or copying the field's contents") and in AppKit's
/// `NSSecureTextField`. Masking alone would not achieve that: the bullets are
/// drawn at render time and the field holds the real string, so a copy would
/// have handed the password to `pbcopy`. Paste still works — the promise is
/// one-directional, and pasting in is how a password manager fills the field.
///
/// Two more things differ from ``TextField``, both as `NSSecureTextField` does
/// them (measured on macOS 15.8). Ctrl+K deletes to the end without keeping
/// what it deleted, so no part of a password waits in the field for a Ctrl+Y.
/// And the word commands (Option with the arrows, B and F, Backspace and
/// Delete) go one character at a time, so none of them shows where the words of
/// the hidden text break.
///
/// # Basic Example
///
/// ```swift
/// @State var password = ""
///
/// SecureField("Password", text: $password)
/// ```
///
/// # With Prompt
///
/// ```swift
/// SecureField("Password", text: $password, prompt: Text("Required"))
/// ```
///
/// # With Submit Action
///
/// ```swift
/// SecureField("Password", text: $password)
///     .onSubmit {
///         authenticate()
///     }
/// ```
public struct SecureField<Label: View> {
    /// The label view describing the field's purpose.
    let label: Label

    /// The binding to the text content.
    let text: Binding<String>

    /// Optional prompt text shown when the field is empty.
    let prompt: Text?

    /// The unique focus identifier.
    var focusID: String?

    /// Whether the secure field is disabled.
    var isDisabled: Bool

    /// Action to perform when the user submits (presses Enter).
    var onSubmitAction: (() -> Void)?

    /// Whether the title stands in for a missing prompt while the field is
    /// empty: `false` in a ``Form``, as for a ``TextField``.
    var titleIsPlaceholder = true

    /// Where the field's context menu finds its handler — see ``TextField``.
    @State private var menuTarget = TextEditingMenuTarget()

    /// The content and behavior of this view.
    @MainActor @ViewBuilder public var body: some View {
        _StyledFieldFrame(
            content: _TextFieldCore(
                label: label,
                text: text,
                prompt: fieldPrompt(prompt, title: label, titleIsPlaceholder: titleIsPlaceholder),
                focusID: focusID,
                isDisabled: isDisabled,
                onSubmitAction: onSubmitAction,
                returnCommitAction: nil,
                onEditingChangedAction: nil,
                axis: .horizontal,
                selection: nil,
                menuTarget: menuTarget,
                isSecureField: true
            )
        )
        .textEditingMenu(menuTarget, isDisabled: isDisabled)
    }
}
extension SecureField: View {}

// MARK: - SecureField Initializers (String Label)

extension SecureField where Label == Text {
    /// Creates a secure field with a localized label.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the field's title, describing its purpose.
    ///   - text: The secret the field edits, drawn as bullets.
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>) {
        self.init(title: Text(titleKey), text: text, prompt: nil)
    }

    /// Creates a secure field with a localized label and a prompt.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the field's title, describing its purpose.
    ///   - text: The secret the field edits, drawn as bullets.
    ///   - prompt: A `Text` providing guidance on what to type into the field.
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?) {
        self.init(title: Text(titleKey), text: text, prompt: prompt)
    }

    /// The field the key initializers make: the key's `Text` is its title, and
    /// its placeholder where no prompt is given, as `TextField`'s is — its
    /// Markdown parsed, and live where the key has a live value.
    private init(title: Text, text: Binding<String>, prompt: Text?) {
        self.label = title
        self.text = text
        self.prompt = prompt
        self.focusID = nil
        self.isDisabled = false
        self.onSubmitAction = nil
    }

    /// Creates a secure field with a text label generated from a title string.
    ///
    /// Generic over `StringProtocol`, which is both SwiftUI's own spelling and
    /// what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey`` for why the concrete-`String` spelling does not.
    ///
    /// - Parameters:
    ///   - title: The field's title, which says what to type, shown as written.
    ///   - text: The secret the field edits, drawn as bullets.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, text: Binding<String>) {
        self.label = Text(title)
        self.text = text
        self.prompt = nil
        // Auto-generated focusID from view identity (collision-free)
        self.focusID = nil
        self.isDisabled = false
        self.onSubmitAction = nil
    }

    /// Creates a secure field with a prompt.
    ///
    /// Generic over `StringProtocol` for the same reason as
    /// ``init(_:text:)-(S,_)``. Only the title is a key: `prompt` is already a
    /// ``Text``, which did its own lookup where it was written.
    ///
    /// - Parameters:
    ///   - title: The field's title, which says what to type, shown as written.
    ///   - text: The secret the field edits, drawn as bullets.
    ///   - prompt: A hint at what to type, shown dimmed while the field is
    ///     empty.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?) {
        self.label = Text(title)
        self.text = text
        self.prompt = prompt
        // Auto-generated focusID from view identity (collision-free)
        self.focusID = nil
        self.isDisabled = false
        self.onSubmitAction = nil
    }
}

// MARK: - SecureField Initializers (ViewBuilder Label)

extension SecureField {
    /// Creates a secure field with a custom label.
    ///
    /// Use this initializer when you need a custom label view instead of a simple string.
    ///
    /// # Example
    ///
    /// ```swift
    /// SecureField(text: $password, prompt: Text("Required")) {
    ///     HStack {
    ///         Text("Password").bold()
    ///         Text("*").foregroundStyle(.red)
    ///     }
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - text: The secret the field edits, drawn as bullets.
    ///   - prompt: A hint at what to type, shown dimmed while the field is
    ///     empty.
    ///   - label: The field's label, which says what secret goes in it.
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
    }
}

// MARK: - SecureField Modifiers

extension SecureField {
    /// Creates a disabled version of this secure field.
    ///
    /// Disabled once, it stays disabled: as with `View.disabled(_:)`, a later
    /// `.disabled(false)` does not enable it again.
    ///
    /// - Parameter disabled: Whether the secure field is disabled.
    /// - Returns: A new secure field with the disabled state.
    public func disabled(_ disabled: Bool = true) -> SecureField {
        var copy = self
        copy.isDisabled = isDisabled || disabled
        return copy
    }

    /// Adds an action to perform when the user submits (presses Enter).
    ///
    /// Use this modifier to invoke an action when the user presses Enter
    /// while the secure field has focus.
    ///
    /// # Example
    ///
    /// ```swift
    /// SecureField("Password", text: $password)
    ///     .onSubmit {
    ///         authenticate()
    ///     }
    /// ```
    ///
    /// Applied more than once, every action runs, the first applied first, as
    /// SwiftUI runs every `.onSubmit` a submission reaches, the nearest first.
    ///
    /// - Parameter action: The action to perform on submit.
    /// - Returns: A secure field that performs the action on submit.
    public func onSubmit(_ action: @escaping () -> Void) -> SecureField {
        var copy = self
        copy.onSubmitAction = onSubmitAction.map { first in { first(); action() } } ?? action
        return copy
    }

    /// Sets a custom focus identifier for this secure field.
    ///
    /// - Parameter id: The unique focus identifier.
    /// - Returns: A secure field with the specified focus identifier.
    public func focusID(_ id: String) -> SecureField {
        var copy = self
        copy.focusID = id
        return copy
    }
}
