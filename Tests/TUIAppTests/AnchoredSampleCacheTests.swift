//  🖥️ TUI — A Terminal UI framework for Swift
//  AnchoredSampleCacheTests.swift
//
//  Verifies that caching the 16-row anchored sample on `StackWindowState`
//  avoids rebuilding off-screen prefix rows on append-only growth while still
//  reflecting external state toggles that widen a sampled row.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

@MainActor
@Observable
private final class SampleCacheModel {
    var items: [Int] = Array(0..<300)
    var widenRow3 = false
}

@MainActor
private final class SampleBuildTracker {
    var builtRows: [Int] = []
    func note(_ index: Int) { builtRows.append(index) }
    func reset() { builtRows.removeAll() }
}

private struct SampleTrackedRow: View {
    let index: Int
    let widenRow3: Bool
    let tracker: SampleBuildTracker

    var body: some View {
        tracker.note(index)
        return VStack(alignment: .leading, spacing: 0) {
            if index == 3 && widenRow3 {
                Text("ROW3-WIDENED-TO-TWENTY-SIX")
            } else {
                Text("row \(index)")
            }
            if index.isMultiple(of: 2) {
                Text("extra \(index)")
            }
        }
    }
}

private struct AnchoredSamplePage: View {
    let model: SampleCacheModel
    let tracker: SampleBuildTracker

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(model.items, id: \.self) { index in
                    SampleTrackedRow(index: index, widenRow3: model.widenRow3, tracker: tracker)
                }
            }
        }
        .frame(width: 40, height: 10)
    }
}

/// A row that widens itself, which nothing outside it hears of.
private struct SelfWideningRow: View {
    let index: Int
    @State private var isWide = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(isWide ? "ROW\(index)-WIDENED-TO-TWENTY-SIX" : "row\(index)") { isWide.toggle() }
                .buttonStyle(.plain)
            if index.isMultiple(of: 2) { Text("x") }
        }
    }
}

private struct AnchoredSampleApp: App {
    let model: SampleCacheModel
    let tracker: SampleBuildTracker

    init() {
        self.model = SampleCacheModel()
        self.tracker = SampleBuildTracker()
    }

    init(model: SampleCacheModel, tracker: SampleBuildTracker) {
        self.model = model
        self.tracker = tracker
    }

    var body: some Scene {
        WindowGroup {
            AnchoredSamplePage(model: model, tracker: tracker)
        }
    }
}

@MainActor
@Suite("Anchored LazyVStack 16-row sample caching")
struct AnchoredSampleCacheTests {
    @Test("Append-only growth reuses the 16-row sample instead of rebuilding all 16 off-screen rows")
    func appendReusesSample() {
        let model = SampleCacheModel()
        let tracker = SampleBuildTracker()
        let app = TestApp(AnchoredSampleApp(model: model, tracker: tracker), width: 44, height: 12)
        app.frame(atNanos: 0)
        // Jump to the bottom so rows 0..<16 are off screen and only built by sampling.
        _ = app.send(KeyEvent(key: .end))
        app.frame(atNanos: 16_666_667)
        app.frame(atNanos: 33_333_334)

        tracker.reset()
        model.items.append(300)
        app.frame(atNanos: 50_000_001)

        let prefixBuilt = Set(tracker.builtRows.filter { $0 < 16 })
        // Only the single challenge row (not all 16) should be built on append.
        #expect(prefixBuilt.count <= 2, "expected cached sample to skip prefix rebuilds, built: \(prefixBuilt.sorted())")
    }

    @Test("In-place state toggle widening row 3 invalidates the cached sample and updates width")
    func inPlaceToggleUpdatesMeasuredWidth() {
        let model = SampleCacheModel()
        let tracker = SampleBuildTracker()
        let app = TestApp(AnchoredSampleApp(model: model, tracker: tracker), width: 44, height: 12)
        app.frame(atNanos: 0)
        app.frame(atNanos: 16_666_667)
        #expect(!app.screen.lines.contains { $0.contains("ROW3-WIDENED-TO-TWENTY-SIX") })

        model.widenRow3 = true
        app.frame(atNanos: 33_333_334)
        #expect(app.screen.lines.contains { $0.contains("ROW3-WIDENED-TO-TWENTY-SIX") })
    }

    @Test("A row that widens itself widens the stack, its builder capturing nothing")
    func rowsOwnStateUpdatesMeasuredWidth() throws {
        let app = TestApp(width: 60, height: 12) {
            // As wide as the rows, with a mark after it.
            HStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(0..<300, id: \.self) { SelfWideningRow(index: $0) }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                Text("|")
            }
        }
        let before = try #require(app.screen.location(of: "|")?.x)
        try app.click("row3")
        app.advance(by: .milliseconds(20))
        #expect(app.screen.contains("ROW3-WIDENED-TO-TWENTY-SIX"), "\(app.screen)")
        let after = try #require(app.screen.location(of: "|")?.x)
        #expect(after > before, "\(before), \(after):\n\(app.screen)")
    }
}
