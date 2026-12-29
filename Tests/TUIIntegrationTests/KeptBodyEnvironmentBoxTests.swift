//  🖥️ TUI — A Terminal UI framework for Swift
//  KeptBodyEnvironmentBoxTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUIEffects
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

private struct StampedAction: Equatable, Sendable {
    let id: Int
    let tag: String

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}

private struct StampedActionKey: EnvironmentKey {
    static let defaultValue = StampedAction(id: 0, tag: "default")
}

extension EnvironmentValues {
    fileprivate var stampedAction: StampedAction {
        get { self[StampedActionKey.self] }
        set { self[StampedActionKey.self] = newValue }
    }
}

@MainActor
private enum ActionLog {
    static var currentTag = "old"
    static var fired: [String] = []
    static var frameBodyEvalTags: [String] = []
    static var p2BodyEvalTags: [String] = []
}

private struct LiveLoopLeaf: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.02)) { _ in
            Color.clear.frame(width: 1, height: 1)
        }
    }
}

private struct FrameKeptActionView: View {
    @Environment(\.stampedAction) private var action

    var body: some View {
        MainActor.assumeIsolated { ActionLog.frameBodyEvalTags.append(action.tag) }
        return VStack(alignment: .leading) {
            Button("Fire") {
                ActionLog.fired.append(action.tag)
            }
            LiveLoopLeaf()
        }
    }
}

private struct FrameKeepHost: View, Renderable, Layoutable {
    var body: Never { fatalError("FrameKeepHost renders via Renderable") }

    private func childContext(from context: RenderContext) -> RenderContext {
        let envContext = context.settingNotedEnvironment(
            \.stampedAction, to: StampedAction(id: 1, tag: ActionLog.currentTag))
        return envContext.withChildIdentity(type: FrameKeptActionView.self)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(FrameKeptActionView(), proposal: proposal, context: childContext(from: context))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(FrameKeptActionView(), context: childContext(from: context))
    }
}

private struct BodyKeptActionView: View {
    @Environment(\.stampedAction) private var action

    var body: some View {
        let current = action
        MainActor.assumeIsolated {
            if current.id == 1 { ActionLog.p2BodyEvalTags.append(current.tag) }
        }
        return Button("Fire \(current.id)") {
            ActionLog.fired.append(action.tag)
        }
    }
}

private struct FirstPlaceWrapper<Content: View>: View, Renderable, Layoutable {
    let content: Content

    var body: Never { fatalError("FirstPlaceWrapper renders via Renderable") }

    private func childContext(from context: RenderContext) -> RenderContext {
        let envContext = context.settingNotedEnvironment(\.stampedAction, to: StampedAction(id: 2, tag: "first"))
        return envContext.withChildIdentity(type: Content.self)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: childContext(from: context))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: childContext(from: context))
    }
}

private struct SplitMeasureDrawEnvironmentWrapper<Content: View>: View, Renderable, Layoutable {
    let content: Content
    let pass: UInt64

    var body: Never { fatalError("SplitMeasureDrawEnvironmentWrapper renders via Renderable") }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let measureContext = context
            .settingNotedEnvironment(\.stampedAction, to: StampedAction(id: 1, tag: "measure"))
            .withChildIdentity(type: Content.self)
        // Vary proposal width each pass so RenderCache.sizes cannot skip MeasureWalk.measureCompositeBody
        // before draw runs (BodyKeep keys on view/identity/env, not proposal).
        let uniqueProposal = ProposedViewSize(width: 20 + Int(pass % 100), height: proposal.height)
        return measureChild(content, proposal: uniqueProposal, context: measureContext)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let drawContext = context
            .settingNotedEnvironment(\.stampedAction, to: StampedAction(id: 1, tag: "draw"))
            .withChildIdentity(type: Content.self)
        return TUIView.renderToBuffer(content, context: drawContext)
    }
}

private enum BodyKeepContentScope {}

private struct BodyKeepHost: View, Renderable, Layoutable {
    let shared = BodyKeptActionView()

    var body: Never { fatalError("BodyKeepHost renders via Renderable") }

    @ViewBuilder
    private func content(pass: UInt64) -> some View {
        VStack(alignment: .leading) {
            FirstPlaceWrapper(content: shared)
            SplitMeasureDrawEnvironmentWrapper(content: shared, pass: pass)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let pass = context.renderCache?.frameCounter ?? 0
        return measureChild(
            content(pass: pass), proposal: proposal, context: context.withChildIdentity(type: BodyKeepContentScope.self))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let pass = context.renderCache?.frameCounter ?? 0
        return TUIView.renderToBuffer(
            content(pass: pass), context: context.withChildIdentity(type: BodyKeepContentScope.self))
    }
}

@MainActor
@Suite("Kept bodies update the original prepared view's @Environment boxes", .serialized)
struct KeptBodyEnvironmentBoxTests {

    @Test("FrameBodyKeep prepares the stored preparedView so kept closures read current @Environment")
    func frameBodyKeepUpdatesPreparedViewEnvironment() throws {
        ActionLog.currentTag = "old"
        ActionLog.fired = []
        ActionLog.frameBodyEvalTags = []
        let app = TestApp(width: 30, height: 6) { FrameKeepHost() }
        app.renderCache.bodyKeep.keepsEveryBody = true

        #expect(app.screen.contains("Fire"))
        app.advance(by: .milliseconds(100))
        #expect(app.renderCache.plainMemo.frameBodies.counts.taken > 0)

        ActionLog.currentTag = "fresh"
        let evalCountBeforeSwitch = ActionLog.frameBodyEvalTags.count
        let takenBeforeSwitch = app.renderCache.plainMemo.frameBodies.counts.taken
        app.advance(by: .milliseconds(100))
        #expect(app.renderCache.plainMemo.frameBodies.counts.taken > takenBeforeSwitch)

        try app.click("Fire")
        #expect(ActionLog.frameBodyEvalTags.count == evalCountBeforeSwitch)
        #expect(ActionLog.frameBodyEvalTags.allSatisfy { $0 == "old" })
        #expect(ActionLog.fired.last == "fresh", "got \(ActionLog.fired)")
    }

    @Test("BodyKeep prepares the stored preparedView so measure-kept closures read draw-pass @Environment")
    func bodyKeepUpdatesPreparedViewEnvironment() throws {
        ActionLog.fired = []
        ActionLog.p2BodyEvalTags = []
        let app = TestApp(width: 30, height: 6) { BodyKeepHost() }
        app.renderCache.plainMemo.isOn = false
        app.renderCache.bodyKeep.keepsEveryBody = true
        ActionLog.p2BodyEvalTags = []
        app.advance(by: .milliseconds(16))

        #expect(app.screen.contains("Fire 1"))
        #expect(
            app.renderCache.bodyKeep.counts.taken > 0,
            "expected BodyKeep to take measure-evaluated body; counts=\(app.renderCache.bodyKeep.counts)")
        #expect(ActionLog.p2BodyEvalTags.last == "measure")

        try app.click("Fire 1")
        #expect(ActionLog.fired.last == "draw", "got \(ActionLog.fired)")
    }
}
