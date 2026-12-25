//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditor+Sideways.swift
//
//  A text editor that doesn't wrap (`.textEditorWrapsLines(false)`): its
//  window onto the text, which follows the caret across as well as down, and
//  the horizontal scroll bar it has while a line is wider than it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

extension _TextEditorCore {
    /// What a sideways editor's scroll bars leave its text, for the widest
    /// line and the rows it knows of.
    private struct SidewaysFit: Equatable {
        /// The rows and columns the text is drawn in.
        var height: Int
        var contentWidth: Int
        /// Whether the text goes on past them.
        var overflowsDown: Bool
        var overflowsAcross: Bool

        /// The bars `rows` rows of text, the widest line `widest` cells, give
        /// a view `width` by `height`: each bar takes room, which can bring
        /// the other, so they are only ever added, as a scroll view's are.
        ///
        /// - Parameters:
        ///   - barWidth: The columns a vertical bar takes; 0 drawn over the text.
        ///   - keepsBarRow: Whether a horizontal bar takes a row.
        init(rows: Int, widest: Int, width: Int, height: Int, barWidth: Int, keepsBarRow: Bool) {
            self.height = height
            overflowsDown = rows > height
            contentWidth = overflowsDown ? max(1, width - barWidth) : width
            overflowsAcross = widest > contentWidth
            guard overflowsAcross, keepsBarRow else { return }
            self.height = height - 1
            overflowsDown = rows > self.height
            contentWidth = overflowsDown ? max(1, width - barWidth) : width
        }
    }

    /// The frame's window onto a text that scrolls sideways, in lines and
    /// display columns, its scroll moved to follow the caret, and its bars.
    ///
    /// The widest line is the widest one seen so far
    /// (``EditorLayout/widestLine``), so the horizontal bar comes, or its
    /// thumb shrinks, as a wider line scrolls into view, and no line is read
    /// that is not drawn. The row it takes can hide the caret's, so the scroll
    /// follows again until nothing changes.
    ///
    /// - Parameter follows: Whether this is a render, which scrolls and
    ///   notes the lines it draws; a measure does neither.
    func sidewaysWindow(
        _ handler: TextEditorHandler, layout: EditorLayout, width: Int, height: Int, barWidth: Int, follows: Bool,
        context: RenderContext
    ) -> Window {
        let tabWidth = context.environment.tabWidth
        // In a view of one row, the text keeps it.
        let keepsBarRow = height > 1 && context.environment.showsHorizontalScrollbar(overflowing: true)
        func fit(_ rows: SidewaysRows) -> SidewaysFit {
            SidewaysFit(
                rows: rows.rowCount, widest: layout.widestCells(tabWidth: tabWidth), width: width, height: height,
                barWidth: barWidth, keepsBarRow: keepsBarRow)
        }
        let (caretColumn, caretCells) = sidewaysCaret(handler, layout: layout, tabWidth: tabWidth)
        if follows {
            handler.wrapWidth = nil
            layout.noteWidth(ofLines: handler.cursorLine...handler.cursorLine, tabWidth: tabWidth)
        }
        // Each line a row, a paragraph's line height's blank rows after it.
        var spaced = handler.sidewaysRows()
        var fitted = fit(spaced)
        if follows {
            handler.sidewaysWidth = fitted.contentWidth
            // From where the person left it, where a size forced another
            // scroll on an earlier frame and this one is at a new size.
            handler.resumeChosenScroll(width: fitted.contentWidth, height: fitted.height, in: nil)
            applyScrollPositionRequest(to: handler, lineCount: layout.lines.count, context: context)
            // Followed again while the lines the scroll brought on screen,
            // read now, add blank rows (`TextEditorHandler.lineGaps(for:)`) or
            // a bar: twice for the bars at most, as they are only added.
            for _ in 0..<5 {
                if handler.isWheelScrolled {
                    handler.clampWheelScroll(height: fitted.height, in: nil)
                } else {
                    followCursor(
                        handler, cursorDisplayColumn: caretColumn, caretCells: caretCells, width: fitted.contentWidth,
                        height: fitted.height)
                }
                let read = handler.sidewaysRows()
                let top = handler.sidewaysTopRow(in: read)
                layout.noteWidth(
                    ofLines: read.placement(ofRow: top).line...read.placement(ofRow: top + fitted.height - 1).line,
                    tabWidth: tabWidth)
                let refitted = fit(read)
                guard read.gaps != spaced.gaps || refitted != fitted else { break }
                (spaced, fitted) = (read, refitted)
                handler.sidewaysWidth = fitted.contentWidth
            }
            handler.fitSidewaysAxis(
                widest: layout.widestCells(tabWidth: tabWidth), width: fitted.contentWidth,
                overflows: fitted.overflowsAcross)
            handler.settleChosenScroll(in: nil)
        }
        return Window(
            contentWidth: fitted.contentWidth, height: fitted.height, hasVerticalOverflow: fitted.overflowsDown,
            hasHorizontalOverflow: fitted.overflowsAcross, extent: spaced.rowCount,
            offset: handler.sidewaysTopRow(in: spaced), caretColumn: caretColumn, rows: nil)
    }

    /// The display column the caret is at in its line, and the cells it
    /// covers: the space the scroll window and the caret's cell live in (a tab
    /// makes the display column run ahead of the index), from the line's
    /// sampled cells.
    func sidewaysCaret(
        _ handler: TextEditorHandler, layout: EditorLayout, tabWidth: TabWidth
    ) -> (column: Int, cells: Int) {
        // A layout has a line at least.
        let lineIndex = min(handler.cursorLine, layout.lines.count - 1)
        let line = layout.lines[lineIndex]
        let column = layout.cells(ofLine: lineIndex, tabWidth: tabWidth).column(of: handler.cursorColumn, in: line)
        guard handler.cursorColumn >= 0, handler.cursorColumn < line.count else { return (column, 1) }
        let character = line[handler.cursorColumn]
        return (column, character == "\t" ? 1 : max(1, character.terminalWidth))
    }

    // MARK: - The bar

    /// Draws the horizontal bar of an editor with a line wider than it, as a
    /// scroll view draws its own: on the row the window kept for it, or, under
    /// `.scrollIndicatorPlacement(.overContent)`, over the last row while the
    /// pointer is over the editor.
    ///
    /// - Parameters:
    ///   - buffer: The editor's rows, with its vertical bar.
    ///   - barColumn: The column the vertical bar was drawn at, if it was.
    ///   - isFocused: Whether the bar shows the focus: it breathes.
    /// - Returns: The bar's length, or `nil` where none is drawn.
    func appendHorizontalScrollbar(
        to buffer: inout FrameBuffer, window: Window, barColumn: Int?, isFocused: Bool, handler: TextEditorHandler,
        context: RenderContext
    ) -> Int? {
        guard window.hasHorizontalOverflow else { return nil }
        if context.environment.scrollIndicatorsOverlayContent {
            // The text's last row gives way to the bar, never its only one.
            guard buffer.height > 1,
                context.environment.overlaidHorizontalScrollbar(overflowing: true, hovered: handler.isPointerOver)
            else { return nil }
            buffer = buffer.clamped(toWidth: buffer.width, height: buffer.height - 1)
        } else {
            guard window.height < max(1, context.availableHeight) else { return nil }
        }
        let length = barColumn ?? window.contentWidth
        let memo = ScrollbarMemo.horizontal(
            remembered: &handler.horizontalScrollbarMemo, hits: &handler.horizontalScrollbarMemoHits,
            length: length, axis: handler.sidewaysAxis, isFocused: context.indicatesFocus(isFocused),
            flash: handler.indicatorFlash.strength(context: context), context: context)
        buffer = buffer.appendingHorizontalScrollbar(
            memo, contentWidth: length, hasVerticalBar: barColumn != nil, in: context)
        return length
    }

    /// Makes the horizontal bar `length` cells long on `buffer`'s last row
    /// answer the pointer as a scroll view's does: its arrows step, its track
    /// pages or jumps, its thumb drags, and a press gives the editor the
    /// focus. The caret stays, and the view stops following it until a key or
    /// a click (``TextEditorHandler/isWheelScrolled``).
    ///
    /// Called after the editor's own region is filed, so the bar is in front
    /// of it.
    func attachHorizontalScrollbar(
        length: Int?, to buffer: inout FrameBuffer, handler: TextEditorHandler, focusID: String,
        dispatcher: MouseEventDispatcher, context: RenderContext
    ) {
        let (axis, environment) = (handler.sidewaysAxis, context.environment)
        axis.isScrollEnabled = environment.isScrollEnabled
        axis.wheelEdgeHold.adopt(environment)
        guard let length else {
            axis.hoveredBarCell = nil
            return
        }
        dispatcher.requestFeature(.motion, in: context)
        let barHandler = ScrollbarRenderer.horizontalMouseHandler(
            for: axis, length: length, arrows: environment.scrollbarArrows,
            proportional: environment.scrollbarProportionalThumb, behavior: environment.scrollbarClickBehavior)
        let handlerID = dispatcher.register(
            in: context, reportingChangesTo: { DrawnScrollPosition(axis) },
            ScrollbarRenderer.focusing(barHandler, focusID: focusID, focusManager: environment.focusManager))
        buffer.hitTestRegions.append(
            HitTestRegion(offsetX: 0, offsetY: buffer.height - 1, width: length, height: 1, handlerID: handlerID))
        ScrollbarRenderer.driveAutoRepeat(
            state: axis, token: "texteditor-hscrollbar-repeat-\(context.identity.path)", context: context)
    }

    // MARK: - As tall as its text

    /// The row a horizontal bar beside the text takes of an editor `width`
    /// wide that is as tall as its text: 1 where a line is wider, or 0. Its
    /// lines are all drawn, so all are read.
    func naturalBarRows(width: Int, context: RenderContext) -> Int {
        guard !context.environment.textEditorWrapsLines else { return 0 }
        let placed = context.placingScrollIndicators(explicitFocusID: focusID, focusIDIndex: Self.focusIDStateIndex)
        guard placed.environment.showsHorizontalScrollbar(overflowing: true) else { return 0 }
        let (layout, tabWidth) = (layout(context: context), context.environment.tabWidth)
        return layout.lines.indices.contains { layout.cells(ofLine: $0, tabWidth: tabWidth).total > width } ? 1 : 0
    }
}

// MARK: - The handler's side

extension TextEditorHandler {
    /// Left visible column — advanced to follow the cursor horizontally:
    /// ``sidewaysAxis``'s offset, so its scroll bar and the wheel move it.
    var scrollColumn: Int {
        get { sidewaysAxis.scrollOffset }
        set { sidewaysAxis.scrollOffset = newValue }
    }

    /// Tells the sideways axis how far the text goes across: to the widest
    /// line's end and the caret's cell after it, or on to where the view has
    /// followed the caret. A view the wheel or the bar scrolled is kept within
    /// the text.
    func fitSidewaysAxis(widest: Int, width: Int, overflows: Bool) {
        if isWheelScrolled { scrollColumn = max(0, min(scrollColumn, widest + 1 - width)) }
        sidewaysAxis.viewportHeight = width
        sidewaysAxis.extent = max(overflows ? widest + 1 : width, scrollColumn + width)
        // Set here, not when the handler is made: a wrapping editor never asks.
        if sidewaysAxis.onUserScroll == nil {
            sidewaysAxis.onUserScroll = { [weak self] in self?.isWheelScrolled = true }
        }
    }

    /// Whether the text goes across for `event`: a sideways wheel's, or the
    /// wheel's with Shift held, where a line is wider than the editor. Where
    /// none is, the wheel scrolls down as ever.
    func takesSidewaysWheel(_ event: MouseEvent) -> Bool {
        sidewaysWidth != nil && sidewaysAxis.extent > sidewaysAxis.viewportHeight
            && sidewaysButton(of: event) != nil
    }

    /// Scrolls the text across for `event`, as a scroll view does: whether the
    /// tick was taken, or goes on to what is around the editor.
    func scrollSideways(byWheel event: MouseEvent) -> Bool {
        guard let button = sidewaysButton(of: event) else { return false }
        return sidewaysAxis.handleHorizontalWheelEvent(
            MouseEvent(button: button, phase: event.phase, x: event.x, y: event.y, shift: event.shift))
    }

    /// The way a sideways tick goes: its own, or Shift's with the wheel.
    private func sidewaysButton(of event: MouseEvent) -> MouseButton? {
        switch event.button {
        case .scrollLeft, .scrollRight: event.button
        case .scrollUp where event.shift: .scrollLeft
        case .scrollDown where event.shift: .scrollRight
        default: nil
        }
    }
}
