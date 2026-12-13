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
/// installed), and only where the user is at that Mac or has said their
/// terminal draws them (``EnvironmentValues/drawsSFSymbols``, `TUI_SF_SYMBOLS`).
/// When the symbol isn't drawn — a non-Apple platform, a session over ssh, or
/// an unknown name — the label renders **just its title**, with no icon column
/// and no stray gap, so the call site stays correct everywhere. See ``SFSymbol``.
public struct Label<Title: View, Icon: View> {
    /// How the title and icon are arranged, and which of them is shown. Set by
    /// ``View/labelStyle(_:)`` anywhere above this label.
    @Environment(\.labelStyleChain) private var styles

    /// Whether SF Symbols are drawn here (``EnvironmentValues/drawsSFSymbols``):
    /// an icon that is a symbol counts as no icon where they are not.
    @Environment(\.drawsSFSymbols) private var drawsSFSymbols

    let title: Title
    let icon: Icon
    /// When `false`, only the title is rendered (no icon, no leading gap). An
    /// icon that is an SF Symbol which will not draw is hidden by the body
    /// besides (`_SymbolIcon.drawsNothing(asIcon:drawingSymbols:)`), whichever
    /// initialiser made it.
    let iconIsVisible: Bool

    /// Makes a label from any two views: one for the words, one for the
    /// picture beside them.
    ///
    /// - Parameters:
    ///   - title: Builds the title.
    ///   - icon: Builds the icon, drawn before the title.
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
        // An icon that is a symbol which will not draw counts as no icon,
        // however the label is spelled, so `.iconOnly` shows the title rather
        // than nothing and the default style leaves no gap
        // (`_SymbolIcon.drawsNothing(asIcon:drawingSymbols:)`). Asked here, of
        // the environment's `drawsSFSymbols`, so an app's or the launch's
        // answer decides it (owner ruling O-16).
        let showsIcon = iconIsVisible && !_SymbolIcon.drawsNothing(asIcon: icon, drawingSymbols: drawsSFSymbols)
        let body = styles.style.makeAnyBody(
            configuration: LabelStyleConfiguration(
                title: AnyView(title),
                icon: AnyView(icon),
                iconIsVisible: showsIcon))
        if styles.isRoot {
            return body
        }
        return AnyView(body.environment(\.labelStyleChain, styles.inside))
    }
}
extension Label: View {}

// MARK: - From a configuration

extension Label where Title == LabelStyleConfiguration.Title, Icon == LabelStyleConfiguration.Icon {
    /// Makes a label from the configuration a label style is handed.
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
    /// Where the symbol is drawn (``EnvironmentValues/drawsSFSymbols``, and a
    /// name ``SFSymbol`` knows) the glyph is shown before the title; otherwise
    /// only the title is shown. This matches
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
        // Whether the symbol appears is the body's question, of the
        // environment (`drawsSFSymbols`), which an initialiser cannot read: the
        // icon is a `_SymbolIcon`, which `_SymbolIcon.drawsNothing(asIcon:drawingSymbols:)`
        // answers for. Asked of the BASE name: a variant applied further down
        // decides which cut is drawn, but not whether there is an icon at all —
        // and it cannot, because `_SymbolIcon` falls back to this same base
        // symbol whenever no cut of the variant ships.
        self.init(
            title: title,
            icon: _SymbolIcon(name: systemImage),
            iconIsVisible: true)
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
        _drawsSFSymbols.resolveEnvironment(environment)
    }
}
