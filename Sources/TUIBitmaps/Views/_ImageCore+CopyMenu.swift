//  🖥️ TUI — A Terminal UI framework for Swift
//  _ImageCore+CopyMenu.swift
//
//  Secondary-click (right-click or Ctrl-click) "Copy Image" context menu on a
//  loaded raster `Image`, exporting `image/png` via OSC 5522 without adding a
//  keyboard focus stop.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIImage
import TUIStrings

extension _ImageCore {
    /// Attaches a secondary-click "Copy Image" menu to a loaded raster image's
    /// rendered buffer, or presents it while open.
    ///
    /// Adds **no** keyboard focus stop so plain `Image` views remain
    /// non-focusable, and yields when an enclosing list/table row or explicit
    /// `.contextMenu` claims secondary clicks.
    @MainActor
    func attachingCopyMenu(
        to buffer: FrameBuffer,
        image: RGBAImage,
        reloadFullFile: Bool,
        context: RenderContext
    ) -> FrameBuffer {
        guard !context.isMeasuring,
            context.environment.isEnabled,
            !context.environment.rowsYieldSecondaryClick,
            !context.environment.hasAppContextMenu,
            let stateStorage = context.stateStorage
        else { return buffer }

        let stateBox: StateBox<ContextMenuState> = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: Self.copyMenuStateIndex),
            default: ContextMenuState())
        let state = stateBox.value
        let sectionID = "image-contextmenu-\(context.identity.path)"

        guard state.isOpen else {
            state.tearDownSectionIfNeeded(sectionID: sectionID, in: context)
            var result = buffer
            ContextMenuPresentation.attachTrigger(to: &result, stateBox: stateBox, focusID: nil, context: context)
            return result
        }

        state.needsSectionTeardown = true
        var base = buffer
        base.removeHitTargets()

        let clipboard = context.environment.clipboardAccess
        let source = self.source
        let menuItem = Button(localized: LocalizationKey.Menu.copyImage) {
            let png: Data
            if reloadFullFile, case .file(let path) = source,
                let full = try? PlatformImageLoader().loadImage(from: path)
            {
                png = full.pngData()
            } else {
                png = image.pngData()
            }
            guard !png.isEmpty else { return }
            _ = clipboard.write(
                "", representations: [ClipboardRepresentation(type: "image/png", data: png)],
                announcingSuccess: true)
        }
        ContextMenuPresentation.present(
            menuItem, over: &base, stateBox: stateBox, sectionID: sectionID, context: context)
        return base
    }
}
