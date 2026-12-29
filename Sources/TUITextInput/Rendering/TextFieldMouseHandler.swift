//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldMouseHandler.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Text Field Mouse Handler

/// Shared mouse wiring for the single-line text inputs (``TextField`` and
/// ``SecureField``).
///
/// Both fields render identically — a leading cap, the content, a trailing cap
/// — and share ``TextFieldHandler`` and ``TextFieldContentRenderer``, so they
/// share this too. A click:
/// - focuses the field,
/// - moves the caret to the clicked column (mapping the column back through
///   the field's horizontal scroll via
///   ``TextFieldHandler/characterIndex(forColumn:contentWidth:displayWidths:)``),
/// - and begins a selection anchored there; dragging extends it.
///
/// A double-click selects the word clicked and a triple-click the paragraph
/// (``TextFieldHandler/range(of:around:)``), and a drag after either extends
/// by words or paragraphs.
///
/// Shift-click extends the existing selection to the clicked column instead of
/// starting a new one. The hover state machine (``entered`` / ``exited``) rides
/// on the same region, and so does the field's drop zone for dragged text
/// (``TextDrop``). Selection highlighting is handled by the content
/// renderer, which uses explicit palette colours — never a bare reverse-video
/// SGR.
@MainActor
enum TextFieldMouseHandler {
    /// Registers the field's mouse region on `buffer`. No-op while measuring or
    /// when no dispatcher is available; callers gate on `!isDisabled` first.
    ///
    /// - Parameters:
    ///   - buffer: The field's rendered buffer; a hit-test region is appended.
    ///   - context: The current render context.
    ///   - handler: The field's editing handler (caret + selection live here).
    ///   - persistedFocusID: The field's stable focus identifier.
    ///   - hoverBox: Persisted hover flag, toggled on `.entered` / `.exited`.
    ///   - contentWidth: The width of the content area between the caps.
    ///   - displayCharacter: The same character → display character mapping the
    ///     field's ``TextFieldContentRenderer`` uses; the click-to-caret math
    ///     needs the *display* cell widths (a `SecureField` bullet is one cell
    ///     however wide the hidden character is).
    ///   - leadingCapWidth: Cells occupied by the opening cap (the click column
    ///     is measured from the buffer's left edge, so this is subtracted to get
    ///     the content-relative column). Defaults to 1.
    ///   - disclosureRange: The buffer-x columns of the combo box's `▾`
    ///     disclosure, when the field has one. A click there toggles the
    ///     suggestions menu instead of positioning the caret.
    @MainActor
    static func register(
        buffer: inout FrameBuffer,
        context: RenderContext,
        handler: TextFieldHandler,
        persistedFocusID: String,
        hoverBox: StateBox<Bool>,
        contentWidth: Int,
        displayCharacter: @escaping (Character) -> Character,
        leadingCapWidth: Int = 1,
        disclosureRange: Range<Int>? = nil
    ) {
        // A buffer-local x → character index, discounting the leading cap. The
        // display widths come from the handler's LIVE text (the click may
        // arrive frames after this render).
        func index(at event: MouseEvent, pastEnds: Bool) -> Int {
            let widths = TextFieldContentRenderer.displayCellWidths(
                of: handler.text.wrappedValue, displayCharacter: displayCharacter)
            return handler.characterIndex(
                forColumn: event.x - leadingCapWidth, contentWidth: contentWidth,
                displayWidths: widths, pastEnds: pastEnds)
        }
        register(
            buffer: &buffer, context: context, handler: handler, persistedFocusID: persistedFocusID,
            hoverBox: hoverBox, isDisclosure: { event in disclosureRange?.contains(event.x) ?? false },
            caretOffset: { index(at: $0, pastEnds: false) },
            line: LineCallbacks(
                dragOffset: { index(at: $0, pastEnds: true) },
                edgeStep: { event in
                    let column = event.x - leadingCapWidth
                    return column < 0 ? -1 : column >= contentWidth ? 1 : nil
                }))
    }

    /// What a field on one line answers about a drag, whose text may run on
    /// out of sight past either end.
    struct LineCallbacks {
        /// The character offset a drag at the event's cell takes the
        /// selection to: past an end, the first character out of sight there.
        let dragOffset: (MouseEvent) -> Int
        /// Which way the text goes on past the end the event is outside, a
        /// character back or on, or `nil` for one over the content.
        let edgeStep: (MouseEvent) -> Int?
    }

    /// What a vertical field's rows answer about a mouse event, where a field
    /// on one line has nothing to say.
    struct VerticalCallbacks {
        /// The offset the event's cell is as a selection's end (a drag's start
        /// and head, a Shift-click's end) and the row it is on, where that
        /// differs from the caret's: a wrapped row's first character under
        /// `.upstream`, where no caret is drawn, and which a head there is read
        /// on (``TextFieldHandler/placeSelectionHead(at:onRow:)``).
        let selectionEnd: (MouseEvent) -> (offset: Int, row: Int)
        /// The cell an Option-drag's rectangular block selection reads at the
        /// event, or `nil` where it is off the field's rows.
        let blockPoint: (MouseEvent) -> CellPoint?
        /// Scrolls the field by a number of the wheel's ticks, down for a
        /// positive one, answering whether it moved.
        let wheel: (Int) -> Bool
    }

    /// Registers the field's mouse region on `buffer`, placing the caret where
    /// `caretOffset` says a press or a drag landed — the one step a vertical
    /// field's rows answer differently from a single line's.
    ///
    /// - Parameters:
    ///   - isDisclosure: Whether a press landed on the combo box's `▾`, which
    ///     toggles the suggestions menu instead of moving the caret.
    ///   - caretOffset: The character offset a press or drag at the event's
    ///     buffer-local cell puts the caret at.
    ///   - vertical: A vertical field's answers (``VerticalCallbacks``). `nil`
    ///     for a field on one line, whose selection end is its caret's place,
    ///     and which leaves the wheel to the views around it.
    ///   - line: A one-line field's answers about a drag (``LineCallbacks``).
    @MainActor
    static func register(
        buffer: inout FrameBuffer,
        context: RenderContext,
        handler: TextFieldHandler,
        persistedFocusID: String,
        hoverBox: StateBox<Bool>,
        isDisclosure: @escaping (MouseEvent) -> Bool,
        caretOffset: @escaping (MouseEvent) -> Int,
        vertical: VerticalCallbacks? = nil,
        line: LineCallbacks? = nil
    ) {
        guard !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        else { return }

        // Motion drives the hover machine (.entered / .exited); drag drives
        // click-and-drag selection.
        mouseDispatcher.requestFeature(.motion, in: context)
        mouseDispatcher.requestFeature(.drag, in: context)
        if vertical != nil { mouseDispatcher.requestFeature(.scrolling, in: context) }

        let focusManager = context.environment.focusManager
        let captureFocusID = persistedFocusID
        let captureHoverBox = hoverBox

        // A selection's head goes where the event's cell is as a selection's
        // end, read on the row it was found on; on one line, to the caret's.
        func placeHead(at event: MouseEvent) {
            guard let selectionEnd = vertical?.selectionEnd else {
                handler.cursorPosition = caretOffset(event)
                return
            }
            let end = selectionEnd(event)
            handler.placeSelectionHead(at: end.offset, onRow: end.row)
        }

        // Weak: the dispatcher holds this handler (see `Button`'s).
        let mouseHandlerID = mouseDispatcher.register(in: context, hoverBox: captureHoverBox) { [weak mouseDispatcher] event in
            defer { handler.publishSelection() }
            switch event.phase {
            // Ctrl-click is a secondary click, the field's context menu's.
            case .pressed where event.button == .left && !event.ctrl:
                return handleLeftPress(
                    event, handler: handler,
                    focus: (manager: focusManager, id: captureFocusID, dispatcher: mouseDispatcher),
                    isDisclosure: isDisclosure, caretOffset: caretOffset,
                    vertical: vertical, placeHead: placeHead(at:))
            // Only the left button's, as the editor's (`TextEditor`).
            case .dragged where event.button == .left:
                if handler.block != nil, let point = vertical?.blockPoint(event) {
                    handler.cursorPosition = caretOffset(event)
                    handler.rowEdgeHead = nil
                    handler.extendBlock(to: point, shift: event.shift)
                    return true
                }
                if let line { handler.noteEdgeDrag(step: line.edgeStep(event), press: mouseDispatcher?.leftPressHeld) }
                let lineOffset = line?.dragOffset(event)
                // After a multi-click, by its runs.
                if handler.extendRun(to: lineOffset ?? vertical?.selectionEnd(event).offset ?? caretOffset(event)) {
                    return true
                }
                // The press was claimed, so this drag is bound to us: extend the
                // selection to the dragged column, anchored at the press.
                handler.startOrExtendSelection(from: handler.pressAnchor)
                if let lineOffset { handler.cursorPosition = lineOffset } else { placeHead(at: event) }
                return true
            case .released where event.button == .left:
                handler.finishBlock()
                // A drag or a Shift-click that ends on its own anchor leaves no
                // selection, and its head is a caret: on a wrapped row's first
                // character or its end (`rowEdgeHead`), it goes where a click there puts
                // it, read by the field's affinity like every caret.
                if !handler.hasSelection, handler.rowEdgeHead == handler.cursorPosition {
                    handler.cursorPosition = caretOffset(event)
                    handler.rowEdgeHead = nil
                    handler.clearSelection()
                }
                return true
            // A vertical field's wheel scrolls its rows and leaves the caret.
            case .scrolled where event.button == .scrollUp:
                return vertical?.wheel(-1) ?? false
            case .scrolled where event.button == .scrollDown:
                return vertical?.wheel(1) ?? false
            default:
                return false
            }
        }
        // The I-beam over it, where TUI's controls set their own shapes.
        mouseDispatcher.fileControlPointerShape(.text, for: mouseHandlerID, in: context)
        buffer.hitTestRegions.append(
            HitTestRegion(
                offsetX: 0,
                offsetY: 0,
                width: buffer.width,
                height: buffer.height,
                handlerID: mouseHandlerID,
                focusID: persistedFocusID
            )
        )
        // Dropped text, while the field is focused, as SwiftUI's field takes
        // it (`TextDrop`): at the cell the pointer let go over, as a click
        // there puts the caret.
        TextDrop.install(
            on: &buffer, context: context, focusID: persistedFocusID, takesUnfocused: false
        ) { text, cell in
            let offset = cell.map { caretOffset(MouseEvent(button: .left, phase: .released, x: $0.x, y: $0.y)) }
            return handler.dropText(text, atOffset: offset)
        }
    }

    /// A left press that is not a Ctrl-click: focuses the field, then opens
    /// the suggestions, starts a block selection, extends the selection,
    /// selects a word or paragraph, or puts the caret down. Always claims it.
    @MainActor
    private static func handleLeftPress(
        _ event: MouseEvent,
        handler: TextFieldHandler,
        focus: (manager: FocusManager?, id: String, dispatcher: MouseEventDispatcher?),
        isDisclosure: (MouseEvent) -> Bool,
        caretOffset: (MouseEvent) -> Int,
        vertical: VerticalCallbacks?,
        placeHead: (MouseEvent) -> Void
    ) -> Bool {
        focus.manager?.focus(id: focus.id)
        handler.isWheelScrolled = false
        // Every press starts afresh: a drag after one that sets no anchor of
        // its own (on the `▾`, a Shift-click) anchors at the caret, never at
        // an earlier press's cell.
        handler.pressAnchor = nil
        if isDisclosure(event) {
            // The `▾` disclosure: toggle the suggestions menu; the caret stays
            // where it was.
            handler.toggleSuggestionsOpen()
            if handler.suggestionsActive {
                // Opened, so the drag and release that follow belong to the
                // menu, not to the field. Click-and-hold, drag down the
                // suggestions, release on one to choose it.
                focus.dispatcher?.handOffGesture()
                // Open as the menu draws, focus and all
                // (`TextFieldSuggestions.prepare`): a field the press could not
                // focus, out of the focus ring, draws no menu, and one taken
                // for drawn had the rest of the gesture hit-tested live
                // beneath it.
                focus.dispatcher?.pressOpenedPopup(
                    MouseEventDispatcher.OpenedPopup(
                        isOpen: {
                            handler.suggestionsActive
                                && focus.manager?.isFocused(id: focus.id) == true
                        },
                        close: { handler.suggestionsOpen = false }))
            }
            return true
        }
        handler.multiClickRun = nil
        handler.block = nil
        // A caret a click puts down is on the row clicked
        // (`TextFieldHandler.caretLean`).
        handler.caretLean = .downstream
        if event.meta, let point = vertical?.blockPoint(event) {
            // Option-press on a vertical field's rows: a rectangular block
            // selection starts here, as the editor's does.
            handler.cursorPosition = caretOffset(event)
            handler.rowEdgeHead = nil
            handler.beginBlock(at: point, shift: event.shift)
        } else if event.shift {
            // Shift-click: keep the anchor, extend to the clicked column.
            handler.startOrExtendSelection()
            placeHead(event)
        } else if let granularity = TextSelectionGranularity(clickCount: event.clickCount) {
            // A double-click selects the word clicked, a triple-click the
            // paragraph; a drag after either extends by them.
            handler.selectRun(granularity, around: vertical?.selectionEnd(event).offset ?? caretOffset(event))
        } else {
            // Plain click: caret to the column and drop any selection. Don't
            // anchor here: a drag anchors on its first .dragged event, and
            // anchoring on the press would leave a collapsed anchor that a
            // later arrow key turns into a phantom selection. The drag anchors
            // where the press landed as a selection's end, where that is not
            // the caret's place.
            handler.cursorPosition = caretOffset(event)
            handler.rowEdgeHead = nil
            handler.clearSelection()
            handler.pressAnchor = vertical?.selectionEnd(event).offset
        }
        return true
    }
}
