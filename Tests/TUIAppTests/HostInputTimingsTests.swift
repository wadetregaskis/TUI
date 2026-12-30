//  🖥️ TUI — A Terminal UI framework for Swift
//  HostInputTimingsTests.swift
//
//  The host's double-click speed and text cursor blink: read from Windows,
//  counted where the user is at the machine, and written at the root.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

@MainActor
@Suite("Host input timings")
struct HostInputTimingsTests {
    @Test("Windows's answers map to timings: INFINITE is no blink, and 0 says nothing")
    func windowsAnswers() {
        let read = TerminalClient.windowsInputTimings(doubleClickMilliseconds:caretBlinkMilliseconds:)
        #expect(read(500, 530) == HostInputTimings(
            doubleClickInterval: .milliseconds(500), textCursorBlinkHalf: .milliseconds(530), textCursorBlinks: true))
        #expect(read(500, .max) == HostInputTimings(doubleClickInterval: .milliseconds(500), textCursorBlinks: false))
        #expect(read(0, 0) == HostInputTimings())
    }

    @Test("A host's timings at TUI's own ask nothing; Windows's defaults do")
    func asksForTimings() {
        #expect(!HostSettings(inputTimings: HostInputTimings(
            doubleClickInterval: .milliseconds(400), textCursorBlinkHalf: .milliseconds(350), textCursorBlinks: true)
        ).asksForAnything)
        #expect(HostSettings(inputTimings: HostInputTimings(doubleClickInterval: .milliseconds(500))).asksForAnything)
        #expect(HostSettings(inputTimings: HostInputTimings(textCursorBlinkHalf: .milliseconds(530))).asksForAnything)
        #expect(HostSettings(inputTimings: HostInputTimings(textCursorBlinks: false)).asksForAnything)
    }

    @Test("At the root, the host's blink is the text cursor's speed, and no blink stills it")
    func reachesTheRoot() {
        func seen(half: Duration?, blinks: Bool?) -> (rate: Double, blinks: Bool) {
            let probe = CursorProbe()
            let loop = RenderLoopHarness().loop(CursorProbeApp(probe: probe))
            loop.viewPreferenceOverrides.host.inputTimings.textCursorBlinkHalf = half
            loop.viewPreferenceOverrides.host.inputTimings.textCursorBlinks = blinks
            loop.render()
            return (probe.speed?.rate ?? 0, probe.blinks ?? true)
        }
        #expect(seen(half: nil, blinks: nil) == (1, true))
        let windows = seen(half: .milliseconds(530), blinks: true)
        #expect(abs(windows.rate - 350.0 / 530.0) < 1e-9 && windows.blinks)
        #expect(seen(half: nil, blinks: false).blinks == false)
    }

    @Test("Seeding host timings before frame 1 avoids a cold second-frame cache clear")
    func seededBeforeFirstFrameAvoidsCacheClear() async {
        let windowsDefaults = HostSettings(
            inputTimings: HostInputTimings(
                doubleClickInterval: .milliseconds(500),
                textCursorBlinkHalf: .milliseconds(530),
                textCursorBlinks: true))

        // Baseline: landing after frame 1 moves settingsGeneration and clears the cache.
        let lateHarness = RenderLoopHarness()
        let lateLoop = lateHarness.loop(CursorProbeApp())
        lateLoop.render()
        lateLoop.viewPreferenceOverrides.host = windowsDefaults
        lateLoop.render()
        #expect(lateHarness.tuiContext.renderCache.stats.clears == 1)

        // With StartupProbe seeded before frame 1: zero cache clears across frames 1 and 2,
        // and no redundant onChange when HostSettingsRefresher refreshes the same values.
        let probe = HostSettingsRefresher.StartupProbe { windowsDefaults }
        let initial = HostSettings.resolveLocal(await probe.awaitResult(), isLocal: { true })
        let seededHarness = RenderLoopHarness()
        let seededLoop = seededHarness.loop(CursorProbeApp())
        seededLoop.viewPreferenceOverrides.host = initial
        var changes = 0
        let refresher = HostSettingsRefresher(
            initial: initial,
            read: { windowsDefaults },
            onChange: { _ in changes += 1 })
        seededLoop.render()
        refresher.refresh()
        while !refresher.isIdleForTesting { await Task.yield() }
        seededLoop.render()
        #expect(seededHarness.tuiContext.renderCache.stats.clears == 0)
        #expect(changes == 0)
    }

    @Test("Adopting an in-flight startup probe applies it once without a second read")
    func adoptInFlightStartupProbe() async {
        let windowsDefaults = HostSettings(
            inputTimings: HostInputTimings(
                doubleClickInterval: .milliseconds(500),
                textCursorBlinkHalf: .milliseconds(530),
                textCursorBlinks: true))
        let probe = HostSettingsRefresher.StartupProbe { windowsDefaults }
        let fallbackReads = Mutex(0)
        var received: [HostSettings] = []
        let refresher = HostSettingsRefresher(
            read: {
                fallbackReads.withLock { $0 += 1 }
                return windowsDefaults
            },
            onChange: { received.append($0) })
        refresher.adopt(probe, isLocal: { true })
        while !refresher.isIdleForTesting { await Task.yield() }
        #expect(received == [windowsDefaults])
        #expect(fallbackReads.withLock { $0 } == 0)

        // Remote sessions drop the adopted probe's settings.
        let remoteProbe = HostSettingsRefresher.StartupProbe { windowsDefaults }
        var remoteChanges = 0
        let remoteRefresher = HostSettingsRefresher(
            read: { windowsDefaults },
            onChange: { _ in remoteChanges += 1 })
        remoteRefresher.adopt(remoteProbe, isLocal: { false })
        while !remoteRefresher.isIdleForTesting { await Task.yield() }
        #expect(remoteChanges == 0)
    }
}

@MainActor
private final class CursorProbe {
    var speed: IndicatorAnimationSpeed?
    var blinks: Bool?
}

/// An app whose one view records the text cursor's speed and blinking it was
/// drawn under.
private struct CursorProbeApp: App {
    let probe: CursorProbe

    init() { self.init(probe: CursorProbe()) }

    init(probe: CursorProbe) { self.probe = probe }

    var body: some Scene {
        WindowGroup { CursorReader(probe: probe) }
    }
}

private struct CursorReader: View {
    let probe: CursorProbe
    @Environment(\.indicatorAnimationSpeeds) private var speeds
    @Environment(\.textCursorBlinks) private var blinks

    var body: some View {
        probe.speed = speeds.speed(for: .textCursor)
        probe.blinks = blinks
        return Text(verbatim: "probe")
    }
}
