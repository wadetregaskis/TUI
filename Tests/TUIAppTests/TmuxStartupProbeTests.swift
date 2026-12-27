//  🖥️ TUI — A Terminal UI framework for Swift
//  TmuxStartupProbeTests.swift
//
//  Tests for the combined tmux startup probe (`list-clients` +
//  `show-options -svq variation-selector-always-wide`), seeding
//  `ClientCapabilityRefresher` without a duplicate subprocess, and deferred
//  off-main-actor hook installation via `TmuxHookInstaller`.
//
//  Created by LAYERED.work
//  License: MIT

#if canImport(Dispatch)
import Dispatch
#endif
import Foundation
import Synchronization
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUITerminalHost
@testable import TUITestSupport

@Suite("tmux startup probe and deferred hooks")
struct TmuxStartupProbeTests {

    // MARK: - Combined probe arguments and parsing

    @Test("Combined probe asks list-clients, prints separator, then show-options -svq")
    func combinedProbeArguments() {
        let args = TerminalHost.tmuxProbeArguments
        #expect(args.starts(with: ["list-clients", "-F"]))
        #expect(args.contains(";"))
        #expect(args.contains("display-message"))
        #expect(args.contains(TerminalHost.tmuxProbeSeparator))
        #expect(args.suffix(3) == ["show-options", "-svq", TerminalHost.tmuxVariationSelectorOption])
    }

    @Test("Parses 0 clients with option on, off, and missing (tmux < 3.6 fallback)")
    func parseZeroClients() throws {
        let sep = TerminalHost.tmuxProbeSeparator
        let env38 = ["TERM_PROGRAM": "tmux", "TERM_PROGRAM_VERSION": "3.8"]
        let env35 = ["TERM_PROGRAM": "tmux", "TERM_PROGRAM_VERSION": "3.5a"]
        let env33 = ["TERM_PROGRAM": "tmux", "TERM_PROGRAM_VERSION": "3.3a"]

        let on = try #require(TerminalHost.parseTmuxProbeOutput("\(sep)\non\n", environment: env38))
        #expect(on.clients.isEmpty)
        #expect(on.widensVariationSelectors)

        let off = try #require(TerminalHost.parseTmuxProbeOutput("\(sep)\noff\n", environment: env38))
        #expect(off.clients.isEmpty)
        #expect(!off.widensVariationSelectors)

        let missing35 = try #require(TerminalHost.parseTmuxProbeOutput("\(sep)\n", environment: env35))
        #expect(missing35.clients.isEmpty)
        #expect(missing35.widensVariationSelectors)

        let missing33 = try #require(TerminalHost.parseTmuxProbeOutput("\(sep)\n", environment: env33))
        #expect(missing33.clients.isEmpty)
        #expect(!missing33.widensVariationSelectors)
    }

    @Test("Parses multiple clients alongside option on, off, and tmux < 3.6 empty option")
    func parseMultipleClients() throws {
        let sep = TerminalHost.tmuxProbeSeparator
        let clientsBlock = """
            12345 %0%1 bpaste,progressbar,title iTerm2 3.6.11
            23456 %0 bpaste,title \n
            """
        let env33 = ["TERM_PROGRAM": "tmux", "TERM_PROGRAM_VERSION": "3.3a"]

        let readingOff = try #require(
            TerminalHost.parseTmuxProbeOutput("\(clientsBlock)\(sep)\noff\n", environment: env33))
        #expect(readingOff.clients.count == 2)
        #expect(readingOff.clients[0].pid == 12345)
        #expect(readingOff.clients[0].termtype == "iTerm2 3.6.11")
        #expect(readingOff.clients[0].drawsProgressBars)
        #expect(readingOff.clients[1].pid == 23456)
        #expect(readingOff.clients[1].termtype.isEmpty)
        #expect(!readingOff.clients[1].drawsProgressBars)
        #expect(!readingOff.widensVariationSelectors)

        let readingMissingOption = try #require(
            TerminalHost.parseTmuxProbeOutput("\(clientsBlock)\(sep)\n", environment: env33))
        #expect(readingMissingOption.clients.count == 2)
        #expect(!readingMissingOption.widensVariationSelectors)
    }

    @Test("Missing separator line fails closed with nil")
    func missingSeparatorReturnsNil() {
        let output = "12345 %0 bpaste,title iTerm2 3.6.11\non\n"
        #expect(TerminalHost.parseTmuxProbeOutput(output, environment: ["TERM_PROGRAM": "tmux"]) == nil)
    }

    // MARK: - Seeding ClientCapabilityRefresher

    @Test("Seeding prevents resolve() from running the synchronous probe")
    @MainActor
    func seedAvoidsSynchronousProbe() {
        let probeCount = Mutex(0)
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: {
                probeCount.withLock { $0 += 1 }
                return nil
            },
            onChange: {})

        let seededCaps = ClientCapabilities(
            emojiChrome: true, skinTonesSafe: true, blockElementsFillTheLine: true,
            cornerTrianglesFillTheCell: true, drawsProgressBars: true, mayImproveShortly: false,
            tmuxWidensVariationSelectors: false)
        refresher.seed(seededCaps)

        let resolved = refresher.resolve()
        #expect(resolved == seededCaps)
        #expect(probeCount.withLock { $0 } == 0)
    }

    @Test("Seeding nil falls back to fail-closed capabilities without probing")
    @MainActor
    func seedNilFailsClosed() {
        let probeCount = Mutex(0)
        let refresher = ClientCapabilityRefresher(
            isRefreshable: true,
            probe: {
                probeCount.withLock { $0 += 1 }
                return nil
            },
            onChange: {})

        refresher.seed(nil)
        let resolved = refresher.resolve()
        #expect(!resolved.emojiChrome)
        #expect(!resolved.skinTonesSafe)
        #expect(!resolved.drawsProgressBars)
        #expect(probeCount.withLock { $0 } == 0)
    }

    // MARK: - TmuxHookInstaller lifecycle

    @Test("TmuxHookInstaller installs off-actor, triggers refresh callback, and removes on stop")
    @MainActor
    func installerNormalLifecycle() async {
        let state = Mutex((installed: 0, removed: 0))
        var refreshed = 0

        let installer = TmuxHookInstaller(
            install: { state.withLock { $0.installed += 1 } },
            remove: { state.withLock { $0.removed += 1 } },
            onInstalled: { refreshed += 1 })

        installer.start()
        await settle(until: { refreshed == 1 })
        #expect(state.withLock { $0.installed } == 1)
        #expect(state.withLock { $0.removed } == 0)

        await installer.stopAndRemove()
        #expect(state.withLock { $0.removed } == 1)
    }

    #if canImport(Dispatch)
    @Test("TmuxHookInstaller awaits in-flight install on quit, skips refresh, and still removes hooks")
    @MainActor
    func installerQuitMidInstallRemovesHooks() async {
        let allowInstallFinish = DispatchSemaphore(value: 0)
        let state = Mutex((started: false, installed: 0, removed: 0))
        var refreshed = 0

        let installer = TmuxHookInstaller(
            install: {
                state.withLock { $0.started = true }
                allowInstallFinish.wait()
                state.withLock { $0.installed += 1 }
            },
            remove: { state.withLock { $0.removed += 1 } },
            onInstalled: { refreshed += 1 })

        installer.start()
        await settle(until: { state.withLock { $0.started } })

        // Release `install` shortly after `stopAndRemove` begins awaiting it.
        Task.detached {
            try? await Task.sleep(nanoseconds: 20_000_000)
            allowInstallFinish.signal()
        }

        await installer.stopAndRemove()
        #expect(state.withLock { $0.installed } == 1)
        #expect(state.withLock { $0.removed } == 1)
        #expect(refreshed == 0)
    }
    #endif

    @Test("TmuxHookInstaller stop before start does not install or remove")
    @MainActor
    func installerStopBeforeStartIsNoOp() async {
        let state = Mutex((installed: 0, removed: 0))
        var refreshed = 0

        let installer = TmuxHookInstaller(
            install: { state.withLock { $0.installed += 1 } },
            remove: { state.withLock { $0.removed += 1 } },
            onInstalled: { refreshed += 1 })

        await installer.stopAndRemove()
        installer.start()
        #expect(state.withLock { $0.installed } == 0)
        #expect(state.withLock { $0.removed } == 0)
        #expect(refreshed == 0)
    }
}
