//  🖥️ TUI — A Terminal UI framework for Swift
//  SignalManager.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

/// What asked the app to suspend, which says what to stop: the suspend key
/// stops the terminal's whole foreground process group, as the terminal's own
/// ⌃Z would; a `SIGTSTP` sent to the app (`kill -TSTP`) stops the app alone.
/// See ``SignalManager/stopForSuspend(_:)``.
enum SuspendRequest: Equatable {
    /// The suspend key, read by the input chain.
    case key
    /// A `SIGTSTP`, from `kill` or, in the moment before raw mode, the terminal.
    case signal
}

// Signals, and the sources that watch them, are POSIX. WebAssembly's wasip1
// has neither — no `signal`, no libdispatch, and no process to send one — so
// the file splits here rather than at a dozen call sites, and the arm at the
// bottom answers the same questions with the only answers that platform has.
// Windows has the console's control events instead: SignalManager+Windows.swift.
#if !canImport(WASILibc) && !os(Windows)

import Dispatch

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#endif

// MARK: - Signal Registration Barrier

/// Bridges libdispatch signal-source *registration* callbacks — which fire on a
/// Dispatch queue, possibly before the installer gets around to awaiting them —
/// into an async sequence the installer waits on.
///
/// Buffering is unbounded so a callback that arrives before the `await` is
/// never dropped. This lets ``SignalManager/install(wake:)`` block until every
/// source is actually armed, closing the startup race where a signal delivered
/// between `resume()` and "source armed" would be lost — preserving the old
/// synchronous `signal()`'s "Ctrl-C caught from the first instruction" guarantee.
private final class SignalRegistrationBarrier: Sendable {
    /// Registration notifications consumed by the installer.
    let events: AsyncStream<Void>

    /// Thread-safe producer used by the Dispatch registration handlers.
    private let continuation: AsyncStream<Void>.Continuation

    init() {
        let pair = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .unbounded)
        self.events = pair.stream
        self.continuation = pair.continuation
    }

    /// A nonisolated Dispatch callback that records one registration.
    func callback() -> @Sendable () -> Void {
        { [continuation] in continuation.yield() }
    }

    /// Finishes the registration stream once every source is armed.
    func finish() {
        continuation.finish()
    }
}

// MARK: - Signal Manager

// Job control's terminal hand-back: `d05786d3` (2026-08-02). SIGPIPE ignored:
// `7152761f` (2026-07-31).
/// Manages POSIX signal handling for the application lifecycle via libdispatch
/// signal sources, and on Windows the console's control events instead
/// (`SignalManager+Windows.swift`).
///
/// SIGWINCH (terminal resize), SIGINT / SIGTERM (graceful shutdown) and
/// SIGTSTP / SIGCONT (job control: Ctrl-Z has to hand the terminal back BEFORE
/// the process stops, or it strands the user's shell in raw mode on the
/// alternate screen) are monitored with
/// `DispatchSource.makeSignalSource` on the main queue. SIGPIPE is the one
/// signal here with no source: nothing wants to *observe* it, only to survive
/// a clipboard helper or a pty reader that went away mid-write, so
/// ``install(wake:)`` sets it to `SIG_IGN` process-wide and watches it no
/// further.
///
/// Each source's handler runs on the main actor, sets an instance flag, and
/// wakes the demand-driven run loop directly. There is no async-signal-safe C handler, no
/// self-pipe, and no flag-poll layer: the loop still drains the flags each
/// iteration exactly as before (``shouldShutdown``, ``consumeResizeFlag()``),
/// but the flags are ordinary main-actor state pushed by the sources.
///
/// ## Why dispatch signal sources rather than `signal()` handlers?
///
/// A C signal handler may only call async-signal-safe functions, which is why
/// the previous design set aligned `Bool`s from the handler and woke the loop
/// through a self-pipe. A dispatch signal source moves that off the handler
/// entirely: libdispatch delivers the signal as an ordinary queued event, so the
/// handler is normal main-actor code — no torn reads, no self-pipe fd, no poll.
///
/// ## Usage
///
/// ```swift
/// let signals = SignalManager()
/// await signals.install(wake: { notifier.wake() })
/// while running {
///     if signals.shouldShutdown { break }
///     if signals.consumeResizeFlag() { invalidateAndRepaint() }
/// }
/// signals.stop()
/// ```
@MainActor
final class SignalManager {
    private typealias Disposition = @convention(c) (Int32) -> Void

    private enum Kind {
        case resize
        case shutdown
        case suspend
        case resumed
    }

    private struct Registration {
        let number: Int32
        /// What the source's handler sets: kept so a hand-off can make the
        /// source again (``endHandOff()``).
        let kind: Kind
        /// The disposition to restore on teardown, on Darwin, where `nil` is
        /// `SIG_DFL` — the usual case, and one to restore like any other. Unused
        /// on Linux, where the disposition must not be touched — see
        /// ``register(_:kind:barrier:)``.
        let previous: Disposition?
        let source: any DispatchSourceSignal
    }

    private var registrations: [Registration] = []

    /// The signals whose sources are made, in the order they were: for a
    /// test's record of a stop (``StopSender/note``).
    var watchedSignalsForTesting: [Int32] { registrations.map(\.number) }

    /// Set by SIGWINCH; consumed by the loop to invalidate the frame-diff cache
    /// and repaint at the new size.
    private var terminalResized = false

    /// Set (sticky) by SIGINT / SIGTERM to request a graceful shutdown. The loop
    /// reads it and breaks so the terminal-restore teardown runs.
    private var needsShutdown = false

    /// Set by SIGTSTP, or by the suspend key (``requestSuspend()``). The
    /// signal itself does not stop the process (its default action is
    /// suppressed by the source registration), because stopping mid-frame
    /// would strand the user's shell in raw mode on the alternate screen. The
    /// loop consumes this, hands the terminal back, and then ACTUALLY stops —
    /// see `AppRunner.suspendUntilContinued` and ``stopForSuspend(_:)``.
    private var suspendRequested: SuspendRequest?

    /// Set by SIGCONT. The case this exists for is resuming from an *external*
    /// `SIGSTOP`, which cannot be caught — nothing was handed back, the shell
    /// had the terminal in our raw mode while the process slept and may have
    /// changed it, so the loop takes it back as a Ctrl-Z resume does and
    /// repaints (`AppRunner.recoverFromExternalStop`). (A suspend's own stop
    /// pauses this source, and a re-stop after `bg` arms
    /// ``expectSelfResume()``, so the SIGCONT their `fg` raises doesn't
    /// double-repaint through here.)
    private var continueReceived = false

    /// Armed just before a self-`SIGSTOP` made while the SIGCONT source is
    /// watching (`AppRunner.waitUntilForeground`, re-stopping after `bg`): the
    /// next SIGCONT is OURS (the `fg` that resumes us) and its repaint happens
    /// inline, so the source swallows it instead of setting
    /// ``continueReceived``. One-shot. A consume-after-resume can't do this
    /// job: the source runs on the main QUEUE, which cannot fire until the
    /// synchronous resume path has finished — the flag it would consume isn't
    /// set yet. (A suspend's own stop and a hand-off need none: they pause
    /// the source instead, ``stopForSuspend(_:)`` and ``beginHandOff()``.)
    private var swallowNextContinue = false

    /// Wakes the demand-driven run loop when a signal lands while it is
    /// idle-blocked with nothing to render.
    private var wake: (@MainActor @Sendable () -> Void)?

    /// Whether a graceful shutdown was requested (SIGINT / SIGTERM).
    var shouldShutdown: Bool { needsShutdown }

    /// Returns `true` if the terminal was resized since the last call, then
    /// resets the flag (consume-on-read).
    func consumeResizeFlag() -> Bool {
        defer { terminalResized = false }
        return terminalResized
    }

    /// What asked for a suspend since the last call, if anything did, then
    /// resets it (consume-on-read).
    func consumeSuspendRequest() -> SuspendRequest? {
        defer { suspendRequested = nil }
        return suspendRequested
    }

    /// Asks for a suspend for the suspend key, which the loop serves between
    /// frames, and wakes it. A request for the key stops the whole foreground
    /// group (``stopForSuspend(_:)``), as the terminal's own ⌃Z would.
    func requestSuspend() {
        suspendRequested = .key
        wake?()
    }

    /// Returns `true` if a SIGCONT arrived since the last call, then resets
    /// the flag (consume-on-read).
    func consumeContinueFlag() -> Bool {
        defer { continueReceived = false }
        return continueReceived
    }

    /// Arms the one-shot swallow for the suspend path's own resume — see
    /// ``swallowNextContinue``. Call immediately before the self-`SIGSTOP`.
    func expectSelfResume() {
        swallowNextContinue = true
    }

    /// Installs signal sources for SIGINT, SIGTERM, SIGWINCH, SIGTSTP and
    /// SIGCONT — registration order, which is the order they are armed in —
    /// and, before any of them, ignores SIGPIPE process-wide.
    ///
    /// `wake` is invoked from each source's main-actor handler so a signal that
    /// arrives while the loop is idle-blocked wakes it. This awaits each source's
    /// registration before returning, so a signal delivered *during* install is
    /// buffered by the barrier rather than dropped.
    ///
    /// - Parameter wake: Called (on the main actor) after a signal updates the
    ///   flags, to rouse the run loop.
    func install(wake: @escaping @MainActor @Sendable () -> Void) async {
        guard registrations.isEmpty else { return }
        self.wake = wake

        // SIGPIPE's default action is process termination, and a TUI app has
        // two routine ways to earn one: writing to a clipboard helper whose
        // stdin closed early (xclip with no display prints an error and exits
        // before reading), and writing frames to a pty whose reader vanished.
        // Either would kill the app mid-raw-mode — no deinit, terminal left on
        // the alternate screen. Ignore it process-wide so those writes return
        // EPIPE and fail gracefully instead. No dispatch source needed: nothing
        // wants to *observe* the signal, only to survive it. (Unlike INT/TERM
        // below, this is safe on Linux too — no libdispatch handler owns
        // SIGPIPE, so there is nothing to displace.)
        signal(SIGPIPE, SIG_IGN)

        let barrier = SignalRegistrationBarrier()
        register(SIGINT, kind: .shutdown, barrier: barrier)
        register(SIGTERM, kind: .shutdown, barrier: barrier)
        register(SIGWINCH, kind: .resize, barrier: barrier)
        // Ctrl-Z. Registration suppresses the default stop action on both
        // platforms (Darwin via the SIG_IGN below, Linux via libdispatch's own
        // handler), which is the point: stopping the moment the signal lands
        // would strand the user's shell in raw mode on the alternate screen.
        // The loop restores the terminal first, then stops for real.
        register(SIGTSTP, kind: .suspend, barrier: barrier)
        // The other side of an *external* SIGSTOP (uncatchable): repaint,
        // because the screen may have been disturbed while the process slept.
        register(SIGCONT, kind: .resumed, barrier: barrier)

        // Block until every source's registration handler has fired — i.e. all
        // sources are armed — so no early signal slips through the startup gap.
        var iterator = barrier.events.makeAsyncIterator()
        for _ in registrations { _ = await iterator.next() }
        barrier.finish()
    }

    private func register(_ number: Int32, kind: Kind, barrier: SignalRegistrationBarrier) {
        // A dispatch signal source changes NO disposition on either platform, so
        // the default action still applies unless we suppress it — but HOW we
        // suppress it differs:
        //   • Darwin (kqueue EVFILT_SIGNAL): the source fires in addition to the
        //     default action, and still fires under SIG_IGN. So SIG_IGN the
        //     signal (default=terminate for INT/TERM) and restore on teardown;
        //     SIGWINCH's default is already IGNORE, so that's a harmless no-op.
        //   • Linux (swift-corelibs-libdispatch): libdispatch installs and OWNS
        //     the signal's handler as part of source setup, which both feeds the
        //     source and displaces the terminate default. Calling SIG_IGN there
        //     would overwrite libdispatch's handler and BREAK delivery — so leave
        //     the disposition untouched.
        #if os(Linux)
            let previous: Disposition? = nil
        #else
            let previous = signal(number, SIG_IGN)
        #endif
        arm(number, kind: kind, barrier: barrier, previous: previous)
    }

    /// Makes the source for `number`, its handler setting `kind`'s flag, and
    /// keeps `previous` to restore on teardown: ``register(_:kind:barrier:)``'s
    /// second half, and all of a source made again after a hand-off.
    private func arm(_ number: Int32, kind: Kind, barrier: SignalRegistrationBarrier, previous: Disposition?) {
        let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler { [weak self] in
            // Queue is `.main`, and the main queue is the main actor's
            // executor, so this is already the main actor's context —
            // `assumeIsolated` is a static-only bridge. Note the reason is the
            // executor, not a thread: on Linux the main actor is drained by a
            // cooperative pool thread, not the process main thread (measured;
            // see StackGuard's "Thread correctness" note).
            MainActor.assumeIsolated {
                guard let self else { return }
                switch kind {
                case .resize: self.terminalResized = true
                case .shutdown: self.needsShutdown = true
                case .suspend: self.suspendRequested = self.suspendRequested ?? .signal
                case .resumed:
                    // The `fg` of our own re-stop — repainted inline.
                    if self.swallowNextContinue {
                        self.swallowNextContinue = false
                    } else {
                        self.continueReceived = true
                    }
                }
                // Set the flag THEN wake, so the resumed loop sees it already set.
                self.wake?()
            }
        }
        source.setRegistrationHandler(handler: barrier.callback())
        source.resume()
        registrations.append(Registration(number: number, kind: kind, previous: previous, source: source))
    }

    // MARK: Handing the terminal to another program

    // CI run 117 (Linux 6.4 arm64) and CI run 127 (Linux nightly arm64):
    // `sigaction` on Glibc includes `sa_restorer`, which gave `(Int32, sigaction)`
    // function-pointer extra inhabitants and turned dirty stack bytes into `nil`.
    /// One signal's `sigaction`, kept as its raw bytes rather than as the C
    /// struct itself.
    ///
    /// Glibc's `struct sigaction` carries `void (*sa_restorer)(void)` outside
    /// its handler union, which Swift gives function-pointer extra inhabitants
    /// (`0x1...0xfff`), and on arm64 Linux `sigaction(2)` can leave small
    /// stack values in that unused field. Held as a `sigaction` in an array,
    /// both `first(where:)` and a `for`-`in` loop's `Iterator.next()` wrap the
    /// element in `Optional` and read such a value as `nil` — skipping the
    /// loop in ``SignalManager/resume(_:)`` and leaving `SIGTSTP` at `SIG_DFL`.
    struct SavedSignalAction {
        /// The signal number whose action was saved.
        let number: Int32
        private let bytes: [UInt8]

        /// Copies the raw bytes of `action` for `number`.
        init(number: Int32, action: sigaction) {
            self.number = number
            self.bytes = withUnsafeBytes(of: action) { unsafe Array($0) }
        }

        /// Reconstructs the saved `sigaction` from its bytes.
        var action: sigaction {
            var restored = sigaction()
            withUnsafeMutableBytes(of: &restored) { destination in
                bytes.withUnsafeBytes { source in
                    unsafe destination.copyMemory(from: source)
                }
            }
            return restored
        }
    }

    /// What ``pause(_:saving:)`` changed, for ``resume(_:)`` to put back: for a
    /// hand-off, and for a suspend's stop.
    private struct PausedSignals {
        /// Each signal's action before, whole: a handler's flags and mask with
        /// it (`FatalSignalTerminalRestore`'s `SIGQUIT` handler runs on the
        /// alternate stack).
        var actions: [SavedSignalAction]
        /// The calling thread's signal mask before.
        var mask: sigset_t
        /// The sources cancelled, to be made again.
        var paused: [Registration]
    }

    /// Set while the terminal is handed to another program.
    private var handOffState: PausedSignals?

    /// The sources made again after the last hand-off or stop, and how many,
    /// for a test to wait until they are armed (``awaitRearmed()``).
    private var rearming: (barrier: SignalRegistrationBarrier, count: Int)?

    /// The signals whose sources a hand-off cancels: what a terminal in
    /// canonical mode sends the whole foreground group for ⌃C and ⌃Z, and the
    /// `SIGCONT` of the `fg` after a ⌃Z.
    private static let pausedForHandOff: [Int32] = [SIGINT, SIGTSTP, SIGCONT]

    /// The signals whose sources a suspend's stop cancels: the stop's own, and
    /// the `SIGCONT` of the `fg` that ends it.
    private static let pausedForStop: [Int32] = [SIGTSTP, SIGCONT]

    // H-59, APPRUN-8: `SIGCONT`'s source cancelled for the hand-off.
    /// Sets the signals up for the terminal being handed to another program
    /// (`AppRunner.handOffTerminal`): ⌃C, ⌃\\ and ⌃Z are signals again in the
    /// terminal's own settings, sent to every process in the foreground group,
    /// the app's included, and are meant for the other program.
    ///
    /// - `SIGINT` and `SIGQUIT` are ignored, as `system(3)` ignores them while
    ///   its child runs: neither ends the app, nor shuts it down once the
    ///   closure returns. `SIGINT`'s source is cancelled, as on Darwin a
    ///   kqueue source fires for an ignored signal too, and its handler would
    ///   run after the closure; a cancelled source's never does.
    /// - `SIGTSTP` takes its default action, stopping the app with the other
    ///   program, and the shell gets the job back; `fg` continues both. Its
    ///   source is cancelled for the same reason, so no suspend is pending
    ///   after. Unblocked on this thread, which on Linux may block it
    ///   (libdispatch blocks a signal on the thread it lands on, and reads it
    ///   from a `signalfd`), so that it can stop the process at all.
    ///
    /// `SIGCONT`'s source is cancelled too, and `SIGCONT` ignored, as across a
    /// suspend's stop (``stopForSuspend(_:)``), so the `fg` that continues the
    /// app after a ⌃Z in the other program leaves nothing pending: the app
    /// takes the terminal back once, as the closure returns, and not a second
    /// time for the continue. The `fg` continues the process all the same, as
    /// it is sent, whatever its action. Cancelling the source alone was not
    /// enough on Linux, where libdispatch's handler stays installed and could
    /// send the continue on to the source made again after the hand-off.
    /// `SIGTERM` and `SIGWINCH` are
    /// watched as ever: a termination ends the app once the closure returns,
    /// and a resize repaints at the new size.
    func beginHandOff() {
        guard handOffState == nil else { return }
        handOffState = pause(Self.pausedForHandOff, saving: [SIGINT, SIGQUIT, SIGTSTP, SIGCONT])
        signal(SIGINT, SIG_IGN)
        signal(SIGQUIT, SIG_IGN)
        signal(SIGCONT, SIG_IGN)
    }

    /// Puts back what ``beginHandOff()`` changed, as the app takes the
    /// terminal back: each signal's action, the thread's mask, and the
    /// sources it cancelled, made again (``resume(_:)``).
    func endHandOff() {
        guard let state = handOffState else { return }
        handOffState = nil
        resume(state)
    }

    // H-59, APPRUN-2: stopping the app alone left its wrapper waiting.
    /// Stops the process for a suspend, the terminal handed back already, and
    /// returns once it runs again: after `fg` (or `bg`), or at once where
    /// nothing could continue it.
    ///
    /// For the suspend key, the stop is the one the terminal's own ⌃Z sends:
    /// `SIGTSTP` at its default action, to the whole process group. So a
    /// wrapper the app runs under — `sh -c`, `make run`, `git` running it as
    /// `$EDITOR` — stops with it, and the job-control shell above it sees its
    /// job stop and prints its prompt; stopping the app alone left the
    /// wrapper waiting and the shell with no prompt. And
    /// where the group is orphaned — the app is the terminal's own command,
    /// `xterm -e app` or `ssh -t host app`, with no shell to continue it — the
    /// kernel discards that stop (POSIX), so the app takes the terminal back
    /// at once and runs on, where a `SIGSTOP`, which the rule does not cover,
    /// stopped it for good. A `SIGTSTP` sent to the app stops the app alone,
    /// by `SIGSTOP`, as it always has: whoever sent it can continue it.
    ///
    /// `SIGTSTP` is unblocked on this thread for the stop, as for a hand-off:
    /// on Linux libdispatch blocks the signals it watches on its threads, and
    /// the stop is raised at this thread, which must take it before `raise`
    /// returns (``stopGroup()``). Both sources are paused across the stop
    /// (``pause(_:saving:)``): on Darwin a kqueue source fires for a signal at
    /// its default action too, and the `SIGCONT` of the `fg` needs nothing
    /// more: the caller takes the terminal back.
    ///
    /// `SIGCONT` is ignored across the stop, as on Darwin it is all along: the
    /// `fg` continues the process all the same (POSIX: as it is sent, whatever
    /// its action), and nothing is left to deliver. On Linux libdispatch's
    /// handler, which stays installed with the source cancelled, would take it
    /// on the process's main thread and send it on to libdispatch's own thread
    /// at that thread's pace, so it could reach the source ``resume(_:)`` makes
    /// again and take the terminal back a second time.
    func stopForSuspend(_ request: SuspendRequest) {
        let state = pause(Self.pausedForStop, saving: [SIGTSTP, SIGCONT])
        if let saved = state.actions.first(where: { $0.number == SIGTSTP }) {
            stopSender.note("saved \(Self.handlerAddress(saved.action))")
        }
        signal(SIGCONT, SIG_IGN)
        switch request {
        case .key: stopGroup()
        case .signal: stopSender.own(SIGSTOP)
        }
        // ── stopped; `fg` resumes here, or the kernel discarded the stop ──
        resume(state)
    }

    /// The suspend key's stop: the rest of the foreground group by
    /// `kill(0, SIGTSTP)`, with this process ignoring its own copy, and then
    /// this process by `raise(SIGTSTP)`, aimed at this thread.
    ///
    /// Not `kill(0, SIGTSTP)` alone. That sends this process a copy any of its
    /// threads may take, and on Linux the kernel offers it to the main thread
    /// first, which libdispatch keeps in `sigsuspend` with nothing blocked
    /// (`dispatch_main`), while the main actor runs on a thread of the pool.
    /// So `kill` could return before the stop, and ``resume(_:)``, ignoring
    /// `SIGTSTP` again, discard it untaken: the app ran on, in the background
    /// of a job the shell had seen stop, and `fg` brought back no frame (CI
    /// run 116, Linux 6.4 x86_64, job_control_smoke; never on Darwin, where
    /// the stop is made as it is sent). A signal raised at this thread is
    /// taken by this thread before `raise` returns. Ignoring `SIGTSTP` again
    /// after the `kill` discards a copy queued all the same, for a thread
    /// that blocked it (Linux queues a signal blocked where it is aimed, even
    /// ignored), which a thread might otherwise take after the `fg`, stopping
    /// the app a second time. Where the group is orphaned the kernel discards
    /// the raised stop as it discards the group's.
    private func stopGroup() {
        signal(SIGTSTP, SIG_IGN)
        stopSender.group(SIGTSTP)
        stopSender.note("group sent")
        signal(SIGTSTP, SIG_IGN)
        signal(SIGTSTP, nil)
        stopSender.note("default set")
        stopSender.own(SIGTSTP)
        stopSender.note("raised")
    }

    /// The address of `action`'s handler: 0 for `SIG_DFL`, 1 for `SIG_IGN`.
    /// The first word of `struct sigaction` in every C library this builds
    /// with (Darwin's, Glibc's and Musl's put the handler's union first),
    /// read whole rather than through each one's spelling of the union.
    static func handlerAddress(_ action: sigaction) -> String {
        let address = withUnsafeBytes(of: action) { unsafe $0.load(as: UInt.self) }
        return "0x" + String(address, radix: 16)
    }

    /// How a suspend's stop is sent: `kill(0, _)` to the process group and
    /// `raise(_)` at this thread. A test swaps them for a record, as the real
    /// ones would stop the test runner.
    struct StopSender {
        /// Sends a signal to every process in this process's group.
        var group: (Int32) -> Void
        /// Sends a signal to this thread.
        var own: (Int32) -> Void
        /// Told where a stop has got to ("saved 0x…", "group sent", "default
        /// set", "raised", "restored"): nothing outside a test's record.
        var note: (String) -> Void = { _ in }
    }

    /// How ``stopForSuspend(_:)`` sends its stop: the system's own, but in a test.
    var stopSender = StopSender(group: { _ = kill(0, $0) }, own: { _ = raise($0) })

    /// Cancels the sources of `numbers`, saves the actions of `saving` and the
    /// thread's mask, and puts `SIGTSTP` at its default action, unblocked on
    /// this thread: what a hand-off and a suspend's stop share. Undone by
    /// ``resume(_:)``.
    private func pause(_ numbers: [Int32], saving: [Int32]) -> PausedSignals {
        let paused = registrations.filter { numbers.contains($0.number) }
        for registration in paused { registration.source.cancel() }
        registrations.removeAll { numbers.contains($0.number) }
        var actions: [SavedSignalAction] = []
        for number in saving {
            var action = sigaction()
            guard unsafe sigaction(number, nil, &action) == 0 else { continue }
            actions.append(SavedSignalAction(number: number, action: action))
        }
        // Set by a call of its own, never from a list of handlers: a handler
        // is a C function pointer, and `SIG_IGN`'s is 1, one of the low
        // addresses Swift takes for `nil` of an `Optional` around a value
        // holding one. A loop over `[(Int32, Disposition?)]` ran no iteration
        // at all, its iterator's first element read as the end (measured,
        // Swift 6.2.4, debug build). `nil` is `SIG_DFL`, in every C library's
        // spelling of `signal`.
        signal(SIGTSTP, nil)
        var stop = sigset_t()
        unsafe sigemptyset(&stop)
        unsafe sigaddset(&stop, SIGTSTP)
        var mask = sigset_t()
        _ = unsafe pthread_sigmask(SIG_UNBLOCK, &stop, &mask)
        return PausedSignals(actions: actions, mask: mask, paused: paused)
    }

    /// Puts back what ``pause(_:saving:)`` changed: each signal's action, the
    /// thread's mask, and the sources it cancelled, made again.
    ///
    /// Each signal is ignored once more before its action is put back, which
    /// discards one still pending (POSIX: setting `SIG_IGN` discards a pending
    /// signal; `SIGCONT` continues the process as it is sent, whatever its
    /// action). On Linux a signal blocked on every thread waits pending, even
    /// ignored, and the source made again would read it from its `signalfd`:
    /// a ⌃C pressed in the other program would shut the app down after all,
    /// and the `fg` after a stop take the terminal back a second time.
    private func resume(_ state: PausedSignals) {
        for saved in state.actions {
            signal(saved.number, SIG_IGN)
            var action = saved.action
            _ = unsafe sigaction(saved.number, &action, nil)
        }
        var mask = state.mask
        _ = unsafe pthread_sigmask(SIG_SETMASK, &mask, nil)
        stopSender.note("restored")
        // Made again without waiting for them to arm: the run loop goes on at
        // once. A signal in the moment before is lost, and only a `kill` can
        // send one then, since raw mode makes ⌃C and ⌃Z keys again first.
        let barrier = SignalRegistrationBarrier()
        for registration in state.paused {
            arm(registration.number, kind: registration.kind, barrier: barrier, previous: registration.previous)
        }
        rearming = (barrier, state.paused.count)
    }

    /// Whether the terminal is handed to another program.
    var isHandedOff: Bool { handOffState != nil }

    /// Returns once the sources the last ``endHandOff()`` or
    /// ``stopForSuspend(_:)`` made again are armed: for a test, which sends
    /// them a signal next.
    func awaitRearmed() async {
        guard let (barrier, count) = rearming else { return }
        rearming = nil
        var iterator = barrier.events.makeAsyncIterator()
        for _ in 0..<count { _ = await iterator.next() }
        barrier.finish()
    }

    /// Cancels the signal sources and restores prior dispositions (Darwin).
    /// Idempotent — safe to call more than once.
    func stop() {
        for registration in registrations {
            registration.source.cancel()
            #if !os(Linux)
                // Unconditionally: `nil` is SIG_DFL, not "nothing to restore".
                // Skipping it left ⌃C, `kill` and ⌃Z ignored for the rest of
                // the process, and for anything it launched afterwards.
                signal(registration.number, registration.previous)
            #endif
        }
        registrations.removeAll()
        wake = nil
    }
}

#elseif canImport(WASILibc)

// MARK: - WebAssembly

// Resize on a host: see `Documentation/WebAssembly port.md`.
/// The same manager, on a platform with no signals to manage.
///
/// wasip1 has no `signal`, no `kill`, and no notion of a process group, so
/// every question this type answers has one honest answer there: nothing has
/// happened. It is a stub, and deliberately a *whole* one — the run loop asks
/// these questions on every frame, and the alternative to answering them here
/// is conditionals around each of the six call sites in `App`.
///
/// What is lost with the signals is worth naming: there is no resize
/// notification (a host that can resize has to say so some other way), no
/// Ctrl-C interrupt (the key reaches the
/// app through stdin like any other, and the app's own bindings handle it),
/// and no suspend/resume, which has no meaning in a browser tab.
@MainActor
final class SignalManager {

    /// Never true: nothing outside the app can ask it to stop.
    var shouldShutdown: Bool { false }

    /// Never true — see the type's doc for how a resize would have to arrive.
    func consumeResizeFlag() -> Bool { false }

    /// Never anything: wasip1 has no job control.
    func consumeSuspendRequest() -> SuspendRequest? { nil }

    /// A no-op: there is no shell to suspend to.
    func requestSuspend() {}

    /// A no-op: nothing asks for one (``consumeSuspendRequest()``).
    func stopForSuspend(_ request: SuspendRequest) {}

    /// Never true: nothing can send a continue where nothing can stop.
    func consumeContinueFlag() -> Bool { false }

    /// A no-op: the suspend path it guards cannot run here.
    func expectSelfResume() {}

    /// A no-op: there is no foreground group to share signals with.
    func beginHandOff() {}

    /// A no-op, as ``beginHandOff()`` is.
    func endHandOff() {}

    /// A no-op. `wake` is unused because nothing here can wake the loop; stdin
    /// is the only event source, and the arrival notifier owns that.
    func install(wake: @escaping @MainActor @Sendable () -> Void) async {}

    /// A no-op, so the teardown path reads the same on every platform.
    func stop() {}
}

#endif
