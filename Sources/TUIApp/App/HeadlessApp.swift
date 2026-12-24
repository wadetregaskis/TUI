//  🖥️ TUI — A Terminal UI framework for Swift
//  HeadlessApp.swift
//
//  An app driven frame by frame with no terminal: the real render loop and the
//  real input chain, over an in-memory terminal, for a harness that plays an
//  interaction script against an app and watches what it draws.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUIChrome
import TUICore
import TUIFoundation

// MARK: - Headless App

/// An app assembled the way `AppRunner` assembles one — `RenderLoop`, the
/// five-layer ``InputHandler``, the focus manager, the status bar state,
/// the theme managers — and driven one frame at a time, with no terminal, no
/// signals and no stdin.
///
/// For the `Stress` harness's SESSIONS: an interaction script played against an
/// app, frame after frame, the way a person uses one. A key goes through the
/// chain a keypress goes through, so it reaches the focused control, moves the
/// focus, scrolls the scroll view that owns the key; a frame is the loop's own
/// frame, chrome and diff writer included, so what it costs is
/// what a frame costs. The existing `--bench` renders a view with
/// `renderToBuffer`, which has none of that — no focus manager to type into,
/// no chrome, no emission.
///
/// Time is the caller's: ``frame(atNanos:)`` takes the frame's instant, so two
/// instances fed the same script draw the same pictures, carets and spinners
/// included. A hover or a click arrives at the caller's time too — at the
/// instant of the frame before it, which is the last time the caller named — so
/// what counts from it counts the same in both: a tooltip's delay, and the
/// window that makes two clicks a double click — and everything else that times
/// an event, on the app's one event clock (`TUIContext.eventClock`): the wheel's
/// edge grace, a link's key-repeat window and the scroll phase's quiet. The
/// clipboard's line in the status bar is counted on the frames' own clock, and
/// only a held arrow's repeat (`AutoRepeatTimer`) sleeps on a `Clock` of its
/// own, the machine's unless a test hands it one. Read off the machine's clock,
/// as the hover once was, each instance stamped its own arrival, microseconds apart
/// and further on a loaded machine, so a tooltip could appear a frame sooner in
/// one than in the other; and its delay counted from wherever the machine's
/// clock had got to, which a script stepping its own frames cannot see — a slow
/// machine put the tooltip past the last frame the script played. And a resize
/// is what `SIGWINCH` does in the app — the terminal reports the new size and
/// the diff writer forgets what it drew.
///
/// A change made inside `withAnimation` plays out over the frames that follow
/// it, as it does in the app: each frame is fenced by an ``AnimationScheduler``
/// the way `AppRunner.renderFrame` fences it. Without one a frame cannot
/// animate — `AnimationFrame.canAnimate` is false, because a one-off render
/// would show an animation's first value and never advance — so every
/// animated change, every transition in and out, landed on its end state in
/// one frame, and a harness that exists to watch what an app draws could not
/// see any of them move. Only the fence: the loop's next firing is still the
/// caller's to choose, since time is.
///
/// `package`, not public: harness plumbing, not API.
@MainActor
package final class HeadlessApp {
    private let terminal: InMemoryTerminal
    private let renderer: any HeadlessRendering
    private let inputHandler: InputHandler
    private let tuiContext: TUIContext
    /// The end of each event for the app's undo manager, where it has one.
    private let undoEvents: HeadlessUndoEvents?
    private let lifecycleManager: LifecycleManager
    private let focusManager: FocusManager
    private let animationScheduler = AnimationScheduler()
    /// The quits asked for: see ``quitsRequested``.
    private let quits: QuitCount
    /// The instant of the last frame: the app's event clock
    /// (`TUIContext.eventClock`), which reads it as the time an event arrives.
    /// See the type's discussion.
    private let eventClock = EventClock()
    /// The wall clock at the last frame: an update between frames reads a
    /// timeline's schedule at it, as a script's time is the script's.
    private var lastFrameDate = FrameClock.nowDate

    /// Whether every frame, and every update between frames, starts from an
    /// EMPTY render cache — every memo
    /// missing, every kept size and buffer gone. `@State` survives, as it does
    /// across frames in the app; only what the cache keeps does not. The
    /// oracle a session holds a normal instance against: a cache is right
    /// exactly when a frame drawn through it is the frame drawn without it.
    package var clearsRenderCacheEachFrame = false

    /// Assembles `app` over an in-memory terminal of `width` × `height` cells.
    ///
    /// - Parameter undoManager: The app's undo manager, handed to everything
    ///   that uses it as `AppRunner` hands the one it makes for every app
    ///   (`makeUndoManager()`): `\.undoManager`, the input chain's undo and
    ///   redo keys, and the status bar's undo and redo items. A `TestApp`
    ///   gives one, as a running app has one; `nil`, the default, gives the
    ///   app none, for a session (Stress) that measures what an app draws.
    /// - Parameter host: The terminal the app draws for. A terminal TUI has
    ///   measured nothing of unless the caller names the process's: a test's
    ///   frames do not depend on the terminal its process was started in
    ///   (``HeadlessHost``). Stress names the process's, whose emission per
    ///   host it measures on purpose.
    package init<A: App>(
        _ app: A, width: Int, height: Int, undoManager: UndoManager? = nil, host: HeadlessHost = .unmeasured
    ) {
        let terminal = InMemoryTerminal(width: width, height: height)
        let quits = QuitCount()
        self.quits = quits
        // The context's render state, which its cache's link asks for frames
        // and its loop draws the pending transaction of: the app's own, as
        // `AppRunner`'s is, so two instances in one process — the warm and the
        // cold app a session compares, two tests at once — never take each
        // other's.
        let tuiContext = TUIContext()
        // Nothing learned from the clock, so a test counts the same on every
        // machine: see `RenderCache.learnsFromTiming`. Stress, which measures
        // what an app does, turns it back on.
        tuiContext.renderCache.learnsFromTiming = false
        let statusBar = StatusBarState(appState: tuiContext.appState)
        let focusManager = FocusManager()
        // A fixed count of rows a pass for a lazy stack's focus search, for
        // the same reason: see `FocusManager.lazySearchSlice`.
        focusManager.lazySearchSlice = .rows(Self.lazySearchRows)
        let paletteManager = ThemeManager(items: PaletteRegistry.all, renderTrigger: {})
        let appearanceManager = ThemeManager(items: AppearanceRegistry.all, renderTrigger: {})
        self.terminal = terminal
        self.tuiContext = tuiContext
        if let undoManager {
            tuiContext.undoManager = undoManager
            statusBar.undoManager = undoManager
            statusBar.undoKeys = tuiContext.undoKeys
        }
        self.undoEvents = undoManager.map { HeadlessUndoEvents($0) }
        self.lifecycleManager = tuiContext.lifecycle
        self.focusManager = focusManager
        let renderer = RenderLoop(
            app: app, terminal: terminal, statusBar: statusBar,
            focusManager: focusManager, paletteManager: paletteManager,
            appearanceManager: appearanceManager, tuiContext: tuiContext, isTmux: false, program: host.program,
            probeClientCapabilities: host.clientCapabilities)
        renderer.draw(for: host)
        // The app's event clock is the caller's: the instant of the last
        // frame. One clock, set once, for everything that times an event — a
        // hover, a click, the wheel's edge grace, a link's key-repeat window,
        // the scroll phase (`TUIContext.eventClock`).
        let eventClock = self.eventClock
        tuiContext.eventClock = { eventClock.nanos }
        if let writer = host.clipboardWriter(requestFrame: { [appState = tuiContext.appState] in
            appState.setNeedsRender()
        }) {
            tuiContext.clipboardWriter = writer
        }
        let quitPrompt = QuitPrompt(requestFrame: { [appState = tuiContext.appState] in appState.setNeedsRender() })
        renderer.scenes.quitPrompt = quitPrompt
        let shortcutOverlay = KeyboardShortcutOverlay(
            requestFrame: { [appState = tuiContext.appState] in appState.setNeedsRender() })
        renderer.scenes.shortcutOverlay = shortcutOverlay
        self.renderer = renderer
        self.inputHandler = InputHandler(
            statusBar: statusBar, keyEventDispatcher: tuiContext.keyEventDispatcher,
            focusManager: focusManager, paletteManager: paletteManager,
            appearanceManager: appearanceManager, keyboardShortcuts: tuiContext.keyboardShortcuts,
            dragAndDropSession: tuiContext.dragAndDropSession,
            tooltipState: tuiContext.tooltipState, unhandledKeyBell: tuiContext.terminalBell,
            shortcutOverlay: shortcutOverlay, settingsPanel: renderer.scenes.settingsPanel,
            // A script has no process to quit or suspend: a quit is counted.
            onQuit: { quits.count += 1 }, onSuspend: {}, undoManager: undoManager, undoKeys: tuiContext.undoKeys,
            screenSelection: tuiContext.screenSelection,
            // The user's quit key, ⌃\ as a terminal's driver has it by
            // default, reaches the chain as a running app's does once its
            // first frame is up (`Terminal.maskQuitKey(for:)`): it asks first,
            // and where nothing is left to ask it quits, by the signal a
            // running app sends itself, counted here. Without one, ⌃\ did
            // nothing at all.
            quitKey: { 0x1C }, onQuitKey: { quits.count += 1 },
            quitPrompt: quitPrompt,
            onRedraw: { [appState = tuiContext.appState] in appState.setNeedsScreenRepaint() })
        // The last window closing asks the app to quit: counted, as the quit
        // key's quit is, rather than asked of the process's `AppState`.
        renderer.scenes.requestExit = { quits.count += 1 }
        // As `AppRunner` wires it, so a click on a status-bar item that only
        // names a key goes through the same chain the key does.
        let inputHandler = self.inputHandler
        tuiContext.synthesizeKeyEvent = { _ = inputHandler.handle($0) }
        renderer.postedDesktopNotification = { [weak self] in self?.desktopNotificationsPosted.append($0) }
        // Counted where `AppRunner.wireFocusRepaints` asks the loop for them.
        focusManager.onFocusChange = { [weak self] in self?.framesAsked += 1 }
        focusManager.focusedValues.requestFrame = { [weak self] in self?.framesAsked += 1 }
        // An update between frames is a frame's pass with nothing written, at
        // the caller's time as an event is: the last frame's instant.
        renderer.drawsUpdates { [weak self] in
            guard let self else { return }
            atDrawnColorDepth {
                if clearsRenderCacheEachFrame { tuiContext.renderCache.clearAll() }
                animationScheduler.beginFrame()
                self.renderer.render(
                    pulsePhase: 0, cursorTimer: nil, animationScheduler: animationScheduler,
                    frameNowNanos: Int64(bitPattern: eventClock.nanos), frameDate: lastFrameDate,
                    writesFrame: false)
                animationScheduler.endFrame()
            }
        }
    }

    // Hunt TOOLS-3.
    /// The colour depth every pass of this app is walked at — each frame, each
    /// update between frames, and each event, whose handler may store a row
    /// in the render cache — unless the caller's task pins another
    /// (`ColorDepth.withCurrent`), or `nil` for the process's: a `TestApp`'s
    /// 24-bit colour.
    ///
    /// All of them, not the frames alone. An update walked inside an event,
    /// at the process's depth (none, under the `NO_COLOR` a piped `swift test`
    /// sets), found the render cache spelled at 24 bits and emptied it, and
    /// the frame after it emptied it again: every memo and kept row rebuilt
    /// twice for a press, so a test counting bodies counted differently down a
    /// pipe than in a terminal. `nil` for Stress, whose session
    /// pins its own depth around everything it does.
    package var drawnColorDepth: ColorDepth?

    /// `body`, at ``drawnColorDepth`` where one is set and the caller's task
    /// pins none.
    private func atDrawnColorDepth<T>(_ body: () -> T) -> T {
        guard let depth = drawnColorDepth, ColorDepth.taskPin == nil else { return body() }
        return ColorDepth.withCurrent(depth, operation: body)
    }

    /// How many frames have been drawn.
    package private(set) var framesDrawn = 0

    /// The answers the last frame was drawn under, `nil` before the first:
    /// see ``answersMovedSinceLastFrame``.
    private var lastFrameAnswers: RenderCache.RenderedUnder?

    /// The instant the last frame was drawn at; zero before the first.
    package private(set) var lastFrameNanos: Int64 = 0

    /// The progress the views of the last frame written stated
    /// (`.terminalProgress(_:)`): what the frame sends a terminal that takes a
    /// progress bar, whether or not this one is taken to (`sendsProgressReports`).
    /// `nil` where no view states one.
    package private(set) var terminalProgress: TerminalProgress?

    /// What the last frame asked the terminal to report about the mouse, as
    /// `AppRunner.renderFrame` sets the terminal's mode from it: the scene's
    /// base, or a view's override, with the views' requests on top. The
    /// events a test sends are filtered against it, as a terminal would never
    /// have sent the rest.
    package private(set) var mouseReporting: MouseSupport = .standard

    /// The shape the views under the pointer give it where it last rested, or
    /// `nil` for the terminal's own: what `AppRunner.showPointerShape()` has a
    /// terminal that takes shapes show, after each batch of input and each
    /// frame. Read where the pointer rests now, as that does.
    ///
    /// `nil` too wherever the terminal is not taken to take shapes
    /// (``takesPointerShapes(_:)``): no view files one then, as in a run.
    package var pointerShape: PointerShape? {
        tuiContext.mouseEventDispatcher.pointerShapeUnderPointer()
    }

    /// Takes the terminal to set the pointer's shape when asked, or not, as a
    /// run decides at launch for the terminal it identified: `pointerStyle(_:)`
    /// and TUI's own controls file their shapes from the next frame, and ask
    /// for motion reporting while they are on screen.
    package func takesPointerShapes(_ takes: Bool) {
        let features = tuiContext.terminalFeatures
        guard features.pointerShapes != takes else { return }
        tuiContext.terminalFeatures = features.withPointerShapes(takes, controlPointerShapes: takes)
        // A kept body filed its shapes, or none, under the old answer.
        tuiContext.renderCache.clearAll()
        tuiContext.appState.setNeedsRender()
    }

    /// Every message the frames have posted as a desktop notification, oldest
    /// first, whichever route each took: through the terminal (`OSC 9`), or
    /// handed to this machine's own notifications, which here post nothing
    /// (`InMemorySystemNotifier`).
    package private(set) var desktopNotificationsPosted: [String] = []

    /// The terminal's size, in cells.
    package var size: (width: Int, height: Int) { terminal.size }

    /// Changes every frame's root environment, after the render loop has built
    /// it: what a test wants of a running app that the app itself does not say,
    /// such as which store its `@AppStorage` reads.
    package func configureEnvironment(_ configure: @escaping (inout EnvironmentValues) -> Void) {
        renderer.configureEnvironment = configure
    }

    /// States, before the first frame, the language a root `\.locale` of
    /// `locale` names, as each frame notes the one its root environment states
    /// (`RenderLoop.applySceneConfiguration`): for a caller that sets the
    /// locale in ``configureEnvironment(_:)``.
    ///
    /// Not for the frames' sake, which note it anyway, but for the memos'. A
    /// root language the first frame finds changed asks for a second frame
    /// drawn with an empty render cache, rightly in a running app, whose body
    /// was evaluated before the scene said its language; here the root's
    /// language is known before any body runs, and a frame that threw away
    /// every memo the first one stored made every test that counts bodies or
    /// composed rows across frames count them again
    /// (`AppState.seedRootLanguage(_:locale:)`).
    ///
    /// Does nothing once a frame is drawn, which has noted the root's own.
    package func seedRootLocale(_ locale: Locale) {
        guard framesDrawn == 0 else { return }
        var environment = EnvironmentValues()
        environment.locale = locale
        tuiContext.appState.seedRootLanguage(environment.stringLanguage, locale: locale)
    }

    /// The queue of toasts the app's scenes draw, which its views post to
    /// through `\.notificationService`: the process's
    /// (`NotificationService.current`), as a running app's is, until
    /// ``useOwnNotificationQueue()``. Settable for the framework's own tests,
    /// which hand an app the queue they post to.
    package var notificationService: NotificationService {
        get { renderer.notificationService ?? NotificationService.current }
        set { renderer.notificationService = newValue }
    }

    /// Gives the app a queue of toasts of its own, in place of the process's:
    /// what a `TestApp` draws.
    ///
    /// Its own, so that two apps in one process, two tests running at once,
    /// never draw each other's toasts. And on this app's clock, the instant of
    /// its last frame, so that a post is stamped on the clock its toast is
    /// faded by: on the machine's, a toast posted in a test was a blank box
    /// until the test's clock caught up with the machine's, and stayed one
    /// past its time until the machine's caught up with its end.
    package func useOwnNotificationQueue() {
        let clock = eventClock
        renderer.notificationService = NotificationService(nowNanos: { clock.nanos })
    }

    /// What tracks the app's views and owns the tasks their `.task`s started.
    package var lifecycle: LifecycleManager { lifecycleManager }

    /// How many rows a lazy stack's search for the row a focus value binds
    /// looks at a pass here: a fixed count, where an app gives it a few
    /// milliseconds (`FocusManager.lazySearchSlice`), so a test reads the find
    /// on the same frame on every machine.
    package static let lazySearchRows = 256

    /// How much of each pass a lazy stack's focus search takes: see
    /// ``lazySearchRows``. Stress's timed sessions set an app's.
    package var lazySearchSlice: LazySearchSlice {
        get { focusManager.lazySearchSlice }
        set { focusManager.lazySearchSlice = newValue }
    }

    /// How many rows the focus ring's walks have drawn to look at, ever
    /// (``FocusManager/focusWalkRows``).
    package var focusWalkRows: Int { focusManager.focusWalkRows }

    /// The app's render state: what its work is told apart by
    /// (`AmbientApp`), as a language it chose is
    /// (`LocalizationService.languageChoices(madeIn:)`).
    package var renderState: any AppRenderState { tuiContext.appState }

    /// How many entries each of the app's caches and tables holds — the render
    /// cache's, the state storage's, the lifecycle manager's — for a census of
    /// their growth over a long run (`Stress --session … --cache-sizes N`).
    package var cacheEntryCounts: [(name: String, count: Int)] {
        var counts = renderCache.entryCounts
        counts += tuiContext.stateStorage.entryCounts
        counts += lifecycleManager.entryCounts
        return counts
    }

    /// How many frames the focus system has asked for, where the app's run
    /// loop is asked (`AppRunner.wireFocusRepaints`): a move of the focus to
    /// show, a `@FocusedValue` reader to catch up. A harness renders whenever
    /// it is told to, so a frame asked for shows only here — and a count that
    /// goes on rising over frames that change nothing is an app that never
    /// idles.
    package private(set) var framesAsked = 0

    /// How many times the app quit — the quit key, the menu bar's Quit, the
    /// last window closing, a top-level `dismiss` or the app's own
    /// `requestExit()` — where a running app's loop would have ended. A script
    /// has no process to end, so it carries on.
    package var quitsRequested: Int {
        noteExitRequest()
        return quits.count
    }

    /// Renders one frame at `nanos` on the monotonic clock's scale, and at
    /// `date` on the wall clock — the date a `TimelineView` resolves its
    /// schedule against. The wall clock now unless given, since a script that
    /// holds no timeline has no use for one of its own.
    ///
    /// Events sent after it arrive at `nanos`, and so does a hover the frame
    /// itself moves onto a resting pointer.
    package func frame(atNanos nanos: Int64, date: Date = FrameClock.nowDate) {
        framesDrawn += 1
        lastFrameNanos = nanos
        // This app's work, as `AppRunner.run()` binds its whole run: a change
        // made with no view in hand asks this app for its frame.
        AmbientApp.$renderState.withValue(tuiContext.appState) {
            atDrawnColorDepth {
                lastFrameAnswers = .now
                drawFrame(atNanos: nanos, date: date)
            }
        }
    }

    private func drawFrame(atNanos nanos: Int64, date: Date) {
        eventClock.nanos = UInt64(bitPattern: nanos)
        lastFrameDate = date
        if clearsRenderCacheEachFrame { tuiContext.renderCache.clearAll() }
        animationScheduler.beginFrame()
        renderer.render(
            pulsePhase: 0, cursorTimer: nil, animationScheduler: animationScheduler, frameNowNanos: nanos,
            frameDate: date, writesFrame: true)
        animationScheduler.endFrame()
        // Read after the walk, as the frame read it to send: an update between
        // frames writes nothing, so sends nothing either.
        terminalProgress = renderer.terminalProgress
        // As `AppRunner.renderFrame` ends a frame: the events until the next one
        // are filtered against the support the frame asked for, the scene's
        // base with what its views requested (an `.onHover` asks for motion),
        // and the reshape after the next walk reads it as the mode the pointer
        // last reported under. Not set, the dispatcher kept the base the walk
        // sets mid-frame, so a pointer's move in an app that declares no
        // `.mouseSupport` was dropped here, though the app hears it.
        mouseReporting = renderer.effectiveMouseSupport()
        tuiContext.mouseEventDispatcher.setActiveSupport(mouseReporting, isFrameFinal: true)
        // As `AppRunner` presses them, once the frame is drawn: a menu bar's
        // item's key, or its Quit. The next frame shows what they did, asked
        // for here as the run loop asks for it: a key that moves a handler's
        // own property — a scroll, a caret, a list's cursor — asks for none
        // of itself, so a `TestApp` stopped drawing and showed the frame from
        // before the key acted.
        let owedKeys = tuiContext.keysAfterFrame.take()
        for owed in owedKeys { inputHandler.perform(owed) }
        if !owedKeys.isEmpty { tuiContext.appState.setNeedsRender() }
        // What the frame registered — an effect's step, a key pressed after
        // it — is a step of its own, as a running app's run loop makes it.
        endUndoEvent()
        noteExitRequest()
    }

    /// Counts the exit the app's render state was asked for, if it was, as a
    /// quit: what ends a running app's loop (`AppState.consumeShouldExit()`)
    /// — a top-level `dismiss` that no window's replaces, or an app's own
    /// `requestExit()`. Read after each event and each frame, as the loop
    /// reads it, and by ``quitsRequested``, for a request made between them.
    private func noteExitRequest() {
        renderer.scenes.quitIfNoWindowIsOpen()
        if tuiContext.appState.consumeShouldExit() { quits.count += 1 }
    }

    /// The census of observation registrations the app's render cache arms,
    /// when one is installed (`Stress --census` installs one the same way).
    package var observationCensus: ObservationCensus? {
        get { tuiContext.renderCache.observationCensus }
        set { tuiContext.renderCache.observationCensus = newValue }
    }

    /// Whether anything has asked this app for a frame since the last time
    /// this was asked: what the run loop reads, and clears, before it decides
    /// to draw (`AppRunner.foldPendingWork`). A frame drawn here is drawn
    /// whether or not one was asked for, so a test that asks whether a change
    /// would have been drawn asks this.
    ///
    /// A frame is owed too when the answers a frame bakes in — the colour
    /// depth, whether the terminal draws pictures or links — are not the ones
    /// the last frame was drawn under (``answersMovedSinceLastFrame``): a
    /// test's pin, `KittyGraphics.withSupport(true) { … }`, asks the app for
    /// nothing, yet the screen it reads is only right drawn again.
    package func takeFrameRequest() -> Bool {
        let requested = tuiContext.appState.needsRender
        tuiContext.appState.didRender()
        return requested || answersMovedSinceLastFrame
    }

    /// Whether the answers in force here, at ``drawnColorDepth`` and under the
    /// caller's pins, differ from the ones the last frame was drawn under.
    /// `false` before the first frame.
    ///
    /// The whole set the render cache clears on (`RenderCache.RenderedUnder`),
    /// rather than one answer per pin, so a pin added to it some day is owed a
    /// frame here too.
    package var answersMovedSinceLastFrame: Bool {
        guard let lastFrameAnswers else { return false }
        return atDrawnColorDepth { RenderCache.RenderedUnder.now } != lastFrameAnswers
    }

    /// Delivers a key through the five-layer chain, as a keypress is — noted
    /// first as the keyboard's, as the app's event funnel notes it.
    /// - Returns: Whether some layer consumed it.
    @discardableResult
    package func send(_ event: KeyEvent) -> Bool {
        atDrawnColorDepth { deliver(event) }
    }

    private func deliver(_ event: KeyEvent) -> Bool {
        drawOwedPointerFrame()
        defer { endUndoEvent() }
        focusManager.noteInputSource(.keyboard)
        tuiContext.mouseEventDispatcher.noteInput()
        // What it shows of the terminal, as the event funnel learns it; the
        // next frame a script draws shows it.
        let learnt = tuiContext.observeTerminalInput(event)
        // A key sends the pointer's tooltip away, as the event funnel sends
        // it (`InputHandler.silencePointerTooltip(for:)`): without it, a test
        // that hovered then typed still read the help.
        let silencedTooltip = inputHandler.silencePointerTooltip(for: event)
        // Each asks for the frame that shows it, whether or not anything
        // takes the key, as the event funnel asks.
        if silencedTooltip || learnt { tuiContext.appState.setNeedsRender() }
        let taken = AmbientApp.$renderState.withValue(tuiContext.appState) { inputHandler.handle(event) }
        noteExitRequest()
        return taken
    }

    /// Delivers a mouse event to the handlers the last frame registered, as
    /// the app's event funnel delivers one: noted as the pointer's, which is
    /// what a menu it opens asks (the pointer highlights nothing, the keyboard
    /// the first item), and in the screen's coordinates — where a script aims,
    /// at what it sees — which are the frame's, chrome and all.
    /// - Returns: Whether a handler consumed it.
    @discardableResult
    package func send(_ event: MouseEvent) -> Bool {
        atDrawnColorDepth { deliver(event) }
    }

    private func deliver(_ event: MouseEvent) -> Bool {
        drawOwedPointerFrame()
        defer { endUndoEvent() }
        focusManager.noteInputSource(.pointer)
        let taken = AmbientApp.$renderState.withValue(tuiContext.appState) {
            tuiContext.mouseEventDispatcher.dispatch(event, noting: focusManager)
        }
        noteExitRequest()
        return taken
    }

    /// Draws the frame the last one owes, where its hit regions changed what
    /// it shows under the resting pointer after it drew — a menu's highlight
    /// moved to the row a reshape put under it — at the last frame's instant,
    /// as the run loop draws it before it reads the next input
    /// (`AppRunner.frameDrawn(renderer:hold:)`). Handled first, a key acted on a
    /// highlight the screen had not drawn.
    private func drawOwedPointerFrame() {
        guard renderer.takeOwedPointerFrame() else { return }
        frame(atNanos: lastFrameNanos, date: lastFrameDate)
    }

    /// Ends the undo manager's group for the event just handled, as a running
    /// app's run loop ends it at the end of its pass (``HeadlessUndoEvents``).
    private func endUndoEvent() {
        undoEvents?.endEvent()
    }

    /// What the terminal reports about the keyboard: a legacy encoding unless
    /// a script says the terminal took the kitty keyboard protocol's flags,
    /// as a run's negotiation sets them before the first frame.
    package var keyboardReporting: KeyboardReporting {
        get { tuiContext.keyboardReporting }
        set {
            tuiContext.keyboardReporting = newValue
            tuiContext.undoKeys.reporting = newValue
        }
    }

    /// What the terminal can do, feature by feature: every feature
    /// undetermined unless a script says what a run's launch would have
    /// settled, and what keys sent since have shown.
    package var terminalCapabilities: TerminalCapabilities {
        get { tuiContext.terminalCapabilities }
        set {
            guard newValue != tuiContext.terminalCapabilities else { return }
            tuiContext.terminalCapabilities = newValue
            // The views that read it draw it at the next frame.
            tuiContext.appState.setNeedsRender()
        }
    }

    /// Reports the modifier keys held on their own, as a terminal speaking the
    /// kitty keyboard protocol does (``ModifierKeyMonitor/record(_:)``).
    /// - Returns: Whether the screen needs a frame to show the change.
    @discardableResult
    package func send(_ modifiers: ModifierKeyState) -> Bool {
        // An input, as the event funnel notes it before the record: the
        // hovers a reshape left since the last one are forgotten
        // (`MouseEventDispatcher.noteInput()`).
        tuiContext.mouseEventDispatcher.noteInput()
        return tuiContext.modifierKeys.record(modifiers)
    }

    /// Reports the terminal's window gaining or losing the focus, as a focus
    /// report (mode 1004) does: losing it lets go of the pointer, as the app's
    /// event funnel does (``MouseEventDispatcher/pointerLeft()``), and the
    /// scene's phase moves as the run loop moves it
    /// (``TUIContext/movePhase(forTerminalFocus:)``), each asking for a frame
    /// when it changed something. Not what the run loop does beyond the phase
    /// on focus in: there is no focus breath to restart, nor a terminal to ask
    /// for its colours again.
    package func reportFocus(_ isFocused: Bool) {
        if !isFocused, tuiContext.mouseEventDispatcher.pointerLeft() { tuiContext.appState.setNeedsRender() }
        if tuiContext.movePhase(forTerminalFocus: isFocused) { tuiContext.appState.setNeedsRender() }
    }

    /// Changes the terminal's size, as `SIGWINCH` reports it: the next frame
    /// is laid out at the new size and rewrites every line.
    package func resize(width: Int, height: Int) {
        terminal.size = (width, height)
        renderer.invalidateDiffCache()
    }

    /// The focused control's id, `nil` when nothing holds the focus.
    package var focusedID: String? { focusManager.currentFocusedID }

    /// TUI's own settings for this app, level by level, as its View menu and
    /// settings panel change them.
    package var viewPreferenceOverrides: ViewPreferenceOverrides { renderer.viewPreferenceOverrides }

    /// What the user's `TUI_*` variables state, which the app runner reads
    /// from its process and a test sets here; none unless set.
    package var statedByVariables: [ViewPreference: Bool] {
        get { renderer.statedByVariables }
        set { renderer.statedByVariables = newValue }
    }

    /// The host's own accessibility settings, which the app runner reads where
    /// the user is at the machine and a test sets here; none unless set.
    package var hostAccessibility: AccessibilityPreferences {
        get { renderer.hostAccessibility }
        set { renderer.hostAccessibility = newValue }
    }

    /// Keeps TUI's settings as a running app does: this program's in
    /// `programStore`, and the person's for all programs in `allProgramsFile`.
    /// Until then a test keeps none.
    package func keepSettings(programStore: (any StorageBackend)?, allProgramsFile: AllProgramsSettingsFile?) {
        renderer.viewPreferenceOverrides.adopt(programStore: programStore, allProgramsFile: allProgramsFile)
    }

    /// How the arrow keys move the focus, which `TUI_ARROW_FOCUS` sets in an
    /// app and a test sets here: as the user's, which the View menu's choice
    /// replaces, and in force at once, for keys sent before the next frame.
    package var arrowFocus: ArrowFocus {
        get { focusManager.arrowFocus }
        set {
            renderer.arrowFocusRequested = newValue
            focusManager.arrowFocus = newValue
        }
    }

    /// The regions the focus manager keeps for the geometric arrows: empty
    /// unless they are on.
    package var laidOutRegions: [HitTestRegion] { focusManager.laidOutRegions }

    /// The frame on screen — the bars and the content, row by row — as the
    /// diff writer last built it for the terminal.
    package var screen: [String] { renderer.diffWriter.shownLines }

    /// How many bytes every frame so far has written to the terminal.
    package var bytesWritten: Int { terminal.bytesWritten }

    // Rows in place on an unmeasured host: owner 2026-11-22, O-34 (b).
    /// Has the writer move rows with a scroll region, as it does on the hosts
    /// measured to do it right, unless `TUI_SCROLL_OUTPUT` asks otherwise.
    ///
    /// A headless app models no terminal, so its writer takes it for one TUI
    /// has not measured and writes rows in place. Stress's recorded counts and
    /// its benches measure the writer as it runs on Apple Terminal, iTerm2,
    /// Ghostty, Warp and tmux, and ask for this, so they stay comparable with
    /// what they recorded before unmeasured hosts wrote rows in place.
    package func movesRowsAsOnAMeasuredHost() {
        renderer.diffWriter.scrollOutput = ScrollOutput.configured ?? .exact
    }

    /// Whether the picture commands written are kept for ``graphicsWritten``.
    package var recordsGraphics: Bool {
        get { terminal.recordsGraphics }
        set { terminal.recordsGraphics = newValue }
    }

    /// The picture commands written since ``clearGraphicsWritten()``, each of a
    /// frame's writes that held any, whole.
    package var graphicsWritten: String { terminal.graphicsWritten }

    /// Forgets ``graphicsWritten``.
    package func clearGraphicsWritten() { terminal.graphicsWritten = "" }

    /// How many times a frame rang the terminal's bell (``TerminalBell``).
    package var bellsWritten: Int { terminal.bellsWritten }

    /// Where the frames so far left the terminal's cursor, in cells from the
    /// top-left, if they put it somewhere and wrote nothing after —
    /// where they parked it (`RenderLoop.parkCursor`) — or `nil`.
    package var cursor: CellPoint? { terminal.cursor }

    /// The app's render cache, for what its counters say about the frames: how
    /// many rows were served and how many drawn, what the memos hit.
    package var renderCache: RenderCache { tuiContext.renderCache }

    /// How the frames drawn so far settled: how many were walked again for
    /// what their effects wrote before they were written (`FrameSettling`).
    package var effectSettling: EffectStage.Settling { tuiContext.stateStorage.effectStage.settling }

    /// How many of the state storage's end-of-pass prunes ran, and how many
    /// walked its values rather than skipping (``PruneCounts``).
    package var statePruneCounts: PruneCounts { tuiContext.stateStorage.pruneCounts }

    /// The app's animation records, for what the frames keep of them: which
    /// a served subtree declared again, and which went.
    package var animations: AnimationStore { tuiContext.stateStorage.animations }

    /// The text of the latest copy the app made — a control's, a
    /// `.copyable`'s, a `\.copyToClipboard` call's — whatever became of it.
    package var lastCopiedText: String? { tuiContext.clipboardWriter.lastCopiedText }

    /// The picture in the latest copy the app made, as PNG, or `nil` where that
    /// copy had none.
    package var lastCopiedPicture: Data? { tuiContext.clipboardWriter.lastCopiedData(ofType: "image/png") }

    /// The app's runtime services — for a test that hands it a clipboard
    /// writer of its own, or reads its screen selection.
    var services: TUIContext { tuiContext }

    /// The app's windows: which are open, in what order.
    package var scenes: ScenePresenter { renderer.scenes }

    /// The title the frames have given the terminal's window, or `nil` while
    /// it shows its own (``TerminalHostState``).
    package var terminalWindowTitle: String? { renderer.hostState.writtenTitle }

    /// What the frames wrote to the terminal beyond its cells — each title
    /// change, with the save before the first, and each progress report — in
    /// order.
    var hostWrites: [String] { terminal.hostWrites }

    /// What handing the terminal back — a suspend, the exit — would write,
    /// written to it as the app's hand-back does.
    func handBackHostState() {
        terminal.write(renderer.handBackHostState())
    }

    /// What the app's run loop writes between frames at `nanos`, where the
    /// progress bar is due to be sent again — with no frame
    /// (`RenderLoop.keepHostStateAlive(atNanos:)`, as `AppRunner.betweenFrames`
    /// calls it).
    func keepHostStateAlive(atNanos nanos: Int64) {
        renderer.keepHostStateAlive(atNanos: nanos)
    }

    /// When the run loop would next send the progress bar again, with nothing
    /// else to wake it (``TerminalHostState/keepAliveDeadline``).
    var hostStateKeepAliveDeadline: Int64? { renderer.hostState.keepAliveDeadline }

    /// Whether the frames send the terminal the progress bar the views state,
    /// as the app runner sets it for a terminal that takes one
    /// (`RenderLoop.sendsProgressReports`): `false` until a test says so.
    var sendsProgressReports: Bool {
        get { renderer.sendsProgressReports }
        set { renderer.sendsProgressReports = newValue }
    }

    /// Whether the terminal's own cursor follows the focus, as
    /// `TUI_TEXT_CURSOR_FOLLOWS_FOCUS` asks the app runner (`RenderLoop.textCursorFollowsFocusRequested`):
    /// `nil` until a test says so.
    var textCursorFollowsFocus: TextCursorFollowsFocus? {
        get { renderer.textCursorFollowsFocusRequested }
        set { renderer.textCursorFollowsFocusRequested = newValue }
    }

    /// Whether the frames so far left the terminal's cursor shown.
    var cursorVisible: Bool { terminal.cursorVisible }

    /// How many views' parting pictures the app is holding — every view with a
    /// transition that is on screen, and every removal still playing. A removal
    /// that has played out is no longer counted.
    package var departureCount: Int { tuiContext.stateStorage.departures.count }

    /// The soonest instant after `nanos` that anything the last frame declared
    /// — a lattice or a one-shot wake — asks to be drawn at: what the app's run
    /// loop would sleep until. `nil` when nothing asked, and a real loop would
    /// idle. A harness renders whenever it is told to, so a wake nobody
    /// declared shows only here.
    package func nextWake(after nanos: Int64) -> Int64? {
        animationScheduler.nextFiring(after: nanos)
    }
}

/// What ``HeadlessApp`` asks of its render loop: everything but the type of the
/// app, so that the harness needs no type parameter of its own, and a thing
/// holding one need not say which app it is running.
@MainActor
private protocol HeadlessRendering: AnyObject {
    @discardableResult
    func render(
        pulsePhase: Double, cursorTimer: CursorTimer?, animationScheduler: AnimationScheduler?,
        frameNowNanos: Int64, frameDate: Date, writesFrame: Bool
    ) -> RenderActivity
    func effectiveMouseSupport() -> MouseSupport
    func invalidateDiffCache()
    func handBackHostState() -> String
    func keepHostStateAlive(atNanos now: Int64)
    func takeOwedPointerFrame() -> Bool
    var diffWriter: FrameDiffWriter { get }
    var scenes: ScenePresenter { get }
    var hostState: TerminalHostState { get }
    var sendsProgressReports: Bool { get set }
    var textCursorFollowsFocusRequested: TextCursorFollowsFocus? { get set }
    var arrowFocusRequested: ArrowFocus? { get set }
    var statedByVariables: [ViewPreference: Bool] { get set }
    var hostAccessibility: AccessibilityPreferences { get set }
    var viewPreferenceOverrides: ViewPreferenceOverrides { get }
    var configureEnvironment: ((inout EnvironmentValues) -> Void)? { get set }
    var notificationService: NotificationService? { get set }
    var postedDesktopNotification: ((String) -> Void)? { get set }
    var terminalProgress: TerminalProgress? { get }
}

extension RenderLoop: HeadlessRendering {}

/// The caller's clock, as the mouse dispatcher reads it: a box, so the
/// dispatcher's closure holds the clock rather than the app that owns the
/// dispatcher.
///
/// `Sendable`, an atomic rather than a plain `var`, so that a reader on
/// another thread can hold it too. Set only on the main actor, by a frame.
private final class EventClock: Sendable {
    private let value = Atomic<UInt64>(0)

    /// The last frame's instant; zero before the first frame.
    var nanos: UInt64 {
        get { value.load(ordering: .relaxed) }
        set { value.store(newValue, ordering: .relaxed) }
    }
}

// MARK: - In-Memory Terminal

/// A ``TerminalProtocol`` that writes nowhere and counts what it was asked to
/// write: the terminal a ``HeadlessApp`` draws on. It keeps the ledger of
/// what the frames set on it beyond its cells (``HostStateKeeping``), as a
/// real one does, with no signal to owe it to.
@MainActor
final class InMemoryTerminal: HostStateKeeping {
    var size: (width: Int, height: Int)
    private(set) var bytesWritten = 0
    /// Whether ``graphicsWritten`` is kept: off unless a test asks, as a session
    /// run here can be long.
    var recordsGraphics = false
    var graphicsWritten = ""
    /// How many lone `BEL`s were written: the terminal's bell, which a frame
    /// writes as a write of its own (``TerminalBell/takePending()``).
    private(set) var bellsWritten = 0
    /// Where the cursor was last put, in cells from the top-left, or `nil`
    /// once something has been drawn after it, which moved it on.
    private(set) var cursor: CellPoint?
    /// Whether the cursor was last shown rather than hidden: hidden, as the
    /// app runner leaves it for the whole run, until something shows it.
    private(set) var cursorVisible = false
    /// The writes that set or restored the window title, or reported progress
    /// (``TerminalHostState``).
    private(set) var hostWrites: [String] = []
    /// What the frames have set on this terminal beyond its cells.
    var hostState = TerminalHostState()

    // The tool: `Tools/Profiling/scroll_verify.py`.
    /// `TUI_HEADLESS_STREAM`: every byte this terminal is sent, to a file, so
    /// a tool can play a session's output through a real terminal or a model of
    /// one.
    private let stream: FileHandle?

    init(width: Int, height: Int) {
        size = (width, height)
        if let path = ProcessInfo.processInfo.environment["TUI_HEADLESS_STREAM"], !path.isEmpty {
            _ = FileManager.default.createFile(atPath: path, contents: nil)
            stream = FileHandle(forWritingAtPath: path)
        } else {
            stream = nil
        }
    }

    func getSize() -> (width: Int, height: Int) { size }
    func write(_ string: String) {
        bytesWritten &+= string.utf8.count
        stream?.write(Data(string.utf8))
        if recordsGraphics, string.contains("\u{1B}_G") { graphicsWritten += string }
        if string == "\u{07}" { bellsWritten += 1 }
        if string.hasPrefix(TerminalHostState.saveTitle) || string.hasPrefix(TerminalHostState.restoreTitle)
            || string.hasPrefix("\u{1B}]2;") || string.hasPrefix("\u{1B}]9;")
        {
            hostWrites.append(string)
        }
        if cursor != nil, !string.strippedIsEmpty { cursor = nil }
    }
    func readKeyEvent() -> KeyEvent? { nil }
    func enableRawMode() {}
    func disableRawMode() {}
    func beginFrame() {}
    func endFrame() {}
    // Counted as what a real terminal is sent for it, so the byte total is
    // the emission volume: a frame that repositions more writes more.
    func moveCursor(toRow row: Int, column: Int) {
        write(ANSIRenderer.moveCursor(toRow: row, column: column))
        cursor = CellPoint(x: column - 1, y: row - 1)
    }
    // Written, and counted, as a real terminal is sent them; only the proof of
    // concept that shows the cursor on the focus calls these here.
    func hideCursor() {
        write(ANSIRenderer.hideCursor)
        cursorVisible = false
    }
    func showCursor() {
        write(ANSIRenderer.showCursor)
        cursorVisible = true
    }
    func enterAlternateScreen() {}
    func exitAlternateScreen() {}
}

/// A ``HeadlessApp``'s quits, counted where the app's would end its loop.
private final class QuitCount {
    var count = 0
}
