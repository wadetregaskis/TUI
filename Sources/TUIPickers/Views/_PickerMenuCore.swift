//  🖥️ TUI — A Terminal UI framework for Swift
//  _PickerMenuCore.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Picker Menu Constants

/// Layout and glyph constants for the menu-style picker.
///
/// Held at file scope rather than nested in the generic ``_PickerMenuCore``
/// because Swift does not allow static stored properties inside a generic
/// type.
private enum PickerMenuConstants {
    /// `StateStorage` property index for the persisted handler.
    static let handlerStateIndex = 0

    /// `StateStorage` property index for the persisted focus identifier.
    static let focusIDStateIndex = 1

    /// `StateStorage` property index for the persisted hover state.
    static let isHoveredStateIndex = 2

    /// `StateStorage` property index for the picker's undo (``ControlValueUndo``).
    static let undoStateIndex = 3

    /// The child step the option labels and section titles are drawn at.
    static let optionLabelsStep = 0

    /// The child step the `currentValueLabel` is drawn at.
    static let currentValueLabelStep = 1
}

// MARK: - Picker Menu Core

/// The rendering core for a ``Picker`` using the menu style.
///
/// Draws a collapsed single-line control showing the current selection and
/// a caret. When activated the bordered drop-down list of options is emitted
/// as a free-floating ``OverlayLayer`` anchored directly below the control,
/// so opening the picker never disturbs the layout of sibling views — the
/// terminal equivalent of a pop-up menu.
///
/// - Important: Framework infrastructure. ``Picker`` returns this from its
///   `body` for the menu style; it is never used directly.
struct _PickerMenuCore<SelectionValue: Hashable>: View, Renderable, Layoutable {
    /// The resolved options.
    let entries: [_PickerEntry<SelectionValue>]

    /// A binding to the selected value.
    let selection: Binding<SelectionValue>

    /// The explicit focus identifier, or `nil` to auto-generate one.
    let focusID: String?

    /// Whether the picker is disabled.
    let isDisabled: Bool

    /// What the collapsed control shows as the current value, in place of the
    /// selected option's label — SwiftUI's `currentValueLabel:` — or `nil`.
    var currentValueLabel: AnyView?

    /// The selection stands for values that disagree (`Picker(sources:)`): no
    /// option is checked and the control shows none.
    var isMixed = false

    /// Whether the drop-down is open, where the app keeps that — `Picker`'s
    /// `isPresented:` — or `nil`.
    var isPresented: Binding<Bool>?

    var body: Never {
        fatalError("_PickerMenuCore renders via Renderable")
    }

    // Profiled 2026-09-22.
    /// The picker's option menu sizes to its widest option (it does not fill), so
    /// a single render is its exact, fixed measure.
    /// The collapsed control is one line whose width is the menu's inner width
    /// plus its two caps — arithmetic, not a drawing.
    ///
    /// This was `MeasureWalk.measureFixedByRendering`, which renders the whole control to
    /// learn that: the focus registration, the handler resolution, the
    /// status-bar labels, the mouse handlers, the cap cycle, the contrast
    /// flooring and the `ClaimingRow` assembly, all discarded. On
    /// `app-shapes/settings-form` — twelve pickers among sixty controls —
    /// `_PickerMenuCore.sizeThatFits` was 17.8% of the frame (Instruments,
    /// release).
    ///
    /// What remains is what the width genuinely depends on: each option's label
    /// rendered to a string, which is what `DropdownMenu.innerWidth` measures,
    /// once a pass (`measuredOptionLabels(context:)`), which the closed draw
    /// reads too.
    /// The two paths call the same two helpers, so they cannot answer
    /// differently — and the rest is the button face's own chrome
    /// (``ControlFace``), round a title `fit(_:to:)`-padded to exactly the
    /// inner width less the two cells of padding the face adds.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // The same context `MeasureWalk.measureFixedByRendering` would have rendered under,
        // because `innerWidth` caps itself against `availableWidth`.
        var measureContext = context
        measureContext.isMeasuring = true
        measureContext.hasExplicitWidth = false
        if let width = proposal.width { measureContext.availableWidth = width }
        if let height = proposal.height { measureContext.availableHeight = height }
        let labels = measuredOptionLabels(context: measureContext)
        let inner = closedInnerWidth(
            options: dropdownEntries(labels: labels),
            currentValueText: renderedCurrentValueLabel(context: measureContext), context: measureContext)
        let chrome = ControlFace.chrome(in: context.environment)
        return ViewSize.fixed(Self.titleWidth(innerWidth: inner) + chrome.width, chrome.rows)
    }

    /// The closed control's inner width: the options', as the menu it opens
    /// is, or more where the `currentValueLabel` it shows is longer than any
    /// of them. What both passes ask.
    private func closedInnerWidth(
        options: [DropdownMenu.Entry], currentValueText: String?, context: RenderContext
    ) -> Int {
        var shown = options
        if let currentValueText { shown.append(.option(label: currentValueText.stripped, isSelected: false)) }
        return DropdownMenu.innerWidth(for: shown, context: context)
    }

    /// Where the option labels and section titles render, off any scroll canvas.
    func optionLabelContext(in context: RenderContext) -> RenderContext {
        var labelContext = Self.labelContext(PickerMenuConstants.optionLabelsStep, in: context)
        labelContext.leaveScrollCanvas()
        if isDisabled || !context.environment.isEnabled {
            labelContext = labelContext.settingNotedEnvironment(\.isEnabled, to: false)
        }
        return labelContext
    }

    /// The drop-down's own model: an option is a label plus "is this the current
    /// value". The marker column, the width arithmetic and the ordinal↔row
    /// mapping all come from `DropdownMenu` — the combo box's suggestions menu is
    /// assembled from the same call.
    /// The `currentValueLabel`, rendered to the one line the collapsed control
    /// shows, as an option's label is.
    private func renderedCurrentValueLabel(context: RenderContext) -> String? {
        guard let currentValueLabel else { return nil }
        var labelContext = Self.labelContext(PickerMenuConstants.currentValueLabelStep, in: context)
        labelContext.leaveScrollCanvas()
        if isDisabled || !context.environment.isEnabled {
            labelContext = labelContext.settingNotedEnvironment(\.isEnabled, to: false)
        }
        return currentValueLabel.renderToBuffer(context: labelContext).lines.first ?? ""
    }

    /// Where labels are drawn: a step below the core's identity, at the screen's
    /// width (see `measuredOptionLabels(context:)`).
    ///
    /// Not the core's own identity, where its slots are at indices 0–3: the
    /// `currentValueLabel` is the caller's view itself, so its first `@State`
    /// took the handler's key, the two replaced each other's box every frame,
    /// and the drop-down never opened. An option's label or a section's title is
    /// a `Subview`, which draws at the identity it resolved to and keeps its
    /// state there whatever step it is drawn from, so all of them share one
    /// step: one identity a walk rather than one per option. The
    /// `currentValueLabel` has a step of its own, so its state, and what its
    /// `AnyView` notes of its type, are apart from the options' (an `AnyView`
    /// drawn among others of other types is never taken for a swap).
    private static func labelContext(_ step: Int, in context: RenderContext) -> RenderContext {
        context.withChildIdentity(erasedType: AnyView.self, index: step)
            .withAvailableWidth(max(context.availableWidth, context.environment.terminalWidth))
    }

    private func dropdownEntries(labels: [String?]) -> [DropdownMenu.Entry] {
        entries.indices.map { index in
            switch entries[index] {
            case .option(let tag, _, _, _):
                return .option(label: labels[index] ?? "", isSelected: !isMixed && tag == selection.wrappedValue)
            case .divider:
                return .divider
            case .title:
                return .title(label: labels[index] ?? "")
            }
        }
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let stateStorage = context.requiredStateStorage

        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "picker",
            propertyIndex: PickerMenuConstants.focusIDStateIndex
        )
        let handler = resolveHandler(
            persistedFocusID: persistedFocusID,
            stateStorage: stateStorage,
            context: context
        )
        FocusRegistration.register(
            context: context, handler: handler, focusID: persistedFocusID)
        // Drawing only — see `RenderContext.indicatesFocus(_:)`. Return still
        // opens the menu, and the arrows still move within it; the accent
        // value, the bold and the breathing caps are the advertisement, and
        // they are all this flag reaches. The status-bar activation label goes
        // with them, as `_ToggleCore`'s does: it names the focused control, so
        // it is another way of saying where you are.
        let isFocused = context.indicatesFocus(
            FocusRegistration.isFocused(context: context, focusID: persistedFocusID))

        let hoverBox = resolveHoverBox(
            stateStorage: stateStorage, context: context)
        let isHovered = !isDisabled && hoverBox.value

        // Row indices match `entries` throughout — the drop-down highlight is
        // tracked as an option ordinal on the handler and mapped to a row via
        // `optionRowIndices`. Closed, the measure's lines (dividers have
        // none), so the two cannot disagree about the width, and only the
        // option shown drawn; open, every option drawn.
        let renderedLabels = shownOptionLabels(context: context, isOpen: handler.isOpen)
        let menuEntries = dropdownEntries(labels: renderedLabels)
        // What a typed prefix finds an option by, in option order: made from
        // these when a character is typed, not on every frame.
        handler.drawnOptionLabels = entries.indices.compactMap { index in
            guard case .option = entries[index] else { return nil }
            return renderedLabels[index] ?? ""
        }
        let currentValueText = renderedCurrentValueLabel(context: context)
        let innerWidth = closedInnerWidth(options: menuEntries, currentValueText: currentValueText, context: context)

        // Never open with no options to draw: `resolveHandler` closes it.
        let isOpen = handler.isOpen
        publishOpenEscapeLabel(context: context, isOpen: isOpen, handler: handler, isFocused: isFocused)
        // Return opens the closed drop-down, and picks from the open one.
        let language = context.environment.stringLanguage
        let chooseLabel = LocalizationService.shared.string(for: LocalizationKey.StatusBar.choose, in: language)
        FocusRegistration.publishActivationLabel(
            isOpen ? chooseLabel : MenuPresentationLabels.dropDown(in: language).open,
            context: context, isFocused: isFocused)

        // The closed control is a pop-up BUTTON, as on a Mac: a bordered
        // button's face round the value and the caret (``ControlFace``).
        var buffer = ControlFace.draw(
            collapsedTitle(
                innerWidth: innerWidth, renderedLabels: renderedLabels,
                currentValueText: currentValueText, isOpen: isOpen),
            focused: isFocused, hovered: isHovered, enabled: !isDisabled, context: context)

        attachCollapsedMouseHandlers(
            to: &buffer,
            context: context,
            handler: handler,
            hoverBox: hoverBox,
            persistedFocusID: persistedFocusID,
            collapsedWidth: buffer.width
        )

        guard isOpen else { return buffer }
        attachOpenPopup(
            to: &buffer, context: context, handler: handler,
            persistedFocusID: persistedFocusID, menuEntries: menuEntries)
        return buffer
    }

    // MARK: - Render-time state resolution

    /// Type-erases the selection binding so the non-generic
    /// handler can drive it, then fetches (or creates) the
    /// persistent handler from StateStorage and syncs the
    /// per-frame bindings on it.
    private func resolveHandler(
        persistedFocusID: String,
        stateStorage: StateStorage,
        context: RenderContext
    ) -> _PickerMenuHandler {
        // Combine own + cascaded disabled (renderToBuffer's shadowing local does
        // not reach this helper).
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        // A choice a person makes is a step in the app's undo manager.
        let selection = context.undoable(self.selection, propertyIndex: PickerMenuConstants.undoStateIndex)
        let erasedSelection = Binding<AnyHashable>(
            get: { AnyHashable(selection.wrappedValue) },
            set: { newValue in
                if let typed = newValue.base as? SelectionValue {
                    selection.wrappedValue = typed
                }
            }
        )
        // Options only — dividers are not navigable, so the handler's
        // highlight moves over the option ordinals.
        let options = entries.filter { $0.tag != nil }
        let itemValues = options.compactMap { $0.tag.map { AnyHashable($0) } }

        let handlerKey = StateStorage.StateKey(
            identity: context.identity,
            propertyIndex: PickerMenuConstants.handlerStateIndex
        )
        let handlerBox: StateBox<_PickerMenuHandler> = stateStorage.storage(
            for: handlerKey,
            default: _PickerMenuHandler(
                focusID: persistedFocusID,
                selection: erasedSelection,
                itemValues: itemValues,
                canBeFocused: !isDisabled
            )
        )
        let handler = handlerBox.value
        handler.selection = erasedSelection
        handler.adopt(itemValues: itemValues, disabled: Set(options.indices.filter { options[$0].isDisabled }))
        handler.canBeFocused = !isDisabled
        handler.shiftStepMultiplier = context.environment.shiftStepMultiplier
        handler.syncTypeSelect(with: context.environment)
        // Open means drawn: the dispatcher asks it of a press that opened the
        // drop-down (`MouseEventDispatcher.pressOpenedPopup`), to know whether
        // anything is on screen to take the rest of that gesture. With no
        // options there is no drop-down to draw — a press on an empty picker,
        // or options that all went while it was open — so it is closed here,
        // on the frame, rather than left open: to the dispatcher a pop-up on
        // screen, which sent the drag and release live onto whatever lay
        // beneath it, and later back open with its options.
        if isDisabled || itemValues.isEmpty { handler.isOpen = false }
        if !context.isMeasuring {
            syncPresentedBinding(handler, isDisabled: isDisabled, context: context)
        }
        return handler
    }

    /// Syncs `handler.isOpen` two-way with ``isPresented``.
    private func syncPresentedBinding(
        _ handler: _PickerMenuHandler, isDisabled: Bool, context: RenderContext
    ) {
        let binding = isPresented
        handler.presentedBinding = binding
        guard let binding else {
            handler.lastBoundPresented = nil
            return
        }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let bound = binding.wrappedValue
        let canOpen = !isDisabled && !handler.itemValues.isEmpty
        if bound != handler.lastBoundPresented {
            handler.lastBoundPresented = bound
            if bound, canOpen, !handler.isOpen {
                handler.isOpen = true
                handler.highlightedIndex = handler.itemValues.firstIndex(of: handler.selection.wrappedValue)
                    ?? handler.itemValues.indices.first
            } else if !bound, handler.isOpen {
                handler.isOpen = false
            } else if bound, !canOpen {
                binding.wrappedValue = false
                handler.lastBoundPresented = false
            }
        } else if bound != handler.isOpen {
            binding.wrappedValue = handler.isOpen
            handler.lastBoundPresented = handler.isOpen
        }
    }

    /// Fetches the hover StateBox.
    private func resolveHoverBox(
        stateStorage: StateStorage,
        context: RenderContext
    ) -> StateBox<Bool> {
        let key = StateStorage.StateKey(
            identity: context.identity,
            propertyIndex: PickerMenuConstants.isHoveredStateIndex
        )
        return stateStorage.storage(for: key, default: false)
    }

    /// While the drop-down is open the picker's own handler
    /// consumes ESC to close it, so any page-level ESC handler
    /// stays inactive. Posting the ESC label override here makes
    /// that discoverable in the status bar without changing
    /// which handler fires.
    private func publishOpenEscapeLabel(
        context: RenderContext, isOpen: Bool, handler: _PickerMenuHandler, isFocused: Bool
    ) {
        guard isOpen, !context.isMeasuring else { return }
        context.environment.statusBar?.escapeLabelOverride =
            MenuPresentationLabels.dropDown(in: context.environment.stringLanguage).close
        // ESC alone is not a keyboard grab. While the drop-down is open,
        // every other presented surface takes the whole keyboard; without
        // the same claim here, a lettered status item or a page onKeyEvent
        // handler fired BEHIND the open menu — a section switch, quitting a
        // sub-page — out from under the user's arrow-key browsing. The grab
        // names a section no handler belongs to, which silences layer 2
        // outright (the picker's own keys ride the focus system, layer 3),
        // and the bar's item actions are suppressed for the frame.
        context.environment.statusBar?.itemActionsSuppressed = true
        let sectionID = "picker-dropdown-\(context.identity.path)"
        context.environment.keyEventDispatcher?.grabInput(sectionID: sectionID)
        // When opened programmatically via `isPresented:` while unfocused
        // (e.g. from a table row key while the picker is `.focusable(false)`),
        // route keys and type-select directly to the handler on the grabbed
        // section without stealing focus from the enclosing view.
        if !isFocused {
            context.environment.keyEventDispatcher?.addHandler(sectionID: sectionID) { event in
                handler.handleKeyEvent(event)
            }
            // A focused text input would be asked ahead of that handler, so
            // with the caret in a field the arrows moved the caret, a letter
            // was typed into the field and Tab left the drop-down open. The
            // drop-down holds the keyboard however it was opened: its handler
            // comes first, and the field has what it leaves.
            context.environment.keyEventDispatcher?.grabPrecedesTextInput(of: sectionID)
        }
    }

    // MARK: - Mouse handler wiring

    /// Registers the collapsed control's mouse handler and emits
    /// its hit-test region. A click on the collapsed control
    /// toggles the drop-down and grants focus; hover transitions
    /// drive the visual affordance.
    @MainActor
    private func attachCollapsedMouseHandlers(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        handler: _PickerMenuHandler,
        hoverBox: StateBox<Bool>,
        persistedFocusID: String,
        collapsedWidth: Int
    ) {
        // Combine own + cascaded disabled (renderToBuffer's shadowing local does
        // not reach this helper).
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        guard !isDisabled, !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        else { return }
        mouseDispatcher.requestFeature(.motion, in: context)
        let focusManager = context.environment.focusManager
        // Weak: the dispatcher holds this handler (see `Button`'s).
        let mouseHandlerID = mouseDispatcher.register(in: context, hoverBox: hoverBox) { [weak mouseDispatcher] event in
            switch event.phase {
            case .pressed where event.button == .left:
                // The drop-down opens on the PRESS, like a Mac pop-up button:
                // click and hold, drag down the options, release on one to
                // choose it. Capture the open/close intent BEFORE focusing —
                // focusing the (already-focused) picker fires its own
                // `onFocusLost`, which sets `isOpen = false`; reading `isOpen`
                // *after* that and toggling it would flip false→true and reopen
                // a drop-down the user clicked the control to close. Setting the
                // intended state explicitly after the focus call is immune to
                // that.
                let shouldOpen = !handler.isOpen
                focusManager?.focus(id: persistedFocusID)
                handler.isOpen = shouldOpen
                if shouldOpen {
                    handler.highlight.noteOpened(byKeyboard: false)
                    handler.highlightSelection()
                    // The rest of this gesture belongs to the open menu, not to
                    // the control that opened it — except its release, which is
                    // already spent on opening (the menu may well be placed over
                    // this very control, and must not read the release as a pick).
                    mouseDispatcher?.handOffGesture()
                    mouseDispatcher?.pressOpenedPopup(
                        MouseEventDispatcher.OpenedPopup(
                            isOpen: { handler.isOpen }, close: { handler.isOpen = false }))
                }
                return true
            case .released where event.button == .left:
                // Already acted on, on the press, and the release is the
                // drop-down's: its backdrop takes it once drawn, and while it is
                // not on screen the dispatcher spends it itself. Should one
                // arrive anyway — consumed, never a second toggle.
                return true
            default: return false
            }
        }
        buffer.hitTestRegions.append(
            HitTestRegion(
                offsetX: 0,
                offsetY: 0,
                width: collapsedWidth,
                height: max(1, buffer.height),
                handlerID: mouseHandlerID,
                focusID: persistedFocusID
            )
        )
    }

    /// Attaches the open drop-down beneath the collapsed control, via the
    /// shared ``DropdownMenu`` assembly — the same call the combo box's
    /// suggestions menu makes, so the two sit on one grid and answer the
    /// pointer identically.
    private func attachOpenPopup(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        handler: _PickerMenuHandler,
        persistedFocusID: String,
        menuEntries: [DropdownMenu.Entry]
    ) {
        // Combine own + cascaded disabled (renderToBuffer's shadowing local does
        // not reach this helper).
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let focusManager = context.environment.focusManager
        let captureSelection = context.undoable(selection, propertyIndex: PickerMenuConstants.undoStateIndex)
        let optionTags = entries.compactMap(\.tag)

        DropdownMenu.attach(
            DropdownMenu.OptionMenu(
                entries: menuEntries,
                highlightedOption: handler.highlightedIndex,
                scroll: handler.menuScroll,
                followHighlight: handler.highlight.consumeFollowPending(),
                autoRepeatToken: "picker-menu-scrollbar-\(context.identity.path)",
                ownerFocusID: persistedFocusID,
                isEnabled: !isDisabled,
                pointerStillSince: handler.highlight.pointerStillSince(
                    in: context.environment.mouseEventDispatcher)),
            to: &buffer,
            context: context,
            // The pointer is already looking at the row it is over, so a hover
            // moves the highlight without asking the window to scroll.
            onHover: { ordinal in handler.point(at: ordinal) },
            onActivate: { ordinal in
                guard optionTags.indices.contains(ordinal), !handler.disabledIndices.contains(ordinal) else { return }
                focusManager?.focus(id: persistedFocusID)
                captureSelection.wrappedValue = optionTags[ordinal]
                handler.highlightedIndex = ordinal
                handler.isOpen = false
            },
            onDismiss: { handler.isOpen = false })
    }

    // MARK: Collapsed Control

    /// The closed control's title's width: the menu's inner width less the
    /// cell of padding each side of it the button face adds.
    static func titleWidth(innerWidth: Int) -> Int {
        max(0, innerWidth - 2)
    }

    /// The closed control's title: the current value fitted to the menu's
    /// width, and the caret — `Selection      ▾`, which the face pads and
    /// frames (``ControlFace``).
    private func collapsedTitle(
        innerWidth: Int, renderedLabels: [String?], currentValueText: String?, isOpen: Bool
    ) -> String {
        // The current value's own label, or the text of the currently selected
        // option, if any.
        let selectedText: String
        if let currentValueText {
            selectedText = currentValueText.stripped
        } else if isMixed {
            selectedText = ""
        } else if let index = entries.firstIndex(where: { $0.tag == selection.wrappedValue }) {
            selectedText = renderedLabels[index]?.stripped ?? ""
        } else {
            selectedText = ""
        }
        let caret = isOpen ? DropdownMenu.openCaret : DropdownMenu.closedCaret
        let textWidth = max(0, Self.titleWidth(innerWidth: innerWidth) - caret.strippedLength)
        return DropdownMenu.fit(selectedText, to: textWidth) + caret
    }
}
