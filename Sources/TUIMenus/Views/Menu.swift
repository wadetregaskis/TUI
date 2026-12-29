//  🖥️ TUI — A Terminal UI framework for Swift
//  Menu.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIFoundation

/// A control for presenting a menu of actions — mirrors SwiftUI's `Menu`.
///
/// The items are ordinary `Button`s (and `Divider`s and `Toggle`s), exactly as
/// in SwiftUI, so they carry their own actions, roles and keyboard shortcuts:
///
/// ```swift
/// Menu("Actions") {
///     Button("Rename") { rename() }
///     Button("Duplicate") { duplicate() }
///     Divider()
///     Button("Delete", role: .destructive) { delete() }
/// }
/// ```
///
/// By default the label is a collapsed control that opens the items as a
/// floating menu — Enter or a click opens it, Escape or a click outside closes
/// it, and choosing an item runs its action and closes it. Apply
/// ``View/menuStyle(_:)`` with ``MenuStyle/inline`` to show the
/// items expanded in place under the label instead, which is what a terminal
/// app's landing screen usually wants:
///
/// ```swift
/// Menu("Demos") {
///     Button("Text Styles") { page = .textStyles }
///         .keyboardShortcut("1", modifiers: [])
///     Button("Colors") { page = .colors }
///         .keyboardShortcut("2", modifiers: [])
/// }
/// .menuStyle(.inline)
/// ```
///
/// A row prints its button's key equivalent at its trailing edge, the way a
/// menu item's is drawn on every desktop platform — see
/// ``KeyboardShortcut/displayString``.
///
/// An item's shortcut works while its menu is open, as in SwiftUI: a closed
/// pop-up menu's items are not on the screen and hear no keys. An inline
/// menu's items are always there, so theirs always work; for a key that
/// should work from anywhere, use a button on the page or a command.
///
/// A ``Toggle`` is a row too, drawn as a menu item carrying its own on/off mark
/// rather than as a checkbox sitting in a menu — SwiftUI's shape, and the one a
/// pop-up's row model can hold. Pair it with
/// ``View/menuActionDismissBehavior(_:)`` set to `.disabled` for a menu of
/// SETTINGS, which stays up to be flipped again. See ``Toggle``.
///
/// A `Menu` written in a menu is a SUBMENU of it, as is a `Picker`, as in
/// SwiftUI: a row with the submenu caret (▸) that opens its items beside it.
/// Right or Return opens it, Left or Escape closes it, and the pointer opens
/// it by resting on the row:
///
/// ```swift
/// Menu("Actions") {
///     Button("Duplicate") { duplicate() }
///     Menu("Copy") {
///         Button("Copy") { copy() }
///         Button("Copy Formatted") { copyFormatted() }
///     }
///     Picker("Sort By", selection: $sort) {
///         Text("Name").tag(Sort.name)
///         Text("Date").tag(Sort.date)
///     }
/// }
/// ```
///
/// A `Picker`'s submenu is its options, the selected one checked; written
/// `.pickerStyle(.inline)` it puts them in the menu itself, under its label.
///
/// Typing a row's first characters in an open menu highlights it (type
/// select), as in a `List`: the first character of a prefix gives way to a
/// row's own key equivalent on it.
///
/// A menu with a `primaryAction:` splits its control: the label performs the
/// action, and the menu opens from the caret beside it or by the Down arrow —
/// see ``init(isPresented:content:label:primaryAction:)``.
///
/// ## Opening a menu from code
///
/// Every initialiser that takes the menu's items also takes an optional
/// `isPresented:` binding, just before `content:`. It is TUI's own: SwiftUI's
/// `Menu` has no such parameter, and a menu written without it behaves as
/// SwiftUI's does.
///
/// ```swift
/// @State private var isShowingActions = false
///
/// Menu("Actions", isPresented: $isShowingActions) {
///     Button("Rename") { rename() }
///     Button("Duplicate") { duplicate() }
/// }
/// Button("Show Actions") { isShowingActions = true }
/// ```
///
/// Setting the binding to `true` opens the menu, with the keyboard, wherever
/// the focus is. Choosing an item, Escape or a click outside closes it and
/// sets the binding to `false`, and so does setting it to `false` yourself.
/// Opening the menu by hand sets it to `true`. A disabled menu doesn't open,
/// and sets the binding back to `false`.
///
/// The binding is this menu's alone: a submenu among its items and a menu
/// beside it are not opened by it. An inline menu has nothing to open, and a
/// menu that is a submenu of another opens from its row, so both ignore the
/// binding and never write it.
nonisolated public struct Menu<Label: View, Content: View>: View {
    let content: Content
    let label: Label

    /// The configuration this menu was made from, by ``init(_:)`` — passed on
    /// whole, its items' child resolution included — or `nil`.
    private var configuration: MenuStyleConfiguration?

    /// What a primary interaction does, from a `primaryAction:` initialiser.
    var primaryAction: (() -> Void)?

    /// Whether the pop-up menu is open, where the app keeps that
    /// (`isPresented:`), or `nil`.
    var isPresented: Binding<Bool>?

    /// Makes a menu whose control shows `label`.
    ///
    /// `isPresented` opens and closes the menu from code: see "Opening a menu
    /// from code" in ``Menu``.
    ///
    /// - Parameters:
    ///   - isPresented: A binding to whether the menu is open, or `nil` to
    ///     leave that to the menu. An inline menu and a submenu ignore it.
    ///     TUI's own: SwiftUI has no such parameter.
    ///   - content: The menu's items — `Button`s, `Toggle`s and `Divider`s,
    ///     and `Menu`s and `Picker`s, which are submenus.
    ///   - label: What the menu's control shows.
    public init(
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder label: () -> Label
    ) {
        self.content = content()
        self.label = label()
        self.isPresented = isPresented
    }

    @MainActor public var body: some View {
        _MenuStyleBody(
            configuration: configuration ?? MenuStyleConfiguration(
                label: MenuStyleConfiguration.Label(content: AnyView(label)),
                content: MenuStyleConfiguration.Content(
                    content: AnyView(content),
                    // Captured here, where `Content` is still concrete, so the
                    // items can flatten into the style's column — see the
                    // `ChildViewProvider` conformance on the configuration.
                    children: { resolveChildViews(from: content, context: $0) }),
                primaryAction: primaryAction, isPresented: isPresented))
    }
}

extension Menu where Label == Text {
    /// Makes a menu whose control shows a localised title.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the menu's title.
    ///   - isPresented: A binding to whether the menu is open, or `nil` to
    ///     leave that to the menu. An inline menu and a submenu ignore it.
    ///     TUI's own: SwiftUI has no such parameter.
    ///   - content: The menu's items — `Button`s, `Toggle`s and `Divider`s.
    public init(
        _ titleKey: LocalizedStringKey, isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(isPresented: isPresented, content: content) { Text(titleKey) }
    }

    /// Makes a menu whose control shows a title, as written.
    ///
    /// Generic over `StringProtocol` rather than taking a concrete `String`,
    /// which is what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - title: The menu's title.
    ///   - isPresented: A binding to whether the menu is open, or `nil` to
    ///     leave that to the menu. An inline menu and a submenu ignore it.
    ///     TUI's own: SwiftUI has no such parameter.
    ///   - content: The menu's items — `Button`s, `Toggle`s and `Divider`s.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, isPresented: Binding<Bool>? = nil, @ViewBuilder content: () -> Content) {
        self.init(isPresented: isPresented, content: content) { Text(String(title)) }
    }
}

// MARK: - Primary action

extension Menu {
    /// Makes a menu whose control shows `label` and runs `primaryAction`.
    ///
    /// The label performs `primaryAction` — Return, Space or a click — and the
    /// menu opens from the caret beside it (a click) or from the label by the
    /// Down arrow. Under ``View/menuIndicator(_:)`` `.hidden` the caret goes and
    /// the arrow remains. The menu stays one focus stop.
    ///
    /// ```swift
    /// Menu {
    ///     Button("PDF") { export(.pdf) }
    ///     Button("PNG") { export(.png) }
    /// } label: {
    ///     Text("Export")
    /// } primaryAction: {
    ///     exportAgain()
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - isPresented: A binding to whether the menu is open, or `nil` to
    ///     leave that to the menu. An inline menu and a submenu ignore it.
    ///     TUI's own: SwiftUI has no such parameter.
    ///   - content: The menu's items — `Button`s, `Toggle`s and `Divider`s.
    ///   - label: What the menu's control shows.
    ///   - primaryAction: What pressing the label does; the menu opens from
    ///     the caret beside it instead.
    public init(
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder label: () -> Label,
        primaryAction: @escaping () -> Void
    ) {
        self.init(isPresented: isPresented, content: content, label: label)
        self.primaryAction = primaryAction
    }
}

extension Menu where Label == Text {
    /// Creates a menu with a localised title and a primary action — see
    /// ``init(isPresented:content:label:primaryAction:)``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the menu's title.
    ///   - isPresented: A binding to whether the menu is open, or `nil` to
    ///     leave that to the menu. An inline menu and a submenu ignore it.
    ///     TUI's own: SwiftUI has no such parameter.
    ///   - content: The menu's items.
    ///   - primaryAction: What pressing the label does; the menu opens from
    ///     the caret beside it instead.
    public init(
        _ titleKey: LocalizedStringKey, isPresented: Binding<Bool>? = nil, @ViewBuilder content: () -> Content,
        primaryAction: @escaping () -> Void
    ) {
        self.init(isPresented: isPresented, content: content, label: { Text(titleKey) }, primaryAction: primaryAction)
    }

    /// Creates a menu with a title, shown as written, and a primary action —
    /// see ``init(isPresented:content:label:primaryAction:)``.
    ///
    /// - Parameters:
    ///   - title: The menu's title.
    ///   - isPresented: A binding to whether the menu is open, or `nil` to
    ///     leave that to the menu. An inline menu and a submenu ignore it.
    ///     TUI's own: SwiftUI has no such parameter.
    ///   - content: The menu's items.
    ///   - primaryAction: What pressing the label does; the menu opens from
    ///     the caret beside it instead.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content, primaryAction: @escaping () -> Void
    ) {
        self.init(isPresented: isPresented, content: content, label: { Text(title) }, primaryAction: primaryAction)
    }
}

// MARK: - A title and an SF Symbol

extension Menu where Label == TUIFoundation.Label<Text, _SymbolIcon> {
    /// Creates a menu whose label is a localised title and an SF Symbol.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the menu's title.
    ///   - systemImage: The SF Symbol name for the label's icon.
    ///   - isPresented: A binding to whether the menu is open, or `nil` to
    ///     leave that to the menu. An inline menu and a submenu ignore it.
    ///     TUI's own: SwiftUI has no such parameter.
    ///   - content: The menu's items.
    public init(
        _ titleKey: LocalizedStringKey, systemImage: String, isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(isPresented: isPresented, content: content) {
            TUIFoundation.Label(titleKey, systemImage: systemImage)
        }
    }

    /// Creates a menu whose label is a title, shown as written, and an SF
    /// Symbol.
    ///
    /// - Parameters:
    ///   - title: The menu's title.
    ///   - systemImage: The SF Symbol name for the label's icon.
    ///   - isPresented: A binding to whether the menu is open, or `nil` to
    ///     leave that to the menu. An inline menu and a submenu ignore it.
    ///     TUI's own: SwiftUI has no such parameter.
    ///   - content: The menu's items.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, systemImage: String, isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(isPresented: isPresented, content: content) { TUIFoundation.Label(title, systemImage: systemImage) }
    }

    /// Creates a menu whose label is a localised title and an SF Symbol, with a
    /// primary action — see ``init(isPresented:content:label:primaryAction:)``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the menu's title.
    ///   - systemImage: The SF Symbol name for the label's icon.
    ///   - isPresented: A binding to whether the menu is open, or `nil` to
    ///     leave that to the menu. An inline menu and a submenu ignore it.
    ///     TUI's own: SwiftUI has no such parameter.
    ///   - content: The menu's items.
    ///   - primaryAction: What pressing the label does; the menu opens from
    ///     the caret beside it instead.
    public init(
        _ titleKey: LocalizedStringKey, systemImage: String, isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content,
        primaryAction: @escaping () -> Void
    ) {
        self.init(
            isPresented: isPresented, content: content,
            label: { TUIFoundation.Label(titleKey, systemImage: systemImage) },
            primaryAction: primaryAction)
    }
}

extension Menu where Label == MenuStyleConfiguration.Label, Content == MenuStyleConfiguration.Content {
    /// Draws a menu as the style outside a custom one would.
    ///
    /// Use it inside a ``MenuStyle``'s ``MenuStyle/makeBody(configuration:)``
    /// to draw the menu as the style outside the custom one would, and add to
    /// it:
    ///
    /// ```swift
    /// struct RedBorderMenuStyle: MenuStyle {
    ///     func makeBody(configuration: Configuration) -> some View {
    ///         Menu(configuration)
    ///             .border(.red)
    ///     }
    /// }
    /// ```
    ///
    /// - Parameter configuration: The menu's label and items.
    public init(_ configuration: MenuStyleConfiguration) {
        self.label = configuration.label
        self.content = configuration.content
        self.configuration = configuration
    }
}

// MARK: - Style bridge

/// Renders whichever ``MenuStyle`` is in force.
///
/// `Renderable` because the style is held as an existential: opening it to call
/// ``MenuStyle/makeBody(configuration:)`` needs the buffer-returning bridge, the
/// same shape `Button` uses for `ButtonStyle`.
private struct _MenuStyleBody: View, Renderable, Layoutable {
    let configuration: MenuStyleConfiguration

    var body: Never {
        fatalError("_MenuStyleBody renders via Renderable")
    }

    /// Measured through the style's own body rather than by rendering this menu
    /// and discarding the buffer — the same trade ``Button`` makes, and sound
    /// for the same reason: ``MenuStyle/makeBuffer(configuration:context:)`` is
    /// `renderToBuffer(makeBody(configuration:))` and lives in an extension, not
    /// a protocol requirement, so every style's buffer is its body's buffer.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let style = context.environment.menuStyle
        // A body that cannot size itself is going to be drawn to be measured
        // whichever way it is asked; going through the style would only build
        // it twice for the same answer.
        guard style.bodyCanMeasureItself else {
            return MeasureWalk.measureFixedByRendering(self, proposal: proposal, context: context)
        }
        return style.makeSize(configuration: configuration, proposal: proposal, context: bodyContext(context))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        context.environment.menuStyle.makeBuffer(configuration: configuration, context: bodyContext(context))
    }

    /// The context the style's body draws in: one that sees the style outside
    /// it, so a `Menu(configuration)` in a custom style's body draws as that
    /// style would rather than recursing into this one.
    private func bodyContext(_ context: RenderContext) -> RenderContext {
        var body = context
        body.environment.menuStyleChain = context.environment.menuStyleChain.inside
        return body
    }
}
