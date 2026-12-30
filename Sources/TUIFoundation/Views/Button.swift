//  🖥️ TUI — A Terminal UI framework for Swift
//  Button.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Button Role

/// What a button is for: cancelling, deleting, closing or confirming.
///
/// A role tells TUI what pressing the button means, so it can style the
/// button to suit and, in alerts and dialogs, put it in its usual place
/// among the others.
///
/// - `cancel`: A button that cancels the current operation. Placed on the left.
/// - `destructive`: A button that deletes data or performs an irreversible action.
public struct ButtonRole: Equatable, Sendable {
    let rawValue: String

    private init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    /// A role that indicates a cancellation action.
    ///
    /// Cancel buttons are placed on the left side in alerts and dialogs.
    /// Pressing ESC triggers the cancel action if one exists.
    public static let cancel = Self("cancel")

    /// A role that indicates a destructive action.
    ///
    /// Destructive buttons are styled with the error colour to indicate danger.
    /// Use for buttons that delete user data or perform irreversible operations.
    public static let destructive = Self("destructive")

    /// The role of a button that ends what is under way and keeps the work.
    ///
    /// Closing differs from cancelling: nothing done so far is thrown away.
    public static let close = Self("close")

    /// The role of a button that accepts what is under way and carries it out.
    public static let confirm = Self("confirm")

    /// The key for the title a button with this role and no label of its own
    /// shows — see ``Button/init(role:action:)``.
    var defaultTitleKey: LocalizationKey.Button {
        switch rawValue {
        case "cancel": .cancel
        case "destructive": .delete
        case "close": .close
        default: .done
        }
    }
}

/// The default label to use for a button: the title its role implies.
///
/// You don't use this type directly; ``Button/init(role:action:)`` shows it.
nonisolated public struct DefaultButtonLabel: View {
    let role: ButtonRole

    @MainActor public var body: some View {
        Text(localized: role.defaultTitleKey)
    }
}

// MARK: - Button

/// An interactive button that triggers an action when pressed.
///
/// Buttons can receive focus and respond to keyboard input (Enter or Space).
/// They display differently when focused to indicate the current selection.
///
/// ## Styling
///
/// A button's appearance is controlled by its ``ButtonStyle``, applied with
/// the ``View/buttonStyle(_:)-59pbq`` modifier rather than an initialiser argument —
/// mirroring SwiftUI:
///
/// ```swift
/// Button("Submit") { handleSubmit() }
///     .buttonStyle(.borderedProminent)
/// ```
///
/// The default style renders a single-line bracketed button, `▐ Label ▌`.
/// The ``PlainButtonStyle`` renders just the label with no brackets.
///
/// The label is drawn in the ``View/foregroundStyle(_:)-(S)`` in force, in
/// every style, as SwiftUI's borderless, plain and link buttons draw it, and its
/// bordered ones on iOS (macOS draws those with AppKit, which ignores it); a
/// destructive role's colour wins over it. Without one, each style's own colour.
///
/// # Basic Example
///
/// ```swift
/// Button("Submit") {
///     handleSubmit()
/// }
/// ```
///
/// # Destructive Button
///
/// ```swift
/// Button("Delete", role: .destructive) {
///     handleDelete()
/// }
/// ```
nonisolated public struct Button: View {
    /// The button's label text (used by the built-in styles' string path; empty
    /// when the button was built with a `@ViewBuilder` label — see ``labelView``).
    let label: String

    /// A composed `@ViewBuilder` label, type-erased, or `nil` for a string label.
    ///
    /// `Button` is deliberately **not** generic over its label (unlike SwiftUI's
    /// `Button<Label>`): terminal idioms collect buttons into homogeneous arrays
    /// (``ButtonRow``, ``AlertPanel``'s `[Button]`), which a generic label type would
    /// break. Erasing the label keeps `Button` a single concrete type while still
    /// matching SwiftUI's `Button(action:label:)` call syntax.
    let labelView: AnyView?

    /// Where ``label``'s words came from, when they were read from a key:
    /// read again when the button is drawn where a subtree's `\.locale`
    /// names another language, as a `Text` made from a key is. `nil` for a
    /// title displayed as written, and for a styled key, whose ``labelView`` is
    /// a `Text` that reads itself again. A reference — the source a `Text` of
    /// the key would hold — so it costs the button one word, among its other
    /// words, where the key itself cost 72 bytes and padding
    /// (`ControlLayoutPaddingTests`).
    private(set) var localizedTitle: LocalizedTextSource?

    /// The action to perform when pressed: ``action``.
    private let storedAction: () -> Void

    /// The action to perform when pressed. Read on the main actor, where a
    /// button is pressed: what makes keeping a `@MainActor` closure as a plain
    /// one sound (``Button/mainActorAction(_:)``).
    @MainActor package var action: () -> Void { storedAction }

    /// The button's semantic role.
    ///
    /// Roles affect button ordering in alerts/dialogs and can trigger
    /// automatic styling. Cancel buttons appear on the left; destructive
    /// buttons use error colouring.
    package let role: ButtonRole?

    /// The unique focus identifier.
    ///
    /// If `nil`, automatically generated from the view's identity path.
    /// Use the `.focusID()` modifier to override.
    var focusID: String?

    /// The pop-up menu this button triggers, or `nil` for an ordinary button.
    /// A trigger runs its action on the PRESS rather than the release — see
    /// ``menuTrigger(_:)``.
    ///
    /// Internal: the only thing that wants it is a menu's own collapsed control.
    /// One word (a reference), and ahead of ``isDisabled`` so the one-byte flag
    /// ends the struct rather than leaving seven bytes of padding before it —
    /// `ControlLayoutPaddingTests` pins both.
    var triggeredMenu: MouseEventDispatcher.OpenedPopup?

    /// Whether the button is disabled.
    ///
    /// Set with the ``disabled(_:)`` modifier.
    package var isDisabled: Bool

    /// Creates a button with a localised label and an action.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``. A `String` you computed binds to
    /// ``init(_:action:)-(S,_)`` and is shown as written.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the button's label.
    ///   - action: The action to perform when pressed.
    public init(
        _ titleKey: LocalizedStringKey,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(storedAction: Self.mainActorAction(action), titleKey: titleKey, role: nil)
    }

    /// Creates a button with a title and action, displayed as written.
    ///
    /// Generic over `StringProtocol`, which is both SwiftUI's own spelling and
    /// what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey`` for why the concrete-`String` spelling does not.
    ///
    /// - Parameters:
    ///   - title: The button's label text.
    ///   - action: The action to perform when pressed.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(storedAction: Self.mainActorAction(action), title: title, role: nil)
    }

    /// Creates a button with an optional role for semantic meaning.
    ///
    /// Use this initialiser to create buttons with roles like `.cancel` or `.destructive`.
    /// The role affects button ordering in alerts and can influence styling.
    ///
    /// This matches the SwiftUI signature:
    /// `init(_ title: S, role: ButtonRole?, action: () -> Void)`
    ///
    /// - Parameters:
    ///   - titleKey: The key for the button's label — a literal is looked up.
    ///   - role: An optional semantic role describing the button.
    ///   - action: The action to perform when pressed.
    public init(
        _ titleKey: LocalizedStringKey,
        role: ButtonRole?,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(storedAction: Self.mainActorAction(action), titleKey: titleKey, role: role)
    }

    /// A key's title and an action kept as it is. The action comes first so
    /// that a trailing closure can never bind to it, as it would otherwise beat
    /// the public initialisers for a caller in this module.
    init(storedAction: @escaping () -> Void, titleKey: LocalizedStringKey, role: ButtonRole?) {
        // A key whose Markdown styles it is drawn as its `Text`, as SwiftUI's
        // is; the plain words stay the title.
        let title = titleKey.resolvedLocalizedTitle
        self.label = title.plain
        let styled = title.styled ?? (title.plain.contains(where: \.isNewline) ? Text(title.plain) : nil)
        self.labelView = styled.map { AnyView($0) }
        self.storedAction = storedAction
        self.role = role
        self.focusID = nil
        self.isDisabled = false
        self.localizedTitle = title.source
    }

    /// Creates a button with a role and a title displayed as written.
    ///
    /// Generic over `StringProtocol` for the same reason as
    /// ``init(_:action:)-(S,_)``.
    ///
    /// - Parameters:
    ///   - title: The button's label text.
    ///   - role: An optional semantic role describing the button.
    ///   - action: The action to perform when pressed.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S,
        role: ButtonRole?,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(storedAction: Self.mainActorAction(action), title: title, role: role)
    }

    /// A title displayed as written and an action kept as it is.
    init<S: StringProtocol>(storedAction: @escaping () -> Void, title: S, role: ButtonRole?) {
        self.label = String(title)
        // A string is drawn as one row; a title of more is drawn as its `Text`.
        self.labelView = title.contains(where: \.isNewline) ? AnyView(Text(String(title))) : nil
        self.storedAction = storedAction
        self.role = role
        // Auto-generated focusID from view identity (collision-free)
        self.focusID = nil
        self.isDisabled = false
    }

    /// Creates a button that displays a default label: the title its role
    /// implies — Cancel, Close, Done (`.confirm`) or Delete (`.destructive`),
    /// in the current language.
    ///
    /// SwiftUI draws a glyph for some of these in a toolbar; a word reads
    /// better in a row of terminal buttons.
    ///
    /// - Parameters:
    ///   - role: The button's role.
    ///   - action: The action to perform when pressed.
    public init(role: ButtonRole, action: @escaping @MainActor () -> Void) {
        self.init(storedAction: Self.mainActorAction(action), role: role)
    }

    /// A role's default title and an action kept as it is.
    init(storedAction: @escaping () -> Void, role: ButtonRole) {
        let key = role.defaultTitleKey.rawValue
        let reading = LocalizationService.shared.frameworkReading(key, in: nil)
        self.init(storedAction: storedAction, title: reading.text, role: role)
        localizedTitle = LocalizedTextSource.interned(
            LocalizedStringKey(key), tableName: nil, bundle: nil, language: reading.language, locale: nil,
            isFramework: true)
    }

    /// Creates a button with a custom `@ViewBuilder` label.
    ///
    /// Mirrors SwiftUI's `Button(action:label:)`. The label can be any view
    /// (e.g. styled `Text`, or a glyph + text in an `HStack`); the built-in
    /// styles render it inside their chrome, a plain `Text` label picking up the
    /// style's tint via the foreground environment.
    ///
    /// - Parameters:
    ///   - action: The action to perform when pressed.
    ///   - label: A view builder producing the button's label.
    public init<Label: View>(
        action: @escaping @MainActor () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.init(storedAction: Self.mainActorAction(action), role: nil, label: label)
    }

    /// Makes a button from a primitive button style's configuration.
    ///
    /// Use it inside a ``PrimitiveButtonStyle``'s
    /// ``PrimitiveButtonStyle/makeBody(configuration:)`` to build the button the
    /// style was applied over — the style in force outside it, not the style
    /// itself — and add to it:
    ///
    /// ```swift
    /// struct RedBorderedButtonStyle: PrimitiveButtonStyle {
    ///     func makeBody(configuration: Configuration) -> some View {
    ///         Button(configuration)
    ///             .border(.red)
    ///     }
    /// }
    /// ```
    ///
    /// - Parameter configuration: What the style was handed to describe the
    ///   button: its label, action and role.
    public init(_ configuration: PrimitiveButtonStyleConfiguration) {
        self.label = configuration.label.title
        self.labelView = configuration.label.view
        self.storedAction = configuration.buttonAction ?? configuration.action
        self.role = configuration.role
        self.focusID = configuration.focusID
        self.triggeredMenu = configuration.triggeredMenu
        self.isDisabled = false
    }

    /// Creates a button with a semantic role and a custom `@ViewBuilder` label.
    ///
    /// Mirrors SwiftUI's `Button(role:action:label:)`.
    ///
    /// - Parameters:
    ///   - role: An optional semantic role describing the button.
    ///   - action: The action to perform when pressed.
    ///   - label: A view builder producing the button's label.
    public init<Label: View>(
        role: ButtonRole?,
        action: @escaping @MainActor () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.init(storedAction: Self.mainActorAction(action), role: role, label: label)
    }

    /// A composed label and an action kept as it is.
    init<Label: View>(storedAction: @escaping () -> Void, role: ButtonRole?, @ViewBuilder label: () -> Label) {
        self.label = ""
        self.labelView = AnyView(label())
        self.storedAction = storedAction
        self.role = role
        self.focusID = nil
        self.isDisabled = false
    }

    /// `button`, running `action` instead of its own: a dismissal
    /// confirmation's buttons (`DismissalConfirmation.swift`, TUIPresentation)
    /// run the pending dismissal after their own action.
    ///
    /// Here, not beside its caller, because an initialiser in an extension
    /// declared in another module may not assign a struct's stored properties
    /// one by one (it has to delegate to an initialiser of the type's own
    /// module), and this one copies them all.
    package init(_ button: Self, action: @escaping () -> Void) {
        self.label = button.label
        self.labelView = button.labelView
        self.localizedTitle = button.localizedTitle
        self.storedAction = action
        self.role = button.role
        self.focusID = button.focusID
        self.isDisabled = button.isDisabled
        self.triggeredMenu = button.triggeredMenu
    }

    @MainActor public var body: some View {
        _ButtonCore(
            label: label,
            labelView: labelView,
            localizedTitle: localizedTitle,
            action: action,
            role: role,
            focusID: focusID,
            triggeredMenu: triggeredMenu,
            isDisabled: isDisabled
        )
    }
}

/// Its action never sizes it: a measure's key leaves it out, and the draw,
/// which nothing serves by a measure's key, registers the action it holds
/// (``_SizedWithoutItsActions``; H-99c).
extension Button: _SizedWithoutItsActions {}

/// The core a button draws as holds the same action, and is measured as the
/// button is.
extension _ButtonCore: _SizedWithoutItsActions {}

/// Memoized as an app's own view is while a `TimelineView` is live, so a
/// button beside the timeline is not drawn again at each of its entries
/// (``_PlainMemoizedBesideTimelines``).
extension Button: _PlainMemoizedBesideTimelines {}

/// How two buttons compare for the plain memo (``_PlainMemoizedBesideTimelines``):
/// by their fields, as an app's view compares, except that the label a
/// `@ViewBuilder` made, erased in an `AnyView`, is compared by the view it
/// erases (``AnyView/valuesEqual(_:_:strict:plans:)``), where an existential
/// field would leave the button with no comparison at all. The action is a
/// closure, which a strict comparison counts as changed and any other ignores.
extension Button: _ValueComparing {
    package static var comparedPayloads: [Any.Type] { [] }

    package static func valuesEqual(
        _ lhs: UnsafeRawPointer, _ rhs: UnsafeRawPointer, strict: Bool, plans: ValueHashPlans
    ) -> Bool {
        let left = unsafe lhs.assumingMemoryBound(to: Self.self).pointee
        let right = unsafe rhs.assumingMemoryBound(to: Self.self).pointee
        guard !strict, left.label == right.label, left.localizedTitle == right.localizedTitle,
            left.role == right.role, left.focusID == right.focusID, left.triggeredMenu === right.triggeredMenu,
            left.isDisabled == right.isDisabled
        else { return false }
        switch (left.labelView, right.labelView) {
        case (nil, nil): return true
        case (let leftLabel?, let rightLabel?):
            return AnyView.valuesEqual(leftLabel, rightLabel, strict: strict, plans: plans)
        default: return false
        }
    }
}

// Here, not in `Button+LocalizedTitle.swift`: it sets ``localizedTitle``,
// whose setter is this file's.
extension Button {
    /// A button titled with one of TUI's own words, which follows a subtree's
    /// `\.locale` as a SwiftUI control's own words do — what TUI's controls
    /// make their buttons with, where they once read the word when the button
    /// was made and kept it.
    package init(
        localized key: some FrameworkLocalizationKey, role: ButtonRole? = nil, action: @escaping () -> Void
    ) {
        let reading = LocalizationService.shared.frameworkReading(key.rawValue, in: nil)
        self.init(storedAction: action, title: reading.text, role: role)
        localizedTitle = LocalizedTextSource.interned(
            LocalizedStringKey(key.rawValue), tableName: nil, bundle: nil, language: reading.language, locale: nil,
            isFramework: true)
    }
}

// MARK: - Button Convenience Modifiers

@MainActor extension Button {
    /// Makes this button a pop-up menu's trigger: its action runs on the mouse
    /// PRESS, and the drag and release that follow are handed back to live
    /// hit-testing so they reach the menu the action opened.
    ///
    /// That is the whole of macOS menu tracking — press and hold to open, drag
    /// to highlight, release to choose — and it only makes sense for a control
    /// whose action opens something under the pointer, which is why this is
    /// internal rather than a general "activate on press" knob. An ordinary
    /// button keeps firing on release, so you can still slide off one to change
    /// your mind.
    ///
    /// - Parameter menu: The menu: whether it is open, and how to close it,
    ///   for the rest of the gesture of a press that opened it — the
    ///   dispatcher spends that gesture while the menu is not on screen, and
    ///   closes it on a held release, as the drawn menu's backdrop would have
    ///   (``MouseEventDispatcher/pressOpenedPopup(_:)``).
    /// - Returns: A button that opens its menu on the press.
    package func menuTrigger(_ menu: MouseEventDispatcher.OpenedPopup) -> Button {
        var copy = self
        copy.triggeredMenu = menu
        return copy
    }

    /// Creates a disabled version of this button.
    ///
    /// As with `View.disabled(_:)`, what the button draws of yours sees it:
    /// its label and a custom style's body read `\.isEnabled` as `false`, and
    /// a primitive style's `Button(configuration)` is disabled with it.
    ///
    /// - Parameter disabled: Whether the button is disabled.
    /// - Returns: A new button with the disabled state.
    nonisolated public func disabled(_ disabled: Bool = true) -> Button {
        var copy = self
        copy.isDisabled = isDisabled || disabled
        return copy
    }

    /// Sets a custom focus identifier for this button.
    ///
    /// - Parameter id: The unique focus identifier.
    /// - Returns: A button with the specified focus identifier.
    nonisolated public func focusID(_ id: String) -> Button {
        var copy = self
        copy.focusID = id
        return copy
    }
}
