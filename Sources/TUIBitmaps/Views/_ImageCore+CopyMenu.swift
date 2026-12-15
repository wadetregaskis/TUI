//  🖥️ TUI — A Terminal UI framework for Swift
//  _ImageCore+CopyMenu.swift
//
//  Secondary-click (right-click or Ctrl-click) "Copy Image" context menu on a
//  loaded raster `Image`, exporting `image/png` via OSC 5522 without adding a
//  keyboard focus stop: the keyboard opens it through the stop the picture is
//  drawn in.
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
    ///
    /// The keyboard reaches the menu through what the picture is drawn in, at
    /// no cost to the focus ring: Shift+F10 on a focused `.focusable()` view
    /// holding this one picture, or on a list's cursor row holding it with no
    /// menu of its own, opens it (``EnvironmentValues/focusStopPictures``,
    /// `RowEditRestrictions.rowPictures`).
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
            reportKeyboardRoute(stateBox: stateBox, image: image, reloadFullFile: reloadFullFile, context: context)
            var result = buffer
            ContextMenuPresentation.attachTrigger(to: &result, stateBox: stateBox, focusID: nil, context: context)
            return result
        }

        state.needsSectionTeardown = true
        var base = buffer
        base.removeHitTargets()

        let copyImage = copyImageAction(image: image, reloadFullFile: reloadFullFile, context: context)
        let menuItem = Button(localized: LocalizationKey.Menu.copyImage) { copyImage() }
        ContextMenuPresentation.present(
            menuItem, over: &base, stateBox: stateBox, sectionID: sectionID, context: context)
        return base
    }

    /// What Copy Image does: puts the picture on the clipboard as PNG, read
    /// afresh from its file where `reloadFullFile` says the drawn `image` is
    /// a reduced copy.
    @MainActor
    private func copyImageAction(
        image: RGBAImage, reloadFullFile: Bool, context: RenderContext
    ) -> @MainActor () -> Void {
        let clipboard = context.environment.clipboardAccess
        let source = self.source
        return {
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
    }

    /// Leaves the way to open this picture's menu with the focus stop it is
    /// drawn in, or with the list row: their Shift+F10 opens it. A row is
    /// given Copy Image itself too, of `image`, for a list whose own row
    /// menu offers it.
    ///
    /// To a focused stop, as a render side effect, as a help inside one is: a
    /// memo between here and the stop must not serve a frame that would not
    /// post again. To a row, as a replayable effect, as a row's `.contextMenu`
    /// reports itself, so a row served from a memo reports it again.
    @MainActor
    private func reportKeyboardRoute(
        stateBox: StateBox<ContextMenuState>, image: RGBAImage, reloadFullFile: Bool, context: RenderContext
    ) {
        let onOpen = context.environment.menuOpenAction
        if let pictures = context.environment.focusStopPictures {
            pictures.add { ContextMenuPresentation.openFromKeyboard(stateBox, onOpen: onOpen) }
            context.environment.volatileReadTracker?.recordRenderSideEffect()
        } else if context.environment.offersRowPictures,
            context.environment.listRowEditRestrictions?.currentRowIndex != nil
        {
            let copy = copyImageAction(image: image, reloadFullFile: reloadFullFile, context: context)
            RowPictureReporter.report(stateBox: stateBox, onOpen: onOpen, copy: copy, context: context)
            context.environment.volatileReadTracker?.recordReplayableEffect()
            if let journal = context.recordingEffectJournal {
                let channel = context.environment.keyChannelToken
                journal.append(
                    EffectJournal.Entry(kind: RowPictureReporter.kind, channelToken: channel) { replay in
                        RowPictureReporter.report(stateBox: stateBox, onOpen: onOpen, copy: copy, context: replay)
                    })
            }
        }
    }
}

/// A list row's picture reported to its list, shared by the live render and
/// by a memo replaying it.
@MainActor
private enum RowPictureReporter {
    /// The journal kind of the report.
    static let kind = EffectJournal.Kind("image.copyMenu.listRow")

    /// Reports the picture whose menu `stateBox` holds, and whose Copy Image
    /// is `copy`, to the list row `context` is drawing.
    static func report(
        stateBox: StateBox<ContextMenuState>, onOpen: MenuOpenAction?, copy: @escaping @MainActor () -> Void,
        context: RenderContext
    ) {
        guard let restrictions = context.environment.listRowEditRestrictions,
            let row = restrictions.currentRowIndex
        else { return }
        restrictions.reportRowPicture(
            row: row, open: { ContextMenuPresentation.openFromKeyboard(stateBox, onOpen: onOpen) }, copy: copy)
    }
}
