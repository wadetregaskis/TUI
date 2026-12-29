//  🖥️ TUI — A Terminal UI framework for Swift
//  DropdownMenuRenderer.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Drop-down Menu

/// The shared pop-up list machinery behind every drop-down menu in TUI —
/// the menu-style ``Picker``'s option list and a ``TextField``'s input
/// suggestions (``View/textInputSuggestions(_:)``).
///
/// Renders a bordered, vertically-windowed list of rows (options and
/// dividers) with the standard active-control affordances — a pulsing accent
/// highlight and border, plus a scrollbar when the rows overflow the overlay
/// budget — and wires the popup's mouse behaviour: hover moves the highlight
/// (the desktop drop-down model), a click activates a row, the wheel scrolls
/// the window freely, and left-clicks on chrome or empty area are consumed so
/// they never fall through to whatever sits behind the open menu.
///
/// The caller owns the control-specific state (highlight ordinal, open flag,
/// a `ScrollAxis` for the window) and attaches the returned buffer as an
/// ``OverlayLayer`` anchored beneath its collapsed control.
@MainActor
package enum DropdownMenu {
    /// The caret marking a control whose drop-down is closed (▾).
    package static let closedCaret = "\u{25BE}"

    /// The caret marking a control whose drop-down is open (▴).
    package static let openCaret = "\u{25B4}"

    /// The caret marking a menu row that opens a submenu (▸), where a row's
    /// key equivalent goes: the drop-down carets' family, pointing the way the
    /// submenu opens.
    static let submenuCaret = "\u{25B8}"

    /// The marker drawn beside a menu's current value (✓).
    package static let selectedMarker = "\u{2713}"

    /// The cells of ``selectedMarker``, one however it is spelled.
    package static let selectedMarkerWidth = 1

    /// One row of a drop-down menu.
    enum Row {
        /// A selectable option. The string is the row's interior text,
        /// already carrying its leading marker/padding; the renderer fits it
        /// to the menu width and applies the highlight background.
        ///
        /// `claims` is what that text owes the compositor, in row-local
        /// columns — 0 is the interior's first column, and `offsetY` is always
        /// 0 — because the producer knows which cells it painted in a faded
        /// colour and only the renderer knows where the row lands. It places
        /// them through the same window it draws the row with, as it already
        /// does for a divider's rule: a producer that worked out its own line
        /// number would be re-deriving the scroll window, and the two would
        /// part the first time one of them changed.
        case option(String, claims: [OpacityRegion])

        /// A horizontal rule between option groups. Never highlighted,
        /// hovered, or clickable.
        case divider

        /// A row that arrives ALREADY DRAWN — its own ANSI, its own highlight,
        /// its own foreground picked against that highlight.
        ///
        /// This is how a view-composed menu (`Menu`, `.contextMenu`) gets into
        /// the drop-down renderer without giving up being made of views. The
        /// renderer places it and must not repaint it: the highlight background
        /// is already on it, and re-applying one would sit UNDER a foreground
        /// that was chosen for a different backdrop.
        ///
        /// `isSelectable` is false for the rows that are not choices — a
        /// `Divider` the caller drew itself, a heading — which then get no
        /// hover and no click, exactly like ``divider``.
        case rendered(String, isSelectable: Bool)
    }

    /// The number of rows the popup can show at once: every row when they fit
    /// the overlay content area (minus the popup's own top/bottom border),
    /// and never fewer than one.
    ///
    /// Not floored at more than the area holds. It was floored at 4, "so a
    /// cramped terminal still shows a usable window", and in a cramped
    /// terminal that window was taller than the area: the compositor clamps an
    /// overlay to the area, so the window's last rows were cut off, and a
    /// highlight scrolled to the window's last row was out of sight.
    static func maxVisibleRows(rowCount: Int, context: RenderContext) -> Int {
        min(rowCount, max(1, context.environment.overlayContentHeight - 2))
    }

    /// Whether the popup overflows its window and therefore shows a scrollbar
    /// in its rightmost interior column.
    static func wantsScrollbar(rowCount: Int, context: RenderContext) -> Bool {
        rowCount > maxVisibleRows(rowCount: rowCount, context: context)
    }

    /// Collapses runs of adjacent dividers and drops leading/trailing ones,
    /// so conditional groups (e.g. a "recents" section that is sometimes
    /// empty) never leave a stray rule at the menu's edge.
    package static func normalizedEntries<Entry>(
        _ entries: [Entry], isDivider: (Entry) -> Bool
    ) -> [Entry] {
        var result: [Entry] = []
        for entry in entries {
            if isDivider(entry) {
                guard let last = result.last, !isDivider(last) else { continue }
            }
            result.append(entry)
        }
        while let last = result.last, isDivider(last) {
            result.removeLast()
        }
        return result
    }

    /// One choice of a row holding several side by side: its columns, from
    /// the content's first, and the number the pointer's calls name it by —
    /// one no row's index is.
    struct Cell {
        let offsetX: Int
        let width: Int
        let item: Int
    }

    /// Everything a control passes to ``popup(_:context:onHover:onActivate:)``.
    struct Configuration {
        /// The menu rows, options and dividers, in display order.
        let rows: [Row]

        /// The highlighted row index, or `nil` for none. Divider rows are
        /// never highlighted; the caller maps its option-ordinal highlight to
        /// a row index.
        let highlightedRow: Int?

        /// The popup's interior width (between the borders).
        let innerWidth: Int

        /// The caller-owned scroll state for the window; its extent and
        /// viewport are synced by the renderer.
        let scroll: ScrollAxis

        /// When `true`, the window scrolls (if needed) to keep
        /// `highlightedRow` visible — set after keyboard navigation moved the
        /// highlight. Wheel/scrollbar movement passes `false` so the window
        /// moves freely, as in a desktop drop-down.
        let followHighlight: Bool

        /// A stable identity for the scrollbar's held-button auto-repeat
        /// (unique per control).
        let autoRepeatToken: String

        /// Whether the popup files the screen-covering backdrop that closes it
        /// on a click outside (`attachDismissBackdrop`). A submenu does not:
        /// the menu it opened from has one already.
        var attachesBackdrop = true

        /// The highlighted item, whatever lines it takes: what tells that an
        /// arrow moved the highlight, at any width (``ChosenPosition``). A row
        /// is a line, and an item that wraps at a narrower menu takes more of
        /// them, so ``highlightedRow`` moves with the width. `nil` reads
        /// ``highlightedRow``, for a menu whose items are a line each.
        var highlightedItem: Int?

        /// What tells an arrow's move of the highlight from the width's.
        var highlightMark: Int? { highlightedItem ?? highlightedRow }

        /// The rows holding several choices side by side, by row index: each
        /// cell answers the pointer for itself, as its ``Cell/item``, where
        /// another row answers as its index.
        var cells: [Int: [Cell]] = [:]

        /// The lit cell's ``Cell/item``, or `nil` where no cell is lit.
        var highlightedCell: Int?

        /// The pointer's move count the rows wait to see pass before they
        /// answer it, for a menu the keyboard opened
        /// (`MenuHighlight.pointerStillSince(in:)`); `nil` for one they
        /// answer at once.
        var pointerStillSince: Int?

        /// The focus id of the control whose keys drive the menu, for one
        /// with no focus section of its own: where the focus follows the
        /// pointer, a move anywhere while the menu is open is a move onto that
        /// control, and none reaches what the menu covers
        /// (``MouseEventDispatcher/filePointerFocusName(_:for:in:)``). `nil`
        /// for a menu whose section says as much.
        var ownerFocusID: String?
    }

    /// How this frame's rows are windowed — one answer, worked out once and
    /// handed to everything that has to agree with it. Drawing the rows and
    /// placing their hit regions from separately-derived windows is how a menu
    /// ends up highlighting one row and activating another.
    private struct RowWindow {
        /// The row indices actually on screen.
        let visible: Range<Int>

        /// How many rows the popup can show at once — its interior height,
        /// which is also the height of the scrollbar column.
        let maxVisible: Int

        /// Whether the rows overflow the window, and so whether the rightmost
        /// interior column is the scrollbar's rather than content's.
        let wantsBar: Bool
    }

    /// Renders the bordered popup — windowed against the overlay budget, with
    /// a scrollbar when the rows overflow — and wires its mouse handlers.
    ///
    /// - Parameters:
    ///   - config: The rows, highlight, width, and scroll state.
    ///   - context: The current render context.
    ///   - onHover: Called with the row index when the cursor enters an
    ///     option row, or moves within one that is not lit — in a menu the
    ///     keyboard opened, only once the pointer has moved since
    ///     (``Configuration/pointerStillSince``).
    ///   - onActivate: Called with the row index when an option row is
    ///     clicked; answers whether that CHOSE something — which ends a
    ///     press-and-hold gesture, closing the menu — rather than opening a
    ///     submenu, which leaves it up.
    ///   - onDismiss: Called when the user clicks OUTSIDE the popup — close
    ///     the menu (the click itself is consumed, macOS-style) — and when a
    ///     press-and-hold is released anywhere that is not a row, the popup's
    ///     own chrome included.
    /// - Returns: The popup buffer, ready to attach as an ``OverlayLayer``.
    static func popup(
        _ config: Configuration,
        context: RenderContext,
        onHover: @escaping (Int) -> Void,
        onActivate: @escaping (Int) -> Bool,
        onDismiss: @escaping () -> Void
    ) -> FrameBuffer {
        let rows = config.rows
        let scroll = config.scroll
        let maxVisible = maxVisibleRows(rowCount: rows.count, context: context)

        // A window that changed size, or rows that changed in number — a
        // terminal resized under an open menu, a suggestion list refiltered —
        // leave the offset a valid number that now means something else, and
        // the highlighted row can end up out of the window with nothing to
        // bring it back: Return then chose a row nobody could see. So a
        // re-layout follows the highlight as a keyboard move does, as little
        // as it must; a wheel peek at an unchanged layout is left alone.
        let relaidOut = scroll.viewportHeight != maxVisible || scroll.extent != rows.count
        scroll.extent = rows.count
        scroll.viewportHeight = maxVisible
        scroll.wheelEdgeHold.adopt(context.environment)
        // From the rows the person left the menu at, where a smaller window
        // forced others while it followed the highlight and this one is laid
        // out at another size: a terminal shrunk and grown again shows them
        // (`Scroll anchoring.md` §6).
        let current = HighlightedRowsChoice(offset: scroll.scrollOffset, highlighted: config.highlightMark)
        scroll.scrollOffset = scroll.chosenRows.position(at: maxVisible, from: current).offset
        if config.followHighlight || relaidOut, let highlightedRow = config.highlightedRow {
            // The follow margin keeps that many rows of context visible
            // beyond the highlight (see ScrollFollowMargin); the default
            // zero is the classic edge-triggered follow.
            let margin = context.environment.scrollFollowMargin
                .resolvedLines(viewportLines: maxVisible)
            var offset = scroll.scrollOffset
            if highlightedRow - margin < offset {
                offset = max(0, highlightedRow - margin)
            } else if highlightedRow + margin >= offset + maxVisible {
                offset = min(highlightedRow, highlightedRow + margin - maxVisible + 1)
            }
            scroll.scrollOffset = offset
        }
        scroll.clampScrollOffset()
        scroll.chosenRows.settle(HighlightedRowsChoice(offset: scroll.scrollOffset, highlighted: config.highlightMark))
        let scrollOffset = scroll.scrollOffset
        let window = RowWindow(
            visible: scrollOffset..<min(rows.count, scrollOffset + maxVisible),
            maxVisible: maxVisible,
            wantsBar: rows.count > maxVisible)
        let wantsBar = window.wantsBar

        let palette = context.environment.palette
        var bar: ClaimingColumn? =
            wantsBar
            ? ScrollbarRenderer.verticalScrollbar(
                height: maxVisible, extent: rows.count, viewport: maxVisible,
                offset: scrollOffset, arrows: context.environment.scrollbarArrows,
                proportional: context.environment.scrollbarProportionalThumb,
                // `track(in:)`, like every other bar — the raw quaternary
                // fails the groove floors on six palettes (5f63de4c).
                colors: ScrollbarColors.resting(in: palette, hoveredCell: scroll.liftedBarCell).spelled(context.textSpelling))
            : nil
        // One cell per row drawn — an unpainted space past the bar's end, as it
        // always was — so no claim is left over a row the popup does not have.
        bar?.fit(toCount: window.visible.count, field: nil)

        let drawn = animatedLines(
            rows: rows,
            highlightedRow: config.highlightedRow,
            visibleRange: window.visible,
            innerWidth: config.innerWidth,
            barCells: bar?.lines,
            context: context)
        var buffer = FrameBuffer(lines: drawn.lines)
        buffer.animatedCells = drawn.runs
        // The popup's chrome — the frame and the inset rules, in the border's colour,
        // the accent's breath. Both of that breath's ends are spent (`pulseEnds`,
        // §64), so every frame of it is at one alpha, and the claim taken from the
        // frame drawn is every frame's, in the breathing arm as in the still one. The
        // bytes are the opaque spelling: through `BorderRenderer.band`, and
        // `opaqueSpelling` directly for the inset rule.
        let borderColor = drawn.borderColor
        buffer.opacityRegions = BorderRenderer.opacityClaims(
            outerWidth: config.innerWidth + BorderRenderer.borderWidthOverhead,
            height: drawn.lines.count,
            style: context.environment.appearance.borderStyle, color: borderColor)
        // The inset separators, which are neither the frame nor a full-width
        // rule: they span the content column only, stopping short of a
        // scrollbar that is coloured by something else entirely.
        let ruleWidth = wantsBar ? max(1, config.innerWidth - 1) : config.innerWidth
        // Row `local` of the window is line `local + 1` — the same offset the
        // hit regions use, for the same reason: the top border is line 0.
        buffer.opacityRegions += window.visible.enumerated().compactMap { local, index in
            guard case .divider = rows[index] else { return nil }
            return OpacityRegion.claim(
                offsetX: 1, offsetY: local + 1, width: ruleWidth, height: 1,
                ink: borderColor)
        }
        // What the rows themselves owe — a selected option's marker, drawn in a
        // palette accent the user may have faded — placed from row-local columns
        // into the popup's, by the window resolved above. The rows are inside the
        // runs (every line is, since every line carries border cells), and this is
        // sound for the same reason the chrome's claim is: a marker's colour is the
        // same in every frame the breath replays, so one claim is true of them all.
        buffer.opacityRegions += window.visible.enumerated().flatMap { local, index -> [OpacityRegion] in
            guard case .option(_, let claims) = rows[index] else { return [] }
            return claims.map { $0.shifted(byX: 1, y: local + 1) }
        }
        // The scrollbar's claims, in both arms, like the chrome's: the bar does not
        // breathe — its colours are the same in every frame the runs replay — so its
        // claim is true of all of them. It sits in the
        // rightmost interior column, past the wall and the content `lines` fitted to
        // it, and its line 0 is the popup's row 1, under the top border.
        if let bar {
            buffer.opacityRegions += bar.claims(
                atColumn: 1 + max(1, config.innerWidth - 1), row: 1)
        }
        attachMouseHandlers(
            to: &buffer,
            config: config,
            window: window,
            context: context,
            onHover: onHover,
            onActivate: onActivate,
            onDismiss: onDismiss)

        // macOS behaviour: a click OUTSIDE an open menu closes it, and does
        // nothing else — the closing click is consumed. The popup carries a
        // screen-covering backdrop region: inserted FIRST, so every region
        // of the popup itself (rows, scrollbar) wins over it, while overlay
        // regions composite after the page's, so it still beats everything
        // underneath. The generous bounds cover any screen wherever the
        // popup is anchored (region containment is pure arithmetic; nothing
        // clips it to the buffer). Wheel events fall through — the page can
        // still scroll behind an open menu.
        if !context.isMeasuring, config.attachesBackdrop {
            attachDismissBackdrop(
                to: &buffer, context: context, ownerFocusID: config.ownerFocusID, onDismiss: onDismiss)
        }
        return buffer
    }

    /// Inserts the screen-covering region that dismisses an open menu on a press
    /// anywhere outside it, and spends the drags and release of a held gesture
    /// tracking outside it — closing the menu on that release.
    ///
    /// Inserted FIRST, so every region of the menu itself (rows, scrollbar) wins
    /// over it, while overlay regions composite after the page's, so it still
    /// beats everything underneath. It reaches a screen's width and height
    /// (``EnvironmentValues/terminalWidth``, ``EnvironmentValues/terminalHeight``)
    /// out from the menu on every side, so it covers the whole screen wherever
    /// on it the compositor places the menu — region containment is pure
    /// arithmetic, nothing clips it to the buffer. A fixed 8,192 cells square
    /// missed a press more than 4,096 columns from the menu on a screen wider
    /// than that, which reached the page under the open menu. Wheel events fall
    /// through, so the page can still scroll behind an open menu.
    ///
    /// Shared by every menu presentation: the `Picker` drop-down and the combo
    /// box get it from `popup(_:)` above, and `MenuPopover.present` calls it
    /// directly for a pull-down `Menu` and `.contextMenu`.
    ///
    /// `spendsClicksInside` files a second region, over the surface's own
    /// cells, that spends what nothing on it took — see
    /// `attachSurfaceCatcher(to:dispatcher:context:)`.
    ///
    /// `passThrough`, where given, hears every event the backdrop does first,
    /// in SCREEN coordinates (not the backdrop's own, which start wherever the
    /// compositor put the menu), and keeps the event if it answers `true`: a
    /// menu bar's menu is how the bar's titles, under the backdrop, still
    /// follow the pointer (``MenuBackdropPassThrough``).
    ///
    /// `ownerFocusID` is ``Configuration/ownerFocusID``.
    @MainActor
    package static func attachDismissBackdrop(
        to buffer: inout FrameBuffer, context: RenderContext, spendsClicksInside: Bool = false,
        ownerFocusID: String? = nil, passThrough: MenuBackdropPassThrough? = nil, onDismiss: @escaping () -> Void
    ) {
        guard let dispatcher = context.environment.mouseEventDispatcher else { return }
        if spendsClicksInside { attachSurfaceCatcher(to: &buffer, dispatcher: dispatcher, context: context) }
        // The backdrop's own id, for its place on the screen: filled once it
        // is registered, which is after the handler is made.
        let ownID = HandlerIDBox()
        // Weak: the dispatcher holds this handler (see `Button`'s).
        let dismissID = dispatcher.register(in: context) { [weak dispatcher] event in
            if let passThrough, let dispatcher, let id = ownID.id, let origin = dispatcher.regionOffset(for: id),
                passThrough.handle(dispatcher.localize(event, byOffsetX: -origin.x, offsetY: -origin.y))
            {
                return true
            }
            switch event.phase {
            case .pressed where event.button == .right:
                // macOS: a right-click outside an open menu closes it AND is
                // still handled by whatever it landed on — right-clicking a
                // second context-menu target closes the first menu and opens
                // that one, in the one gesture. Declining lets the press bubble
                // to the region underneath (the dispatcher already bubbles a
                // declined right-click, which is how a `.contextMenu` on a
                // container catches a click on a child).
                onDismiss()
                return false
            case .pressed where !event.button.isWheel:
                // A LEFT click is spent entirely on closing the menu.
                onDismiss()
                return true
            case .dragged where !event.button.isWheel:
                // A press-and-HOLD tracking outside the menu: the gesture is
                // the menu's — every press the page took is captured, so a
                // drag that is hit-tested at all was handed off by the press
                // that opened the menu. Passed on, it reached whatever lies
                // under the backdrop, which never saw a press: a `.draggable`
                // began a drag-and-drop session that the release, eaten
                // below, never ended.
                return true
            case .released where !event.button.isWheel:
                // The end of a press-and-HOLD, away from every row: the user
                // tracked out of the menu and let go, which is how a Mac menu is
                // dismissed without choosing. A release that did not move is the
                // sticky click's — the menu stays up to be picked from.
                if dispatcher?.endsHeldGesture(event) == true { onDismiss() }
                // Eaten either way: a context menu opens on the PRESS, so by the
                // time its release arrives the gesture is spent, and letting it
                // bubble would deliver a release nobody pressed for to the page
                // beneath.
                return true
            default:
                return false
            }
        }
        ownID.id = dismissID
        if let ownerFocusID { dispatcher.filePointerFocusName(ownerFocusID, for: dismissID, in: context) }
        let screenWidth = max(1, context.environment.terminalWidth)
        let screenHeight = max(1, context.environment.terminalHeight)
        buffer.hitTestRegions.insert(
            HitTestRegion(
                offsetX: -screenWidth, offsetY: -screenHeight, width: 2 * screenWidth, height: 2 * screenHeight,
                handlerID: dismissID),
            at: 0)
    }

    /// The backdrop's handler id, which its own handler reads once it has one.
    private final class HandlerIDBox {
        var id: HitTestRegion.HandlerID?
    }

    /// Inserts a region over the surface's own cells that takes every press,
    /// release, drag and wheel tick nothing on the surface took — so a click on
    /// a cell of it that no control answers is spent there, as a click inside a
    /// macOS popover is, rather than falling through to the dismiss backdrop
    /// and closing it.
    ///
    /// A surface whose content is arbitrary views needs this; a menu does not,
    /// its popup already filing a region over its whole box for its chrome and
    /// its wheel (`attachMouseHandlers`). Without it a popover closed on a
    /// click on its text, on its border, or on a disabled button (which files
    /// no region of its own), and a right-click there closed it AND reached
    /// whatever the page had under it.
    ///
    /// Motion passes: the pointer's hover is not a click.
    ///
    /// Inserted first, then the backdrop in front of it: under the surface's
    /// own regions, over the backdrop.
    @MainActor
    private static func attachSurfaceCatcher(
        to buffer: inout FrameBuffer, dispatcher: MouseEventDispatcher, context: RenderContext
    ) {
        guard buffer.width > 0, buffer.height > 0 else { return }
        let catcherID = dispatcher.register(in: context) { event in
            switch event.phase {
            case .pressed, .released, .dragged, .scrolled: true
            case .moved, .entered, .exited: false
            }
        }
        buffer.hitTestRegions.insert(
            HitTestRegion(
                offsetX: 0, offsetY: 0, width: buffer.width, height: buffer.height, handlerID: catcherID),
            at: 0)
    }

    /// One option row's mouse handler: hover on the way past, and the choice on
    /// the way up.
    ///
    /// Its own function because the popup's handler wiring is otherwise long
    /// enough to hide it, and because the release case answers three separate
    /// questions (was this the opening click, is this a choice, does the menu
    /// close) that read better with nothing else around them.
    @MainActor
    private static func rowHandler(
        index: Int,
        context: RenderContext,
        onWheel: @escaping (MouseEvent) -> Bool,
        tracks: @escaping (MouseButton) -> Bool,
        mouseDispatcher: MouseEventDispatcher,
        pointerOver: @escaping (_ row: Int, _ within: Bool) -> Bool,
        onActivate: @escaping (Int) -> Bool,
        onDismiss: @escaping () -> Void
    ) -> HitTestRegion.HandlerID {
        // Filed per OPTION, not per visible slot: a row scrolled into a cell is
        // another control there, which is how the dispatcher knows a key that
        // scrolled a held menu put a different option under the pointer
        // (`MouseEventDispatcher.redeliverHeldDrag()`).
        let rowContext = context.withChildIdentity(type: Row.self, index: index)
        // Weak: the dispatcher holds this handler (see `Button`'s).
        return mouseDispatcher.register(in: rowContext) { [weak mouseDispatcher] event in
            if onWheel(event) { return true }
            switch event.phase {
            case .entered:
                // Hover follows the cursor across the popup: whichever
                // option row is under the cursor becomes highlighted.
                return pointerOver(index, false)
            case .moved:
                // And within a row, where it is not the one lit: a menu the
                // keyboard opened under a resting pointer, which the hover
                // entered unheeded, is taken by the pointer's first move.
                return pointerOver(index, true)
            case .exited:
                // Leave the highlight where it is when the cursor leaves.
                return true
            case .dragged where tracks(event.button):
                // The same thing with the button held — a Mac menu tracks
                // press-and-hold, and a terminal reports a held move as a
                // DRAG, not as motion, so `.entered` never fires for it.
                _ = pointerOver(index, false)
                return true
            case .pressed where tracks(event.button):
                // The press is not the commitment — the release is. Handing
                // the rest of the gesture back to live hit-testing
                // (``MouseEventDispatcher/handOffGesture()``) is what lets
                // you press one row, slide onto another and get the one you
                // let go on; drag capture would send every later event back
                // to the row you started on, so sliding off the menu
                // entirely would still have run it.
                mouseDispatcher?.handOffGesture()
                return true
            case .released where tracks(event.button):
                // Not every release over a row is a choice. A menu tall
                // enough is placed OVER the control that opened it — a Mac
                // pop-up button's menu covers it deliberately — so the
                // release ending the opening click lands on a row it was
                // never aimed at. That click is spent on opening the menu;
                // consumed here, it leaves the menu up to be picked from.
                guard mouseDispatcher?.endsPopupOpeningClick(event) != true else { return true }
                let endsHold = mouseDispatcher?.endsHeldGesture(event) ?? false
                // A release on a row that opens a submenu opens it, and the
                // menu stays up for it, held gesture or not.
                let chose = onActivate(index)
                // A press-and-HOLD ends here whatever the item's
                // `.menuActionDismissBehavior` says. That modifier keeps a
                // menu of settings up so more than one can be flipped —
                // with CLICKS, which the menu is still there to receive.
                // A held gesture has no such second act: the button is up,
                // the tracking session that opened the menu is over, and
                // leaving it on screen strands it in a state its own
                // gesture no longer supports. macOS does not arbitrate this
                // for us, because it has no stay-open menus to arbitrate:
                // SwiftUI's `MenuActionDismissBehavior.disabled` is
                // `@available(macOS, unavailable)`, and AppKit's tracking
                // model ends every menu session on the mouse-up.
                if endsHold, chose { onDismiss() }
                return true
            default:
                return false
            }
        }
    }

    // MARK: - Line drawing

    /// The two pairs of ends an open popup breathes between.
    ///
    /// Both pairs in one place because both are read together, once per render,
    /// and neither depends on the frame: the highlighted row's background
    /// pulses between a dim and a bright accent — the same affordance ``List``
    /// uses for its focused row, so the arrow keys and Enter visibly drive the
    /// menu rather than whatever sits behind it — and the border echoes that
    /// pulse at lower intensity so the popup's frame reads as part of the same
    /// active control.
    static func pulseEnds(
        palette: any Palette
    ) -> (highlight: (dim: Color, bright: Color), border: (dim: Color, bright: Color)) {
        (
            // A highlight is a FILL with a label on it, which is what
            // `accentFillPulse` means — and asking for the pair keeps both ends
            // agreeing about a translucent accent (§21).
            highlight: palette.accentFillPulse(),
            // The border's pair through `breathEnds`, for the same reason. A dim end
            // composited over the page beside a bright end that kept a faded accent's
            // alpha breathed between two alphas, and no one claim could describe it
            // (§64).
            border: palette.accent.breathEnds(
                dimmedTo: ViewConstants.focusBorderDim, over: palette.background)
        )
    }

    // See Documentation/Colour and styling/Opacity as composition.md §79.
    /// The colour a still highlight fills with, or `nil` for one that fills with no
    /// colour of its own.
    ///
    /// A `.pulse` takes its bright end, which is what such a breath holds anyway
    /// wherever it cannot be measured.
    private static func fillColor(_ highlight: HighlightFill) -> Color? {
        switch highlight {
        case .fill(let color): return color
        case .pulse(_, let bright): return bright
        case .reversed: return nil
        case .reversingPulse: return fillColor(highlight.stillFill)
        }
    }

    /// `content` — a row's interior, already fitted to its column — painted as
    /// `highlight` says.
    ///
    /// A fill is a persistent background, left in force to the end of what it is given.
    /// A reversal states the palette's ink and page beside an SGR 7 and restates both
    /// after every reset inside the row, because a bare 7 exchanges the colours IN
    /// FORCE, which after a reset are the terminal's own rather than the palette's —
    /// see `ANSIRenderer.applyPersistentReverse(_:ink:field:)`. Both sides are stated
    /// opaque, as every reversal is, so a reversed row claims nothing of its own.
    private static func paint(_ content: String, with highlight: HighlightFill, _ reversal: Reversal) -> String {
        guard case .reversed(let ink, let field) = highlight else {
            return content.withPersistentBackground(fillColor(highlight))
        }
        switch reversal {
        case .exchanging:
            return ANSIRenderer.applyPersistentReverse(content, ink: ink.opaqueSpelling, field: field.opaqueSpelling)
        case .pageColoured(let bold):
            return ANSIRenderer.applyReversedPair(content, ink: ink.opaqueSpelling, field: field.opaqueSpelling, bold: bold)
        }
    }

    /// How a reversed highlight treats the row's own colours: exchanged cell by cell
    /// (a still reversal, where the tint cannot be measured), or dropped, the whole row
    /// the text's colour with its content in the page's — a frame of a breath that runs
    /// into reverse video, bold where it breathes by weight
    /// (`RowBackground.reversingEnds(of:)`), as a list's cursor row draws it.
    private enum Reversal: Equatable {
        case exchanging
        case pageColoured(bold: Bool)
    }

    /// Draws the bordered popup lines for the visible window, at one point of
    /// the focus pulse.
    ///
    /// Everything a popup draws moves: the highlighted row's background, and
    /// the border echoing it at lower intensity. So rather than pick apart
    /// which cells those are, ``animatedLines`` calls this once per point of
    /// the cycle and hands the loop one run per line — the frames are then
    /// literally what this renderer produces, which is the strongest form the
    /// "a run must match the cells that were drawn" rule can take.
    ///
    /// The two moving colours arrive already resolved rather than being
    /// derived here from a `SelectionEmphasis`. Resolving them here meant two
    /// pulse ramps built per frame — 32 per open menu — for two ramps that are
    /// the same on every frame; ``pulseEnds(palette:)`` and
    /// `SelectionEmphasisCycle.colors(dim:bright:)` now build each one once.
    private static func lines(
        rows: [Row],
        highlightedRow: Int?,
        visibleRange: Range<Int>,
        innerWidth: Int,
        barCells: [String]?,
        highlight: HighlightFill,
        reversal: Reversal = .exchanging,
        borderColor: Color,
        context: RenderContext
    ) -> [String] {
        let borderStyle = context.environment.appearance.borderStyle

        var lines: [String] = [
            BorderRenderer.standardTopBorder(
                style: borderStyle, innerWidth: innerWidth, color: borderColor)
        ]

        // When a scrollbar is shown it takes the rightmost interior column, so
        // content fits the remaining width and each row is composed manually
        // (border + content + bar cell + border).
        let walls = BorderRenderer.walls(style: borderStyle, color: borderColor)
        let contentInner = barCells == nil ? innerWidth : max(1, innerWidth - 1)

        for (local, index) in visibleRange.enumerated() {
            switch rows[index] {
            case .divider:
                // An inset rule (no T-junctions): it spans the content area
                // but not the scrollbar column, macOS-menu-separator style.
                let rule = ANSIRenderer.colorize(
                    String(repeating: borderStyle.horizontal, count: contentInner),
                    foreground: borderColor.opaqueSpelling)
                if let barCells {
                    let cell = local < barCells.count ? barCells[local] : " "
                    lines.append(walls.left + rule + cell + walls.right)
                } else {
                    lines.append(walls.left + rule + walls.right)
                }
            case .rendered(let content, _):
                // Already painted — fitted to the content column and placed,
                // never re-styled. See ``Row/rendered(_:isSelectable:)``.
                let fitted = fit(content, to: contentInner)
                if let barCells {
                    let cell = local < barCells.count ? barCells[local] : " "
                    lines.append(walls.left + fitted + ANSIRenderer.reset + cell + walls.right)
                } else {
                    lines.append(walls.left + fitted + ANSIRenderer.reset + walls.right)
                }
            case .option(let content, _):
                let fill = index == highlightedRow ? highlight : nil
                if let barCells {
                    let fitted = fit(content, to: contentInner)
                    let styled = fill.map { paint(fitted, with: $0, reversal) } ?? fitted
                    let cell = local < barCells.count ? barCells[local] : " "
                    lines.append(
                        walls.left + styled + ANSIRenderer.reset + cell + walls.right)
                } else if case .reversed? = fill {
                    // A reversal must cover the row's own cells and not the walls either
                    // side of them, and `standardContentLine`'s fill is a persistent
                    // BACKGROUND, which has no reverse twin. So the interior is fitted
                    // and reversed here, and the helper only frames what it is handed.
                    lines.append(
                        BorderRenderer.standardContentLine(
                            content: paint(fit(content, to: innerWidth), with: highlight, reversal),
                            innerWidth: innerWidth,
                            style: borderStyle,
                            color: borderColor))
                } else {
                    lines.append(
                        BorderRenderer.standardContentLine(
                            content: content,
                            innerWidth: innerWidth,
                            style: borderStyle,
                            color: borderColor,
                            backgroundColor: fill.flatMap(fillColor)))
                }
            }
        }

        lines.append(
            BorderRenderer.standardBottomBorder(
                style: borderStyle, innerWidth: innerWidth, color: borderColor))
        return lines
    }

    /// Told of each time the popup's lines are drawn, while a task binds it: the
    /// test seam that counts them.
    @TaskLocal package static var drawingReporter: TaskLocalReporter<Void>?

    /// The popup's lines, plus the runs that let the loop breathe them.
    ///
    /// The whole popup is redrawn for each different look the cycle has — the
    /// row contents are already-rendered strings and this only re-assembles
    /// them — and every line gets a run, because every line carries border
    /// cells and so every line moves.
    @MainActor
    private static func animatedLines(
        rows: [Row],
        highlightedRow: Int?,
        visibleRange: Range<Int>,
        innerWidth: Int,
        barCells: [String]?,
        context: RenderContext
    ) -> (lines: [String], runs: [AnimatedCellRun], borderColor: Color) {
        func draw(_ highlight: (fill: HighlightFill, reversal: Reversal), _ border: Color) -> [String] {
            drawingReporter?()
            return lines(
                rows: rows, highlightedRow: highlightedRow, visibleRange: visibleRange,
                innerWidth: innerWidth, barCells: barCells,
                highlight: highlight.fill, reversal: highlight.reversal, borderColor: border, context: context)
        }
        // The cycle, not the live phase: reading the phase marks the frame as
        // having consulted the clock, and an open menu would then re-render the
        // entire page behind it ~20 times a second.
        let cycle = context.environment.selectionEmphasis.cycle(true)
        // Two colour tracks, each from ONE ramp: the highlight and the border
        // fade between different pairs of ends, but both pairs are fixed for
        // the whole cycle.
        let palette = context.environment.palette
        let ends = Self.pulseEnds(palette: palette)
        // What the highlighted row paints at each point of the cycle: the accent's tint,
        // or — where that tint cannot be measured — reverse video over the palette's own
        // pair, which is the same at every point, so the row is steady and its run is
        // dropped below (`Documentation/Colour and styling/Opacity as composition.md` §88). And where the
        // window has lost the terminal's focus, the still tint a `List` gives a
        // selection it does not hold the keys for: the row is still the one Return will
        // choose when the window comes back, so it stays, and it stops breathing. The
        // rule is the palette's, so a `Menu`'s rows and a list's cursor row agree.
        //
        // A breath with reverse video in it — at 16 colours where the palette's picks
        // run out, and without colour, by weight — takes its frames from the one answer
        // a list's cursor row draws from.
        let emphasis = palette.highlightedRowFill(appearsActive: context.environment.appearsActive, reversing: true)
        func frame(_ paint: RowBackground.Paint) -> (fill: HighlightFill, reversal: Reversal) {
            switch paint {
            case .fill(let colour): (.fill(colour), .exchanging)
            case .reversed(let ink, let field, let bold): (.reversed(ink: ink, field: field), .pageColoured(bold: bold))
            }
        }
        let highlights: [(fill: HighlightFill, reversal: Reversal)] =
            if let reversing = RowBackground.reversingEnds(of: emphasis), cycle.isAnimating {
                cycle.brightFrames().map { frame($0 ? reversing.bright : reversing.dim) }
            } else if case .pulse = emphasis {
                cycle.colors(dim: ends.highlight.dim, bright: ends.highlight.bright)
                    .map { (.fill($0), .exchanging) }
            } else {
                Array(repeating: (emphasis.stillFill, .exchanging), count: cycle.frames.count)
            }
        let borders = cycle.colors(dim: ends.border.dim, bright: ends.border.bright)
        // One alpha in every frame, or the chrome's claim — taken from the frame drawn —
        // would be wrong for the rest (§64).
        assert(
            borders.allSatisfy { $0.alpha == borders[0].alpha },
            "the popup border's breath disagrees about alpha (§29)")
        let step = cycle.step % max(1, cycle.frames.count)
        let drawn = draw(highlights[step], borders[step])
        guard cycle.isAnimating, !context.isMeasuring else {
            return (drawn, [], borders[step])
        }
        // A breath comes back the way it went, so most points of the cycle look as
        // another does: each different pair of colours is drawn once, and the first is
        // the one drawn above.
        var looks = [(highlight: highlights[step], border: borders[step], lines: drawn)]
        let perStep = zip(highlights, borders).map { highlight, border -> [String] in
            if let same = looks.first(where: { $0.border == border && $0.highlight == highlight }) { return same.lines }
            let lines = draw(highlight, border)
            looks.append((highlight, border, lines))
            return lines
        }
        let runs = drawn.indices.compactMap { row -> AnimatedCellRun? in
            let frames = perStep.map { $0[row] }
            let run = AnimatedCellRun(
                offsetX: 0, offsetY: row, width: drawn[row].strippedLength,
                frames: frames, frameTicks: cycle.frameTicks, clock: cycle.clock)
            // A divider or an unhighlighted row whose border happens to
            // quantise to one colour is a still picture; the loop drops those
            // anyway, and not emitting them keeps the buffer honest.
            return run.isAnimating ? run : nil
        }
        return (drawn, runs, borders[step])
    }

    // MARK: - Mouse wiring

    /// Emits the popup's hit-test regions: a wheel/click-catcher over the
    /// whole popup, the scrollbar (when shown), and one region per *visible*
    /// option row. Order matters under the dispatcher's reverse-iteration:
    /// the wheel catcher goes in first (lowest priority — it only catches the
    /// fall-through wheel and stray clicks), then the bar, then the rows
    /// (highest priority for their cells). Rows start at y=1 (after the top
    /// border). Divider rows get no region — clicks on them land in the
    /// catcher and are consumed.
    @MainActor
    private static func attachMouseHandlers(
        to buffer: inout FrameBuffer,
        config: Configuration,
        window: RowWindow,
        context: RenderContext,
        onHover: @escaping (Int) -> Void,
        onActivate: @escaping (Int) -> Bool,
        onDismiss: @escaping () -> Void
    ) {
        guard !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        else { return }
        // Hover-follows-cursor needs motion reports, and press-and-hold
        // tracking needs DRAG reports — a held move is reported as a drag, not
        // as motion. (The collapsed control usually asked for both already;
        // this is idempotent.)
        mouseDispatcher.requestFeature(.motion, in: context)
        mouseDispatcher.requestFeature(.drag, in: context)
        let rows = config.rows
        let scroll = config.scroll
        let innerWidth = config.innerWidth
        let contentInner = window.wantsBar ? max(1, innerWidth - 1) : innerWidth
        // The pointer over a row lights it: as it enters the row, and as it
        // moves within one that is not the row lit (a key moved the highlight
        // off it, or the pointer rested there unheeded). But in a menu the
        // keyboard opened, only once the pointer has moved since
        // (`MenuHighlight.pointerStillSince(in:)`): until then a pointer
        // resting where the menu opened is not a choice of row. `within` is
        // a move inside the row.
        let stillSince = config.pointerStillSince
        let lit = config.highlightedCell ?? config.highlightedRow
        let pointerOver: (_ row: Int, _ within: Bool) -> Bool = { [weak mouseDispatcher] row, within in
            guard mouseDispatcher?.pointerHasMoved(since: stillSince) ?? true, !(within && row == lit) else {
                return false
            }
            onHover(row)
            return true
        }

        // Wheel over the popup's CHROME — its border, its scrollbar column, the
        // empty space past the last row — scrolls the window and nothing else:
        // there is no row under the pointer there to move the highlight to. A
        // wheel over a row is the row's, and moves it; see `rowHandler`.
        //
        // Left clicks on chrome/empty area are consumed so they don't fall
        // through.
        // Weak: the dispatcher holds this handler (see `Button`'s).
        let wheelID = mouseDispatcher.register(in: context) { [weak mouseDispatcher] event in
            if scroll.handleWheelEvent(event) { return true }
            // The popup's own chrome — its frame, its padding, a divider — is
            // not a row, so a held gesture ending here ends the way it would
            // over the page behind: no choice, menu closed. The backdrop cannot
            // answer for these cells; they are inside the popup, where its
            // regions win.
            if mouseDispatcher?.endsHeldGesture(event) == true {
                onDismiss()
                return true
            }
            return event.button == .left
        }
        buffer.hitTestRegions.append(
            HitTestRegion(
                offsetX: 0, offsetY: 0, width: innerWidth + 2, height: window.maxVisible + 2,
                handlerID: wheelID))

        // The scrollbar column (rightmost interior column over the rows).
        if window.wantsBar {
            ScrollbarRenderer.attach(
                ScrollbarPlacement(.vertical, x: innerWidth, y: 1, length: window.maxVisible, hitOrder: .inFront),
                to: &buffer, scrolling: scroll, focusing: nil, repeatToken: config.autoRepeatToken,
                reportingChangesTo: { DrawnScrollPosition(scroll) }, context: context)
        }

        for (local, index) in window.visible.enumerated() {
            guard isSelectable(rows[index]) else { continue }
            // The wheel over a row scrolls the window like the wheel anywhere
            // else — the highlight does not drag the viewport after it, as a
            // desktop drop-down's does not. But the ROWS move under a pointer
            // that has not, so the row the pointer is on afterwards is a
            // different row, and leaving the highlight behind left the menu
            // showing one answer while holding another: releasing chose what
            // was under the cursor rather than what was lit, which is a wrong
            // answer and not merely an untidy one.
            //
            // Bound per row rather than answered on the popup-wide wheel
            // catcher, because a row's region IS the coordinate mapping: it
            // knows its own position in the visible window without arithmetic
            // on an event's coordinates, whose origin depends on how the popup
            // was composited (a tall one is clamped to the screen, and then the
            // two differ).
            //
            // `originX` is the region's first column within the rows, where
            // the event's `x` counts from: the pointer stays in its column, so
            // a row of choices side by side that lands under it lights the one
            // in that column, not its first.
            let onWheel: (_ event: MouseEvent, _ originX: Int) -> Bool = { event, originX in
                guard scroll.handleWheelEvent(event) else { return false }
                // Read AFTER the scroll: the offset is the one the next frame
                // will draw with, which is the one the pointer will be over.
                let landed = scroll.scrollOffset + local
                guard rows.indices.contains(landed), isSelectable(rows[landed]) else { return true }
                if let cells = config.cells[landed] {
                    // Between two cells is no choice, as a move there is none.
                    let x = originX + event.x
                    if let cell = cells.first(where: { x >= $0.offsetX && x < $0.offsetX + $0.width }) {
                        onHover(cell.item)
                    }
                } else {
                    onHover(landed)
                }
                return true
            }
            // A row of choices side by side: a region for each, named by
            // its item.
            if let cells = config.cells[index] {
                for cell in cells {
                    let cellHandlerID = rowHandler(
                        index: cell.item, context: context, onWheel: { onWheel($0, cell.offsetX) },
                        tracks: tracks, mouseDispatcher: mouseDispatcher,
                        pointerOver: pointerOver, onActivate: onActivate, onDismiss: onDismiss)
                    buffer.hitTestRegions.append(
                        HitTestRegion(
                            offsetX: 1 + cell.offsetX, offsetY: 1 + local,
                            width: max(0, min(cell.width, contentInner - cell.offsetX)), height: 1,
                            handlerID: cellHandlerID))
                }
                continue
            }
            let mouseHandlerID = rowHandler(
                index: index, context: context, onWheel: { onWheel($0, 0) },
                tracks: tracks, mouseDispatcher: mouseDispatcher,
                pointerOver: pointerOver, onActivate: onActivate, onDismiss: onDismiss)
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: 1,
                    offsetY: 1 + local,
                    width: contentInner,
                    height: 1,
                    handlerID: mouseHandlerID))
        }
    }

    /// Whether a row is something the pointer can be *on*: an option, or a
    /// pre-drawn row that said it is a choice. A divider is neither.
    ///
    /// Shared by the two places that ask — which rows get a hit-test region,
    /// and which row a wheel scroll may move the highlight to — because the two
    /// disagreeing would mean a highlight landing where no click can follow it.
    private static func isSelectable(_ row: Row) -> Bool {
        switch row {
        case .option: return true
        case .rendered(_, let isSelectable): return isSelectable
        case .divider: return false
        }
    }

    /// Whether a button drives menu tracking — highlighting rows as it drags and
    /// choosing one when it lifts.
    ///
    /// Both of them, because a `.contextMenu` is opened by the RIGHT button and
    /// tracked with it still held: press, drag down the rows, release on one.
    /// The other menus are opened with the left, and a menu does not care which
    /// button is carrying the gesture it is already in the middle of.
    private static func tracks(_ button: MouseButton) -> Bool {
        button == .left || button == .right
    }

    /// Truncates or pads a plain string to exactly `width` visible columns.
    ///
    /// A wide character straddling the clip column is excluded by
    /// `ansiAwarePrefix`, leaving the prefix up to a cell SHORT — the shortfall
    /// is padded so the "exactly `width`" promise holds (otherwise the row's
    /// scrollbar cell and right border shift a column left; same pattern as
    /// `_ListCore`'s row clipping).
    package static func fit(_ text: String, to width: Int) -> String {
        // One measure, and it is bounded. This asked three times: a full
        // `strippedLength` to decide, the clip's own (which it then threw
        // away), and `padToVisibleWidth`'s. The clip cannot come back wider
        // than `width`, so what it kept is what the pad needs to know.
        guard let visible = text.strippedLength(atMost: width) else {
            let clipped = text.ansiAwarePrefixWithWidth(visibleCount: width)
            return clipped.prefix.padToVisibleWidth(width, knownVisibleWidth: clipped.visibleWidth)
        }
        return text.padToVisibleWidth(width, knownVisibleWidth: visible)
    }
}
