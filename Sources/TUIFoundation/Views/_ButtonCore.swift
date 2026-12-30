//  🖥️ TUI — A Terminal UI framework for Swift
//  _ButtonCore.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Internal Core View

/// Internal view that handles the actual rendering of Button.
///
/// `_ButtonCore` owns the interactive behaviour — focus registration and
/// keyboard handling — and delegates all visual appearance to the active
/// ``ButtonStyle`` read from the environment.
struct _ButtonCore: View, Renderable, Layoutable {
    let label: String
    let labelView: AnyView?
    let localizedTitle: LocalizedTextSource?
    let action: () -> Void
    let role: ButtonRole?
    let focusID: String?
    /// The menu this button triggers, or `nil` for an ordinary button — see
    /// ``Button/menuTrigger(_:)``. Ahead of `isDisabled`, as on `Button`.
    let triggeredMenu: MouseEventDispatcher.OpenedPopup?
    let isDisabled: Bool

    /// Whether this button is a pop-up menu's trigger.
    private var isMenuTrigger: Bool { triggeredMenu != nil }

    var body: Never {
        fatalError("_ButtonCore renders via Renderable")
    }

    /// Negative: the style's body is drawn at this core's own identity (a
    /// ``ButtonStyle``'s `makeBody`, through `makeBuffer`), and `0...` belongs
    /// to that body's own `@State` — at `0…3` its first `@State` was this
    /// button's focus id, its second the hover flag. See
    /// `StateStorage.StateKey`'s reserved-range table.
    private enum StateIndex {
        static let focusID = -260
        static let isHovered = -261
        static let isPressed = -262
        static let repeatTimer = -263
    }

    /// A button hugs its label (it never grows to fill), so this is its exact,
    /// fixed measure.
    ///
    /// Measured through the style's own body rather than by rendering this
    /// button and discarding the buffer. The two are the same question:
    /// `ButtonStyle.makeBuffer` is `renderToBuffer(makeBody(configuration:))`
    /// and lives in an extension — not a protocol requirement — so EVERY button
    /// style's buffer is its body's buffer, and `renderToBuffer` below adds only
    /// a hit-test region to it, never a cell. So the size of the body is the
    /// size of the button, and `measureChild` is the way to ask for a size.
    ///
    /// It matters because rendering to measure is most of what a button costs.
    /// Two-pass layout measures a stack's children before it renders them, so a
    /// plain button was drawn twice a frame; inside a menu, which takes a hug
    /// measure of the whole column first, three times. Priced by caching the
    /// answer across frames in the Mode A harness (checksums unchanged):
    /// `menu` -48.4%, `paneled` -31.1%, `form` -9.0%, all 9 of 9 paired reps,
    /// and nothing on the six trees with no buttons in them.
    ///
    /// A style whose body is procedural (`_ButtonStyleBody`) answers one level
    /// further down: a string label by the render's own arithmetic, a
    /// `@ViewBuilder` one by drawing it (and, when it drew its whole offer, by
    /// asking the view it drew the label in whether that fills). A style whose
    /// body is structural — `_MenuItemButtonStyle`, whose `_MenuItemRowBar`
    /// answers `sizeThatFits` with `measureChild(row)` — never paints at all.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        if context.environment.rendersForRegistrationsOnly,
            context.environment.primitiveButtonStyleChain == nil
        {
            return ViewSize(width: 0, height: 0)
        }
        if let entry = context.environment.primitiveButtonStyleChain {
            let (configuration, bodyContext) = primitiveStyling(entry, context: context)
            return entry.style.makeSize(
                configuration: configuration, proposal: proposal, context: bodyContext)
        }
        let style = context.environment.buttonStyle
        // A procedural body is going to be drawn to be measured whichever way
        // it is asked, and going through the style would then resolve the
        // configuration twice — once here and again inside the render. Measured:
        // that double resolve was `paneled` +1.3%, 0 of 9 reps faster.
        guard style.bodyCanMeasureItself else {
            return MeasureWalk.measureFixedByRendering(self, proposal: proposal, context: context)
        }
        let resolved = resolve(context: context)
        return style.makeSize(
            configuration: resolved.configuration, proposal: proposal,
            context: _ControlLabel.disablingContent(context, controlDisabled: isDisabled))
    }

    /// Reports this button to whatever owns its highlight, and answers whether
    /// it is the highlighted one.
    ///
    /// Two owners, one question. Inside an open pop-up menu that is the menu's
    /// column, which holds an ordinal; anywhere else — including inside an
    /// INLINE menu, whose rows really are page focus stops — it is the focus
    /// manager, exactly as before.
    private func claimHighlight(
        menuOrdinal: Int?, focusID: String, action: @escaping () -> Void, isDisabled: Bool,
        context: RenderContext
    ) -> Bool {
        guard let menuOrdinal else {
            // A measure pass reaches the end of this branch having computed
            // `false` and changed nothing, so it can start there instead.
            // Every one of the three things below is already measure-gated at
            // its own door — `FocusRegistration.register` returns on
            // `!context.isMeasuring`, `isFocused` answers `false` outright, and
            // `publishActivationLabel` needs both `isFocused` and not
            // measuring. What is NOT gated is the work of getting to them: an
            // `ActionHandler` object whose default `triggerKeys` builds a fresh
            // `Set<Key>`, an environment read for its extras, and a
            // `LocalizationService` lookup that takes a lock and returns a
            // dictionary value by value. All of it allocated and thrown away.
            //
            // This is the measure/render asymmetry the project already knows
            // about, met from the performance side rather than the correctness
            // side: a button is rendered three times a frame inside a menu and
            // twice of those are measures.
            guard !context.isMeasuring else { return false }
            let handler = ActionHandler(
                focusID: focusID, action: action, canBeFocused: !isDisabled,
                // Read here rather than in the closure: the environment is out
                // of reach by the time a key arrives, exactly as the menu's
                // dismiss action is.
                extras: context.environment.buttonKeyExtras,
                repeats: context.environment.buttonRepeatBehavior == .enabled,
                isButton: !isMenuTrigger)
            // `ActionHandler` is rebuilt from `focusID` on every frame, so it
            // agrees with the declaration by construction — see
            // ``PersistedFocusable``.
            FocusRegistration.register(context: context, handler: handler, focusID: focusID)
            let isFocused = FocusRegistration.isFocused(context: context, focusID: focusID)
            // What Return does here, for the status bar: a menu trigger opens
            // its menu, a row of a menu chooses, and a button on the page
            // activates.
            let language = context.environment.stringLanguage
            let verb: String
            if isMenuTrigger {
                verb = MenuPresentationLabels.popUp(in: language).open
            } else {
                let key: LocalizationKey.StatusBar = context.environment.isInsideMenu ? .choose : .activate
                verb = LocalizationService.shared.string(for: key, in: language)
            }
            FocusRegistration.publishActivationLabel(
                verb, context: context, isFocused: isFocused)
            return isFocused
        }
        // `FocusRegistration.register` bundles three things; skipping it must
        // not skip the other two. `markActive` is state-GC, not focus — without
        // it the row's hover box and any `@State` in a `@ViewBuilder` label are
        // collected at the end of the frame. And the claim is recorded for a
        // value memo to make again, with what the row is drawn as — its
        // ordinal and its highlight — which the menu keeps right for a served
        // row (`MenuRowSink+ServedRows.swift`); without that, a cached row
        // would serve last frame's highlight forever.
        context.stateStorage?.markActive(context.identity)
        // A submenu's row publishes the submenu it opens with its ordinal
        // (`_MenuSubmenuRow`); every other row, `nil`.
        let sink = context.environment.menuRowSink
        let submenu = context.environment.menuSubmenu
        let paletteRow = context.environment.menuPaletteRow
        sink?.publish(
            ordinal: menuOrdinal, action: action, isEnabled: !isDisabled, submenu: submenu, paletteRow: paletteRow)
        // A menu the keyboard just opened lights its first enabled row as the
        // row draws (`MenuRowSink.highlightsFirstEnabledRow`).
        let isLit =
            menuOrdinal == context.environment.menuHighlightedOrdinal
            || sink?.takesFirstHighlight(ordinal: menuOrdinal, isEnabled: !isDisabled) == true
        sink?.recordClaim(
            ordinal: menuOrdinal, isLit: isLit, action: action, isEnabled: !isDisabled,
            opensSubmenu: submenu != nil, paletteRow: paletteRow, context: context)
        return isLit
    }

    /// Everything a pass works out before it asks the style for anything.
    ///
    /// Shared because the measure and the render must agree to the cell: the
    /// size a button reports is the size of the very view the style would
    /// build, so both passes have to arrive at the same
    /// ``ButtonStyleConfiguration`` — same focus, same hover, same resolved
    /// shortcut (whose hint the row prints, and which a measure that missed it
    /// would size too narrow for the render to fit).
    private struct Resolved {
        let configuration: ButtonStyleConfiguration
        let persistedFocusID: String
        let menuOrdinal: Int?
        let hoverBox: StateBox<Bool>
        let pressBox: StateBox<Bool>
        let effectiveAction: () -> Void
        let isDisabled: Bool
    }

    /// Resolves this button against `context`, running the per-frame side
    /// effects that are already gated on `!context.isMeasuring` inside
    /// themselves. This is what `renderToBuffer` used to do inline, verbatim.
    private func resolve(context: RenderContext) -> Resolved {
        // Combine this button's own disabled state with the cascading
        // `.disabled(_:)` environment value (a container can disable it).
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "button",
            propertyIndex: StateIndex.focusID
        )
        // If this button sits inside an open pop-up menu, selecting it should run
        // its action AND close the menu (SwiftUI's menu auto-dismiss). Capture the
        // dismiss action into a local now — the environment isn't reachable from
        // the event closure. `nil` everywhere outside a menu subtree, so a plain
        // page button is unaffected — and `nil` too under a
        // `.menuActionDismissBehavior(.disabled)`, which is exactly "run the
        // action, leave the menu up".
        let dismissMenu =
            context.environment.menuActionDismissBehavior.dismissesMenu
            ? context.environment.dismissMenu : nil
        let action = self.action
        let effectiveAction: () -> Void = {
            // Every way of pressing a button comes through here: Return and
            // Space, a click, a shortcut, a menu's row.
            AmbientApp.renderState?.noteControlActivated()
            action()
            dismissMenu?()
        }
        // Inside an open pop-up menu a row does NOT join the page's focus ring:
        // the menu owns an ordinal instead, which is what gives it the jump keys
        // and the windowed scrolling a `Picker` drop-down has always had. On the
        // page — and inside an INLINE menu, whose rows really are page focus
        // stops — this is nil and nothing changes. See
        // `Documentation/Controls and presentation/Unifying the menu implementations.md`.
        //
        // Claimed on the RENDER pass only. A measure runs the same rows through
        // here, and the identities it hands them are its own — so letting a
        // measure claim would spend the ordinals the render then wants, and the
        // highlight would point at a row that never drew. On a measure this is
        // nil and the row takes the ordinary path, which registers nothing while
        // measuring anyway.
        let menuOrdinal =
            context.isMeasuring
            ? nil : context.environment.menuRowSink?.claimOrdinal(for: context.identity)
        // Gated for DRAWING only — see `RenderContext.indicatesFocus(_:)`.
        // `claimHighlight` still runs with the true answer inside it, because
        // it also publishes the status bar's Return verb, and what a key does
        // is not a focus effect.
        let isFocused = context.indicatesFocus(
            claimHighlight(
                menuOrdinal: menuOrdinal, focusID: persistedFocusID, action: effectiveAction,
                isDisabled: isDisabled, context: context))

        // Hover state persists across renders via StateStorage —
        // the dispatcher flips it on .entered / .exited events
        // synthesised by the hover state machine. Disabled
        // buttons never show the affordance, so clamp to false
        // when isDisabled regardless of the stored value.
        let stateStorage = context.requiredStateStorage
        let hoverKey = StateStorage.StateKey(
            identity: context.identity,
            propertyIndex: StateIndex.isHovered
        )
        let hoverBox: StateBox<Bool> = stateStorage.storage(for: hoverKey, default: false)
        // A paused drag resting on the button draws it hovered while the
        // spring-loading pause runs, and pressed as well as it fires (owner
        // ruling B82) — as the pointer over it draws it, and a press on it:
        // the built-in styles draw a press as they draw the hover, a style of
        // the app's own as it draws `isPressed`.
        let springLoad = context.environment.dragAndDropSession?.springLoadPhase(of: context.identity)
        let isHovered = !isDisabled && (hoverBox.value || springLoad != nil)

        // Press state persists across renders the same way hover does: the
        // mouse handler below flips this box on `.pressed` / `.released` for
        // an ordinary (non-menu-trigger) button, which is a real press-and-hold
        // — down over the button, up to activate, or drag off to cancel — the
        // same gesture `MouseEventDispatcher.endsHeldGesture` already tracks.
        // Disabled buttons never show it, same clamp as hover.
        let pressKey = StateStorage.StateKey(
            identity: context.identity,
            propertyIndex: StateIndex.isPressed
        )
        let pressBox: StateBox<Bool> = stateStorage.storage(for: pressKey, default: false)
        let isPressed = !isDisabled && (pressBox.value || springLoad == .firing)

        // A `.keyboardShortcut(.defaultAction / .cancelAction)` wrapper plants a
        // claimable assignment in the environment; the wrapped button claims it
        // and registers its action for the frame. A held shortcut repeats the
        // action only under `.buttonRepeatBehavior(.enabled)`, as a held Return
        // does.
        let words = title(in: context)
        // The key named: the shortcut, or its fallback, that the terminal
        // sends as itself. Both stay bound where it does not (a person may
        // have rebound the terminal's own key), but a menu's key column shows
        // only a key that works here (`KeyboardReporting.delivers`).
        let namedShortcut = KeyboardShortcutRegistrar.claim(
            action: effectiveAction, isDisabled: isDisabled,
            repeats: context.environment.buttonRepeatBehavior == .enabled,
            title: KeyboardShortcutRegistrar.title(words: words, label: labelView, context: context),
            context: context)
        let configuration = ButtonStyleConfiguration(
            title: words,
            labelView: labelView,
            role: role,
            isPressed: isPressed,
            isFocused: isFocused && !isDisabled,
            isHovered: isHovered,
            isEnabled: !isDisabled,
            keyboardShortcut: namedShortcut
        )
        return Resolved(
            configuration: configuration,
            persistedFocusID: persistedFocusID,
            menuOrdinal: menuOrdinal,
            hoverBox: hoverBox,
            pressBox: pressBox,
            effectiveAction: effectiveAction,
            isDisabled: isDisabled)
    }

    /// The title as it reads here: its key read again in the language a
    /// subtree's `\.locale` names, if it came from one, and as it was made
    /// otherwise — one environment read for a button under no such subtree.
    /// Spelled as ``RenderContext/textSpelling`` says, as a ``Text`` would be:
    /// a title is drawn by the style, not by a `Text`.
    private func title(in context: RenderContext) -> String {
        context.spelled(localizedTitle?.relocalizedWords(in: context) ?? label)
    }

    /// A custom ``PrimitiveButtonStyle`` is the whole button: its body is
    /// drawn in place of one, and this core registers nothing — no focus stop,
    /// no keys, no click — because the body decides how the button is
    /// operated, and a body that builds `Button(configuration)` registers
    /// exactly one button through it. The body sees the style that was in
    /// force where this one was applied, so that inner `Button` draws with it.
    private func primitiveStyling(
        _ entry: StyleChain<any PrimitiveButtonStyle>, context: RenderContext
    ) -> (PrimitiveButtonStyleConfiguration, RenderContext) {
        let dismissMenu =
            context.environment.menuActionDismissBehavior.dismissesMenu
            ? context.environment.dismissMenu : nil
        let action = self.action
        // The button's own settings ride along, for `Button(configuration)`
        // to restore: its focus id, its menu, and its action unwrapped, which
        // that button wraps itself.
        let configuration = PrimitiveButtonStyleConfiguration(
            role: role,
            label: ButtonStyleConfiguration.Label(title: title(in: context), view: labelView),
            action: {
                AmbientApp.renderState?.noteControlActivated()
                action()
                dismissMenu?()
            },
            focusID: focusID, triggeredMenu: triggeredMenu, buttonAction: action)
        // Disabled by this button's own `.disabled(_:)` too, which the
        // configuration does not carry: the body's `Button(configuration)` was
        // otherwise a live button.
        var bodyContext = _ControlLabel.disablingContent(
            context.withChildIdentity(type: StyleChain<any PrimitiveButtonStyle>.self, index: 0),
            controlDisabled: isDisabled)
        bodyContext.environment.primitiveButtonStyleChain = entry.outer?.chain
        return (configuration, bodyContext)
    }

    private func renderForRegistrationsOnly(context: RenderContext) -> FrameBuffer {
        guard !context.isMeasuring else { return FrameBuffer() }
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let dismissMenu =
            context.environment.menuActionDismissBehavior.dismissesMenu
            ? context.environment.dismissMenu : nil
        let action = self.action
        let effectiveAction: () -> Void = {
            AmbientApp.renderState?.noteControlActivated()
            action()
            dismissMenu?()
        }
        _ = KeyboardShortcutRegistrar.claim(
            action: effectiveAction, isDisabled: isDisabled,
            repeats: context.environment.buttonRepeatBehavior == .enabled,
            title: KeyboardShortcutRegistrar.title(words: title(in: context), label: labelView, context: context),
            context: context)
        return FrameBuffer()
    }

    private func stopRepeatTimerIfNeeded(isDisabled: Bool, context: RenderContext) {
        guard isDisabled || context.environment.buttonRepeatBehavior != .enabled,
            !context.isMeasuring, !isMenuTrigger
        else { return }
        context.stateStorage?.stopAutoRepeatTimers(context: context, StateIndex.repeatTimer)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if let entry = context.environment.primitiveButtonStyleChain {
            let (configuration, bodyContext) = primitiveStyling(entry, context: context)
            return entry.style.makeBuffer(configuration: configuration, context: bodyContext)
        }
        if context.environment.rendersForRegistrationsOnly {
            return renderForRegistrationsOnly(context: context)
        }
        let resolved = resolve(context: context)
        let isDisabled = resolved.isDisabled
        let persistedFocusID = resolved.persistedFocusID
        let menuOrdinal = resolved.menuOrdinal
        let hoverBox = resolved.hoverBox
        let pressBox = resolved.pressBox
        let effectiveAction = resolved.effectiveAction
        let style = context.environment.buttonStyle
        // The style's body, label included, sees this button's own
        // `.disabled(_:)` in `\.isEnabled`, as under the view modifier.
        var buffer = style.makeBuffer(
            configuration: resolved.configuration,
            context: _ControlLabel.disablingContent(context, controlDisabled: isDisabled))

        // A held repeat stops when the button is disabled OR its repeat
        // behaviour leaves `.enabled`: the handler is not registered when
        // disabled, and when repeat turns off mid-hold without disabling, the
        // held timer must stop immediately rather than wait for release.
        // Stopping only a timer that exists avoids allocating an unused slot
        // on disabled buttons.
        stopRepeatTimerIfNeeded(isDisabled: isDisabled, context: context)

        // Hit-test region for mouse clicks AND hover transitions.
        // A left-button release inside the button's bounds counts
        // as a click; .entered / .exited (synthesised by the
        // dispatcher from cursor motion) drive the hover state.
        // Disabled buttons skip registration entirely so they
        // neither steal focus nor swallow events.
        if !isDisabled, !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        {
            // Ask the dispatcher to enable motion reporting this
            // frame so .moved events come through and feed the
            // hover state machine.
            mouseDispatcher.requestFeature(.motion, in: context)

            // A menu row is not a focus stop, so clicking one must not try to
            // move the focus onto an id nothing registered; the click just runs
            // the row, which closes the menu anyway.
            let focusManager = menuOrdinal == nil ? context.environment.focusManager : nil
            let captureFocusID = persistedFocusID
            let captureAction = effectiveAction
            let captureHoverBox = hoverBox
            let capturePressBox = pressBox
            let repeatTimer = isMenuTrigger ? nil : repeatTimer(context: context)
            // Weak: the dispatcher holds this handler, so a strong capture is a
            // cycle, and the dispatcher kept every other handler's objects —
            // the focus manager, the status bar — alive after the app's loop.
            let handlerID = mouseDispatcher.register(in: context, hoverBox: captureHoverBox) { [weak mouseDispatcher] event in
                switch event.phase {
                case .pressed where event.button == .left:
                    guard isMenuTrigger else {
                        // Claim the press so the dispatcher routes the
                        // matching release back here even if the cursor
                        // drifts off the button before it lifts — which is
                        // also what guarantees the `.released` below always
                        // arrives to clear this again. A REAL press-and-hold:
                        // set it and let the render this unblocks show it.
                        capturePressBox.value = true
                        // `.buttonRepeatBehavior(.enabled)`: the hold IS the
                        // activation — once now, then again at the repeat
                        // cadence until the release.
                        if let repeatTimer {
                            focusManager?.focus(id: captureFocusID)
                            repeatTimer.start(lost: { capturePressBox.value = false }, action: { captureAction() })
                        }
                        return true
                    }
                    // A menu trigger fires on the press and then gets out of
                    // the way: the menu it just opened is what the drag and
                    // release belong to, so the press hands the rest of the
                    // gesture back to live hit-testing. That is what makes
                    // press-drag-release pick a row, the way a Mac menu does.
                    // There is no held moment to show here — the action (and
                    // usually the menu covering this button) both land on the
                    // same frame as the press — and hand-off means no release
                    // is guaranteed back to this handler to clear a flag it
                    // set, so this path leaves `capturePressBox` alone.
                    focusManager?.focus(id: captureFocusID)
                    captureAction()
                    mouseDispatcher?.handOffGesture()
                    if let triggeredMenu { mouseDispatcher?.pressOpenedPopup(triggeredMenu) }
                    return true
                case .released where event.button == .left:
                    // The trigger already fired on the press, and its release is
                    // the menu's: the drawn menu's backdrop covers this button,
                    // and while the menu is not on screen the dispatcher spends
                    // the release itself. Should one arrive anyway, it is
                    // consumed, but never a second activation, which would toggle
                    // the menu straight shut.
                    guard !isMenuTrigger else { return true }
                    capturePressBox.value = false
                    // A repeating button already acted while held.
                    if let repeatTimer {
                        repeatTimer.stop()
                        return true
                    }
                    // Remembering where the focus was: what the press opens
                    // gives it back there (owner ruling NR-CLICKFOCUS (a)).
                    focusManager?.focusForClick(id: captureFocusID)
                    captureAction()
                    return true
                case .dragged where repeatTimer != nil:
                    // Moving off, or about, stops the repeat, as a stepper's
                    // arrow does.
                    repeatTimer?.stop()
                    return true
                default:
                    return false
                }
            }
            // Its press is a recognizer: released off the button it acts on
            // nothing, and a gesture ranked ahead that recognizes cancels it
            // (decisions B89). Not a menu trigger's, which acts on the press,
            // nor a repeating button's, whose hold is the activation.
            if !isMenuTrigger, repeatTimer == nil {
                mouseDispatcher.fileClickRecognizer(
                    ClickRecognizer(cancel: { capturePressBox.value = false }, track: { capturePressBox.value = $0 }),
                    for: handlerID, in: context, offersHand: false)
            }
            // A pointing hand over it, where TUI's controls set their own
            // shapes: over a link-styled button always, over any other where
            // the app asks for a hand over every control (decisions A-O12-1,
            // `pointingHandCursor(over:)`); never over a menu's rows, which a
            // menu shows as a list (decisions O12, B-O12-6).
            if menuOrdinal == nil,
                style is _LinkButtonStyle || (style as? _AppearanceButtonStyle)?.appearance == .link
                    || context.environment.pointingHandCursorScope == .everythingClickable
            {
                mouseDispatcher.fileControlPointerShape(.link, for: handlerID, in: context)
            }
            buffer.hitTestRegions += buffer.frameHitRegions(
                handlerID: handlerID,
                // A menu row names itself by its ordinal: it has no focus id
                // to be found by, and a tall menu still has to scroll its
                // highlighted row into view.
                focusID: menuOrdinal.map(MenuColumn.rowRegionID) ?? persistedFocusID)
            // A drag held still over the button presses it, as a click would —
            // under `.enabled` only: an `.automatic` button does not
            // spring-load on macOS (measured on 15.8). Never a menu's trigger
            // or one of its rows: a `Menu` spring-loads under no behavior.
            if !isMenuTrigger, menuOrdinal == nil,
                context.environment.springLoadingBehavior.allows(byDefault: false),
                let session = context.environment.dragAndDropSession
            {
                session.registerSpringLoadTarget(
                    DragAndDropSession.SpringLoadTarget(
                        handlerID: handlerID, identity: context.identity, activate: effectiveAction),
                    in: context)
            }
        }

        return buffer
    }
}

extension _ButtonCore {
    /// The timer a `.buttonRepeatBehavior(.enabled)` button repeats its action
    /// on while the mouse holds it, kept at this button's identity — or `nil`,
    /// for a button that acts once, on the release.
    fileprivate func repeatTimer(context: RenderContext) -> AutoRepeatTimer? {
        guard context.environment.buttonRepeatBehavior == .enabled, let stateStorage = context.stateStorage
        else { return nil }
        return stateStorage.autoRepeatTimer(context: context, propertyIndex: StateIndex.repeatTimer)
    }
}

// MARK: - Text baselines

@MainActor extension _ButtonCore {
    /// A button may report the text baselines its style's body sets: a
    /// built-in face's, or a style of the app's own's.
    static var _providesAlignmentGuide: Bool { true }
}

// Found in review: answered "may" for every guide but an edge or centre one,
// a List built each row holding a button three times a frame, after the row
// memo had served it, to ask it for its separator guides.
@MainActor extension _ButtonCore: GuideReaching {
    /// A button reports its style's text baselines and nothing else, so a
    /// container asking for any other guide — a stack aligned on an edge or
    /// its centre, a list asking a row for its separator guides — asks it
    /// nothing, and a row that holds no other guide is not built to be asked.
    ///
    /// The style lives in the environment, not the button's type, so only
    /// the kind that every style's body is asked about can be "may": an edge,
    /// centre or custom guide a style of the app's own sets on its body is
    /// not reported.
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind == .textBaseline }
}

@MainActor extension _ButtonCore: AlignmentGuideQuerying {
    /// The guide the style's body has, asked as `renderToBuffer(context:)`
    /// draws it: a large bordered button's label row, below its face's top,
    /// is its first text baseline, as SwiftUI lines it up with the text
    /// beside it.
    ///
    /// Resolved as a measure resolves it, whatever pass asks: a question
    /// draws nothing, so it registers nothing. `nil` for every guide but a
    /// text baseline, as the button's type says (``GuideKind/mayBeReported(by:)``),
    /// however the question reaches it.
    func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        guard query.kind == .textBaseline else { return nil }
        var context = context
        context.isMeasuring = true
        if let entry = context.environment.primitiveButtonStyleChain {
            let (configuration, bodyContext) = primitiveStyling(entry, context: context)
            return entry.style.makeGuide(query, configuration: configuration, in: dimensions, context: bodyContext)
        }
        return context.environment.buttonStyle.makeGuide(
            query, in: dimensions, context: _ControlLabel.disablingContent(context, controlDisabled: isDisabled)
        ) { resolve(context: context).configuration }
    }
}
