//  🖥️ TUI — A Terminal UI framework for Swift
//  AppRunner+RunLoop.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIChrome
import TUIFoundation

/// Whether the backtick frame-dump debug shortcut is armed — opt-in via
/// `TUI_DEBUG_FRAME_DUMP=1`, same convention as `TUI_DEBUG_FOCUS`.
/// File-scope (the runner is generic, which forbids static stored properties)
/// and read once: it's consulted per keystroke.
private let frameDumpEnabled: Bool = Terminal.environmentValue("TUI_DEBUG_FRAME_DUMP") == "1"

// MARK: - Run Loop

extension AppRunner {

    private struct RunLoopParts {
        let inputHandler: InputHandler
        let cursorTimer: CursorTimer
        let stdinArrival: StdinArrivalNotifier
        let renderer: RenderLoop<A>
        let renderWake: RenderRequestWake
        var pacer: FramePacer
        var hold: ActivationHold
        let renderOneFrame: () -> FramePacer.Frame
        let stopStallWatchdog: () -> Void
        let tmuxHooks: TmuxHookInstaller?
    }

    private enum Turn {
        case continueLoop
        case stop
    }

    func runLoop() async {
        makeUndoManager()

        // Wakes the main loop on stdin data (a DispatchSource on STDIN_FILENO)
        // and on render-requests (via `wake()`). The loop awaits its
        // `waitForArrival(...)`. See StdinArrivalStream.swift. Created before the
        // signal install below because the signal sources' wake closure captures
        // it (a SIGWINCH / SIGINT / SIGTERM must rouse the idle-blocked loop).
        let stdinArrival = StdinArrivalNotifier()
        stdinArrival.start()
        defer { stdinArrival.stop() }
        wakeLoop = { [weak stdinArrival] in stdinArrival?.wake() }
        defer { wakeLoop = nil }

        // Setup: install the dispatch signal sources (SIGWINCH resize, SIGINT /
        // SIGTERM graceful shutdown, SIGTSTP / SIGCONT job control) and set
        // SIGPIPE to SIG_IGN. Each source's handler sets a flag the loop
        // drains and wakes the notifier. `await`s until every source is armed.
        await signals.install(wake: { [weak stdinArrival] in stdinArrival?.wake() })
        #if os(Windows)
            // The console's reader stands in for stdin's dispatch source and
            // for SIGWINCH's: it wakes the loop for the bytes it read, and
            // passes a resize record on. See `ConsoleInput`.
            terminal.consoleInput.setHandlers(
                ConsoleInput.Handlers(
                    arrival: { [weak stdinArrival] in Task { @MainActor in stdinArrival?.wake() } },
                    resize: { [weak signals = self.signals] in Task { @MainActor in signals?.noteResize() } }))
            defer { terminal.consoleInput.setHandlers(nil) }
        #endif
        // Before the first byte is drawn: from here, what the app prints is
        // kept until the terminal is handed back (`OutputCapture`).
        startOutputCapture()
        terminal.enterAlternateScreen()
        // From here stderr is the screen being drawn, so a soft trap's report is
        // held until the terminal is handed back (`cleanup`, `suspendUntilContinued`).
        SoftTrap.holdUntilTerminalRestored()
        terminal.hideCursor()
        terminal.enableRawMode()

        // Under tmux, start the single combined probe off the main actor so it
        // overlaps with the terminal's startup questions below.
        let startupTmuxProbe = startStartupTmuxProbe()
        // Start reading the host's settings off the main actor so it overlaps
        // with `terminal.askingAtLaunch` and is ready before the first frame.
        let startupHostProbe = HostSettingsRefresher.StartupProbe()

        // Everything asked of the terminal, before the render loop below. One
        // that lets a question's deadline pass is asked no more of them.
        terminal.askingAtLaunch(askTerminal)
        defer { TerminalURLOpening.runLoopOpener = nil }

        var parts = await prepareRunLoop(
            stdinArrival: stdinArrival,
            startupTmuxProbe: startupTmuxProbe,
            startupHostProbe: startupHostProbe)

        // Main loop: each turn runs resize, drain, fold, tooltips, render and wait.
        while isRunning {
            if await runLoopTurn(&parts) == .stop { break }
        }

        // Stop the animation clock before cleanup
        parts.cursorTimer.stop()
        // And the watchdog, before the teardown writes and pops for itself.
        parts.stopStallWatchdog()
        // Cleanup
        await cleanup(renderer: parts.renderer, tmuxHooks: parts.tmuxHooks)
    }

    private func prepareRunLoop(
        stdinArrival: StdinArrivalNotifier,
        startupTmuxProbe: Task<TerminalHost.TmuxProbeReading?, Never>?,
        startupHostProbe: HostSettingsRefresher.StartupProbe
    ) async -> RunLoopParts {
        // Create run-loop dependencies (previously IUOs, now local variables)
        let inputHandler = makeInputHandler()
        // Wire the synthesised-key path: clicks on system status-
        // bar items (Back / Quit / Show — items with only a
        // triggerKey, no inline action) route their click through
        // the same 5-layer dispatch chain that a physical
        // keypress goes through. See StatusBar.swift's mouse
        // handler for the consumer side and TUIContext.swift's
        // `synthesizeKeyEvent` doc-comment for why this is a
        // closure threaded through the context.
        tuiContext.synthesizeKeyEvent = { _ = inputHandler.handle($0) }
        let cursorTimer = CursorTimer(renderNotifier: appState)
        // Coalesces the periodic re-render requests of every animating view
        // (Spinner, indeterminate ProgressView, …) into the fewest distinct render
        // instants, and tells the loop when the next one is due. See
        // AnimationScheduler / RenderContext.requestAnimation.
        let animationScheduler = AnimationScheduler()

        let initialTmuxReading = await startupTmuxProbe?.value
        let renderer = makeRenderLoop(initialTmuxReading: initialTmuxReading)
        await startHostSettings(
            renderer: renderer, probe: startupHostProbe, tmuxClients: initialTmuxReading?.clients)

        // With `TUI_STILL=1`, nothing on screen changes but as the direct result
        // of user interaction: for clips and screen readers. Not advertised
        // (`Documentation/Environment variables for developing TUI.md`).
        if ProcessInfo.processInfo.environment["TUI_STILL"] == "1" {
            renderer.stillDate = FrameClock.nowDate
        }

        // Apply the initial mouse-tracking mode based on the scene's
        // configuration. We do this before the first render so the
        // terminal is reporting the right events by the time any
        // input is processed. The mode is re-evaluated each frame
        // (and only re-emitted when it actually changes) — see the
        // re-apply step inside the main loop below.
        terminal.applyMouseSupport(.standard)

        // Register for state changes: wake the (possibly idle-blocked) loop.
        // `setNeedsRender` already set `appState.needsRender` synchronously (the
        // loop polls it), so the observer's only job is to rouse the loop.
        // `setNeedsRender`'s observers can fire off the main actor, so the wake
        // hops to the main actor to touch the MainActor-isolated notifier: one
        // hop a pass however many requests, and none for a request the pass
        // read (`RenderRequestWake`). `stdinArrival` is captured weakly so this
        // persistent observer doesn't keep it alive past the run.
        let renderWake = RenderRequestWake(wake: { [weak stdinArrival] in stdinArrival?.wake() })
        appState.observe { renderWake.request() }

        wireFocusRepaints(cursorTimer: cursorTimer)

        // The timer plans its own next sleep, at the moment it wakes, from the frame on
        // screen. Deciding it here in the loop after serving the tick was one wake too
        // late — see `CursorTimer.planner`.
        cursorTimer.planner = { [weak renderer] elapsed in
            renderer?.timeUntilNextChange(elapsed: elapsed)
                ?? AnimationClock.seconds(forTicks: AnimationClock.standardFrameTicks)
        }

        isRunning = true

        // Owns when a frame is due: never renders two frames closer together than
        // the app's rate (default 60 FPS), so a burst of render-requests — an
        // animation ticking faster than the cap, say — coalesces into at most one
        // render per frame. Otherwise purely demand-driven: with nothing pending
        // the loop blocks until woken, so a static screen does ZERO renders.
        var pacer = FramePacer(
            maxFrameRate: app.maxFrameRate,
            startedAtNanos: MonotonicClock.nowNanoseconds)
        // What keeps the input behind a control's action unread until a frame
        // has drawn the action.
        let hold = ActivationHold()
        let renderOneFrame = {
            let startNanos = self.frameTrace == nil ? 0 : MonotonicClock.nowNanoseconds
            let frame = self.renderFrame(
                renderer: renderer,
                cursorTimer: cursorTimer,
                scheduler: animationScheduler)
            self.finishFrame(with: inputHandler)
            self.frameTrace?.record(
                startNanos: startNanos, totalBytes: self.terminal.frameBytesSent,
                cache: self.tuiContext.renderCache)
            return frame
        }

        wireUpdates(renderer: renderer, cursorTimer: cursorTimer, scheduler: animationScheduler)

        // `\.handOffTerminal` hands this terminal over while the loop runs, and
        // nothing after: the teardown takes the handler away (`cleanup`).
        installTerminalHandOff(renderer: renderer, cursorTimer: cursorTimer)

        // Under the kitty keyboard protocol ⌃\ is a report only a running
        // loop reads: should the loop stall with input waiting, a thread of
        // its own pops the protocol's flags so the next ⌃\ is the byte the
        // driver quits on.
        let stopStallWatchdog = startStallWatchdog(wakingLoop: stdinArrival)

        // Initial render, with an alternate signal stack under it (see the
        // loop's first line).
        FatalSignalTerminalRestore.provideAlternateStack()
        pacer.render(now: MonotonicClock.nowNanoseconds, renderOneFrame)
        let tmuxHooks = startTmuxHooks(renderer: renderer)

        return RunLoopParts(
            inputHandler: inputHandler,
            cursorTimer: cursorTimer,
            stdinArrival: stdinArrival,
            renderer: renderer,
            renderWake: renderWake,
            pacer: pacer,
            hold: hold,
            renderOneFrame: renderOneFrame,
            stopStallWatchdog: stopStallWatchdog,
            tmuxHooks: tmuxHooks)
    }

    private func runLoopTurn(_ parts: inout RunLoopParts) async -> Turn {
        // An alternate signal stack for the thread this iteration runs on,
        // so a stack overflow in its frame still pays the terminal back.
        // On Darwin the main thread, once; on Linux whichever pool thread
        // the wait below resumed on.
        FatalSignalTerminalRestore.provideAlternateStack()

        if runHasEnded() { return .stop }

        // Terminal resize (SIGWINCH): rewrite every line at the new size.
        if signals.consumeResizeFlag() {
            frameTrace?.note(.resize)
            parts.renderer.invalidateDiffCache(debounceProbes: true)
            parts.pacer.requestRender()
        }

        serveStops(renderer: parts.renderer, cursorTimer: parts.cursorTimer, pacer: &parts.pacer)

        // Read + dispatch all pending terminal events (non-blocking),
        // BEFORE the render so a keypress / mouse action shows up in the
        // same frame it triggers. Extracted so the main loop stays legible.
        //
        // If an action ended it, a `Task` the action started has its first
        // slice before the frame, so the frame shows what it writes first:
        // `Task { isSaving = true; … }` disables a button as a plain write
        // does, in SwiftUI too.
        if drainTerminalEvents(
            inputHandler: parts.inputHandler, renderer: parts.renderer,
            cursorTimer: parts.cursorTimer, hold: &parts.hold) {
            await Task.yield()
        }

        // What has been asked for so far is read from here on, by the fold
        // and the exit's check: no wake is owed for it.
        parts.renderWake.served()

        // A quit among those events ended the drain where it was read
        // (⌃Q, a confirmed quit, a `dismiss()` from a key handler): leave
        // now, with no frame. What was typed behind it is not dispatched,
        // and the teardown's flush drops it with any type-ahead still
        // unread, as it would have been had it arrived a read later.
        if runHasEnded() { return .stop }

        // Fold a state change, and any animation tick the cheap path could
        // not serve, into the pending-render flag.
        if foldPendingWork(
            alreadyPending: applyWindowSizeReport(renderer: parts.renderer) || parts.pacer.isRenderPending,
            renderer: parts.renderer, cursorTimer: parts.cursorTimer) {
            parts.pacer.requestRender()
        }

        // One monotonic reading drives every decision up to the frame — the
        // animation-fired test and the render-now test share it, so neither
        // can disagree about whether a deadline has passed.
        let now = MonotonicClock.nowNanoseconds
        if let frameTrace, parts.pacer.isAnimationDue(now: now) { frameTrace.note(.wake) }
        if tuiContext.tooltipState.fireDuePendingInvalidations(nowNanos: Int64(bitPattern: now)) {
            frameTrace?.note(.wake)
            parts.pacer.requestRender()
        }

        // Render if a frame is due — a state change, or an animation lattice
        // or wake whose deadline `now` has reached — AND the frame-rate cap has
        // cleared. The render moves both the cap and the next deadline
        // strictly past `now`, so the wait computed below is always a real
        // positive interval, never a spurious "block forever".
        //
        // If an action was waiting for this frame, what is behind it goes
        // next, with no wait. Bytes already read would wake nothing, and the
        // wait would be the input poll's, for nothing.
        let rendered = parts.pacer.renderIfDue(now: now, parts.renderOneFrame)
        //
        // A frame whose hit regions changed what it shows under the resting
        // pointer after it drew — a menu's highlight — is followed by the
        // frame that draws that before any input is read
        // (`RenderLoop.owesPointerFrame`).
        if rendered, frameDrawn(renderer: parts.renderer, hold: &parts.hold) { return .continueLoop }

        // What is owed between frames — the progress bar, sent again where
        // it is due — and then how long to wait, or nil to block until woken.
        // Read again after a frame: the wait runs from here, and counted from
        // before the frame it would be too long by what the frame took.
        let waitNanos = betweenFrames(
            renderer: parts.renderer, pacer: parts.pacer, now: rendered ? MonotonicClock.nowNanoseconds : now,
            isHoldingInput: parts.hold.isHolding)

        // Block until woken (stdin data or a render-request `wake()`), or —
        // when a render is pending or an animation is due — until that target.
        // The wait releases the main actor, so the observer's `wake()` hop and
        // other queued main-actor work run between frames.
        await parts.stdinArrival.waitForArrival(timeoutNanoseconds: waitNanos)
        return .continueLoop
    }
}

// MARK: - Private Helpers

extension AppRunner {
    /// Starts tmux's single combined startup probe (`list-clients` +
    /// `variation-selector-always-wide`) off the main actor so its subprocess
    /// overlaps with `terminal.askingAtLaunch`.
    private func startStartupTmuxProbe() -> Task<TerminalHost.TmuxProbeReading?, Never>? {
        guard TerminalHost.isTmux else { return nil }
        return Task.detached(priority: .userInitiated) { TerminalHost.probeTmux() }
    }

    /// Installs tmux's client-change and theme-change hooks off the main actor
    /// after the first frame, then triggers one async capability refresh so a
    /// client that attached between the startup probe and hook installation is
    /// not missed.
    private func startTmuxHooks(renderer: RenderLoop<A>) -> TmuxHookInstaller? {
        guard TerminalHost.isTmux else { return nil }
        let installer = TmuxHookInstaller(onInstalled: { [weak renderer] in
            renderer?.clientCapabilities.refresh()
        })
        installer.start()
        return installer
    }

    /// Masks the user's quit key in the driver while it is to ask before it
    /// quits, or the bindings the frame just registered declare one on a chord
    /// its byte could be for, and gives it back otherwise
    /// (`Terminal.maskQuitKey(for:confirming:)`): asked after every frame, the
    /// line discipline set only when the answer changes.
    private func maskQuitKeyForBindings(of inputHandler: InputHandler) {
        terminal.maskQuitKey(
            for: inputHandler.quitKeyBindings(byte: terminal.quitKeyByte, hostAliases: hostQuitByteAliases),
            confirming: quitPrompt.asks(before: .signalKey))
    }

    /// What follows every frame once it is on the screen: the driver's quit
    /// key masked or given back for the bindings it registered, and the keys
    /// it owes pressed.
    private func finishFrame(with inputHandler: InputHandler) {
        maskQuitKeyForBindings(of: inputHandler)
        pressKeysAfterFrame(to: inputHandler)
    }

    /// Presses the keys owed once a frame is on the screen (`KeysAfterFrame`):
    /// a menu bar's item's key, which goes once the frame that closed the
    /// menu has handed the focus back. Each through the whole chain, as a key
    /// typed now — or the quit, as the quit key asks for it; another frame
    /// shows what they did.
    private func pressKeysAfterFrame(to inputHandler: InputHandler) {
        let owed = tuiContext.keysAfterFrame.take()
        guard !owed.isEmpty else { return }
        for item in owed { inputHandler.perform(item) }
        appState.setNeedsRender()
    }

    /// Starts what watches for a loop that has stopped reading: the stall
    /// watchdog (`StallWatchdog`), which pops the kitty keyboard protocol's
    /// flags while the loop is stalled with input waiting, and the quit key's
    /// watch (`UnreadQuitKeyWatch`), which quits if ⌃\ is in it; each armed only
    /// while it can help (`Terminal.refreshStallWatch()`), and the second told
    /// to wake the loop for what it reads on its behalf. Returns what stops them.
    /// wasip1 has no driver to hand ⌃\ back to, and neither.
    private func startStallWatchdog(wakingLoop stdinArrival: StdinArrivalNotifier) -> () -> Void {
        // Nor has Windows, whose console raises Ctrl-Break however stalled the
        // app (`FatalSignalTerminalRestore`).
        #if canImport(WASILibc) || os(Windows)
            return {}
        #else
            let watchdog = StallWatchdog(gate: terminal.writeGate, output: terminal.outputDescriptor)
            watchdog.start()
            let quitKeyWatch = terminal.quitKeyWatch
            quitKeyWatch.start { [weak stdinArrival] in
                Task { @MainActor in stdinArrival?.wake() }
            }
            return {
                watchdog.stop()
                quitKeyWatch.stop()
            }
        #endif
    }

    /// Whether the run has been ended, by the quit (``isRunning`` cleared), a
    /// graceful shutdown's signal (SIGINT, SIGTERM) or an in-app
    /// `@Environment(\.dismiss)` call, and the loop is to leave: asked at the
    /// top of each iteration, after the drain, and by the drain before each
    /// event it reads, so nothing read behind a quit is dispatched.
    ///
    /// `dismiss()` lets a view exit the run loop cleanly without resorting to
    /// `exit()`, which skips the teardown: the terminal is paid back by
    /// `FatalSignalTerminalRestore`'s `atexit` handler, as for a SIGQUIT, but
    /// settings are not flushed. The top-level action asks this app's render
    /// state (`TUIContext.exitAction`).
    private func runHasEnded() -> Bool {
        scenes?.quitIfNoWindowIsOpen()
        if signals.shouldShutdown || appState.consumeShouldExit() { isRunning = false }
        return !isRunning
    }

    /// Whether a host with no SIGWINCH said it has a new size, among the input just
    /// read, and every line is to be rewritten at it, as the signal's branch in the
    /// loop has them.
    private func applyWindowSizeReport(renderer: RenderLoop<A>) -> Bool {
        guard terminal.consumeWindowSizeReport() else { return false }
        renderer.invalidateDiffCache(debounceProbes: true)
        return true
    }

    /// Tells `hold` a frame has been drawn, and stops the reading of input
    /// again for the frame that one owes, where its hit regions changed what
    /// it shows under the resting pointer after it drew
    /// (`RenderLoop.owesPointerFrame`, ``ActivationHold/frameOwesAnother(atNanos:)``),
    /// asking for that frame. The first frame, drawn before the loop, owes
    /// none: no pointer has reported anything yet, so nothing rests under one.
    ///
    /// - Returns: Whether the reading was holding for the frame drawn
    ///   (``ActivationHold/frameDrawn()``), so what is behind it goes next.
    func frameDrawn(renderer: RenderLoop<A>, hold: inout ActivationHold) -> Bool {
        let waited = hold.frameDrawn()
        if renderer.takeOwedPointerFrame(), hold.frameOwesAnother(atNanos: MonotonicClock.nowNanoseconds) {
            appState.setNeedsRender()
        }
        return waited
    }

    /// Folds this iteration's reasons to render into one flag.
    ///
    /// A state change always needs a frame. An animation tick usually does not:
    /// it is served by advancing the animated cells of the frame already on
    /// screen. Replay is skipped when a render is due anyway — one is strictly
    /// better, and replaying first would paint the old frame's cells over
    /// content about to change.
    /// Internal rather than `fileprivate` only so a test can name it: the sole
    /// caller is the `while isRunning` loop, which enters raw mode and installs
    /// signal handlers before it gets here, so the three rules below were
    /// reachable from nothing a unit test can drive.
    func foldPendingWork(
        alreadyPending: Bool, renderer: RenderLoop<A>, cursorTimer: CursorTimer
    ) -> Bool {
        var pending = alreadyPending
        if appState.needsRender {
            frameTrace?.note(.state)
            appState.didRender()
            pending = true
        }
        if pending {
            // A full frame supersedes any tick, so drop them rather than let
            // them queue up and fire against the frame after next.
            _ = appState.consumePendingAnimationClocks()
            return true
        }
        let needsFrame = !serveAnimationTicks(renderer: renderer, cursorTimer: cursorTimer)
        if needsFrame { frameTrace?.note(.tick) }
        return needsFrame
    }

    /// Advances the clocks that ticked, without rendering, by replaying the
    /// runs the frame on screen left for them.
    ///
    /// - Returns: `false` if a full render is needed instead — some view still
    ///   builds its appearance from a phase as it renders, there is no frame to
    ///   patch yet, nothing on screen animates on any clock that ticked, or the
    ///   chrome animates on one that did, which only a render can advance.
    ///   That is the behaviour this replaces, so falling back is always safe.
    /// Internal rather than `fileprivate` for the same reason as
    /// ``foldPendingWork(alreadyPending:renderer:cursorTimer:)``.
    func serveAnimationTicks(
        renderer: RenderLoop<A>, cursorTimer: CursorTimer
    ) -> Bool {
        let ticked = appState.consumePendingAnimationClocks()
        guard !ticked.isEmpty else { return true }  // nothing ticked; nothing owed
        // The clocks worth advancing, not all of the ones that ticked: the
        // timer posts both on every wake, and a clock this frame left no runs
        // for has nothing to advance. See `replayableClocks(among:)`.
        let replayable = renderer.lastActivity.replayableClocks(among: ticked)
        guard !replayable.isEmpty else { return false }
        var elapsed: [AnimationClock: Double] = [:]
        for clock in replayable {
            elapsed[clock] = cursorTimer.elapsed(for: clock)
        }
        // No re-plan of the sleep here, although there used to be one. By the time this
        // runs the timer has already begun its next sleep — the plan it needed was the
        // one made at its wake, which `CursorTimer.planner` now makes.
        let startNanos = frameTrace == nil ? 0 : MonotonicClock.nowNanoseconds
        let replayed = renderer.replayAnimations(elapsed: elapsed)
        if replayed {
            frameTrace?.recordReplay(
                startNanos: startNanos, totalBytes: terminal.frameBytesSent, cache: tuiContext.renderCache)
        }
        return replayed
    }

    /// Makes an update between frames what `renderFrame` makes a frame, with
    /// nothing written: the same clocks and the same fence, and the frame it
    /// asks for follows ("An Update For Each Transaction", `State.swift`).
    fileprivate func wireUpdates(
        renderer: RenderLoop<A>, cursorTimer: CursorTimer, scheduler: AnimationScheduler
    ) {
        renderer.drawsUpdates { [weak renderer] in
            scheduler.beginFrame()
            let frameNow = FrameClock.nowNanos
            let frameDate = FrameClock.nowDate
            cursorTimer.observe(nowNanos: UInt64(bitPattern: frameNow))
            renderer?.render(
                pulsePhase: cursorTimer.breathPhase,
                cursorTimer: cursorTimer,
                animationScheduler: scheduler,
                frameNowNanos: frameNow,
                frameDate: frameDate,
                writesFrame: false)
            scheduler.endFrame()
        }
    }

    /// Renders one frame and returns the per-frame state the run loop tracks: the
    /// timestamp of this render (for the frame-rate cap) and the soonest instant
    /// any live animation lattice or wake next fires (`nil` if nothing is animating).
    ///
    /// The scheduler is fenced begin…end around the render: animating views
    /// re-declare their lattices and wakes *during* the render (via
    /// `requestAnimation` and `requestWake`), then the next-firing query reads the
    /// union of every one still live. Wakes and the query use `frameNow`, so
    /// "soonest firing after this frame" is exact integer arithmetic, not a clock
    /// that drifted between the two. Also
    /// republishes the demand-driven pulse/cursor clocks (kept ticking only while
    /// a frame consumed them) and the mouse-tracking mode.
    fileprivate func renderFrame(
        renderer: RenderLoop<A>,
        cursorTimer: CursorTimer,
        scheduler: AnimationScheduler
    ) -> FramePacer.Frame {
        scheduler.beginFrame()
        // The two clocks read together, so a wake counted from the wall clock
        // lands where it was counted to on the monotonic one.
        let frameNow = FrameClock.nowNanos
        let frameDate = FrameClock.nowDate
        // Before the breath is read below, so the phase it passes and every clock
        // read inside the frame are this frame's instant — see `CursorTimer.observe`.
        cursorTimer.observe(nowNanos: UInt64(bitPattern: frameNow))
        let activity = renderer.render(
            pulsePhase: cursorTimer.breathPhase,
            cursorTimer: cursorTimer,
            animationScheduler: scheduler,
            frameNowNanos: frameNow,
            frameDate: frameDate)
        scheduler.endFrame()
        // Demand-driven animation clock: kept ticking only while a frame
        // actually consumed it, so a static screen drives no further frames.
        // It keeps running while EITHER a view reads it as it renders or the
        // frame left runs on it — the second is the cheap path, and stopping
        // the clock because nobody read the phase would freeze it.
        // ANY clock: the frame may animate content without anything focused
        // reading the phase, and stopping the timer then freezes the
        // indeterminate bars.
        let clockLive =
            activity.usesPulse || activity.usesCursor || !activity.animatedClocks.isEmpty
        if clockLive, renderer.stillDate == nil {
            // Sleep exactly as long as nothing can change — see
            // `RenderLoop.timeUntilNextChange(elapsed:)`.
            cursorTimer.advance(by: renderer.timeUntilNextChange(elapsed: cursorTimer.elapsed))
            cursorTimer.start()
        } else {
            cursorTimer.stop()
        }
        let deadline = scheduler.nextFiring(after: frameNow).map { UInt64(bitPattern: $0) }
        // Re-evaluate the mouse-tracking mode (modifiers may elevate it this
        // frame); only re-emitted when it actually changes.
        let effective = renderer.effectiveMouseSupport()
        terminal.applyMouseSupport(effective)
        tuiContext.mouseEventDispatcher.setActiveSupport(effective, isFrameFinal: true)
        // After the mouse mode, which on Ghostty resets the pointer's shape.
        showPointerShape()
        // What a SIGQUIT owes for the images this frame put in or took out,
        // and the hairline strips it made or deleted. (What a signal owes for
        // the title it saved, the terminal's ledger owed as the frame went
        // out: `Terminal.hostState`.)
        terminal.oweFarewell(for: tuiContext.terminalImageStore, hairlines: renderer.hairlines)
        return FramePacer.Frame(animationDeadlineNanos: deadline)
    }

    /// A frame rendered outside the pacer — the one before a Ctrl-Z suspend, the
    /// debug frame dump — stamped and shown to the clock the way `renderFrame`
    /// does it: one reading, observed before the breath is read.
    func renderOutsidePacer(renderer: RenderLoop<A>, cursorTimer: CursorTimer) {
        let frameNow = FrameClock.nowNanos
        let frameDate = FrameClock.nowDate
        cursorTimer.observe(nowNanos: UInt64(bitPattern: frameNow))
        renderer.render(
            pulsePhase: cursorTimer.breathPhase, cursorTimer: cursorTimer, frameNowNanos: frameNow,
            frameDate: frameDate)
    }

    /// Moves the scene between ``ScenePhase/active`` and ``ScenePhase/inactive``
    /// on a focus report from the terminal (mode 1004, which `enableRawMode`
    /// turns on).
    ///
    /// - While the scene is ``ScenePhase/background`` it does nothing: that
    ///   phase belongs to the suspend, which sets `.active` again itself.
    /// - A report of the phase the scene already has asks for no frame. A
    ///   terminal may report focus in as reporting is enabled.
    /// - Focus in restarts the focus breath and the caret, so they come back at
    ///   their bright start rather than wherever the clock has run to, and asks
    ///   the terminal what colours it paints now: the user has been in another
    ///   window, and may have changed this one while they were there (step 5d
    ///   of the colour plan — see ``TerminalColorRequester``). Only when the
    ///   phase actually moved, so the report a terminal may send as reporting is
    ///   enabled costs nothing.
    /// - Focus out lets go of the pointer, whatever the phase: its hover is
    ///   exited and its help goes (``MouseEventDispatcher/pointerLeft()``).
    /// - Otherwise it asks for a frame, which draws the new look. After a focus-out
    ///   frame nothing reads the cursor clock or leaves runs on it, so the
    ///   timer stops, or keeps running only for content animations.
    func terminalFocusChanged(isFocused: Bool, cursorTimer: CursorTimer, renderer: RenderLoop<A>) {
        // The pointer goes with the focus: nothing reports it while it is in
        // another window (`MouseEventDispatcher.pointerLeft()`).
        if !isFocused, tuiContext.mouseEventDispatcher.pointerLeft() { appState.setNeedsRender() }
        guard tuiContext.movePhase(forTerminalFocus: isFocused) else { return }
        if isFocused {
            cursorTimer.restartFocusPhase()
            renderer.terminalFocusRegained()
            // The user may have changed the host's settings while away, and
            // their settings for all programs in another program.
            hostSettings?.refresh()
            renderer.viewPreferenceOverrides.reloadAllPrograms()
        }
        appState.setNeedsRender()
    }

    /// Reads and dispatches every terminal event currently pending (up to a
    /// per-frame cap of 128, which avoids paste lag without letting a flood
    /// spin the loop). Called BEFORE the frame renders so a keypress / mouse
    /// action shows up in the same frame it triggers.
    ///
    /// A consumed key or mouse event requests a render: focus / scroll moves go
    /// through plain (non-`@State`) handler properties that don't themselves
    /// call `setNeedsRender()`, so without this an arrow-key List navigation
    /// would move the selection but never repaint.
    ///
    /// A control's action ends the reading, whatever is behind it, and it stays
    /// ended until a frame has drawn the action (``ActivationHold``): a later
    /// call reads what is left, in order. Until then a call only moves what has
    /// reached the descriptor into the terminal's buffer. The read source is
    /// level-triggered, so a byte left there would wake the loop over and over
    /// until the frame-rate cap cleared.
    ///
    /// A quit ends the reading for good (``runHasEnded()``): nothing behind it
    /// is dispatched, and the loop leaves without a frame.
    ///
    /// - Returns: Whether an action ended the reading in this call.
    fileprivate func drainTerminalEvents(
        inputHandler: InputHandler,
        renderer: RenderLoop<A>,
        cursorTimer: CursorTimer,
        hold: inout ActivationHold
    ) -> Bool {
        // The loop is reading its input: what tells the stall watchdog it is
        // not stalled. If it popped the kitty flags while the loop was, push
        // them back before reading what came in meanwhile.
        #if !canImport(WASILibc) && !os(Windows)
            if terminal.writeGate.noteDrain() { terminal.recoverFromStall() }
        #endif
        guard !hold.isHolding else {
            terminal.appendDrain()
            return false
        }
        var eventsProcessed = 0
        let maxEventsPerFrame = 128
        var stoppedForAction = false
        while true {
            // A quit read in this batch ends it: the keys typed behind ⌃Q (a
            // Return, say, which would run the focused button's action) are not
            // the app's any more. The loop leaves when this returns.
            if runHasEnded() { break }
            // Before each read rather than after each event, so an action run
            // between drains (a key owed after a frame) holds the next read too.
            if inputOwesAFrame(), hold.actionRan(atNanos: MonotonicClock.nowNanoseconds) {
                appState.setNeedsRender()
                stoppedForAction = true
                break
            }
            guard eventsProcessed < maxEventsPerFrame else { break }
            guard let input = terminal.readEvent() else {
                hold.readEverything()
                break
            }
            switch input {
            case .key(let keyEvent):
                focusManager.noteInputSource(.keyboard)
                tuiContext.mouseEventDispatcher.noteInput()
                // "`": dump the current frame to a file (debug shortcut, not
                // consumed). Opt-in via TUI_DEBUG_FRAME_DUMP=1 — unguarded,
                // every backtick ANYWHERE (typing one into a TextField, a
                // Markdown snippet in a TextEditor) silently wrote a frame
                // file into the user's working directory. Force a full
                // repaint first so the snapshot captures every line.
                if keyEvent.key == .character("`"), !keyEvent.command, keyEvent.phase == .press, frameDumpEnabled {
                    renderer.invalidateDiffCache()
                    renderOutsidePacer(renderer: renderer, cursorTimer: cursorTimer)
                    terminal.dumpLastFrame()
                    // The notice went out behind the diff writer's back.
                    renderer.forgetTerminalStyling()
                }
                // What the key shows of the terminal (Option sent as Meta), drawn
                // by the frame it asks for, whether or not anything takes it.
                let learnt = tuiContext.observeTerminalInput(keyEvent)
                let silencedTooltip = inputHandler.silencePointerTooltip(for: keyEvent)
                if inputHandler.handle(keyEvent) || silencedTooltip || learnt {
                    appState.setNeedsRender()
                }

            case .mouse(let mouseEvent):
                focusManager.noteInputSource(.pointer)
                // Re-render only when a handler consumed the event — with
                // any-event mouse mode the terminal reports every motion.
                // In the screen's coordinates, which are the frame's: the
                // chrome is drawn into the frame with the page, so nothing
                // needs translating.
                if tuiContext.mouseEventDispatcher.dispatch(mouseEvent, noting: focusManager) {
                    appState.setNeedsRender()
                }

            case .focusChanged(let isFocused):
                // Deliberately no `noteInputSource`: a focus report is the
                // terminal speaking, not the user choosing the keyboard or the
                // pointer.
                terminalFocusChanged(
                    isFocused: isFocused, cursorTimer: cursorTimer, renderer: renderer)

            case .modifierKeys(let state):
                // A modifier key on its own (kitty keyboard protocol only).
                // Not a key, so no key handler hears it and it does not make
                // the keyboard the input source: a Shift held for a Shift-click
                // is the pointer's. The views listening for it hear it now,
                // and a frame follows only if one drew from it.
                tuiContext.mouseEventDispatcher.noteInput()
                if tuiContext.modifierKeys.record(state) {
                    appState.setNeedsRender()
                }
            }
            eventsProcessed += 1
            frameTrace?.note(.input)
        }
        // Colour answers that came in among those bytes: one that missed the
        // startup exchange's deadline (under tmux that is the normal case for the
        // sixteen slots — a silent client holds its fence about half a second),
        // or one the terminal volunteered because its theme changed. The parser
        // siphons them out of the keystrokes; taking them once per drain makes a
        // burst of replies one publication and one repaint.
        renderer.noteVolunteeredColorReplies(
            terminal.takeVolunteeredColorReplies(), sawStatusFence: terminal.takeStatusFence())
        // The pointer may have moved onto another style: shown now, with no
        // frame needed for it.
        showPointerShape()
        return stoppedForAction
    }

    fileprivate func cleanup(renderer: RenderLoop<A>, tmuxHooks: TmuxHookInstaller?) async {
        // First, so that a closure handed to `\.handOffTerminal` from here on
        // (a view's `onDisappear`) just runs, the terminal no longer the app's.
        tuiContext.terminalHandOff.handler = nil
        // Before the terminal teardown: this forks tmux, and doing it while our
        // pane is still alive is the tidy window. Awaits any in-flight startup
        // hook installation so a quit mid-install still removes its hooks; skips
        // removal if installation was cancelled before it began. A crash skips
        // this — then the hooks' own `||` arm removes them on their next firing
        // instead (see `TerminalHost.tmuxClientChangeHookArguments`).
        await tmuxHooks?.stopAndRemove()
        // Give the terminal back the images this app put in it, while there is
        // still a terminal to write to. A transmitted image is retained under
        // its id for as long as the TERMINAL runs, which outlives the app —
        // quitting without this leaves a tab holding megabytes for a picture
        // nobody can see. Written directly rather than queued: there is no
        // further frame to drain it.
        tuiContext.terminalImageStore.releaseAll()
        // The same hand-back as `suspendUntilContinued`'s, with the farewell.
        terminal.handBack(farewell: exitFarewell(renderer: renderer), restoringStyling: renderer.restoreTerminalStyling)
        // What the app printed while it ran, under the shell's prompt.
        finishOutputCapture()
        SoftTrap.terminalRestored()
        signals.stop()
        appState.clearObservers()
        focusManager.clear()
        tuiContext.reset()
        // Persistence writes are queued asynchronously (and coalesced), so a
        // value stored moments before quitting may not have reached disk yet.
        // Flush behind any queued save — without this, "change a setting and
        // quit" sometimes silently lost the setting. Every store the scenes
        // name, and the scene state beside each, not the default's alone: a
        // `@SceneStorage` write just before a quit was lost so.
        renderer.scenes.synchronizeStores()
    }
}
