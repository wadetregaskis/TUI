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
            content: _SecureFieldCore(
                text: text,
                prompt: fieldPrompt(prompt, title: label, titleIsPlaceholder: titleIsPlaceholder),
                focusID: focusID,
                isDisabled: isDisabled,
                onSubmitAction: onSubmitAction,
                menuTarget: menuTarget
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

// MARK: - Internal Core View

/// StateStorage property indices for ``_SecureFieldCore``.
/// Lifted out of the struct to mirror the
/// ``_TextFieldCore`` arrangement and keep the indices
/// named.
private enum SecureFieldStateIndex {
    static let handler = 0
    static let focusID = 1
    static let isHovered = 2
}

/// Internal view that handles the actual rendering of SecureField.
private struct _SecureFieldCore: View, Renderable, Layoutable {
    let text: Binding<String>
    /// The placeholder, a `var` for the reason `_TextFieldCore`'s is.
    var prompt: Text?
    let focusID: String?
    let isDisabled: Bool
    let onSubmitAction: (() -> Void)?
    /// Where the field's context menu finds the handler.
    let menuTarget: TextEditingMenuTarget

    private typealias StateIndex = SecureFieldStateIndex

    /// Minimum width for the secure field content area. Small, so an explicit
    /// narrow `.frame(width:)` is honoured; unframed fields open at
    /// ``defaultContentWidth``.
    private let minContentWidth = 3

    /// Default visible width for the secure field content area when no proposal is given.
    private let defaultContentWidth = 20

    var body: Never {
        fatalError("_SecureFieldCore renders via Renderable")
    }

    /// Returns the size this secure field needs.
    ///
    /// SecureField is width-flexible: it has a minimum width but expands
    /// to fill available horizontal space in HStack.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // The rendered field is `openCap + content + closeCap`, so the total
        // width is the content width plus the two caps. Report that total so a
        // parent (e.g. HStack) allocates the field accurately. A `.plain` field
        // draws no caps; the count comes from the style through the one helper
        // both passes use.
        let capWidth = FieldChrome.width(
            for: context.environment.textFieldStyle, drawsCaps: context.environment.controlSize.drawsEndCaps)
        let proposedTotal = proposal.width ?? (defaultContentWidth + capWidth)
        return ViewSize(
            width: max(minContentWidth + capWidth, proposedTotal),
            height: 1,
            isWidthFlexible: true,
            isHeightFlexible: false
        )
    }

    func submitVerb(for handler: TextFieldHandler, isFocused: Bool, in context: RenderContext) -> String? {
        guard isFocused, !context.isMeasuring, handler.onSubmit != nil else { return nil }
        return context.environment.localizationService.frameworkReading(
            LocalizationKey.StatusBar.submit.rawValue, in: context.environment.stringLanguage
        ).text
    }

    func resolveHandler(
        persistedFocusID: String, stateStorage: StateStorage, isDisabled: Bool, context: RenderContext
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
        handler.isSecure = true
        menuTarget.handler = handler
        handler.onSubmit = combinedSubmitAction(
            perField: onSubmitAction,
            cascading: context.environment.submitActions,
            role: context.environment.submitTriggerRole)
        handler.textContentType = context.environment.textContentType
        handler.clampCursorPosition()
        if !context.isMeasuring {
            handler.followAppWriteInHistory(
                drawnInPass: stateStorage.currentPass, under: context.environment.transaction)
        }
        return handler
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // A live placeholder read at the frame's date, as `_TextFieldCore` reads one.
        if let read = prompt?.readingLive(declaringIn: context, measuring: false) {
            var copy = self
            copy.prompt = read
            return copy.renderToBuffer(context: context)
        }
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let stateStorage = context.stateStorage!
        let palette = context.environment.palette
        let cursorStyle = context.environment.textCursorStyle

        // SecureField expands to fill available width, less whatever chrome the
        // style draws (two cap cells, or none for `.plain`).
        let chrome = FieldChrome(isHovered: false, in: context.environment)
        let contentWidth = max(minContentWidth, context.availableWidth - chrome.width)

        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "securefield",
            propertyIndex: StateIndex.focusID
        )

        let handler = resolveHandler(
            persistedFocusID: persistedFocusID, stateStorage: stateStorage, isDisabled: isDisabled, context: context)
        FocusRegistration.register(
            context: context, handler: handler, focusID: persistedFocusID)
        let isFocused = FocusRegistration.isFocused(context: context, focusID: persistedFocusID)
        // Return submits, when the field or an enclosing `.onSubmit` gave it
        // something to submit to.
        FocusRegistration.publishActivationLabel(
            submitVerb(for: handler, isFocused: isFocused, in: context), context: context, isFocused: isFocused)

        // Hover state persists across renders; the dispatcher
        // flips it on .entered / .exited events synthesised
        // from motion. Disabled / focused fields suppress the
        // visual effect — same suppression as TextField.
        let hoverKey = StateStorage.StateKey(
            identity: context.identity, propertyIndex: StateIndex.isHovered)
        let hoverBox: StateBox<Bool> = stateStorage.storage(
            for: hoverKey, default: false)
        let isHovered = !isDisabled && hoverBox.value

        let currentText = text.wrappedValue

        // Build the secure field content using shared renderer
        // The entered text takes a `.style(.control(.secureField))` cascade
        // foreground, else the `.foregroundStyle(_:)` in force, as a TextField's does.
        let stated = TextFieldContentRenderer.statedContentForeground(for: .secureField, in: context.environment)
        let renderer = TextFieldContentRenderer(
            prompt: prompt,
            isDisabled: isDisabled,
            displayCharacter: { _ in TerminalSymbols.maskBullet },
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
            contentWidth: contentWidth,
            // The bullets stay where the last frame drew them, as a field's text does.
            keptScroll: isFocused ? handler.drawnScrollCells : nil
        )

        // The caps are half-block glyphs painted in the field surface — they
        // read as the field's rounded ends on any palette, and hover tints them
        // toward the accent so the affordance reads as "I'm clickable", the same
        // visual language as TextField. A focused field shows the bump too —
        // focus is drawn by the caret, not by the caps, so the two never ask
        // for the same cell. A `.plain` field has no caps at all.
        let hoveredChrome = FieldChrome(isHovered: isHovered, in: context.environment)
        var buffer = FrameBuffer(
            text: hoveredChrome.open + fieldContent.line + hoveredChrome.close)

        // The caret animates itself — see the note in TextField. Past the
        // opening cap, which is the only chrome before the content.
        // And where the run loop parks the terminal's cursor, past the cap too.
        if !context.isMeasuring {
            if let caret = fieldContent.caret { buffer.animatedCells = [caret.shifted(byX: chrome.leadingCells, y: 0)] }
            handler.insertionPoint = fieldContent.insertionColumn.map { CellPoint(x: chrome.leadingCells + $0, y: 0) }
            handler.drawnScrollCells = fieldContent.scrollStart
        }

        // The content's translucent colours, shifted by exactly what the caret is
        // shifted by — both are in the content's own frame, and the opening cap is
        // the only chrome before it. A faded `.style(.control(.textField))` foreground, or a
        // theme that faded the field surface, arrives here rather than being spent
        // on the escape. §30.
        buffer.opacityRegions += fieldContent.claims.map {
            $0.shifted(byX: chrome.leadingCells, y: 0)
        }
        // The caps, which the content renderer knows nothing about — `hoveredChrome`'s,
        // because that is the chrome actually drawn, and asked of the finished line's
        // width because the trailing cap sits at its end. `TextField`'s twin, through
        // the same `FieldChrome.claims(lineWidth:)`: this file and that one have
        // drifted before, which is why the arithmetic is not repeated in either.
        buffer.opacityRegions += hoveredChrome.claims(lineWidth: buffer.width)

        // Mouse: click focuses the field and drops the caret at the clicked
        // column (masked cells map to indices just like TextField); dragging
        // selects. Hover rides on the same region. Shared with TextField.
        if !isDisabled {
            TextFieldMouseHandler.register(
                buffer: &buffer,
                context: context,
                handler: handler,
                persistedFocusID: persistedFocusID,
                hoverBox: hoverBox,
                contentWidth: contentWidth,
                displayCharacter: { _ in TerminalSymbols.maskBullet },
                leadingCapWidth: chrome.leadingCells)
        }

        return buffer.fadedTextInput(if: isDisabled, text: stated, context: context)
    }
}
