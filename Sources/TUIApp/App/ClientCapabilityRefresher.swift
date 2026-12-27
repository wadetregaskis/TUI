//  🖥️ TUI — A Terminal UI framework for Swift
//  ClientCapabilityRefresher.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

@MainActor
internal final class ClientCapabilityRefresher {
    /// The last probe's answer; `nil` only before ``resolve()`` first seeds it.
    private(set) var current: ClientCapabilities?

    /// Whether ``refresh()`` does anything. Off tmux the answer cannot change,
    /// so refreshing is a no-op (`false` there), but for the classic Windows
    /// console, whose font can (``isRefreshable(tmux:program:)``).
    private let isRefreshable: Bool

    /// Whether the answer can change while the app runs: under tmux, where
    /// clients come and go, and in the classic Windows console, whose font
    /// the person can change from its window's menu
    /// (``TerminalClient/fontHasQuadrants(_:)``).
    nonisolated static func isRefreshable(tmux: Bool, program: TerminalClient.Program) -> Bool {
        tmux || program == .windowsConsole
    }

    /// Produces the answer, or `nil` when the question could not be asked (a
    /// wedged tmux, the probe's deadline). `nil` is NOT "no clients" — a failed
    /// probe keeps the previous answer rather than flipping the UI, because a
    /// single slow `list-clients` under load must not restyle every glyph on
    /// screen (and flip it back when the next probe succeeds). Blocking
    /// (bounded) — always run off the main actor by ``refresh()``;
    /// ``resolve()`` runs it inline exactly once, to seed.
    private let probe: @Sendable () -> ClientCapabilities?

    /// Backoff for re-asking after a reading that ``ClientCapabilities/mayImproveShortly``
    /// — long enough for an XTVERSION round trip, short enough that the user
    /// never watches the wrong glyphs settle. Injectable so tests don't wait.
    private let retryDelaysNanos: [UInt64]

    /// How many retries the CURRENT burst may still spend; refilled by every
    /// external ``refresh()`` (each real event earns a fresh budget), consumed
    /// by ``scheduleRetryIfWarranted()``. Bounded so a genuinely unknown
    /// silent terminal costs a fixed handful of probes, never a poll loop.
    private var retriesRemaining = 0

    /// Retry tasks currently sleeping toward their re-ask. Tracked separately
    /// from the coalescer because a sleeping retry has not requested a probe
    /// yet — without this, ``isIdleForTesting`` reads idle mid-burst.
    private var sleepingRetries = 0

    /// Runs (on the main actor) when a refresh lands a DIFFERENT answer than
    /// the one frames have been rendering with. The owner treats this as
    /// "every glyph on screen may be wrong": full invalidate + request render.
    private let onChange: @MainActor () -> Void

    /// Coalescing: at most one probe in flight; a request arriving mid-probe
    /// re-runs ONCE at completion. A burst of SIGWINCHes (a resize drag, an
    /// attach that also resizes) therefore costs one or two probes total, and
    /// the last probe always starts after the last request, so the final
    /// client set is never missed.
    private var coalescer = ProbeCoalescer()

    /// The probe an app's render loop asks with: the static allowlist off
    /// tmux, and tmux's combined answer about the clients attached under it
    /// and how it advances a cluster carrying U+FE0F
    /// (``TerminalHost/probeTmux()``), in a single subprocess.
    nonisolated static let probeHost: @Sendable () -> ClientCapabilities? = {
        guard TerminalHost.isTmux else { return nativeCapabilities(of: TerminalHost.program) }
        return TerminalHost.probeTmux().map(capabilities(from:))
    }

    /// Converts a combined tmux probe reading into ``ClientCapabilities``.
    nonisolated static func capabilities(from reading: TerminalHost.TmuxProbeReading) -> ClientCapabilities {
        var capabilities = TerminalHost.clientCapabilities(tmuxClients: reading.clients)
        capabilities.tmuxWidensVariationSelectors = reading.widensVariationSelectors
        return capabilities
    }

    /// tmux's answer, from its two questions: the clients attached, and its
    /// `variation-selector-always-wide`, asked only once the first has been
    /// answered.
    ///
    /// nil propagates ("could not ask; keep the previous answer") —
    /// deliberately NOT collapsed to false. Fail-closed is right when there is
    /// nothing better (the launch seed), but wrong for a refresh, where
    /// flipping every glyph on a transient probe failure is strictly worse
    /// than keeping a possibly-stale style. The option has no such failure: a
    /// tmux that does not answer it is taken to do what its version does.
    nonisolated static func probeTmux(
        clients: () -> [TerminalHost.TmuxClient]?, widensVariationSelectors: () -> Bool
    ) -> ClientCapabilities? {
        guard let clients = clients() else { return nil }
        var capabilities = TerminalHost.clientCapabilities(tmuxClients: clients)
        capabilities.tmuxWidensVariationSelectors = widensVariationSelectors()
        return capabilities
    }

    /// What `program` renders where nothing stands between it and the app,
    /// outside tmux: the static allowlists.
    nonisolated static func nativeCapabilities(of program: TerminalClient.Program) -> ClientCapabilities {
        // The chrome is the static allowlist, and skin tones are the writer's
        // per-host business (each native path strips or keeps them itself) —
        // `true` here means "don't ALSO strip". Likewise the progress bar:
        // nothing between the app and the terminal holds it back, and whether
        // the terminal draws one is the table's question
        // (`RenderLoop.sendsProgressReports`). The font is the console's own
        // answer in the classic Windows console, which can change while the
        // app runs.
        ClientCapabilities(
            emojiChrome: TerminalHost.supportsEmojiChrome(for: program),
            skinTonesSafe: true,
            blockElementsFillTheLine: TerminalHost.blockElementsFillTheLine(for: program),
            cornerTrianglesFillTheCell: TerminalHost.cornerTrianglesFillTheCell(for: program),
            fontHasQuadrants: TerminalClient.fontHasQuadrants(program),
            glyphStandIns: TerminalClient.glyphStandIns(program),
            drawsProgressBars: true,
            mayImproveShortly: false)
    }

    init(
        isRefreshable: Bool,
        probe: @escaping @Sendable () -> ClientCapabilities?,
        onChange: @escaping @MainActor () -> Void,
        retryDelaysNanos: [UInt64] = [250_000_000, 500_000_000, 1_000_000_000]
    ) {
        self.isRefreshable = isRefreshable
        self.probe = probe
        self.onChange = onChange
        self.retryDelaysNanos = retryDelaysNanos
    }

    /// Whether no probe is in flight, queued, or sleeping toward a retry — the
    /// moment a test can assert the refresher's state without racing a pending
    /// completion.
    var isIdleForTesting: Bool { coalescer.isIdle && sleepingRetries == 0 }

    /// Seeds the current answer from a reading already taken at launch,
    /// without running ``probe`` synchronously on the first frame.
    @discardableResult
    func seed(_ reading: ClientCapabilities?) -> ClientCapabilities {
        if let current { return current }
        // At launch there is no previous answer to keep, so a failed seed probe
        // falls to the safe answers — no chrome, strip tones, no progress bar
        // seen (so the app draws its own) — the same fail-closed answer the
        // probe layer gives for an unreachable tmux.
        let seeded =
            reading
            ?? ClientCapabilities(
                emojiChrome: false, skinTonesSafe: false, blockElementsFillTheLine: false,
                cornerTrianglesFillTheCell: false, drawsProgressBars: false, mayImproveShortly: false)
        current = seeded
        if isRefreshable, reading?.mayImproveShortly == true {
            retriesRemaining = retryDelaysNanos.count
            scheduleRetryIfWarranted()
        }
        return seeded
    }

    /// The current answer, seeding it synchronously on the very first call
    /// when ``seed(_:)`` has not already populated it.
    ///
    /// The one inline probe means the app never draws its first frame with a
    /// guessed answer and then visibly corrects it at launch; every later call
    /// is a pure cache read, and only ``refresh()`` — off the render path —
    /// ever probes again.
    func resolve() -> ClientCapabilities {
        if let current { return current }
        return seed(probe())
    }

    /// Re-probes asynchronously; frames keep rendering with ``current`` while
    /// the probe is in flight, and `onChange` fires if the landed answer
    /// differs. No-op when the answer cannot change (off tmux, but for the
    /// classic Windows console).
    func refresh() {
        guard isRefreshable else { return }
        retriesRemaining = retryDelaysNanos.count
        guard coalescer.requestProbe() else { return }
        startProbe()
    }

    /// Launches one background probe. Only ever called with the coalescer's
    /// consent (`requestProbe()` / `probeCompleted()` returned true).
    private func startProbe() {
        let probe = self.probe
        Task.detached(priority: .utility) { [weak self] in
            // Blocking work (bounded ~250ms worst case, ~3ms typical) on a
            // cooperative-pool thread: acceptable because probes only run when
            // tmux reports an actual client change or the terminal resizes.
            let answer = probe()
            await self?.apply(answer)
        }
    }

    /// Completion of a background probe, back on the main actor. A `nil`
    /// reading (the probe failed) changes nothing: the previous answer stands.
    private func apply(_ reading: ClientCapabilities?) {
        if let reading {
            // The retry hint is bookkeeping, not appearance: only a change to
            // what the screen should DRAW warrants the full invalidate.
            let drawsDifferently =
                reading.emojiChrome != current?.emojiChrome
                || reading.skinTonesSafe != current?.skinTonesSafe
                || reading.blockElementsFillTheLine != current?.blockElementsFillTheLine
                || reading.cornerTrianglesFillTheCell != current?.cornerTrianglesFillTheCell
                || reading.fontHasQuadrants != current?.fontHasQuadrants
                || reading.glyphStandIns != current?.glyphStandIns
                || reading.tmuxWidensVariationSelectors != current?.tmuxWidensVariationSelectors
                // An app draws its own progress where the terminal shows none
                // (`\.terminalFeatures`).
                || reading.drawsProgressBars != current?.drawsProgressBars
            current = reading
            if drawsDifferently {
                onChange()
            }
        }
        if coalescer.probeCompleted() {
            startProbe()
        } else if reading?.mayImproveShortly == true {
            scheduleRetryIfWarranted()
        }
    }

    /// Re-asks after a short delay when the last reading said it might improve
    /// — the XTVERSION race — spending one unit of the bounded retry budget.
    /// The delayed re-ask goes through the coalescer like any other request, so
    /// it folds into a probe a real event started in the meantime.
    private func scheduleRetryIfWarranted() {
        guard retriesRemaining > 0 else { return }
        let delay = retryDelaysNanos[retryDelaysNanos.count - retriesRemaining]
        retriesRemaining -= 1
        sleepingRetries += 1
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard let self else { return }
            self.sleepingRetries -= 1
            guard self.coalescer.requestProbe() else { return }
            self.startProbe()
        }
    }
}

/// The at-most-one-in-flight, re-run-once-if-asked-again rule, as a pure state
/// machine so it is testable without tasks or forks.
internal struct ProbeCoalescer {
    private var inFlight = false
    private var again = false

    /// Whether nothing is running or queued.
    var isIdle: Bool { !inFlight && !again }

    /// A refresh was requested. Returns whether the caller should start a
    /// probe now; if one is already running, the request is remembered instead
    /// (the running probe may have sampled the world before this request's
    /// cause happened, so it cannot satisfy it).
    mutating func requestProbe() -> Bool {
        if inFlight {
            again = true
            return false
        }
        inFlight = true
        return true
    }

    /// The in-flight probe finished. Returns whether the caller should start
    /// another (a request arrived mid-probe). When it does, the new probe is
    /// already accounted in-flight — no `requestProbe()` call needed.
    mutating func probeCompleted() -> Bool {
        if again {
            again = false
            return true  // inFlight stays true for the follow-up probe
        }
        inFlight = false
        return false
    }
}

/// Installs tmux's client-change and theme-change hooks off the main actor
/// after the first frame, triggers one capability refresh once they are in
/// place (so a client that attached between the startup probe and hook
/// installation is not missed), and guarantees teardown removes any hooks
/// that were installed — even if the app quits while installation is still
/// in flight.
@MainActor
internal final class TmuxHookInstaller {
    private let install: @Sendable () -> Void
    private let remove: @Sendable () -> Void
    private let onInstalled: @MainActor () -> Void
    private var installTask: Task<Bool, Never>?
    private var stopped = false

    init(
        install: @escaping @Sendable () -> Void = TerminalHost.installTmuxHooks,
        remove: @escaping @Sendable () -> Void = TerminalHost.removeTmuxHooks,
        onInstalled: @escaping @MainActor () -> Void
    ) {
        self.install = install
        self.remove = remove
        self.onInstalled = onInstalled
    }

    /// Starts installing hooks off the main actor.
    func start() {
        guard !stopped, installTask == nil else { return }
        let install = self.install
        installTask = Task.detached(priority: .utility) { [weak self] in
            if Task.isCancelled { return false }
            install()
            await self?.didFinishInstalling()
            return true
        }
    }

    private func didFinishInstalling() {
        guard !stopped else { return }
        onInstalled()
    }

    /// Cancels installation if it has not yet started; otherwise awaits its
    /// completion and removes the hooks so a quit mid-install never leaks them.
    func stopAndRemove() async {
        stopped = true
        guard let task = installTask else { return }
        installTask = nil
        task.cancel()
        let didInstall = await task.value
        if didInstall {
            remove()
        }
    }
}
