//  🖥️ TUI — A Terminal UI framework for Swift
//  Label.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Label

/// A standard label for user-interface items: an icon paired with a title.
///
/// Mirrors SwiftUI's `Label`. The general form takes a title and an icon view;
/// the convenience ``init(_:systemImage:)-(LocalizedStringKey,_)`` pairs a string title with an SF
/// Symbol.
///
/// ```swift
/// Label("Favourites", systemImage: "star.fill")
///
/// Label {
///     Text("Inbox")
/// } icon: {
///     Text("\u{1F4E5}")
/// }
/// ```
///
/// The icon and title are laid out horizontally with a one-cell gap.
///
/// ## SF Symbols render only in very limited circumstances
///
/// ``init(_:systemImage:)-(LocalizedStringKey,_)`` resolves the symbol through ``SFSymbol``, which only
/// produces a glyph on **Apple platforms** in a **terminal whose font carries
/// the SF Symbol glyphs** (Terminal.app with SF Mono and the SF Symbols font
/// installed). When the symbol can't be resolved — a non-Apple platform, or an
/// unknown name — the label renders **just its title**, with no icon column and
/// no stray gap, so the call site stays correct everywhere. See ``SFSymbol``.
public struct Label<Title: View, Icon: View> {
    /// How the title and icon are arranged, and which of them is shown. Set by
    /// ``View/labelStyle(_:)`` anywhere above this label.
    @Environment(\.labelStyleChain) private var styles

    let title: Title
    let icon: Icon
    /// When `false`, only the title is rendered (no icon, no leading gap). Set
    /// by ``init(_:systemImage:)-(LocalizedStringKey,_)`` when the symbol can't be resolved.
    let iconIsVisible: Bool

    /// Creates a label with a custom title and icon.
    ///
    /// - Parameters:
    ///   - title: A view builder producing the title.
    ///   - icon: A view builder producing the icon.
    public init(@ViewBuilder title: () -> Title, @ViewBuilder icon: () -> Icon) {
        self.title = title()
        self.icon = icon()
        self.iconIsVisible = true
    }

    /// Internal designated initializer; lets ``init(_:systemImage:)-(LocalizedStringKey,_)`` suppress
    /// the icon when the symbol can't be resolved.
    package init(title: Title, icon: Icon, iconIsVisible: Bool) {
        self.title = title
        self.icon = icon
        self.iconIsVisible = iconIsVisible
    }

    /// The content and behavior of this view.
    @MainActor public var body: some View {
        // The arrangement itself lives in the style — ``DefaultLabelStyle`` is
        // the icon-gap-title composition this used to inline, including the
        // icon's opt-out from cascaded text decorations.
        //
        // The body sees the style outside this one, so a `Label(configuration)`
        // a custom style draws decorates the label as it would otherwise look
        // rather than recursing into the custom style. The default style, at
        // the root, has nothing outside it and is drawn as it is.
        //
        // A builder-spelled icon that is a symbol which will not draw counts as
        // no icon, as the `systemImage:` spelling's does, so `.iconOnly` shows
        // the title rather than nothing (`_SymbolIcon.drawsNothing(asIcon:)`).
        let body = styles.style.makeAnyBody(
            configuration: LabelStyleConfiguration(
                title: AnyView(title),
                icon: AnyView(icon),
                iconIsVisible: iconIsVisible && !_SymbolIcon.drawsNothing(asIcon: icon)))
        if styles.isRoot {
            return body
        }
        return AnyView(body.environment(\.labelStyleChain, styles.inside))
    }
}
extension Label: View {}

// MARK: - From a configuration

extension Label where Title == LabelStyleConfiguration.Title, Icon == LabelStyleConfiguration.Icon {
    /// Creates a label representing the configuration of a style.
    ///
    /// Use it inside a ``LabelStyle``'s ``LabelStyle/makeBody(configuration:)``
    /// to draw the label as the style outside the custom one would, and add to
    /// it:
    ///
    /// ```swift
    /// struct RedBorderedLabelStyle: LabelStyle {
    ///     func makeBody(configuration: Configuration) -> some View {
    ///         Label(configuration)
    ///             .border(.red)
    ///     }
    /// }
    /// ```
    ///
    /// - Parameter configuration: The label being styled.
    public init(_ configuration: LabelStyleConfiguration) {
        self.init(
            title: configuration.title, icon: configuration.icon,
            iconIsVisible: configuration.iconIsVisible)
    }
}

// MARK: - SF Symbol convenience

extension Label where Title == Text, Icon == _SymbolIcon {
    /// Creates a label with a string title and an SF Symbol icon.
    ///
    /// On a terminal that can render the symbol (see ``SFSymbol``) the glyph is
    /// shown before the title; otherwise only the title is shown. This matches
    /// SwiftUI's `Label(_:systemImage:)` signature — the icon is modelled as a
    /// terminal glyph (a Private-Use character) rather than a raster image,
    /// because a terminal can only place symbols as text, not size them.
    ///
    /// The symbol's *name* is stored and resolved to a glyph while rendering, so
    /// ``View/symbolVariant(_:)`` set anywhere above the label chooses the cut —
    /// see `_SymbolIcon`.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the title shown beside the icon — a literal is
    ///     looked up, see ``LocalizedStringKey``. The `systemImage` is a symbol
    ///     name rather than display text, so it is never a key.
    ///   - systemImage: The SF Symbol name, e.g. `"star.fill"`.
    public init(_ titleKey: LocalizedStringKey, systemImage: String) {
        self.init(titled: Text(titleKey), systemImage: systemImage)
    }

    /// Creates a label with a string title, shown as written, and an SF Symbol.
    ///
    /// - Parameters:
    ///   - title: The title shown beside the icon.
    ///   - systemImage: The SF Symbol name, e.g. `"star.fill"`.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, systemImage: String) {
        self.init(titled: Text(String(title)), systemImage: systemImage)
    }

    /// A label titled `title` with the SF Symbol `systemImage`, which both
    /// public overloads make.
    private init(titled title: Text, systemImage: String) {
        // Fall back to the title alone where the symbol would not actually
        // appear — see ``SFSymbol/canRender(named:)`` for the two halves of
        // that question, and why either alone is a trap.
        //
        // Deliberately asked about the BASE name: a variant applied further
        // down decides which cut is drawn, but not whether there is an icon at
        // all — and it cannot, because `_SymbolIcon` falls back to this same base
        // symbol whenever the varied name is absent.
        let showIcon = SFSymbol.canRender(named: systemImage)
        self.init(
            title: title,
            icon: _SymbolIcon(name: systemImage),
            iconIsVisible: showIcon)
    }
}

// MARK: - The title, for a reader of words

/// A ``Label``, its title reached without its icon or its style: for a reader
/// that wants what the label says rather than what it draws — a text field's
/// suggestion, whose completion is its label's words (`suggestionWords(of:in:)`).
package protocol LabelTitled {
    /// The title, as written.
    @MainActor var labelTitle: any View { get }
}

@MainActor extension Label: LabelTitled {
    package var labelTitle: any View { title }
}

// MARK: - Environment without reflection

@MainActor extension Label: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _styles.resolveEnvironment(environment)
    }
}
