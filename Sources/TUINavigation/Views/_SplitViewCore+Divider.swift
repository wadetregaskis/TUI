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
    /// The arrow that hides the pane beside it, and the cell along it the
    /// arrow is drawn in.
    let marker: (cell: Int, glyph: String)?
    /// Whether it carries a grip at its middle.
    let grip: Bool
}

extension _SplitViewCore {
    /// Registers the divider after pane `index`, `length` cells long, as a
    /// focus stop and a drag target, and says how to draw it.
    ///
    /// With `hides`, the toggle of the pane at the split's end beside it — an
    /// inspector's — the divider carries an arrow at its middle that points
    /// the way the pane closes (▶ before a trailing pane), as a split view's
    /// leftmost divider carries a ◀: a still click on it, or Return or Space
    /// with the divider focused, hides the pane.
    func registerDivider(
        index: Int, panes: SplitPaneSizes, length: Int, hides: PanelToggle?, context: RenderContext
    ) -> SplitDividerMark {
        let stateStorage = context.stateStorage!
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
        let hideAction = hides.map { toggle in toggle.action }
        handler.hide = hideAction.map { action in { action.perform() } }
        handler.arrowCell = hides == nil || length <= 0 ? nil : length / 2
        FocusRegistration.register(context: context, handler: handler, focusID: focusID)
        let isFocused = FocusRegistration.isFocused(context: context, focusID: focusID)
        if let hides {
            FocusRegistration.publishActivationLabel(
                hides.activationLabel(named: hides.name(in: context)), context: context, isFocused: isFocused)
        }
        let showsFocus = context.indicatesFocus(isFocused)
        let palette = context.environment.palette
        return SplitDividerMark(
            focusID: focusID, handlerID: registerPointer(handler: handler, focusID: focusID, context: context),
            showsFocus: showsFocus, colour: showsFocus ? palette.accent : palette.border,
            marker: hides.flatMap { toggle in handler.arrowCell.map { cell in (cell: cell, glyph: toggle.arrow) } },
            grip: context.environment.splitViewDividerGrip != .hidden)
    }

    /// The pointer's handling of the divider: a press focuses it, a drag
    /// moves it, a still click on its arrow hides the pane beside it. `nil`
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
                    return handler.panes.sizes
                },
                move: { delta, start in handler.move(by: delta, from: start) })
            // A still click on the arrow hides the pane beside it: pressed
            // and released on its cell, the pointer never moving between.
            if event.button == .left, event.phase == .released, let press = handler.press {
                handler.press = nil
                if !press.moved, moved == 0, let arrow = handler.arrowCell, press.cell == arrow, cell == arrow {
                    handler.hide?()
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
        var buffer = DividerRule.buffer(
            across: axis, length: length, colour: mark.colour, grip: mark.grip, marker: mark.marker)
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
    /// its arrow is drawn into the edge. The whole edge takes the pointer.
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
        let size = axis == .horizontal ? BorderGrip.Size.vertical : BorderGrip.Size.horizontal
        if mark.grip || mark.showsFocus, let span = BorderGrip.centredSpan(in: length, size: size) {
            let glyphs = BorderGrip.Glyphs.standingOut(from: line.middleGlyph)
            let ink = BorderGrip.ink(isFocused: mark.showsFocus, isHovered: false, environment: environment)
            // On the edge's straight run only: a corner or a joint keeps its
            // glyph, which says where the boxes meet.
            let straight: Set<Character> = axis == .horizontal ? ["│", "║", "┃"] : ["─", "═", "━"]
            for cell in span {
                if line.cells[cell].isRule {
                    if mark.grip { stamp("◦", in: mark.colour, at: cell) }
                } else if straight.contains(line.cells[cell].glyph) {
                    let glyph = axis == .horizontal ? glyphs.vertical : glyphs.horizontal
                    BorderGrip.mark(glyph, cells: 1, into: &result, at: position(cell), ink: ink)
                }
            }
        }
        if let marker = mark.marker, marker.cell < length { stamp(marker.glyph, in: mark.colour, at: marker.cell) }
        if let region = hitRegion(mark, at: position(0), length: length) { result.hitTestRegions.append(region) }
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
