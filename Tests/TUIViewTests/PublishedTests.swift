//  🖥️ TUI — A Terminal UI framework for Swift
//  PublishedTests.swift
//
//  `withObservationTracking` fires its `onChange` exactly when a TRACKED
//  property of an `@Observable` changes — the mechanism `@State` and friends
//  rely on to request a re-render.
//
//  Isolation note: these tests own an `AppState` INSTANCE. They used to use
//  the process-wide one there was then, which made the two negative assertions
//  ("this must NOT have flagged a render") flaky under the parallel suite —
//  any other test that set the flag between the arrange and the assert would
//  fail them. Measured before the change: one failure in five full runs,
//  always green in isolation. Every app has its own now; the `onChange`
//  closure is supplied by the test, so it can point anywhere.
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import Testing

@testable import TUIView

// MARK: - Test Observable

@Observable
private class TestModel {
    var count = 0
    var name = "test"

    init() {}
}

// MARK: - Tests

@MainActor
@Suite("Observation Tracking Tests")
struct ObservationTrackingTests {

    @Test("@Observable property change triggers render via withObservationTracking")
    func observationTriggersRender() {
        let model = TestModel()
        let appState = AppState()
        #expect(!appState.needsRender)

        withObservationTracking {
            _ = model.count
        } onChange: {
            appState.setNeedsRenderWithCacheClear()
        }

        model.count = 42
        #expect(appState.needsRender)
        #expect(appState.consumeNeedsCacheClear())
    }

    @Test("Multiple @Observable properties tracked independently")
    func multiplePropertiesTracked() {
        let model = TestModel()
        let appState = AppState()

        // Track count property
        withObservationTracking {
            _ = model.count
        } onChange: {
            appState.setNeedsRenderWithCacheClear()
        }

        model.count = 10
        #expect(appState.needsRender)
        #expect(appState.consumeNeedsCacheClear())
        appState.didRender()

        // Track name property
        withObservationTracking {
            _ = model.name
        } onChange: {
            appState.setNeedsRenderWithCacheClear()
        }

        model.name = "changed"
        #expect(appState.needsRender)
        #expect(appState.consumeNeedsCacheClear())
    }

    @Test("onChange fires only once per tracking registration")
    func onChangeFiresOnce() {
        let model = TestModel()
        let appState = AppState()

        withObservationTracking {
            _ = model.count
        } onChange: {
            appState.setNeedsRenderWithCacheClear()
        }

        model.count = 1
        #expect(appState.needsRender)
        appState.didRender()
        _ = appState.consumeNeedsCacheClear()

        // Second mutation without re-registering should NOT trigger
        model.count = 2
        #expect(!appState.needsRender)
    }

    @Test("Untracked property change does not trigger render")
    func untrackedPropertyNoRender() {
        let model = TestModel()
        let appState = AppState()

        // Only track count, not name
        withObservationTracking {
            _ = model.count
        } onChange: {
            appState.setNeedsRenderWithCacheClear()
        }

        // Changing name (untracked) should not trigger
        model.name = "changed"
        #expect(!appState.needsRender)
    }

    @Test("RenderObservation.observingFrameReads requests a frame when tracked property changes and ignores untracked")
    func observingFrameReadsNotifiesCache() {
        let model = TestModel()
        let appState = AppState()
        let cache = RenderCache()
        cache.link.requestFrames(from: appState)
        let root = ViewIdentity(path: "Root/Frame")

        let read = RenderObservation.observingFrameReads(cache: cache, identity: root) { model.count }
        #expect(read == 0)
        #expect(!appState.needsRender)

        // Untracked property leaves the app state quiet.
        model.name = "untouched"
        #expect(!appState.needsRender)

        // Tracked property asks the app state for a frame without invalidating cached entries.
        model.count = 7
        #expect(appState.needsRender)
        #expect(cache.link.drain().identities.isEmpty)
    }

    @Test("RenderObservation.observingAppBody queues soft invalidation at root on tracked property change")
    func observingAppBodyRechecksRoot() {
        let model = TestModel()
        let appState = AppState()
        let cache = RenderCache()
        cache.link.requestFrames(from: appState)
        let root = ViewIdentity(path: "Root/AppBody")

        let read = RenderObservation.observingAppBody(cache: cache, identity: root) { model.name }
        #expect(read == "test")
        #expect(!appState.needsRender)

        model.count = 99
        #expect(!appState.needsRender)

        model.name = "updated"
        #expect(appState.needsRender)
        let pending = cache.link.drain()
        #expect(pending.identities == [root])
        #expect(pending.softOnly == [root])
    }

    @Test("BindingReads captures @Observable reads made through Binding during a walk")
    func bindingReadsTrackObservableAccess() {
        let model = TestModel()
        let appState = AppState()
        let cache = RenderCache()
        cache.link.requestFrames(from: appState)
        let root = ViewIdentity(path: "Root/BindingWalk")
        let binding = Binding(get: { model.count }, set: { model.count = $0 })

        BindingReads.begin()
        _ = binding.wrappedValue
        let reads = BindingReads.end()
        #expect(!reads.isEmpty)

        RenderObservation.observingFrameReads(cache: cache, identity: root) {
            for read in reads { read() }
        }
        #expect(!appState.needsRender)

        model.name = "untracked"
        #expect(!appState.needsRender)

        model.count = 123
        #expect(appState.needsRender)
    }
}
