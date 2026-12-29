//  🖥️ TUI — A Terminal UI framework for Swift
//  ModalPresentationModifier+Content.swift
//
//  The presented content of a sheet or cover: the context it renders in, its
//  ESC item, and its drawing at the size its style and detent give it.
//
//  Created by LAYERED.work
//  License: MIT

import TUIChrome
import TUIFoundation

@MainActor extension ModalPresentationModifier {
    /// The context the presented content renders in.
    func presentedContext(
        sectionID: String, gate: DismissalGate, overlayHeight: Int, context: RenderContext
    ) -> RenderContext {
        // Render the modal content against the CONTENT AREA (screen minus app
        // header and status bar), not the full terminal height, in the modal
        // section so its focusables register there. The compositor clamps
        // overlays to that same content area (top-biased), so a dialog built
        // against the full height would have its bottom rows — the footer with
        // Done/Cancel and the bottom border — sliced off, reading as "sliding
        // under the status bar". Building against `overlayContentHeight` makes
        // the container reserve its footer within the visible area instead. Width
        // is still the full terminal width (the horizontal clamp already works).
        //
        // The item's id IS the identity, for the `item:` forms. Presenting for
        // one row and then another handed the second row's content the first
        // row's `@State` — a half-typed draft, a scroll position, a selection —
        // because index 1 is the same slot whatever the sheet is about. That is
        // exactly what `ForEach` keys its rows by their element's id to avoid,
        // so this is the same `.keyed` step, for the same reason. The
        // `isPresented:` forms keep the positional slot: nothing about them
        // varies, and re-keying a presentation that is about nothing would only
        // throw its state away.
        var modalContext =
            (itemKey.map { context.withChildIdentity(erasedType: Modal.self, key: $0) }
            ?? context.withChildIdentity(type: Modal.self, index: 1))
            .withAvailableWidth(context.environment.terminalWidth)
            .withAvailableHeight(overlayHeight)
        modalContext.environment.activeFocusSectionID = sectionID
        // Its content's posts are the sheet's: on top of it while it is on top
        // (`NotificationLayer`).
        modalContext.environment.notificationOwner = NotificationOwner(
            window: modalContext.environment.notificationService?.owner?.window, presentation: sectionID)
        // Its `.toolbar`s' items are the presentation's, drawn at its edges:
        // the window's bars are inert while it is up.
        modalContext.environment.presentationHostsToolbar = true
        modalContext.environment.presentationToolbar = presentationToolbar(context: context)
        modalContext.leavePresenter()
        modalContext.environment.dismiss = dismissAction(context: context)
        modalContext.environment.isPresented = true
        modalContext.environment.dismissalGate = gate
        return modalContext
    }

    /// The presentation's ESC item on the status bar: `escape`, named for
    /// what it does this frame (``DismissalGate/escapeLabel(dismissal:in:)``),
    /// and taking a held Escape's repeats as that does
    /// (``DismissalGate/escapeRepeats``). A click is a press. Where the app
    /// hides TUI's items, it holds the key and isn't drawn.
    func escapeItem(
        gate: DismissalGate, environment: EnvironmentValues, escape: @escaping (_ isRepeat: Bool) -> Void
    ) -> StatusBarItem {
        var item = StatusBarItem(
            shortcut: Shortcut.escape,
            label: gate.escapeLabel(dismissal: .dismiss, in: environment.stringLanguage),
            displayInStatusBar: environment.statusBar?.showsPresentationEscape ?? true
        ) {
            escape(false)
        }
        item.repeats = gate.escapeRepeats
        return item
    }

    /// How `modal`, built for a presented frame, is presented: as a cover
    /// where the size classes make this sheet one (``sizeClasses``), and as
    /// ``style`` says otherwise.
    func presentedStyle(of modal: Modal) -> Style {
        Self.presentedStyle(of: modal, style: style, sizeClasses: sizeClasses)
    }

    /// ``presentedStyle(of:)``, for a presenter that is `style` and drawn in
    /// `sizeClasses`.
    @MainActor
    static func presentedStyle(of modal: Modal, style: Style, sizeClasses: PresentationSizeClasses?) -> Style {
        guard style == .sheet, let sizeClasses,
            sheetIsCover(modal, horizontal: sizeClasses.horizontal, vertical: sizeClasses.vertical)
        else { return style }
        return .fullScreen
    }

    /// Whether the presented sheet is a band across the content area: a
    /// detented sheet whose content, `modal`, lets the page through
    /// (``View/presentationBackgroundInteraction(_:)``), and names no sizing
    /// of its own — `.automatic` aside. One that does is sized by it, as any
    /// sheet is: `.fitted`, a card centred where the band would be.
    private func isBand(_ modal: Modal, sizing: (any PresentationSizing)?, hasDetent: Bool) -> Bool {
        guard hasDetent, sizing == nil || sizing is AutomaticPresentationSizing,
            let interaction = PresentationTraits.outermost(PresentationBackgroundInteractionProviding.self, of: modal)?
                .backgroundInteraction,
            case .enabled = interaction.kind
        else { return false }
        return true
    }

    /// The sheet's content as a box: every cell of its extent painted, and as
    /// tall as its detent asks.
    ///
    /// A `Dialog` or a `Panel` is one already — it fills its rectangle, and
    /// takes the detent's height to be its own (``sheetDetentHeight``) — and
    /// comes back unchanged. Plain content is not: a stack's spacing rows and
    /// the ends of its short lines paint nothing, so a centred sheet of it
    /// showed the dimmed page through every gap, where SwiftUI's sheet is
    /// opaque whatever it holds; and nothing took the detent's height, so a
    /// grabber dragged up changed the detent — past a live sheet's
    /// `upThrough`, dimming the page — and drew the sheet no taller. Laid on
    /// blank cells of the box's size, it is the box a `Dialog`'s interior is.
    static func sheetBox(
        _ buffer: FrameBuffer, userWidth: Int? = nil, detentHeight: Int?, least: DialogDrag.SheetFloor,
        palette: any Palette
    ) -> FrameBuffer {
        let (width, height) = DialogDrag.sheetBoxSize(
            of: buffer, userWidth: userWidth, detentHeight: detentHeight, least: least)
        guard width > 0, !(buffer.linesAreUniformWidth && height == buffer.height && width == buffer.width) else {
            return buffer
        }
        var box = FrameBuffer(emptyWithWidth: width, height: height)
        // A sheet is outside any drawing group its presenter is in.
        box.compositeCarryingClaimsOverNothing(
            with: buffer, at: (x: 0, y: 0),
            in: CompositeEnvironment(palette: palette, linearLight: false))
        return box
    }

    /// The presented content drawn by `draw` with the toolbar items it hosts
    /// at its edges (`PresentationToolbarItems`, TUIChrome): `draw` is
    /// handed the context and the cap on the content's height less the rows
    /// they take — and a detent's height, which a `Dialog` takes as its own,
    /// less them too.
    private func hostingToolbar(
        context: RenderContext, capHeight: Int, draw: (RenderContext, Int) -> FrameBuffer
    ) -> FrameBuffer {
        guard let toolbar = context.environment.presentationToolbar else { return draw(context, capHeight) }
        return toolbar.hosting(
            context: context, capHeight: capHeight,
            seed: { seeding in _ = draw(seeding, capHeight) },
            draw: { inner, cap in
                var inner = inner
                let rows = context.availableHeight - inner.availableHeight
                if let detent = inner.environment.sheetDetentHeight {
                    inner.environment.sheetDetentHeight = max(1, detent - rows)
                }
                return draw(inner, cap)
            })
    }

    /// Renders the presented content, `modal`, at the size `style` gives it:
    /// a sheet at its own height or its detent's (`detentHeight`), a cover
    /// over the whole content area.
    func renderModal(
        _ modal: Modal, style: Style, context: RenderContext, modalContext: RenderContext, overlayHeight: Int,
        detentHeight: Int?
    ) -> FrameBuffer {
        // A `presentationBackground` the content named fills the presentation —
        // the sheet's box, or the cover's whole area — so it goes around what
        // is presented here, where that size is known.
        let background = PresentationTraits.outermost(PresentationBackgroundProviding.self, of: modal)

        switch style {
        case .sheet:
            var sheetContext = modalContext
            var capHeight = overlayHeight
            // The corners the content named for its sheet go to the sheet's
            // box, as its detent's height does (``EnvironmentValues/sheetCornerRadius``).
            if let radius = PresentationTraits.outermost(PresentationCornerRadiusProviding.self, of: modal)?.cornerRadius {
                sheetContext.environment.sheetCornerRadius = radius
            }
            // A sizing the content named proposes the sheet's size, and its box
            // takes it — the height as a detent's, the width likewise (see
            // ``EnvironmentValues/sheetProposedWidth``). A detent's height wins.
            let sizing = PresentationTraits.outermost(PresentationSizingProviding.self, of: modal)?.sizing
            if isBand(modal, sizing: sizing, hasDetent: detentHeight != nil) {
                // A sheet beside a live page is a band across the whole
                // content area, as a `VSplitView`'s pane is (owner Q3) — at
                // every detent, so it does not narrow as it turns modal past
                // its `upThrough`. Its box takes the width.
                sheetContext.environment.sheetProposedWidth = sheetContext.availableWidth
            } else if let sizing,
                let proposedHeight = applyPresentationSizing(
                    sizing, of: modal, to: &sheetContext, hasDetent: detentHeight != nil,
                    kept: keptSheetSize(context: context))
            {
                capHeight = proposedHeight
            }
            if let detentHeight {
                // The height goes to the sheet's own box, via the environment
                // (``EnvironmentValues/sheetDetentHeight``) — NOT as a frame
                // around it. A fixed frame is top-aligned and a `Dialog` sizes
                // to its content, so wrapping left the leftover rows as blank,
                // unstyled, opaque overlay lines: a hole punched through the
                // page below the dialog, belonging to nothing.
                sheetContext.availableHeight = detentHeight
                sheetContext.environment.sheetDetentHeight = detentHeight
                capHeight = detentHeight
            }
            let drag = dragHandler(context: context)
            let persisted = PresentationTraits.outermost(PresentationPersistedSizeProviding.self, of: modal)
            // Not once the user has put the sheet back at its own size: a
            // persisted size is where it opens, not where Home takes it.
            if let persisted, drag?.isSizeReset != true {
                if drag?.userWidth == nil, let w = persisted.persistedWidth {
                    drag?.setUserWidth(w)
                }
                if drag?.userHeight == nil, let h = persisted.persistedHeight {
                    drag?.setUserHeight(h)
                }
            }
            drag?.onResize = persisted?.onResize
            drag?.onResetSize = persisted?.onResetSize
            let availW = modalContext.availableWidth
            let availH = modalContext.availableHeight
            let minWidth = _DialogDragHandler.minWidth
            let minHeight = _DialogDragHandler.minHeight
            let userWidth = drag?.userWidth.map { min(max($0, min(minWidth, availW)), availW) }
            let userHeight = drag?.userHeight.map { min(max($0, min(minHeight, availH)), availH) }
            if let userWidth {
                sheetContext.availableWidth = min(userWidth, availW)
                sheetContext.environment.sheetProposedWidth = userWidth
            }
            if let userHeight, detentHeight == nil {
                sheetContext.availableHeight = min(userHeight, availH)
                sheetContext.environment.sheetDetentHeight = userHeight
                capHeight = userHeight
            }
            let boxHeight = detentHeight ?? userHeight
            // What a sheet with nothing in it is drawn as: the least a sheet
            // can be resized to, in the room there is.
            let least = DialogDrag.SheetFloor(width: min(minWidth, availW), height: min(minHeight, availH))
            let box: FrameBuffer
            if let background {
                // The background goes behind the content at the box's size,
                // not behind the content alone. So placed, it skipped the box:
                // the sheet was as tall as its content at every detent, and a
                // drag of its grabber or its corner drew nothing taller.
                box = hostingToolbar(context: sheetContext, capHeight: capHeight) { inner, cap in
                    // Less the rows the toolbar's items take, as a detent is.
                    let rows = sheetContext.availableHeight - inner.availableHeight
                    let boxed = _SheetBoxContent(
                        content: modal, userWidth: userWidth, height: boxHeight.map { max(1, $0 - rows) }, least: least,
                        capHeight: cap)
                    return TUIView.renderToBuffer(background.presentationBackground(behind: boxed), context: inner)
                }
            } else {
                box = Self.sheetBox(
                    hostingToolbar(context: sheetContext, capHeight: capHeight) { inner, cap in
                        modal.renderPresentedDialog(context: inner, capHeight: cap)
                    },
                    userWidth: userWidth, detentHeight: boxHeight, least: least, palette: context.environment.palette)
            }
            if !context.isMeasuring {
                drag?.clampOvershoot(
                    drawnWidth: box.width,
                    offeredWidth: userWidth,
                    drawnHeight: detentHeight == nil ? box.height : nil,
                    offeredHeight: detentHeight == nil ? userHeight : nil)
            }
            return box
        case .fullScreen:
            // The cover IS the screen: full width and the whole content area,
            // so there is nothing of the page left to show through and nothing
            // to dim.
            //
            // Centred, explicitly. `frame(width:height:)` defaults to
            // `.topLeading` — deliberately, because a fixed frame is usually a
            // left-aligned column — but a cover is the opposite case: content
            // smaller than the screen, with the whole screen as its stage, and
            // SwiftUI centres it. Left at the default, a three-line message
            // huddles in the top-left corner of an otherwise empty terminal.
            let width = context.environment.terminalWidth
            return hostingToolbar(context: modalContext, capHeight: overlayHeight) { inner, height in
                let cover = modal.frame(width: width, height: height, alignment: .center)
                if let background {
                    return background.presentationBackground(behind: cover).renderPresentedDialog(
                        context: inner, capHeight: height)
                }
                return cover.renderPresentedDialog(context: inner, capHeight: height)
            }
        }
    }
}

// MARK: - A Sheet's Box

@MainActor extension DialogDrag {
    /// The size of a sheet's box round `buffer`, its content as drawn: the
    /// content's own, or the width the user gave the sheet and the height its
    /// detent asks, where those are more.
    ///
    /// A view that already draws a box round itself (`Dialog`, `Panel`,
    /// `AlertPanel`, `.border()`) takes `sheetProposedWidth` and
    /// `sheetDetentHeight` up to whatever ceiling it accepts. Padding past
    /// its border would strand blank cells outside the box, hiding its
    /// corner grip and triggering the borderless focus wash in empty space.
    ///
    /// Content that drew nothing is given `least`: a sheet whose content is
    /// empty (an `if let` with nothing to show yet) is still a sheet. It
    /// holds the keyboard and the page under it takes no clicks, so drawn as
    /// nothing it left a page that looked untouched and answered to nothing
    /// but Escape. It is a blank sheet instead, at its detent's height where
    /// it has one, over the dimmed page, as SwiftUI shows an empty sheet.
    static func sheetBoxSize(
        of buffer: FrameBuffer, userWidth: Int?, detentHeight: Int?, least: SheetFloor
    ) -> (width: Int, height: Int) {
        guard !isBoxed(buffer) else { return (buffer.width, buffer.height) }
        let floor = buffer.isEmpty ? least : SheetFloor(width: 0, height: 0)
        return (
            max(buffer.width, userWidth ?? 0, floor.width), max(buffer.height, detentHeight ?? 0, floor.height)
        )
    }

    /// The size a sheet whose content drew nothing is drawn at.
    struct SheetFloor {
        let width: Int
        let height: Int
    }
}

/// A sheet's content at the size of the sheet's box, for the background the
/// content named to go behind (``View/presentationBackground(_:)``).
///
/// Framed to the size, not laid on blank cells as `sheetBox` lays content
/// with no background: a blank cell is painted, and would cover what is put
/// behind it.
private struct _SheetBoxContent<Content: View>: View, Renderable, Layoutable {
    let content: Content
    /// The width the user gave the sheet, if any.
    let userWidth: Int?
    /// The height the sheet's detent or the user asks of the content, if any.
    let height: Int?
    /// The size it is drawn at where the content draws nothing.
    let least: DialogDrag.SheetFloor
    /// The most rows the content is drawn in before it scrolls.
    let capHeight: Int

    var body: Never {
        fatalError("_SheetBoxContent renders via Renderable")
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let drawn = content.renderPresentedDialog(context: context, capHeight: capHeight)
        let size = DialogDrag.sheetBoxSize(of: drawn, userWidth: userWidth, detentHeight: height, least: least)
        guard size.width > drawn.width || size.height > drawn.height else { return drawn }
        return TUIView.renderToBuffer(
            BufferView(buffer: drawn).frame(width: size.width, height: size.height, alignment: .topLeading),
            context: context)
    }

    /// Measures as its content. What the box adds is known only once the
    /// content is drawn (a view that draws its own box takes none of it), and
    /// a sheet is sized from what it drew.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}
