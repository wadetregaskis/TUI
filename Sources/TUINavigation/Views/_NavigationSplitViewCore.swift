//  🖥️ TUI — A Terminal UI framework for Swift
//  _NavigationSplitViewCore.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Internal Core

/// Internal view that handles the actual rendering of NavigationSplitView.
///
/// Internal rather than `private` (the usual spelling for a `_*Core`) because
/// half of it lives in `NavigationSplitViewWidths.swift`, and a file-private
/// type cannot be extended from another file — the same reason
/// ``_ContainerViewCore`` is internal.
struct _NavigationSplitViewCore<Sidebar: View, Content: View, Detail: View>: View, Renderable, Layoutable {
    let sidebar: Sidebar
    let content: Content
    let detail: Detail
    let isThreeColumn: Bool
    let columnVisibility: Binding<NavigationSplitViewVisibility>?
    let preferredCompactColumn: Binding<NavigationSplitViewColumn>?

    /// The minimum width for any column in characters.
    let minimumColumnWidth = 10

    /// The separator between columns (single space for TUI).
    /// TUI-specific: We use a space instead of a line to avoid double borders
    /// when columns contain bordered components like List.
    private let separator = " "

    var body: Never {
        fatalError("_NavigationSplitViewCore renders via Renderable")
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // One column's width is all it needs: with less room than its columns
        // side by side, it collapses into a stack and shows one.
        let minWidth = minimumColumnWidth
        // Offered a height, one line and flexible: it takes what it is given.
        // Offered none (scroll content, `.fixedSize`), its tallest visible
        // column's height, still flexible, as `HSplitView` answers.
        // At the width proposed: a row proposes one and leaves the context at
        // the whole row's, where the columns were laid out, and whether the
        // split collapses was decided, at a width it is not drawn at.
        var grounded = context
        grounded.availableWidth = proposal.width ?? context.availableWidth
        let height = proposal.height == nil ? naturalHeight(context: grounded) : 1
        return ViewSize(width: minWidth, height: height, isWidthFlexible: true, isHeightFlexible: true)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if isCollapsed(context) {
            return renderCollapsed(context: context)
        }
        let style = context.environment.navigationSplitViewStyle
        let toggleState = beginToggleRender(context: context)
        let visibility = resolveVisibility(toggleState: toggleState)

        // Calculate visible columns based on visibility
        let visibleColumns = calculateVisibleColumns(visibility: visibility)
        guard !visibleColumns.isEmpty else {
            return FrameBuffer()
        }
        let focusManager = context.environment.focusManager
        declareFocusRegistrations(context: context, focusManager: focusManager)

        // A hidden leading column leaves a ▶ edge column at the left, registered
        // before the columns; they share what is left of the width.
        let (edge, columnsContext) = layOutEdge(
            visibleColumns: visibleColumns, context: context,
            focusManager: focusManager, toggleState: toggleState)
        let columnBase = publishingSidebarToggle(visibleColumns: visibleColumns, context: context, toggleState: toggleState)

        // Resizable columns (the default) persist a user-chosen width per
        // non-trailing column and expose a draggable / focusable divider. This
        // works under a size-to-fit style too: the columns track their content
        // until the user drags/keys one, which pins it (``isUserSet``) so it
        // holds that width while the rest keep fitting —
        // `.navigationSplitViewColumnWidthReset(_:)` releases the pins.
        let resizable =
            context.environment.navigationSplitViewResizable
            && context.stateStorage != nil
        let widths = resizable ? resolvePersistedWidths(context: context) : nil

        // Calculate column widths — content-fit-from-left, or proportional,
        // honouring what each column asked for (NavigationSplitViewWidths.swift).
        // `self.` because the local shadows the method's own name.
        let columnWidths = self.columnWidths(
            visibleColumns: visibleColumns,
            style: style,
            context: columnsContext,
            widths: widths,
            writeBack: resizable && !context.isMeasuring
        )

        // Render each visible column
        var buffers: [FrameBuffer] = []
        var columnFallthroughHandlers: [HitTestRegion.HandlerID?] = []
        // One entry per gap between columns; drives the divider's look and its
        // drag hit-test region (see `combineColumns`).
        var dividerInfos: [DividerRenderInfo] = []

        for (index, column) in visibleColumns.enumerated() {
            let columnWidth = columnWidths[index]
            let columnContext = columnBase.withAvailableSize(width: columnWidth, height: context.availableHeight)

            // Register focus section for this column (skip during measurement)
            let sectionID = focusSectionID(for: column, context: context)
            if !columnContext.isMeasuring {
                focusManager?.registerSection(id: sectionID, inside: columnContext.environment.activeFocusSectionID)
            }

            let sectionContext = columnFocusContext(columnContext, sectionID: sectionID, focusManager: focusManager)
            let buffer = renderColumn(column, context: sectionContext, toggleState: toggleState)

            // Click anywhere on a padded column slot activates that column's focus
            // section. Registered into `paddedBuffer` at index 0 in `combineColumns`
            // so any child controls' own hit-test regions still take precedence; this
            // is the fall-through behaviour for clicking on the column's empty
            // padded space, separators, or non-interactive content.
            var fallthroughHandlerID: HitTestRegion.HandlerID?
            if !columnContext.isMeasuring, columnContext.environment.isEnabled,
                !columnContext.environment.isFocusSuppressed,
                let mouseDispatcher = columnContext.environment.mouseEventDispatcher
            {
                let (captureManager, captureSectionID) = (focusManager, sectionID)
                let columnHandlerID = mouseDispatcher.register(in: context) { event in
                    guard event.button == .left else { return false }
                    switch event.phase {
                    case .pressed: return true
                    case .released:
                        captureManager?.activateSection(id: captureSectionID)
                        return true
                    default: return false
                    }
                }
                // A click on the column is all it acts on, at the release:
                // its press is held until it shows whether it is one
                // (`PressRole`).
                mouseDispatcher.filePressRole(.background, for: columnHandlerID, in: context)
                fallthroughHandlerID = columnHandlerID
            }
            buffers.append(buffer)
            columnFallthroughHandlers.append(fallthroughHandlerID)

            // Wire the divider that follows this column (all but the last).
            // Registering its focus section here — right after this column's
            // section and before the next column's — interleaves it into the
            // Tab order (col0, divider0, col1, divider1, …) so Tab reaches the
            // handle, where the arrow keys resize it.
            if index < visibleColumns.count - 1 {
                dividerInfos.append(
                    wireDivider(
                        column: column,
                        togglesColumn: index == 0 && showsToggle(context: context, toggleState: toggleState),
                        toggleState: toggleState,
                        resizable: resizable,
                        widths: widths,
                        currentWidth: columnWidth,
                        context: context,
                        focusManager: focusManager
                    )
                )
            }
        }

        // The columns are one row, for the arrow keys: Left and Right move between
        // them. The dividers are not members — Tab and the mouse reach those.
        if !context.isMeasuring {
            focusManager?.registerSectionGroup(
                visibleColumns.map { focusSectionID(for: $0, context: context) },
                dividers: dividerInfos.map(\.focusID))
            // Every section this split owns is registered now, so a handle
            // pressed last frame can hand the keyboard to the one that undoes
            // it, a column hidden with the keyboard in it can hand the keyboard
            // to the leftmost visible column, and a split holding the keyboard
            // claims the sidebar chords.
            endToggleRender(
                toggleState: toggleState, visibleColumns: visibleColumns,
                context: context, focusManager: focusManager)
        }

        // Ask for the cycle ONLY when a divider is focused/dragged or hovered,
        // so the demand-driven loop keeps the pulse animating just for those
        // cases (a static split with no active/hovered divider stays idle) —
        // and as a CYCLE rather than a live phase, so the divider's cells are
        // left as runs for the loop to advance instead of the whole split
        // re-rendering on every tick.
        let anyDividerPulsing = (dividerInfos + [edge?.info].compactMap { $0 })
            .contains { $0.isActive || $0.isHovered }
        let cycle = context.environment.selectionEmphasis.cycle(anyDividerPulsing)

        // Combine buffers horizontally, inserting the (possibly resizable)
        // dividers between them.
        let columns = combineColumns(
            buffers: buffers,
            columnWidths: columnWidths,
            columnFallthroughHandlers: columnFallthroughHandlers,
            dividerInfos: dividerInfos,
            resizable: resizable,
            palette: context.environment.palette,
            cycle: cycle,
            availableHeight: context.availableHeight
        )
        guard let edge else { return columns }
        return prependEdgeColumn(
            edge, to: columns, palette: context.environment.palette, cycle: cycle)
    }
}

// MARK: - Private Helpers

/// ``_NavigationSplitViewCore``'s `StateStorage` slots at its own identity. Its
/// columns render at child identities (`withChildIdentity`), so no caller
/// content shares these and they keep the leaf range `0...`. At file scope
/// because a generic type cannot hold static stored properties, and internal
/// because the sidebar toggle's half lives in NavigationSplitViewToggle.swift.
///
/// The divider handlers are stored per COLUMN, like the widths they write.
/// Stored by the divider's position on screen, the first divider kept the
/// handler it was built with in `.all`, which resizes the sidebar, and went on
/// resizing the hidden sidebar under `.doubleColumn`.
enum SplitViewStateIndex {
    /// The shared ``SplitViewWidths``.
    static let widths = 0
    /// The handler of the divider after the sidebar.
    static let sidebarDivider = 1
    /// The handler of the divider after the content column.
    static let contentDivider = 2
    /// The sidebar toggle's ``SplitViewToggleState``.
    static let toggle = 3
    /// The handler of the ▶ edge column shown while a leading column is hidden.
    static let edge = 4
    /// The collapsed stack's ``SplitViewCollapseState``.
    static let collapse = 5

    /// The slot of the divider that follows `column`, or `nil` for the detail
    /// column, which is always trailing and has no divider after it.
    static func divider(after column: NavigationSplitViewColumn) -> Int? {
        switch column {
        case .sidebar: sidebarDivider
        case .content: contentDivider
        default: nil
        }
    }
}

// MARK: - Render-cache declarations

extension _NavigationSplitViewCore {
    /// Declares, once per render, everything this split registers into the
    /// focus manager: every column's focus section, the dividers' and the edge's
    /// focus registrations, and the hand-over of the keyboard at the end of the
    /// render. The manager is emptied before every walk, so a value memo must
    /// never serve a split that made them, and none of them can be replayed.
    ///
    /// The sidebar chords used to be the split's only declaration. They are
    /// skipped under `.disabled()` or with no shortcut registry, and they are
    /// replayable now, so they cannot stand in for these. Today a split's buffer
    /// always carries hit-test regions and is never stored anyway; this is what
    /// keeps a split correct once that stops being true.
    func declareFocusRegistrations(context: RenderContext, focusManager: FocusManager?) {
        guard !context.isMeasuring, focusManager != nil else { return }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
    }
}
