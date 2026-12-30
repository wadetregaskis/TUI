//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderContext+TUIContext.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

// MARK: - TUIContext Integration

extension RenderContext {
    /// Creates a new RenderContext with runtime services from a `TUIContext`.
    ///
    /// Injects every service the `TUIContext` owns into
    /// `EnvironmentValues`, making them accessible via
    /// `context.stateStorage`, etc.
    ///
    /// > Note: Services that live on `RenderLoop` rather than on
    ///   `TUIContext` (the focus manager, palette manager,
    ///   appearance manager, notification service, localisation
    ///   service) are NOT set up by this initialiser — callers
    ///   that need them must populate them on `environment`
    ///   beforehand. The full production setup lives in
    ///   ``RenderLoop/makeRenderContext``. Tests using this init
    ///   that exercise click handling will want to set
    ///   `environment.focusManager` themselves.
    ///
    /// - Parameters:
    ///   - availableWidth: The available width in characters.
    ///   - availableHeight: The available height in lines.
    ///   - environment: The environment values (defaults to empty).
    ///   - tuiContext: The TUI context whose services are injected into the environment.
    ///   - identity: The view identity path (defaults to root).
    init(
        availableWidth: Int,
        availableHeight: Int,
        environment: EnvironmentValues = EnvironmentValues(),
        tuiContext: TUIContext,
        identity: ViewIdentity = ViewIdentity(path: "")
    ) {
        var env = environment
        env.stateStorage = tuiContext.stateStorage
        env.lifecycle = tuiContext.lifecycle
        env.keyEventDispatcher = tuiContext.keyEventDispatcher
        // Forgetting mouseEventDispatcher here causes any view
        // tested through this init that emits hit-test regions
        // (Button, TextField, .onMouseEvent, etc.) to silently
        // no-op its mouse handling — OnMouseEventModifier skips
        // registration when the dispatcher is nil. That made an
        // entire class of mouse tests vacuous until we noticed.
        env.mouseEventDispatcher = tuiContext.mouseEventDispatcher
        env.renderCache = tuiContext.renderCache
        env.terminalImageStore = tuiContext.terminalImageStore
        env.preferenceStorage = tuiContext.preferences
        self.init(
            availableWidth: availableWidth,
            availableHeight: availableHeight,
            environment: env,
            identity: identity
        )
    }

    /// Creates a context isolated from the real focus and key-event systems —
    /// for rendering the page *beneath* a root-hosted modal / alert as an inert
    /// backdrop. The returned context has a throwaway `FocusManager` (which
    /// gives focus to nothing) and `KeyEventDispatcher`:
    ///
    /// - **focus isolation** stops the background's controls from registering
    ///   into the live `FocusManager`, which keeps it seeing only the modal. (A
    ///   background control with no explicit section is filed in the stable
    ///   default section — `FocusManager.register` — not, as it once was, in
    ///   the momentarily active section, the modal's, where the first one
    ///   auto-focused and stole the focus the modal's own controls should
    ///   receive.) A live sheet's page, which IS meant to be reachable, is
    ///   drawn without this: `ModalPresentationModifier.renderLive`.
    /// - **no auto-focus** within that throwaway manager either
    ///   (`suppressesAutoFocus`). Without it the backdrop's first control was
    ///   focused, `onFocusReceived` fired, and a `ScrollView`'s scroll-to-reveal
    ///   rewrote the page's scroll position — dismissing the modal left the page
    ///   scrolled back to the top.
    /// - **key isolation** stops the background's `onKeyEvent` / Menu key handlers
    ///   from firing while the modal is up.
    ///
    /// **State is deliberately NOT isolated.** A throwaway `StateStorage` used to
    /// stand in for suppressing that reveal, at two costs: the backdrop drew the
    /// page from DEFAULTS (a counter reading 7 while the page held 8), and — since
    /// the real storage never saw those identities marked active — the page's
    /// entire `@State` subtree was pruned by `endRenderPass` on the first
    /// presented frame, so dismissing re-hydrated the page from scratch. Focus
    /// memory and the reveal made the scroll position *look* restored, which is
    /// how it survived earlier rounds of modal fixes. With the auto-focus cause
    /// gone the backdrop can share the real storage: it draws the page as it is,
    /// and the page's state simply stays alive.
    ///
    /// Mouse is isolated separately by the dimmed backdrop dropping the page's
    /// hit-test regions. Lifecycle and preferences stay shared (keyed by identity,
    /// unaffected by the backdrop, and must not double-fire / be lost).
    ///
    /// ## Every channel a key can arrive on, not just the focus ring
    ///
    /// The focus manager and the key dispatcher were isolated from the start,
    /// which covers Tab and `onKeyEvent`. They are not the only ways a page can
    /// be driven: `InputHandler` runs the status bar as **layer 1** and the
    /// keyboard-shortcut registry as **layer 3.5**, both *ahead* of the check
    /// that suppresses app chrome behind a modal. A page rendered as a backdrop
    /// registered into the real ones, so with a dialog up:
    ///
    /// - `Button("Delete") { … }.keyboardShortcut("d")` still deleted on `d`;
    /// - `.statusBarItems { StatusBarItem(shortcut: "n", …) }` still fired on
    ///   `n`, and still advertised itself on the bar while doing it.
    ///
    /// Both now go to throwaways. The modal itself renders from the ORIGINAL
    /// context, so its own shortcuts and its ESC item publish exactly as
    /// before; what stops is the page underneath declaring things that outlive
    /// its own inertness.
    package func isolatedForBackground() -> Self {
        var copy = withThrowawayKeyChannels()
        let backdropFocus = FocusManager()
        backdropFocus.suppressesAutoFocus = true
        backdropFocus.isBackdrop = true
        // Read-only in practice: a backdrop publishes nothing into it.
        if let live = environment.focusManager { backdropFocus.focusedValues = live.focusedValues }
        copy.environment.focusManager = backdropFocus
        copy.environment.drawsBackdrop = true
        return copy
    }

    /// A copy for a render whose only lasting effect is the keyboard shortcuts
    /// it registers: the menu bar's commands while their menus are closed
    /// (TUICommands), whose key equivalents work whether a menu is open or
    /// not, as SwiftUI's commands do.
    ///
    /// The shortcut registry is the LIVE one. Every other channel a control
    /// registers in is a throwaway or absent: the key dispatcher and the status
    /// bar (``withThrowawayKeyChannels()``), the focus manager — one that
    /// focuses nothing, reading the live manager's focused values, so an item
    /// that reads `@FocusedValue` reads what the live page published — and the
    /// mouse dispatcher, so no click region or hover is registered for rows
    /// nobody sees. Render it inside ``withThrowawayFrameDemand(_:)``, since
    /// its buffer is thrown away.
    package func withRegistrationOnlyChannels() -> Self {
        var copy = self
        copy.environment.keyEventDispatcher = KeyEventDispatcher()
        copy.environment.statusBar = StatusBarState()
        copy.environment.mouseEventDispatcher = nil
        let unseen = FocusManager()
        unseen.suppressesAutoFocus = true
        unseen.isBackdrop = true
        if let live = environment.focusManager { unseen.focusedValues = live.focusedValues }
        copy.environment.focusManager = unseen
        copy.environment.rendersForRegistrationsOnly = true
        return copy
    }

    /// A copy of a ``withRegistrationOnlyChannels()`` context for a render made
    /// once the frame is over: with state and a lifecycle of its own, and no
    /// render cache, so that nothing it draws is kept, appears, or is taken for
    /// part of a frame.
    package func outsideTheFrame() -> Self {
        var environment = environment
        environment.stateStorage = StateStorage()
        environment.renderCache = nil
        return withEnvironment(environment).withThrowawayLifecycle()
    }

    /// A copy whose key dispatcher, keyboard-shortcut registry and status bar
    /// are throwaways — every channel a key can arrive on except the focus
    /// ring itself.
    ///
    /// Not the focus manager, because the two renders that need this want
    /// different ones: the backdrop above marks its manager `isBackdrop`, and
    /// the windowed stack's ring-continuation probe
    /// (`_VStackCore.focusRingContinuations`) wants a fresh one per row it
    /// asks, which must not pass for a backdrop.
    ///
    /// One list for both, because two had drifted. The probe kept its own —
    /// focus manager and mouse dispatcher, nothing else — and a probe is a
    /// render, not a measure: every row it walked past on the way to the next
    /// focus stop registered its `onKeyEvent` handler, its `.keyboardShortcut`
    /// (a `.hidden()` holder registers no focusable, so the walk does not stop
    /// at it) and its `.statusBarItems` into the live services, for rows the
    /// frame never drew. A channel added here reaches both.
    func withThrowawayKeyChannels() -> Self {
        var copy = self
        copy.environment.keyEventDispatcher = KeyEventDispatcher()
        copy.environment.keyboardShortcutRegistry = KeyboardShortcutRegistry()
        copy.environment.statusBar = StatusBarState()
        return copy
    }

    /// A copy whose views' `onAppear`, `onDisappear` and `.task` go to a
    /// lifecycle of their own that runs none of them, for a render of a view
    /// nobody sees: a windowed stack's row drawn off screen only so the focus
    /// ring can step to it, or looked at to find one (`StackFocusReach.swift`).
    /// SwiftUI's lazy stack makes no such row, so none of its effects run;
    /// one the focus then lands on is scrolled into view and appears then, in
    /// the live lifecycle. Its presence is not recorded in the live one either,
    /// so a row on screen last frame that is drawn only this way now
    /// disappears, as it has from the screen.
    ///
    /// Where `answersPresence` says so, the throwaway still answers whether a
    /// view is on screen from the live lifecycle
    /// (``LifecycleManager/isStillPresent(token:)``), so a memo serves a row
    /// the screen drew, for a render whose cells are thrown away.
    func withThrowawayLifecycle(answersPresence: Bool = false) -> Self {
        var copy = self
        copy.environment.lifecycle =
            answersPresence ? LifecycleManager(standingInFor: environment.lifecycle) : LifecycleManager(firesEffects: false)
        return copy
    }

    // See Documentation/Colour and styling/Opacity as composition.md §92, which also prices
    // a demand that rides on the buffer.
    /// Renders `body` with the two channels for asking that the loop keep
    /// rendering swapped for throwaways — for a render whose buffer is
    /// discarded ENTIRELY.
    ///
    /// Both channels are pass-wide, and a pass does not know which of its
    /// renders reached the screen. The volatile-read tracker's `reads` is read
    /// once at the end of the frame as `RenderActivity.usesPulse`, and the
    /// animation scheduler drops a token that stops re-declaring — an
    /// excellent rule that measures the wrong thing, because a view nobody can
    /// see re-declares exactly as a visible one does. So a discarded render
    /// went on costing a full render twenty times a second while showing
    /// nobody anything.
    ///
    /// The third demand channel needs nothing here: an `AnimatedCellRun` rides
    /// on the buffer, and `RenderLoop.recordActivity` builds `animatedClocks`
    /// from the runs that reached the FINAL buffer, so a run discarded with its
    /// buffer already keeps no clock alive. This is that rule, applied by hand
    /// to the two channels that could not carry themselves.
    ///
    /// ## Why this is not folded into `isolatedForBackground()`
    ///
    /// Because most of that method's callers are VISIBLE. A modal's or an
    /// alert's page, a `.dimmed()` subtree and a context menu's backdrop are
    /// all isolated from input and then DRAWN — dimmed, but on screen and
    /// animating. Blinding them here would freeze the page behind a dialog.
    /// Isolation is about what a render may REACH; this is about whether its
    /// picture survives, and only the caller knows that.
    ///
    /// A render that keeps PART of its output — `.hidden()`, which keeps
    /// screen-level overlays so a `.sheet` presented from inside still
    /// presents (as it does in SwiftUI), or `ScrollView`'s window, which keeps
    /// the rows inside the viewport — must NOT use this: the surviving part
    /// renders in the same pass, so its demand would be denied along with the
    /// rest. Those need a demand that rides on the buffer.
    ///
    /// Scoped rather than a copy, because the tracker has a mirror on the render
    /// cache that the measure memo gates on and the whole pass shares: it is
    /// installed for `body` and the pass's put back after (see
    /// `withVolatileReadTracker(_:_:)`). The copy this used to return set the
    /// environment alone, so the covered root's measures gated on the LIVE
    /// tracker's counters while its reads went to the throwaway: debug builds
    /// trapped on the first push over a root with a scroll view in it.
    package func withThrowawayFrameDemand<Result>(_ body: (RenderContext) -> Result) -> Result {
        var copy = self
        copy.environment.animationScheduler = AnimationScheduler()
        // Nor does it declare anything into the window's chrome. A `.toolbar`
        // is drawn by the WINDOW's bars, not in the buffer this render throws
        // away, so a navigation stack's covered root — drawn here, behind the
        // screen pushed over it — put its items in the window's top bar, live:
        // drawn, in the Tab ring, clickable, its shortcuts firing while the
        // pushed screen was what the person saw. SwiftUI drops a covered
        // view's toolbar items; so does a render nobody sees.
        copy.environment.windowChrome = nil
        return copy.withVolatileReadTracker(VolatileReadTracker(), body)
    }

    /// Renders a materialised row of a windowed stack that currently lies
    /// outside the visible viewport (the one-row enumeration margin or an
    /// off-band focused row): preserves its real `LifecycleManager`, focus
    /// registration, `@State`, and row-memo environment stamps while discarding
    /// timeline wakes and pulse demands.
    ///
    /// The row's buffer is part of the stack's, so it keeps the pass's
    /// volatile-read tracker, as `.hidden()` does: every memo above it must
    /// see what the row did, or one stores a picture it cannot serve. Only the
    /// frames its reads ask for are taken back (`discardReads(_:)`), and its
    /// wakes go to a scheduler of its own. Not a tracker of its own, which hid
    /// all of it: a focused button in the margin, which can never be stored,
    /// was stored inside the page around it, without its focus registration,
    /// and the next frame served the page, so the focus dropped to the next
    /// button and the status bar lost the button's Return item.
    ///
    /// Where `keepsDemand` says the result shows something on screen after
    /// all — a sheet the row presents — the demand is kept, as `.hidden()`
    /// keeps it: the sheet is drawn in this same render, and its timeline or
    /// spinner asks for frames through the same channels as the row.
    @MainActor
    package func withOffViewportFrameDemand<Result>(
        keepingDemandIf keepsDemand: (Result) -> Bool = { _ in false }, _ body: (RenderContext) -> Result
    ) -> Result {
        var copy = self
        let ownScheduler = AnimationScheduler()
        copy.environment.animationScheduler = ownScheduler
        let tracker = environment.volatileReadTracker
        let demandBefore = tracker?.demandingReads ?? 0
        let result = body(copy)
        if keepsDemand(result) {
            environment.animationScheduler?.adopt(ownScheduler)
        } else if let tracker {
            tracker.discardReads(tracker.demandingReads - demandBefore)
        }
        return result
    }

    /// Renders a far-off row drawn solely for the focus ring (`ringOnly` /
    /// `unseen`), discarding lifecycle hooks as well as timeline wakes and
    /// pulse demands.
    @MainActor
    package func withUnseenFocusRingDemand<Result>(_ body: (RenderContext) -> Result) -> Result {
        withThrowawayLifecycle().withOffViewportFrameDemand(body)
    }

    /// Selects full demand for visible rows, frame-isolated demand for
    /// materialised off-viewport rows, or unseen focus-ring demand for
    /// ring-only continuation stops.
    ///
    /// An off-viewport row that presents a sheet — a screen-level layer —
    /// keeps its demand: the sheet is on screen though the row is not.
    @MainActor
    package func withViewportDemand(
        inViewport: Bool, unseen: Bool = false, _ body: (RenderContext) -> FrameBuffer
    ) -> FrameBuffer {
        if unseen { return withUnseenFocusRingDemand(body) }
        return inViewport ? body(self) : withOffViewportFrameDemand(
            keepingDemandIf: { $0.overlays.contains(where: \.isScreenLevel) }, body)
    }
}
