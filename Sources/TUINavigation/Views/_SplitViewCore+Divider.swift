//  🖥️ TUI — A Terminal UI framework for Swift
//  _SplitViewCore+Divider.swift
//
//  A split view's divider: its focus stop and its pointer handling, and its
//  drawing, as a rule of its own or over the edge of a box beside it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// A divider registered for the frame: what drawing it needs.
struct SplitDividerMark {
    /// Its focus id.
    let focusID: String
    /// Its pointer handler, or `nil` where it takes no pointer (disabled, or
    /// measured).
    let handlerID: HitTestRegion.HandlerID?
    /// Whether it shows the focus.
    let showsFocus: Bool
    /// The colour of its rule: the accent while it shows the focus, else the
    /// border's.
    let colour: Color
    /// The arrow that opens or hides the pane beside it. The cell along it the
    /// arrow is drawn in is the grip's middle, known once the line is
    /// (``_SplitPaneDividerHandler/arrowCell``).
    let arrow: String?
    /// Whether it carries a grip at its middle.
    let grip: Bool
    /// Its focus stop, which a drag on a header row it is drawn as moves.
    let handler: _SplitPaneDividerHandler
}

/// An arrow a divider carries at its middle, for its keyboard and pointer to
/// work: it hides the pane beside the divider, or opens a collapsed one.
struct SplitDividerArrow {
    /// The arrow, which points the way the divider goes.
    let glyph: String
    /// What a still click on it does, and Return and Space with the divider
    /// focused.
    let perform: () -> Void
    /// What Return does, for the status bar.
    let label: String
}

extension _SplitViewCore {
    /// Registers the divider after pane `index` as a focus stop and a drag
    /// target, and says how to draw it.
    ///
    /// With an `arrow` (``arrow(of:hidden:collapses:edgeToggle:context:)``), the
    /// divider carries it at its middle, as a split view's leftmost divider
    /// carries a ◀: a still click on it, or Return or Space with the divider
    /// focused, does what it says.
    func registerDivider(
        index: Int, panes: SplitPaneSizes, arrow: SplitDividerArrow?, context: RenderContext
    ) -> SplitDividerMark {
        let stateStorage = context.requiredStateStorage
        let focusID = FocusRegistration.persistFocusID(
            context: context, explicitFocusID: nil, defaultPrefix: "split-divider-\(index)",
            propertyIndex: StateIndex.dividerFocusIDBase + index)
        let handlerBox: StateBox<_SplitPaneDividerHandler> = stateStorage.storage(
            for: StateStorage.StateKey(
                identity: context.identity, propertyIndex: StateIndex.dividerHandlerBase + index),
            default: _SplitPaneDividerHandler(focusID: focusID, axis: axis, index: index, panes: panes))
        let handler = handlerBox.value
        handler.axis = axis
        handler.canBeFocused = context.environment.isEnabled
        handler.activate = arrow?.perform
        // Until the divider is drawn, which says where its arrow is.
        handler.arrowCell = nil
        FocusRegistration.register(context: context, handler: handler, focusID: focusID)
        let isFocused = FocusRegistration.isFocused(context: context, focusID: focusID)
        FocusRegistration.publishActivationLabel(arrow?.label, context: context, isFocused: isFocused)
        let showsFocus = context.indicatesFocus(isFocused)
        let palette = context.environment.palette
        return SplitDividerMark(
            focusID: focusID, handlerID: registerPointer(handler: handler, focusID: focusID, context: context),
            showsFocus: showsFocus, colour: showsFocus ? palette.accent : palette.border,
            arrow: arrow?.glyph,
            grip: context.environment.splitViewDividerGrip != .hidden, handler: handler)
    }

    /// The pointer's handling of the divider: a press focuses it, a drag
    /// moves it, a still click on its arrow works the arrow. `nil`
    /// where the divider takes no pointer.
    private func registerPointer(
        handler: _SplitPaneDividerHandler, focusID: String, context: RenderContext
    ) -> HitTestRegion.HandlerID? {
        guard context.environment.isEnabled, !context.isMeasuring,
            let dispatcher = context.environment.mouseEventDispatcher
        else { return nil }
        let focusManager = context.environment.focusManager
        let axis = self.axis
        let handlerID = dispatcher.register(in: context) { event in
            // Along the axis the divider moves, and along the divider.
            let (moved, cell) = axis == .horizontal ? (event.x, event.y) : (event.y, event.x)
            if event.button == .left {
                switch event.phase {
                case .pressed: handler.press = (cell, false)
                case .dragged: if moved != 0 { handler.press?.moved = true }
                default: break
                }
            }
            let took = handler.drag.handle(
                event, along: axis,
                press: {
                    focusManager?.focus(id: focusID)
                    return handler.beginDrag()
                },
                move: { delta, start in
                    guard handler.move(by: delta, from: start) else {
                        if event.phase == .dragged { dispatcher.suppressFrameForCurrentDrag() }
                        return
                    }
                    // An inspector that collapsed took the divider with it, and
                    // the focus went elsewhere; dragged back, the divider is
                    // there again from the next frame.
                    if case .shown = handler.dragged?.made { focusManager?.focus(id: focusID) }
                })
            // A still click on the arrow works it: pressed and released on its
            // cell, the pointer never moving between.
            if event.button == .left, event.phase == .released, let press = handler.press {
                handler.press = nil
                if !press.moved, moved == 0, let arrow = handler.arrowCell, press.cell == arrow, cell == arrow {
                    handler.activate?()
                }
            }
            return took
        }
        // A resize arrow along the axis it moves, where TUI's controls set
        // their own shapes.
        dispatcher.fileControlPointerShape(
            axis == .horizontal ? .columnResize : .rowResize, for: handlerID, in: context)
        return handlerID
    }

    /// The divider as a rule of its own, `length` cells long: in its colour,
    /// with a grip of three `◦` at its middle and its arrow, if it has them.
    func dividerBuffer(_ mark: SplitDividerMark, length: Int) -> FrameBuffer {
        let marker = length > 0 ? mark.arrow.map { (cell: length / 2, glyph: $0) } : nil
        mark.handler.arrowCell = marker?.cell
        var buffer = DividerRule.buffer(
            across: axis, length: length, colour: mark.colour, grip: mark.grip, marker: marker)
        if let region = hitRegion(mark, at: (0, 0), length: length) { buffer.hitTestRegions.append(region) }
        return buffer
    }

    /// Draws the divider over the edge of the box beside it, at `offset` along
    /// the split, as `line` says (``SplitEdgeLine``): the box's own edge kept
    /// where it reaches, joined where it meets another or the divider's rule.
    ///
    /// The edge is the divider's grab handle: its grip is the handle a box's
    /// resizable edge carries (``BorderGrip``), breathing while the divider
    /// holds the focus, and shown at rest unless the split's grip is hidden;
    /// its arrow is drawn into the edge, at the grip's middle. The whole edge
    /// takes the pointer.
    func drawEdgeDivider(
        _ mark: SplitDividerMark, line: SplitEdgeLine, at offset: Int, into result: inout FrameBuffer,
        environment: EnvironmentValues
    ) {
        func position(_ cell: Int) -> (x: Int, y: Int) { axis == .horizontal ? (offset, cell) : (cell, offset) }
        func stamp(_ glyph: String, in colour: Color, at cell: Int) {
            let painted = ANSIRenderer.colorize(glyph, foreground: colour.opaqueSpelling)
            result.composite(with: FrameBuffer(lines: [painted]), at: position(cell))
        }
        let border = environment.palette.border
        for (cell, drawn) in line.cells.enumerated() where drawn.isDrawn {
            stamp(String(drawn.glyph), in: drawn.isRule ? mark.colour : border, at: cell)
        }
        let length = line.cells.count
        let grip = edgeGrip(on: line, withArrow: mark.arrow != nil)
        switch grip {
        case .handle(let span) where mark.grip || mark.showsFocus:
            let glyphs = BorderGrip.Glyphs.standingOut(from: line.cells[span.lowerBound].glyph)
            let ink = BorderGrip.ink(isFocused: mark.showsFocus, isHovered: false, environment: environment)
            let glyph = axis == .horizontal ? glyphs.vertical : glyphs.horizontal
            for cell in span { BorderGrip.mark(glyph, cells: 1, into: &result, at: position(cell), ink: ink) }
        case .dots(let span) where mark.grip:
            for cell in span { stamp("◦", in: mark.colour, at: cell) }
        case .corners where mark.showsFocus:
            // Every cell is a box corner or tee (such as a two-row boxed
            // split): keep the corner glyphs that join the boxes, and light
            // them in the focused breath so the stop never goes dark.
            let ink = BorderGrip.ink(isFocused: true, isHovered: false, environment: environment)
            for cell in 0..<length {
                BorderGrip.mark(String(line.cells[cell].glyph), cells: 1, into: &result, at: position(cell), ink: ink)
            }
        case .handle, .dots, .corners, nil:
            break
        }
        // Where the grip's middle is whether or not the grip shows, so that
        // the arrow stays where it is as the focus comes and goes.
        if let arrow = mark.arrow, length > 0 {
            let cell = grip?.middle ?? length / 2
            mark.handler.arrowCell = cell
            stamp(arrow, in: mark.colour, at: cell)
        }
        if let region = hitRegion(mark, at: position(0), length: length) { result.hitTestRegions.append(region) }
    }

    /// What a divider drawn over a box's edge has for its grip, and the cells
    /// along it.
    private enum EdgeGrip {
        /// The handle a box's resizable edge carries, on the box's own line.
        case handle(Range<Int>)
        /// Three dots, on a line that is all the divider's own rule but for
        /// the boxes' corners.
        case dots(Range<Int>)
        /// None fits: there is no straight line, only corners and tees.
        case corners

        /// The cell in the middle, where the divider's arrow goes.
        var middle: Int? {
            switch self {
            case .handle(let span), .dots(let span): span.lowerBound + span.count / 2
            case .corners: nil
            }
        }
    }

    /// The grip on `line`, at the middle of its longest straight run: of the
    /// box's own line if it has any, else of the rule's. `nil` where the rule
    /// is too short for one.
    ///
    /// With an arrow the grip is an odd number of cells, so that the arrow's
    /// is its middle one.
    private func edgeGrip(on line: SplitEdgeLine, withArrow: Bool) -> EdgeGrip? {
        let length = line.cells.count
        let size = axis == .horizontal ? BorderGrip.Size.vertical : BorderGrip.Size.horizontal
        let straight: Set<Character> = axis == .horizontal ? ["│", "║", "┃"] : ["─", "═", "━"]
        if let rawRun = Self.longestRun(in: line.cells, matching: { !$0.isRule && straight.contains($0.glyph) }) {
            // Keep end cells untouched when the straight run reaches the
            // split's ends (a side-only border with no corners) and there
            // is room for the grip to stand out between them.
            let lower = rawRun.lowerBound == 0 ? 1 : rawRun.lowerBound
            let upper = rawRun.upperBound == length ? length - 1 : rawRun.upperBound
            let run = lower < upper ? lower..<upper : rawRun
            var count = min(size, run.count)
            if withArrow, count.isMultiple(of: 2) { count -= 1 }
            // Of a run's two middles an arrow has the second, `length / 2` as
            // on a rule of the divider's own.
            let start = run.lowerBound + (run.count - count + (withArrow ? 1 : 0)) / 2
            return .handle(start..<(start + count))
        }
        if let ruleRun = Self.longestRun(in: line.cells, matching: \.isRule) {
            return BorderGrip.centredSpan(in: ruleRun.count, size: 3).map { span in
                let count = withArrow && span.count.isMultiple(of: 2) ? span.count - 1 : span.count
                let start = ruleRun.lowerBound + span.lowerBound
                return .dots(start..<(start + count))
            }
        }
        return length > 0 ? .corners : nil
    }

    /// The longest contiguous range of indices in `cells` matching `predicate`,
    /// or `nil` when none does.
    private static func longestRun(
        in cells: [SplitEdgeLine.Cell], matching predicate: (SplitEdgeLine.Cell) -> Bool
    ) -> Range<Int>? {
        var best: Range<Int>?
        var index = 0
        while index < cells.count {
            guard predicate(cells[index]) else {
                index += 1
                continue
            }
            var end = index + 1
            while end < cells.count, predicate(cells[end]) { end += 1 }
            if end - index > best?.count ?? 0 { best = index..<end }
            index = end
        }
        return best
    }

    /// The divider's pointer region, a cell across and `length` along, from
    /// `origin`; `nil` where it takes no pointer.
    private func hitRegion(_ mark: SplitDividerMark, at origin: (x: Int, y: Int), length: Int) -> HitTestRegion? {
        guard let handlerID = mark.handlerID else { return nil }
        let (width, height) = axis == .horizontal ? (1, length) : (length, 1)
        return HitTestRegion(
            offsetX: origin.x, offsetY: origin.y, width: width, height: height, handlerID: handlerID,
            focusID: mark.focusID)
    }
}
