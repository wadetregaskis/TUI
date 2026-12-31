//  🖥️ TUI — A Terminal UI framework for Swift
//  InputHandler.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

// MARK: - Input Handler

// Owner's ruling A53-KEYBOARD-DRAG: the keyboard carries a drag. Layer 0.5
// since `6df636cd` (2026-07-31); layer 3.5 reached only on fall-through since
// `2a106663` (2026-07-09); owner's ruling O-11 (a) (2026-11-21): an app's
// shortcut on an arrow beats the focus system's move.
/// Dispatches key events through a five-layer priority chain (layers 0–4) plus
/// four refinements wedged between them — the ESC pre-route, a carried drag,
/// layer 0.5 and layer 3.5, described after the list.
///
/// Ahead of them all comes the **focus path**: SwiftUI's `onKeyPress` handlers
/// on the views that contain the focused control, outermost first, as SwiftUI
/// asks them. They are focus-gated, which is what makes it safe to ask them
/// before even a focused text input. The same path is asked again, innermost
/// first, for SwiftUI's move, exit and delete **commands**, inside the focus
/// system's dispatch (Layer 0 or 3): after the focused control lets the key go,
/// before the focus system moves the focus with an arrow, and so before the
/// app's shortcuts.
///
/// The dispatch order is:
/// 0. **Text input** (conditional) — a focused `TextField`/`SecureField`/
///    `TextEditor` consumes the event first, except an Emacs editing chord
///    that an app's keyboard shortcut is registered on (see
///    `textInputGivesWay(_:)`)
/// 1. **Status bar** — items with actions
/// 2. **View handlers** — registered via `onKeyEvent` modifiers
/// 3. **Focus system** (conditional) — Tab/Shift+Tab navigation, Enter/Space
///    on focused buttons
/// 4. **Default bindings** — Control-Q (quit), undo and redo (``UndoShortcuts``),
///    Ctrl-Z where neither binds it (a suspend, which stops the whole
///    foreground process group as the terminal's ⌃Z would), F1 (the list of shortcuts), `t`
///    (theme), `a` (appearance)
///
/// Layers 0 and 3 are mutually exclusive, gated on
/// `focusManager.hasTextInputFocus`: when a text-input element is focused,
/// layer 0 runs and layer 3 is skipped. If a layer consumes the event,
/// subsequent layers are skipped. Layer 0 runs after layer 2 instead while a
/// drop-down is open without the focus
/// (``KeyEventDispatcher/grabIsAheadOfTextInput``).
///
/// The four refinements, all in `handle(_:)`:
/// - An open modal that has claimed Escape is routed through the focus system
///   ahead of layer 1, so a page-level `onKeyEvent` cannot close the page out
///   from under an open drop-down. Declined there means declined: layer 3 must
///   not offer the same event twice.
/// - **A carried drag**, ahead of everything but a screen selection: while the
///   keyboard carries a drag (Ctrl-R on a focused `.draggable`), Tab and the
///   arrows move it among the stops that can take it, Return drops it and
///   Escape puts it back (`DragAndDropSession.handleCarryKey(_:)`).
/// - **Layer 0.5**, also ahead of the status bar: while a drag is in flight the
///   arrow and paging keys scroll whatever the pointer is OVER — that is how an
///   off-screen drop destination is reached without letting go, and every layer
///   below would spend the key on the focused control instead.
/// - **Layer 3.5**, between the focus system and the default bindings: an
///   app's `.keyboardShortcut` fires — Return the default button and Escape the
///   cancel button, à la SwiftUI's `.keyboardShortcut(.defaultAction)` /
///   `.keyboardShortcut(.cancelAction)`, and any other key equivalent the
///   app registered. Reached only when the focused control let the key fall
///   through — or when layer 0 skipped a focused text
///   control because the chord is an editing command that gives way to an app
///   shortcut on it (``KeyboardShortcutRegistry/hasAppShortcut(for:)``). An
///   arrow the focused control let go reaches it before the focus system can
///   move the focus with it, when the app bound a shortcut to that arrow, bare
///   or with any modifier.
///
/// A ⌘ chord, which only the kitty keyboard protocol delivers, takes none of
/// this: it reaches the focus path's `onKeyPress` handlers and the app's
/// shortcuts, and nothing that matches a bare key (`dispatchCommandChord(_:)`).
/// A key held with Control, or with Option on a key that types nothing, goes
/// down the whole chain, but only what binds it by its chord takes it: the
/// focused control only where it takes the chord (`CommandChordScreening`),
/// a view handler only where it hears chords, and the focus system never
/// moves for one. So ⌃↩ presses no default button.
internal struct InputHandler {
    /// The status bar state for item-level event handling.
    let statusBar: StatusBarState

    /// The key event dispatcher for view-registered handlers.
    let keyEventDispatcher: KeyEventDispatcher

    /// The focus manager for Tab navigation and focused element activation.
    let focusManager: FocusManager

    /// The palette manager for theme cycling (`t` key).
    let paletteManager: ThemeManager<any Palette>

    /// The appearance manager for appearance cycling (`a` key).
    let appearanceManager: ThemeManager<Appearance>

    /// The app's keyboard shortcuts — default and cancel buttons and any other
    /// key equivalent. Fired at layer 3.5, after the focused control declines
    /// the key; asked BEFORE layer 0 too, without firing, whether an app
    /// shortcut is on a chord a focused text control would take, so the
    /// control can give way to it.
    let keyboardShortcuts: KeyboardShortcutRegistry

    /// The drag-and-drop session, consulted before every other layer while a
    /// drag is in flight so the navigators reach the view under the pointer.
    let dragAndDropSession: DragAndDropSession?

    /// The tooltip state, for the help key. Optional and defaulted so a test
    /// harness driving the chain need not wire a service it is not exercising.
    var tooltipState: TooltipState?

    /// The mouse dispatcher, which knows where the frame on screen cut a text
    /// to fit, for the help key. Optional and defaulted, as ``tooltipState``
    /// is.
    var mouseEventDispatcher: MouseEventDispatcher?

    /// The bell rung for a key press nothing took — the app's, set by the
    /// runner. `nil` (a test harness) rings nothing.
    var unhandledKeyBell: TerminalBell?

    /// The list of shortcuts F1 shows. Optional and defaulted, as
    /// ``tooltipState`` is.
    var shortcutOverlay: KeyboardShortcutOverlay?

    /// The settings panel F2 opens: the scene presenter's. Optional and
    /// defaulted, as ``tooltipState`` is.
    var settingsPanel: SettingsPanel?

    /// Called when the user requests to quit the application.
    let onQuit: () -> Void

    /// Invoked when Ctrl-Z falls through every layer unconsumed — the runner
    /// asks its loop for a suspend, served between frames as a `SIGTSTP` is,
    /// but stopping the whole foreground process group.
    let onSuspend: () -> Void

    /// The app's undo manager, whose undo and redo keys (``undoKeys``) are
    /// default bindings: an app's own shortcut on the chord comes first.
    /// Optional and defaulted, as ``tooltipState`` is, for a test harness that
    /// does not exercise it.
    var undoManager: UndoManager?

    /// The app's undo and redo keys, as the scene set them
    /// (``Scene/undoShortcuts(_:)``) — the app's, published each frame, in a
    /// running app; TUI's defaults by default.
    var undoKeys = AppUndoKeys()

    /// TUI's selection of what is on the screen, whose copy and clear keys
    /// come before every layer while a selection is drawn. Optional and
    /// defaulted, as ``tooltipState`` is.
    var screenSelection: ScreenSelection?

    /// The user's quit key, as the byte a legacy encoding sends for it
    /// (`Terminal.quitKeyByte`: ⌃\\'s 0x1C unless they moved it), asked when
    /// a Control chord nothing took arrives; `nil` where there is none.
    /// Defaulted, as ``undoManager`` is, for a test harness that does not
    /// exercise it.
    ///
    /// While the quit key is live the driver turns the byte into `SIGQUIT`
    /// before the app reads it, so the chord reaches the chain as a kitty
    /// keyboard protocol report, which the terminal sends in its place, or
    /// as the byte where the driver's quit is masked because the app binds
    /// a chord it could be (`Terminal.maskQuitKey(for:)`). The app's
    /// bindings are offered it first, as any key, and ``handle(_:)`` does
    /// what the driver would have only if none takes it (``onQuitKey``).
    var quitKey: () -> UInt8? = { nil }

    /// Invoked when the user's quit key is to quit at once, nothing taking it
    /// and nothing left to ask: the runner sends `SIGQUIT` to the app's process
    /// group, as the driver does for the byte (`QuitKeyReport`).
    var onQuitKey: () -> Void = {}

    /// Whether quitting asks first, and the dialog that does: the app's, in a
    /// running app. `nil` (a test harness that isn't exercising it) asks nothing:
    /// the quit key and ⌃\ quit.
    var quitPrompt: QuitPrompt?

    /// Which chords a key that arrives as ⌃\ may be instead — ⌃4, and ⌃|
    /// and ⌃⇧\: those the host may send ⌃\\'s 0x1C for in its legacy
    /// encoding, as measured of it or assumed of one not measured
    /// (`TerminalClient.quitByteAliases(_:)`), while the terminal is in that
    /// encoding; none under the kitty keyboard protocol. Asked for a ⌃\
    /// nothing took. Defaulted, as ``quitKey`` is.
    var quitByteAliasing: () -> TerminalClient.QuitByteAliases = { [] }

    /// Asks for the whole screen to be written again by the next frame
    /// (`ScreenRedraw`): F5, and the View menu's Redraw. Defaulted, as
    /// ``quitKey`` is, for a test harness that does not exercise it.
    var onRedraw: () -> Void = {}

    /// Puts up the Message Log sheet, where the app's output is kept: the View
    /// menu's Message Log…. Defaulted, as ``onRedraw`` is.
    var onShowOutput: () -> Void = {}
}

// MARK: - Internal API

extension InputHandler {
    /// Sends the pointer's tooltip away for a key going down — any but the
    /// help key, which reveals the focused view's instead
    /// (`TooltipState.noteKeyPress()`).
    ///
    /// - Returns: Whether one went, so the frame that takes it away is drawn
    ///   whether or not anything takes the key.
    func silencePointerTooltip(for event: KeyEvent) -> Bool {
        guard event.phase != .release, let tooltipState, event.key != tooltipState.helpKey else { return false }
        return tooltipState.noteKeyPress()
    }

    /// Dispatches a key event through the five-layer priority chain.
    ///
    /// - Parameter event: The key event to handle.
    /// - Returns: `true` if some layer consumed the event. The run loop uses
    ///   this to request a render — a consumed key has, by definition, done
    ///   something (moved focus, activated a control, typed text, cycled the
    ///   theme), and much of that mutates state the demand-driven loop can't
    ///   otherwise observe. In particular `ItemListHandler`/`FocusManager` move
    ///   their focus/scroll position through plain stored properties, not
    ///   `@State`, so nothing calls `setNeedsRender()` for them; without this
    ///   signal arrow-key navigation in a `List` would change the selection but
    ///   never repaint. (Symmetric with the mouse path, which already re-renders
    ///   when a handler consumes an event.) An unconsumed key returns `false`
    ///   so a genuine no-op key doesn't wake the loop.
    @discardableResult
    @MainActor
    func handle(_ event: KeyEvent) -> Bool {
        // A key acts from the focused view: an object several views hold
        // reads that view's holder's environment meanwhile (B-DYNVFIX-3 (c)).
        let taken = StateRegistration.dispatching(from: focusManager.focusedIdentity) { dispatchKey(event) }
        // A key press nothing took rings the bell, as an unhandled key does
        // on a Mac (NSBeep): typing at a page with nothing to type into,
        // an arrow at the end of a list that has nowhere to go. A release, or
        // a repeat the kitty keyboard protocol reports as one, rings nothing:
        // the press already did.
        if !taken, event.phase == .press { unhandledKeyBell?.ring() }
        return taken
    }

    /// Offers `event` to the chain's layers in order, reporting whether one
    /// took it.
    @MainActor
    private func dispatchKey(_ event: KeyEvent) -> Bool {
        // A release goes to the focus path's key-press handlers and nowhere
        // else. Every other layer acts on a key going down, and a release
        // offered to them would act a second time for one keystroke. Only a
        // terminal speaking the kitty keyboard protocol sends one; a repeat,
        // which it also reports, is a press to every layer, as the legacy
        // encodings' identical copies always were.
        guard event.phase != .release else { return handleRelease(event) }
        if event.command { return dispatchCommandChord(event) }
        // Layer -1, while a selection of the screen is drawn: the app's ⌘C
        // (Ctrl-C by default) copies it, and Escape clears it. Ahead of
        // everything, the focused text input included: the selection is the
        // newest thing the user did — any left press clears it, and so does any
        // key a text input takes (layer 0) — so a field focused before the drag
        // must not copy its own older selection instead. An app's own shortcut
        // on the key comes first even so (Q1215-TABKEY).
        if let taken = screenSelection?.handleKey(event, appShortcutClaims: appShortcutClaims) { return taken }
        // A drag the keyboard carries takes the keys that carry it, drop it
        // and put it back, ahead of the focused control (A53-KEYBOARD-DRAG).
        if let taken = dragAndDropSession?.handleCarryKey(event) { return taken }
        if event.isControlReturn { return dispatchControlReturn(event) }
        if dispatchPress(event) { return true }

        // A character Option composed (`ƒ` for ⌥F, where the terminal does
        // not send Option as Alt — Ghostty's default) that nothing took goes
        // round once more as the Option chord on its key: a menu's letter, ⌥?
        // for every tooltip, ⌥⇧- for redo, an app's ⌥ shortcut. Here and not
        // in one registry, so every layer that matches chords sees it; a text
        // field has already typed the character, and type select declines it
        // (`TypeSelectBuffer.takes(_:)`). The owner's list #36 and #39.
        if let chord = event.optionChord { return dispatchPress(chord) }

        // Ctrl-H, I, J, M and [ arrive as themselves only where the kitty
        // keyboard protocol is on. Everywhere else they arrive as Backspace,
        // Tab, Return and Escape, and hands have learnt them as those: Ctrl-[
        // to leave, Ctrl-H to rub out. So a chord nothing took goes round once
        // more as the key it would have been — a binding on the chord still
        // wins, and an unbound one does what it always did.
        if let legacy = event.legacyControlEquivalent {
            return dispatchPress(legacy)
        }

        // ⌃\ in a legacy encoding is the byte 0x1C, which some terminals
        // send for ⌃4, ⌃| and ⌃⇧\ as well. Nothing in the byte says which,
        // so ⌃\ is asked first (a binding on it wins), and an unbound one
        // goes round once more as each of the others the host may send it
        // for — to the bindings the app declared for them alone, so a ⌃4
        // shortcut fires, while a handler that hears every key, or a field's
        // digits, hears the byte once, as ⌃\ (`dispatchToDeclaredBindings(_:)`).
        for alias in event.quitByteAliases(on: quitByteAliasing()) where dispatchToDeclaredBindings(alias) {
            return true
        }

        // The user's quit key, where nothing took it: what the driver would
        // have done had it had the byte — `SIGQUIT`. It gets here as a kitty
        // keyboard protocol report, which the driver never sees, or as the
        // byte itself where the driver's quit is masked because the app
        // declares a binding the byte could be for
        // (`Terminal.maskQuitKey(for:)`). A binding on the chord takes it
        // first, as it takes any key: the owner's rule (2026-10-06), that an
        // app's own ⌃\ overrides the quit. By default it asks first.
        if let byte = event.legacyControlByte, byte == quitKey() {
            runQuitKey(event)
            return true
        }
        return false
    }

    /// The user's quit key, ⌃\, where nothing took it: a hung app's way out,
    /// which a person may press for a hung app that is merely slow. So on a
    /// responsive app it asks first, whatever else holds the quit keys, as a
    /// signal has never asked what they thought; pressed again while that is up
    /// it quits at once (a key held down repeating does not count as pressing
    /// it again). `onQuitKey` where it asks nothing, as the driver would.
    ///
    /// A hung app reads no key, and `UnreadQuitKeyWatch` quits for it.
    private func runQuitKey(_ event: KeyEvent) {
        guard let quitPrompt, quitPrompt.asks(before: .signalKey) else {
            onQuitKey()
            return
        }
        if quitPrompt.isAsking || (statusBar.asksBeforeQuit && statusBar.holdsQuit) {
            if event.phase != .repeat { onQuitKey() }
        } else if statusBar.asksBeforeQuit {
            requestQuit(.signalKey)
        } else {
            quitPrompt.ask(pressAgainKey: event.chordName, then: onQuit)
        }
    }

    // Owner's ruling B63-KITTY (2026-10-26): Ctrl-Return is layered as macOS
    // layers it. Its last step, Return where nothing took it, went with the
    // owner's ruling MODKEY-1 (2026-12-09): a recognised Ctrl-Return is not
    // Return, as macOS's is not (Tools/SwiftUIProbes/Modified Return and the
    // default button (MODKEY-1)/).
    /// Ctrl-Return, which arrives as itself only where the terminal speaks the
    /// kitty keyboard protocol — every legacy encoding sends a plain CR, which
    /// is Return and never comes here — offered as macOS layers it:
    ///
    /// 1. to the app: its key handlers on the way to the focused view, then
    ///    its keyboard shortcuts (an app's ⌘↩ is Ctrl-Return under
    ///    `.commandKey(.control)`), then the handlers it registered;
    /// 2. to a context menu on what has the focus, as macOS's Control-Return
    ///    "Show contextual menu": an app's `.contextMenu` answers the chord
    ///    itself, and where no text input has the focus it goes round as the
    ///    context-menu key, Shift-F10, so a list's or a tab's row menu opens
    ///    too. A text control's own editing menu is not one of them: its
    ///    line break comes first;
    /// 3. to the focused control as itself, where a vertical text field reads
    ///    it as a line separator (U+2028), the text system's
    ///    `insertLineBreak:`, and a text editor breaks the line.
    ///
    /// Nothing having taken it, it does nothing: it is not the Return the
    /// legacy encodings would have sent, so it presses no default button and
    /// submits no field, as on macOS.
    ///
    /// On macOS the terminal itself may keep the chord for its own contextual
    /// menu, and then it never arrives: nothing relies on it alone.
    @MainActor
    private func dispatchControlReturn(_ event: KeyEvent) -> Bool {
        if focusPathHearsKeys, let focused = focusManager.focusedIdentity,
            keyEventDispatcher.dispatchFocusPath(event, focusedIdentity: focused, stage: .keyPress)
        {
            focusManager.noteInputToFocusedControl()
            return true
        }
        if keyboardShortcuts.trigger(
            for: event, activePane: focusManager.activePaneID, reachesPage: !focusManager.activeSectionIsModal,
            modalSection: focusManager.activeModalSectionID)
        {
            return true
        }
        if keyEventDispatcher.dispatch(event) { return true }
        if !focusManager.hasTextInputFocus,
            dispatchPress(KeyEvent(key: .f10, alt: event.alt, shift: true, phase: event.phase))
        {
            return true
        }
        return dispatchPress(event, appHasHeard: true)
    }

    // Decisions D1K, B-D1K-1: a ⌘ chord is kept from every bare-key layer here.
    /// The chain for a ⌘ chord, which only a terminal speaking the kitty
    /// keyboard protocol delivers: the focus path's `onKeyPress` handlers,
    /// which see `.command` in its modifiers as in SwiftUI, then the app's
    /// shortcuts — which hold a real-⌘ trigger only where the app asked for
    /// one (`View.keyboardShortcutsMatchCommand(_:)`), so by default none
    /// does. Nothing else: every other layer matches a key by its character
    /// and the modifiers it knows, and would take ⌘K for a bare `k` — a text
    /// field would type it, type select would search for it, the status bar,
    /// `t` and `a` and an `onKeyEvent` handler would fire. Keeping the chord
    /// from them is the one place that refusal is made, rather than in each
    /// of them.
    ///
    /// Not while an open drop-down holds the keyboard, as the focus path is
    /// not (``focusPathHearsKeys``): an app's shortcut must not fire from
    /// under it.
    private func dispatchCommandChord(_ event: KeyEvent) -> Bool {
        guard focusPathHearsKeys else { return false }
        if let focused = focusManager.focusedIdentity,
            keyEventDispatcher.dispatchFocusPath(event, focusedIdentity: focused, stage: .keyPress)
        {
            focusManager.noteInputToFocusedControl()
            return true
        }
        return keyboardShortcuts.trigger(
            for: event, activePane: focusManager.activePaneID, reachesPage: !focusManager.activeSectionIsModal,
            modalSection: focusManager.activeModalSectionID)
    }

    /// State carried between the pre-overlay and overlay/focus stages of
    /// ``dispatchPress(_:appHasHeard:)``.
    private struct PressDispatchState {
        var textInputWaits = false
        var focusDeclinedEscape = false
    }

    /// The five-layer chain for a key going down or repeating — everything
    /// ``handle(_:)`` does but the release and the legacy fallback.
    ///
    /// - Parameter appHasHeard: Whether the app's key handlers and shortcuts
    ///   were offered `event` already, and left it: they aren't offered it again.
    @MainActor
    private func dispatchPress(_ event: KeyEvent, appHasHeard: Bool = false) -> Bool {
        var state = PressDispatchState()
        return dispatchPreOverlay(event, appHasHeard: appHasHeard, state: &state)
            || dispatchOverlayAndFocus(event, appHasHeard: appHasHeard, state: state)
            || dispatchGlobalFallbacks(event, appHasHeard: appHasHeard)
    }

    /// Focus path `onKeyPress`, early Layer 0 text input, modal-claimed ESC
    /// pre-route, focused `.onExitCommand`, Layer 0.5 mid-drag navigators, and
    /// Layer 1 status bar items.
    @MainActor
    private func dispatchPreOverlay(
        _ event: KeyEvent, appHasHeard: Bool, state: inout PressDispatchState
    ) -> Bool {
        // The focus path: SwiftUI's `onKeyPress` handlers on the way to the
        // focused view, outermost first, BEFORE the focused control has the
        // key — a text input included, so a `.handled` letter is never typed.
        // That is SwiftUI's order (macOS 15), and it is safe here only because
        // these handlers are focus-gated: one cannot take typing from a field
        // it does not contain, as a focus-blind `onKeyEvent` at Layer 2 could.
        if !appHasHeard, focusPathHearsKeys, let focused = focusManager.focusedIdentity,
            keyEventDispatcher.dispatchFocusPath(event, focusedIdentity: focused, stage: .keyPress)
        {
            // Taken on its way to the focused control: input all the same, so
            // a focus the manager chose by itself now counts as held (B35).
            focusManager.noteInputToFocusedControl()
            return true
        }

        // Layer 0: Text input (conditional). When a text-input element
        // (TextField/SecureField) is focused, let it handle the event FIRST.
        // This ensures printable characters, backspace, delete, arrows, home,
        // end, and enter reach the text field before any other layer can
        // intercept them.
        //
        // Only structural/navigation keys that the text field does NOT consume
        // (Escape, Tab, unhandled Ctrl+shortcuts) fall through to other layers.
        // Mutually exclusive with Layer 3 (focus system), which is skipped
        // below when text input has focus.
        //
        // The one key the text input is not offered: an editing chord it
        // gives up to an app shortcut. It goes on down the chain as a chord
        // the input does not bind would, and Layer 3.5 fires the shortcut.
        //
        // And mid-drag the navigators come first (``offerToTextInput(_:)``).
        //
        // It waits its turn behind a drop-down that is open without the focus
        // (a pop-up `Picker` opened by its `isPresented:` binding), whose keys
        // are a Layer 2 handler: the drop-down holds the keyboard, so the
        // arrows, a typed letter and Return are its own, and the text input is
        // offered only what the drop-down leaves, below Layer 2.
        state.textInputWaits = focusManager.hasTextInputFocus && keyEventDispatcher.grabIsAheadOfTextInput
        if focusManager.hasTextInputFocus, !state.textInputWaits, offerToTextInput(event) {
            return true
        }

        // Modal-claimed ESC: when an open Picker drop-down (or similar
        // transient surface) has signalled "I own ESC for this frame" by
        // setting `escapeLabelOverride`, route the key through the focus
        // system *before* the status bar or any view-registered handler
        // gets a shot. Otherwise a page-level onKeyEvent that returns to
        // the menu (the example app's ContentView, for one) would close
        // the page out from under the open drop-down.
        //
        // Declined here means declined: layer 3 below must not offer the
        // SAME event to the focus system a second time — a dispatch can
        // have side effects (a list consuming its one-shot ESC claim, a
        // handler advancing internal state) even when it returns false.
        if event.key == .escape, statusBar.escapeLabelOverride != nil,
            !focusManager.hasTextInputFocus
        {
            if focusManager.dispatchKeyEvent(event, commands: focusedViewCommands) {
                return true
            }
            state.focusDeclinedEscape = true
        }

        // The exit command (`.onExitCommand`) of a view that holds or contains
        // the focus answers Escape before the status bar's items and the
        // page's own key handlers, as the view nearest the focus answers
        // first in SwiftUI: an app's "⎋ back" bound to Escape took the key
        // from a focused board whose exit command was to fill it again. Only
        // the command stage, which nothing but an exit command answers
        // Escape at — a control's own Escape still comes after the bar.
        if event.key == .escape, !state.focusDeclinedEscape, !focusManager.hasTextInputFocus,
            focusedViewCommands(event)
        {
            return true
        }

        // Layer 0.5: mid-drag navigators. While something is in hand they
        // scroll whatever the pointer is over — reaching a destination that is
        // off screen without letting go — and they must beat every layer below,
        // all of which would otherwise spend them on the focused control (a
        // page-level `onKeyEvent` returning to the menu, the source list moving
        // its own selection). Declines unless a drag is actually in flight AND
        // the pointer is over something that drag could land in.
        if dragAndDropSession?.handleDragNavigator(event) == true {
            return true
        }

        // Layer 1: Status bar items with actions
        return statusBar.handleKeyEvent(event)
    }

    /// Layers 2 and 2.5 view handlers and open-menu type select, late Layer 0
    /// text input behind an unfocused drop-down, Layer 2.75 help key, and
    /// Layer 3 focus system dispatch.
    @MainActor
    private func dispatchOverlayAndFocus(
        _ event: KeyEvent, appHasHeard: Bool, state: PressDispatchState
    ) -> Bool {
        // Layer 2: View-registered key handlers (onKeyEvent, Menu arrow keys).
        //
        // Layer 2.5: an open menu's type select. The menu holds the keyboard
        // without holding the focus, so it is asked here, where a focused
        // list's type select is asked at layer 3: after the menu's own keys,
        // and by the same rule — it takes every character type select takes,
        // and no bare-key binding below hears one (B77-KEYTIME).
        if !appHasHeard && keyEventDispatcher.dispatch(event) || openMenuTypeSelect(event) {
            return true
        }

        // Layer 0, late: the text input that waited behind an unfocused
        // drop-down has what the drop-down left. That is Tab and F7, which
        // close the drop-down and then move the focus on from the field, as
        // they do from a focused picker.
        if state.textInputWaits, offerToTextInput(event) {
            return true
        }

        // Layer 2.75: the help key in a list or a table, which would take it
        // for type select, where the row the keyboard is on has something to
        // show. After the app's own handlers and the open menu's type select,
        // which both come before the focused control.
        if !appHasHeard, !focusManager.hasTextInputFocus, let tooltipState,
            tooltipState.showsHelpAheadOfTypeSelect(
                for: event, focusManager: focusManager, screen: mouseEventDispatcher)
        {
            return true
        }

        // Layer 3: Focus system (Tab navigation, Enter/Space on focused buttons)
        // Skipped when text-input has focus since it was already dispatched
        // above — and when the modal-claimed ESC pre-route already offered
        // this very event and was declined.
        // An arrow the focused control left goes to an app's shortcut on it
        // before the focus moves with it (O-11 (a)), and so do Tab, ⇧⇥, ⌃⇥,
        // F7 and ⇧F7 (Q1215-A, Q1215-TABKEY): declined here, Layer 3.5 fires it.
        return !focusManager.hasTextInputFocus && !state.focusDeclinedEscape
            && focusManager.dispatchKeyEvent(
                event, commands: focusedViewCommands, appShortcutClaims: appShortcutClaims)
    }

    /// Layer 3.5 semantic shortcuts and Layer 4 default bindings (quit, undo
    /// and redo, Ctrl-Z suspend, and global chrome shortcuts).
    @MainActor
    private func dispatchGlobalFallbacks(_ event: KeyEvent, appHasHeard: Bool) -> Bool {
        // Layer 3.5: semantic shortcut actions — the default button
        // (Return/Enter) and the cancel button (Escape), à la SwiftUI's
        // `.keyboardShortcut(.defaultAction / .cancelAction)`. Reached only
        // when the focused control let the key fall through: a TextEditor
        // inserting a newline, a list activating its row, or a focused
        // Button firing itself all consumed it earlier (macOS responder-
        // chain semantics); a TextField without `onSubmit` deliberately
        // lets Return through so the dialog's default button fires.
        if !appHasHeard, keyboardShortcuts.trigger(
            for: event, activePane: focusManager.activePaneID, reachesPage: !focusManager.activeSectionIsModal,
            modalSection: focusManager.activeModalSectionID)
        {
            return true
        }

        // Layer 4: Default key bindings.
        //
        // Quit stays available even behind a transient surface — a modal's status
        // bar still offers `⌃Q quit` as an escape hatch — so it is handled first,
        // unconditionally.
        if runQuitShortcut(event) {
            return true
        }

        // Undo and redo: the scene's keys (`UndoShortcuts`), by default Ctrl-Z,
        // Ctrl-minus and Ctrl-/ for undo, Ctrl-Shift-Z, Ctrl-_ and Option-_ for
        // redo, where the terminal can send them. Down here, after the app's
        // shortcuts, so a binding of the app's own on the chord — a ⌘- zoom-out
        // under `.commandKey(.control)` — keeps it.
        if runUndoKey(event) {
            return true
        }

        // Ctrl-Z: job-control suspend, where neither undo nor redo binds it.
        // Raw mode turns ^Z off as a signal character (only the quit key, ^\,
        // stays one: `Terminal.rawModeAttributes(from:)`), so the terminal
        // driver never turns it into SIGTSTP — it arrives here as an
        // ordinary key event. Reaching THIS
        // layer means no view claimed it (a text editor binding Ctrl-Z to undo
        // wins, exactly as it should) and the app's undo keys do not include
        // it, so give it its shell meaning: a suspend, which the loop serves
        // between frames, stopping the foreground group as the signal the key
        // would have been in cooked mode does. With
        // Shift too, which a legacy encoding cannot even send apart from
        // Ctrl-Z (both are 0x1A): only a Ctrl-Shift-Z the redo keys leave
        // unbound reaches here. And with Option, as before the app had an
        // undo: Ctrl-Option-Z is not one of undo's keys, and a shell reads
        // its `ESC 0x1A` as a suspend too (Terminal compatibility survey.md, "Undo
        // and redo").
        if event.ctrl, case .character(let character) = event.key,
            character == "z" || character == "Z"
        {
            onSuspend()
            return true
        }

        // The remaining global shortcuts (appearance / theme cycling) are app
        // chrome, not part of any modal's interaction. Suppress them while an
        // input-grabbing transient surface is up — a presented modal / alert
        // (its focus section is marked modal) or an open drop-down (which has
        // claimed ESC). Otherwise `a` would cycle the border style and `t` the
        // theme from *behind* the modal, which the user never asked for and
        // can't see the controls for.
        // A lightweight ESC claim (a list's clearable selection) re-routes
        // only the ESC key; it doesn't ground the chrome shortcuts the way
        // an open drop-down does — hence the grabs-input qualifier.
        return handleGlobalShortcut(event, inputGrabbed: globalChromeGrabbed)
    }

    /// Layer 4's quit: the status bar's quit key (Control-Q by default), which
    /// quits through the bar, so a top-level dismissal confirmation can ask
    /// first — and does nothing where the bar does not allow a quit.
    ///
    /// - Returns: Whether `event` was the quit key: taken, quit or not.
    func runQuitShortcut(_ event: KeyEvent) -> Bool {
        guard statusBar.quitShortcut.matches(event) else { return false }
        quit()
        return true
    }

    /// The quit key's quit, with no key: through the status bar, so a
    /// top-level dismissal confirmation can ask first, and nothing where the
    /// bar does not allow a quit. What the menu bar's Quit asks for
    /// (`KeysAfterFrame.Owed.quit`).
    func quit() {
        if statusBar.isQuitAllowed { requestQuit(.quitKey) }
    }

    /// Quits, or asks first: the app's own question, if it has one
    /// (`dismissalConfirmationDialog`) and then TUI's only if a warning is still
    /// active, since the person has just answered; or otherwise TUI's, if
    /// `request` asks.
    private func requestQuit(_ request: QuitRequest) {
        let answeredAQuestion = statusBar.asksBeforeQuit
        statusBar.requestQuit { [quitPrompt, onQuit] in
            guard let quitPrompt,
                answeredAQuestion ? !quitPrompt.warnings.isEmpty : quitPrompt.asks(before: request)
            else { return onQuit() }
            quitPrompt.ask(then: onQuit)
        }
    }

    /// Does what a frame owed once it is on the screen (`KeysAfterFrame`): a
    /// key through the whole chain, or the quit.
    ///
    /// A posted key (`PostKeyEventAction`) goes as the run loop sends a typed
    /// one: noted as the keyboard's, and sending the pointer's tooltip away.
    /// A key it posts in turn is owed to the next frame, so this never runs
    /// the chain from inside itself.
    @MainActor
    func perform(_ owed: KeysAfterFrame.Owed) {
        switch owed {
        case .key(let event): _ = handle(event)
        case .posted(let event):
            focusManager.noteInputSource(.keyboard)
            _ = silencePointerTooltip(for: event)
            _ = handle(event)
        case .edit(let event): runEditingCommand(event)
        case .quit: quit()
        case .keyboardShortcutOverlay: showKeyboardShortcutOverlay()
        case .redraw: onRedraw()
        case .output: onShowOutput()
        }
    }

    /// Layer 4's undo and redo: the scene's keys (``undoKeys``), once there
    /// is an undo manager. A bound key is the command's whether or not there
    /// is a step: with nothing to undo, Ctrl-Z does nothing, rather than
    /// suspend the app some of the time.
    ///
    /// - Returns: Whether `event` was one of the keys.
    @MainActor
    func runUndoKey(_ event: KeyEvent) -> Bool {
        guard let undoManager, let command = undoKeys.command(for: event) else { return false }
        _ = command.perform(on: undoManager)
        return true
    }

    /// Offers a key's release to the focus path's key-press handlers, the
    /// only layer that takes one — see the top of ``handle(_:)``.
    private func handleRelease(_ event: KeyEvent) -> Bool {
        guard focusPathHearsKeys, let focused = focusManager.focusedIdentity else { return false }
        return keyEventDispatcher.dispatchFocusPath(event, focusedIdentity: focused, stage: .keyPress)
    }

    /// Whether an open drop-down or transient popup claimed Escape with input grab.
    private var escapeClaimGrabsInput: Bool {
        statusBar.escapeLabelOverride != nil && statusBar.escapeClaimGrabsInput
    }

    /// Whether a transient surface holds the input, so the global chrome keys
    /// (`t`, `a`) are grounded: a modal's section, or an escape claim that
    /// grabs input (see the default bindings in `handle(_:)`).
    private var globalChromeGrabbed: Bool {
        focusManager.activeSectionIsModal || escapeClaimGrabsInput
    }

    // Owner's ruling B77-KEYTIME (2026-10-23): an open menu's type select takes
    // every character, a row's own bare key equivalent included.
    /// Layer 2.5: offers `event` to the type select of the open menu holding
    /// the keyboard, if one is. It takes every character type select takes,
    /// whether or not a row answers to it, so no bare-key binding below hears
    /// one while a menu is open — a row's own bare key equivalent included,
    /// the row being found by its title.
    private func openMenuTypeSelect(_ event: KeyEvent) -> Bool {
        guard let menu = keyEventDispatcher.typeSelectTarget else { return false }
        return menu.typeSelect(event)
    }

    // Hunt DND-9: a focused text input took the mid-drag navigation keys.
    /// Layer 0, with a text input focused: offers `event` to it, unless the
    /// input gives it up to an app shortcut (``textInputGivesWay(_:)``), and
    /// reports whether it was taken.
    ///
    /// While a pointer drag is in flight the mid-drag navigators (Layer 0.5)
    /// are offered it first. A `.draggable` takes no focus, so a field or
    /// editor focused before the drag still holds it, and took them — End
    /// moved its caret, Page Down paged its text — while the view under the
    /// pointer, the one the drag was aimed into, never moved. The
    /// navigators decline unless the pointer is over something the drag can
    /// land in, and every other key, typing included, stays the input's. Not
    /// for a carry, which the keyboard holds, and whose focus a text input it
    /// stopped at is.
    @MainActor
    private func offerToTextInput(_ event: KeyEvent) -> Bool {
        if let session = dragAndDropSession, !session.isKeyboardCarry, session.handleDragNavigator(event) {
            return true
        }
        guard !textInputGivesWay(event),
            focusManager.dispatchKeyEvent(
                event, commands: focusedViewCommands, appShortcutClaims: appShortcutClaims)
        else {
            return false
        }
        // Typing or selecting in a field is the newest thing the user did; a
        // selection on the screen gives way to it.
        screenSelection?.clear()
        return true
    }

    /// Offers `event` to the focused view's commands — SwiftUI's move, exit and
    /// delete commands — innermost first. The focus system asks this once the
    /// focused control lets the key go, and before it spends an arrow on moving
    /// the focus; that is also before the app's shortcuts, as on macOS 15,
    /// where an exit command takes Escape from the cancel button.
    func focusedViewCommands(_ event: KeyEvent) -> Bool {
        guard focusPathHearsKeys, let focused = focusManager.focusedIdentity else { return false }
        return keyEventDispatcher.dispatchFocusPath(event, focusedIdentity: focused, stage: .command)
    }

    /// Whether the focus path is offered keys at all.
    ///
    /// Not while an open drop-down holds the keyboard (an escape claim that
    /// grabs input): SwiftUI's open menu takes every key before any view sees
    /// it, and the drop-down's own keys are the focus system's. Nor while a
    /// pointer drag is in flight, whose arrow and paging keys belong to the
    /// navigators at Layer 0.5.
    var focusPathHearsKeys: Bool {
        if statusBar.escapeLabelOverride != nil, statusBar.escapeClaimGrabsInput { return false }
        if let session = dragAndDropSession, session.active != nil || session.autoScrollArmed { return false }
        return true
    }

    /// Whether the focused text input gives `event` up to an app's keyboard
    /// shortcut: the event is one of the input's Emacs editing chords, of the
    /// kind that gives way there
    /// (``TextInputFocusHandler/givesWayToKeyboardShortcut(_:)``), and an app
    /// shortcut is registered on it.
    ///
    /// Asked before the input is offered the key, not after it declines,
    /// because the input would not decline: Ctrl-F moves its caret. Under the
    /// default `.commandKey(.control)` that same Ctrl-F is SwiftUI's ⌘F, and
    /// an app's Find must not lose it to a caret motion the arrow keys also
    /// make. The registry answers from the same table
    /// ``KeyboardShortcutRegistry/trigger(for:)`` fires from, so the key it
    /// says is claimed is the key Layer 3.5 fires.
    private func textInputGivesWay(_ event: KeyEvent) -> Bool {
        guard let input = focusManager.currentFocused as? any TextInputFocusHandler,
            input.givesWayToKeyboardShortcut(event)
        else { return false }
        return appShortcutClaims(event)
    }

    // Owner's ruling O-11 (a) (2026-11-21): an app's shortcut on an arrow
    // takes it before the focus system moves the focus.
    /// Whether an app's keyboard shortcut is registered on `event` where the
    /// focus is: the pane, page and modal section Layer 3.5 fires it for.
    ///
    /// Asked by a focused text input's Emacs chords (``textInputGivesWay(_:)``)
    /// and by the focus system before it moves the focus with an arrow the
    /// focused control left, or with Tab or F7: an app's shortcut on an
    /// arrow, bare or with any modifier, Shift included, or on Tab, ⇧⇥, ⌃⇥,
    /// F7 or ⇧F7, takes it instead.
    private func appShortcutClaims(_ event: KeyEvent) -> Bool {
        keyboardShortcuts.hasAppShortcut(for: event, whereFocusIs: focusManager)
    }

    /// The tail of layer 4: the global appearance/theme cycling shortcuts.
    ///
    /// These bindings mean the BARE letter. A modifier chord that fell
    /// through the earlier layers unconsumed (Ctrl+T from a page with no
    /// binding for it, Ctrl+A over a single-select list) is not a request to
    /// restyle the app — swallowing it here mutated chrome as a surprise.
    @MainActor
    private func handleGlobalShortcut(_ event: KeyEvent, inputGrabbed: Bool) -> Bool {
        // The help key with Option shows every tooltip on the screen, or hides
        // them (Help ▸ Show All Tooltips): one key for each purpose, and Option
        // the one modifier a terminal delivers on `?` — Control-? is DEL, the
        // Backspace byte, in every legacy encoding (Terminal compatibility
        // survey.md, "The help key").
        if event.alt, !event.ctrl, let tooltipState, let helpKey = tooltipState.helpKey, event.key == helpKey {
            return tooltipState.toggleShowsAllTooltips()
        }
        // Shift-F1 does the same where Option does not arrive (owner ruling
        // B-HELP-2, 2026-10-26). iTerm2, Ghostty and Warp send it; Apple
        // Terminal sends neither it nor Meta by default, so there the menu
        // item is the way (Terminal compatibility survey.md, "The help key",
        // measured 2026-10-28). Here, in the chain's last layer, so any
        // handler of the app's or a built-in view's on the chord takes it first.
        if event.key == .f1, event.shift, !event.ctrl, !event.alt, let tooltipState {
            return tooltipState.toggleShowsAllTooltips()
        }
        guard !event.ctrl, !event.alt else { return false }
        // F1, the list of what's in force, wherever nothing above took it.
        if runKeyboardShortcutOverlayKey(event, inputGrabbed: inputGrabbed) { return true }
        // F2, the settings panel, likewise (the owner, 2026-11-08).
        if runSettingsPanelKey(event, inputGrabbed: inputGrabbed) { return true }
        // F5, the redraw (`ScreenRedraw`; the owner's O-15 (a), 2026-11-21),
        // likewise, and behind a modal or an open drop-down too: it changes
        // nothing but what is written to the terminal. A held key redraws once.
        if event.key == ScreenRedraw.key, !event.shift {
            if event.phase != .repeat { onRedraw() }
            return true
        }
        // The help key, before the chrome shortcuts and NOT suppressed by
        // `inputGrabbed`: a tooltip explains the control that has the focus, and
        // inside a modal that control is the one the reader is looking at. It
        // mutates no app state, so the argument for grounding `t` and `a` behind
        // a modal does not transfer.
        //
        // Declining when there is nothing to reveal is the point of the returned
        // Bool: this is the last layer, so a `true` here would swallow the key
        // and report that something happened when nothing did.
        if let tooltipState, let helpKey = tooltipState.helpKey, event.key == helpKey {
            return tooltipState.runHelpKey(focusManager: focusManager, screen: mouseEventDispatcher)
        }
        switch event.key {
        case .character(let character) where character == "t" || character == "T":
            if statusBar.showThemeItem && !inputGrabbed {
                paletteManager.cycleNext()
                return true
            }
            return false

        // `a` is opt-in, as `t` is: a bare key restyling every app was a
        // chrome default nobody asked for, and with no bar there is nothing to
        // say what it does (A28, owner answer 6).
        case .character(let character) where character == "a" || character == "A":
            if statusBar.showAppearanceItem && !inputGrabbed {
                appearanceManager.cycleNext()
                return true
            }
            return false

        default:
            return false
        }
    }
}
