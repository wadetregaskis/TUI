//  🖥️ TUI — A Terminal UI framework for Swift
//  ThrowawayDrawIsolationTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

import TUICore
@testable import TUIFoundation
@testable import TUIView

@MainActor
@Suite("ThrowawayDraw isolates effects, cache slots, and animation stores", .serialized)
struct ThrowawayDrawIsolationTests {

    @Test("Discarded throwaway draw rolls back staged effects and lifecycle presence")
    func throwawayDrawDiscardsEffectsAndPresence() {
        let storage = StateStorage()
        var effectCount = 0
        var undonePresence: [String] = []
        storage.effectStage.presenceUndo = { undonePresence.append($0) }

        storage.beginThrowawayDraw()
        storage.effectStage.perform { effectCount += 1 }
        storage.effectStage.notePresence("row-42")
        storage.endThrowawayDraw(keeping: false)

        #expect(effectCount == 0, "discarded throwaway draw must not fire staged effects")
        #expect(undonePresence == ["row-42"], "discarded throwaway draw must undo staged presence")
    }

    @Test("Active throwaway draw does not pollute RenderCache sizes, measures, or environment slots")
    func throwawayDrawDoesNotPolluteRenderCache() {
        let storage = StateStorage()
        let cache = RenderCache()
        let identity = ViewIdentity(path: "root").child(type: Text.self, index: 7)

        storage.beginThrowawayDraw(cache: cache)
        let envChange = cache.noteAppliedEnvironment(
            "red", identity: identity, keyPath: \EnvironmentValues.isEnabled, depth: 0)
        let erasedChanged = cache.noteErasedContent(ObjectIdentifier(Text.self), identity: identity, depth: 0)
        let sizeKey = RenderCache.SizeKey(
            identityHash: identity.structuralHash,
            proposalWidth: 40, proposalHeight: 10,
            availableWidth: 40, availableHeight: 10,
            hasExplicitWidth: true, hasExplicitHeight: true,
            measureGeneration: 0)
        cache.storeSize(key: sizeKey, identity: identity, view: "row", size: ViewSize(width: 10, height: 1))
        storage.endThrowawayDraw(keeping: false, cache: cache)

        #expect(envChange == .first)
        #expect(!erasedChanged)
        #expect(cache.sizeEntries.isEmpty, "throwaway draw must not store cross-frame sizes")
        cache.beginRenderPass()
        let afterChange = cache.noteAppliedEnvironment(
            "blue", identity: identity, keyPath: \EnvironmentValues.isEnabled, depth: 0)
        #expect(afterChange == .first, "throwaway draw must not record appliedEnvironment slots")
    }

    @Test("Active throwaway draw does not pollute DepartureStore, PlacementStore, or AnimationStore")
    func throwawayDrawDoesNotPolluteAnimationStores() {
        let storage = StateStorage()
        let identity = ViewIdentity(path: "root").child(type: Text.self, index: 9)
        let animKey = AnimationStore.Key(identity: identity, owner: ObjectIdentifier(Text.self))

        storage.beginThrowawayDraw()
        storage.departures.present(
            DepartureStore.Departure(
                viewType: Text.self, width: 5, height: 1, explicitAnimation: nil,
                render: { _, _ in FrameBuffer(lines: []) }),
            at: identity)
        storage.placements.remember([], at: identity, walk: 1)
        _ = storage.animations.value(for: animKey, target: 1.0, isMeasuring: false) { (nil, 100) }
        _ = storage.animations.triggerChanged(42, for: animKey, isMeasuring: false)
        storage.endThrowawayDraw(keeping: false)

        #expect(storage.departures.isEmpty, "throwaway draw must not record departures")
        #expect(storage.placements.record(at: identity) == nil, "throwaway draw must not record placements")
        #expect(!storage.animations.hasRecord(at: animKey), "throwaway draw must not record animations")
    }

    @Test("DefaultTransition does not record optionalPresence during a throwaway draw")
    func throwawayDrawDoesNotPolluteDefaultTransition() {
        let storage = StateStorage()
        let scope = ViewIdentity(path: "root").child(type: Text.self, index: 3)
        var context = RenderContext(availableWidth: 20, availableHeight: 5)
        context.stateStorage = storage

        storage.beginThrowawayDraw()
        _ = DefaultTransition.present(FrameBuffer(lines: ["hi"]), scope: scope, context: context)
        storage.endThrowawayDraw(keeping: false)

        #expect(storage.optionalPresence[scope] == nil, "throwaway draw must not record optionalPresence")
    }

    @Test("LazyVStack focus-reach throwaway probe does not pollute RenderCache or animation stores")
    func lazyVStackFocusReachProbeDoesNotPolluteCacheOrStores() {
        let storage = StateStorage()
        let cache = RenderCache()
        let focus = FocusManager()

        struct RowView: View {
            let index: Int
            var body: some View {
                if index == 0 || index == 25 {
                    Text("Focus \(index)").focusable()
                } else {
                    Text("Plain \(index)")
                        .foregroundStyle(.red)
                        .opacity(0.9)
                }
            }
        }

        let stack = ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<30, id: \.self) { index in
                    RowView(index: index)
                }
            }
        }

        var context = RenderContext(availableWidth: 30, availableHeight: 3)
        var env = context.environment
        env.stateStorage = storage
        env.renderCache = cache
        env.focusManager = focus
        context = context.withEnvironment(env)

        storage.beginRenderPass()
        cache.beginRenderPass()
        focus.beginRenderPass()
        let mark = storage.effectStage.open()
        _ = TUIView.renderToBuffer(stack, context: context)
        storage.effectStage.close(mark)
        focus.endRenderPass()

        // Only visible rows 0..2 and ScrollView's own environment slots should be recorded;
        // the 22 intermediate non-focusable rows probed during focus-reach (3..24) were
        // discarded throwaway draws and must not leave records behind.
        let appliedCount = cache.appliedEnvironment.count
        #expect(appliedCount <= 8, "probed throwaway rows polluted appliedEnvironment: \(appliedCount)")
    }
}
