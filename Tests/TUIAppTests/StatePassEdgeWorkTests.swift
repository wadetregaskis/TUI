//  🖥️ TUI — A Terminal UI framework for Swift
//  StatePassEdgeWorkTests.swift
//
//  What the state storage does at a pass's edges, counted: an `onChange` or
//  an `onPreferenceChange` whose value did not change leaves the end-of-pass
//  prune nothing to walk (`PruneWitness`), where re-storing the same value
//  under its key counted as a store and made every frame of a page holding
//  one walk every value (hunt 11-20, VIEWS-5).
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
}
