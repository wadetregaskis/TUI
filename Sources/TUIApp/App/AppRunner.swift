//  🖥️ TUI — A Terminal UI framework for Swift
//  AppRunner.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIChrome
import TUIFoundation

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#elseif canImport(WASILibc)
    import WASILibc
#endif

// MARK: - App Runner

/// Runs an App.
///
/// `AppRunner` is the main coordinator that owns the run loop and
/// delegates to specialised managers:
/// - `SignalManager` - POSIX signal handling (SIGINT, SIGWINCH); on Windows
///   the console's control handler (`SignalManager+Windows.swift`)
/// - `InputHandler` - Key event dispatch (status bar, views, defaults)
/// - `RenderLoop` — Rendering pipeline (scene + status bar)
@MainActor
internal final class AppRunner<A: App> {
    let app: A
    private let wiring: AppWiring
    let appState: AppState
    var focusManager: FocusManager { wiring.focusManager }
    private var statusBar: StatusBarState { wiring.statusBar }
    var quitPrompt: QuitPrompt { wiring.quitPrompt }
    let terminal: Terminal
    /// Internal rather than private so a test can read and set the scene phase
    /// the loop holds (see `terminalFocusChanged(isFocused:cursorTimer:)`).
    let tuiContext: TUIContext
    var isRunning = false
    /// Wakes the run loop from its wait, while it runs: what the quit calls,
    /// after ending the run.
    var wakeLoop: (() -> Void)?

    /// Which of ⌃4, ⌃| and ⌃⇧\\ the host may send ⌃\\'s byte for in its
    /// legacy encoding (`TerminalClient.quitByteAliases(_:)`): settled once
    /// the host is identified, at startup; until then, as for any host not
    /// measured, all of them.
    var hostQuitByteAliases: TerminalClient.QuitByteAliases = .all

    // Refusal review O1.
    /// The host's own settings — its accessibility settings — read at launch
    /// and whenever the terminal regains the focus. Internal so a test can
    /// stand in for the host; `nil` until ``run()`` makes it.
    var hostSettings: HostSettingsRefresher?
    let signals = SignalManager()

    /// `TUI_FRAME_TRACE`: `nil` unless it is set, and then a line per frame.
    let frameTrace = FrameTrace.fromEnvironment()

    #if !canImport(WASILibc)
        /// What the app writes to standard output and standard error while the
        /// run has the terminal, where it is captured (`OutputCapture`):
        /// ``startOutputCapture()`` to ``finishOutputCapture()``.
        var outputCapture: OutputCapture?

        /// What the app shows of its kept output: the toast standard error
        /// puts up, and the Message Log sheet. Made with ``outputCapture``.
        var outputPanel: OutputPanel?
    #endif

    /// The run loop's scenes, once it is made: what the quit key flushes the
    /// stores of (``ScenePresenter/synchronizeStores()``), the input chain
    /// being made before the loop.
    weak var scenes: ScenePresenter?

    /// - Parameters:
    ///   - app: The app whose scene this runner drives.
    ///   - appState: The app's render state: the render-request queue the loop
    ///     polls, the one every seam here signals, and the runner's context's
    ///     (`TUIContext.appState`), which a `@State` write and an `@Observable`
    ///     change reach through the render cache's link, and the changes made
    ///     with no view in hand reach as the app whose work is under way
    ///     (`AmbientApp`, bound by ``run()``). A fresh one by default: every app
    ///     has its own.
    ///
    ///     A parameter only so a TEST can hold the instance this runner signals
    ///     before it makes one; `tuiContext.appState` is the same object.
    init(app: A, appState: AppState = AppState()) {
        self.app = app
        self.appState = appState
        self.wiring = AppWiring(appState: appState, triggersThemeRenders: true)
        self.terminal = Terminal()
        // The one context whose copies reach this machine's clipboard (where
        // the rule sends them there at all), whose links reach its URL opener
        // (where opening URLs is on), and whose toasts reach its own
        // notifications (where the terminal posts none and the person is
        // here): the app's, which runs the platform's helpers. Every other
        // context keeps all three in memory.
        self.tuiContext = TUIContext(
            clipboard: SystemClipboard.Backend(), urlOpener: SystemURLOpener(), systemNotifier: SystemNotifier(),
            appState: appState)
    }
}

// MARK: - Internal API

extension AppRunner {
    /// Publishes this runner's URL opener to the actions no environment handed
    /// one (``TerminalURLOpening/runLoopOpener``): an `OpenURLAction` the app
    /// made itself and calls directly. ``run()`` calls it at startup and
    /// withdraws it when the run ends.
    ///
    /// Its own method only so a test can check what is published, in an exit
    /// test: it is the process's.
    func publishURLOpener() {
        TerminalURLOpening.runLoopOpener = tuiContext.urlOpener
    }

    /// The five-layer key-dispatch chain over the runner's collaborators —
    /// which an OSC 5522 paste asks, too, which of the clipboard's types the
    /// focused view's paste commands take.
    func makeInputHandler() -> InputHandler {
        let handler = makeKeyDispatchChain()
        terminal.acceptsPasteType = { [handler] mime in handler.acceptsPaste(ofMIMEType: mime) }
        return handler
    }

    private func makeKeyDispatchChain() -> InputHandler {
        wiring.makeInputHandler(
            tuiContext: tuiContext,
            // Woken as well as ended: a quit made outside the drain (a menu's
            // Quit, pressed once its frame is up) must get the loop past its
            // wait to see it, and no render request is left to do that once
            // they are coalesced (`RenderRequestWake`).
            onQuit: { [weak self] in
                self?.isRunning = false
                self?.wakeLoop?()
            },
            // Ctrl-Z, unconsumed by any view: give it its shell meaning. The
            // loop suspends between frames, and stops the whole foreground
            // group, as the signal the key would have been in cooked mode
            // does (`SignalManager.stopForSuspend(_:)`). A no-op where there
            // is no job control: wasip1 and Windows, where ⌃Z is a key like
            // any other.
            onSuspend: { [weak self] in
                self?.signals.requestSuspend()
            },
            quitKey: { [terminal] in terminal.quitKeyByte },
            // The user's quit key, read by the chain rather than acted on by
            // the driver, with nothing left to ask: the signal the byte would
            // have raised, to the process group the driver would have raised it
            // in (`QuitKeyReport`), which leaves the terminal as a quit does
            // (`FatalSignalTerminalRestore`).
            onQuitKey: { [weak self] in
                #if !canImport(WASILibc)
                    QuitKeyReport.quit(synchronize: { ScenePresenter.synchronizeStores(of: self?.scenes) })
                #endif
            },
            // ⌃\ may be ⌃4, ⌃| or ⌃⇧\ only in the legacy encoding: under the
            // kitty keyboard protocol each arrives as itself.
            quitByteAliasing: { [weak self, terminal] in
                terminal.keyboardEnhancement.isEmpty ? (self?.hostQuitByteAliases ?? .all) : []
            },
            onShowOutput: { [weak self] in self?.showOutput() }
        )
    }

    /// Makes the app's one undo manager and hands it to everything that uses
    /// it: the environment (`\.undoManager`, through the context), the input
    /// chain's undo and redo keys, and the status bar's undo and redo items.
    /// Here rather than in `TUIContext`'s initialiser because `UndoManager` is
    /// isolated to the main actor, and that initialiser is not.
    func makeUndoManager() {
        wiring.attachUndoManager(UndoManager(), to: tuiContext)
    }

    /// Publishes what the host does that a view decides on as it renders,
    /// which the render path cannot ask, not being main-actor isolated:
    /// whether it honours OSC 8 hyperlinks (a `Link` decides whether to emit
    /// one while rendering).
    ///
    /// And whether it takes the pointer's shape by name (OSC 22), which the
    /// terminal decided as it was made, to `\.terminalFeatures`, which
    /// `pointerStyle(_:)` reads as it renders; with whether TUI's own
    /// controls set theirs.
    private func publishHostAnswers() {
        TerminalClient.applyHyperlinkSupport()
        let pointerHost = terminal.pointerShapeHost
        tuiContext.terminalFeatures = tuiContext.terminalFeatures.withPointerShapes(
            pointerHost != nil,
            controlPointerShapes: TerminalClient.builtInPointerShapes(
                host: pointerHost, environment: ProcessInfo.processInfo.environment))
    }

    /// Gives the pointer the shape the views under it ask for
    /// (`MouseEventDispatcher.pointerShapeUnderPointer()`), where the terminal
    /// takes one: after each batch of input, which may have moved the pointer,
    /// and after each frame, which may have moved what is under it. Written
    /// only when it changes.
    func showPointerShape() {
        guard terminal.pointerShapeHost != nil else { return }
        terminal.showPointerShape(tuiContext.mouseEventDispatcher.pointerShapeUnderPointer())
    }

    /// Asks the terminal all that `runLoop`'s startup asks of it, publishing
    /// what the answers settle as it goes.
    func askTerminal() {
        // Who the terminal is, by its own answer, and what may be asked of it
        // now that it is named.
        identifyHost()

        // The host's width traits, published before anything measures a view:
        // the claim follows the host now, so layout must see it from frame one.
        // And, for the same reason, what else it does that a view decides on
        // as it renders (``publishHostAnswers()``).
        TerminalClient.applyWidthTraits()
        publishHostAnswers()
        // And this machine's URL opener, for the one caller no environment
        // reaches: an `OpenURLAction` the app made itself and calls directly.
        // Withdrawn when the run ends, so nothing outside a running app reaches
        // this machine's opener. See ``TerminalURLOpening/runLoopOpener``.
        publishURLOpener()
        // What the terminal draws, paints and reports, asked of it now that it
        // is named, and published before the first frame (`askTerminalAtLaunch`).
        askTerminalAtLaunch()
    }

    /// Asks the terminal who it is, and then what may be asked only of a named
    /// one: before the render loop, whose `FrameDiffWriter` keeps what it reads
    /// of the host at construction.
    private func identifyHost() {
        // Always, inside tmux too, unless the person has said
        // (`TUI_TERM_PROGRAM`). The environment may name another terminal: one
        // that sets no `TERM_PROGRAM` passes on the one it was started in, and
        // ssh passes on none. One write and one round trip.
        if TerminalHost.asksIdentity(environment: ProcessInfo.processInfo.environment) {
            TerminalHost.identify(using: terminal)
            // What raw mode turned on or off by the environment alone, before
            // the terminal had said who it is (`Terminal.keepsAutowrap`).
            terminal.adoptHost(environment: TerminalHost.environment)
        }

        // Which other chords the host may send ⌃\'s byte for, now that it
        // is named.
        hostQuitByteAliases = TerminalClient.quitByteAliases(TerminalClient.current.program)
    }
    /// Turns on the kitty keyboard protocol where the terminal speaks it, and
    /// publishes what the terminal reports, with the chords the host keeps for
    /// itself: to the environment (`\.keyboardReporting`), and to the undo
    /// keys, which name in the status bar the first of each command's keys
    /// this terminal can deliver.
    private func negotiateKeyboardProtocol() {
        terminal.negotiateKeyboardProtocol()
        tuiContext.keyboardReporting = KeyboardReporting(
            flags: terminal.keyboardEnhancement, keptChords: TerminalClient.keptChords(TerminalClient.current.program))
        tuiContext.undoKeys.reporting = tuiContext.keyboardReporting
    }

    /// Asks the now-identified terminal what it can do — graphics, cell points,
    /// colours, the keyboard protocol — and publishes the answers, with what they
    /// settle of its features and capabilities, for the first frame to read.
    /// Part of `runLoop`'s startup, after identification and the width traits.
    private func askTerminalAtLaunch() {
        // Whether it will draw a real picture. Unlike the width traits and host
        // answers `runLoop` publishes first, this one is ASKED rather than
        // looked up — see ``TerminalGraphicsQuery``, which is also why it
        // comes after identification: the exchange is an
        // APC sequence, and Apple Terminal prints those instead of consuming
        // them, so it has to know which host this is before it can decide not
        // to ask. Costs one terminal round trip at startup, and only when
        // nothing has already answered.
        TerminalClient.detectGraphics(using: terminal)
        // And what colours it paints: its default foreground and background
        // (OSC 10/11) and, outside tmux, its sixteen ANSI slots (OSC 4),
        // published to `TerminalColors.current` so the first frame is drawn
        // with them. Also asked rather than looked up, in one round trip
        // fenced by `CSI 5n`, which every measured host answered. Under tmux
        // the slots are left out: tmux forwards OSC 4 to one client and holds
        // the fence about half a second when that client is silent. See
        // ``TerminalColorQuery``.
        TerminalClient.detectColors(using: terminal)
        // And how many of the pixels it reports make a point — the unit an
        // image's natural size is in. After `detectColors`, which carries
        // iTerm2's `CSI 14 t` question on the same round trip so launch pays
        // no extra exchange for it. See ``CellPointsCalibration``.
        TerminalClient.detectCellPoints(using: terminal)
        // Enable OSC 5522 MIME paste events once the colour exchange has
        // answered mode 5522 (or when `TUI_OSC5522=1` / `mimeClipboardSupport`
        // forces it on).
        terminal.enableMIMEPasteEventsIfSupported()
        // The kitty keyboard protocol, where the terminal speaks it: key
        // releases, repeats, modifier keys alone, Caps Lock and the keypad,
        // and Ctrl-H/I/J/M/[ as themselves. Its first question rode on the
        // colour exchange just made, so a terminal that does not speak it
        // pays no round trip; one that does pays one, for the push and its
        // answer. Published before the first frame, which is when a view
        // first reads it.
        negotiateKeyboardProtocol()
        // And what it does with what the app asks of it beyond the screen — a
        // progress bar on its tab, a desktop notification — by which terminal
        // it is, now that it is named: whether it posts a notification,
        // published to `\.terminalFeatures` before the first frame. Whether
        // the frames send the bar goes to the loop (`makeRenderLoop`), which
        // publishes whether it is seen with each frame: under tmux that
        // follows the clients attached.
        tuiContext.terminalFeatures = tuiContext.terminalFeatures.withProgress(
            showsProgress: false, postsNotifications: TerminalClient.notificationsSupported)
        // And everything those answers settle of what the terminal can do,
        // feature by feature, to `\.terminalCapabilities`: its tables, the
        // graphics handshake and the keyboard negotiation, all in by now, so
        // the first frame reads them. The loop adds the progress bar as it
        // learns whether it shows, and a key Option as Meta.
        tuiContext.terminalCapabilities = .atLaunch(
            features: tuiContext.terminalFeatures, reporting: tuiContext.keyboardReporting,
            drawsAmbiguousWide: terminal.drawsAmbiguousWide)
    }

    /// The loop that renders this app's frames to its terminal.
    ///
    /// Not private only so that a test can check what it hands the loop of the
    /// person's variables.
    func makeRenderLoop(initialTmuxReading: TerminalHost.TmuxProbeReading? = nil) -> RenderLoop<A> {
        let loop = RenderLoop(
            app: app,
            terminal: terminal,
            statusBar: wiring.statusBar,
            focusManager: wiring.focusManager,
            paletteManager: wiring.paletteManager,
            appearanceManager: wiring.appearanceManager,
            tuiContext: tuiContext,
            // The one loop that reads the process's environment for it: an
            // app in a real terminal, run by the user who set it.
            requestedAccessibility: TerminalClient.accessibilityRequested,
            declinedAccessibility: TerminalClient.accessibilityDeclined,
            keyNotation: TerminalClient.keyNotationRequested,
            focusBreathes: TerminalClient.focusBreathingRequested,
            springLoadingDelayRequested: TerminalClient.springLoadingDelayRequested
        )
        // And the one that sends the terminal a progress bar, where the
        // terminal it identified takes one.
        loop.sendsProgressReports = TerminalClient.progressReportsSupported
        // And whole rows only, where the startup probe found ambiguous
        // characters drawn wide (`TerminalAmbiguousWidthQuery`).
        loop.diffWriter.writesSpans = terminal.drawsAmbiguousWide != true
        // And frames held only where the terminal did not say the mode does
        // nothing (`Terminal.applyModeVerdicts`), which the scroll levels read.
        loop.diffWriter.framesAreHeld = terminal.synchronizesOutput
        loop.statedByVariables[.focusFollowsPointer] = TerminalClient.focusFollowsPointerRequested
        // And the one that keeps TUI's settings: this program's in the store
        // an `@AppStorage` that names none uses, and the person's for all
        // programs in their file (each moved by `TUI_CONFIG_DIR`).
        loop.viewPreferenceOverrides.adopt(
            programStore: StorageDefaults.backend, allProgramsFile: .current())
        // What the person says about opening links on this computer.
        loop.urlOpeningRequested = URLOpeningChoice.person(environment: ProcessInfo.processInfo.environment)
        loop.sceneStorageSession = TerminalSession.identity(environment: TerminalHost.environment)
        loop.textCursorFollowsFocusRequested = TextCursorFollowsFocus.requested(environment: ProcessInfo.processInfo.environment)
        loop.arrowFocusRequested = ArrowFocus.requested(environment: ProcessInfo.processInfo.environment)
        loop.textRespelling = PlainTerminalText.respelling(in: TerminalHost.environment)
        // And whether it draws SF Symbols: the user's `TUI_SF_SYMBOLS`, else
        // this Mac's font where the user is provably at it (owner ruling
        // O-16), asked once, reusing the startup tmux probe's clients inside
        // tmux so launch does not spawn a second `list-clients`.
        loop.drawsSFSymbols = TerminalClient.drawsSFSymbolsAtLaunch(
            isLocal: {
                TerminalHost.isTmux
                    ? TerminalHost.isLocalSession(tmuxClients: initialTmuxReading?.clients)
                    : SessionLocality.isLocal()
            })
        if TerminalHost.isTmux {
            loop.clientCapabilities.seed(initialTmuxReading.map(ClientCapabilityRefresher.capabilities(from:)))
        }
        loop.progressEvidence = ProgressEvidence(
            absence: TerminalCapabilities.progressAbsence(
                program: TerminalHost.program, environment: ProcessInfo.processInfo.environment),
            presence: TerminalCapabilities.progressPresence(
                program: TerminalHost.program, environment: ProcessInfo.processInfo.environment))
        // The line styles a terminal known only second hand draws, by its
        // sources; for a measured one, the table's row the loop starts with.
        loop.lineStyleSupport = TerminalHost.lineStyles
        wiring.attachOverlays(to: loop.scenes)
        hostOutputPanel(in: loop.scenes)
        scenes = loop.scenes
        return loop
    }

    /// Wires the host-settings refresher for the run, seeding `renderer` before
    /// the first frame when `probe` is ready.
    func startHostSettings(
        renderer: RenderLoop<A>, probe: HostSettingsRefresher.StartupProbe, tmuxClients: [TerminalHost.TmuxClient]?
    ) async {
        hostSettings = await HostSettingsRefresher.start(
            for: renderer.viewPreferenceOverrides, probe: probe, tmuxClients: tmuxClients
        ) { [weak self, weak renderer] settings in
            renderer?.viewPreferenceOverrides.host = settings
            self?.appState.setNeedsRender()
        }
    }

    /// Has the focus system ask for the frames its changes need.
    func wireFocusRepaints(cursorTimer: CursorTimer) {
        // Restart the breath and re-render when the focus moves, so the newly
        // focused control is at its brightest the moment it takes the focus
        // (the phase starts at its bright end — see `CursorTimer.pulsePhase`).
        focusManager.onFocusChange = { [weak cursorTimer, weak appState] in
            cursorTimer?.restartFocusPhase()
            appState?.setNeedsRender()
        }
        // A `@FocusedValue` reader drawn ahead of the view that changed what it
        // reads: one more frame shows the change (`FocusedValueRegistry`).
        focusManager.focusedValues.requestFrame = { [weak appState] in
            appState?.setNeedsRender()
        }
    }

    /// Runs the app until it quits (``whileRunning(_:)``).
    func run() async {
        // One app per process: a second run beside this one would share its
        // terminal, signal handlers and signal debt (`RunningAppClaim`).
        RunningAppClaim.claim()
        defer { RunningAppClaim.release() }
        await whileRunning { await runLoop() }
    }

    /// Runs `body` — the run loop, but for a test — as this app's run.
    ///
    /// This app is the one whose work is under way (`AmbientApp`) for all of
    /// it: every event it handles, every frame it draws, and every task they
    /// start, so a change made there with no view in hand — an `@AppStorage`
    /// write, a top-level `dismiss()` — asks this app for its frame. And it is
    /// noted as running from the localisation service, the process's, so a
    /// change of language or of the strings registered asks this app for its
    /// frame wherever it was made: on a queue of the app's own too, where no
    /// app's work is under way.
    func whileRunning(_ body: () async -> Void) async {
        let localization = LocalizationService.shared
        localization.noteRunning(appState)
        defer { localization.noteStopped(appState) }
        await AmbientApp.$renderState.withValue(appState) {
            await body()
        }
    }
}
