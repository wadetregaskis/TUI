//  🖥️ TUI — A Terminal UI framework for Swift
//  SelectionDisabledModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

// Owner's ruling O-04 (2026-11-21): the list keeps a row's report by its id until the row drops it.
// Owner's ruling, 2026-12-06: Up/Down, the paging keys and Home/End route round an undrawn disabled row.
/// A modifier that disables selection for a view within a List, or for an
/// option of a Picker.
///
/// A picker reads it off its options (``SelectionDisabling``) and draws the
/// option disabled itself, so inside one this only draws its content
/// (``EnvironmentValues/isPickerOption``). The rest is about a list's rows.
///
/// When applied to a list row, `.selectionDisabled()` refuses to let that row
/// become the `List`'s selection: Enter/Space and a click on it do nothing
/// (`ItemListHandler.toggleSelectionAtFocusedIndex()`), and it renders with
/// a dimmed foreground to show it.
///
/// Reported to the enclosing `List` the same way `.deleteDisabled()` /
/// `.moveDisabled()` are — as the row renders, via `RowEditRestrictions`,
/// rather than by inspecting the row's structure, so a modifier written
/// outside this one (`.selectionDisabled(_:).padding()`) still counts. The
/// list keeps what a row reported by its id from frame to frame, until the
/// row draws without it or leaves the data.
/// Select All, a Shift span and a key that selects the cursor row first draw
/// any row they take that no frame has drawn, as a measure, so it can report;
/// Up/Down, Page Up/Page Down and Home/End route around a
/// `.selectionDisabled()` row drawn or not, asking each row they would land
/// on that no frame has drawn and the list keeps nothing about the same way
/// (`ItemListHandler.moveFocus(by:wrap:)`, `firstLandableRow(orElse:)`,
/// `LandingAsk`).
///
/// ## Usage
///
/// ```swift
/// List(selection: $selection) {
///     ForEach(items) { item in
///         Text(item.name)
///             .selectionDisabled(item.isLocked)
///     }
/// }
/// ```
@usableFromInline nonisolated package struct SelectionDisabledModifier<Content: View>: View {
    /// The content to apply selection disabled to.
    ///
    /// `@usableFromInline` for the `@inlinable` ``init(content:isDisabled:)``.
    @usableFromInline let content: Content

    /// Whether selection is disabled.
    @usableFromInline let isDisabled: Bool

    // Module split, step C3.
    /// The memberwise initialiser, spelled out to be `@inlinable` for
    /// ``View/selectionDisabled(_:)``, which is `@inlinable` too.
    @inlinable
    init(content: Content, isDisabled: Bool) {
        self.content = content
        self.isDisabled = isDisabled
    }

    @MainActor @usableFromInline package var body: Never {
        fatalError("SelectionDisabledModifier renders via Renderable")
    }
}

// MARK: - Equatable

extension SelectionDisabledModifier: Equatable where Content: Equatable {
    @usableFromInline package static func == (lhs: SelectionDisabledModifier<Content>, rhs: SelectionDisabledModifier<Content>) -> Bool {
        lhs.content == rhs.content && lhs.isDisabled == rhs.isDisabled
    }
}

// MARK: - Renderable

@MainActor extension SelectionDisabledModifier: Renderable {
    @usableFromInline package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        report(context)
        let buffer = TUIView.renderToBuffer(content, context: context)
        guard isDisabled, !context.environment.isPickerOption else { return buffer }
        // The doc's "dimmed foreground" promise — the persistent faint a
        // disabled control draws at no colour, which restates itself after
        // every reset a multi-run row's content already contains (see
        // `ANSIRenderer.applyPersistentDim`), and is italic too where the host
        // doesn't show faint (`TerminalClient.drawsFaint`). Everything else
        // about the buffer (hit regions, badges, opacity claims) is carried
        // through unchanged; only the drawn attributes change. It goes under
        // the row's own runs too, which the dim reaches in the lines after
        // every reset in their frames: recorded in their grounds, the tick
        // restates it with the field (`AnimatedCellRun.groundStyle`). Left out,
        // a spinner in such a row was drawn faint by every render and at full
        // intensity by every tick between them.
        return buffer.drawnDisabled()
    }

    /// Tells the enclosing `List` this row refuses to be selected.
    ///
    /// The same per-frame collector, and the same side-effect-declaring
    /// asymmetry, `.deleteDisabled()` / `.moveDisabled()` use (see
    /// `_RowEditRestrictionView.report(_:)`): only when actually disabled does
    /// this opt the row out of the render memo, so a row that never uses this
    /// modifier — or uses it with `false` — pays nothing and memoises exactly
    /// as before. A refusal that stayed memo-eligible would be reported once
    /// and then silently forgotten on every frame the cache served instead of
    /// re-rendering.
    private func report(_ context: RenderContext) {
        guard isDisabled, !context.environment.isPickerOption,
            let restrictions = context.environment.listRowEditRestrictions,
            restrictions.takesRefusals(measuring: context.isMeasuring),
            let row = restrictions.currentRowIndex
        else { return }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        restrictions.disableSelection(row: row)
    }
}

// MARK: - Layoutable

@MainActor extension SelectionDisabledModifier: Layoutable {
    /// Measures `content` unchanged: dimming a row's colour does not change
    /// its size, and a measure reports no restriction (`report(_:)` reports
    /// only from a render, and from a measuring one only while the list probes
    /// the row for it, matching `.deleteDisabled()`).
    ///
    /// But for the walk of a list sized to fit its rows, which it tells, before
    /// the content is measured, that the row it measures refuses selection: a
    /// link in such a row is a button, not its label
    /// (``RowEditRestrictions/noteMeasuredSelectionDisabled()``).
    ///
    /// Unlike a link's note, this one does not keep a memo above from keeping
    /// the size: what it decides, the face of a link inside this content, is
    /// decided within the measure a memo would keep, so a size served is one
    /// taken with the note. A link's note decides outside it, whether the walk
    /// measures the row again, which a served size would never say.
    @usableFromInline package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        if isDisabled, !context.environment.isPickerOption,
            let restrictions = context.environment.listRowEditRestrictions
        {
            restrictions.noteMeasuredSelectionDisabled()
        }
        return measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension SelectionDisabledModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    @usableFromInline package func rewrapping<V: View>(_ view: V) -> any View {
        SelectionDisabledModifier<V>(content: view, isDisabled: isDisabled)
    }

    /// Its content's geometry is its own — it dims the cells its content drew, where they are — so a guide
    /// inside it passes unmoved (``SingleContentWrapper/_keepsContentGeometry``).
    @usableFromInline package static var _keepsContentGeometry: Bool { true }

    @usableFromInline package var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    @usableFromInline package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

@MainActor extension SelectionDisabledModifier: SelectionDisabling {
    package var disablesSelection: Bool { isDisabled }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension SelectionDisabledModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension SelectionDisabledModifier: GridRowProviding where Content: GridRowProviding {}
