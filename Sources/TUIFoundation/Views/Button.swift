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

// MARK: - Internal Core View

/// Internal view that handles the actual rendering of Button.
///
/// `_ButtonCore` owns the interactive behaviour — focus registration and
/// keyboard handling — and delegates all visual appearance to the active
/// ``ButtonStyle`` read from the environment.
private struct _ButtonCore: View, Renderable, Layoutable {
    let label: String
    let labelView: AnyView?
    let localizedTitle: LocalizedTextSource?
    let action: () -> Void
    let role: ButtonRole?
    let focusID: String?
    /// The menu this button triggers, or `nil` for an ordinary button — see
    /// ``Button/menuTrigger(_:)``. Ahead of `isDisabled`, as on `Button`.
    let triggeredMenu: MouseEventDispatcher.OpenedPopup?
    let isDisabled: Bool

    /// Whether this button is a pop-up menu's trigger.
    private var isMenuTrigger: Bool { triggeredMenu != nil }

    var body: Never {
        fatalError("_ButtonCore renders via Renderable")
    }

    /// Negative: the style's body is drawn at this core's own identity (a
    /// ``ButtonStyle``'s `makeBody`, through `makeBuffer`), and `0...` belongs
    /// to that body's own `@State` — at `0…3` its first `@State` was this
    /// button's focus id, its second the hover flag. See
    /// `StateStorage.StateKey`'s reserved-range table.
    private enum StateIndex {
        static let focusID = -260
        static let isHovered = -261
        static let isPressed = -262
        static let repeatTimer = -263
    }

    /// A button hugs its label (it never grows to fill), so this is its exact,
    /// fixed measure.
    ///
    /// Measured through the style's own body rather than by rendering this
    /// button and discarding the buffer. The two are the same question:
    /// `ButtonStyle.makeBuffer` is `renderToBuffer(makeBody(configuration:))`
    /// and lives in an extension — not a protocol requirement — so EVERY button
    /// style's buffer is its body's buffer, and `renderToBuffer` below adds only
    /// a hit-test region to it, never a cell. So the size of the body is the
    /// size of the button, and `measureChild` is the way to ask for a size.
    ///
    /// It matters because rendering to measure is most of what a button costs.
    /// Two-pass layout measures a stack's children before it renders them, so a
    /// plain button was drawn twice a frame; inside a menu, which takes a hug
    /// measure of the whole column first, three times. Priced by caching the
    /// answer across frames in the Mode A harness (checksums unchanged):
    /// `menu` -48.4%, `paneled` -31.1%, `form` -9.0%, all 9 of 9 paired reps,
    /// and nothing on the six trees with no buttons in them.
    ///
    /// A style whose body is procedural (`_ButtonStyleBody`) answers one level
    /// further down: a string label by the render's own arithmetic, a
    /// `@ViewBuilder` one by drawing it (and, when it drew its whole offer, by
    /// asking the view it drew the label in whether that fills). A style whose
    /// body is structural — `_MenuItemButtonStyle`, whose `_MenuItemRowBar`
    /// answers `sizeThatFits` with `measureChild(row)` — never paints at all.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        if context.environment.rendersForRegistrationsOnly,
            context.environment.primitiveButtonStyleChain == nil
        {
            return ViewSize(width: 0, height: 0)
        }
        if let entry = context.environment.primitiveButtonStyleChain {
            let (configuration, bodyContext) = primitiveStyling(entry, context: context)
            return entry.style.makeSize(
                configuration: configuration, proposal: proposal, context: bodyContext)
        }
        let style = context.environment.buttonStyle
        // A procedural body is going to be drawn to be measured whichever way
        // it is asked, and going through the style would then resolve the
        // configuration twice — once here and again inside the render. Measured:
        // that double resolve was `paneled` +1.3%, 0 of 9 reps faster.
        guard style.bodyCanMeasureItself else {
            return MeasureWalk.measureFixedByRendering(self, proposal: proposal, context: context)
        }
        let resolved = resolve(context: context)
        return style.makeSize(
            configuration: resolved.configuration, proposal: proposal,
            context: _ControlLabel.disablingContent(context, controlDisabled: isDisabled))
    }

    /// Reports this button to whatever owns its highlight, and answers whether
    /// it is the highlighted one.
    ///
    /// Two owners, one question. Inside an open pop-up menu that is the menu's
    /// column, which holds an ordinal; anywhere else — including inside an
    /// INLINE menu, whose rows really are page focus stops — it is the focus
    /// manager, exactly as before.
    private func claimHighlight(
        menuOrdinal: Int?, focusID: String, action: @escaping () -> Void, isDisabled: Bool,
        context: RenderContext
    ) -> Bool {
        guard let menuOrdinal else {
            // A measure pass reaches the end of this branch having computed
            // `false` and changed nothing, so it can start there instead.
            // Every one of the three things below is already measure-gated at
            // its own door — `FocusRegistration.register` returns on
            // `!context.isMeasuring`, `isFocused` answers `false` outright, and
            // `publishActivationLabel` needs both `isFocused` and not
            // measuring. What is NOT gated is the work of getting to them: an
            // `ActionHandler` object whose default `triggerKeys` builds a fresh
            // `Set<Key>`, an environment read for its extras, and a
            // `LocalizationService` lookup that takes a lock and returns a
            // dictionary value by value. All of it allocated and thrown away.
            //
            // This is the measure/render asymmetry the project already knows
            // about, met from the performance side rather than the correctness
            // side: a button is rendered three times a frame inside a menu and
            // twice of those are measures.
            guard !context.isMeasuring else { return false }
            let handler = ActionHandler(
                focusID: focusID, action: action, canBeFocused: !isDisabled,
                // Read here rather than in the closure: the environment is out
                // of reach by the time a key arrives, exactly as the menu's
                // dismiss action is.
                extras: context.environment.buttonKeyExtras,
                repeats: context.environment.buttonRepeatBehavior == .enabled,
                isButton: !isMenuTrigger)
            // `ActionHandler` is rebuilt from `focusID` on every frame, so it
            // agrees with the declaration by construction — see
            // ``PersistedFocusable``.
            FocusRegistration.register(context: context, handler: handler, focusID: focusID)
            let isFocused = FocusRegistration.isFocused(context: context, focusID: focusID)
            // What Return does here, for the status bar: a menu trigger opens
            // its menu, a row of a menu chooses, and a button on the page
            // activates.
            let language = context.environment.stringLanguage
            let verb: String
            if isMenuTrigger {
                verb = MenuPresentationLabels.popUp(in: language).open
            } else {
                let key: LocalizationKey.StatusBar = context.environment.isInsideMenu ? .choose : .activate
                verb = LocalizationService.shared.string(for: key, in: language)
            }
            FocusRegistration.publishActivationLabel(
                verb, context: context, isFocused: isFocused)
            return isFocused
        }
        // `FocusRegistration.register` bundles three things; skipping it must
        // not skip the other two. `markActive` is state-GC, not focus — without
        // it the row's hover box and any `@State` in a `@ViewBuilder` label are
        // collected at the end of the frame. And the claim is recorded for a
        // value memo to make again, with what the row is drawn as — its
        // ordinal and its highlight — which the menu keeps right for a served
        // row (`MenuRowSink+ServedRows.swift`); without that, a cached row
        // would serve last frame's highlight forever.
        context.stateStorage?.markActive(context.identity)
        // A submenu's row publishes the submenu it opens with its ordinal
        // (`_MenuSubmenuRow`); every other row, `nil`.
        let sink = context.environment.menuRowSink
        let submenu = context.environment.menuSubmenu
        let paletteRow = context.environment.menuPaletteRow
        sink?.publish(
            ordinal: menuOrdinal, action: action, isEnabled: !isDisabled, submenu: submenu, paletteRow: paletteRow)
        // A menu the keyboard just opened lights its first enabled row as the
        // row draws (`MenuRowSink.highlightsFirstEnabledRow`).
        let isLit =
            menuOrdinal == context.environment.menuHighlightedOrdinal
            || sink?.takesFirstHighlight(ordinal: menuOrdinal, isEnabled: !isDisabled) == true
        sink?.recordClaim(
            ordinal: menuOrdinal, isLit: isLit, action: action, isEnabled: !isDisabled,
            opensSubmenu: submenu != nil, paletteRow: paletteRow, context: context)
        return isLit
    }

    /// Everything a pass works out before it asks the style for anything.
    ///
    /// Shared because the measure and the render must agree to the cell: the
    /// size a button reports is the size of the very view the style would
    /// build, so both passes have to arrive at the same
    /// ``ButtonStyleConfiguration`` — same focus, same hover, same resolved
    /// shortcut (whose hint the row prints, and which a measure that missed it
    /// would size too narrow for the render to fit).
    private struct Resolved {
        let configuration: ButtonStyleConfiguration
        let persistedFocusID: String
        let menuOrdinal: Int?
        let hoverBox: StateBox<Bool>
        let pressBox: StateBox<Bool>
        let effectiveAction: () -> Void
        let isDisabled: Bool
    }

    /// Resolves this button against `context`, running the per-frame side
    /// effects that are already gated on `!context.isMeasuring` inside
    /// themselves. This is what `renderToBuffer` used to do inline, verbatim.
    private func resolve(context: RenderContext) -> Resolved {
        // Combine this button's own disabled state with the cascading
        // `.disabled(_:)` environment value (a container can disable it).
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "button",
            propertyIndex: StateIndex.focusID
        )
        // If this button sits inside an open pop-up menu, selecting it should run
        // its action AND close the menu (SwiftUI's menu auto-dismiss). Capture the
        // dismiss action into a local now — the environment isn't reachable from
        // the event closure. `nil` everywhere outside a menu subtree, so a plain
        // page button is unaffected — and `nil` too under a
        // `.menuActionDismissBehavior(.disabled)`, which is exactly "run the
        // action, leave the menu up".
        let dismissMenu =
            context.environment.menuActionDismissBehavior.dismissesMenu
            ? context.environment.dismissMenu : nil
        let action = self.action
        let effectiveAction: () -> Void = {
            // Every way of pressing a button comes through here: Return and
            // Space, a click, a shortcut, a menu's row.
            AmbientApp.renderState?.noteControlActivated()
            action()
            dismissMenu?()
        }
        // Inside an open pop-up menu a row does NOT join the page's focus ring:
        // the menu owns an ordinal instead, which is what gives it the jump keys
        // and the windowed scrolling a `Picker` drop-down has always had. On the
        // page — and inside an INLINE menu, whose rows really are page focus
        // stops — this is nil and nothing changes. See
        // `Documentation/Controls and presentation/Unifying the menu implementations.md`.
        //
        // Claimed on the RENDER pass only. A measure runs the same rows through
        // here, and the identities it hands them are its own — so letting a
        // measure claim would spend the ordinals the render then wants, and the
        // highlight would point at a row that never drew. On a measure this is
        // nil and the row takes the ordinary path, which registers nothing while
        // measuring anyway.
        let menuOrdinal =
            context.isMeasuring
            ? nil : context.environment.menuRowSink?.claimOrdinal(for: context.identity)
        // Gated for DRAWING only — see `RenderContext.indicatesFocus(_:)`.
        // `claimHighlight` still runs with the true answer inside it, because
        // it also publishes the status bar's Return verb, and what a key does
        // is not a focus effect.
        let isFocused = context.indicatesFocus(
            claimHighlight(
                menuOrdinal: menuOrdinal, focusID: persistedFocusID, action: effectiveAction,
                isDisabled: isDisabled, context: context))

        // Hover state persists across renders via StateStorage —
        // the dispatcher flips it on .entered / .exited events
        // synthesised by the hover state machine. Disabled
        // buttons never show the affordance, so clamp to false
        // when isDisabled regardless of the stored value.
        let stateStorage = context.requiredStateStorage
        let hoverKey = StateStorage.StateKey(
            identity: context.identity,
            propertyIndex: StateIndex.isHovered
        )
        let hoverBox: StateBox<Bool> = stateStorage.storage(for: hoverKey, default: false)
        // A paused drag resting on the button draws it hovered while the
        // spring-loading pause runs, and pressed as well as it fires (owner
        // ruling B82) — as the pointer over it draws it, and a press on it:
        // the built-in styles draw a press as they draw the hover, a style of
        // the app's own as it draws `isPressed`.
        let springLoad = context.environment.dragAndDropSession?.springLoadPhase(of: context.identity)
        let isHovered = !isDisabled && (hoverBox.value || springLoad != nil)

        // Press state persists across renders the same way hover does: the
        // mouse handler below flips this box on `.pressed` / `.released` for
        // an ordinary (non-menu-trigger) button, which is a real press-and-hold
        // — down over the button, up to activate, or drag off to cancel — the
        // same gesture `MouseEventDispatcher.endsHeldGesture` already tracks.
        // Disabled buttons never show it, same clamp as hover.
        let pressKey = StateStorage.StateKey(
            identity: context.identity,
            propertyIndex: StateIndex.isPressed
        )
        let pressBox: StateBox<Bool> = stateStorage.storage(for: pressKey, default: false)
        let isPressed = !isDisabled && (pressBox.value || springLoad == .firing)

        // A `.keyboardShortcut(.defaultAction / .cancelAction)` wrapper plants a
        // claimable assignment in the environment; the wrapped button claims it
        // and registers its action for the frame. A held shortcut repeats the
        // action only under `.buttonRepeatBehavior(.enabled)`, as a held Return
        // does.
        let words = title(in: context)
        // The key named: the shortcut, or its fallback, that the terminal
        // sends as itself. Both stay bound where it does not (a person may
        // have rebound the terminal's own key), but a menu's key column shows
        // only a key that works here (`KeyboardReporting.delivers`).
        let namedShortcut = KeyboardShortcutRegistrar.claim(
            action: effectiveAction, isDisabled: isDisabled,
            repeats: context.environment.buttonRepeatBehavior == .enabled,
            title: KeyboardShortcutRegistrar.title(words: words, label: labelView, context: context),
            context: context)
        let configuration = ButtonStyleConfiguration(
            title: words,
            labelView: labelView,
            role: role,
            isPressed: isPressed,
            isFocused: isFocused && !isDisabled,
            isHovered: isHovered,
            isEnabled: !isDisabled,
            keyboardShortcut: namedShortcut
        )
        return Resolved(
            configuration: configuration,
            persistedFocusID: persistedFocusID,
            menuOrdinal: menuOrdinal,
            hoverBox: hoverBox,
            pressBox: pressBox,
            effectiveAction: effectiveAction,
            isDisabled: isDisabled)
    }

    /// The title as it reads here: its key read again in the language a
    /// subtree's `\.locale` names, if it came from one, and as it was made
    /// otherwise — one environment read for a button under no such subtree.
    /// Spelled as ``RenderContext/textSpelling`` says, as a ``Text`` would be:
    /// a title is drawn by the style, not by a `Text`.
    private func title(in context: RenderContext) -> String {
        context.spelled(localizedTitle?.relocalizedWords(in: context) ?? label)
    }

    /// A custom ``PrimitiveButtonStyle`` is the whole button: its body is
    /// drawn in place of one, and this core registers nothing — no focus stop,
    /// no keys, no click — because the body decides how the button is
    /// operated, and a body that builds `Button(configuration)` registers
    /// exactly one button through it. The body sees the style that was in
    /// force where this one was applied, so that inner `Button` draws with it.
    private func primitiveStyling(
        _ entry: StyleChain<any PrimitiveButtonStyle>, context: RenderContext
    ) -> (PrimitiveButtonStyleConfiguration, RenderContext) {
        let dismissMenu =
            context.environment.menuActionDismissBehavior.dismissesMenu
            ? context.environment.dismissMenu : nil
        let action = self.action
        // The button's own settings ride along, for `Button(configuration)`
        // to restore: its focus id, its menu, and its action unwrapped, which
        // that button wraps itself.
        let configuration = PrimitiveButtonStyleConfiguration(
            role: role,
            label: ButtonStyleConfiguration.Label(title: title(in: context), view: labelView),
            action: {
                AmbientApp.renderState?.noteControlActivated()
                action()
                dismissMenu?()
            },
            focusID: focusID, triggeredMenu: triggeredMenu, buttonAction: action)
        // Disabled by this button's own `.disabled(_:)` too, which the
        // configuration does not carry: the body's `Button(configuration)` was
        // otherwise a live button.
        var bodyContext = _ControlLabel.disablingContent(
            context.withChildIdentity(type: StyleChain<any PrimitiveButtonStyle>.self, index: 0),
            controlDisabled: isDisabled)
        bodyContext.environment.primitiveButtonStyleChain = entry.outer?.chain
        return (configuration, bodyContext)
    }

    private func renderForRegistrationsOnly(context: RenderContext) -> FrameBuffer {
        guard !context.isMeasuring else { return FrameBuffer() }
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let dismissMenu =
            context.environment.menuActionDismissBehavior.dismissesMenu
            ? context.environment.dismissMenu : nil
        let action = self.action
        let effectiveAction: () -> Void = {
            AmbientApp.renderState?.noteControlActivated()
            action()
            dismissMenu?()
        }
        _ = KeyboardShortcutRegistrar.claim(
            action: effectiveAction, isDisabled: isDisabled,
            repeats: context.environment.buttonRepeatBehavior == .enabled,
            title: KeyboardShortcutRegistrar.title(words: title(in: context), label: labelView, context: context),
            context: context)
        return FrameBuffer()
    }

    private func stopRepeatTimerIfNeeded(isDisabled: Bool, context: RenderContext) {
        guard isDisabled || context.environment.buttonRepeatBehavior != .enabled,
            !context.isMeasuring, !isMenuTrigger
        else { return }
        context.stateStorage?.stopAutoRepeatTimers(context: context, StateIndex.repeatTimer)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if let entry = context.environment.primitiveButtonStyleChain {
            let (configuration, bodyContext) = primitiveStyling(entry, context: context)
            return entry.style.makeBuffer(configuration: configuration, context: bodyContext)
        }
        if context.environment.rendersForRegistrationsOnly {
            return renderForRegistrationsOnly(context: context)
        }
        let resolved = resolve(context: context)
        let isDisabled = resolved.isDisabled
        let persistedFocusID = resolved.persistedFocusID
        let menuOrdinal = resolved.menuOrdinal
        let hoverBox = resolved.hoverBox
        let pressBox = resolved.pressBox
        let effectiveAction = resolved.effectiveAction
        let style = context.environment.buttonStyle
        // The style's body, label included, sees this button's own
        // `.disabled(_:)` in `\.isEnabled`, as under the view modifier.
        var buffer = style.makeBuffer(
            configuration: resolved.configuration,
            context: _ControlLabel.disablingContent(context, controlDisabled: isDisabled))

        // A held repeat stops when the button is disabled OR its repeat
        // behaviour leaves `.enabled`: the handler is not registered when
        // disabled, and when repeat turns off mid-hold without disabling, the
        // held timer must stop immediately rather than wait for release.
        // Stopping only a timer that exists avoids allocating an unused slot
        // on disabled buttons.
        stopRepeatTimerIfNeeded(isDisabled: isDisabled, context: context)

        // Hit-test region for mouse clicks AND hover transitions.
        // A left-button release inside the button's bounds counts
        // as a click; .entered / .exited (synthesised by the
        // dispatcher from cursor motion) drive the hover state.
        // Disabled buttons skip registration entirely so they
        // neither steal focus nor swallow events.
        if !isDisabled, !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        {
            // Ask the dispatcher to enable motion reporting this
            // frame so .moved events come through and feed the
            // hover state machine.
            mouseDispatcher.requestFeature(.motion, in: context)

            // A menu row is not a focus stop, so clicking one must not try to
            // move the focus onto an id nothing registered; the click just runs
            // the row, which closes the menu anyway.
            let focusManager = menuOrdinal == nil ? context.environment.focusManager : nil
            let captureFocusID = persistedFocusID
            let captureAction = effectiveAction
            let captureHoverBox = hoverBox
            let capturePressBox = pressBox
            let repeatTimer = isMenuTrigger ? nil : repeatTimer(context: context)
            // Weak: the dispatcher holds this handler, so a strong capture is a
            // cycle, and the dispatcher kept every other handler's objects —
            // the focus manager, the status bar — alive after the app's loop.
            let handlerID = mouseDispatcher.register(in: context, hoverBox: captureHoverBox) { [weak mouseDispatcher] event in
                switch event.phase {
                case .pressed where event.button == .left:
                    guard isMenuTrigger else {
                        // Claim the press so the dispatcher routes the
                        // matching release back here even if the cursor
                        // drifts off the button before it lifts — which is
                        // also what guarantees the `.released` below always
                        // arrives to clear this again. A REAL press-and-hold:
                        // set it and let the render this unblocks show it.
                        capturePressBox.value = true
                        // `.buttonRepeatBehavior(.enabled)`: the hold IS the
                        // activation — once now, then again at the repeat
                        // cadence until the release.
                        if let repeatTimer {
                            focusManager?.focus(id: captureFocusID)
                            repeatTimer.start(lost: { capturePressBox.value = false }, action: { captureAction() })
                        }
                        return true
                    }
                    // A menu trigger fires on the press and then gets out of
                    // the way: the menu it just opened is what the drag and
                    // release belong to, so the press hands the rest of the
                    // gesture back to live hit-testing. That is what makes
                    // press-drag-release pick a row, the way a Mac menu does.
                    // There is no held moment to show here — the action (and
                    // usually the menu covering this button) both land on the
                    // same frame as the press — and hand-off means no release
                    // is guaranteed back to this handler to clear a flag it
                    // set, so this path leaves `capturePressBox` alone.
                    focusManager?.focus(id: captureFocusID)
                    captureAction()
                    mouseDispatcher?.handOffGesture()
                    if let triggeredMenu { mouseDispatcher?.pressOpenedPopup(triggeredMenu) }
                    return true
                case .released where event.button == .left:
                    // The trigger already fired on the press, and its release is
                    // the menu's: the drawn menu's backdrop covers this button,
                    // and while the menu is not on screen the dispatcher spends
                    // the release itself. Should one arrive anyway, it is
                    // consumed, but never a second activation, which would toggle
                    // the menu straight shut.
                    guard !isMenuTrigger else { return true }
                    capturePressBox.value = false
                    // A repeating button already acted while held.
                    if let repeatTimer {
                        repeatTimer.stop()
                        return true
                    }
                    // Remembering where the focus was: what the press opens
                    // gives it back there (owner ruling NR-CLICKFOCUS (a)).
                    focusManager?.focusForClick(id: captureFocusID)
                    captureAction()
                    return true
                case .dragged where repeatTimer != nil:
                    // Moving off, or about, stops the repeat, as a stepper's
                    // arrow does.
                    repeatTimer?.stop()
                    return true
                default:
                    return false
                }
            }
            // Its press is a recognizer: released off the button it acts on
            // nothing, and a gesture ranked ahead that recognizes cancels it
            // (decisions B89). Not a menu trigger's, which acts on the press,
            // nor a repeating button's, whose hold is the activation.
            if !isMenuTrigger, repeatTimer == nil {
                mouseDispatcher.fileClickRecognizer(
                    ClickRecognizer(cancel: { capturePressBox.value = false }, track: { capturePressBox.value = $0 }),
                    for: handlerID, in: context, offersHand: false)
            }
            // A pointing hand over it, where TUI's controls set their own
            // shapes: over a link-styled button always, over any other where
            // the app asks for a hand over every control (decisions A-O12-1,
            // `pointingHandCursor(over:)`); never over a menu's rows, which a
            // menu shows as a list (decisions O12, B-O12-6).
            if menuOrdinal == nil,
                style is _LinkButtonStyle || (style as? _AppearanceButtonStyle)?.appearance == .link
                    || context.environment.pointingHandCursorScope == .everythingClickable
            {
                mouseDispatcher.fileControlPointerShape(.link, for: handlerID, in: context)
            }
            buffer.hitTestRegions += buffer.frameHitRegions(
                handlerID: handlerID,
                // A menu row names itself by its ordinal: it has no focus id
                // to be found by, and a tall menu still has to scroll its
                // highlighted row into view.
                focusID: menuOrdinal.map(MenuColumn.rowRegionID) ?? persistedFocusID)
            // A drag held still over the button presses it, as a click would —
            // under `.enabled` only: an `.automatic` button does not
            // spring-load on macOS (measured on 15.8). Never a menu's trigger
            // or one of its rows: a `Menu` spring-loads under no behavior.
            if !isMenuTrigger, menuOrdinal == nil,
                context.environment.springLoadingBehavior.allows(byDefault: false),
                let session = context.environment.dragAndDropSession
            {
                session.registerSpringLoadTarget(
                    DragAndDropSession.SpringLoadTarget(
                        handlerID: handlerID, identity: context.identity, activate: effectiveAction),
                    in: context)
            }
        }

        return buffer
    }
}

extension _ButtonCore {
    /// The timer a `.buttonRepeatBehavior(.enabled)` button repeats its action
    /// on while the mouse holds it, kept at this button's identity — or `nil`,
    /// for a button that acts once, on the release.
    fileprivate func repeatTimer(context: RenderContext) -> AutoRepeatTimer? {
        guard context.environment.buttonRepeatBehavior == .enabled, let stateStorage = context.stateStorage
        else { return nil }
        return stateStorage.autoRepeatTimer(context: context, propertyIndex: StateIndex.repeatTimer)
    }
}

// MARK: - Text baselines

@MainActor extension _ButtonCore {
    /// A button may report the text baselines its style's body sets: a
    /// built-in face's, or a style of the app's own's.
    static var _providesAlignmentGuide: Bool { true }
}

// Found in review: answered "may" for every guide but an edge or centre one,
// a List built each row holding a button three times a frame, after the row
// memo had served it, to ask it for its separator guides.
@MainActor extension _ButtonCore: GuideReaching {
    /// A button reports its style's text baselines and nothing else, so a
    /// container asking for any other guide — a stack aligned on an edge or
    /// its centre, a list asking a row for its separator guides — asks it
    /// nothing, and a row that holds no other guide is not built to be asked.
    ///
    /// The style lives in the environment, not the button's type, so only
    /// the kind that every style's body is asked about can be "may": an edge,
    /// centre or custom guide a style of the app's own sets on its body is
    /// not reported.
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind == .textBaseline }
}

@MainActor extension _ButtonCore: AlignmentGuideQuerying {
    /// The guide the style's body has, asked as `renderToBuffer(context:)`
    /// draws it: a large bordered button's label row, below its face's top,
    /// is its first text baseline, as SwiftUI lines it up with the text
    /// beside it.
    ///
    /// Resolved as a measure resolves it, whatever pass asks: a question
    /// draws nothing, so it registers nothing. `nil` for every guide but a
    /// text baseline, as the button's type says (``GuideKind/mayBeReported(by:)``),
    /// however the question reaches it.
    func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        guard query.kind == .textBaseline else { return nil }
        var context = context
        context.isMeasuring = true
        if let entry = context.environment.primitiveButtonStyleChain {
            let (configuration, bodyContext) = primitiveStyling(entry, context: context)
            return entry.style.makeGuide(query, configuration: configuration, in: dimensions, context: bodyContext)
        }
        return context.environment.buttonStyle.makeGuide(
            query, in: dimensions, context: _ControlLabel.disablingContent(context, controlDisabled: isDisabled)
        ) { resolve(context: context).configuration }
    }
}

// MARK: - Repeat behaviour

/// Whether holding a button down performs its action again and again.
///
/// A button can be held three ways, as in SwiftUI: the mouse, its keyboard
/// shortcut, and Return or Space while it has the focus. Under ``enabled``
/// each repeats the action; under ``automatic`` and ``disabled`` each acts
/// once.
///
/// **The keyboard half needs the terminal to report repeats.** A terminal in
/// its legacy key encodings resends a held key at its own autorepeat rate and
/// reports no release, and each copy is indistinguishable from a fresh press —
/// so there a held Return, Space or shortcut acts again with every copy,
/// whatever the behaviour. Where the terminal speaks the kitty keyboard
/// protocol, which TUI turns on wherever the terminal answers its query, a
/// repeat is reported as one, and the behaviour holds: ``enabled`` acts on the
/// press and on each repeat, at the terminal's own key-repeat rate; the other
/// two act on the press alone. ``EnvironmentValues/terminalCapabilities``'
/// ``TerminalCapabilities/Feature/keyRepeats`` says which is the case. The mouse half
/// works on every terminal that reports clicks.
public struct ButtonRepeatBehavior: Hashable, Sendable {
    private enum Kind: Hashable, Sendable { case automatic, enabled, disabled }
    private let kind: Kind

    /// The automatic repeat behaviour: a button acts once — on the mouse's
    /// release, and on a key's press.
    public static let automatic = Self(kind: .automatic)

    /// Repeat is enabled: holding the mouse button on a button performs its
    /// action at once, then at the auto-repeat cadence until the release; a
    /// held key performs it on the press and on each of the key's repeats.
    public static let enabled = Self(kind: .enabled)

    /// Repeat is disabled: a button acts once however long it is held —
    /// by the keyboard, only where the terminal reports repeats (see the
    /// type's discussion).
    public static let disabled = Self(kind: .disabled)
}

extension EnvironmentValues {
    private struct ButtonRepeatBehaviorKey: EnvironmentKey {
        static let defaultValue = ButtonRepeatBehavior.automatic
    }

    /// Whether buttons in this environment repeatedly trigger their actions on
    /// prolonged interactions — set with ``View/buttonRepeatBehavior(_:)``.
    public internal(set) var buttonRepeatBehavior: ButtonRepeatBehavior {
        get { self[ButtonRepeatBehaviorKey.self] }
        set { self[ButtonRepeatBehaviorKey.self] = newValue }
    }
}

extension View {
    /// Chooses whether a button in this view acts again and again while it is
    /// held down, or only once.
    ///
    /// ```swift
    /// Button("+") { count += 1 }
    ///     .buttonRepeatBehavior(.enabled)
    /// ```
    ///
    /// With `.enabled`, pressing and holding the mouse on the button performs
    /// its action at once and then at the auto-repeat cadence until the
    /// release, as a ``Stepper``'s arrows do, and holding Return, Space or
    /// the button's keyboard shortcut performs it on the press and on each
    /// repeat of the key. Otherwise each acts once.
    ///
    /// The keyboard half needs a terminal that reports a held key's repeats as
    /// repeats: one speaking the kitty keyboard protocol
    /// (``TerminalCapabilities/Feature/keyRepeats``). A terminal in its legacy
    /// encodings sends each repeat as another press, so there a held key acts
    /// again and again under every behaviour, `.disabled` included.
    ///
    /// - Parameter behavior: The repeat behaviour.
    /// - Returns: A view whose buttons repeat, or do not, as `behavior` says.
    nonisolated public func buttonRepeatBehavior(_ behavior: ButtonRepeatBehavior) -> some View {
        environment(\.buttonRepeatBehavior, behavior)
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
