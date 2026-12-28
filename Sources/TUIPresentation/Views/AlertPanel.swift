//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertPanel.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// Called `Alert` until 2026-10-23; renamed by decisions DEPR-ALERT-NAME.
/// A modal alert view that displays a title, message, and optional action buttons.
///
/// TUI-specific. SwiftUI's own `Alert` is the old value type that
/// `alert(isPresented:content:)` took, soft-deprecated. TUI has none of its
/// API, and names this view so that it does not read as that retired type.
/// SwiftUI code presents alerts with `alert(_:isPresented:actions:message:)`
/// and its siblings, which build one of these.
///
/// `AlertPanel` draws the panel. **Presenting it is a separate job**, and the way to
/// do it is ``View/alert(_:isPresented:actions:message:)-(LocalizedStringKey,_,_,_)`` or
/// ``View/modal(isPresented:onDismiss:content:)``.
///
/// ## Structure
///
/// - **Header**: Title (rendered in the top border)
/// - **Body**: Message
/// - **Footer**: Action buttons (separated by optional separator line), in a
///   row, or stacked one to a row where they do not fit on one. Presented, the
///   panel opens with the focus on its default button: the one marked
///   `.keyboardShortcut(.defaultAction)`, or else the first that isn't a
///   Cancel, unless that one is destructive. With no default it can choose,
///   it opens on Cancel
///
/// A border part left `nil` here comes from ``View/dialogBorder(_:style:titleColor:)``
/// around the panel, as it does for the alerts the presentation modifiers draw.
///
/// ## Examples
///
/// ```swift
/// // Simple alert
/// AlertPanel(title: "Warning", message: "Are you sure?")
///
/// // An alert panel with action buttons
/// AlertPanel(title: "Confirm", message: "Delete this item?") {
///     Button("Yes") { }
///     Button("No") { }
/// }
///
/// // Present it. `.alert` builds the panel for you from a title and actions;
/// // `.modal` takes an AlertPanel (or a Dialog) you built yourself.
/// mainContent
///     .alert("Notice", isPresented: $showing) {
///         Button("OK") { showing = false }
///     } message: {
///         Text("Operation complete!")
///     }
///
/// mainContent
///     .modal(isPresented: $showing) {
///         AlertPanel(title: "Notice", message: "Operation complete!") {
///             Button("OK") { showing = false }
///         }
///     }
/// ```
///
/// > Important: Do **not** present an `AlertPanel` with bare `.dimmed().overlay()`.
/// > This documentation taught that pattern, and it does not work: `.dimmed()`
/// > dims and deadens the background in place, and `.overlay` composites the
/// > panel into the page in flow. The panel never captures the keyboard,
/// > Escape does not close it, it is not centred on the screen, and anything
/// > OUTSIDE the dimmed subtree stays live. The
/// > presentation modifiers do all four things — dim the background AND make
/// > it inert, capture focus in a section of their own, publish ESC to
/// > dismiss, and centre the panel on the whole screen no matter where in the
/// > tree the modifier is attached. ``Dialog`` carries the same warning.
///
/// Composing an `AlertPanel` inline — in a `ZStack`, or through `.overlay` — is
/// still legitimate when what you want is an alert-SHAPED panel that is part
/// of the page. It is only "modal" that it cannot give you.
nonisolated public struct AlertPanel<Actions: View>: View {
    /// The alert title.
    let title: String

    /// The alert message.
    let message: String

    /// The shared visual configuration.
    let config: ContainerConfig

    /// The action views (typically buttons).
    let actions: Actions

    /// Whether the action buttons stack vertically (an action-sheet /
    /// confirmation-dialog column) rather than the default horizontal row.
    let verticalButtons: Bool

    /// Whether the buttons, in a row, keep a confirmation dialog's column
    /// order and focus (``AlertButtonRow``): a confirmation dialog laid out
    /// side by side (``View/dialogButtonAxis(_:)``).
    var confirmationOrder = false

    /// The sign the title starts with, where a preset gives one: ⚠️ for
    /// ``warning(title:message:actions:)``, 🛑 for an error, ℹ️ for info and ✅
    /// for success. A plain alert has none. A critical dialog's caution sign
    /// takes its place (``_AlertPanelCore``'s `resolvedTitle`).
    var titleMark: String?

    /// Where the title's and the message's words came from, when they were
    /// read from keys: read again when the alert is drawn where a subtree's
    /// `\.locale` names another language, as a `Text` made from a key is.
    /// `nil` for words displayed as written.
    var titleSource: LocalizedTextSource?
    var messageSource: LocalizedTextSource?

    /// This alert, noting where its title's and message's words came from
    /// (``titleSource``, ``messageSource``).
    nonisolated func withSources(title: LocalizedTextSource?, message: LocalizedTextSource?) -> Self {
        var sourced = self
        sourced.titleSource = title
        sourced.messageSource = message
        return sourced
    }

    /// Creates an alert with localised text and custom action views.
    ///
    /// String **literals** bind here, so they are lookup keys — see
    /// ``LocalizedStringKey``. Both of them: an alert's message is prose the
    /// reader has to understand, not data.
    ///
    /// > Note: Both must be literals, or neither is looked up — a computed
    ///   `String` in either slot picks the plain-`String` overload below, which
    ///   displays what it is given. Resolve such a pair yourself.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the alert title.
    ///   - messageKey: The key for the alert message.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border colour (default: theme border).
    ///   - titleColor: The title colour (default: theme accent).
    ///   - showFooterSeparator: Whether to show separator before actions (default: true).
    ///   - verticalButtons: Stack the buttons vertically (default: `false`).
    ///   - actions: The action views to display in the footer.
    public init(
        title titleKey: LocalizedStringKey,
        message messageKey: LocalizedStringKey,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        showFooterSeparator: Bool = true,
        verticalButtons: Bool = false,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(
            title: titleKey.localized,
            message: messageKey.localized,
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor,
            showFooterSeparator: showFooterSeparator,
            verticalButtons: verticalButtons,
            actions: actions
        )
        titleSource = titleKey.textSource
        messageSource = messageKey.textSource
    }

    /// Creates an alert with custom action views, displayed as written.
    ///
    /// Generic over `StringProtocol` — in **both** slots, the way
    /// `LabeledContent`'s pair is — rather than taking concrete `String`s,
    /// which is what keeps a *literal* binding to the key overload above; see
    /// ``LocalizedStringKey``. `@_disfavoredOverload` alone is not enough once
    /// the initialiser takes another required argument, and this one takes
    /// `actions`.
    ///
    /// - Parameters:
    ///   - title: The alert title.
    ///   - message: The alert message.
    ///   - borderStyle: The border style (default: appearance borderStyle).
    ///   - borderColor: The border colour (default: theme border).
    ///   - titleColor: The title colour (default: theme accent).
    ///   - showFooterSeparator: Whether to show separator before actions (default: true).
    ///   - verticalButtons: Stack the buttons vertically (default: `false`).
    ///   - actions: The action views to display in the footer.
    @_disfavoredOverload
    public init<S1: StringProtocol, S2: StringProtocol>(
        title: S1,
        message: S2,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil,
        showFooterSeparator: Bool = true,
        verticalButtons: Bool = false,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = String(title)
        self.message = String(message)
        self.config = ContainerConfig(
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor,
            padding: EdgeInsets(horizontal: 2, vertical: 1),
            showFooterSeparator: showFooterSeparator
        )
        self.actions = actions()
        self.verticalButtons = verticalButtons
    }

    @MainActor public var body: some View {
        _AlertPanelCore(
            title: title,
            message: message,
            config: config,
            actions: actions,
            verticalButtons: verticalButtons,
            confirmationOrder: confirmationOrder,
            titleMark: titleMark,
            titleSource: titleSource,
            messageSource: messageSource
        )
    }
}

// MARK: - AlertPanel Core Rendering

/// Internal view that handles AlertPanel rendering.
///
/// This separation ensures `AlertPanel.body` returns a real `View`, allowing
/// environment modifiers like `.foregroundStyle()` to propagate correctly.
private protocol _AlertContainerCall {
    associatedtype Output
    @MainActor func call<Footer: View>(footer: Footer?) -> Output
}

private struct _MeasureAlertContainer<Content: View>: _AlertContainerCall {
    let title: String
    let config: ContainerConfig
    let content: Content
    let proposal: ProposedViewSize
    let context: RenderContext

    @MainActor func call<Footer: View>(footer: Footer?) -> ViewSize {
        measureContainer(
            title: title, config: config, content: content, footer: footer, proposal: proposal, context: context)
    }
}

private struct _RenderAlertContainer<Content: View>: _AlertContainerCall {
    let title: String
    let config: ContainerConfig
    let content: Content
    let context: RenderContext

    @MainActor func call<Footer: View>(footer: Footer?) -> FrameBuffer {
        renderContainer(title: title, config: config, content: content, footer: footer, context: context)
    }
}

struct _AlertPanelCore<Actions: View>: View, Renderable, Layoutable {
    let title: String
    let message: String
    let config: ContainerConfig
    let actions: Actions
    var verticalButtons: Bool = false
    var confirmationOrder = false
    var titleMark: String?
    var titleSource: LocalizedTextSource?
    var messageSource: LocalizedTextSource?

    var body: Never {
        fatalError("_AlertPanelCore renders via Renderable")
    }

    /// Maximum width for alerts (characters).
    private static var maxWidth: Int { 60 }

    /// Measures via the shared container path, applying the same `maxWidth`
    /// clamp `renderToBuffer` uses — to the proposal as well as the context, so
    /// the container reads the clamped width whether or not a proposal is set.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        var alertContext = context
        alertContext.availableWidth = min(context.availableWidth, Self.maxWidth)
        var alertProposal = proposal
        if let width = proposal.width {
            alertProposal = ProposedViewSize(width: min(width, Self.maxWidth), height: proposal.height)
        }
        return withResolvedFooter(
            context: context,
            call: _MeasureAlertContainer(
                title: resolvedTitle(context), config: resolvedConfig(context), content: messageBody(context),
                proposal: alertProposal, context: alertContext))
    }

    /// Draws the alert, marked as a box (``FrameBuffer/markDividerEdge(_:drawnIn:)``),
    /// so a split view's divider beside it is drawn into its edge.
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var buffer = drawn(context: context)
        if config.hasBorder { buffer.markDividerEdge(.box, drawnIn: context) }
        return buffer
    }

    private func drawn(context: RenderContext) -> FrameBuffer {
        // Limit alert width
        var alertContext = context
        alertContext.availableWidth = min(context.availableWidth, Self.maxWidth)

        return withResolvedFooter(
            context: context,
            call: _RenderAlertContainer(
                title: resolvedTitle(context), config: resolvedConfig(context), content: messageBody(context),
                context: alertContext))
    }

    /// Dispatches the concrete footer view directly to `measureContainer` or
    /// `renderContainer` without introducing an intermediate composite `View`.
    private func withResolvedFooter<Call: _AlertContainerCall>(
        context: RenderContext, call: Call
    ) -> Call.Output {
        let buttons = alertActions(from: actions, in: context)
        if let suppression = context.environment.dialogSuppression {
            return call.call(
                footer: _AlertFooter(
                    buttons: buttons, verticalButtons: verticalButtons, confirmationOrder: confirmationOrder,
                    suppression: suppression))
        }
        if verticalButtons {
            return call.call(footer: buttons.isEmpty ? nil : AlertButtonColumn(actions: buttons))
        }
        return call.call(
            footer: buttons.isEmpty ? nil : AlertButtonRow(actions: buttons, confirmationOrder: confirmationOrder))
    }

    // VS-16 advances: Documentation/Terminals/Terminal compatibility survey.md.
    /// The caution sign a critical dialog's title starts with: U+26A0 WARNING
    /// SIGN with U+FE0F, the emoji presentation — two cells, coloured by the
    /// font rather than the palette.
    ///
    /// Spelt with the selector, not bare: bare, U+26A0 is a text-presentation
    /// character that terminals draw one cell wide or two, while the selector
    /// form is a VS-16 pictograph — claimed two cells, and compensated where a
    /// host advances it one (Terminal.app, iTerm2) by the writer, as every
    /// VS-16 pictograph in an app's own text is.
    static var criticalMark: String { AlertPanelMark.warning }

    /// The title as the environment's dialog severity leaves it: a critical
    /// dialog's starts with ``criticalMark``, where macOS draws its large
    /// caution symbol; otherwise a preset's starts with its own sign
    /// (``AlertPanel/titleMark``).
    private func resolvedTitle(_ context: RenderContext) -> String {
        let mark = context.environment.dialogIsCritical ? Self.criticalMark : titleMark
        let title = titleSource?.relocalizedWords(in: context) ?? self.title
        guard let mark else { return title }
        return title.isEmpty ? mark : mark + " " + title
    }

    /// The configuration as the environment leaves it: each part of the
    /// border this panel was not given comes from ``View/dialogBorder(_:style:titleColor:)``,
    /// and then a critical dialog takes the palette's warning colour for its
    /// border and title where neither gave colours — beside the caution sign
    /// its title starts with (``resolvedTitle(_:)``).
    private func resolvedConfig(_ context: RenderContext) -> ContainerConfig {
        let border = context.environment.dialogBorder
        var resolved = config
        resolved.borderStyle = resolved.borderStyle ?? border.style
        resolved.borderColor = resolved.borderColor ?? border.color
        resolved.titleColor = resolved.titleColor ?? border.titleColor
        guard context.environment.dialogIsCritical else { return resolved }
        var critical = resolved
        critical.borderColor = critical.borderColor ?? .palette.warning
        critical.titleColor = critical.titleColor ?? .palette.warning
        return critical
    }

    /// The message, with the environment's dialog icon beside it.
    private func messageBody(_ context: RenderContext) -> _AlertMessage {
        _AlertMessage(message: messageSource?.relocalizedWords(in: context) ?? message, icon: context.environment.dialogIcon)
    }
}

// MARK: - Alert Button Row

/// Internal view that renders buttons horizontally for alerts, or stacked one
/// to a row, as ``AlertButtonColumn`` stacks them, where they do not fit on
/// one.
///
/// In `confirmationOrder`, a confirmation dialog laid out in a row
/// (``View/dialogButtonAxis(_:)``), the buttons are placed as a Mac's save
/// question places them: the first at the trailing end, Cancel before it, the
/// rest leading. They join the focus ring in that order, so ← and → go to the
/// button on that side. Tab goes on from the first to the leading end, which is
/// the column's order, begun at another button. Either way the dialog opens on
/// its default button (``AlertButtonColumn/drawn(_:context:)``).
struct AlertButtonRow: View, Renderable {
    let actions: [AlertAction]
    var confirmationOrder = false

    var body: Never {
        fatalError("AlertButtonRow renders via Renderable")
    }

    /// A confirmation's buttons in the order they are drawn: leading to
    /// trailing where they fit on one row, and the column's, top to bottom,
    /// where they are stacked instead; and the one of them it opens on, which
    /// is the column's either way. Measured to tell which, since the buttons
    /// join the focus ring as they are drawn.
    ///
    /// With them, each button's place in the column, which is its identity
    /// whichever way it is placed: a button's focus, hover and press are kept
    /// by its identity, so by its place in the order drawn, a resize that
    /// took the buttons from a column to a row moved the focus to another
    /// action with nothing pressed.
    private func placedConfirmation(
        context: RenderContext
    ) -> (actions: [AlertAction], opensOn: Int?, identities: [Int]) {
        let ordered = AlertButtonColumn.ordered(actions)
        let opensOn = ordered.initialFocusIndex
        let namespace = Namespace.ID(framework: "dialog-measure")
        let widths = ordered.enumerated().map { index, action in
            measureChild(
                action.view(prefersFocus: false, in: namespace), proposal: .unspecified,
                context: context.withChildIdentity(type: Button.self, index: index)
            ).width
        }
        guard widths.reduce(ordered.count - 1, +) <= context.availableWidth else {
            return (ordered, opensOn, Array(ordered.indices))
        }
        return (
            Array(ordered.dropFirst()) + ordered.prefix(1),
            opensOn.map { $0 == 0 ? ordered.count - 1 : $0 - 1 },
            Array(ordered.indices.dropFirst()) + ordered.indices.prefix(1))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard !actions.isEmpty else {
            return FrameBuffer(lines: [])
        }

        // Sort buttons: cancel on left, others on right; a confirmation's as
        // they are placed, which is what the arrows go by (`placedConfirmation`).
        let placed = confirmationOrder ? placedConfirmation(context: context) : nil
        let sortedButtons = placed?.actions ?? actions.sorted { lhs, rhs in
            let lhsIsCancel = lhs.role == .cancel
            let rhsIsCancel = rhs.role == .cancel
            if lhsIsCancel != rhsIsCancel {
                return lhsIsCancel  // Cancel comes first (left)
            }
            return false  // Keep original order otherwise
        }

        // Render each button under its OWN child identity — see the note in
        // `AlertButtonColumn`, which had the identical defect.
        let buttonBuffers = AlertButtonColumn.drawn(
            sortedButtons, opensOn: placed.map(\.opensOn) ?? sortedButtons.initialFocusIndex,
            identities: placed?.identities, context: context)

        // Find the maximum height
        let maxHeight = buttonBuffers.map { $0.height }.max() ?? 0

        // Calculate total width needed (buttons + spacing)
        let spacing = 1
        let totalButtonWidth = buttonBuffers.reduce(0) { $0 + $1.width }
        let totalSpacingWidth = max(0, buttonBuffers.count - 1) * spacing
        let totalNeededWidth = totalButtonWidth + totalSpacingWidth

        // Available width from context
        let availableWidth = context.availableWidth

        // Too wide for the row together, the buttons are stacked. On one row
        // the ones past the box's edge were cut off, the default action among
        // them, as it sorts right, and each still registered its focus, so Tab
        // reached a button not on screen and Return ran it. Stacked from the
        // buffers just drawn, in the row's order: each button is drawn once,
        // at the identity it registered its focus under, so the Tab order
        // runs top to bottom and the alert opens on the same button whichever
        // way its buttons are laid out. This row has no `sizeThatFits`, so the
        // alert measures it by rendering it and sizes itself for what is drawn.
        guard totalNeededWidth <= availableWidth else {
            return AlertButtonColumn.stacked(buttonBuffers, width: availableWidth)
        }

        // Right-align: calculate left padding
        let leftPadding = max(0, availableWidth - totalNeededWidth)

        // Combine horizontally (right-aligned). Each child Button
        // already carries its own hit-test region; we lift those into
        // the composed buffer by tracking the running x-offset so that
        // clicks on dialog buttons reach the right handler.
        var resultLines: [String] = Array(repeating: "", count: maxHeight)
        var resultRegions: [HitTestRegion] = []
        var resultRuns: [AnimatedCellRun] = []
        var resultFaded: [OpacityRegion] = []
        // The buttons' layers, gathered as `Section` gathers its parts' (see
        // `AlertButtonColumn`).
        var layers = FrameBuffer()
        let spacer = String.spaces(spacing)
        var xCursor = leftPadding

        for lineIndex in 0..<maxHeight {
            resultLines[lineIndex] = String.spaces(leftPadding)
        }

        for (index, buffer) in buttonBuffers.enumerated() {
            if index > 0 {
                for lineIndex in 0..<maxHeight {
                    resultLines[lineIndex] += spacer
                }
                xCursor += spacing
            }
            for lineIndex in 0..<maxHeight {
                if lineIndex < buffer.height {
                    resultLines[lineIndex] += buffer.lines[lineIndex]
                } else {
                    resultLines[lineIndex] += String.spaces(buffer.width)
                }
            }
            resultRegions.appendShifted(buffer.hitTestRegions, byX: xCursor, y: 0)
            // …and its animated runs, so the focused button's caps keep
            // breathing once the dialog composes the row. See
            // `FrameBuffer.replacingLines`, which states the rule and names
            // `AnimatedRunPropagationTests`: a dropped run freezes an animation
            // rather than removing it, so it reads as a win in a diff.
            resultRuns.append(contentsOf: buffer.shiftedAnimatedCells(byX: xCursor, y: 0))
            layers.coverOverflow(under: buffer, at: (x: xCursor, y: 0))
            layers.appendOverlays(of: buffer, shiftedByX: xCursor, y: 0)
            resultFaded.append(contentsOf: buffer.shiftedOpacityRegions(byX: xCursor, y: 0))
            xCursor += buffer.width
        }

        var result = FrameBuffer(lines: resultLines)
        result.hitTestRegions = resultRegions
        result.animatedCells = resultRuns
        result.opacityRegions = resultFaded
        result.overlays = layers.overlays
        return result
    }
}

// MARK: - Alert Button Column

/// Internal view that renders buttons stacked vertically for confirmation
/// dialogs (action sheets). A cancel-role button is sorted to the bottom, and
/// each button is centred within the dialog width.
struct AlertButtonColumn: View, Renderable {
    let actions: [AlertAction]

    var body: Never {
        fatalError("AlertButtonColumn renders via Renderable")
    }

    /// The buttons in the column's order, which is its focus order too: Cancel
    /// last (bottom), matching action-sheet convention, the rest as given.
    static func ordered(_ actions: [AlertAction]) -> [AlertAction] {
        actions.sorted { lhs, rhs in
            let lhsIsCancel = lhs.role == .cancel
            let rhsIsCancel = rhs.role == .cancel
            if lhsIsCancel != rhsIsCancel {
                return !lhsIsCancel  // non-cancel first, cancel last
            }
            return false
        }
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard !actions.isEmpty else {
            return FrameBuffer(lines: [])
        }

        let sortedButtons = Self.ordered(actions)

        // Each button renders under its OWN child identity. A `Button`'s
        // default focus ID is derived from `context.identity.path`, so rendering
        // them all from the SAME context gives every button in the dialog one
        // identity: the focus system then sees a single control — they all pulse
        // together, Tab cannot move between them, and Return runs whichever
        // action that one id resolves to, whatever the pointer or the arrows
        // said. (Clicking still works, because a click routes by hit region to a
        // handler id, which is per-button.) `ButtonRow` has always done this;
        // the alert's two containers had not.
        //
        // Indexed by SORTED position, which is both the drawn order and the
        // order the focus ring walks, so Tab runs top to bottom.
        let buttons = Self.drawn(sortedButtons, opensOn: sortedButtons.initialFocusIndex, context: context)
        return Self.stacked(buttons, width: context.availableWidth)
    }

    /// `actions`, in the order given, each drawn at its own identity; in a
    /// presented dialog, the one it opens with the focus on, `opensOn`
    /// (``Swift/Array/initialFocusIndex``), its default button, prefers the
    /// focus, so the dialog opens there rather than on the first button in
    /// the focus order. Not in a panel drawn in a page, which would take the
    /// page's own first focus.
    ///
    /// `identities` gives each action the index of its identity where that is
    /// not its place in `actions`: a confirmation's row, drawn in another
    /// order than its column (`AlertButtonRow.placedConfirmation`).
    static func drawn(
        _ actions: [AlertAction], opensOn: Int?, identities: [Int]? = nil, context: RenderContext
    ) -> [FrameBuffer] {
        let focused = context.environment.isPresented ? opensOn : nil
        // One namespace per panel, keyed by where it is drawn: TUI's own, so
        // no app's `.focusScope(_:)` can be it.
        let namespace = Namespace.ID(framework: "dialog-default::\(context.identity.path)")
        // Said before any button is drawn, so a button before it (an alert's
        // Cancel) does not take the focus by itself for the first frame.
        if focused != nil, !context.isMeasuring { announceDefaultFocusPreference(in: namespace, context: context) }
        return actions.enumerated().map { index, action in
            TUIView.renderToBuffer(
                action.view(prefersFocus: index == focused, in: namespace),
                context: context.withChildIdentity(type: Button.self, index: identities?[index] ?? index))
        }
    }

    /// `buffers`, buttons each drawn at its own identity, stacked in order one
    /// to a row and each centred in `width`. What this column draws, and what
    /// ``AlertButtonRow`` draws where its buttons do not fit on one row.
    static func stacked(_ buffers: [FrameBuffer], width: Int) -> FrameBuffer {
        var lines: [String] = []
        var regions: [HitTestRegion] = []
        var runs: [AnimatedCellRun] = []
        var faded: [OpacityRegion] = []
        // The buttons' layers, gathered as a stack gathers its children's, and
        // `Section` its parts': what a button's label draws past its region
        // (an alignment guide's placement, `OverlayLayer.isOverflow`) is cut
        // where a later button paints, so it is drawn over the buttons before
        // it and under the buttons after it. Lifted uncut, a label pushed past
        // its button drew over the next one. A buffer of no lines: it only
        // carries the layers, so that the stack's own two steps
        // (`coverOverflow(under:at:)`, `appendOverlays(of:shiftedByX:y:)`) do
        // the work and keep the hint that none is overflow.
        var layers = FrameBuffer()
        for buffer in buffers {
            let leftPadding = max(0, (width - buffer.width) / 2)
            let pad = String.spaces(leftPadding)
            let startY = lines.count
            for line in buffer.lines {
                lines.append(pad + line)
            }
            // Lift each button's hit-test regions — and its animated runs — to
            // its position in the column. See `FrameBuffer.replacingLines` on
            // why the runs are not optional: dropping one freezes the caps
            // rather than merely failing to animate them.
            regions.appendShifted(buffer.hitTestRegions, byX: leftPadding, y: startY)
            runs.append(contentsOf: buffer.shiftedAnimatedCells(byX: leftPadding, y: startY))
            layers.coverOverflow(under: buffer, at: (x: leftPadding, y: startY))
            layers.appendOverlays(of: buffer, shiftedByX: leftPadding, y: startY)
            faded.append(contentsOf: buffer.shiftedOpacityRegions(byX: leftPadding, y: startY))
        }

        var result = FrameBuffer(lines: lines)
        result.hitTestRegions = regions
        result.animatedCells = runs
        result.opacityRegions = faded
        result.overlays = layers.overlays
        return result
    }
}

// MARK: - Convenience Initializer (no actions)

extension AlertPanel where Actions == EmptyView {
    /// Creates an actionless alert with localised text.
    ///
    /// String **literals** bind here, so they are lookup keys — see
    /// ``LocalizedStringKey``, and the note on
    /// ``AlertPanel/init(title:message:borderStyle:borderColor:titleColor:showFooterSeparator:verticalButtons:actions:)-(LocalizedStringKey,_,_,_,_,_,_,_)``
    /// about mixing a literal with a computed `String`.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the alert title.
    ///   - messageKey: The key for the alert message.
    ///   - borderStyle: The border style (default: appearance default).
    ///   - borderColor: The border colour (default: nil).
    ///   - titleColor: The title colour (default: theme accent).
    public init(
        title titleKey: LocalizedStringKey,
        message messageKey: LocalizedStringKey,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil
    ) {
        self.init(
            title: titleKey.localized,
            message: messageKey.localized,
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor
        )
        titleSource = titleKey.textSource
        messageSource = messageKey.textSource
    }

    /// Creates an alert without action buttons, displayed as written.
    ///
    /// Generic over `StringProtocol` in both slots for the same reason as the
    /// form with actions — see ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - title: The alert title.
    ///   - message: The alert message.
    ///   - borderStyle: The border style (default: appearance default).
    ///   - borderColor: The border colour (default: nil).
    ///   - titleColor: The title colour (default: theme accent).
    @_disfavoredOverload
    public init<S1: StringProtocol, S2: StringProtocol>(
        title: S1,
        message: S2,
        borderStyle: BorderStyle? = nil,
        borderColor: Color? = nil,
        titleColor: Color? = nil
    ) {
        self.title = String(title)
        self.message = String(message)
        self.config = ContainerConfig(
            borderStyle: borderStyle,
            borderColor: borderColor,
            titleColor: titleColor,
            padding: EdgeInsets(horizontal: 2, vertical: 1),
            showFooterSeparator: false
        )
        self.actions = EmptyView()
        self.verticalButtons = false
    }
}
