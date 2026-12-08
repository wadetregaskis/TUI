//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewPage.swift
//
//  A tab view in the `.page` style: its pages one at a time with no strip,
//  and the row of dots beneath them that marks the page on screen.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUILists

extension _TabViewCore {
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
        let filled = context.environment.pageIndexViewStyle.drawsBackground(isFocused: isFocused)
        let surface = context.environment.liftedSurface
        let ground = filled ? surface : palette.background.resolve(with: palette)
        let field: Color? = filled ? surface : nil
        let chip = ActiveChipCycle(
            surface: ground, restingLabel: ContrastingLabel.on(ground, palette: palette), palette: palette,
            isFocused: isFocused, context: context)
        let ends = ControlEnds(in: context.environment, size: .regular)
        let lineInk = ControlEnds.lineInk(palette: palette, surface: ground, hovered: false, disabled: false)

        // ` ● ○ ○ ` between the caps: a dot a page, a space between, and one
        // each side, as a chip's label has.
        let chipWidth = 2 * tabs.count + 3
        let leftPad = max(0, (width - chipWidth) / 2)
        var row = ClaimingRow()
        if leftPad > 0 { row.append(String.spaces(leftPad), cells: leftPad, ink: nil) }
        func cap(_ glyph: Character) {
            guard filled else {
                row.append(" ", cells: 1, ink: nil)
                return
            }
            switch ends.kind {
            case .filled, .face: ends.appendCap(glyph, to: &row, face: surface, lines: lineInk)
            case .lines: ends.appendCap(glyph, to: &row, face: surface, lines: lineInk, field: surface)
            case .none: row.append(" ", cells: 1, ink: nil, field: surface)
            }
        }
        // The dot of the page on screen: its colour now, and where it is.
        func dot(_ index: Int, ink: Color) -> String {
            ANSIRenderer.colorize(
                index == selectedIndex ? "●" : "○", foreground: ink.opaqueSpelling, background: field?.opaqueSpelling)
        }
        cap(ends.open)
        var selectedColumn = 0
        for index in tabs.indices {
            row.append(" ", cells: 1, ink: nil, field: field)
            if index == selectedIndex { selectedColumn = row.cells }
            let ink = index == selectedIndex ? chip.labelNow : palette.foregroundTertiary
            row.append(index == selectedIndex ? "●" : "○", cells: 1, ink: ink, field: field)
        }
        row.append(" ", cells: 1, ink: nil, field: field)
        cap(ends.close)
        if row.cells < width { row.append(String.spaces(width - row.cells), cells: width - row.cells, ink: nil) }

        var buffer = FrameBuffer(lines: [row.text])
        buffer.opacityRegions = row.claims
        let resting = isFocused && chip.drawsAsResting(context: context)
        if !context.isMeasuring, !resting,
            let run = chip.run(offsetX: selectedColumn, offsetY: 0, draw: { dot(selectedIndex, ink: $0) })
        {
            buffer.animatedCells = [run]
        }
        // Where the breath says nothing — no colour, or a depth that draws only
        // its resting end — the focused dot is reversed instead.
        return buffer.reversedWithoutColor(
            if: isFocused, rows: 0..<1, columns: selectedColumn..<(selectedColumn + 1),
            focusDrawsAsResting: resting, context: context)
    }
}
