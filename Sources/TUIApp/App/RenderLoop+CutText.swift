//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderLoop+CutText.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIChrome
import TUICore
import TUIFoundation

// MARK: - The whole of a text that was cut to fit

/// The tooltip of a text that was cut to fit where it is drawn
/// (`CutText.swift`).
///
/// Drawn here, over the finished frame, and not by the view, as a `help(_:)`
/// draws its own: the text may be served from a memo, or be one of a table's
/// cells, and only the frame says where it ended up. A tooltip in the status
/// bar goes the way every one does (`RenderLoop+StatusBar.swift`).
extension RenderLoop {
    /// `frame` with the panel over it, where a cut text's tooltip is due.
    ///
    /// Claims the focused control's cut texts first, while the help key shows
    /// them or they show themselves, so the panel follows the row the
    /// keyboard is on.
    ///
    /// - Parameters:
    ///   - frame: The frame as the scene drew it.
    ///   - environment: The scene's environment, for the panel's colours.
    ///   - size: The terminal's size.
    ///   - nowNanos: The frame's instant.
    func showingCutText(
        over frame: FrameBuffer, environment: EnvironmentValues, size: (width: Int, height: Int), nowNanos: Int64
    ) -> FrameBuffer {
        let dispatcher = tuiContext.mouseEventDispatcher
        let tooltips = tuiContext.tooltipState
        let regions = frame.hitTestRegions
        let cutTexts = dispatcher.noteCutTexts(in: regions)
        guard cutTexts.any else { return frame }
        var place: CellRect?
        if tooltips.keyboardRevealed || cutTexts.onFocus {
            place = dispatcher.claimCutTexts(in: regions, focusID: focusManager.currentFocusedID, nowNanos: nowNanos)
        }
        guard let showing = tooltips.resolved(nowNanos: nowNanos), showing.isCutText else { return frame }
        tooltips.noteCutTextShown()
        guard showing.style == .popover else { return frame }
        var text = showing.text
        if showing.isUnderPointer {
            // The text drawn there now, where it has changed since.
            guard let pointer = dispatcher.restingPointer,
                let cut = dispatcher.cutText(at: pointer.x, y: pointer.y, in: regions)
            else { return frame }
            (text, place) = (cut.text, cut.frame)
        }
        guard let place else { return frame }
        let context = RenderContext(
            availableWidth: size.width, availableHeight: size.height, environment: environment)
        // Above or below the text, whichever has the more room.
        let room = max(place.y, size.height - place.y - place.height)
        let panel = TooltipPopover.panel(text: text, maxWidth: size.width, maxHeight: room, context: context)
        guard !panel.lines.isEmpty else { return frame }
        var layered = frame
        layered.overlays = [
            OverlayLayer(
                offsetX: place.x, offsetY: place.y + place.height, content: panel, level: .notification,
                anchorHeight: place.height)
        ]
        return layered.compositingOverlays(
            maxWidth: size.width, maxHeight: size.height, palette: environment.palette,
            images: environment.terminalImageStore)
    }
}
