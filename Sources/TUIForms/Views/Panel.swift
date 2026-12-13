//  🖥️ TUI — A Terminal UI framework for Swift
//  Panel.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

/// A labeled container — always has a title, optionally a footer.
///
/// `Panel` groups content under a visible heading. The title is mandatory,
/// which makes it the right choice when the user needs to know *what* a
/// section contains at a glance. Think of it as an HTML `<fieldset>` or
/// a desktop "group box".
///
/// ## How Panel Differs from Box and Card
///
/// | Feature | Box | Card | Panel |
/// |---------|-----|------|-------|
/// | Border | Yes | Yes | Yes |
/// | Padding | No | Yes (default: 1 all sides) | **Yes (default: horizontal 1)** |
/// | Background color | No | Optional | **No** |
/// | Title | No | Optional | **Required** |
/// | Footer | No | Optional | **Optional** |
/// | Rendering | Composite (`body`) | Primitive (`Renderable`) | Primitive (`Renderable`) |
///
/// Use `Panel` when the section **must have a label**. A plain border has no
/// title at all, and a ``Card`` makes it optional — so if you skip the
/// title on a Card, there's nothing telling the user what they're looking
/// at. Panel enforces that every instance has a visible heading.
///
/// Note that Panel has **less default padding** than Card (horizontal 1
/// only, no vertical) and does **not** support background colors. This
/// keeps it lightweight — if you need a background or generous padding,
/// use ``Card`` instead.
///
/// ## Typical Use Cases
///
/// - Settings or configuration sections ("Network", "Display", "Audio")
/// - Grouping related form fields under a heading
/// - Sidebar sections with a labeled header
/// - Any place where a named region helps orientation
///
/// ## Behavior by Appearance
///
/// - **Standard appearances** (line, rounded, doubleLine, heavy):
///   Title is rendered **in the top border** (e.g. `┤ Settings ├`).
///
/// ## Examples
///
/// ```swift
/// // Simple panel — title is the first argument
/// Panel("Settings") {
///     Text("Option 1")
///     Text("Option 2")
/// }
///
/// // Panel with footer
/// Panel("User Info") {
///     Text("Name: John")
///     Text("Age: 30")
/// } footer: {
///     ButtonRow {
///         Button("Save") { }
///         Button("Cancel") { }
///     }
/// }
///
/// // Customized panel
/// Panel("Settings", borderStyle: .doubleLine, titleColor: .cyan) {
///     Text("Content")
/// }
/// ```
nonisolated public struct Panel<Content: View, Footer: View>: View {
    /// The title displayed in the header/border.
    let title: String

    /// Preserves the localized key so subtree `\.locale` changes re-read it at render time.
    let titleSource: LocalizedTextSource?

    /// The content of the panel.
    let content: Content

    /// The footer content (typically buttons).
    let footer: Footer?

    /// The shared visual configuration.
    let config: ContainerConfig

    /// Creates a panel with content and footer.
    ///
    /// - Parameters:
    ///   - titleKey: The title to display.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border color (default: theme border).
    ///   - titleColor: The title color (default: theme accent).
    ///   - padding: The inner padding (default: horizontal 1, vertical 0).
    ///   - showFooterSeparator: Whether to show separator before footer (default: true).
    ///   - content: The main content of the panel.
    ///   - footer: The footer content.
    public init(
        _ titleKey: LocalizedStringKey,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        padding: EdgeInsets = EdgeInsets(horizontal: 1, vertical: 0),
        showFooterSeparator: Bool = true,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(
            title: resolved.plain, titleSource: resolved.source,
            borderStyle: borderStyle, borderColor: borderColor,
            titleColor: titleColor, padding: padding,
            showFooterSeparator: showFooterSeparator, content: content, footer: footer)
    }

    /// Creates a panel with a footer whose title is displayed as written.
    ///
    /// Generic over `StringProtocol`, which is both SwiftUI's own spelling and
    /// what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey`` for why the concrete-`String` spelling does not.
    ///
    /// - Parameters:
    ///   - title: The title to display.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border color (default: theme border).
    ///   - titleColor: The title color (default: theme accent).
    ///   - padding: The inner padding (default: horizontal 1, vertical 0).
    ///   - showFooterSeparator: Whether to show separator before footer (default: true).
    ///   - content: The main content of the panel.
    ///   - footer: The footer content.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        padding: EdgeInsets = EdgeInsets(horizontal: 1, vertical: 0),
        showFooterSeparator: Bool = true,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.init(
            title: String(title), titleSource: nil,
            borderStyle: borderStyle, borderColor: borderColor,
            titleColor: titleColor, padding: padding,
            showFooterSeparator: showFooterSeparator, content: content, footer: footer)
    }

    private init(
        title: String,
        titleSource: LocalizedTextSource?,
        borderStyle: BorderStyle?,
        borderColor: Color?,
        titleColor: Color?,
        padding: EdgeInsets,
        showFooterSeparator: Bool,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.titleSource = titleSource
        self.content = content()
        self.footer = footer()
        self.config = ContainerConfig(
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor,
            padding: padding,
            showFooterSeparator: showFooterSeparator
        )
    }

    @MainActor public var body: some View {
        _PanelCore(
            title: title,
            titleSource: titleSource,
            content: content,
            footer: footer,
            config: config
        )
    }
}

// MARK: - Equatable Conformance

extension Panel: Equatable where Content: Equatable, Footer: Equatable {
    public static func == (lhs: Panel<Content, Footer>, rhs: Panel<Content, Footer>) -> Bool {
        lhs.title == rhs.title && lhs.titleSource == rhs.titleSource
            && lhs.content == rhs.content && lhs.footer == rhs.footer && lhs.config == rhs.config
    }
}

// MARK: - Convenience Initializer (no footer)

extension Panel where Footer == EmptyView {
    /// Creates a panel without a footer.
    ///
    /// - Parameters:
    ///   - titleKey: The title to display in the top border.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border color (default: theme border).
    ///   - titleColor: The title color (default: theme accent).
    ///   - padding: The inner padding (default: horizontal 1, vertical 0).
    ///   - content: The content of the panel.
    public init(
        _ titleKey: LocalizedStringKey,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        padding: EdgeInsets = EdgeInsets(horizontal: 1, vertical: 0),
        @ViewBuilder content: () -> Content
    ) {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(
            title: resolved.plain, titleSource: resolved.source,
            borderStyle: borderStyle, borderColor: borderColor,
            titleColor: titleColor, padding: padding, content: content)
    }

    /// Creates a panel whose title is displayed as written.
    ///
    /// Generic over `StringProtocol` for the same reason as the footered
    /// overload — see ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - title: The title to display in the top border.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border color (default: theme border).
    ///   - titleColor: The title color (default: theme accent).
    ///   - padding: The inner padding (default: horizontal 1, vertical 0).
    ///   - content: The content of the panel.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        padding: EdgeInsets = EdgeInsets(horizontal: 1, vertical: 0),
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: String(title), titleSource: nil,
            borderStyle: borderStyle, borderColor: borderColor,
            titleColor: titleColor, padding: padding, content: content)
    }

    private init(
        title: String,
        titleSource: LocalizedTextSource?,
        borderStyle: BorderStyle?,
        borderColor: Color?,
        titleColor: Color?,
        padding: EdgeInsets,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.titleSource = titleSource
        self.content = content()
        self.footer = nil
        self.config = ContainerConfig(
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor,
            padding: padding,
            showFooterSeparator: false
        )
    }
}

// MARK: - Panel Core Rendering

/// Internal view that handles Panel rendering.
///
/// This separation ensures `Panel.body` returns a real `View`, allowing
/// environment modifiers like `.foregroundStyle()` to propagate correctly.
struct _PanelCore<Content: View, Footer: View>: View, Renderable, Layoutable {
    let title: String
    let titleSource: LocalizedTextSource?
    let content: Content
    let footer: Footer?
    let config: ContainerConfig

    var body: Never {
        fatalError("_PanelCore renders via Renderable")
    }

    @MainActor private func resolvedTitle(in context: RenderContext) -> String {
        titleSource?.relocalizedWords(in: context) ?? title
    }

    /// Measures via the shared container path so a Panel sizes analytically
    /// (through the `Layoutable` `_ContainerViewCore`) instead of falling into
    /// `measureChild`'s render-to-measure fallback.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureContainer(
            title: resolvedTitle(in: context),
            config: config,
            content: content,
            footer: footer,
            proposal: proposal,
            context: context
        )
    }

    /// Draws the panel, marked as a box (``FrameBuffer/markDividerEdge(_:drawnIn:)``),
    /// so a split view's divider beside it is drawn into its edge.
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var buffer = renderContainer(
            title: resolvedTitle(in: context),
            config: config,
            content: content,
            footer: footer,
            context: context
        )
        if config.hasBorder { buffer.markDividerEdge(.box, drawnIn: context) }
        return buffer
    }
}

// MARK: - In a detented sheet

/// A panel draws its own box, so a detented sheet's grabber goes into its top
/// edge (`SheetGrabber`).
@MainActor extension Panel: DrawsBox {}
