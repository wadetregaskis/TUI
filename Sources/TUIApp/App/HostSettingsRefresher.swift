//  🖥️ TUI — A Terminal UI framework for Swift
//  HostSettingsRefresher.swift
//
//  The host's own settings — its accessibility settings, Reduce Motion among
//  them — counted where TUI is sure the user is at this machine (refusal
//  review O1): asked off the main actor at launch and again whenever the
//  terminal regains the focus.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import TUIFoundation
import TUITerminalHost

/// What TUI reads from the machine the app runs on, where the user is
/// provably at it (``HostSettingsRefresher``).
struct HostSettings: Equatable, Sendable {
    /// The host's accessibility settings: Reduce Motion and its three siblings.
    var accessibility: AccessibilityPreferences = []

    // Owner's ruling B82: the host's spring-loading delay is read.
    /// The host's spring-loading delay, where it states one.
    var springLoadingDelay: Duration?

    /// The host's double-click speed and text cursor blink, where it states them.
    var inputTimings = HostInputTimings()

    /// Whether this reading asks for anything a host left at its defaults
    /// does not: what decides whether the session's locality is worth asking.
    /// Windows's own defaults (a 500 ms double-click, a 530 ms blink) differ
    /// from TUI's, so a Windows host always asks.
    var asksForAnything: Bool {
        !accessibility.isEmpty || (springLoadingDelay.map { $0 != EnvironmentValues().springLoadingDelay } ?? false)
            || (inputTimings.doubleClickInterval.map { $0 != MouseEventDispatcher.standardMultiClickWindow } ?? false)
            || (inputTimings.textCursorBlinkHalf.map { $0 != CursorTimer.standardBlinkHalf } ?? false)
            || inputTimings.textCursorBlinks == false
    }

    /// Reads the machine's own settings without checking session locality.
    /// On macOS and Windows this makes only in-process OS calls (no
    /// subprocesses); on Linux it runs `gsettings`.
    nonisolated static func readRaw() -> Self {
        Self(
            accessibility: TerminalClient.hostAccessibility() ?? [],
            springLoadingDelay: TerminalClient.hostSpringLoadingDelay(),
            inputTimings: TerminalClient.hostInputTimings())
    }

    /// Keeps `raw` only where it asks for anything non-default and `isLocal()`
    /// confirms the user is at this machine.
    nonisolated static func resolveLocal(
        _ raw: Self,
        isLocal: () -> Bool = { SessionLocality.isLocal() }
    ) -> Self {
        guard raw.asksForAnything, isLocal() else { return Self() }
        return raw
    }
}

/// Keeps the host's settings current for the app runner, which hands them to
/// its render loop to add to the user's at the root
/// (``ViewPreferenceOverrides/host``).
///
/// Started before the terminal's startup questions (``StartupProbe``) so
/// platforms whose read spawns no subprocess (macOS, Windows) have the answer
/// before the first frame — avoiding a late `viewPreferenceOverrides.host`
/// write that bumps `settingsGeneration`, empties the render cache, and draws
/// a second cold frame. Re-asked whenever the terminal regains the focus: the
/// user may have been in System Settings meanwhile. Each reading is blocking
/// (a `gsettings` call on Linux, a tmux one inside tmux), so it runs off the
/// main actor, and readings coalesce as the capability refresher's do: at most
/// one in flight, and a request made while it runs re-reads once when it ends.
@MainActor
internal final class HostSettingsRefresher {
    /// Reads the raw host settings off the main actor while
    /// `terminal.askingAtLaunch` blocks on the terminal.
    struct StartupProbe: Sendable {
        private final class Box: Sendable {
            let completed = Mutex<HostSettings?>(nil)
        }

        private let box = Box()
        private let task: Task<HostSettings, Never>

        init(readRaw: @escaping @Sendable () -> HostSettings = HostSettings.readRaw) {
            let box = self.box
            self.task = Task.detached(priority: .utility) {
                let raw = readRaw()
                box.completed.withLock { $0 = raw }
                return raw
            }
        }

        /// The completed reading if it has already finished, without blocking.
        nonisolated func takeIfReady() -> HostSettings? {
            box.completed.withLock { $0 }
        }

        /// Waits for the raw reading to finish. Used on macOS and Windows
        /// where `readRaw()` starts no subprocess and overlaps with
        /// `terminal.askingAtLaunch`.
        func awaitResult() async -> HostSettings {
            if let ready = takeIfReady() { return ready }
            return await task.value
        }

        /// Resolves the startup probe before the first frame where doing so is
        /// free: on macOS and Windows `readRaw()` spawns no subprocess and has
        /// been overlapping `terminal.askingAtLaunch`, so awaiting it costs
        /// nothing; on Linux (`gsettings`) it is taken only if already done,
        /// returning `nil` so it lands asynchronously without delaying frame 1.
        func resolveBeforeFirstFrame(tmuxClients: [TerminalHost.TmuxClient]?) async -> HostSettings? {
            let raw: HostSettings?
            #if os(macOS) || os(Windows)
            raw = await awaitResult()
            #else
            raw = takeIfReady()
            #endif
            guard let raw else { return nil }
            return HostSettings.resolveLocal(raw) {
                TerminalHost.isTmux
                    ? TerminalHost.isLocalSession(tmuxClients: tmuxClients)
                    : SessionLocality.isLocal()
            }
        }
    }

    /// The last reading: seeded from the startup probe when ready before the
    /// first frame, otherwise empty until the first reading lands.
    private(set) var settings: HostSettings

    /// Produces a reading. Blocking (bounded); always run off the main actor.
    private let read: @Sendable () -> HostSettings

    /// Runs, on the main actor, when a reading differs from the last.
    private let onChange: @MainActor (HostSettings) -> Void

    private var coalescer = ProbeCoalescer()

    init(
        initial: HostSettings = HostSettings(),
        read: @escaping @Sendable () -> HostSettings = HostSettingsRefresher.readHost,
        onChange: @escaping @MainActor (HostSettings) -> Void
    ) {
        self.settings = initial
        self.read = read
        self.onChange = onChange
    }

    /// Whether no reading is in flight or queued, for a test to wait on.
    var isIdleForTesting: Bool { coalescer.isIdle }

    /// Resolves `probe` before the first frame where free (seeding `overrides`
    /// so host settings do not land late and clear the render cache on frame 2),
    /// and returns a refresher wired to adopt `probe` asynchronously when it is
    /// still running (e.g. `gsettings` on Linux).
    static func start(
        for overrides: ViewPreferenceOverrides,
        probe: StartupProbe,
        tmuxClients: [TerminalHost.TmuxClient]?,
        onChange: @escaping @MainActor (HostSettings) -> Void
    ) async -> HostSettingsRefresher {
        let initial = await probe.resolveBeforeFirstFrame(tmuxClients: tmuxClients)
        if let initial, initial != overrides.host {
            overrides.host = initial
        }
        let refresher = HostSettingsRefresher(initial: initial ?? HostSettings(), onChange: onChange)
        if initial == nil {
            refresher.adopt(probe) {
                TerminalHost.isTmux
                    ? TerminalHost.isLocalSession(tmuxClients: tmuxClients)
                    : SessionLocality.isLocal()
            }
        }
        return refresher
    }

    /// Adopts an in-flight ``StartupProbe`` that had not finished before the
    /// first frame (e.g. `gsettings` on Linux), applying its result once it
    /// lands without spawning a second read.
    func adopt(
        _ probe: StartupProbe,
        isLocal: @escaping @Sendable () -> Bool = { SessionLocality.isLocal() }
    ) {
        guard coalescer.requestProbe() else { return }
        Task.detached(priority: .utility) { [weak self] in
            let raw = await probe.awaitResult()
            let resolved = HostSettings.resolveLocal(raw, isLocal: isLocal)
            await self?.apply(resolved)
        }
    }

    /// Reads the host's settings again, off the main actor.
    func refresh() {
        guard coalescer.requestProbe() else { return }
        startReading()
    }

    private func startReading() {
        let read = self.read
        Task.detached(priority: .utility) { [weak self] in
            let settings = read()
            await self?.apply(settings)
        }
    }

    private func apply(_ read: HostSettings) {
        if read != settings {
            settings = read
            onChange(read)
        }
        if coalescer.probeCompleted() {
            startReading()
        }
    }

    /// The host's settings, counted only where the session is provably local
    /// (``SessionLocality/isLocal()``): over ssh they would be the server's,
    /// and say nothing about the person at the keyboard. The host is asked
    /// first, so where it asks for nothing — most machines — the locality test,
    /// a tmux subprocess inside tmux, is not run. A wrong "local" can only add
    /// a preference.
    nonisolated static func readHost() -> HostSettings {
        HostSettings.resolveLocal(HostSettings.readRaw())
    }
}
