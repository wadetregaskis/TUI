//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderWalkCheckpointRollbackTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("RenderWalkCheckpoint rollback cache coherency")
struct RenderWalkCheckpointRollbackTests: RenderCacheHarness {

    private struct EnvEcho: View, Equatable {
        nonisolated static func == (lhs: Self, rhs: Self) -> Bool { true }
        @Environment(\.rollbackProbe) private var value

        var body: some View { Text(value) }
    }

    /// Simulates a subtree rolled back once during its render pass, changing an
    /// applied `@Environment` value between the discarded drawing and the kept
    /// drawing.
    private struct RolledBackEnvironmentProbe: View, Renderable {
        let shouldRollBack: Bool
        let firstValue: String
        let secondValue: String

        var body: Never { fatalError("RolledBackEnvironmentProbe renders via Renderable") }

        func renderToBuffer(context: RenderContext) -> FrameBuffer {
            if !shouldRollBack {
                return TUIView.renderToBuffer(
                    EnvEcho().equatable().environment(\.rollbackProbe, firstValue),
                    context: context)
            }
            let checkpoint = RenderWalkCheckpoint(context: context)
            defer { checkpoint.keep() }
            _ = measureChild(
                EnvEcho().equatable().environment(\.rollbackProbe, firstValue),
                proposal: ProposedViewSize(width: context.availableWidth, height: context.availableHeight),
                context: context)
            _ = TUIView.renderToBuffer(
                EnvEcho().equatable().environment(\.rollbackProbe, firstValue),
                context: context)
            checkpoint.rollBack(context: context)
            return TUIView.renderToBuffer(
                EnvEcho().equatable().environment(\.rollbackProbe, secondValue),
                context: context)
        }
    }

    private struct RollbackOnceProbe: View, Renderable {
        var body: Never { fatalError("RollbackOnceProbe renders via Renderable") }

        func renderToBuffer(context: RenderContext) -> FrameBuffer {
            let checkpoint = RenderWalkCheckpoint(context: context)
            defer { checkpoint.keep() }
            _ = TUIView.renderToBuffer(Text("draw1"), context: context)
            checkpoint.rollBack(context: context)
            return TUIView.renderToBuffer(Text("draw2"), context: context)
        }
    }

    @Test("A rolled-back subtree re-compares applied environment values and later invalidates correctly")
    func rolledBackSubtreeUpdatesAppliedEnvironmentSlot() {
        let shared = context(width: 24, height: 6)

        let firstFrame = frame(
            shared,
            RolledBackEnvironmentProbe(shouldRollBack: true, firstValue: "first", secondValue: "second"))
        #expect(firstFrame.lines.first?.stripped == "second")

        let secondFrame = frame(
            shared,
            RolledBackEnvironmentProbe(shouldRollBack: false, firstValue: "first", secondValue: "second"))
        #expect(
            secondFrame.lines.first?.stripped == "first",
            "appliedEnvironment kept the discarded drawing's value: \(secondFrame.lines.map(\.stripped))")
    }

    @Test("Repeated per-frame rollbacks still allow periodic environment-slot sweeps")
    func repeatedRollbacksStillSweepEnvironmentSlots() {
        let shared = context(width: 24, height: 6)
        let cache = shared.environment.renderCache!

        frame(shared, EnvEcho().equatable().environment(\.rollbackProbe, "ephemeral"))
        let seededCount =
            Dictionary(uniqueKeysWithValues: cache.entryCounts.map { ($0.name, $0.count) })[
                "render.appliedEnvironment"] ?? 0
        #expect(seededCount == 1)

        for _ in 0...(RenderCache.slotSweepInterval + 2) {
            frame(shared, RollbackOnceProbe())
        }

        let afterCount =
            Dictionary(uniqueKeysWithValues: cache.entryCounts.map { ($0.name, $0.count) })[
                "render.appliedEnvironment"] ?? 0
        #expect(afterCount == 0, "environment slot leaked across \(RenderCache.slotSweepInterval + 2) rolled-back frames")
    }
}

extension EnvironmentValues {
    fileprivate var rollbackProbe: String {
        get { self[RenderWalkCheckpointRollbackProbeKey.self] }
        set { self[RenderWalkCheckpointRollbackProbeKey.self] = newValue }
    }
}

private struct RenderWalkCheckpointRollbackProbeKey: EnvironmentKey {
    static let defaultValue = "-"
}
