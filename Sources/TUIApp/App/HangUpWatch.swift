//  🖥️ TUI — A Terminal UI framework for Swift
//  HangUpWatch.swift
//
//  The terminal closing (`SIGHUP`), taken as a quit, so what an app does as it
//  ends is still done.
//
//  Created by Wade Tregaskis
//  License: MIT

// Windows has the console's `CTRL_CLOSE_EVENT` instead
// (SignalManager+Windows.swift), and wasip1 no signals.
#if !canImport(WASILibc) && !os(Windows)

import Dispatch
import Synchronization

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#endif

/// Watches for `SIGHUP`, which the system sends when the terminal's window is
/// closed or its connection drops, and asks for an orderly end.
///
/// Three things set it apart from ``SignalManager``'s other signals:
///
/// - **It is taken only where nothing else has it.** An app's own handler, and
///   the `SIG_IGN` that `nohup` starts a program with, stay as they are.
/// - **It often comes twice**, from the system and from the shell, which passes
///   on its own. The second may land once the run loop is gone and the app is
///   still saving, so after a hang-up the signal stays ignored
///   (``stop()``) until the process ends.
/// - **Nobody is left to stop an app that hangs.** `SIGTERM` leaves a hung app
///   to whoever sent it; here the terminal, and ⌃\\ with it, has gone. So the
///   signal is read on a queue of its own, and where the main actor does not
///   answer within the patience it is given, the process ends as it would have
///   without this (`FatalSignalTerminalRestore.hangUpNow()`).
@MainActor
final class HangUpWatch {
    /// How long the main actor has to answer before the process is ended.
    nonisolated static let patience: DispatchTimeInterval = .seconds(10)

    private let source: any DispatchSourceSignal
    /// The action to put back: `SIG_DFL`, or `FatalSignalTerminalRestore`'s.
    private let previous: SignalManager.SavedSignalAction
    /// Whether the terminal has closed.
    private(set) var hasHungUp = false

    #if os(Linux)
        // CI, 2026-12-29: a second watch in a process was ended by its signal.
        // `_dispatch_muxnote_create` in swift-corelibs-libdispatch's
        // `event_epoll.c` keeps `signals_with_unotes` for this.
        /// libdispatch's own action for the signal, once it has set it.
        ///
        /// A source hears nothing without it, and libdispatch sets it for the
        /// first source on a signal in the process and never again. ``stop()``
        /// takes it away, so the next watch puts it back itself. The process's,
        /// as a signal's action is.
        nonisolated private static let dispatchAction = Mutex<SignalManager.SavedSignalAction?>(nil)
    #endif

    /// Whether the main actor has answered one hang-up.
    private final class Answer: Sendable {
        let given = Atomic(false)
    }

    /// Starts watching, or returns `nil` where the app or `nohup` has the signal.
    ///
    /// - Parameters:
    ///   - armed: Called once the source is armed, on a queue of its own.
    ///   - patience: How long the main actor has to answer.
    ///   - end: What ends a process whose main actor does not answer.
    ///   - hungUp: Called on the main actor for each hang-up.
    init?(
        armed: @escaping @Sendable () -> Void,
        patience: DispatchTimeInterval = HangUpWatch.patience,
        end: @escaping @Sendable () -> Void = { FatalSignalTerminalRestore.hangUpNow() },
        hungUp: @escaping @MainActor @Sendable () -> Void
    ) {
        var current = sigaction()
        guard unsafe sigaction(SIGHUP, nil, &current) == 0,
            FatalSignalTerminalRestore.endsTheProcess(current)
        else { return nil }
        previous = SignalManager.SavedSignalAction(number: SIGHUP, action: current)
        // Only on Darwin: see `SignalManager.register(_:kind:barrier:)`.
        #if os(Linux)
            if var action = Self.dispatchAction.withLock({ $0 })?.action {
                _ = unsafe sigaction(SIGHUP, &action, nil)
            }
        #else
            signal(SIGHUP, SIG_IGN)
        #endif
        let queue = DispatchQueue.global(qos: .userInitiated)
        source = DispatchSource.makeSignalSource(signal: SIGHUP, queue: queue)
        source.setRegistrationHandler { @Sendable in
            #if os(Linux)
                Self.noteDispatchAction()
            #endif
            armed()
        }
        source.setEventHandler { @Sendable [weak self] in
            let answer = Answer()
            DispatchQueue.main.async {
                answer.given.store(true, ordering: .releasing)
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.hasHungUp = true
                    hungUp()
                }
            }
            queue.asyncAfter(deadline: .now() + patience) {
                if !answer.given.load(ordering: .acquiring) { end() }
            }
        }
        source.resume()
    }

    #if os(Linux)
        /// Keeps libdispatch's action for the signal, the first time a source is
        /// armed, for the watches after this one (``dispatchAction``).
        nonisolated private static func noteDispatchAction() {
            dispatchAction.withLock { kept in
                guard kept == nil else { return }
                var current = sigaction()
                guard unsafe sigaction(SIGHUP, nil, &current) == 0,
                    !FatalSignalTerminalRestore.endsTheProcess(current)
                else { return }
                kept = SignalManager.SavedSignalAction(number: SIGHUP, action: current)
            }
        }
    #endif

    /// Stops watching. After a hang-up the signal is left ignored, so a second
    /// one cannot cut short what the app does after its run; otherwise its
    /// action is put back.
    func stop() {
        source.cancel()
        if hasHungUp {
            signal(SIGHUP, SIG_IGN)
        } else {
            var action = previous.action
            _ = unsafe sigaction(SIGHUP, &action, nil)
        }
    }
}

#endif
