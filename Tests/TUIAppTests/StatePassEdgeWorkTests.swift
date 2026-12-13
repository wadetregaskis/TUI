//  🖥️ TUI — A Terminal UI framework for Swift
//  StatePassEdgeWorkTests.swift
//
//  What the state storage does at a pass's edges, counted: an `onChange` or
//  an `onPreferenceChange` whose value did not change leaves the end-of-pass
//  prune nothing to walk (`PruneWitness`), where re-storing the same value
//  under its key counted as a store and made every frame of a page holding
//  one walk every value (hunt 11-20, VIEWS-5). And a frame in which many
//  `if`/`else`s change arm drops the branches they left in one sweep of the
//  storage, not one sweep of everything it keeps per branch (VIEWS-6) — and
//  the state of a branch left is still gone before it draws again.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// Rows each an `if`/`else` of two texts and nothing stored: a frame marks
/// every conditional active and keeps no value, so its marks can spare the
/// next frame's prune nothing (`PruneWitness.letGo(of:entryCount:)`).
private struct BranchingPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<40, id: \.self) { index in
                if index.isMultiple(of: 2) {
                    Text(verbatim: "even \(index)")
                } else {
                    Text(verbatim: "odd \(index)")
                }
            }
        }
    }
}

private struct BranchingApp: App {
    var body: some Scene {
        WindowGroup { BranchingPage() }
    }
}

/// A row with state of its own: what the prune walks over. Two values, so
/// the storage keeps more entries than a frame marks views — a frame marking
/// as many as there are entries walks them by design, the cheaper ask
/// (`PruneWitness.isUnchanged`).
private struct StatefulRow: View {
    let index: Int
    @State private var taps = 0
    @State private var isOn = false

    var body: some View {
        Text(verbatim: "row \(index): \(taps) \(isOn)")
    }
}

/// A preference the page's rows publish and its root observes.
private struct RowCountKey: PreferenceKey {
    static let defaultValue = 0
    static func reduce(value: inout Int, nextValue: () -> Int) { value += nextValue() }
}

/// Rows, under a root observing a value that never changes.
private struct ObservingPage: View {
    let observer: StatePassEdgeWorkTests.Observer

    var body: some View {
        let rows = VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<20, id: \.self) { StatefulRow(index: $0) }
        }
        // Each observer once, at the page's root.
        switch observer {
        case .onChange: rows.onChange(of: 20) {}
        case .onPreferenceChange: rows.preference(key: RowCountKey.self, value: 20).onPreferenceChange(RowCountKey.self) { _ in }
        }
    }
}

private struct ObservingApp: App {
    let observer: StatePassEdgeWorkTests.Observer

    init() { observer = .onChange }

    init(_ observer: StatePassEdgeWorkTests.Observer) { self.observer = observer }

    var body: some Scene {
        WindowGroup { ObservingPage(observer: observer) }
    }
}

/// A row whose `@State` binding a test can reach, to write it.
private struct ReachableRow: View {
    let index: Int
    let reach: (Int, Binding<Int>) -> Void
    @State private var taps = 0

    var body: some View {
        reach(index, $taps)
        return Text(verbatim: "row \(index): \(taps)")
    }
}

/// Rows each an `if`/`else` of two rows holding a `@State`, all on the arm
/// `even` names.
private struct FlippingRows: View {
    let count: Int
    let even: Bool
    let reach: (Int, Binding<Int>) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                if even {
                    ReachableRow(index: index, reach: reach)
                } else {
                    StatefulRow(index: index)
                }
            }
        }
    }
}

/// Frames of ``FlippingRows`` drawn through one context's render passes.
@MainActor
private final class FlipHarness {
    let tuiContext = TUIContext()
    var bindings: [Int: Binding<Int>] = [:]
    var storage: StateStorage { tuiContext.stateStorage }

    func context() -> RenderContext {
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        environment.applyRuntimeServices(from: tuiContext)
        return RenderContext(availableWidth: 30, availableHeight: 200, environment: environment, tuiContext: tuiContext)
    }

    func walk(count: Int, even: Bool) -> FrameBuffer {
        bindings.removeAll()
        // The page's value is handed in, not read from state, so nothing
        // invalidates the rows a memo keeps by their element: cleared, as a
        // write of the state the page read would clear them.
        tuiContext.renderCache.clearAll()
        let view = FlippingRows(count: count, even: even) { [weak self] index, binding in self?.bindings[index] = binding }
        return storage.inRenderPass { renderToBuffer(view, context: context()) }
    }

    func frame(count: Int, even: Bool) -> FrameBuffer {
        storage.beginRenderPass()
        tuiContext.renderCache.beginRenderPass()
        let buffer = walk(count: count, even: even)
        storage.endRenderPass()
        tuiContext.renderCache.removeInactive()
        return buffer
    }
}

@MainActor
@Suite("The state storage's work at a pass's edges")
struct StatePassEdgeWorkTests {
    enum Observer: CaseIterable, Sendable { case onChange, onPreferenceChange }

    @Test("An observer whose value did not change leaves the state prune nothing to walk", arguments: Observer.allCases)
    func unchangedObserverLeavesThePruneIdle(_ observer: Observer) {
        let app = TestApp(ObservingApp(observer), width: 40, height: 30)
        var now: Int64 = 0
        func frame() {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        for _ in 0..<3 { frame() }
        #expect(app.screen.contains("row 19"))
        let before = app.services.stateStorage.pruneCounts
        for _ in 0..<3 { frame() }
        let after = app.services.stateStorage.pruneCounts
        #expect(after.prunes - before.prunes == 3)
        #expect(after.walks - before.walks == 0, "\(observer): the state prune \(after.delta(since: before)) idle frames")
    }

    @Test("A frame's marks that witness nothing are let go of in that frame, not a later one")
    func uselessMarksGoInTheirOwnFrame() {
        let app = TestApp(BranchingApp(), width: 40, height: 50)
        var now: Int64 = 0
        func marked() -> Int? {
            app.services.stateStorage.entryCounts.first { $0.name == "state.activeIdentities" }?.count
        }
        for _ in 0..<3 {
            now += 16_666_667
            app.frame(atNanos: now)
            #expect(marked() == 0, "the frame's marks were kept to be let go of in a later frame")
        }
        #expect(app.screen.contains("odd 39"))
    }

    @Test("A frame's marks that can spare the next prune its walk are kept")
    func witnessingMarksAreKept() {
        // Two values a row, so the storage keeps more than a frame marks.
        let app = TestApp(ObservingApp(.onChange), width: 40, height: 30)
        var now: Int64 = 0
        for _ in 0..<2 {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        let marked = app.services.stateStorage.entryCounts.first { $0.name == "state.activeIdentities" }?.count ?? 0
        #expect(marked > 0)
    }

    @Test("A frame of many branch flips sweeps the storage once, not once per flip")
    func manyFlipsSweepOnce() {
        let harness = FlipHarness()
        let rows = 100
        _ = harness.frame(count: rows, even: true)
        _ = harness.frame(count: rows, even: true)
        let stored = harness.storage.values.count + harness.storage.trackedValues.count
        #expect(stored >= rows)
        let before = harness.storage.branchDropCounts
        _ = harness.frame(count: rows, even: false)
        let after = harness.storage.branchDropCounts
        // Once per flip, the drops swept 100 times, each visiting what the
        // storage kept then: both arms' rows, three times `stored` by the end.
        // One sweep visits each entry once.
        #expect(after.sweeps - before.sweeps == 1)
        #expect(after.visits - before.visits <= 3 * stored, "visited \(after.visits - before.visits) of \(stored) entries")
    }

    @Test("A branch left loses its state before it draws again", arguments: [false, true])
    func leftBranchStartsAfresh(sameFrame: Bool) {
        let harness = FlipHarness()
        _ = harness.frame(count: 3, even: true)
        harness.bindings[1]?.wrappedValue = 7
        #expect(harness.frame(count: 3, even: true).lines.contains { $0.contains("row 1: 7") })
        let shown: FrameBuffer
        if sameFrame {
            // Left in one walk and drawn again in the next walk of the same
            // pass, as a correction's walk may.
            harness.storage.beginRenderPass()
            _ = harness.walk(count: 3, even: false)
            harness.storage.beginSceneRender()
            shown = harness.walk(count: 3, even: true)
            harness.storage.endRenderPass()
        } else {
            _ = harness.frame(count: 3, even: false)
            shown = harness.frame(count: 3, even: true)
        }
        #expect(shown.lines.contains { $0.contains("row 1: 0") }, "\(shown.lines)")
    }
}
