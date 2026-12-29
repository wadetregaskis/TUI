//  🖥️ TUI — A Terminal UI framework for Swift
//  SwipeActionsModifier.swift
//
//  A list row's swipe actions: buttons a row reveals at one of its edges, from
//  the keyboard — a terminal has no swipe gesture to reveal them with.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension View {
    /// Gives a list row buttons that slide out from one of its edges.
    ///
    /// Write it on a row of a `List`. The actions are buttons, revealed at
    /// `edge` of the row and drawn over it: a destructive one in red, the rest
    /// in their tint.
    ///
    /// ```swift
    /// List {
    ///     ForEach(messages) { message in
    ///         MessageRow(message)
    ///             .swipeActions {
    ///                 Button("Delete", role: .destructive) { delete(message) }
    ///                 Button("Flag") { flag(message) }.tint(.orange)
    ///             }
    ///             .swipeActions(edge: .leading) {
    ///                 Button("Unread") { markUnread(message) }.tint(.blue)
    ///             }
    ///     }
    /// }
    /// ```
    ///
    /// TUI-specific: a terminal reports no swipe, so the actions are revealed
    /// from the keyboard, on the list's cursor row — ⇧→ the leading edge's and
    /// ⇧← the trailing edge's, or ⌃L and ⌃T where the terminal does not report
    /// Shift on the arrows (``RowAction/revealLeadingSwipeActions`` and
    /// ``RowAction/revealTrailingSwipeActions``, rebindable through
    /// `rowShortcuts`). Revealed, the buttons hold the keyboard: ← and →, Tab
    /// and Shift-Tab (or F7 and Shift-F7) move between them, Return or Space
    /// presses one, and Escape slides them away; the same chord again is the
    /// full swipe, which presses the first, where `allowsFullSwipe` is true. A
    /// click on a button presses it, and a click anywhere else slides them
    /// away. Where the terminal reports a trackpad's sideways swipe as the
    /// horizontal wheel, a burst of it over a row reveals that row's actions, a
    /// second burst the same way is the full swipe, and one the other way
    /// slides them away.
    ///
    /// - Parameters:
    ///   - edge: The edge of the row the actions are revealed at.
    ///   - allowsFullSwipe: Whether a full swipe performs the first action.
    ///   - content: The actions, as `Button`s.
    /// - Returns: A row with swipe actions.
    nonisolated public func swipeActions<T: View>(
        edge: HorizontalEdge = .trailing, allowsFullSwipe: Bool = true, @ViewBuilder content: () -> T
    ) -> some View {
        _SwipeActionsView(content: self, actions: content(), edge: edge, allowsFullSwipe: allowsFullSwipe)
    }
}

/// A row with swipe actions: reports them to its list as it renders, and
/// draws them while the list has revealed them.
///
/// - Important: Framework infrastructure. Created by
///   ``View/swipeActions(edge:allowsFullSwipe:content:)``.
nonisolated struct _SwipeActionsView<Content: View, Actions: View>: View {
    let content: Content
    let actions: Actions
    let edge: HorizontalEdge
    let allowsFullSwipe: Bool

    @MainActor var body: Never {
        fatalError("_SwipeActionsView renders via Renderable")
    }
}

@MainActor extension _SwipeActionsView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var buffer = TUIView.renderToBuffer(content, context: context)
        guard !context.isMeasuring, let restrictions = context.environment.listRowEditRestrictions,
            let row = restrictions.currentRowIndex
        else { return buffer }
        guard context.environment.isEnabled else { return buffer }
        report(row: row, context: context)
        if let reveal = restrictions.swipeReveal, reveal.row == row, reveal.edge == edge {
            drawRevealed(over: &buffer, reveal: reveal, context: context)
        }
        return buffer
    }

    /// Tells the list this row has actions on its edge. Replayable, as a row
    /// menu's report is, so a row served from a memo reports again.
    private func report(row: Int, context: RenderContext) {
        let (edge, allowsFullSwipe) = (edge, allowsFullSwipe)
        SwipeActionsReporter.report(edge: edge, allowsFullSwipe: allowsFullSwipe, context: context)
        context.environment.volatileReadTracker?.recordReplayableEffect()
        if let journal = context.recordingEffectJournal {
            journal.append(
                EffectJournal.Entry(
                    kind: SwipeActionsReporter.kind, channelToken: context.environment.keyChannelToken
                ) { replay in
                    SwipeActionsReporter.report(edge: edge, allowsFullSwipe: allowsFullSwipe, context: replay)
                })
        }
    }

    /// The actions revealed: drawn over the row's `edge`, holding the keyboard
    /// as a menu does (`MenuPopover.claimKeyboard`), each a menu row of a sink of
    /// their own so the highlight and the full swipe can press them.
    private func drawRevealed(over buffer: inout FrameBuffer, reveal: ListRowSwipeReveal, context: RenderContext) {
        guard context.environment.mouseEventDispatcher != nil, let storage = context.stateStorage else { return }
        let strip: SwipeStrip = storage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: SwipeActionsStateIndex.strip),
            default: SwipeStrip()
        ).value
        let sectionID = "swipe-\(context.identity.path)"
        let hide = reveal.hide
        MenuPopover.claimKeyboard(sectionID: sectionID, dismiss: { hide() }, context: context)

        strip.sink.beginPass()
        var stripContext = context.withChildIdentity(erasedType: Actions.self, index: 0)
        stripContext.environment.menuRowSink = strip.sink
        stripContext.environment.menuHighlightedOrdinal = strip.highlighted
        stripContext.environment.dismissMenu = DismissMenuAction { hide() }
        stripContext.environment.activeFocusSectionID = sectionID
        // `.borderedProminent`'s look: a destructive action in red, the rest in
        // their tint, and the highlighted one breathing as a focused button does.
        stripContext.environment.buttonStyle = BorderedProminentButtonStyle().appearance
        stripContext.availableWidth = max(1, context.availableWidth)
        var drawn = TUIView.renderToBuffer(HStack(spacing: 0) { actions }, context: stripContext)
        if strip.highlighted == nil || !strip.sink.selectableOrdinals.contains(strip.highlighted!) {
            strip.highlighted = strip.sink.selectableOrdinals.first
        }
        // The wheel's full swipe, pressed by the list as its event arrives.
        if allowsFullSwipe {
            context.environment.listRowEditRestrictions?.swipeFullSwipe = { [weak strip] in
                guard let strip, let first = strip.sink.selectableOrdinals.first else { return }
                strip.sink.activate(ordinal: first)
            }
        }
        DropdownMenu.attachDismissBackdrop(to: &drawn, context: context, onDismiss: { hide() })
        attachKeys(strip: strip, sectionID: sectionID, hide: hide, context: context)

        let rowWidth = max(buffer.width, context.availableWidth)
        buffer.overlays.append(
            OverlayLayer(
                offsetX: edge == .leading ? 0 : max(0, rowWidth - drawn.width), offsetY: 0, content: drawn,
                level: .popover, anchorHeight: 0, holdsInput: true
            ).presenting(context.identity))
    }

    /// The revealed actions' keys, in their section: ← and →, Tab and
    /// Shift-Tab, F7 and Shift-F7 move the highlight among the actions, round
    /// the ends; Return and Space press the highlighted one; Escape slides them
    /// away; the chord that revealed this edge presses the first where a full
    /// swipe is allowed, and the other edge's slides them away.
    private func attachKeys(strip: SwipeStrip, sectionID: String, hide: @escaping @MainActor () -> Void, context: RenderContext) {
        let shortcuts = context.environment.listRowEditRestrictions?.swipeKeys
        let (edge, allowsFullSwipe) = (edge, allowsFullSwipe)
        context.environment.keyEventDispatcher?.addHandler(sectionID: sectionID, hearsCommandChords: true) { [weak strip] event in
            guard let strip, event.phase != .release else { return false }
            if let revealed = shortcuts?(event) {
                if revealed == edge, allowsFullSwipe, let first = strip.sink.selectableOrdinals.first {
                    strip.sink.activate(ordinal: first)
                }
                hide()
                return true
            }
            guard !event.ctrl, !event.alt, !event.command else { return false }
            switch event.key {
            // F7 too, which moves the focus wherever Tab does: here, Tab's
            // job is to step between the actions, so it is F7's as well.
            case .left, .right, .tab, .f7:
                let forward = event.key == .right || (event.key != .left && !event.shift)
                strip.step(forward ? 1 : -1)
            case .enter, .space:
                if let highlighted = strip.highlighted { strip.sink.activate(ordinal: highlighted) }
                hide()
            case .escape, .up, .down:
                hide()
            default:
                return false
            }
            return true
        }
    }
}

@MainActor extension _SwipeActionsView: Layoutable {
    /// Measures as its content: the actions are drawn over it.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper — read-only, as `.deleteDisabled`'s is.
@MainActor extension _SwipeActionsView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _SwipeActionsView<V, Actions>(content: view, actions: actions, edge: edge, allowsFullSwipe: allowsFullSwipe)
    }

    var wrappedContent: Content { content }

    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _SwipeActionsView: DrawsContentUnchanged {}

/// `_SwipeActionsView`'s StateStorage property indices, negative: the wrapper
/// renders its caller's content at its own identity (`StateStorage.StateKey`).
/// Outside the generic type, which can hold no static stored property.
private enum SwipeActionsStateIndex {
    static let strip = -170
}

// MARK: - The revealed strip

/// The revealed actions' rows and highlight, kept from frame to frame while
/// they are revealed.
@MainActor
private final class SwipeStrip {
    /// What each action button published as it drew: its action, by ordinal.
    let sink = MenuRowSink()

    /// The action the keyboard is on.
    var highlighted: Int?

    /// Moves the highlight `offset` actions along, round the ends.
    func step(_ offset: Int) {
        let ordinals = sink.selectableOrdinals
        guard !ordinals.isEmpty else { return }
        let index = highlighted.flatMap(ordinals.firstIndex(of:)) ?? 0
        highlighted = ordinals[((index + offset) % ordinals.count + ordinals.count) % ordinals.count]
    }
}

/// A row's swipe actions reported to its list, shared by the live render and
/// by a memo replaying it.
@MainActor
private enum SwipeActionsReporter {
    /// The journal kind of the report.
    static let kind = EffectJournal.Kind("swipeActions.listRow")

    /// Reports actions on `edge` to the list row `context` is drawing.
    static func report(edge: HorizontalEdge, allowsFullSwipe: Bool, context: RenderContext) {
        guard let restrictions = context.environment.listRowEditRestrictions,
            let row = restrictions.currentRowIndex
        else { return }
        restrictions.reportSwipeActions(row: row, edge: edge, allowsFullSwipe: allowsFullSwipe)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _SwipeActionsView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _SwipeActionsView: GridRowProviding where Content: GridRowProviding {}
