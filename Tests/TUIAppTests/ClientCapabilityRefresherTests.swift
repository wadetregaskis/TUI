//  🖥️ TUI — A Terminal UI framework for Swift
//  ClientCapabilityRefresherTests.swift
//
//  The async, coalesced re-probe that keeps the emoji-chrome answer current
//  without ever blocking the render path — the receiving end of the tmux
//  client-change hooks (see TmuxClientChangeHookTests).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITestSupport

/// A mutable reference cell for test doubles. A `@Sendable` probe closure captures
/// the cell — a stable reference — and reads `value` on each call, while the test
/// mutates it between calls to simulate the world changing. This avoids the
/// "mutated after capture by sendable closure" warning a directly-captured `var`
/// draws. Unchecked because the suite drives it entirely on the main actor, with no
/// real concurrency (same rationale as this file's other `@unchecked Sendable` sinks).
private final class Mutable<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
}

@Suite("probe coalescer")
struct ProbeCoalescerTests {
    @Test("Idle → request starts a probe; further requests fold into one re-run")
    func coalescesBursts() {
        var coalescer = ProbeCoalescer()
        // First request starts.
        #expect(coalescer.requestProbe() == true)
        // A burst while in flight starts nothing…
        let burst = [coalescer.requestProbe(), coalescer.requestProbe(), coalescer.requestProbe()]
        #expect(burst == [false, false, false] as [Bool])
        // …but completion re-runs exactly once (the running probe may have
        // sampled the world before the burst's cause happened).
        #expect(coalescer.probeCompleted() == true)
        // The re-run's completion, with no further requests, stops.
        #expect(coalescer.probeCompleted() == false)
        // And the coalescer is idle again: a new request starts a new probe.
        #expect(coalescer.isIdle)
        #expect(coalescer.requestProbe() == true)
    }

    @Test("A quiet probe completes without a re-run")
    func quietProbe() {
        var coalescer = ProbeCoalescer()
        #expect(coalescer.requestProbe() == true)
        #expect(coalescer.probeCompleted() == false)
        #expect(coalescer.requestProbe() == true)
    }
}

@Suite("emoji-chrome refresher")
@MainActor
struct ClientCapabilityRefresherTests {
    /// A settled reading: no retry implied. (Skin tones follow the chrome bit
    /// in these tests — the refresher treats the struct opaquely.)
    nonisolated private static func settled(_ supported: Bool) -> ClientCapabilities {
        ClientCapabilities(
            emojiChrome: supported, skinTonesSafe: supported, blockElementsFillTheLine: supported, cornerTrianglesFillTheCell: supported,
            drawsProgressBars: supported, mayImproveShortly: false)
    }

    @Test("resolve() seeds once and is a pure cache read after")
    func resolveSeedsOnce() {
        nonisolated(unsafe) var probes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: false,
            probe: {
                unsafe probes += 1
                return Self.settled(true)
            },
            onChange: {})
        #expect(refresher.resolve().emojiChrome)
        #expect(refresher.resolve().emojiChrome)
        #expect(refresher.resolve().emojiChrome)
        unsafe #expect(probes == 1, "only the first resolve may probe")
    }

    @Test("refresh() is a no-op when the answer cannot change (off tmux)")
    func refreshInertWhenNotRefreshable() async {
        nonisolated(unsafe) var probes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: false,
            probe: {
                unsafe probes += 1
                return Self.settled(true)
            },
            onChange: {})
        _ = refresher.resolve()
        refresher.refresh()
        refresher.refresh()
        // Give any (wrongly) spawned task a chance to run before asserting: a
        // budget, sound for an assertion that something did NOT happen.
        await settle(until: { refresher.isIdleForTesting })
        await yieldToSpawnedWork()
        unsafe #expect(probes == 1, "off tmux, refresh must never probe")
    }

    @Test("A landed refresh that changes the answer fires onChange; a same answer doesn't")
    func onChangeFiresOnlyOnChange() async throws {
        let answer = Mutable(false)
        nonisolated(unsafe) var changes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: { Self.settled(answer.value) },
            onChange: { unsafe changes += 1 })
        #expect(refresher.resolve().emojiChrome == false)  // seeded with false

        // Same answer: no onChange.
        refresher.refresh()
        try await waitUntilSettled(refresher)
        unsafe #expect(changes == 0, "an unchanged answer must not invalidate the screen")
        #expect(refresher.resolve().emojiChrome == false)

        // Changed answer: exactly one onChange, and resolve() serves the new value.
        answer.value = true
        refresher.refresh()
        try await waitUntilSettled(refresher)
        unsafe #expect(changes == 1, "a changed answer must invalidate exactly once")
        #expect(refresher.resolve().emojiChrome, "frames after the change draw the new answer")
    }

    @Test("A change of whether the terminal shows progress bars alone fires onChange")
    func progressBarChangeFiresOnChange() async throws {
        let answer = Mutable(true)
        nonisolated(unsafe) var changes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: {
                ClientCapabilities(
                    emojiChrome: true, skinTonesSafe: true, blockElementsFillTheLine: true, cornerTrianglesFillTheCell: true,
                    drawsProgressBars: answer.value, mayImproveShortly: false)
            },
            onChange: { unsafe changes += 1 })
        #expect(refresher.resolve().drawsProgressBars)
        answer.value = false
        refresher.refresh()
        try await waitUntilSettled(refresher)
        unsafe #expect(changes == 1)
    }

    @Test("A change of font alone, its quadrants come or gone, fires onChange")
    func fontChangeFiresOnChange() async throws {
        let hasQuadrants = Mutable(false)
        nonisolated(unsafe) var changes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: {
                ClientCapabilities(
                    emojiChrome: false, skinTonesSafe: true, blockElementsFillTheLine: true,
                    cornerTrianglesFillTheCell: false, fontHasQuadrants: hasQuadrants.value, drawsProgressBars: true,
                    mayImproveShortly: false)
            },
            onChange: { unsafe changes += 1 })
        #expect(refresher.resolve().fontHasQuadrants == false)
        hasQuadrants.value = true  // the person chose Cascadia Mono
        refresher.refresh()
        try await waitUntilSettled(refresher)
        unsafe #expect(changes == 1, "a font with the quadrants redraws every shape")
        #expect(refresher.resolve().fontHasQuadrants)
    }

    @Test("A font change that brings other stand-ins redraws the screen")
    func standInChangeFiresOnChange() async throws {
        let standIns = Mutable<[Character: Character]>(["\u{25B6}": "\u{25BA}"])
        nonisolated(unsafe) var changes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: {
                ClientCapabilities(
                    emojiChrome: false, skinTonesSafe: true, blockElementsFillTheLine: true,
                    cornerTrianglesFillTheCell: false, glyphStandIns: standIns.value, drawsProgressBars: true,
                    mayImproveShortly: false)
            },
            onChange: { unsafe changes += 1 })
        #expect(refresher.resolve().glyphStandIns == ["\u{25B6}": "\u{25BA}"] as [Character: Character])
        standIns.value = [:]  // the person chose Cascadia Mono, which has ▶
        refresher.refresh()
        try await waitUntilSettled(refresher)
        unsafe #expect(changes == 1, "the glyphs sent for ▶ change on every row that has one")
        #expect(refresher.resolve().glyphStandIns.isEmpty)
    }

    @Test("The answer is re-asked under tmux and in the classic Windows console, and nowhere else")
    func refreshableHosts() {
        #expect(ClientCapabilityRefresher.isRefreshable(tmux: true, program: .tmux))
        #expect(ClientCapabilityRefresher.isRefreshable(tmux: false, program: .windowsConsole))
        #expect(!ClientCapabilityRefresher.isRefreshable(tmux: false, program: .windowsTerminal))
        #expect(!ClientCapabilityRefresher.isRefreshable(tmux: false, program: .appleTerminal))
    }

    @Test("Every host but the classic Windows console is taken to have the quadrants")
    func quadrantsByHost() {
        for program in [TerminalClient.Program.appleTerminal, .iTerm2, .ghostty, .warp, .windowsTerminal, .tmux] {
            #expect(TerminalClient.fontHasQuadrants(program), "\(program)")
        }
        #if !os(Windows)
        // Off Windows there is no console to ask.
        #expect(TerminalClient.fontHasQuadrants(.windowsConsole))
        #endif
    }

    @Test("A FAILED refresh probe keeps the previous answer — no flip, no onChange")
    func failedProbeKeepsLastAnswer() async throws {
        // The failure this guards: a transient probe failure (a slow tmux under
        // load hitting the deadline) used to read as "no clients" and flip the
        // chrome off — restyling every glyph on screen — then flip it back when
        // the next probe succeeded. nil means "could not ask", and the previous
        // answer stands.
        let answer = Mutable<Bool?>(true)
        nonisolated(unsafe) var changes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: { answer.value.map(Self.settled) },
            onChange: { unsafe changes += 1 })
        #expect(refresher.resolve().emojiChrome)

        answer.value = nil  // tmux went quiet
        refresher.refresh()
        try await waitUntilSettled(refresher)
        unsafe #expect(changes == 0, "a failed probe must not restyle the screen")
        #expect(refresher.resolve().emojiChrome, "the previous answer stands")

        answer.value = false  // a real answer again: now it may flip
        refresher.refresh()
        try await waitUntilSettled(refresher)
        unsafe #expect(changes == 1)
        #expect(refresher.resolve().emojiChrome == false)
    }

    @Test("A failed SEED probe falls to the safe glyphs")
    func failedSeedFailsClosed() {
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true, probe: { nil }, onChange: {})
        // At launch there is no previous answer to keep: no chrome, strip tones.
        let seeded = refresher.resolve()
        #expect(seeded.emojiChrome == false)
        #expect(seeded.skinTonesSafe == false)
    }

    @Test("An ambiguous reading retries and picks up the late XTVERSION reply")
    func ambiguousReadingRetries() async throws {
        // The measured race this covers: the client-attached hook fires before
        // the client's XTVERSION reply arrives, so the probe sees a silent,
        // unidentified client (supported: false, mayImproveShortly: true). A
        // moment later the reply lands; the bounded retry must pick it up with
        // NO further external event — there is none coming.
        let reading = Mutable(ClientCapabilities(
            emojiChrome: false, skinTonesSafe: false, blockElementsFillTheLine: false, cornerTrianglesFillTheCell: false,
            drawsProgressBars: false, mayImproveShortly: true))
        nonisolated(unsafe) var changes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: { reading.value },
            onChange: { unsafe changes += 1 },
            retryDelaysNanos: [5_000_000, 5_000_000, 5_000_000])
        #expect(refresher.resolve().emojiChrome == false)

        reading.value = Self.settled(true)  // the XTVERSION reply "arrives"
        try await waitUntilSettled(refresher)
        unsafe #expect(changes == 1, "the retry must land the improved answer unprompted")
        #expect(refresher.resolve().emojiChrome)
    }

    @Test("Retries are bounded: a genuinely unknown silent client stops probing")
    func retriesAreBounded() async throws {
        nonisolated(unsafe) var probes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: {
                unsafe probes += 1
                return ClientCapabilities(
                    emojiChrome: false, skinTonesSafe: false, blockElementsFillTheLine: false, cornerTrianglesFillTheCell: false,
            drawsProgressBars: false, mayImproveShortly: true)
            },
            onChange: {},
            retryDelaysNanos: [5_000_000, 5_000_000, 5_000_000])
        _ = refresher.resolve()
        try await waitUntilSettled(refresher)
        // The seed plus at most the full retry budget — never a poll loop.
        unsafe #expect(probes <= 4, "retries must burn out, got \(probes) probes")
        let probesAfterSettling = unsafe probes
        // Idle means no retry is sleeping, so nothing is left to probe: a
        // budget is enough to catch a probe that came anyway.
        await yieldToSpawnedWork()
        unsafe #expect(probes == probesAfterSettling, "no probes after the budget is spent")
    }

    @Test("A settled false does not retry")
    func settledFalseDoesNotRetry() async throws {
        // A detached session ([] clients) is a REAL false — no reply is coming,
        // so no retry is warranted.
        nonisolated(unsafe) var probes = 0
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: {
                unsafe probes += 1
                return Self.settled(false)
            },
            onChange: {},
            retryDelaysNanos: [5_000_000])
        _ = refresher.resolve()
        refresher.refresh()
        try await waitUntilSettled(refresher)
        await yieldToSpawnedWork()
        unsafe #expect(probes == 2, "seed + one refresh, no retries, got \(probes)")
    }

    /// Polls until the refresher's in-flight probe (and any coalesced re-run)
    /// has landed. The probe hops through a detached task, so tests must wait
    /// for the main-actor completion rather than assert immediately.
    private func waitUntilSettled(_ refresher: ClientCapabilityRefresher) async throws {
        await settle(until: { refresher.isIdleForTesting })
    }
}

@Suite("environment snapshot")
@MainActor
struct EnvironmentSnapshotTests {
    @Test("A resolved-chrome change invalidates the render cache (snapshot inequality)")
    func chromeChangeChangesSnapshot() {
        // The failure this guards, observed live: iTerm2 attached to a running
        // app, the emoji-chrome answer flipped, the full-screen repaint ran —
        // and the toggles still drew ■/□, because EquatableView/ForEach-memoized
        // subtrees served their cached buffers. RenderLoop clears that cache
        // when this snapshot differs between frames, so the resolved style MUST
        // participate: without it, rows the user touches re-render in the new
        // style while untouched rows keep the old one — a mixed-style screen.
        var environment = EnvironmentValues()
        environment.resolvedAutomaticToggleCharacterSet = .automatic(emojiChrome: false)
        let before = EnvironmentSnapshot(from: environment)
        environment.resolvedAutomaticToggleCharacterSet = .automatic(emojiChrome: true)
        let after = EnvironmentSnapshot(from: environment)
        #expect(before != after, "a chrome flip must clear the render cache")
    }

    @Test("An unchanged environment produces an equal snapshot (cache is kept)")
    func unchangedEnvironmentKeepsCache() {
        let first = EnvironmentSnapshot(from: EnvironmentValues())
        let second = EnvironmentSnapshot(from: EnvironmentValues())
        #expect(first == second)
    }

    /// A language switch re-renders, but memoized subtrees compare by VALUE
    /// and localization keys don't change with the language — so the locale
    /// must participate, or every memoized row keeps serving the OLD
    /// language's buffers (the same mixed-screen class the chrome field
    /// guards against).
    @Test("A locale change invalidates the render cache (snapshot inequality)")
    func localeChangeChangesSnapshot() {
        var environment = EnvironmentValues()
        environment.locale = Locale(identifier: "en")
        let before = EnvironmentSnapshot(from: environment)
        environment.locale = Locale(identifier: "fr")
        let after = EnvironmentSnapshot(from: environment)
        #expect(before != after, "a language switch must clear the render cache")
    }

    /// Under tmux whether the person sees the progress bar changes as clients
    /// attach and detach, with no view value changing, so a memoized view that
    /// drew its own progress (or did not) would go on doing so as before.
    @Test("A change of what the terminal shows invalidates the render cache (snapshot inequality)")
    func terminalFeaturesChangeChangesSnapshot() {
        var environment = EnvironmentValues()
        environment.terminalFeatures = TerminalFeatures(showsProgress: true, postsNotifications: false)
        let before = EnvironmentSnapshot(from: environment)
        environment.terminalFeatures = TerminalFeatures(showsProgress: false, postsNotifications: false)
        let after = EnvironmentSnapshot(from: environment)
        #expect(before != after, "a client that draws no bar attaching must clear the render cache")
    }

    /// What the terminal can do changes mid-run too — a key shows Option is
    /// sent as Meta — with no view value changing, so a memoized view that
    /// said the terminal lacked it would go on saying so.
    @Test("A change of what the terminal can do invalidates the render cache (snapshot inequality)")
    func terminalCapabilitiesChangeChangesSnapshot() {
        var environment = EnvironmentValues()
        let before = EnvironmentSnapshot(from: environment)
        environment.terminalCapabilities = TerminalCapabilities.nothingKnown.settling(.optionAsMeta, as: .supported, by: .queried)
        let after = EnvironmentSnapshot(from: environment)
        #expect(before != after, "a feature learnt must clear the render cache")
    }
}
