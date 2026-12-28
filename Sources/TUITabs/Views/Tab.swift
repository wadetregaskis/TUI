//  🖥️ TUI — A Terminal UI framework for Swift
//  Tab.swift
//
//  A tab of a tab view: its label, its selection value, its role, and the
//  content shown while it is selected.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIStyling

// MARK: - Tab

// Decisions C11: an image: tab's picture in the sidebar, its title alone in
// the strip.
/// One tab of a tab view: the label drawn in its strip or sidebar, and the
/// content shown while it is selected.
///
/// ```swift
/// TabView(selection: $selection) {
///     Tab("Received", systemImage: "tray.and.arrow.down.fill", value: 0) {
///         ReceivedView()
///     }
///     .badge(2)
///     Tab("Sent", systemImage: "tray.and.arrow.up.fill", value: 1) {
///         SentView()
///     }
/// }
/// ```
///
/// A tab with a `value` is selected by it. One without belongs in a
/// ``TabView`` built without a selection, which keeps track of it itself.
///
/// The label is drawn in the tab view's strip as text: the title, after the
/// SF Symbol `systemImage` names where the terminal can draw that symbol (see
/// ``Label/init(_:systemImage:)-(LocalizedStringKey,_)``). A label view of
/// your own (`Tab(content:label:)`) is drawn whole inside the tab's chip, in
/// the strip's ink where it states no colour of its own, and as tall as it
/// draws: a row of the strip is as tall as its tallest label. The `image:` forms find
/// the image they name as `Image(_:bundle:)` finds it, as `Label(_:image:)`'s
/// do, and are declared in TUITabImages, a module built on this one and
/// TUIBitmaps: a `.sidebarAdaptable` sidebar's row draws the picture in the
/// two cells a symbol takes before the title, and a strip's chip draws the
/// title alone, as it does for a symbol the terminal cannot draw.
///
/// TUI-specific: `Tab(_:value:content:)`, a title with no symbol, which SwiftUI
/// spells with a `systemImage:` a terminal mostly cannot draw.
public struct Tab<Value: Hashable, Content: View, Label: View>: TabContent {
    /// The type of the value that selects this tab: its `value`'s type.
    public typealias TabValue = Value

    /// The tab's selection value, or `nil` for a tab selected by its place.
    let value: Value?

    /// The tab's role.
    let role: TabRole?

    /// The tab's label.
    let label: Label

    /// The view shown while the tab is selected.
    let content: Content

    /// `package` for the `image:` initialisers, which TUITabImages declares.
    package init(value: Value?, role: TabRole?, label: Label, content: Content) {
        self.value = value
        self.role = role
        self.label = label
        self.content = content
    }

    /// A tab is primitive tab content: it hands itself over.
    public var body: Tab<Value, Content, Label> {
        return self  // swiftlint:disable:this implicit_return
    }
}

extension Tab: _TabContentPrimitive {
    func appendTabs(to tabs: inout _TabList) {
        let title: String
        var titleSource: LocalizedTextSource?
        var symbolGlyph: String?
        var customLabel: AnyView?
        var icon: Image?
        switch label {
        case let label as DefaultTabLabel:
            title = label.stripTitle(role: role)
            titleSource = label.titleSource ?? (label.title == nil ? role?.titleSource : nil)
            symbolGlyph = label.symbolGlyph
            icon = label.image
            // A title its key's Markdown styles is drawn as a label of the
            // app's own is, a view in the chip, so its styles show.
            customLabel = label.stripLabel.map { AnyView($0) }
        case is EmptyView: title = ""
        default:
            title = ""
            customLabel = AnyView(label)
        }
        let erased: AnyHashable
        if let value { erased = AnyHashable(value) } else { erased = tabs.nextPosition }
        var tab = _RawTab(
            value: erased, title: title, titleSource: titleSource, symbolGlyph: symbolGlyph,
            customLabel: customLabel, icon: icon, content: AnyView(content), role: role)
        // Its value is its place, but neither its state nor the choice of it
        // is kept by that: both stay with where it is written when a tab
        // before it comes or goes (`ImplicitTabSelection`).
        if value == nil { tab.structuralKey = tabs.structuralKey() }
        tabs.append(tab)
    }
}

// MARK: - A title and a symbol

extension Tab where Label == DefaultTabLabel {
    /// Creates a tab with a localised title and an SF Symbol, selected by
    /// `value`.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the tab's title — a literal is looked up, see
    ///     ``LocalizedStringKey``.
    ///   - systemImage: The SF Symbol drawn before the title, where the
    ///     terminal can draw it.
    ///   - value: The selection value that selects this tab.
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    public init(
        _ titleKey: LocalizedStringKey, systemImage: String, value: Value, role: TabRole? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            value: value, role: role,
            label: DefaultTabLabel(titleKey: titleKey, systemImage: systemImage),
            content: content())
    }

    /// Creates a tab with a title shown as written and an SF Symbol, selected
    /// by `value`.
    ///
    /// - Parameters:
    ///   - title: The tab's title.
    ///   - systemImage: The SF Symbol drawn before the title, where the
    ///     terminal can draw it.
    ///   - value: The selection value that selects this tab.
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, systemImage: String, value: Value, role: TabRole? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            value: value, role: role,
            label: DefaultTabLabel(title: String(title), systemImage: systemImage),
            content: content())
    }

    /// Creates a tab with a localised title, selected by `value`.
    ///
    /// TUI-specific: SwiftUI's titled tabs also name a symbol or an image.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the tab's title — a literal is looked up, see
    ///     ``LocalizedStringKey``.
    ///   - value: The selection value that selects this tab.
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    public init(
        _ titleKey: LocalizedStringKey, value: Value, role: TabRole? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            value: value, role: role, label: DefaultTabLabel(titleKey: titleKey, systemImage: nil),
            content: content())
    }

    /// Creates a tab with a title shown as written, selected by `value`.
    ///
    /// Generic over `StringProtocol` rather than taking a concrete `String`,
    /// which is what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey``. TUI-specific.
    ///
    /// - Parameters:
    ///   - title: The tab's title.
    ///   - value: The selection value that selects this tab.
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, value: Value, role: TabRole? = nil, @ViewBuilder content: () -> Content
    ) {
        self.init(
            value: value, role: role, label: DefaultTabLabel(title: String(title), systemImage: nil),
            content: content())
    }

    /// Creates a tab with no title, selected by `value`: a role's own label
    /// (``TabRole/search`` is "Search"), or none.
    ///
    /// - Parameters:
    ///   - value: The selection value that selects this tab.
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    public init(value: Value, role: TabRole?, @ViewBuilder content: () -> Content) {
        self.init(
            value: value, role: role, label: DefaultTabLabel(title: nil, systemImage: nil),
            content: content())
    }
}

extension Tab where Value == Never, Label == DefaultTabLabel {
    /// Creates a tab with a localised title and an SF Symbol, in a tab view
    /// without a selection.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the tab's title.
    ///   - systemImage: The SF Symbol drawn before the title, where the
    ///     terminal can draw it.
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    public init(
        _ titleKey: LocalizedStringKey, systemImage: String, role: TabRole? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            value: nil, role: role,
            label: DefaultTabLabel(titleKey: titleKey, systemImage: systemImage),
            content: content())
    }

    /// Creates a tab with a title shown as written and an SF Symbol, in a tab
    /// view without a selection.
    ///
    /// - Parameters:
    ///   - title: The tab's title.
    ///   - systemImage: The SF Symbol drawn before the title, where the
    ///     terminal can draw it.
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, systemImage: String, role: TabRole? = nil, @ViewBuilder content: () -> Content
    ) {
        self.init(
            value: nil, role: role,
            label: DefaultTabLabel(title: String(title), systemImage: systemImage),
            content: content())
    }

    /// Creates a tab with no title, in a tab view without a selection: a
    /// role's own label (``TabRole/search`` is "Search"), or none.
    ///
    /// - Parameters:
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    public init(role: TabRole?, @ViewBuilder content: () -> Content) {
        self.init(
            value: nil, role: role, label: DefaultTabLabel(title: nil, systemImage: nil),
            content: content())
    }
}

// MARK: - A label of the app's own

extension Tab {
    /// Creates a tab with a label of your own, selected by `value`.
    ///
    /// The strip draws the label inside the tab's chip, in the strip's ink
    /// where it states no colour of its own.
    ///
    /// - Parameters:
    ///   - value: The selection value that selects this tab.
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    ///   - label: The tab's label.
    public init(
        value: Value, role: TabRole? = nil, @ViewBuilder content: () -> Content,
        @ViewBuilder label: () -> Label
    ) {
        self.init(value: value, role: role, label: label(), content: content())
    }
}

extension Tab where Value == Never {
    /// Creates a tab with a label of your own, in a tab view without a
    /// selection.
    ///
    /// - Parameters:
    ///   - role: The tab's role.
    ///   - content: The view shown while the tab is selected.
    ///   - label: The tab's label.
    public init(role: TabRole? = nil, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.init(value: nil, role: role, label: label(), content: content())
    }
}

// MARK: - No label

extension Tab where Label == EmptyView {
    /// Creates a tab with no label, selected by `value`.
    ///
    /// - Parameters:
    ///   - value: The selection value that selects this tab.
    ///   - content: The view shown while the tab is selected.
    public init(value: Value, @ViewBuilder content: () -> Content) {
        self.init(value: value, role: nil, label: EmptyView(), content: content())
    }
}

extension Tab where Value == Never, Label == EmptyView {
    /// Creates a tab with no label, in a tab view without a selection.
    ///
    /// - Parameter content: The view shown while the tab is selected.
    public init(@ViewBuilder content: () -> Content) {
        self.init(value: nil, role: nil, label: EmptyView(), content: content())
    }
}

// MARK: - Values promoted to an optional selection

// SwiftUI's overloads for a tab view whose selection is OPTIONAL: each tab
// names a bare value, and the tab's value type is that value's Optional, so the
// builder's one selection type holds. Less generic than these, the forms above
// win wherever both apply.

extension Tab where Label == DefaultTabLabel {
    /// Creates a tab with a localised title and an SF Symbol, selected by
    /// `value` in a tab view whose selection is optional.
    public init<T: Hashable>(
        _ titleKey: LocalizedStringKey, systemImage: String, value: T, role: TabRole? = nil,
        @ViewBuilder content: () -> Content
    ) where Value == T? {
        self.init(
            value: value, role: role,
            label: DefaultTabLabel(titleKey: titleKey, systemImage: systemImage),
            content: content())
    }

    /// Creates a tab with a title shown as written and an SF Symbol, selected
    /// by `value` in a tab view whose selection is optional.
    @_disfavoredOverload
    public init<S: StringProtocol, T: Hashable>(
        _ title: S, systemImage: String, value: T, role: TabRole? = nil,
        @ViewBuilder content: () -> Content
    ) where Value == T? {
        self.init(
            value: value, role: role,
            label: DefaultTabLabel(title: String(title), systemImage: systemImage),
            content: content())
    }

    /// Creates a tab with a localised title, selected by `value` in a tab view
    /// whose selection is optional. TUI-specific.
    public init<T: Hashable>(
        _ titleKey: LocalizedStringKey, value: T, role: TabRole? = nil,
        @ViewBuilder content: () -> Content
    ) where Value == T? {
        self.init(
            value: value, role: role,
            label: DefaultTabLabel(titleKey: titleKey, systemImage: nil), content: content())
    }

    /// Creates a tab with a title shown as written, selected by `value` in a
    /// tab view whose selection is optional. TUI-specific.
    @_disfavoredOverload
    public init<S: StringProtocol, T: Hashable>(
        _ title: S, value: T, role: TabRole? = nil, @ViewBuilder content: () -> Content
    ) where Value == T? {
        self.init(
            value: value, role: role,
            label: DefaultTabLabel(title: String(title), systemImage: nil), content: content())
    }

    /// Creates a tab with no title, selected by `value` in a tab view whose
    /// selection is optional.
    public init<V: Hashable>(value: V, role: TabRole?, @ViewBuilder content: () -> Content)
    where Value == V? {
        self.init(
            value: value, role: role, label: DefaultTabLabel(title: nil, systemImage: nil),
            content: content())
    }
}

extension Tab {
    /// Creates a tab with a label of your own, selected by `value` in a tab
    /// view whose selection is optional.
    public init<V: Hashable>(
        value: V, role: TabRole? = nil, @ViewBuilder content: () -> Content,
        @ViewBuilder label: () -> Label
    ) where Value == V? {
        self.init(value: value, role: role, label: label(), content: content())
    }
}

extension Tab where Label == EmptyView {
    /// Creates a tab with no label, selected by `value` in a tab view whose
    /// selection is optional.
    public init<V: Hashable>(value: V, @ViewBuilder content: () -> Content) where Value == V? {
        self.init(value: value, role: nil, label: EmptyView(), content: content())
    }
}

// MARK: - DefaultTabLabel

/// The label of a tab built from a title and an SF Symbol or a named image:
/// the symbol, where the terminal can draw it, or the picture, then the title.
nonisolated public struct DefaultTabLabel: View {
    /// The title, or `nil` for a tab whose role names it.
    let title: String?
    /// The SF Symbol's name, or `nil`.
    let systemImage: String?
    /// The picture an `image:` initialiser named, or `nil`.
    let image: Image?
    /// The title key drawn as a `Text` of it draws, where its Markdown styles
    /// some of it (`**Bold** tab`), and `nil` otherwise. Drawn with its styles
    /// where the tab has no icon (``stripLabel``), as SwiftUI's is; ``title``
    /// is its words.
    let styledTitle: Text?
    /// Where ``title`` came from when read from a key, so a subtree's
    /// `\.locale` can read it again.
    let titleSource: LocalizedTextSource?

    /// `package` for the `image:` initialisers, which TUITabImages declares.
    package init(
        title: String?, systemImage: String?, image: Image? = nil, styledTitle: Text? = nil,
        titleSource: LocalizedTextSource? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.image = image
        self.styledTitle = styledTitle
        self.titleSource = titleSource
    }

    /// The label of a title key: its words, and the key drawn with its
    /// Markdown's styles where they style any of it.
    package init(titleKey: LocalizedStringKey, systemImage: String?, image: Image? = nil) {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(
            title: resolved.plain, systemImage: systemImage, image: image, styledTitle: resolved.styled,
            titleSource: resolved.source)
    }

    /// What the strip draws as this label where it draws a view rather than
    /// its words: the styled title, for a tab with no icon — `nil` for every
    /// other, whose words the strip draws itself (``stripTitle(role:)``).
    var stripLabel: Text? {
        guard systemImage == nil, image == nil else { return nil }
        return styledTitle
    }

    @MainActor private func titleText(_ words: String) -> Text {
        var text = Text(verbatim: words)
        text.localization = titleSource
        return text
    }

    @MainActor public var body: some View {
        if let image, let title {
            TUIFoundation.Label { titleText(title) } icon: { Self.icon(image) }
        } else if let systemImage, let title {
            if titleSource != nil {
                TUIFoundation.Label { titleText(title) } icon: { Image(systemName: systemImage) }
            } else {
                TUIFoundation.Label(title, systemImage: systemImage)
            }
        } else if let stripLabel {
            stripLabel
        } else {
            titleText(title ?? "")
        }
    }

    /// A tab's picture as its label draws it: in the two cells a symbol
    /// takes, as `Label(_:image:)` draws its icon.
    @MainActor static func icon(_ image: Image) -> some View {
        image.resizable().frame(width: 2, height: 1)
    }

    /// The words a tab view's strip draws for this label: the title — or, for
    /// a tab with no title, its role's own (``TabRole/search``'s "Search").
    /// The symbol's glyph goes before them where the tab view's environment
    /// draws symbols (``symbolGlyph``, `_RawTab.drawingSymbol(_:)`).
    @MainActor func stripTitle(role: TabRole?) -> String {
        title ?? role?.defaultTitle ?? ""
    }

    /// The glyph of the SF Symbol, where the name table knows it: drawn before
    /// the title where ``EnvironmentValues/drawsSFSymbols`` is `true`, which
    /// the tab view reads, a tab being declared before any environment is
    /// known.
    var symbolGlyph: String? {
        systemImage.flatMap { SFSymbol.glyph(named: $0) }
    }
}

// MARK: - TabRole

/// A special job a tab does, such as searching, which can change how the
/// tab is labelled.
public struct TabRole: Hashable, Sendable {
    /// Which role this is.
    private let name: String

    // Measured on macOS 15.8 in a grouped tab view: an untitled `.search` tab is labelled "Search".
    /// The search role: a tab whose content searches.
    ///
    /// A search tab with no title of its own is labelled "Search", matching
    /// SwiftUI.
    public static var search: Self { Self(name: "search") }

    /// The label a tab of this role has when it is given no title.
    var defaultTitle: String? {
        self == .search ? LocalizationService.shared.string(for: LocalizationKey.Label.search) : nil
    }

    /// The framework source for ``defaultTitle``, so a search tab follows a
    /// subtree's `\.locale`.
    var titleSource: LocalizedTextSource? {
        self == .search ? .framework(LocalizationKey.Label.search.rawValue) : nil
    }
}
