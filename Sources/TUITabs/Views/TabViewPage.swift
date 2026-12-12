//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewPage.swift
//
//  A tab view in the `.page` style: its pages one at a time with no strip,
//  the row of dots beneath them that marks the page on screen, and the ← and
//  → that turn the page from inside it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUILists

/// What a paging tab view's page needs to turn from inside, and to register
/// the tab view as a stop: its handler, the focus id it answers to, and
/// whether it is disabled.
struct PageTurns {
    let handler: TabStripHandler
    let focusID: String
    let isDisabled: Bool
}

extension _TabViewCore {
    /// Draws the page on screen, `page`, in `contentContext`, and registers
    /// the tab view's handler once it has (`context` is the tab view's own),
    /// answering whether the tab view is a stop of its own this frame.
    ///
    /// The page hears ← and → through the move-command route, as an
    /// `onMoveCommand` written round it would: once the focused control
    /// inside the page has let the arrow go, before the focus moves with it
    /// (`TabStripHandler.turnPage`). A text field or a slider keeps its
    /// arrows; a button lets them go, and the page turns. Not while the tab
    /// view is disabled, which the route itself sees to, nor with one page,
    /// where there is nothing to turn to and the arrow moves the focus as
    /// ever.
    ///
    /// The tab view is a stop of its own where its dots are shown, as ever,
    /// and also where they are hidden and the page holds nothing that takes
    /// the focus: otherwise a keyboard that turned onto such a page could
    /// never come back to turn it again. That stop does not take the focus by
    /// itself while anything else can, so the hidden dots stay hidden until
    /// the person comes to it. It registers after the page, so a
    /// focus the turn took off the page lands where the page's controls
    /// stood: on the new page's first, or on the tab view where the new page
    /// has none.
    func renderPage(
        _ page: some View, turns: PageTurns?, context: RenderContext, contentContext: RenderContext
    ) -> (page: FrameBuffer, isStop: Bool) {
        // The owner's ruling PAGE-NEVER (c), 2026-12-08: under `.never` the dots
        // stay hidden and the arrows turn the page from inside it, as a
        // horizontal scroll view passes on what it does not use. The stop for a
        // page with nothing to focus is this lane's choice.
        guard let turns, !context.isMeasuring else {
            return (TUIView.renderToBuffer(page, context: contentContext), false)
        }
        let manager = context.environment.focusManager
        let mark = manager?.focusableRegistrationCount
        let turnsPages = tabs.count > 1
        let buffer =
            turnsPages
            ? TUIView.renderToBuffer(
                FocusPathModifier(content: page, stage: .command) { _ in turns.handler.turnPage },
                context: contentContext)
            : TUIView.renderToBuffer(page, context: contentContext)
        let pageTakesFocus = manager.map { $0.focusableRegistrationCount != mark } ?? false
        // Where the dots are hidden and the page takes the focus, the tab view
        // is not registered at all, rather than registered unable to take
        // it: a tab view that had the focus as it turned onto such a page
        // then gives it up as a control that has left, to what stands in its
        // place, the page's first control. Registered, it would walk from
        // where it stands, to the next control after it.
        let indexShown = pageIndexHeight(context) > 0
        guard indexShown || (turnsPages && !pageTakesFocus) else { return (buffer, false) }
        turns.handler.rows = []
        turns.handler.centers = [:]
        turns.handler.canBeFocused = !turns.isDisabled
        // A hidden index stays hidden until a key or a click brings the focus
        // to the tab view, unless nothing else could take it.
        turns.handler.declinesAutomaticFocus = !indexShown
        FocusRegistration.register(context: context, handler: turns.handler, focusID: turns.focusID)
        return (buffer, true)
    }

    /// Where the dots are hidden and the tab view itself has the focus as a
    /// stop of its own (its page holds nothing that takes it), its dots are drawn over the page's
    /// bottom row, centred, as the mark of the focus: a hidden index keeps
    /// the page's rows all its own, and the focus still shows.
    func overlayFocusedPageIndex(
        on buffer: inout FrameBuffer, selectedIndex: Int, width: Int, palette: any Palette, context: RenderContext
    ) {
        guard buffer.height > 0 else { return }
        // The panel's width, not the space offered: the tab view measured to
        // it (``pageIndexWidth(_:)``), and dots past it would draw over what
        // stands beside.
        let chipWidth = min(width, pageIndexChipWidth)
        let chip = pageIndexRow(
            selectedIndex: selectedIndex, isFocused: true, width: chipWidth, palette: palette,
            context: context)
        buffer.composite(with: chip, at: (x: max(0, (width - chip.width) / 2), y: buffer.height - 1))
    }

    /// The cells the panel keeps across for the dots, where they may be drawn:
    /// beneath the pages where they are shown, and over the page's bottom row
    /// where they are hidden and the tab view can take the focus as a stop of
    /// its own (``overlayFocusedPageIndex(on:selectedIndex:width:palette:context:)``).
    /// Kept whether or not the focus is there, so the tab view's width never
    /// changes as it comes and goes.
    func pageIndexWidth(_ context: RenderContext) -> Int {
        guard let style = pageStyle(context), style.showsIndex(pages: tabs.count) || tabs.count > 1 else { return 0 }
        return min(max(0, context.availableWidth), pageIndexChipWidth)
    }

    /// The cells the row of dots takes between its ends, the caps included:
    /// ` ● ○ ○ ` between the caps, a dot a page, a space between, and one
    /// each side, as a chip's label has.
    var pageIndexChipWidth: Int { 2 * tabs.count + 3 }

    /// The paging style this core is drawn in, or `nil` for any other.
    func pageStyle(_ context: RenderContext) -> PageTabViewStyle? {
        guard context.environment.tabStripLook == .page else { return nil }
        return context.environment.tabViewStyle as? PageTabViewStyle
    }

    /// The rows below the pages: the row of dots, where the style shows it.
    func pageIndexHeight(_ context: RenderContext) -> Int {
        pageStyle(context)?.showsIndex(pages: tabs.count) == true ? 1 : 0
    }

    /// The row of dots beneath the pages, `width` across: a dot for each page,
    /// the page on screen's filled, centred, on a chip of the tab view's
    /// surface where the index view style draws its background. While the
    /// tab view has the focus the filled dot breathes, as the active chip of a
    /// strip does.
    ///
    /// The chip keeps its cells, caps and all, whether its background is drawn
    /// or not, so the row never moves as the focus comes and goes.
    func pageIndexRow(
        selectedIndex: Int, isFocused: Bool, width: Int, palette: any Palette, context: RenderContext
    ) -> FrameBuffer {
        guard width > 0, !tabs.isEmpty else { return FrameBuffer() }
        let filled = context.environment.pageIndexViewStyle.drawsBackground(isFocused: isFocused)
        let surface = context.environment.liftedSurface
        let ground = filled ? surface : context.environment.enclosingSurface
        let field: Color? = filled ? surface : nil
        let chip = ActiveChipCycle(
            surface: ground, restingLabel: ContrastingLabel.on(ground, palette: palette), palette: palette,
            isFocused: isFocused, context: context)
        let arrowEnds = Self.pageArrowEnds(palette: palette, ground: ground)
        let arrowNow = chip.cycle.colorNow(dim: arrowEnds.dim, bright: arrowEnds.bright)
        let ends = ControlEnds(in: context.environment, size: .regular)
        let lineInk = ControlEnds.lineInk(palette: palette, surface: ground, hovered: false, disabled: false)

        let clampedSelected = min(max(0, selectedIndex), tabs.count - 1)
        let drawsCaps = width >= 5
        let focusDrawsArrows = isFocused && drawsCaps
        let maxDots = drawsCaps ? min(tabs.count, (width - 3) / 2) : min(tabs.count, (width + 1) / 2)
        let start = min(max(0, clampedSelected - maxDots / 2), tabs.count - maxDots)
        let shownIndices = start..<(start + maxDots)
        let chipWidth = drawsCaps ? 2 * maxDots + 3 : max(0, 2 * maxDots - 1)
        let leftPad = max(0, (width - chipWidth) / 2)
        var row = ClaimingRow()
        if leftPad > 0 { row.append(String.spaces(leftPad), cells: leftPad, ink: nil) }
        func appendCap(_ glyph: Character, arrowGlyph: String) -> Int? {
            if focusDrawsArrows {
                let col = row.cells
                row.append(arrowGlyph, cells: 1, ink: arrowNow, field: field)
                return col
            }
            guard filled else {
                row.append(" ", cells: 1, ink: nil)
                return nil
            }
            switch ends.kind {
            case .filled, .face: ends.appendCap(glyph, to: &row, face: surface, lines: lineInk)
            case .lines: ends.appendCap(glyph, to: &row, face: surface, lines: lineInk, field: surface)
            case .none: row.append(" ", cells: 1, ink: nil, field: surface)
            }
            return nil
        }
        // The dot of the page on screen: its colour now, and where it is.
        func dot(_ index: Int, ink: Color) -> String {
            ANSIRenderer.colorize(
                index == selectedIndex ? "●" : "○", foreground: ink.opaqueSpelling, background: field?.opaqueSpelling)
        }
        let leftArrowColumn = drawsCaps ? appendCap(ends.open, arrowGlyph: TerminalSymbols.leftArrow) : nil
        var selectedColumn: Int?
        var dotRegions: [(x: Int, y: Int, width: Int, height: Int, index: Int)] = []
        for (offset, index) in shownIndices.enumerated() {
            if drawsCaps || offset > 0 { row.append(" ", cells: 1, ink: nil, field: field) }
            let dotColumn = row.cells
            dotRegions.append((x: dotColumn, y: 0, width: 1, height: 1, index: index))
            if index == selectedIndex { selectedColumn = dotColumn }
            let ink = index == selectedIndex ? chip.labelNow : palette.foregroundTertiary
            row.append(index == selectedIndex ? "●" : "○", cells: 1, ink: ink, field: field)
        }
        var rightArrowColumn: Int?
        if drawsCaps {
            row.append(" ", cells: 1, ink: nil, field: field)
            rightArrowColumn = appendCap(ends.close, arrowGlyph: TerminalSymbols.rightArrow)
        }
        if row.cells < width { row.append(String.spaces(width - row.cells), cells: width - row.cells, ink: nil) }

        var buffer = FrameBuffer(lines: [row.text])
        buffer.opacityRegions = row.claims
        attachPageIndexClicks(
            to: &buffer, dotRegions: dotRegions, clampedSelected: clampedSelected,
            leftArrowColumn: leftArrowColumn, rightArrowColumn: rightArrowColumn, context: context)
        let resting = isFocused && chip.drawsAsResting(context: context)
        if let selectedColumn {
            if !context.isMeasuring, !resting {
                buffer.animatedCells = Self.pageIndexRuns(
                    chip: chip, arrowEnds: arrowEnds, field: field, selectedIndex: selectedIndex,
                    selectedColumn: selectedColumn, leftArrowColumn: leftArrowColumn,
                    rightArrowColumn: rightArrowColumn, dot: dot)
            }
            // Where the breath says nothing — no colour, or a depth that draws only
            // its resting end — the focused dot is reversed instead.
            return buffer.reversedWithoutColor(
                if: isFocused, rows: 0..<1, columns: selectedColumn..<(selectedColumn + 1),
                focusDrawsAsResting: resting, context: context)
        }
        return buffer
    }

    /// The two ends the focused strip's arrows breathe between: the accent,
    /// raised to the label contrast floor against `ground`, then dimmed
    /// toward it.
    ///
    /// Not `Palette.accentPulse(over:)`, which breathes the accent as it is.
    /// The arrows are there so focus stands out on a low-contrast theme, so
    /// their bright end is lifted to a label's contrast first, where an accent
    /// too close to the ground would leave them as faint as the dots.
    private static func pageArrowEnds(palette: any Palette, ground: Color) -> (dim: Color, bright: Color) {
        let bright = palette.accent.resolve(with: palette)
            .spendingAlpha(over: ground)
            .ensuringRenderedContrast(atLeast: ViewConstants.labelContrastFloor, against: ground)
        return bright.breathEnds(dimmedTo: ViewConstants.focusPulseMin, over: ground)
    }

    private func attachPageIndexClicks(
        to buffer: inout FrameBuffer,
        dotRegions: [(x: Int, y: Int, width: Int, height: Int, index: Int)],
        clampedSelected: Int, leftArrowColumn: Int?, rightArrowColumn: Int?, context: RenderContext
    ) {
        var regions = dotRegions
        if let leftCol = leftArrowColumn,
            let prev = (0..<clampedSelected).reversed().first(where: { !tabs[$0].isDisabled })
        {
            regions.append((x: leftCol, y: 0, width: 1, height: 1, index: prev))
        }
        if let rightCol = rightArrowColumn,
            let next = ((clampedSelected + 1)..<tabs.count).first(where: { !tabs[$0].isDisabled })
        {
            regions.append((x: rightCol, y: 0, width: 1, height: 1, index: next))
        }
        attachTabClicks(to: &buffer, regions: regions, context: context)
    }

    private static func pageIndexRuns(
        chip: ActiveChipCycle, arrowEnds: (dim: Color, bright: Color), field: Color?,
        selectedIndex: Int, selectedColumn: Int, leftArrowColumn: Int?, rightArrowColumn: Int?,
        dot: (Int, Color) -> String
    ) -> [AnimatedCellRun] {
        func arrow(_ glyph: String, ink: Color) -> String {
            ANSIRenderer.colorize(glyph, foreground: ink.opaqueSpelling, background: field?.opaqueSpelling)
        }
        return [
            leftArrowColumn.flatMap { col in
                chip.cycle.run(
                    dim: arrowEnds.dim, bright: arrowEnds.bright, offsetX: col, offsetY: 0,
                    draw: { arrow(TerminalSymbols.leftArrow, ink: $0) })
            },
            chip.run(offsetX: selectedColumn, offsetY: 0, draw: { dot(selectedIndex, $0) }),
            rightArrowColumn.flatMap { col in
                chip.cycle.run(
                    dim: arrowEnds.dim, bright: arrowEnds.bright, offsetX: col, offsetY: 0,
                    draw: { arrow(TerminalSymbols.rightArrow, ink: $0) })
            },
        ].compactMap { $0 }
    }
}
