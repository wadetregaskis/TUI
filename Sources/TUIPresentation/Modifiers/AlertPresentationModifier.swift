//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertPresentationModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIChrome
import TUIFoundation

/// A modifier that presents an alert dialog when a binding is true.
///
/// This modifier mirrors SwiftUI's `.alert(isPresented:)` API. When `isPresented`
/// is `true`, the base content is dimmed and the alert is shown centered on top.
/// When `false`, only the base content is rendered.
///
/// ## Example
///
/// ```swift
/// VStack {
///     Text("Main content")
/// }
/// .alert("Warning", isPresented: $showAlert) {
///     Button("Yes") { save() }
///     Button("No", role: .cancel) {}
/// } message: {
///     Text("Are you sure?")
/// }
/// ```
///
/// Choosing any action closes the alert, as it does in SwiftUI — an action does
/// not need to flip `isPresented` itself. Escape is the `.cancel`-role button:
/// it runs that action, if there is one, and closes the alert either way. The
/// status bar says so while the alert is up.
nonisolated package struct AlertPresentationModifier<Content: View, Actions: View, Message: View>: View {
    /// The base content to render.
    let content: Content

    /// Binding to control alert visibility.
    let isPresented: Binding<Bool>

    /// The alert title.
    let title: String

    /// The alert message content (optional).
    let message: Message?

    /// The alert action buttons.
    let actions: Actions

    /// Stack the action buttons vertically (a confirmation-dialog action sheet)
    /// rather than the default horizontal alert row.
    var verticalButtons: Bool = false

    /// The way the buttons are laid out whatever the environment says
    /// (``View/dialogButtonAxis(_:)``): TUI's own dialogs that choose one.
    /// `nil` to go by the environment, else the dialog's own way.
    var buttonAxis: Axis?

    /// Whether the alert describes an error — the `error:` forms — which is
    /// what a ``DialogSeverity/automatic`` severity makes critical.
    var presentsError: Bool = false

    /// Where the title's words came from, when they were read from a key:
    /// the panel reads them again where a subtree's `\.locale` names another
    /// language (``AlertPanel/withSources(title:message:)``). The message is
    /// drawn from its views, which read themselves.
    var titleSource: LocalizedTextSource?

    /// The actions as the dialog draws them, with SwiftUI's implicit button:
    /// a confirmation dialog — the vertical form, which nothing else uses —
    /// with no `.cancel` button gets a standard Cancel, and an alert with no
    /// buttons a standard OK.
    @MainActor var shownActions: _ImplicitDialogActions<Actions> {
        _ImplicitDialogActions(actions: actions, isConfirmation: verticalButtons)
    }

    @MainActor package var body: Never {
        fatalError("AlertPresentationModifier renders via Renderable")
    }
}

// MARK: - Renderable

@MainActor extension AlertPresentationModifier: Renderable {
    /// The message as a string, or an empty one for none. Unconfined by where the
    /// alert happens to be written: under a menu bar's single row or a
    /// `.lineLimit(1)` it came out as one line, cut at the terminal's width, and
    /// wrapped at this context's width it would break early in the panel, which
    /// wraps it again at its own. Drawn at its natural size
    /// (``renderAtNaturalSize(_:context:)``), so no canvas cuts it either: a
    /// fixed 4,096-cell one broke a wider paragraph early and lost every line
    /// past its 4,096th, which the panel would have scrolled to.
    func renderedMessage(context: RenderContext) -> String {
        guard let message else { return "" }
        var messageContext = context.withChildIdentity(type: Message.self, index: 2)
        messageContext.environment.lineLimit = .unlimited
        let messageBuffer = renderAtNaturalSize(message, context: messageContext)
        return messageBuffer.lines.joined(separator: "\n").stripped
    }

    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // A focus section unique to THIS alert instance, so stacked alerts /
        // modals each isolate (only the topmost active section is interactive).
        let sectionID = "alert-\(context.identity.path)"

        // Each subtree gets its OWN child identity (mirrors
        // ModalPresentationModifier): rendered at the modifier's identity, an
        // action's / the content's first `@State` would share StateStorage key
        // (identity, 0) with this modifier's drag-handler slot, and the two
        // boxes would replace each other every frame. The content identity is
        // identical in both branches so page state survives presentation.
        let contentContext = context.withChildIdentity(type: Content.self, index: 0)

        // If not presented, just return base content. Tear down the alert's
        // focus section if it's still active (the alert was just dismissed), so
        // the page's focus — and a ScrollView's scroll position — is restored
        // rather than jumping to the top.
        guard isPresented.wrappedValue else {
            if !context.isMeasuring { tearDownIfJustDismissed(sectionID: sectionID, context: context) }
            let buffer = TUIView.renderToBuffer(content, context: contentContext)
            context.noteDepartureDrawnWhole(of: Content.self, at: contentContext.identity, by: Self.self)
            return buffer
        }

        // Waiting for a sheet in its content (`AlertHold`): the content alone.
        // Otherwise the content as the backdrop, if asking drew it — drawn,
        // every frame, with what asked in its environment, so the memos in it
        // that the first frame stored serve the frames after.
        var drawnBackdrop: FrameBuffer?
        var backdropContext = contentContext
        var sectionIsTaken = false
        if !context.isMeasuring {
            switch waitForSheet(contentContext: contentContext, sectionID: sectionID, context: context) {
            case .held(let content): return content
            case .present(let backdrop, let hold, let taken):
                drawnBackdrop = backdrop
                backdropContext.environment.alertHold = hold
                sectionIsTaken = taken
            }
        }

        let messageString = renderedMessage(context: context)

        // Build the alert view. A confirmation dialog laid out in a row keeps
        // its column's order and focus (`AlertButtonRow`).
        let stacked = (buttonAxis ?? context.environment.dialogButtonAxis).map { $0 == .vertical } ?? verticalButtons
        var alert = AlertPanel(
            title: title,
            message: messageString,
            verticalButtons: stacked,
            actions: { shownActions }
        )
        .withSources(title: titleSource, message: nil)
        alert.confirmationOrder = verticalButtons && !stacked

        // Register the alert focus section and activate it FIRST, so the page
        // beneath registers its controls in the now-inactive page section (and
        // can't steal focus/scroll) while the alert's own controls auto-focus.
        if !context.isMeasuring {
            takeKeyboard(sectionID: sectionID, sectionIsTaken: sectionIsTaken, context: context)
        }

        // The drag-offset handler below is a MANUAL box at this identity, and
        // nothing else hydrates it — endRenderPass would prune it every frame,
        // resetting a dragged dialog to centre on the next render. Same gotcha
        // NavigationPresentationModifier documents, answered the same way.
        context.stateStorage?.markActive(context.identity)

        // Render the page beneath as an inert backdrop, isolated from the live
        // focus / key / state systems (`isolatedForBackground`). The alert section
        // is already active, so a background control rendered into the real focus
        // manager would resolve to that section and steal the focus the alert's
        // own actions should auto-receive — and stay live to hotkeys. Isolation
        // keeps the real manager seeing only the alert, silences page `onKeyEvent`,
        // and (via throwaway state) preserves the page's scroll/@State. The root
        // compositor dims this buffer for the backdrop; mouse is isolated by that
        // dimmed backdrop dropping the page's hit-test regions.
        var baseBuffer =
            drawnBackdrop ?? TUIView.renderToBuffer(content, context: backdropContext.isolatedForBackground())

        // The page beneath is inert, and that has to be SAID rather than
        // arrived at. Until now it was a side effect of dimming: the root
        // compositor's backdrop pass rebuilds the buffer and drops its
        // hit-test regions on the way. That covers a sheet, which dims — and
        // leaves a `.fullScreenCover`, which deliberately does not, with every
        // control underneath it still clickable. A cover over a page with a
        // button drew "Loading…" and still fired the button when the blank
        // cell above it was clicked.
        //
        // Dropped here instead, for both styles, so inertness follows from
        // presenting rather than from a rendering detail that only one style
        // performs.
        //
        // The RUNS stay: an alert always dims, so the page around it is on
        // screen and has to keep moving. `veiledAsBackdrop` fades their
        // frames with the rows, and `composited` punches out whatever the
        // alert covers. See the same note on `ModalPresentationModifier`.
        // The geometry markers stay, as they do there.
        baseBuffer.removeHitTargets()

        // Render the alert against the CONTENT AREA (screen minus the window's
        // bars), not the full terminal height, in the alert section. The
        // compositor clamps overlays to that content area top-biased, so a tall
        // alert (a long message) built against the full height would lose its
        // bottom rows — the action buttons and bottom border — under the status
        // bar. Building against `overlayContentHeight` keeps the footer visible.
        var alertContext = context
            .withChildIdentity(erasedType: AlertPanel<Actions>.self, index: 1)
            .withAvailableWidth(context.environment.terminalWidth)
            .withAvailableHeight(context.environment.overlayContentHeight)
        alertContext.environment.activeFocusSectionID = sectionID
        // Its buttons' posts are the alert's (`NotificationLayer`).
        alertContext.environment.notificationOwner = NotificationOwner(
            window: alertContext.environment.notificationService?.owner?.window, presentation: sectionID)
        alertContext.leavePresenter()
        alertContext.environment.dialogPresentsError = presentsError
        // Choosing an action dismisses the alert, as it does in SwiftUI: an
        // alert is a question, and any of its buttons is an answer. `Button`
        // reads this and runs it after the caller's own action, so the action
        // does not have to (and no longer should) flip the binding itself —
        // writing `false` twice is harmless, so existing code keeps working.
        //
        // Deliberately set on the ALERT's context only: the page beneath is
        // rendered from `contentContext`, so its buttons never see it.
        let dismissAlert = isPresented
        alertContext.environment.dismissMenu = DismissMenuAction {
            dismissAlert.wrappedValue = false
        }
        // `dismissMenu` is one channel serving two presentations, so the switch
        // that governs MENU items must not reach an alert's buttons: an alert is
        // a question and its buttons are answers, whatever a `.menuActionDismissBehavior`
        // higher up the page said about menus. Re-asserted rather than merely
        // left alone, because the environment cascades in from outside.
        alertContext.environment.menuActionDismissBehavior = .enabled
        // And the SwiftUI-facing spelling of the same thing. `dismissMenu` is
        // the internal channel `Button` consults; `\.dismiss` is what an app
        // author writes. Without it the alert's own actions inherit the
        // top-level meaning of dismissal, which is to quit the application.
        // Closes without choosing, exactly as `dismissMenu` does.
        alertContext.environment.isPresented = true
        alertContext.environment.dismiss = DismissAction {
            dismissAlert.wrappedValue = false
        }
        var alertBuffer = context.drawingPresentedContent(sectionID: sectionID) {
            renderPresentedDialog(
                alert, context: alertContext,
                capHeight: context.environment.overlayContentHeight)
        }

        guard !alertBuffer.isEmpty else { return baseBuffer }

        // Make the alert draggable by its title/border; the compositor clamps it
        // fully on screen.
        let dragOffset = DialogDrag.offset(
            for: &alertBuffer, context: context, propertyIndex: StateIndex.dragHandler)

        // Float the alert to the screen root: it composites centred over the whole
        // screen and dims everything beneath, from any attachment point.
        baseBuffer.overlays.append(
            OverlayLayer(
                offsetX: dragOffset.x, offsetY: dragOffset.y, content: alertBuffer,
                level: .alert, centered: true, dimsBackground: true
            ).presenting(alertContext.identity))
        return baseBuffer
    }
}

/// StateStorage property indices for ``AlertPresentationModifier``. A free enum
/// because the modifier is generic (which can't hold static stored properties).
private enum StateIndex {
    static let dragHandler = 0
    /// Whether it waits for a sheet in its content (`AlertHold`).
    static let hold = 1
}

/// What an alert asked for does this frame (``AlertHold``).
private enum AlertWait {
    /// It waits: the content, drawn live.
    case held(FrameBuffer)
    /// It is presented, over its content drawn as the backdrop, if asking
    /// drew that already, and with `hold` in the backdrop's environment;
    /// `sectionIsTaken` when asking registered and activated its section.
    case present(backdrop: FrameBuffer?, hold: AlertHold?, sectionIsTaken: Bool)
}

@MainActor extension AlertPresentationModifier {
    /// Whether the alert, asked for, waits for a sheet in its content
    /// (``AlertHold``), and what asking drew.
    ///
    /// The frame it is asked for, the content is drawn as the alert's backdrop
    /// would be, asking: no sheet up, that is the backdrop. Otherwise, and on
    /// each frame it waits, the content is drawn live, so the sheet in it is
    /// presented and its dismissal handled. The frame the sheet goes, the
    /// alert is presented over the content drawn again as the backdrop.
    fileprivate func waitForSheet(
        contentContext: RenderContext, sectionID: String, context: RenderContext
    ) -> AlertWait {
        // Waiting or not is decided on every frame it is asked for, and drawn
        // by what is up then: a frame no memo can make again. Served where it
        // waited beneath a sheet, a row went on drawing no alert once the
        // sheet had gone (`RegistrationReplayStormTests`).
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        // Drawn as the page beneath a sheet — one presented from a view the
        // alert is in — it waits for that sheet too: asked for in one change,
        // SwiftUI presents the sheet whichever modifier is written first.
        if context.environment.focusManager?.isBackdrop == true {
            return .held(TUIView.renderToBuffer(content, context: contentContext))
        }
        guard let storage = context.stateStorage else {
            return .present(backdrop: nil, hold: nil, sectionIsTaken: false)
        }
        let hold = storage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.hold),
            default: AlertHold()
        ).value
        storage.markActive(context.identity)
        guard !hold.isShown else { return .present(backdrop: nil, hold: hold, sectionIsTaken: false) }
        var asking = contentContext
        asking.environment.alertHold = hold
        if !hold.isHeld {
            // Its section taken first, as for every frame it is up, so the
            // page is drawn as the backdrop is on those: beneath the alert's
            // focus. A sheet that turns out to be up takes it from the alert.
            takeSection(sectionID, context: context)
            hold.sheetIsUp = false
            let backdrop = TUIView.renderToBuffer(content, context: asking.isolatedForBackground())
            guard hold.sheetIsUp else {
                hold.isShown = true
                return .present(backdrop: backdrop, hold: hold, sectionIsTaken: true)
            }
            context.environment.focusManager?.deactivateSection(id: sectionID)
            hold.isHeld = true
        }
        hold.sheetIsUp = false
        let live = TUIView.renderToBuffer(content, context: asking)
        context.noteDepartureDrawnWhole(of: Content.self, at: contentContext.identity, by: Self.self)
        guard !hold.sheetIsUp else { return .held(live) }
        hold.isHeld = false
        hold.isShown = true
        return .present(backdrop: nil, hold: hold, sectionIsTaken: false)
    }

    /// Claims focus, input and Escape/quit rules while the alert is presented.
    private func takeKeyboard(sectionID: String, sectionIsTaken: Bool, context: RenderContext) {
        // Section registration/activation is a per-frame render side effect:
        // a memoised replay of this subtree would skip it, leaving an alert
        // that no longer grabs focus. Declare it so memos decline caching.
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let focusManager = context.environment.focusManager
        if !sectionIsTaken { takeSection(sectionID, context: context) }
        // Mark this section input-grabbing so the app's global default key
        // bindings (appearance, theme) don't fire behind the alert.
        focusManager?.markSectionModal(id: sectionID)
        // …and take the keyboard, so only handlers rendered inside the alert
        // run. Isolation already covers the page BENEATH; this also covers a
        // sibling elsewhere in the tree.
        context.environment.keyEventDispatcher!.grabInput(sectionID: sectionID)
        // A claim on Escape made before this, outside the alert, names a key
        // the alert now holds (`StatusBarState.withdrawEscapeClaim`).
        context.environment.statusBar?.withdrawEscapeClaim()
        // Whether the quit key works while the dialog is drawn: as
        // `.dialogPreventsAppTermination(_:)` outside this modifier says, and
        // by macOS's automatic rule where it says nothing.
        let environment = context.environment
        let resolvedActions = alertActions(from: shownActions, in: context)
        if Self.preventsTermination(
            stated: environment.dialogPreventsAppTermination,
            buttons: resolvedActions,
            isCritical: environment.dialogSeverity == .critical
                || (environment.dialogSeverity == .automatic && presentsError))
        {
            environment.statusBar?.preventQuit()
        }

        // Escape ANSWERS the alert with its cancel button, rather than merely
        // closing it. An alert is a question; a `.cancel`-role button is its
        // "no", and Escape is how a keyboard says no. That is why macOS gives
        // Cancel the Escape key equivalent, and what ``ButtonRole/cancel`` has
        // always documented. Closing without running that action is a
        // different outcome: the caller is never told what the user chose, so
        // a dialog escaped rather than clicked silently reports nothing.
        //
        // With no `.cancel` role, a button written with
        // `.keyboardShortcut(.cancelAction)` is the "no": a macOS alert gives
        // that button Escape (`AlertAction`, `escapeAction`).
        //
        // A disabled cancel button cannot be chosen by pointer or keyboard, so
        // Escape does not choose it either; nor is one invented when the alert
        // has neither. Both cases just close.
        let isPresented = self.isPresented
        // Dismissed with the sheet it was presented from, as SwiftUI's is: its
        // binding set false, and no action run.
        focusManager?.noteClosingWithHost(id: sectionID) { isPresented.wrappedValue = false }
        let cancel = resolvedActions.escapeAction
        let dismiss = {
            cancel?.button.action()
            isPresented.wrappedValue = false
        }

        // Saying so on the STATUS BAR is what makes Escape work at all, not
        // merely discoverable. `InputHandler` runs the status bar (layer 1)
        // BEFORE the view key handlers (layer 2), so a page carrying its own
        // "⎋ back" item would otherwise eat the key and navigate away with the
        // alert still on screen. Publishing this item takes the key first AND
        // stops the bar lying about where it goes. Section items are cleared
        // each render pass, so dismissing restores the page's own item. Same
        // mechanism, and the same reasoning, as `ModalPresentationModifier`.
        //
        // The general form of that hazard is closed now: the backdrop render
        // publishes into a THROWAWAY status bar and shortcut registry
        // (`isolatedForBackground`), so the page's items neither show nor fire
        // while an alert is up. This item is still what makes Escape mean
        // "dismiss" rather than nothing.
        let dismissItem = StatusBarItem(
            shortcut: Shortcut.escape,
            label: LocalizationService.shared.string(
                for: LocalizationKey.StatusBar.dismiss, in: context.environment.stringLanguage),
            action: dismiss)
        context.environment.statusBar?.registerSectionItems(
            sectionID: sectionID, items: [dismissItem], composition: .merge)

        // The same dismissal, as a key handler, for a tree rendered without the
        // app's status bar (a test harness, an embedded surface): there is no
        // layer 1 to claim Escape there, so this is the only route. In a
        // running app the item above fires first and this never runs.
        context.environment.keyEventDispatcher!.addHandler(sectionID: sectionID) { event in
            guard event.key == .escape else { return false }
            dismiss()
            return true
        }
    }

    /// Registers the alert's focus section and activates it — as a PRESENTED
    /// section, the same rule every presenter follows: never taken back from
    /// a surface stacked on this one (`FocusManager.activatePresentedSection(id:)`).
    fileprivate func takeSection(_ sectionID: String, context: RenderContext) {
        context.environment.focusManager?.registerSection(id: sectionID)
        context.environment.focusManager?.activatePresentedSection(id: sectionID)
    }

    /// On a dismissed frame: the alert's focus section torn down if it is
    /// still active (the alert was just dismissed), and what the presenter
    /// keeps for it emptied, so it is presented afresh next time.
    fileprivate func tearDownIfJustDismissed(sectionID: String, context: RenderContext) {
        // Deactivation mutates focus state, a render side effect no memo can
        // make again (see the presentation branch), and only the first frame
        // after a dismissal has a section to tear down. Declared on that frame
        // alone: on every other this does nothing a memo cannot replay, so a
        // row carrying a closed alert can be served. Declared on every frame,
        // it kept every memo above a closed alert from storing, and fifty rows
        // each carrying one were composed on every frame.
        if let focusManager = context.environment.focusManager, focusManager.wouldDeactivateSection(id: sectionID) {
            context.environment.volatileReadTracker?.recordRenderSideEffect()
            focusManager.deactivateSection(id: sectionID)
        }
        // Recentre next time it opens.
        DialogDrag.reset(context: context, propertyIndex: StateIndex.dragHandler)
        // Asked for again, it waits for a sheet in its content again.
        if let hold = existingHold(context: context) {
            hold.isShown = false
            hold.isHeld = false
        }
    }

    /// The alert's ``AlertHold``, if it was ever asked for — to empty.
    fileprivate func existingHold(context: RenderContext) -> AlertHold? {
        (context.stateStorage?.existingStorage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.hold))
            as StateBox<AlertHold>?)?.value
    }
}

// MARK: - Layoutable

@MainActor extension AlertPresentationModifier: Layoutable {
    /// The alert is *presented over* the page (a centred overlay on the dimmed
    /// base, which spans the page), so the layout footprint is the base
    /// `content` — both when dismissed and when presented. Forwarding also keeps
    /// the focus-section / status-bar side-effects on the render pass; a measure
    /// must not register or activate sections.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // The content's child identity mirrors the render path so
        // measure-time @State binds to the same boxes.
        measureChild(
            content, proposal: proposal,
            context: context.withChildIdentity(type: Content.self, index: 0))
    }
}

// MARK: - Implicit buttons

/// A dialog's actions with the button SwiftUI adds when the app gave none.
///
/// An alert given no actions gets an OK button. A confirmation dialog always
/// gets a button that dismisses it, unless one of its own has the
/// ``ButtonRole/cancel`` role, which then does that job instead. Either added
/// button does nothing but close the dialog, as every one of a dialog's
/// buttons closes it after its action.
struct _ImplicitDialogActions<A: View>: View, ButtonProvider {
    let actions: A
    /// A confirmation dialog, which gets a Cancel, rather than an alert,
    /// which gets an OK.
    let isConfirmation: Bool

    var body: some View { actions }

    func extractActions(in context: RenderContext) -> [AlertAction] {
        let actions = alertActions(from: actions, in: context)
        if isConfirmation {
            guard !actions.contains(where: { $0.role == .cancel }) else { return actions }
            return actions + [
                AlertAction(Button(localized: LocalizationKey.Button.cancel, role: .cancel, action: {}))
            ]
        }
        guard actions.isEmpty else { return actions }
        return [AlertAction(Button(localized: LocalizationKey.Button.ok, action: {}))]
    }
}

// MARK: - In a Form

// Probe: Tools/SwiftUIProbes/Form rows.
/// An alert or a confirmation dialog written on a form row — `Button("Delete")
/// { … }.confirmationDialog(…)` — goes around the row the form lays out, which
/// keeps its place, as SwiftUI's form keeps it (measured).
@MainActor extension AlertPresentationModifier: FormRowRewrapping {
    package var formRowContent: Content { content }

    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        AlertPresentationModifier<V, Actions, Message>(
            content: row, isPresented: isPresented, title: title, message: message, actions: actions,
            verticalButtons: verticalButtons, buttonAxis: buttonAxis, presentsError: presentsError,
            titleSource: titleSource)
    }
}
