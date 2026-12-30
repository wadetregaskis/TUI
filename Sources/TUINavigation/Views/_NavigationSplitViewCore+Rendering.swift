//  🖥️ TUI — A Terminal UI framework for Swift
//  _NavigationSplitViewCore+Rendering.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIFoundation

extension _NavigationSplitViewCore {
    /// Resolves the effective visibility from the binding, else from what the
    /// split's own handles last wrote (see ``SplitViewToggleState/visibility``),
    /// else `.all`.
    func resolveVisibility(toggleState: SplitViewToggleState?) -> NavigationSplitViewVisibility {
        let value = columnVisibility?.wrappedValue ?? toggleState?.visibility ?? .all
        // Resolve .automatic to .all
        return value == .automatic ? .all : value
    }

    /// Calculates which columns should be visible based on visibility setting.
    func calculateVisibleColumns(visibility: NavigationSplitViewVisibility) -> [NavigationSplitViewColumn] {
        if isThreeColumn {
            switch visibility {
            case .all, .automatic:
                return [.sidebar, .content, .detail]
            case .doubleColumn:
                return [.content, .detail]
            case .detailOnly:
                return [.detail]
            default:
                return [.sidebar, .content, .detail]
            }
        } else {
            // Two-column layout
            switch visibility {
            case .all, .automatic, .doubleColumn:
                return [.sidebar, .detail]
            case .detailOnly:
                return [.detail]
            default:
                return [.sidebar, .detail]
            }
        }
    }

    /// The persisted per-column width store for a resizable split, having marked
    /// its identity active (so the box and divider handlers survive the run
    /// loop's per-frame StateStorage GC — the columns mark their own child
    /// identities, not the parent's) and applied any width-reset token on a
    /// render pass (a changed `.navigationSplitViewColumnWidthReset(_:)` releases
    /// the user-pinned widths; a measure pass never mutates persisted state).
    func resolvePersistedWidths(context: RenderContext) -> SplitViewWidths {
        let stateStorage = context.requiredStateStorage
        let widths = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: SplitViewStateIndex.widths),
            default: SplitViewWidths()
        ).value
        stateStorage.markActive(context.identity)
        if !context.isMeasuring {
            widths.applyResetToken(context.environment.navigationSplitViewColumnWidthResetToken)
        }
        return widths
    }

    /// Returns the focus section ID for a column.
    ///
    /// Namespaced by this split's identity, like its dividers' sections. Named
    /// by the column alone, two splits in one frame (side by side, or one in
    /// another's detail column) shared each column's section: Down walked from
    /// one split's sidebar into the other's, and Right from the second split's
    /// sidebar landed in the first split's detail column.
    func focusSectionID(
        for column: NavigationSplitViewColumn, context: RenderContext
    ) -> String {
        "nav-split-\(sectionName(of: column))-\(context.identity.path)"
    }

    /// The focus section ID of the divider that follows `column` — see
    /// `wireDivider` for why it is named by the column.
    func dividerSectionID(after column: NavigationSplitViewColumn, context: RenderContext) -> String {
        "nav-split-divider-\(sectionName(of: column))-\(context.identity.path)"
    }

    /// The column's name in the ids of the sections that belong to it.
    func sectionName(of column: NavigationSplitViewColumn) -> String {
        switch column {
        case .sidebar: "sidebar"
        case .content: "content"
        case .detail: "detail"
        default: "unknown"
        }
    }

    /// A column's context: its focus section active in it, the breathing ●
    /// handed to its borders while that section is (never while measuring),
    /// and no enclosing collapsed split's way to a next column, which is not
    /// this split's (``EnvironmentValues/compactColumnAdvance``).
    func columnFocusContext(
        _ columnContext: RenderContext, sectionID: String, focusManager: FocusManager?
    ) -> RenderContext {
        var sectionContext = columnContext
        sectionContext.environment.activeFocusSectionID = sectionID
        sectionContext.environment.focusIndicator = AnimatedColor.activeSection(
            !columnContext.isMeasuring && (focusManager?.isActiveSection(sectionID) ?? false),
            in: columnContext.environment)
        sectionContext.environment.focusIndicatorOriginDepth = columnContext.identity.depth
        if sectionContext.environment.compactColumnAdvance != nil {
            sectionContext.environment.compactColumnAdvance = nil
        }
        return sectionContext
    }

    /// Renders a single column, noting whether it removed the toggle with
    /// `.toolbar(removing:)` (see ``SplitViewToggleState/removedByColumn``).
    func renderColumn(
        _ column: NavigationSplitViewColumn, context: RenderContext, toggleState: SplitViewToggleState?
    ) -> FrameBuffer {
        guard let toggleState, !context.isMeasuring, let preferences = context.environment.preferenceStorage
        else { return renderColumnContent(column, context: context) }
        preferences.push()
        let buffer = renderColumnContent(column, context: context)
        recordToggleRemoval(
            of: column, from: preferences.pop(), toggleState: toggleState, context: context)
        return buffer
    }

    /// Renders a single column's content.
    func renderColumnContent(_ column: NavigationSplitViewColumn, context: RenderContext) -> FrameBuffer {
        // The column is its content's `containerRelativeFrame` container,
        // published under the column's own identity so each column's size is
        // noted in a slot of its own (``columnIdentityContext(of:column:in:)``).
        func columnContext<V: View>(_ view: V) -> RenderContext {
            columnIdentityContext(of: view, column: column, in: context).publishingContainerSize(
                CellSize(width: max(0, context.availableWidth), height: max(0, context.availableHeight)))
        }
        switch column {
        case .sidebar:
            return TUIView.renderToBuffer(sidebar, context: columnContext(sidebar))
        case .content:
            return TUIView.renderToBuffer(content, context: columnContext(content))
        case .detail:
            return TUIView.renderToBuffer(detail, context: columnContext(detail))
        default:
            return FrameBuffer()
        }
    }

    /// The context `column`'s view, `view`, renders and measures in: under a
    /// step named for the column, then its view's type.
    ///
    /// By type alone, two columns of one type — a sidebar `List` and a content
    /// `List` of the same rows, each with a `.navigationTitle` — were one
    /// identity, so they shared their `@State` and one list's handler, its
    /// cursor and selection binding swapped between them on every pass (found
    /// by NavigationSplitViewCollapseTests' three columns, once a list's cursor
    /// followed the selection it is bound to). The step is a branch, as an
    /// `if`'s arm is, not a sibling index: a column is still its split's single
    /// child for the active section's ● (`focusIndicatorOriginDepth`, which a
    /// sibling step between the split and the column's border loses). The same
    /// in the regular layout and the collapsed one, so a column keeps its
    /// state across a change of size class.
    func columnIdentityContext<V: View>(
        of view: V, column: NavigationSplitViewColumn, in context: RenderContext
    ) -> RenderContext {
        context.withBranchIdentity(sectionName(of: column)).withChildIdentity(type: type(of: view))
    }

    /// Combines column buffers horizontally, inserting a one-column divider
    /// between each pair. The divider carries the resize handle and (when
    /// resizable) a full-height drag hit-test region.
    func combineColumns(
        buffers: [FrameBuffer],
        columnWidths: [Int],
        columnFallthroughHandlers: [HitTestRegion.HandlerID?],
        dividerInfos: [DividerRenderInfo],
        resizable: Bool,
        palette: any Palette,
        cycle: SelectionEmphasisCycle,
        availableHeight: Int
    ) -> FrameBuffer {
        guard !buffers.isEmpty else { return FrameBuffer() }

        // Normalize all buffers to the same height
        let maxHeight = max(availableHeight, buffers.map(\.height).max() ?? 1)

        var result = FrameBuffer()

        // The ◀ toggle's row, so a still click there can be told from one on a dot.
        for info in dividerInfos where info.togglesColumn {
            info.handler?.arrowRow = maxHeight / 2
        }

        for (index, buffer) in buffers.enumerated() {
            // Pad buffer to full height and width
            let targetWidth = index < columnWidths.count ? columnWidths[index] : buffer.width
            var paddedBuffer = padToSize(buffer, width: targetWidth, height: maxHeight)
            if index < columnFallthroughHandlers.count, let handlerID = columnFallthroughHandlers[index] {
                paddedBuffer.hitTestRegions.insert(
                    HitTestRegion(
                        offsetX: 0, offsetY: 0, width: max(0, targetWidth), height: maxHeight,
                        handlerID: handlerID),
                    at: 0)
            }

            if index == 0 {
                result = paddedBuffer
            } else {
                // The divider for the gap before this column.
                let info = index - 1 < dividerInfos.count
                    ? dividerInfos[index - 1]
                    : DividerRenderInfo(isActive: false, isHovered: false, mouseHandlerID: nil)
                let dividerBuffer = buildDividerColumn(
                    info: info, height: maxHeight, resizable: resizable,
                    palette: palette, cycle: cycle)
                result.appendHorizontally(dividerBuffer, spacing: 0)
                result.appendHorizontally(paddedBuffer, spacing: 0)
            }
        }

        return result
    }

    /// Per-gap divider state passed from `renderToBuffer` to `combineColumns`.
    struct DividerRenderInfo {
        /// Whether this divider's focus section is active (focused or being
        /// dragged) — its background pulses.
        let isActive: Bool
        /// Whether the cursor is over the divider — its grip dots pulse.
        let isHovered: Bool
        /// The mouse handler claiming drags on the divider, or `nil` when the
        /// split isn't resizable (or while measuring).
        let mouseHandlerID: HitTestRegion.HandlerID?
        /// Whether the divider is interactive at all — `false` under
        /// `.disabled()` or `.hidden()`, where the grip would advertise a
        /// handle that does nothing. A measuring pass stays `true`: the grip
        /// changes glyphs, never geometry, so measure parity holds either way.
        var isInteractive = true
        /// The divider's focus identity, stamped onto its hit region so an
        /// enclosing ScrollView can scroll a focused divider into view.
        var focusID: String?
        /// Whether this is the leftmost divider, whose centre row is the ◀ that
        /// hides the column to its left. Glyphs only, so a measuring pass sets
        /// it too.
        var togglesColumn = false
        /// The divider's handler, when it is wired.
        var handler: _SplitDividerHandler?
    }

    /// Sets up the divider that follows `column`: registers its focus
    /// section + handler (so Tab reaches it and the arrow keys resize it), and
    /// registers the mouse handler that drags it. Returns the info
    /// `combineColumns` needs to draw and hit-test it. A no-op (returns an
    /// inert divider) while measuring, and when the split isn't resizable
    /// unless this is the leftmost divider, which keeps its ◀ toggle.
    ///
    /// `currentWidth` is the width `column` is rendering at THIS frame,
    /// and is what every resize steps from (see
    /// ``_SplitDividerHandler/currentWidth``).
    @MainActor
    func wireDivider(
        column: NavigationSplitViewColumn,
        togglesColumn: Bool,
        toggleState: SplitViewToggleState?,
        resizable: Bool,
        widths: SplitViewWidths?,
        currentWidth: Int,
        context: RenderContext,
        focusManager: FocusManager?
    ) -> DividerRenderInfo {
        guard resizable || togglesColumn, !context.isMeasuring, let focusManager,
            let stateStorage = context.stateStorage, let toggleState,
            let handlerSlot = SplitViewStateIndex.divider(after: column)
        else {
            return DividerRenderInfo(
                isActive: false, isHovered: false, mouseHandlerID: nil, togglesColumn: togglesColumn)
        }

        // Namespaced by this split's identity, like every other per-instance
        // section (`modal-`, `alert-`, `contextmenu-`). Keyed on the index
        // alone, TWO resizable splits in one frame — a nested split in a detail
        // column, or two side by side — registered their dividers into ONE
        // shared section, so focusing either divider made both look focused and
        // the section's cycling walked another split's handle.
        //
        // Named by the column on its left, not by its position among the gaps.
        // Named by position, the content column's divider was the second gap in
        // `.all` and the first in `.doubleColumn`, so hiding the sidebar while
        // that divider held the focus removed its section, and the focus fell
        // back to the first section on the page.
        let sectionID = dividerSectionID(after: column, context: context)

        // The same gates every interactive view honours, which this direct
        // wiring bypassed: a `.disabled()` split's divider stayed a Tab stop
        // and stayed draggable, and a `.hidden()` one kept a Tab stop with no
        // picture for it to land on. Disabled views must not register with
        // the focus system; a suppressed subtree registers nothing at all.
        let isDisabled = !context.environment.isEnabled
        let isInteractive = !isDisabled && !context.environment.isFocusSuppressed
        guard isInteractive else {
            return DividerRenderInfo(
                isActive: false, isHovered: false, mouseHandlerID: nil, isInteractive: false,
                togglesColumn: togglesColumn)
        }
        focusManager.registerSection(id: sectionID, inside: context.environment.activeFocusSectionID)

        // Persist one handler per column so its drag anchor survives renders
        // (see `SplitViewStateIndex`).
        let handler = stateStorage.storage(
            for: StateStorage.StateKey(
                identity: context.identity, propertyIndex: handlerSlot),
            default: _SplitDividerHandler(
                focusID: sectionID,
                column: column,
                widths: widths,
                minimumColumnWidth: minimumColumnWidth
            )
        ).value
        handler.canBeFocused = true
        handler.widths = widths
        handler.currentWidth = currentWidth
        // Only the leftmost divider hides a column; Return on the others falls
        // through, as it did before the toggle.
        handler.hide = togglesColumn ? hideAction(toggleState: toggleState) : nil
        if togglesColumn {
            FocusRegistration.publishActivationLabel(
                handleHint(hides: true, sidebar: column == .sidebar, context: context, toggleState: toggleState),
                context: context, isFocused: focusManager.isFocused(id: sectionID))
        }
        // Route through `FocusRegistration` in the divider's own section so
        // help text, EffectJournal replay, and future registration hooks apply
        // here automatically without claiming column focus offers.
        FocusRegistration.registerInOwnSection(context: context, handler: handler, sectionID: sectionID)

        // Drawing only — see `RenderContext.indicatesFocus(_:)`. `isActive`
        // breathes the divider's background and nothing else reads it: the drag
        // and the keys go through the handler.
        let isActive = context.indicatesFocus(focusManager.isActiveSection(sectionID))

        var mouseHandlerID: HitTestRegion.HandlerID?
        if let mouseDispatcher = context.environment.mouseEventDispatcher {
            // Enable motion reporting so the dispatcher can synthesise the
            // hover enter/exit transitions that pulse the grip dots.
            mouseDispatcher.requestFeature(.motion, in: context)
            let captureWidths = widths
            let captureHandler = handler
            let captureFocus = focusManager
            // Hover transitions first (the registration's): these arrive with a
            // non-`.left` button, so they'd be dropped by the button guard below.
            let noteHover: (Bool) -> Void = { captureHandler.isHovered = $0 }
            mouseHandlerID = mouseDispatcher.register(in: context, hover: noteHover) { event in
                guard event.button == .left else { return false }
                switch event.phase {
                case .pressed:
                    // Anchor: the column's width when the drag began (see
                    // `_SplitDividerHandler.resizeBaseWidth` — under size-to-fit
                    // there is no stored width to read yet). Also focus the
                    // divider so a drag and the keyboard agree on which handle
                    // is active.
                    captureHandler.dragStartWidth = captureHandler.resizeBaseWidth
                    captureHandler.dragMoved = false
                    captureHandler.pressRow = event.y
                    captureFocus.activateSection(id: sectionID)
                    return true
                case .dragged, .released:
                    // `event.x` is localised to the divider's press position,
                    // so it is exactly the signed cell delta to apply. A press
                    // and release that never left the press column writes
                    // nothing at all: a bare click on the handle must leave the
                    // column exactly as it was, and must not pin a size-to-fit
                    // column (which would stop it tracking its content). The
                    // flag is sticky, so a drag that wanders away and returns
                    // still writes — restoring the start width — rather than
                    // stranding the column where it last moved.
                    captureHandler.dragMoved = captureHandler.dragMoved || event.x != 0
                    let changed = captureHandler.dragMoved && captureHandler.dragStartWidth.flatMap {
                        captureWidths?.setIfChanged($0 + event.x, for: column)
                    } == true
                    if event.phase == .dragged { mouseDispatcher.suppressFrameForCurrentDrag(unless: changed) }
                    if event.phase == .released {
                        // A still click on ◀ hides the column: pressed and
                        // released on the arrow's own cell with no movement in
                        // between. Anything else was a resize, or nothing.
                        if !captureHandler.dragMoved, let hide = captureHandler.hide,
                            let arrow = captureHandler.arrowRow,
                            captureHandler.pressRow == arrow, event.y == arrow
                        {
                            hide()
                        }
                        captureHandler.dragStartWidth = nil
                        captureHandler.dragMoved = false
                        captureHandler.pressRow = nil
                    }
                    return true
                default:
                    return false
                }
            }
            // A column's resize arrow, where TUI's controls set their own
            // shapes.
            if let mouseHandlerID {
                mouseDispatcher.fileControlPointerShape(.columnResize, for: mouseHandlerID, in: context)
            }
        }

        return DividerRenderInfo(
            isActive: isActive, isHovered: handler.isHovered, mouseHandlerID: mouseHandlerID,
            focusID: handler.focusID, togglesColumn: togglesColumn, handler: handler)
    }

    /// Builds the one-column divider buffer for a gap.
    ///
    /// A resizable divider is a subtle grab handle — three `◦` dots stacked at
    /// its vertical centre — over an otherwise blank column, so it doesn't
    /// double up against the light `│` borders of the columns either side. Two
    /// independent cues animate it:
    ///
    /// - **Focused or dragging** (`isActive`): the whole divider *background*
    ///   pulses, a clear "this is the handle you're moving" signal.
    /// - **Hovered** (`isHovered`): just the grip dots pulse — a quiet hint
    ///   that's not distracting when the cursor merely passes over.
    ///
    /// `cycle` animates only when some divider is active or hovered (see
    /// `renderToBuffer`), so an untouched split animates nothing. A
    /// non-resizable divider is a plain space column (the historical separator);
    /// its drag hit-test region spans the full height, so a drag works anywhere
    /// along it, not just on the dots.
    fileprivate func buildDividerColumn(
        info: DividerRenderInfo,
        height: Int,
        resizable: Bool,
        palette: any Palette,
        cycle: SelectionEmphasisCycle
    ) -> FrameBuffer {
        let h = max(0, height)
        // A split that cannot resize keeps only the leftmost divider's ◀.
        guard resizable || info.togglesColumn, info.isInteractive, h > 0 else {
            return FrameBuffer(lines: Array(repeating: " ", count: h))
        }

        // Three grip dots centred vertically (fewer if the divider is short).
        let center = h / 2
        // Two rows have room for two dots, but not for one either side of the ◀.
        let gripRows = info.togglesColumn && h < 3
            ? [] : Set([center - 1, center, center + 1].filter { $0 >= 0 && $0 < h })
        return buildHandleColumn(info: info, height: h, palette: palette, cycle: cycle) { row in
            // The leftmost divider's middle dot is its ◀ toggle.
            if info.togglesColumn, row == center { return TerminalSymbols.leftArrow }
            return resizable && gripRows.contains(row) ? "◦" : nil
        }
    }

    /// Draws a one-cell handle column `height` rows tall: `glyph(row)` on the
    /// rows that have one, a blank cell on the rest, animated as
    /// ``buildDividerColumn(info:height:resizable:palette:cycle:)`` describes —
    /// the glyphs pulse while `info.isHovered`, the whole column's background
    /// while `info.isActive` — with `info.mouseHandlerID`'s hit region over
    /// the full height.
    func buildHandleColumn(
        info: DividerRenderInfo,
        height h: Int,
        palette: any Palette,
        cycle: SelectionEmphasisCycle,
        glyph: (Int) -> String?
    ) -> FrameBuffer {
        // Both ends of the hovered dot's breath come from `breathEnds`, so both spend
        // a faded accent. A dim end composited over the page beside a bright end
        // that kept the accent's alpha breathed between two alphas — §29's pair.
        let dot = palette.accent.breathEnds(
            dimmedTo: ViewConstants.focusBorderDim, over: palette.background)
        let pulse = palette.accentFillPulse()
        // What an ACTIVE divider fills with: that breath, or — where the accent or the page
        // has no RGB, so there is nothing between them to fill with (`Documentation/Colour and styling/Opacity
        // as composition.md` §75) — reverse video over the palette's own pair (§90).
        let highlight = palette.emphasisFill()
        // A breath with reverse video in it — at 16 colours where the palette's picks
        // run out, and without colour, by weight — as a list's cursor row draws it.
        let reversing =
            info.isActive
            ? RowBackground.reversingEnds(of: palette.highlightedRowFill(appearsActive: true, reversing: true)) : nil

        /// One divider cell as it looks at a given point in the pulse, with the
        /// claim its colours owe.
        ///
        /// A single closure rather than a colour computed up front, because a
        /// divider can pulse two things at once — the grip dots while hovered,
        /// the background while focused or dragging — and the runs below have
        /// to reproduce exactly what was drawn here, not an approximation of it.
        func cell(row: Int, at emphasis: SelectionEmphasis) -> ClaimingRow {
            let mark = glyph(row)
            var fill: Color?
            if info.isActive, let reversing {
                switch emphasis.showsBrightEnd ? reversing.bright : reversing.dim {
                case .reversed(let ink, let field, let bold):
                    var reversed = ClaimingRow()
                    reversed.append(
                        mark ?? " ", cells: 1, ink: ink.opaqueSpelling, field: field.opaqueSpelling, bold: bold,
                        inverted: true)
                    return reversed
                case .fill(let colour):
                    fill = colour
                }
            }
            // An active divider whose fill cannot be measured reverses the palette's pair
            // instead, cell by cell. A reversed cell has only two colours, so the dot comes
            // through in the page's colour on a bar of the foreground's — which is what
            // reversing a column means, and it still reads as a handle. Both sides are
            // stated opaque, so the cell claims nothing (§90).
            if info.isActive, case .reversed(let ink, let field) = highlight {
                var reversed = ClaimingRow()
                reversed.append(
                    mark ?? " ", cells: 1, ink: ink.opaqueSpelling, field: field.opaqueSpelling,
                    inverted: true)
                return reversed
            }
            // Grip foreground: a quiet dot, pulsing toward the accent while
            // hovered.
            let dotColor = info.isHovered
                ? emphasis.color(dim: dot.dim, bright: dot.bright)
                : palette.foregroundTertiary
            // Background: pulses across the whole divider while focused /
            // dragging (same min/max the List focus-pulse uses).
            let background: Color? = info.isActive
                ? fill ?? emphasis.color(dim: pulse.dim, bright: pulse.bright)
                : nil
            // Each cell is a self-contained styled string — it ends with a
            // reset — so the pulsing background stays scoped to the divider's
            // single column. `withPersistentBackground` deliberately does NOT
            // emit a trailing reset (it is built for full-width row fills), so
            // using it here let the background bleed into the next column to the
            // end of the line. Through `ClaimingRow`, so the bytes state the
            // opaque spelling and the alpha travels as the claim.
            var drawn = ClaimingRow()
            drawn.append(mark ?? " ", cells: 1, ink: mark == nil ? nil : dotColor, field: background)
            return drawn
        }

        let now = cycle.frames[cycle.step % cycle.frames.count]
        let cells = (0..<h).map { cell(row: $0, at: now) }

        var buffer = FrameBuffer(lines: cells.map(\.text))
        // The drawn frame's claims are every frame's: the only colours that move are
        // the dot's breath and the background's, both spent at both ends, and a
        // resting dot is one colour in every frame (§63).
        buffer.opacityRegions = cells.enumerated().flatMap { row, cell in
            cell.claims.map { $0.shifted(byX: 0, y: row) }
        }
        // One run per row: a run covers one row, and the divider is one column
        // wide. Rows that look the same at every point in the cycle — the plain
        // spaces of a merely-hovered divider — produce a still run, which the
        // loop drops.
        buffer.animatedCells = (0..<h).compactMap { row in
            cycle.run(offsetX: 0, offsetY: row) { cell(row: row, at: $0).text }
        }.filter(\.isAnimating)
        if let id = info.mouseHandlerID {
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: 0, offsetY: 0, width: 1, height: h, handlerID: id,
                    focusID: info.focusID
                )
            )
        }
        return buffer
    }

    /// Pads a buffer to the specified width and height.
    ///
    /// The padding doesn't shift the buffer's contents — characters
    /// stay at the same (x, y) coordinates — so the buffer's overlay
    /// layers and hit-test regions carry across unchanged. Building
    /// the result via `replacingLines` preserves both; the previous
    /// `FrameBuffer(lines: lines, width: width)` constructor dropped
    /// them, which broke per-column click-to-focus on NavigationSplitView.
    fileprivate func padToSize(_ buffer: FrameBuffer, width: Int, height: Int) -> FrameBuffer {
        // A size past any screen is held, not padded to: a column width of
        // `Int.max / 4` once asked this for 2.3e18 spaces a line (NAV-1).
        let width = min(max(0, width), Int.statedLengthLimit)
        let height = min(max(0, height), Int.statedLengthLimit)
        // Each line padded to the target width, and its width kept: the
        // buffer's own where it knows it (uniform, or `lineWidths`), measured
        // only where it does not — and the result handed over with every
        // width known, rather than measured again by `replacingLines`. Every
        // column of a split view came through here every frame, and measuring
        // each line twice was 6% and more of a frame of one (Stress
        // `kitchensink`, 2026-10-17).
        var lines: [String] = []
        var widths: [Int] = []
        lines.reserveCapacity(max(height, buffer.lines.count))
        widths.reserveCapacity(max(height, buffer.lines.count))
        for (row, line) in buffer.lines.enumerated() {
            let lineWidth =
                buffer.linesAreUniformWidth ? buffer.width : buffer.lineWidths?[row] ?? line.strippedLength
            if lineWidth < width {
                lines.append(line + Substring.spaces(width - lineWidth))
                widths.append(width)
            } else {
                lines.append(line)
                widths.append(lineWidth)
            }
        }

        // Pad to target height
        let emptyLine = String.spaces(width)
        while lines.count < height {
            lines.append(emptyLine)
            widths.append(width)
        }

        let resultWidth = widths.max() ?? 0
        return buffer.replacingLines(
            lines, width: resultWidth, uniformWidth: widths.allSatisfy { $0 == resultWidth }, lineWidths: widths)
    }
}
