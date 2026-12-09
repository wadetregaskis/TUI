//  🖥️ TUI — A Terminal UI framework for Swift
//  _SplitViewCore+Divider.swift
//
//  A split view's divider: its rule, its focus stop and its pointer handling.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

extension _SplitViewCore {
    /// The divider after pane `index`: a rule `length` cells long, in the
    /// border colour or the accent while it holds the focus, registered as a
    /// focus stop and a drag target.
    ///
    /// With `hides`, the toggle of the pane at the split's end beside it — an
    /// inspector's — the rule carries an arrow at its middle that points the
    /// way the pane closes (▶ before a trailing pane), as a split view's
    /// leftmost divider carries a ◀: a still click on it, or Return or Space
    /// with the divider focused, hides the pane.
    func dividerBuffer(
        index: Int, panes: SplitPaneSizes, length: Int, hides: PanelToggle?, context: RenderContext
    ) -> FrameBuffer {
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
        let colour = showsFocus ? palette.accent : palette.border
        let marker = hides.flatMap { toggle in handler.arrowCell.map { cell in (cell: cell, glyph: toggle.arrow) } }
        var buffer = DividerRule.buffer(
            across: axis, length: length, colour: colour,
            grip: context.environment.splitViewDividerGrip != .hidden, marker: marker)

        if context.environment.isEnabled, !context.isMeasuring,
            let dispatcher = context.environment.mouseEventDispatcher
        {
            let focusManager = context.environment.focusManager
            let axis = self.axis
            let handlerID = dispatcher.register(in: context) { event in
                // Along the axis the divider moves, and along the rule.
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
            // A resize arrow along the axis it moves, where TUI's controls
            // set their own shapes.
            dispatcher.fileControlPointerShape(
                axis == .horizontal ? .columnResize : .rowResize, for: handlerID, in: context)
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: 0, offsetY: 0, width: buffer.width, height: buffer.height,
                    handlerID: handlerID, focusID: focusID))
        }
        return buffer
    }
}
