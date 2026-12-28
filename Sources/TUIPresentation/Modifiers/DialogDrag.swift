//  🖥️ TUI — A Terminal UI framework for Swift
//  DialogDrag.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Dialog Drag

/// Makes a presented dialog draggable by its title bar and border, and optionally
/// resizable by dragging its bottom/right borders or bottom-right corner.
///
/// Shared by the modal/sheet and alert presentation hosts. A dialog is centred
/// by the compositor; this adds a persisted `(x, y)` offset that the user can
/// change by dragging the dialog's title row or border. ``OverlayLayer/placed(maxWidth:maxHeight:)``
/// applies that offset as a post-centre delta and clamps it so the whole dialog
/// stays on screen.
///
/// The grab region is only the title row and the border frame — the interior is
/// left free so the dialog's own controls still receive their clicks.
///
/// A sheet is moved and resized from the keyboard too, through two focus stops
/// after its content (`DialogDrag+Keyboard.swift`); an alert is not.
@MainActor
enum DialogDrag {
    /// Wires the dialog `buffer`'s title/border cells as a drag handle and
    /// returns the current offset to feed into the centred ``OverlayLayer``.
    /// Returns `(0, 0)` while measuring or when no dispatcher/state is available.
    ///
    /// With `keyStops`, the dialog's keyboard route as well: a Resize stop
    /// (where it is `resizable`) and a Move stop, registered after its
    /// content, which has drawn (``registerKeyStops(_:handler:resizes:context:)``).
    @MainActor
    static func offset(
        for buffer: inout FrameBuffer,
        context: RenderContext,
        propertyIndex: Int,
        resizable: Bool = false,
        keyStops: KeyStops? = nil
    ) -> (x: Int, y: Int) {
        guard !context.isMeasuring, let stateStorage = context.stateStorage else {
            return (0, 0)
        }
        let box: StateBox<_DialogDragHandler> = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: propertyIndex),
            default: _DialogDragHandler())
        let handler = box.value
        handler.currentWidth = buffer.width
        handler.currentHeight = buffer.height
        // What the keys step within, as a drag does (`appendGrabRegions`).
        handler.screenWidth = context.environment.terminalWidth
        handler.screenHeight = context.environment.overlayContentHeight
        // A one-row dialog has no bottom border to grab apart from its title:
        // it moves, and does not resize.
        let resizes = resizable && buffer.height > 1

        if !context.environment.isEnabled {
            handler.isHovered = false
        } else if let mouseDispatcher = context.environment.mouseEventDispatcher {
            // Clicks claim the press; drag reporting moves the dialog.
            mouseDispatcher.requestFeature(.clicks, in: context)
            mouseDispatcher.requestFeature(.drag, in: context)
            if resizable {
                mouseDispatcher.requestFeature(.motion, in: context)
            }
            appendGrabRegions(
                to: &buffer, handler: handler, resizable: resizable, context: context)
        }

        // Where the dialog can stand on this screen: OverlayLayer.placed()
        // clamps precisely, and the terminal size is a safe bound for it. The
        // stored offset keeps where the person put the dialog, so a terminal
        // shrunk and grown again puts it back; trimming it here every frame
        // centred a moved sheet for good after one small frame (resize hunt,
        // 2026-12-01). A grab or a key steps from what is shown instead, and a
        // drag's end trims its overshoot (`clampToShown()`), so no dead zone
        // is left past an edge.
        let shown = handler.clampedOffset(
            dialogWidth: buffer.width, dialogHeight: buffer.height,
            screenWidth: context.environment.terminalWidth,
            screenHeight: context.environment.terminalHeight)

        let focused = keyStops.flatMap {
            registerKeyStops($0, handler: handler, resizes: resizes, context: context)
        }
        var surfaceContext = context
        surfaceContext.environment.surfaceBackground = nil
        let boxed = isBoxed(buffer)
        if let focused, !boxed {
            // Plain content, with neither a border nor grips to show it in.
            breatheEdges(of: &buffer, for: focused, resizes: resizes, context: surfaceContext)
        } else if focused == .move {
            // Moving, the border breathes; the grips, drawn over it, keep
            // their own ink.
            breatheBorder(of: &buffer, environment: surfaceContext.environment)
        }
        if resizes, boxed, buffer.width > 0 {
            drawGrips(
                into: &buffer, isFocused: focused == .resize, isHovered: handler.isHovered, context: surfaceContext)
        }

        return shown
    }

    /// Resets a dialog's drag offset, if it has one. Called on the dismissed
    /// render path so a re-presented dialog opens centred rather than where it
    /// was last dragged.
    ///
    /// Looks the handler up rather than making it: only a dialog that was
    /// presented has an offset to reset. Made here, a dismissed dialog's
    /// handler was made on every frame and dropped at the end of each, since
    /// nothing marks a dismissed presenter's identity, so the state storage
    /// never saw a pass that stored nothing and its prune walked every value
    /// on every frame (`PruneWitness`). The handler a dismissal leaves is
    /// reset on the frame after it and dropped at that frame's end; under a
    /// retained subtree (a `List` row) it is kept, and reset again on each
    /// dismissed frame, to no further effect.
    static func reset(context: RenderContext, propertyIndex: Int) {
        guard !context.isMeasuring,
            let box: StateBox<_DialogDragHandler> = context.stateStorage?.existingStorage(
                for: StateStorage.StateKey(identity: context.identity, propertyIndex: propertyIndex))
        else { return }
        box.value.reset()
    }

    /// Draws a resizable dialog's grips — the ones `.userResizable` draws
    /// (``BorderGrip/drawResizeGrips(into:axes:isFocused:isHovered:environment:)``):
    /// the corner, and a handle in the middle of the bottom and right edges —
    /// on a dialog that draws a box (``isBoxed(_:)``), so plain content keeps
    /// its text.
    private static func drawGrips(
        into buffer: inout FrameBuffer, isFocused: Bool, isHovered: Bool, context: RenderContext
    ) {
        BorderGrip.drawResizeGrips(
            into: &buffer, axes: .all, isFocused: isFocused, isHovered: isHovered,
            environment: context.environment)
    }

    /// Registers the grab handle — the title row plus the left/right/bottom
    /// border cells, pointing at either the move handler or dedicated edge/corner resize handlers.
    ///
    /// The regions are registered *before* the dialog's own controls (the
    /// existing regions), so the dispatcher's innermost-first (last-registered)
    /// order lets any actual control win: the frame is draggable everywhere a
    /// control is NOT. This matters for `.modal` / `.sheet`, which take
    /// arbitrary content whose controls can sit on row 0, the last row, or an
    /// edge column (a bordered Dialog/Alert keeps those clear, but plain content
    /// need not).
    private static func appendGrabRegions(
        to buffer: inout FrameBuffer,
        handler: _DialogDragHandler,
        resizable: Bool,
        context: RenderContext
    ) {
        guard let mouseDispatcher = context.environment.mouseEventDispatcher else { return }
        let width = buffer.width
        let height = buffer.height
        guard width > 0, height > 0 else { return }

        let screenWidth = context.environment.terminalWidth
        let screenHeight = context.environment.overlayContentHeight

        func register(mode: _DialogDragHandler.DragMode, shape: PointerShape? = nil) -> HitTestRegion.HandlerID {
            let id = mouseDispatcher.register(in: context) { [weak handler] event in
                guard let handler else { return false }
                switch event.phase {
                case .entered:
                    if mode != .move { handler.isHovered = true }
                    return true
                case .exited:
                    if mode != .move { handler.isHovered = false }
                    return true
                case .pressed where event.button == .left:
                    handler.beginDrag(mode: mode, atX: event.x, y: event.y)
                    return true
                case .dragged:
                    handler.updateDrag(
                        toX: event.x, y: event.y,
                        screenWidth: screenWidth,
                        screenHeight: screenHeight)
                    return true
                case .released where event.button == .left:
                    handler.endDrag()
                    return true
                default:
                    return false
                }
            }
            if let shape {
                mouseDispatcher.fileControlPointerShape(shape, for: id, in: context)
            }
            return id
        }

        if !resizable || height <= 1 {
            let moveID = register(mode: .move)
            var grab = [
                HitTestRegion(offsetX: 0, offsetY: 0, width: width, height: 1, handlerID: moveID)  // title row
            ]
            if height > 1 {
                grab.append(
                    HitTestRegion(offsetX: 0, offsetY: height - 1, width: width, height: 1, handlerID: moveID))
                grab.append(
                    HitTestRegion(offsetX: 0, offsetY: 0, width: 1, height: height, handlerID: moveID))
                grab.append(
                    HitTestRegion(offsetX: width - 1, offsetY: 0, width: 1, height: height, handlerID: moveID))
            }
            buffer.hitTestRegions.insert(contentsOf: grab, at: 0)
            return
        }

        let moveID = register(mode: .move)
        let resizeHeightID = register(mode: .resizeHeight, shape: .rowResize)
        let resizeWidthID = register(mode: .resizeWidth, shape: .columnResize)
        let resizeBothID = register(mode: .resizeBoth, shape: .resizeNorthWestSouthEast)

        let cornerSize = min(2, min(width, height))
        let grab = [
            HitTestRegion(offsetX: 0, offsetY: 0, width: width, height: 1, handlerID: moveID),  // title row
            HitTestRegion(offsetX: 0, offsetY: 0, width: 1, height: height, handlerID: moveID),  // left border
            HitTestRegion(offsetX: 0, offsetY: height - 1, width: width, height: 1, handlerID: resizeHeightID),  // bottom
            HitTestRegion(offsetX: width - 1, offsetY: 0, width: 1, height: height, handlerID: resizeWidthID),  // right
            HitTestRegion(
                offsetX: width - cornerSize, offsetY: height - cornerSize,
                width: cornerSize, height: cornerSize,
                handlerID: resizeBothID)  // bottom-right corner
        ]
        buffer.hitTestRegions.insert(contentsOf: grab, at: 0)
    }
}

/// Persisted drag state for a presented dialog: the current offset from centre,
/// plus the press anchor while a drag is in progress. Mirrors the shape of
/// ``_SplitDividerHandler``.
///
/// During a drag the dispatcher delivers coordinates localised to the press
/// region's origin, so the delta to apply is the difference between the current
/// localised coordinate and the one recorded at press time.
package final class _DialogDragHandler {
    package enum DragMode: Sendable {
        case move
        case resizeWidth
        case resizeHeight
        case resizeBoth
    }

    package private(set) var offsetX = 0
    package private(set) var offsetY = 0

    package private(set) var userWidth: Int?
    package private(set) var userHeight: Int?

    package var currentWidth = 0
    package var currentHeight = 0
    package var isHovered = false

    /// The room the dialog is placed in, as of its last frame: what a key's
    /// step is kept within, as a drag's is.
    package var screenWidth = Int.max
    package var screenHeight = Int.max

    /// Whether the user put the dialog back at its own size
    /// (``resetSize()``) and has not resized it since: the presenter then
    /// sizes it as its content does, rather than at a persisted size.
    package private(set) var isSizeReset = false

    package var onResize: ((Int?, Int?) -> Void)?

    /// Told when the user puts the dialog back at its own size, so a size
    /// saved for it can go. Separate from ``onResize``, whose `nil` means "this
    /// axis was never set", not "unset it".
    package var onResetSize: (() -> Void)?

    private var pressLocalX = 0
    private var pressLocalY = 0
    private var pressOffsetX = 0
    private var pressOffsetY = 0
    private var pressWidth = 0
    private var pressHeight = 0
    /// The sizes the user had set when the press began: what a drag that
    /// has nowhere smaller to go leaves in place (``updatedDimension``).
    private var pressUserWidth: Int?
    private var pressUserHeight: Int?
    private var dragMode: DragMode = .move
    private var isDragging = false
    private var didResize = false

    package static let minWidth = 16
    package static let minHeight = 4

    package func setUserWidth(_ width: Int?) {
        userWidth = width
    }

    package func setUserHeight(_ height: Int?) {
        userHeight = height
    }

    /// Records the press point (region-local) and the offset at that moment.
    package func beginDrag(mode: DragMode, atX x: Int, y: Int) {
        clampToShown()
        isDragging = true
        didResize = false
        pressLocalX = x
        pressLocalY = y
        pressOffsetX = offsetX
        pressOffsetY = offsetY
        pressWidth = currentWidth > 0 ? currentWidth : (userWidth ?? 0)
        pressHeight = currentHeight > 0 ? currentHeight : (userHeight ?? 0)
        (pressUserWidth, pressUserHeight) = (userWidth, userHeight)
        dragMode = mode
    }

    /// Calculates the updated dimension and offset for a single axis during a resize drag.
    /// When the dialog was centred (`pressOffset == 0`), the resize applies symmetrically
    /// to both sides (changing the dimension by `2 * pressDelta`) while remaining centred (`offset = 0`).
    /// When off-centre (`pressOffset != 0`), the opposite edge remains anchored in place on screen.
    ///
    /// A dialog drawn smaller than the minimum (a sheet of a line or two of
    /// text) has no smaller size to step to: a step inward, or none, leaves
    /// the dimension the user had set, `kept`, and the offset as they were.
    /// Held up to the minimum, the key for narrower made such a sheet wider.
    func updatedDimension(
        pressDelta: Int,
        pressDimension: Int,
        pressOffset: Int,
        minDimension: Int,
        screenDimension: Int,
        kept: Int?
    ) -> (dimension: Int?, offset: Int) {
        let minD = min(minDimension, screenDimension)
        if pressDelta <= 0, pressDimension < minD { return (kept, pressOffset) }
        if pressOffset == 0 {
            let targetD = min(max(minD, pressDimension + 2 * pressDelta), screenDimension)
            return (targetD, 0)
        } else {
            let targetD = min(max(minD, pressDimension + pressDelta), screenDimension)
            let pressCentre = max(0, screenDimension - pressDimension) / 2
            let targetCentre = max(0, screenDimension - targetD) / 2
            let targetOffset = pressOffset + (pressCentre - targetCentre)
            return (targetD, targetOffset)
        }
    }

    /// Applies the drag: either translates the dialog or resizes one or both dimensions.
    package func updateDrag(toX x: Int, y: Int, screenWidth: Int = Int.max, screenHeight: Int = Int.max) {
        guard isDragging else { return }
        switch dragMode {
        case .move:
            offsetX = pressOffsetX + (x - pressLocalX)
            offsetY = pressOffsetY + (y - pressLocalY)
        case .resizeWidth:
            didResize = true
            let (w, ox) = updatedDimension(
                pressDelta: x - pressLocalX,
                pressDimension: pressWidth,
                pressOffset: pressOffsetX,
                minDimension: Self.minWidth,
                screenDimension: screenWidth, kept: pressUserWidth)
            userWidth = w
            offsetX = ox
        case .resizeHeight:
            didResize = true
            let (h, oy) = updatedDimension(
                pressDelta: y - pressLocalY,
                pressDimension: pressHeight,
                pressOffset: pressOffsetY,
                minDimension: Self.minHeight,
                screenDimension: screenHeight, kept: pressUserHeight)
            userHeight = h
            offsetY = oy
        case .resizeBoth:
            didResize = true
            let (w, ox) = updatedDimension(
                pressDelta: x - pressLocalX,
                pressDimension: pressWidth,
                pressOffset: pressOffsetX,
                minDimension: Self.minWidth,
                screenDimension: screenWidth, kept: pressUserWidth)
            userWidth = w
            offsetX = ox

            let (h, oy) = updatedDimension(
                pressDelta: y - pressLocalY,
                pressDimension: pressHeight,
                pressOffset: pressOffsetY,
                minDimension: Self.minHeight,
                screenDimension: screenHeight, kept: pressUserHeight)
            userHeight = h
            offsetY = oy
        }
    }

    package func endDrag() {
        guard isDragging else { return }
        isDragging = false
        if dragMode != .move && didResize {
            isSizeReset = false
            switch dragMode {
            // The axis not dragged is reported only where the user has set it
            // before: its drawn size is the presentation's choice, perhaps cut
            // to a small terminal, and saved it would be the size next time in
            // a large one.
            case .resizeWidth:
                let finalW = userWidth ?? currentWidth
                userWidth = finalW
                onResize?(finalW, userHeight)
            case .resizeHeight:
                let finalH = userHeight ?? currentHeight
                userHeight = finalH
                onResize?(userWidth, finalH)
            case .resizeBoth:
                let finalW = userWidth ?? currentWidth
                let finalH = userHeight ?? currentHeight
                userWidth = finalW
                userHeight = finalH
                onResize?(finalW, finalH)
            case .move:
                break
            }
        }
        clampToShown()
        dragMode = .move
    }

    // MARK: The keys

    /// Resizes the dialog by a key's step, `width` and `height` cells, as a
    /// drag of its right or bottom border by as much does: about its centre
    /// while centred, its other edge anchored where moved off it, within the
    /// room it was last drawn in. Reports the size as a drag's end does.
    ///
    /// Steps from the size drawn, as a drag does, and moves that on, so a
    /// second key before the next frame steps from the first.
    package func resize(width: Int, height: Int) {
        clampToShown()
        if width != 0 {
            (userWidth, offsetX) = updatedDimension(
                pressDelta: width, pressDimension: currentWidth > 0 ? currentWidth : (userWidth ?? 0),
                pressOffset: offsetX, minDimension: Self.minWidth, screenDimension: screenWidth, kept: userWidth)
            currentWidth = userWidth ?? currentWidth
        }
        if height != 0 {
            (userHeight, offsetY) = updatedDimension(
                pressDelta: height, pressDimension: currentHeight > 0 ? currentHeight : (userHeight ?? 0),
                pressOffset: offsetY, minDimension: Self.minHeight, screenDimension: screenHeight, kept: userHeight)
            currentHeight = userHeight ?? currentHeight
        }
        isSizeReset = false
        onResize?(userWidth, userHeight)
    }

    /// Moves the dialog by a key's step, kept on screen.
    package func move(x: Int, y: Int) {
        clampToShown()
        offsetX += x
        offsetY += y
        clampToShown()
    }

    /// Puts the dialog back at its own size: no size the user set, and none a
    /// presenter persisted, which ``onResetSize`` is told to forget.
    package func resetSize() {
        userWidth = nil
        userHeight = nil
        isSizeReset = true
        onResetSize?()
    }

    /// Puts the dialog back in the middle of the screen.
    package func centre() {
        offsetX = 0
        offsetY = 0
    }

    /// Trims any user-requested size that overshot what the dialog itself
    /// accepted when offered `offeredWidth` / `offeredHeight` (such as
    /// `AlertPanel`'s 60-column ceiling), keeping an off-centre dialog's
    /// opposite edge anchored and eliminating dead steps when shrinking back.
    /// Does NOT clobber a saved size larger than the terminal (`drawnWidth ==
    /// offeredWidth`), so a persisted sheet recovers its saved dimensions when
    /// the terminal grows. Skipped mid-drag, which recomputes from its press
    /// anchor.
    package func clampOvershoot(
        drawnWidth: Int, offeredWidth: Int?, drawnHeight: Int?, offeredHeight: Int?
    ) {
        guard !isDragging else { return }
        if drawnWidth > 0, let offeredWidth, drawnWidth < offeredWidth, let uw = userWidth, uw > drawnWidth {
            if offsetX != 0, screenWidth < Int.max {
                let uwCentre = max(0, screenWidth - uw) / 2
                let drawnCentre = max(0, screenWidth - drawnWidth) / 2
                offsetX += uwCentre - drawnCentre
            }
            userWidth = drawnWidth
            currentWidth = drawnWidth
        }
        if let drawnHeight, drawnHeight > 0, let offeredHeight, drawnHeight < offeredHeight,
            let uh = userHeight, uh > drawnHeight
        {
            if offsetY != 0, screenHeight < Int.max {
                let uhCentre = max(0, screenHeight - uh) / 2
                let drawnCentre = max(0, screenHeight - drawnHeight) / 2
                offsetY += uhCentre - drawnCentre
            }
            userHeight = drawnHeight
            currentHeight = drawnHeight
        }
    }

    /// Trims the offset to the range that keeps the whole dialog on screen —
    /// the same range ``OverlayLayer/placed(maxWidth:maxHeight:)`` uses for
    /// display — so a hard overshoot past an edge doesn't leave a dead zone on
    /// the next grab. Idempotent, and never runs mid-computation of a drag (the
    /// drag recomputes from the press anchor each event).
    func clampOffset(dialogWidth: Int, dialogHeight: Int, screenWidth: Int, screenHeight: Int) {
        (offsetX, offsetY) = clampedOffset(
            dialogWidth: dialogWidth, dialogHeight: dialogHeight, screenWidth: screenWidth, screenHeight: screenHeight)
    }

    /// The offset trimmed to keep the whole dialog on a screen of this size,
    /// the stored one left as it is.
    func clampedOffset(dialogWidth: Int, dialogHeight: Int, screenWidth: Int, screenHeight: Int) -> (x: Int, y: Int) {
        (clampAxis(offsetX, dialog: dialogWidth, screen: screenWidth),
         clampAxis(offsetY, dialog: dialogHeight, screen: screenHeight))
    }

    /// Trims the offset to where the dialog was last drawn, as of its last
    /// frame: what a grab or a key steps from, so a step at a smaller terminal
    /// moves what is shown, and the end of a drag past an edge.
    private func clampToShown() {
        clampOffset(
            dialogWidth: currentWidth, dialogHeight: currentHeight, screenWidth: screenWidth,
            screenHeight: screenHeight)
    }

    /// Clamps a single axis so `centre + offset ∈ [0, screen − dialog]`, where
    /// `centre = (screen − dialog) / 2`.
    private func clampAxis(_ offset: Int, dialog: Int, screen: Int) -> Int {
        let span = max(0, screen - dialog)
        let centre = span / 2
        return min(max(offset, -centre), span - centre)
    }

    /// Recentres the dialog and clears user-requested size overrides.
    func reset() {
        isDragging = false
        didResize = false
        dragMode = .move
        offsetX = 0
        offsetY = 0
        userWidth = nil
        userHeight = nil
        isSizeReset = false
        isHovered = false
    }
}
