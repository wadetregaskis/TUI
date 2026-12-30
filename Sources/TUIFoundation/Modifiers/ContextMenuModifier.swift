//  🖥️ TUI — A Terminal UI framework for Swift
//  ContextMenuModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - Context menu modifier

/// Attaches a right-click / secondary-click pop-up menu to a view — mirrors
/// SwiftUI's `contextMenu(menuItems:)`.
///
/// Right-click (or, where a terminal swallows that, **Ctrl-click**) the content
/// to open a floating menu of `Button`s anchored at the click point; selecting
/// one runs its action and closes the menu, and Escape or an outside click
/// dismisses it. Like the alert / modal presentation modifiers this is
/// *modifier infrastructure* rendered via ``Renderable`` (it is a `some View`
/// wrapper, never a public control with a `Never` body).
///
/// It lives here, below TUIMenus, whose `.contextMenu(menuItems:)` makes
/// it, because ``Link`` offers a menu of its own (Show Link, Copy Link) and
/// TUIFoundation cannot see a module built on it.
nonisolated package struct ContextMenuModifier<Content: View, MenuItems: View>: View {
    let content: Content
    let menuItems: MenuItems
    let keyboardRoute: KeyboardRoute

    // Owner ruling B63-KITTY, 2026-10-26.
    /// Whether Ctrl-Return opens the menu too, where the terminal sends it as
    /// itself (the kitty keyboard protocol), as macOS's Control-Return "Show
    /// contextual menu" does: an app's menu, but not a text control's own
    /// editing menu, ahead of whose Ctrl-Return the control's line break comes.
    let answersControlReturn: Bool

    /// Whether the modifier's host control is disabled directly (for controls
    /// such as text fields that shadow `.disabled(_:)` and store `isDisabled`
    /// instead of cascading `\.isEnabled`).
    let isDisabled: Bool

    /// How the keyboard reaches the menu.
    package enum KeyboardRoute {
        /// The content becomes a focus stop of its own, on which Shift+F10
        /// opens the menu: `.contextMenu(menuItems:)`'s, which cannot know
        /// whether its content is a control.
        case ownStop
        /// Shift+F10 opens the menu while a focus stop the content registered
        /// holds the focus, and the content gets no stop of its own: for a
        /// control that is one already, as a ``Link`` is, which would
        /// otherwise be two stops for Tab to cross. It reports nothing to a
        /// list row it is in, whose Shift+F10 opens the row's own menu. A
        /// disabled control offers no menu, to the pointer either.
        case contentStops
        // Decisions B85.
        /// ``contentStops``, and the pointer opens the menu only over the
        /// content's regions that carry a focus stop, not over its whole
        /// frame: for a text whose links are its stops, where a right-click
        /// on its other words is not a right-click on a link.
        case contentStopRegions
    }

    /// The memberwise initialiser, spelled out because the synthesized one is
    /// internal and TUIMenus makes these, for `.contextMenu(menuItems:)`.
    package init(
        content: Content, menuItems: MenuItems, keyboardRoute: KeyboardRoute = .ownStop,
        answersControlReturn: Bool = true, isDisabled: Bool = false
    ) {
        self.content = content
        self.menuItems = menuItems
        self.keyboardRoute = keyboardRoute
        self.answersControlReturn = answersControlReturn
        self.isDisabled = isDisabled
    }

    @MainActor package var body: Never {
        fatalError("ContextMenuModifier renders via Renderable")
    }
}

// SCROLL-FIT's forward shape.
/// A pulled view in the content is pulled where it stands through this
/// modifier: its content is a child at index 0,
/// a sibling step, which a column's reach test passes only for a container
/// that pulls (`RenderContext.isPulledWhereItStands`).
extension ContextMenuModifier: ScrollPlacing {}

// Measured: `Tools/SwiftUIProbes/Form rows`.
/// A context menu written on a form row is the menu of the row the form lays
/// out, which keeps its place, as SwiftUI's form keeps it (measured).
@MainActor extension ContextMenuModifier: FormRowRewrapping {
    package var formRowContent: Content { content }

    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        // The route is a type of each specialisation's own, so it is spelled
        // again for the new one.
        let route: ContextMenuModifier<V, MenuItems>.KeyboardRoute =
            switch keyboardRoute {
            case .ownStop: .ownStop
            case .contentStops: .contentStops
            case .contentStopRegions: .contentStopRegions
            }
        return ContextMenuModifier<V, MenuItems>(
            content: row, menuItems: menuItems, keyboardRoute: route, answersControlReturn: answersControlReturn,
            isDisabled: isDisabled)
    }
}

/// StateStorage property indices for ``ContextMenuModifier``. A free enum because
/// the modifier is generic (which can't hold static stored properties).
private enum StateIndex {
    static let state = 0
    static let focusID = 1
}

// MARK: - Renderable

@MainActor extension ContextMenuModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Its own child identity, so the content's / menu's @State never collides
        // with this modifier's state slot (mirrors AlertPresentationModifier).
        let contentContext = context.withChildIdentity(type: Content.self, index: 0)
        // SCROLL-FIT's forward shape: a pulled view in the content — a
        // `TextEditor`, whose editing menu this is — is handed the scroll
        // view's request through this modifier, which draws no lines of its
        // own (`PulledChromeRelay`), and the modifier is filed as holding
        // one once the content is drawn, which files it.
        defer { context.notePulledContainer(holding: { [contentContext.identity] }) }
        guard
            let relay = PulledChromeRelay(
                context: context, linesAbove: 0, linesBelow: { 0 }, addressing: contentContext.identity)
        else { return drawn(context: context, contentContext: contentContext) }
        let buffer = drawn(context: context, contentContext: relay.contentContext(contentContext))
        return relay.banded(buffer, content: buffer)
    }

    /// The content, with the menu's trigger, or under the open menu.
    private func drawn(context: RenderContext, contentContext: RenderContext) -> FrameBuffer {
        let sectionID = "contextmenu-\(context.identity.path)"
        var contentContext = contentContext
        if keyboardRoute == .ownStop {
            contentContext.environment.hasAppContextMenu = true
        }

        // In a row of a list or table with a selection menu, that menu answers
        // every secondary click — as on macOS — so this one adds nothing: no
        // trigger, no focus stop, no Shift+F10 of its own.
        guard let stateStorage = context.stateStorage,
            !context.environment.rowsYieldSecondaryClick
        else {
            return TUIView.renderToBuffer(content, context: contentContext)
        }
        let stateBox: StateBox<ContextMenuState> = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.state),
            default: ContextMenuState())
        let state = stateBox.value
        // Keep the box alive across the run loop's per-frame StateStorage GC.
        if !context.isMeasuring { stateStorage.markActive(context.identity) }

        let isEnabled = !isDisabled && context.environment.isEnabled
        // An app's `.contextMenu` (`.ownStop`) opens, and stays open, on a
        // disabled view: because SwiftUI's does (measured,
        // `Tools/SwiftUIProbes/Context menu on a disabled view (Q-A)/`), not by
        // a principle of ours. Its items are as disabled as the scope it is
        // written in (`MenuPopover.present`). A control's own menu (a link's,
        // a text field's) goes with the control.
        if state.isOpen, !isEnabled, keyboardRoute != .ownStop {
            state.close()
        }

        // CLOSED: render the content live and attach the right-click trigger. Tear
        // down a section left over from a just-dismissed menu so the page's focus
        // / scroll is restored rather than jumping.
        guard state.isOpen else {
            // The keyboard trigger runs FIRST, because it is what registers the
            // focus stop — and the content has to be told whether that stop
            // holds the focus before it draws itself. Nobody else can say so:
            // the focusable thing here is the caller's own view, so only the
            // caller can decide what part of it shows the focus (see
            // `EnvironmentValues.isFocused`).
            var isFocused: Bool?
            var stop: ActionHandler?
            let resolvedOuterStopID = matchingOuterStopID(in: context)
            if !context.isMeasuring {
                (stop, isFocused) = prepareClosedFocusStop(
                    stateBox: stateBox, sectionID: sectionID, outerStopID: resolvedOuterStopID,
                    isEnabled: isEnabled, context: context)
            }
            // Published the way `.focusable()` publishes it, so a memo inside
            // the content sees the change; the bare assignment this replaced
            // served the unfocused frame after Tab arrived.
            let unpublishedContext = contentContext
            // Clear `outerFocusStop` for descendants so nested controls don't
            // mistake an ancestor's `.focusable()` for their own.
            contentContext.environment.outerFocusStop = nil
            // Capture an inner `.focusable()` modifier's focus ID (without
            // hijacking a `Table`/`List`'s own Shift+F10 row menus).
            let focusableCapture: FocusableStopCapture? =
                (!context.isMeasuring && keyboardRoute == .ownStop && resolvedOuterStopID == nil)
                ? FocusableStopCapture(content: contentContext.identity) : nil
            contentContext.environment.enclosingContextMenuFocusCapture = focusableCapture
            // Noted only where the content is told it holds the focus: the one
            // drawing that may be drawn again, below.
            let checkpoint = isFocused == true ? RenderWalkCheckpoint(context: contentContext) : nil
            defer { checkpoint?.keep() }
            FocusRegistration.publishIsFocused(isFocused, context: context, into: &contentContext)
            var buffer = TUIView.renderToBuffer(content, context: contentContext)
            context.noteDepartureDrawnWhole(of: Content.self, at: contentContext.identity, by: Self.self)
            let sharedContentFocusID = reconcileClosedContent(
                buffer: &buffer, stateBox: stateBox, stop: stop, capturedID: focusableCapture?.focusID,
                checkpoint: checkpoint, unpublishedContext: unpublishedContext,
                isEnabled: isEnabled, context: context)
            // The click focuses the stop only where it can hold the focus: a
            // stop that cannot would be an intent left waiting for it.
            let focusID = sharedContentFocusID
                ?? resolvedOuterStopID
                ?? (stop?.canBeFocused == true ? stop?.focusID : nil)
            attachClosedTriggers(
                to: &buffer, stateBox: stateBox, focusID: focusID, isEnabled: isEnabled, context: context)
            return buffer
        }
        if !context.isMeasuring { state.needsSectionTeardown = true }

        // OPEN: render the content beneath as an inert backdrop (isolated from
        // focus / key / state) so its controls can't steal the menu's focus. NOT
        // dimmed — a context menu is a popover, not a modal.
        // Noted here too, though nothing is published: the backdrop inherits
        // its `\.isFocused`, and a slot left unvisited while the menu is up is
        // pruned — so it would come back `.first` when the menu closes and the
        // stop takes the focus back, a change nothing would clear.
        var backdropContext = contentContext
        FocusRegistration.publishIsFocused(nil, context: context, into: &backdropContext)
        var baseBuffer = TUIView.renderToBuffer(
            content, context: backdropContext.isolatedForBackground())
        ContextMenuPresentation.present(
            menuItems, over: &baseBuffer, stateBox: stateBox, sectionID: sectionID,
            overStopsOnly: keyboardRoute == .contentStopRegions, context: context)
        return baseBuffer
    }

    private func matchingOuterStopID(in context: RenderContext) -> String? {
        guard let outer = context.environment.outerFocusStop, outer.identity == context.identity else { return nil }
        return outer.id
    }

    private func prepareClosedFocusStop(
        stateBox: StateBox<ContextMenuState>, sectionID: String, outerStopID: String?,
        isEnabled: Bool, context: RenderContext
    ) -> (stop: ActionHandler?, isFocused: Bool?) {
        let state = stateBox.value
        state.tearDownSectionIfNeeded(sectionID: sectionID, in: context)
        guard keyboardRoute == .ownStop, !reportsToListRow(stateBox: stateBox, context: context) else {
            return (nil, nil)
        }
        if let outerStopID {
            if isEnabled {
                registerOpenKey(
                    stateBox: stateBox, focusIDs: [outerStopID],
                    onOpen: context.environment.menuOpenAction, context: context)
            }
            return (nil, nil)
        }
        guard !state.contentHasOwnStops else { return (nil, nil) }
        let stop = attachKeyboardTrigger(stateBox: stateBox, context: context)
        let focused = stop.map { FocusRegistration.isFocused(context: context, focusID: $0.focusID) } ?? false
        return (stop, focused)
    }

    private func reconcileClosedContent(
        buffer: inout FrameBuffer, stateBox: StateBox<ContextMenuState>, stop: ActionHandler?,
        capturedID: String?, checkpoint: RenderWalkCheckpoint?, unpublishedContext: RenderContext,
        isEnabled: Bool, context: RenderContext
    ) -> String? {
        guard !context.isMeasuring, keyboardRoute == .ownStop else { return nil }
        let state = stateBox.value
        noteContentDisabling(of: buffer, state: state, stop: stop, context: context)
        var sharedContentFocusID: String?
        if let capturedID {
            stop?.canBeFocused = false
            sharedContentFocusID = capturedID
            if isEnabled {
                registerOpenKey(
                    stateBox: stateBox, focusIDs: [capturedID],
                    onOpen: context.environment.menuOpenAction, context: context)
            }
            if !state.contentHasOwnStops {
                state.contentHasOwnStops = true
                context.requestWake(token: "contextmenu-stops-\(context.identity.path)", afterSeconds: 0)
            }
        } else if state.contentHasOwnStops {
            state.contentHasOwnStops = false
            context.requestWake(token: "contextmenu-stops-\(context.identity.path)", afterSeconds: 0)
        }
        if let checkpoint, stop?.canBeFocused == false {
            checkpoint.rollBack(context: unpublishedContext)
            var unfocusedContext = unpublishedContext
            unfocusedContext.environment.outerFocusStop = nil
            unfocusedContext.environment.enclosingContextMenuFocusCapture = nil
            FocusRegistration.publishIsFocused(false, context: context, into: &unfocusedContext)
            buffer = TUIView.renderToBuffer(content, context: unfocusedContext)
        }
        return sharedContentFocusID
    }

    private func attachClosedTriggers(
        to buffer: inout FrameBuffer, stateBox: StateBox<ContextMenuState>, focusID: String?,
        isEnabled: Bool, context: RenderContext
    ) {
        guard !context.isMeasuring else { return }
        if keyboardRoute != .ownStop, isEnabled {
            attachContentStopsTrigger(stateBox: stateBox, regions: buffer.hitTestRegions, context: context)
        }
        if keyboardRoute == .contentStopRegions {
            if isEnabled {
                ContextMenuPresentation.attachTriggerOverStops(to: &buffer, stateBox: stateBox, context: context)
            }
        } else if keyboardRoute == .ownStop || isEnabled {
            ContextMenuPresentation.attachTrigger(
                to: &buffer, stateBox: stateBox, focusID: focusID, context: context)
        }
    }

    /// Reports this menu to the list row it is in, if it is in one, for the
    /// list's Shift+F10 to open on that row (`RowEditRestrictions.rowMenus`),
    /// and answers whether it did: then the content is no focus stop of its
    /// own. Replayable, as the focus stop it stands in for is, so a row served
    /// from a memo reports it again.
    private func reportsToListRow(stateBox: StateBox<ContextMenuState>, context: RenderContext) -> Bool {
        guard let restrictions = context.environment.listRowEditRestrictions, restrictions.currentRowIndex != nil
        else { return false }
        // A disabled row's menu is not the list's to open: the keyboard
        // reaches no disabled view's menu, because SwiftUI's disabled view
        // takes no focus (`Tools/SwiftUIProbes/Context menu on a disabled view
        // (Q-A)/`). The pointer still opens it. Disabled out of this
        // modifier's sight, as its content drew last time
        // (`noteContentDisabling`).
        guard context.environment.isEnabled, !stateBox.value.contentWasDisabled else { return true }
        let onOpen = context.environment.menuOpenAction
        RowMenuReporter.report(stateBox: stateBox, onOpen: onOpen, context: context)
        context.environment.volatileReadTracker?.recordReplayableEffect()
        if let journal = context.recordingEffectJournal {
            journal.append(
                EffectJournal.Entry(kind: RowMenuReporter.kind, channelToken: context.environment.keyChannelToken) { replay in
                    RowMenuReporter.report(stateBox: stateBox, onOpen: onOpen, context: replay)
                })
        }
        return true
    }

    /// Notes whether a `.disabled(true)` disabled all of the content as it
    /// just drew, `buffer`, where this modifier's own environment is still
    /// enabled: `.disabled(true).contextMenu { … }`, or a view disabled in its
    /// own `body` (``FrameBuffer/isDisabledWhole``). The focus stop, filed
    /// before the content drew as it was last time, takes no focus while it
    /// is (``attachKeyboardTrigger(stateBox:context:)``). Where that changed,
    /// the view is drawn again, for a list row's report, made before the
    /// content drew, to be made as it now is.
    private func noteContentDisabling(
        of buffer: FrameBuffer, state: ContextMenuState, stop: ActionHandler?, context: RenderContext
    ) {
        let disabled = buffer.isDisabledWhole
        stop?.canBeFocused = !disabled
        guard disabled != state.contentWasDisabled else { return }
        state.contentWasDisabled = disabled
        context.requestWake(token: "contextmenu-disabling-\(context.identity.path)", afterSeconds: 0)
    }

    // Shift+F10 per terminal: `Documentation/Terminals/Terminal compatibility survey.md`.
    /// Makes the content a focus stop and opens the menu on **Shift+F10** while
    /// it holds focus — the keyboard route to a menu that otherwise only a
    /// right-click can reach.
    ///
    /// Shift+F10 because it is the one binding every platform with a keyboard
    /// context-menu route agrees on (Windows, GTK, every browser); macOS has no
    /// native equivalent, and a Mac keyboard has no Menu key to offer instead.
    /// It arrives as `ESC[21;2~` in iTerm2, Ghostty, Warp and xterm. Apple
    /// Terminal has no modifier encoding for function keys and sends `ESC[32~`
    /// (its alias for F18) instead; `Terminal.finalize` normalises that back to
    /// Shift+F10. A PC keyboard's Menu key does the same where the terminal reports it
    /// (``Key/menu``: under the kitty keyboard protocol only).
    ///
    /// The focus stop is the price of the feature: you cannot key a menu open on
    /// a view you cannot reach. It consumes no keys of its own
    /// (`triggerKeys: []`), so content that is already interactive keeps every
    /// binding it had.
    ///
    /// - Returns: The focus stop, or `nil` where none was registered (no focus
    ///   manager, or the menu is disabled).
    @discardableResult
    private func attachKeyboardTrigger(stateBox: StateBox<ContextMenuState>, context: RenderContext) -> ActionHandler? {
        // No stop on a disabled view, so no key opens its menu: because
        // SwiftUI's disabled view takes no focus (measured,
        // `Tools/SwiftUIProbes/Context menu on a disabled view (Q-A)/`), not by
        // a principle of ours. Not where the menu is written outside the
        // disabled part either (`.disabled(true).contextMenu { … }`, or a
        // `.disabled` in the view's own body): SwiftUI has no stop of the
        // menu's own, and the view inside takes no focus. That stop is filed,
        // where it stands in the ring, but takes no focus, as a disabled
        // control's is: as the content drew last time, and as it draws now
        // once it has (`noteContentDisabling`). The pointer still opens it.
        guard context.environment.focusManager != nil, context.environment.isEnabled else { return nil }
        let onOpen = context.environment.menuOpenAction
        let focusID = FocusRegistration.persistFocusID(
            context: context, explicitFocusID: nil,
            defaultPrefix: "contextmenu-target", propertyIndex: StateIndex.focusID)
        let stop = ActionHandler(
            focusID: focusID, action: {}, canBeFocused: !stateBox.value.contentWasDisabled, triggerKeys: [])
        FocusRegistration.register(context: context, handler: stop, focusID: focusID)

        registerOpenKey(stateBox: stateBox, focusIDs: [focusID], onOpen: onOpen, context: context)
        return stop
    }

    /// Opens the menu on **Shift+F10** while one of the focus stops the
    /// content just registered holds the focus — ``KeyboardRoute/contentStops``.
    /// They are the ids its hit-test regions carry, which is how an enclosing
    /// `ScrollView` finds them too. Content with none has no keyboard route to
    /// the menu, as it has none to anything else.
    private static func contentStopIDs(in regions: [HitTestRegion]) -> [String] {
        var focusIDs: [String] = []
        for case let focusID? in regions.map(\.focusID) where !focusIDs.contains(focusID) {
            focusIDs.append(focusID)
        }
        return focusIDs
    }

    private func attachContentStopsTrigger(
        stateBox: StateBox<ContextMenuState>, regions: [HitTestRegion], context: RenderContext
    ) {
        guard context.environment.focusManager != nil, context.environment.isEnabled else { return }
        let focusIDs = Self.contentStopIDs(in: regions)
        guard !focusIDs.isEmpty else { return }
        registerOpenKey(
            stateBox: stateBox, focusIDs: focusIDs, onOpen: context.environment.menuOpenAction, context: context)
    }

    /// Registers the Shift+F10 handler for `focusIDs`. Replayable, as
    /// `onKeyEvent`'s is: a memo serving the content makes the registration
    /// again from its journal, in the section it was made in.
    private func registerOpenKey(
        stateBox: StateBox<ContextMenuState>, focusIDs: [String], onOpen: MenuOpenAction?, context: RenderContext
    ) {
        let sectionID = context.environment.activeFocusSectionID
        let answersControlReturn = answersControlReturn
        ContextMenuKeyRegistrar.register(
            stateBox: stateBox, focusIDs: focusIDs, onOpen: onOpen, answersControlReturn: answersControlReturn,
            sectionID: sectionID, context: context)
        context.environment.volatileReadTracker?.recordReplayableEffect()
        if let journal = context.recordingEffectJournal {
            journal.append(
                EffectJournal.Entry(
                    kind: ContextMenuKeyRegistrar.kind, channelToken: context.environment.keyChannelToken
                ) { replay in
                    ContextMenuKeyRegistrar.register(
                        stateBox: stateBox, focusIDs: focusIDs, onOpen: onOpen,
                        answersControlReturn: answersControlReturn, sectionID: sectionID, context: replay)
                })
        }
    }
}

/// A list row's context menu reported to its list, shared by the live render
/// and by a memo replaying it.
@MainActor
private enum RowMenuReporter {
    /// The journal kind of the report.
    static let kind = EffectJournal.Kind("contextMenu.listRow")

    /// Reports the menu in `stateBox` to the list row `context` is drawing.
    static func report(stateBox: StateBox<ContextMenuState>, onOpen: MenuOpenAction?, context: RenderContext) {
        guard let restrictions = context.environment.listRowEditRestrictions,
            let row = restrictions.currentRowIndex
        else { return }
        restrictions.reportRowMenu(row: row) {
            ContextMenuPresentation.openFromKeyboard(stateBox, onOpen: onOpen)
        }
    }
}

/// The Shift+F10 handler a closed context menu registers, shared by the live
/// render and by a value memo replaying it — see `EffectJournal`.
@MainActor
private enum ContextMenuKeyRegistrar {
    /// The journal kind of the registration.
    static let kind = EffectJournal.Kind("contextMenu.openKey")

    /// Adds the handler that opens the menu on Shift+F10 — and on Ctrl-Return
    /// as itself, where `answersControlReturn` — while one of `focusIDs` holds
    /// the focus, to `context`'s key dispatcher in `sectionID`. It looks the dispatcher and the focus manager up in
    /// `context`, so a replay registers into, and asks, the services of the
    /// frame that serves it.
    static func register(
        stateBox: StateBox<ContextMenuState>, focusIDs: [String], onOpen: MenuOpenAction?,
        answersControlReturn: Bool, sectionID: String?, context: RenderContext
    ) {
        // The focus manager, weakly, and not the context: the key dispatcher
        // holds this handler, and the context holds the key dispatcher — kept
        // here, it kept the app's state, cache, managers and dispatchers alive
        // after its loop (scroll lane review 3).
        let focusManager = context.environment.focusManager
        context.environment.keyboardShortcutRegistry?.noteContextMenu { [weak focusManager] in
            guard let focusManager else { return false }
            return focusIDs.contains { focusManager.isFocused(id: $0) }
        }
        context.environment.keyEventDispatcher!.addHandler(
            sectionID: sectionID, hearsCommandChords: true
        ) { [weak focusManager] event in
            guard event.opensContextMenu || (answersControlReturn && event.isControlReturn), let focusManager,
                focusIDs.contains(where: { focusManager.isFocused(id: $0) })
            else { return false }
            // Opened from the keyboard, which has no other way to point at a
            // row: on the first item, written back through the box (see
            // `ContextMenuPresentation.attachTrigger`). The write is not
            // load-bearing today: the row that holds the focus is never stored,
            // its focus registration declaring itself a side effect — it keeps
            // the menu opening if that ever changes.
            ContextMenuPresentation.openFromKeyboard(stateBox, onOpen: onOpen)
            return true
        }
    }
}

// MARK: - Layoutable

@MainActor extension ContextMenuModifier: Layoutable {
    /// The menu is presented *over* the content, so the layout footprint is just
    /// the content — and forwarding keeps the focus-section / trigger side effects
    /// on the render pass, never a measure.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: contentMeasureContext(context))
    }

    /// The context the content is measured in: at its own child identity, as
    /// the render walk draws it, and one environment application deeper, as
    /// `publishIsFocused` makes the render walk's — by hand, because a measure
    /// must not note.
    fileprivate func contentMeasureContext(_ context: RenderContext) -> RenderContext {
        var contentContext = context.withChildIdentity(type: Content.self, index: 0)
        contentContext.environmentApplicationDepth += 1
        return contentContext
    }
}

// MARK: - Seeing Through the Wrapper

// Hunt H-63, measured: `Tools/SwiftUIProbes/Traits through layers and menus (H-63)/traits.out`.
// Groups: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// The content's traits are the view's: a z-index, a tag, a row badge, a
/// layout priority and a spacing preference written inside `.contextMenu { }`
/// reach the container that reads them — `Text(x).tag(x).contextMenu { … }` is
/// a static `List` row's tag, and `.badge(n).contextMenu { … }` its badge — as
/// SwiftUI's do (measured). Written on a group, it is put round each member,
/// each with the menu, as SwiftUI's is: the members stay two children, two
/// list rows.
///
/// ``SingleContentWrapper/_keepsContentGeometry`` stays `false`: the content
/// is drawn at a child identity of its own, and a guide inside a menu stops at
/// it, as before.
@MainActor extension ContextMenuModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    package func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    package var wrappedContent: Content { content }

    /// The context its measure hands its content (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? {
        contentMeasureContext(context)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension ContextMenuModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension ContextMenuModifier: GridRowProviding where Content: GridRowProviding {}

// MARK: - App context menu presence

extension EnvironmentValues {
    /// Render-neutral flag set when an explicit app `.contextMenu` wraps the subtree,
    /// so built-in secondary-click menus (such as an image's "Copy Image") yield to it.
    private struct HasAppContextMenuKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
        static let defaultValue = false
    }

    /// Whether an enclosing `.contextMenu` handles secondary clicks in this subtree.
    package var hasAppContextMenu: Bool {
        get { self[HasAppContextMenuKey.self] }
        set { self[HasAppContextMenuKey.self] = newValue }
    }
}
