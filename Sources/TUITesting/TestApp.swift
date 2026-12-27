//  🖥️ TUI — A Terminal UI framework for Swift
//  TestApp.swift
//
//  An app or a view held live for a test: real frames, real input, and a clock
//  that moves only when told to.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUIApp
import TUICore
import TUIFoundation

/// An app or a view running in a test, with no terminal.
///
/// Make one, act on it, and read its ``screen``:
///
/// ```swift
/// import Testing
/// import TUITesting
///
/// @MainActor
/// @Test func counts() {
///     let app = TestApp(width: 40, height: 10) { Counter() }
///     app.press(.space)
///     #expect(app.screen.contains("Count: 1"))
/// }
/// ```
///
/// It runs what a running app runs: the same render loop, focus system and
/// input chain. `@State` lasts from frame to frame, `.onAppear` and `.task`
/// run, a key goes to the control with the focus, and a click goes to what the
/// last frame drew at that cell. Only the terminal is missing.
///
/// Each action draws the frames it causes before it returns, so what you read
/// afterwards is up to date. The first frame is drawn the first time you look
/// or act, and the clock stands still until you call ``advance(by:)``, or
/// wait with ``wait(for:timeout:)``, which moves it on as a running app's
/// would.
///
/// What it draws does not depend on how fast the machine is. A running app
/// times its views and keeps more of those it finds slow, so how often a body
/// runs there varies with the machine and its load. A `TestApp` times nothing,
/// so a test that counts body evaluations or draws gets the same count on a
/// laptop as on a busy CI runner.
///
/// Nor does it depend on where the tests run. A running app draws in the
/// colours its environment says the terminal has: none under `NO_COLOR`, which
/// `swift test` sets whenever its output is not a terminal, and what `TERM`
/// and `COLORTERM` say elsewhere. A `TestApp` draws in 24-bit colour, so
/// ``TestScreen/styledLines`` are the same in a terminal, down a pipe and on CI.
/// To see it in fewer colours, pin them around the test:
///
/// ```swift
/// ColorDepth.withCurrent(.noColor) {
///     let app = TestApp { Counter() }
///     // app.screen.styledLines keep bold and underline, and no colours.
/// }
/// ```
///
/// An app that sets ``ColorDepth/current`` itself, from a `--color` flag say,
/// is drawn in 24-bit colour here too, so pin the depth to test what it sets.
/// ``ColorDepth/cap`` still applies, as it does in a running app.
///
/// Nor does it draw for the terminal the tests were started in. A running app
/// makes up for its terminal's ways, which `TERM_PROGRAM` names and tmux
/// changes: a toggle is `⬛︎` in iTerm2 and `■` where the terminal is unknown,
/// a skin tone is left out where the terminal draws it apart, and a copy goes
/// by the route the session allows. A `TestApp` draws for a terminal TUI knows
/// nothing of, outside tmux, with the person at the machine: the toggle is
/// `■`, every emoji is as written, every underline style is spelled out, and a
/// copy reaches ``clipboard``, in iTerm2, inside tmux, over ssh and on CI
/// alike. Only `TUI_PLAIN_TEXT`, which a person sets for a terminal that shows
/// nothing but ASCII, is read from the environment, so a test run under it
/// draws what an app run under it would; a locale's character set is not.
@MainActor
public final class TestApp {
    /// The engine: the render loop and input chain over an in-memory terminal.
    /// `package`, for what the framework's own tests read of an app's insides.
    package let headless: HeadlessApp

    /// The frame at which ``screen`` was last read, and what it read.
    private var screenCache: (frame: Int, screen: TestScreen)?

    /// The wall clock when the clock read zero. See ``date``.
    private var startDate = Date()

    /// Runs `content` as the whole of a window, from the top-left corner.
    ///
    /// A `WindowGroup` centres what is smaller than the window. Here a view
    /// starts at row 0, column 0, so the rows you read do not move when the
    /// view changes size. A view that fills the space it is offered fills the
    /// window either way. To test the centring too, test your ``App``.
    ///
    /// `content` is called for every frame, as an app's `body` is, and a view's
    /// `@State` lasts across those calls. Change what a view shows the way your
    /// app does, with `@State` or an `@Observable` model: as in a running app, a
    /// plain variable that changes can go unnoticed by a part of the screen TUI
    /// has kept from an earlier frame.
    ///
    /// An `@AppStorage` that names no store reads and writes a store of this
    /// instance's, in memory, so a test leaves nothing behind in your real
    /// preferences. `.defaultAppStorage(_:)` in `content` overrides it. TUI's
    /// own settings, as the View menu and the settings panel save them, are
    /// kept there too, and the person's settings for all programs are never
    /// read.
    ///
    /// The toasts its views post through `@Environment(\.notificationService)`
    /// go to a queue of this instance's, on its clock: one fades in from the
    /// instant it is posted, and has gone once ``advance(by:)`` has passed its
    /// fades and its duration. ``wait(for:timeout:)`` finds one too, as the
    /// clock moves on while it waits. A toast is 40 cells wide, so look for a
    /// part of a long message that fits on one of its lines. A post through
    /// `NotificationService.current` goes to the process's queue, which no
    /// `TestApp` draws.
    ///
    /// It speaks English, whatever the machine's language, unless `locale`
    /// names another: see ``init(_:width:height:locale:)``.
    ///
    /// - Parameters:
    ///   - width: The terminal's width, in cells.
    ///   - height: The terminal's height, in rows.
    ///   - locale: The locale the app runs in: the language of its words, TUI's
    ///     and its own, and how it writes numbers and dates.
    ///   - content: The view to run.
    public init<Content: View>(
        width: Int = 80, height: Int = 24, locale: Locale = Locale(identifier: "en"),
        @ViewBuilder content: @escaping () -> Content
    ) {
        undoManager = UndoManager()
        headless = HeadlessApp(
            TestViewHost(content: content), width: width, height: height, undoManager: undoManager, host: .unmeasured)
        isolate(locale: locale)
        headless.useOwnNotificationQueue()
        headless.drawnColorDepth = Self.drawnColorDepth
    }

    /// Runs a whole app, its scenes and its window's bars included, laid out as
    /// it is in a terminal.
    ///
    /// An `@AppStorage` that names no store reads and writes a store of this
    /// instance's, in memory, unless the app's scene or views set their own.
    /// Its toasts are this instance's too, on its clock, as for a view.
    ///
    /// It speaks English, whatever the machine's language: a running app's
    /// words are in the language its user's environment asks for (`LANG` and
    /// its kin, or the system's preferred languages), so an alert's Cancel is
    /// Abbrechen on a German machine, and a test that read "Cancel" would pass
    /// on one machine and fail on the next. Name another `locale` to test it:
    /// the words, TUI's and the app's own, are read in its language, and
    /// numbers and dates are written as it writes them, as under a scene's
    /// `.environment(\.locale, …)`. A scene or view that sets its own locale
    /// still does. A language the app chooses with
    /// `LocalizationService.setLanguage(_:)` in its own work — a button's
    /// action, a task one of its views started — takes over, as it does in a
    /// running app; one chosen anywhere else, another test's, does not. A
    /// choice is kept in memory: nothing is written to the configuration
    /// folder of the process running the tests while a `TestApp` lives.
    ///
    /// - Parameters:
    ///   - app: The app to run. It is never launched, so no `main` runs.
    ///   - width: The terminal's width, in cells.
    ///   - height: The terminal's height, in rows.
    ///   - locale: The locale the app runs in: English unless named.
    public init<A: App>(_ app: A, width: Int = 80, height: Int = 24, locale: Locale = Locale(identifier: "en")) {
        undoManager = UndoManager()
        headless = HeadlessApp(app, width: width, height: height, undoManager: undoManager, host: .unmeasured)
        isolate(locale: locale)
        headless.useOwnNotificationQueue()
        headless.drawnColorDepth = Self.drawnColorDepth
    }

    /// Keeps the app's settings and language from the machine's: its
    /// `@AppStorage` and TUI's settings in a store of its own, its locale
    /// `locale` until a language is chosen, and a chosen language in memory.
    private func isolate(locale: Locale) {
        let store = TestAppStorage()
        let localization = LocalizationService.shared
        localization.keepChoicesInMemory()
        // A language this app chooses in its work (its picker's action, a
        // task it started) is its language from then on, as it is in a
        // running app; one another test chooses, in another app or none, is
        // not, so it never moves this app's screen mid-test.
        let app = headless.renderState
        let choicesBefore = localization.languageChoices(madeIn: app)
        headless.configureEnvironment { environment in
            environment.defaultAppStorage = DefaultAppStorage(store)
            if localization.languageChoices(madeIn: app) == choicesBefore { environment.locale = locale }
        }
        // And its language as the app's root language now, before the first
        // frame: the first frame would note it as changed from the process's
        // and empty the render cache on the second, so every memo the first
        // stored was built again.
        headless.seedRootLocale(locale)
        // TUI's own settings for the program too, as a running app keeps them
        // beside its `@AppStorage`; none for all programs.
        headless.keepSettings(programStore: store, allProgramsFile: nil)
    }

    // MARK: - Reading

    /// What is on the screen now.
    ///
    /// A frame the app has asked for since the last one is drawn first, as a
    /// running app's loop would have drawn it by the time anyone looked: what
    /// a test changes outside a key press or a click, such as an undo through
    /// ``undoManager`` or a write to an `@Observable` model a view read, shows
    /// here as it would on a terminal.
    ///
    /// So is one drawn for another terminal than the last frame was. Read
    /// inside a pin of what the terminal can do, the screen is drawn for it,
    /// and read after, drawn again without it:
    ///
    /// ```swift
    /// let pictured = KittyGraphics.withSupport(true) { app.screen }
    /// let glyphs = app.screen
    /// ```
    ///
    /// The same goes for `ColorDepth.withCurrent(_:operation:)` and the other
    /// pins of what a terminal draws.
    public var screen: TestScreen {
        start()
        drawAskedFrames()
        if let screenCache, screenCache.frame == headless.framesDrawn { return screenCache.screen }
        let screen = TestScreen(styledLines: headless.screen)
        screenCache = (headless.framesDrawn, screen)
        return screen
    }

    /// The ID of the control that has the keyboard focus, or `nil` when none has.
    ///
    /// Give a control an ID you can compare with `.focusID(_:)`. One you have
    /// not named has an ID made from its place in the view tree, which is good
    /// for comparing against an earlier reading and little else.
    public var focusedID: String? {
        start()
        drawAskedFrames()
        return headless.focusedID
    }

    /// The text the app last put on the clipboard, or `nil` before it has
    /// copied anything.
    ///
    /// Every copy the app makes lands here: a text field's ⌃C, a `.copyable`
    /// view's, a menu item that calls `\.copyToClipboard`. Nothing reaches the
    /// clipboard of the machine the test runs on, nor a terminal.
    ///
    /// The frames the app has asked for are drawn first, as for ``screen``: a
    /// copy that a view makes as it draws — in an `.onChange(of:)` of a model
    /// the test changed — has been made by the time you read this.
    public var clipboard: String? {
        start()
        drawAskedFrames()
        return headless.lastCopiedText
    }

    /// The picture the app last put on the clipboard, as PNG data, or `nil`
    /// before it has copied one and after it has copied text since.
    ///
    /// An image's Copy Image lands here, and so does a picture an app's own
    /// command copies with `\.copyToClipboard`. Any text copied with it is the
    /// ``clipboard``. A test's clipboard takes pictures, so `copiesPictures` is
    /// always `true` here.
    ///
    /// Decode it with TUIImage's `PlatformImageLoader` to check what's in it:
    ///
    /// ```swift
    /// try app.click("Copy Chart as Image")
    /// let data = try #require(app.copiedPicture)
    /// let picture = try PlatformImageLoader().loadImage(from: data)
    /// #expect(picture.width == 640)
    /// ```
    public var copiedPicture: Data? {
        start()
        drawAskedFrames()
        return headless.lastCopiedPicture
    }

    /// The app's undo manager, which `@Environment(\.undoManager)` reads.
    ///
    /// A running app has one, made as it starts, and so does a `TestApp`: the
    /// undo keys (⌃Z) undo through it, the status bar shows its undo and redo
    /// items, and a `DocumentGroup` empties it when New or Open replaces the
    /// document. Read it to check what an action left to undo:
    ///
    /// ```swift
    /// app.press(.character("k"), modifiers: .control)
    /// #expect(app.undoManager.canUndo)
    /// ```
    ///
    /// An undo or redo through it draws as one by key does: what it changes
    /// shows on the next read of the ``screen``, as a running app draws it.
    public let undoManager: UndoManager

    /// The title the app has given the terminal's window, or `nil` while it
    /// has given none and the window shows its own.
    ///
    /// The window in front's scene title — `WindowGroup("Notes")`'s, a
    /// `DocumentGroup` window's document name with "Edited" while it has
    /// unsaved changes — or a root `.navigationTitle` that no top bar shows.
    /// It is not on the ``screen``: a terminal draws it in its own title bar
    /// or tab.
    public var windowTitle: String? {
        start()
        drawAskedFrames()
        return headless.terminalWindowTitle
    }

    /// Whether the app has asked to quit, by its quit key, its Quit menu item,
    /// its last window closing, or a `dismiss` that no window or presentation
    /// of its own handles.
    ///
    /// The first frame, and the frames the app has asked for, are drawn first,
    /// as for ``screen``: an app that quits as it appears has asked by the
    /// time you read this.
    ///
    /// A running app would end there. A test has no process to end, so the app
    /// carries on drawing.
    public var hasRequestedQuit: Bool {
        start()
        drawAskedFrames()
        return headless.quitsRequested > 0
    }

    /// Changes the terminal's size, as resizing its window does, and draws the
    /// frames that causes.
    public func resize(width: Int, height: Int) {
        start()
        drawAskedFrames()
        headless.resize(width: width, height: height)
        drawFrames()
    }

    // MARK: - Time

    /// How much time has passed since the app started, to the last frame
    /// drawn: what ``advance(by:)`` has added, and ``wait(for:timeout:)`` as
    /// it drew. It is the only clock the frames read.
    public var elapsed: Duration { .nanoseconds(headless.lastFrameNanos) }

    /// The wall clock the frames read, which is what a `TimelineView` shows.
    ///
    /// It starts at the machine's clock when the app is made, since a view may
    /// well compare it with `Date()`, and moves with ``advance(by:)``. Set it
    /// for a test of a particular date or time, and the next frame reads it.
    public var date: Date {
        get { startDate.addingTimeInterval(TimeInterval(headless.lastFrameNanos) / 1e9) }
        set { startDate = newValue.addingTimeInterval(-TimeInterval(headless.lastFrameNanos) / 1e9) }
    }

    /// Moves the clock on by `duration`, drawing every frame the app asks for
    /// on the way, and one at the end.
    ///
    /// An animation asks for frames while it plays, so an animation of a second
    /// has played out after `advance(by: .seconds(1))`, and half way through
    /// after half that. A `TimelineView`, a spinner, a long press, a tooltip's
    /// delay and the clipboard's line in the status bar move on it too. This
    /// takes no real time beyond drawing: an hour with nothing animating is one
    /// frame.
    ///
    /// A text field's caret and the focus indicator's breath do not: every
    /// frame draws them at the start of their cycle, so what a focused control
    /// shows does not depend on where in a blink the clock stands, and a
    /// focused control asks for no frames of its own. A running app moves them
    /// on its own timer, between the frames its views ask for.
    ///
    /// A change the test made itself since the last frame, rather than through
    /// an event — a model's property set in the test, under `withAnimation` or
    /// not — is drawn first, at the instant it was made, as a running app's
    /// loop draws it at once: an animation it starts plays over the time this
    /// moves on.
    ///
    /// Work that runs on the real clock does not move on it, such as a
    /// `Task.sleep` in `.task`. Hand such a view a ``TestClock``, or wait for
    /// what it does with ``wait(for:timeout:)``, which moves this clock on as
    /// it waits.
    public func advance(by duration: Duration) {
        start()
        // An event draws the frames it causes before it returns; a change the
        // test made in its own code has asked for its frame and waits. Drawn
        // only at the target, it began its animation there: `withAnimation {
        // model.showing = true }` then `advance(by: .seconds(1))` drew the
        // arriving row at the first instant of its transition, blank, and a
        // moved value where it started.
        if headless.takeFrameRequest() { drawFrames() }
        let added = headless.lastFrameNanos.addingReportingOverflow(max(0, Self.nanoseconds(in: duration)))
        let target = added.overflow ? Int64.max : added.partialValue
        while let wake = headless.nextWake(after: headless.lastFrameNanos),
            wake > headless.lastFrameNanos, wake <= target
        {
            drawFrames(atNanos: wake)
        }
        drawFrames(atNanos: target)
    }

    private static func nanoseconds(in duration: Duration) -> Int64 {
        let (seconds, attoseconds) = duration.components
        if seconds <= 0 && attoseconds <= 0 { return 0 }
        let (secNanos, mulOverflow) = seconds.multipliedReportingOverflow(by: 1_000_000_000)
        if mulOverflow { return seconds >= 0 ? Int64.max : 0 }
        let (total, addOverflow) = secNanos.addingReportingOverflow(attoseconds / 1_000_000_000)
        if addOverflow { return seconds >= 0 ? Int64.max : 0 }
        return total
    }

    // MARK: - Waiting

    /// Draws frames until the screen shows `text`, for work that runs on its
    /// own time, such as a `.task` that loads something.
    ///
    /// A frame is drawn only when the app asks for one, as a running app's
    /// is: a write to a `@State`, to an `@Observable` property a view read,
    /// or to `@AppStorage` asks for one. A view reading a plain variable —
    /// neither `@State` nor an `@Observable`'s property — that is changed
    /// outside an event asks for none, so a wait for what it would draw times
    /// out, where a running app would go on showing the old value. Make the
    /// variable `@State` or a property of an `@Observable`.
    ///
    /// The clock moves on while it waits, as a running app's does: a frame
    /// (1/60 s) each time it looks again, never ahead of the machine's clock,
    /// and no further than `timeout`. So what comes in time shows here too —
    /// a toast fading in, an animation playing, a `TimelineView` ticking —
    /// each drawn at the instant its views asked for, as ``advance(by:)``
    /// draws it. How far the clock has
    /// gone when the wait ends depends on how long the work took, so read
    /// ``elapsed`` afterwards rather than assume it stood still.
    ///
    /// - Parameters:
    ///   - text: What to wait for, as ``TestScreen/contains(_:)`` finds it.
    ///   - timeout: How long to wait before giving up. It is only there to end
    ///     a test that would otherwise hang, so it is long, and a passing test
    ///     takes as long as the work does.
    /// - Throws: ``TestAppError`` if `timeout` passes first, with the screen;
    ///   `CancellationError` if the test's task is cancelled first, as by a
    ///   `.timeLimit`.
    public func wait(for text: String, timeout: Duration = .seconds(15)) async throws {
        try await wait(until: { self.screen.contains(text) }, timeout: timeout, waitingFor: "“\(text)” on the screen")
    }

    /// Draws frames until `condition` is true, for work that runs on its own
    /// time, such as a `.task` that loads something.
    ///
    /// A frame is drawn only when the app asks for one, so a view reading a
    /// plain variable changed outside an event is not redrawn, and the clock
    /// moves on as it waits: see ``wait(for:timeout:)``.
    ///
    /// - Parameters:
    ///   - condition: What to wait for. Read ``screen`` in it, or your own state.
    ///   - timeout: How long to wait before giving up. It is only there to end
    ///     a test that would otherwise hang, so it is long, and a passing test
    ///     takes as long as the work does.
    /// - Throws: ``TestAppError`` if `timeout` passes first, with the screen;
    ///   `CancellationError` if the test's task is cancelled first.
    public func wait(until condition: @MainActor () -> Bool, timeout: Duration = .seconds(15)) async throws {
        try await wait(until: condition, timeout: timeout, waitingFor: "the condition")
    }

    private func wait(
        until condition: @MainActor () -> Bool, timeout: Duration, waitingFor what: String
    ) async throws {
        start()
        var wait = HangBreaker(timeout: timeout)
        // The clock a running app's frames would read while the test waits:
        // on by a frame a turn, never ahead of the machine's clock, and no
        // further than the timeout. It was the last frame's instant
        // throughout, so a toast never faded in and an animation never moved,
        // however long the wait.
        //
        // Both bounds. A turn is mostly a yield, microseconds long, and a
        // toast's own task sleeps on the machine's clock until its next fade
        // step is due on this one: a frame a turn alone ran to the timeout
        // before the task first woke, past the toast's whole life. And a turn
        // on a busy main actor can take seconds: the machine's clock alone
        // jumped past a toast between two looks.
        let began = ContinuousClock.now
        let startNanos = headless.lastFrameNanos
        var clock = startNanos
        let added = startNanos.addingReportingOverflow(Self.nanoseconds(in: timeout))
        let lastInstant = added.overflow ? Int64.max : added.partialValue
        while !condition() {
            // A cancelled task's naps return at once, so without this the loop
            // spun on yields until its own timeout, and then threw that.
            try Task.checkCancellation()
            guard !wait.hasTripped else {
                throw TestAppError("Gave up waiting for \(what) after \(wait.report()). The screen:\n\(screen)")
            }
            let turn = wait.nextTurn()
            // Mostly a yield: work on the main actor needs only that. Every so
            // often a nap, for work on the pool; a frame is drawn only when the
            // app has asked for one, as a running app's render loop draws.
            if wait.isOverdue || turn.isMultiple(of: 50) {
                try? await Task.sleep(for: .milliseconds(1))
            } else {
                await Task.yield()
            }
            let passed = startNanos.addingReportingOverflow(Self.nanoseconds(in: began.duration(to: .now)))
            let machine = AnimationClock.tick(atNanoseconds: passed.overflow ? Int64.max : passed.partialValue)
            let nextFrame = AnimationClock.nanoseconds(ofNextTickMultiple: 1, after: max(clock, headless.lastFrameNanos))
            clock = min(lastInstant, max(clock, min(nextFrame, AnimationClock.nanoseconds(atTick: machine))))
            drawFrames(through: clock)
        }
    }

    /// Draws what a running app's loop would have drawn by `nanos`: each frame
    /// the app's views asked to be woken for, at its instant, as
    /// ``advance(by:)`` draws them, and then a frame the app asked for since,
    /// at `nanos`. Nothing when the app asked for nothing.
    private func drawFrames(through nanos: Int64) {
        while let wake = headless.nextWake(after: headless.lastFrameNanos),
            wake > headless.lastFrameNanos, wake <= nanos
        {
            drawFrames(atNanos: wake)
        }
        if headless.takeFrameRequest() { drawFrames(atNanos: max(nanos, headless.lastFrameNanos)) }
    }

    // MARK: - Frames

    /// Draws the first frame, unless a frame has been drawn.
    package func start() {
        if headless.framesDrawn == 0 { drawFrames() }
    }

    /// Draws the frames the app has asked for since the last one, if it has
    /// asked for any: what a running app's loop does whenever the app asks,
    /// so what the test reads is what a terminal would show. Without it, a
    /// change made between events — an undo the test made through
    /// ``undoManager``, say — stayed off the screen until the next input.
    func drawAskedFrames() {
        if drawsAskedFramesOnRead, headless.takeFrameRequest() { drawFrames() }
    }

    /// Whether reading the screen draws the frames the app has asked for
    /// first (``drawAskedFrames()``). The framework's own tests that draw
    /// each frame by hand, at an instant of their choosing, and ask whether
    /// the app wanted another, turn it off: they read what they drew.
    package var drawsAskedFramesOnRead = true

    /// Draws the frames a change causes, at the clock's present reading, or at
    /// `nanos`: one, and more for as long as a frame asks for another, as a
    /// `.onChange` that writes `@State` does.
    ///
    /// Bounded, because a view that asks for a frame on every frame would
    /// otherwise never let the test go. A running app would go on drawing it,
    /// and this draws enough of those frames to show it.
    func drawFrames(atNanos nanos: Int64? = nil) {
        let at = nanos ?? headless.lastFrameNanos
        for _ in 0..<Self.framesPerChange {
            _ = headless.takeFrameRequest()
            let asked = headless.framesAsked
            drawFrame(atNanos: at)
            if !headless.takeFrameRequest(), headless.framesAsked == asked { break }
        }
    }

    /// Draws a frame at `nanos`, on the clock that started at ``startDate``.
    private func drawFrame(atNanos nanos: Int64) {
        headless.frame(atNanos: nanos, date: startDate.addingTimeInterval(TimeInterval(nanos) / 1e9))
    }

    /// The colours the app is drawn with when the test pinned none
    /// (`ColorDepth.withCurrent`): millions. Never what the environment says,
    /// which differs from one run of a test to the next (see the type's
    /// discussion). Every pass is drawn at it, the frames and the updates and
    /// events between them (`HeadlessApp.drawnColorDepth`).
    static let drawnColorDepth = ColorDepth.truecolor

    private static let framesPerChange = 8

    // MARK: - Teardown

    /// The tasks `.task` started end with the app, as they do with a running
    /// one, rather than running on into the next test.
    isolated deinit {
        headless.lifecycle.reset()
        LocalizationService.shared.forgetChoices(madeIn: headless.renderState)
        LocalizationService.shared.stopKeepingChoicesInMemory()
    }
}

// MARK: - Hosting a view

/// The app a ``TestApp`` of a view runs: the view, as the whole of a window.
///
/// `App` requires `init()`, for `@main`. This app is never launched, only handed
/// to ``HeadlessApp`` with its content; the one `init()` builds has nothing on it.
private struct TestViewHost<Content: View>: App {
    let content: (() -> Content)?

    init(content: @escaping () -> Content) { self.content = content }

    init() { content = nil }

    var body: some Scene {
        WindowGroup {
            if let content {
                content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

// MARK: - Errors

/// What a ``TestApp`` throws when it cannot do what a test asked, such as
/// clicking text that is not on the screen.
///
/// There is nothing to catch: mark the test `throws`, and the test fails on that
/// line with the message, which shows the screen. This works in Swift Testing
/// and in XCTest alike, so this module depends on neither.
public struct TestAppError: Error, CustomStringConvertible, Sendable {
    /// What went wrong, with what was on the screen if that matters.
    public let description: String

    init(_ description: String) { self.description = description }
}

// MARK: - App storage

/// The store of a ``TestApp``'s `@AppStorage`: JSON in a dictionary, as the file
/// store writes it, so a value reads back as it would from there.
private final class TestAppStorage: StorageBackend {
    private let entries = Mutex<[String: (data: Data?, key: StoredKey)]>([:])

    /// The ``sceneStateStore``, in memory too, or `nil` for a store that is
    /// itself one.
    private let sceneState: TestAppStorage?

    init(keepsSceneState: Bool = true) {
        sceneState = keepsSceneState ? TestAppStorage(keepsSceneState: false) : nil
    }

    /// Where the app's `@SceneStorage` keeps its values: a store of its own,
    /// as the built-in stores keep them.
    var sceneStateStore: any StorageBackend { sceneState ?? self }

    func entry<T: Codable>(forKey key: String, as type: T.Type) -> (value: T?, key: StoredKey) {
        let entry = entries.withLock { entries in
            let entry = entries[key] ?? (nil, StoredKey())
            entries[key] = entry
            return entry
        }
        return (entry.data.flatMap { try? JSONDecoder().decode(T.self, from: $0) }, entry.key)
    }

    func store<T: Codable>(_ value: T, forKey key: String) -> StoredKey {
        let data = try? JSONEncoder().encode(value)
        return entries.withLock { entries in
            let stored = entries[key]?.key ?? StoredKey()
            entries[key] = (data, stored)
            return stored
        }
    }

    func remove(forKey key: String) -> StoredKey? {
        entries.withLock { entries in
            entries[key]?.data = nil
            return entries[key]?.key
        }
    }

    func synchronize() {}
}
