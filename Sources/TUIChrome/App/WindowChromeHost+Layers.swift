//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowChromeHost+Layers.swift
//
//  The layers over the page, and the screen selection's highlight among them.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

extension _WindowChromeHost {
    /// Composites every free-floating overlay layer (Picker drop-downs,
    /// popovers, …) emitted during rendering onto `page`, the content area
    /// only: that is what keeps the chrome out from under a modal's dimming.
    ///
    /// The screen selection reads the page and draws its highlight on it
    /// before the layers over the page, so a menu opened over it draws over
    /// the highlight rather than through it. Under a sheet, a cover or an
    /// alert, what there is to select is the surface's, so it reads and draws
    /// after them. Nothing but a reference to the lines while nothing is
    /// selected (`ScreenSelection`). An app's frames only: a scene drawn
    /// outside one selects nothing.
    ///
    /// `selectionMenu` is the selection's own menu, drawn over whatever it
    /// selected from; `top` the screen row the page is drawn from.
    @MainActor func compositeLayers(
        onto page: inout FrameBuffer, selectionMenu: [OverlayLayer], area: CellSize, restingHeight: Int,
        top: Int, isModal: Bool, context: RenderContext
    ) {
        let chrome = context.environment.windowChrome
        let palette = context.environment.palette
        let images = context.environment.terminalImageStore
        let presented = Self.presentations(in: page.overlays)
        let selection = chrome == nil ? nil : context.environment.screenSelection
        let selectsOnSurface = presented.contains { $0.isScreenLevel }
        // Over a notification too, where that is what the selection is on.
        let drawsMenuLast = selectsOnSurface || selection?.current?.toast != nil
        if !selectsOnSurface {
            if let selection {
                page = selection.takeFrame(
                    page, width: area.width, palette: palette, top: top, underPresentation: isModal,
                    presented: presented)
            }
            if !drawsMenuLast { page.overlays += selectionMenu }
        }
        if !page.overlays.isEmpty {
            // What is presented over the page, counted before the layers are
            // spent (`WindowChromeState.presentationsOverPage`).
            chrome?.presentationsOverPage = presented + Self.presentations(in: selectionMenu)
            var punched: [AnimatedCellRun] = []
            page = page.compositingOverlays(
                maxWidth: area.width, maxHeight: area.height, palette: palette, images: images, punching: &punched,
                centringHeight: restingHeight, reusing: chrome?.pageLayerRows)
            // What the layers punched and show differently from step to step: a
            // render at each of its steps draws those cells as they are then, as a
            // compositor inside the tree asks (`Opacity as composition.md` §109).
            context.requestWake(
                token: "floating-layer-run-\(context.identity.path)",
                forNextStepOf: punched.map { ($0.clock, $0.frameTicks) })
        }
        if selectsOnSurface, let selection {
            page = selection.takeFrame(
                page, width: area.width, palette: palette, top: top, underPresentation: isModal, presented: presented)
        }
        guard drawsMenuLast, !selectionMenu.isEmpty else { return }
        page.overlays = selectionMenu
        page = page.compositingOverlays(
            maxWidth: area.width, maxHeight: area.height, palette: palette, images: images)
    }
}
