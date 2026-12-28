//  🖥️ TUI — A Terminal UI framework for Swift
//  Dialog.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

/// A modal dialog view with a title, customisable content, and optional footer.
///
/// `Dialog` is more flexible than ``AlertPanel`` — it accepts any content,
/// making it suitable for forms, selections, or complex interactions. Present
/// it with ``View/sheet(isPresented:onDismiss:content:)`` or
/// ``View/modal(isPresented:onDismiss:content:)``; see <doc:Presentation>.
///
/// ## Structure
///
/// - **Header**: Title (rendered in the top border)
/// - **Body**: Custom content
/// - **Footer**: Optional, typically buttons (separated by optional separator line)
///
/// ## Examples
///
/// ```swift
/// // Simple dialog
/// Dialog(title: "Settings") {
///     Text("Option 1: Enabled")
///     Text("Option 2: Disabled")
/// }
///
/// // Dialog with footer buttons
/// Dialog(title: "User Profile") {
///     Text("Name: John Doe")
///     Text("Email: john@example.com")
/// } footer: {
///     ButtonRow {
///         Button("Edit") { }
///         Button("Close") { }
///     }
/// }
///
/// // Present it modally with `.modal(isPresented:)` (or `.modal { }` for an
/// // always-on dialog). Do NOT use bare `.dimmed().overlay()` — `.dimmed()`
/// // deadens the subtree it is applied to, but the dialog still never captures
/// // the keyboard, Escape does not close it, it is not centred on the screen,
/// // and anything outside that subtree stays live. The presentation modifiers
/// // do all of it.
/// mainContent
///     .modal(isPresented: $confirming) {
///         Dialog(title: "Confirm Action") {
///             Text("Are you sure you want to proceed?")
///         } footer: {
///             ButtonRow {
///                 Button("Yes") { confirming = false }
///                 Button("No") { confirming = false }
///             }
///         }
///     }
/// ```
nonisolated public struct Dialog<Content: View, Footer: View>: View {
    /// The dialog title.
    let title: String

    /// The dialog content.
    let content: Content

    /// The footer content (typically buttons).
    let footer: Footer?

    /// The shared visual configuration.
    let config: ContainerConfig

    /// Where the title's words came from, when it was read from a key: read
    /// again when the dialog is drawn where a subtree's `\.locale` names
    /// another language, as a `Text` made from a key is. `nil` for words
    /// displayed as written.
    var titleSource: LocalizedTextSource?

    /// Creates a dialog with a localised title, content and footer.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the dialog title.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border colour (default: theme border).
    ///   - titleColor: The title colour (default: theme accent).
    ///   - padding: The inner padding (default: horizontal 2, vertical 1).
    ///   - showFooterSeparator: Whether to show separator before footer (default: true).
    ///   - footerAlignment: How the footer content is aligned within the
    ///     dialog's width (default: leading).
    ///   - content: The dialog content.
    ///   - footer: The footer content.
    public init(
        title titleKey: LocalizedStringKey,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        padding: EdgeInsets = EdgeInsets(horizontal: 2, vertical: 1),
        showFooterSeparator: Bool = true,
        footerAlignment: HorizontalAlignment = .leading,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.init(
            title: titleKey.localized,
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor,
            padding: padding,
            showFooterSeparator: showFooterSeparator,
            footerAlignment: footerAlignment,
            content: content,
            footer: footer
        )
        titleSource = titleKey.textSource
    }

    /// Creates a dialog with content and footer, titled as written.
    ///
    /// Generic over `StringProtocol`, which is both SwiftUI's own spelling and
    /// what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey`` for why the concrete-`String` spelling does not.
    ///
    /// - Parameters:
    ///   - title: The dialog title.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border colour (default: theme border).
    ///   - titleColor: The title colour (default: theme accent).
    ///   - padding: The inner padding (default: horizontal 2, vertical 1).
    ///   - showFooterSeparator: Whether to show separator before footer (default: true).
    ///   - footerAlignment: How the footer content is aligned within the
    ///     dialog's width (default: leading).
    ///   - content: The dialog content.
    ///   - footer: The footer content.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        title: S,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        padding: EdgeInsets = EdgeInsets(horizontal: 2, vertical: 1),
        showFooterSeparator: Bool = true,
        footerAlignment: HorizontalAlignment = .leading,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = String(title)
        self.config = ContainerConfig(
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor,
            padding: padding,
            showFooterSeparator: showFooterSeparator,
            footerAlignment: footerAlignment,
            // A dialog is the one container whose chrome must survive a short
            // terminal: the title says what you are looking at and the footer
            // holds Done/Cancel. So the BODY scrolls and they stay pinned,
            // rather than the whole dialog being clipped (which used to drop
            // the footer entirely) or the whole dialog scrolling (which would
            // open with the buttons off-screen).
            scrollsOverflowingBody: true
        )
        self.content = content()
        self.footer = footer()
    }

    @MainActor public var body: some View {
        _DialogCore(
            title: title,
            titleSource: titleSource,
            content: content,
            footer: footer,
            config: config
        )
    }
}

// MARK: - Equatable Conformance

// Synthesized, so it compares every stored property. Not a hand-written `static func ==`: a public one
// joins the overloads that every `==` in an app's code is checked against (TC3-API-COST).
extension Dialog: Equatable where Content: Equatable, Footer: Equatable {}

// MARK: - Dialog Core Rendering

/// Internal view that handles Dialog rendering.
///
/// This separation ensures `Dialog.body` returns a real `View`, allowing
/// environment modifiers like `.foregroundStyle()` to propagate correctly.
struct _DialogCore<Content: View, Footer: View>: View, Renderable, Layoutable {
    let title: String
    var titleSource: LocalizedTextSource?
    let content: Content
    let footer: Footer?
    let config: ContainerConfig

    var body: Never {
        fatalError("_DialogCore renders via Renderable")
    }

    private func resolvedTitle(in context: RenderContext) -> String {
        titleSource?.relocalizedWords(in: context) ?? title
    }

    /// Measures via the shared container path (analytical) instead of the
    /// render-to-measure fallback.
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

    /// Draws the dialog, marked as a box (``FrameBuffer/markDividerEdge(_:drawnIn:)``),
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

// MARK: - Convenience Initializer (no footer)

extension Dialog where Footer == EmptyView {
    /// Creates a footerless dialog with a localised title.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the dialog title.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border colour (default: theme border).
    ///   - titleColor: The title colour (default: theme accent).
    ///   - padding: The inner padding (default: horizontal 2, vertical 1).
    ///   - content: The dialog content.
    public init(
        title titleKey: LocalizedStringKey,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        padding: EdgeInsets = EdgeInsets(horizontal: 2, vertical: 1),
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: titleKey.localized,
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor,
            padding: padding,
            content: content
        )
        titleSource = titleKey.textSource
    }

    /// Creates a dialog without a footer, titled as written.
    ///
    /// Generic over `StringProtocol` for the same reason as the footered
    /// overload — see ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - title: The dialog title.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border colour (default: theme border).
    ///   - titleColor: The title colour (default: theme accent).
    ///   - padding: The inner padding (default: horizontal 2, vertical 1).
    ///   - content: The dialog content.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        title: S,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        padding: EdgeInsets = EdgeInsets(horizontal: 2, vertical: 1),
        @ViewBuilder content: () -> Content
    ) {
        self.title = String(title)
        self.config = ContainerConfig(
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor,
            padding: padding,
            showFooterSeparator: false,
            // Footerless, but the title still has to survive a short terminal.
            scrollsOverflowingBody: true
        )
        self.content = content()
        self.footer = nil
    }
}

// MARK: - In a detented sheet

/// A dialog draws its own box, so a detented sheet's grabber goes into its
/// top edge (`SheetGrabber`).
@MainActor extension Dialog: DrawsBox {}
