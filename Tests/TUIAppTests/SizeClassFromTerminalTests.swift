//  🖥️ TUI — A Terminal UI framework for Swift
//  SizeClassFromTerminalTests.swift
//
//  The size classes follow the terminal's size: compact under 80 columns, or
//  under 24 rows for the vertical class, regular otherwise, as the terminal is
//  resized, and what an app writes wins. Deviation E6 in `Documentation/SwiftUI
//  parity/Deliberate deviations from SwiftUI.md` (owner, 2026-12-07). A terminal
//  at least 80 × 24 writes nothing, so a resize that crosses neither threshold
//  changes nothing in the environment and costs the render cache nothing more
//  than the resize itself does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// Shows both size classes, as `H:… V:…`.
private struct ClassReader: View {
    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.verticalSizeClass) private var vertical

    var body: some View {
        Text("H:\(Self.name(horizontal)) V:\(Self.name(vertical))")
    }

    static func name(_ sizeClass: UserInterfaceSizeClass?) -> String {
        switch sizeClass {
        case .compact: "compact"
        case .regular: "regular"
        case nil: "none"
        }
    }
}

/// A memoizable reader: equal to every other, so only the environment it reads
/// can make it draw anew.
private struct MemoReader: View, @MainActor Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool { true }
    var body: some View { ClassReader() }
}

/// A page of rows around a reader, for the memo counts.
private struct Page: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MemoReader().equatable()
            ForEach(0..<12, id: \.self) { index in
                Text("Row \(index)")
            }
        }
    }
}

/// A reader as an app, with the scene's own horizontal class, if any.
private struct SceneApp: App {
    let horizontal: UserInterfaceSizeClass?
    init() { self.horizontal = nil }
    init(horizontal: UserInterfaceSizeClass) { self.horizontal = horizontal }
    var body: some Scene {
        WindowGroup { ClassReader() }
            .transformEnvironment(\.horizontalSizeClass) { if let horizontal { $0 = horizontal } }
    }
}

@MainActor
@Suite("The size classes follow the terminal's size")
struct SizeClassFromTerminalTests {
    private func shown(width: Int, height: Int) -> String {
        let app = TestApp(width: width, height: height) { ClassReader() }
        return app.screen.line(containing: "H:")?.trimmingTrailingSpaces ?? app.screen.text
    }

    @Test("Compact under 80 columns or 24 rows, regular from there", arguments: [
        (100, 40, "H:regular V:regular"),
        (80, 24, "H:regular V:regular"),
        (79, 24, "H:compact V:regular"),
        (80, 23, "H:regular V:compact"),
        (40, 12, "H:compact V:compact"),
    ])
    func thresholds(width: Int, height: Int, expected: String) {
        #expect(shown(width: width, height: height) == expected, "at \(width) × \(height)")
    }

    @Test("The classes follow the terminal as it is resized, there and back")
    func followsResizes() {
        let app = TestApp(width: 100, height: 30) { MemoReader().equatable() }
        #expect(app.screen.contains("H:regular V:regular"))
        app.resize(width: 60, height: 30)
        #expect(app.screen.contains("H:compact V:regular"), "narrowed: \(app.screen)")
        app.resize(width: 60, height: 20)
        #expect(app.screen.contains("H:compact V:compact"), "and shortened: \(app.screen)")
        app.resize(width: 100, height: 30)
        #expect(app.screen.contains("H:regular V:regular"), "and back: \(app.screen)")
    }

    @Test("A class a view writes wins over the terminal's")
    func viewWriteWins() {
        let small = TestApp(width: 40, height: 12) {
            ClassReader()
                .environment(\.horizontalSizeClass, .regular)
                .environment(\.verticalSizeClass, .regular)
        }
        #expect(small.screen.contains("H:regular V:regular"), "\(small.screen)")
        let large = TestApp(width: 100, height: 30) {
            ClassReader().environment(\.horizontalSizeClass, .compact)
        }
        #expect(large.screen.contains("H:compact V:regular"), "\(large.screen)")
    }

    @Test("A class a scene writes wins over the terminal's, through a resize")
    func sceneWriteWins() {
        let app = TestApp(SceneApp(horizontal: .regular), width: 40, height: 30)
        #expect(app.screen.contains("H:regular V:regular"), "\(app.screen)")
        app.resize(width: 30, height: 30)
        #expect(app.screen.contains("H:regular V:regular"), "\(app.screen)")
    }

    @Test("A terminal at least 80 × 24 writes nothing into the environment", arguments: [
        (80, 24, 0), (200, 60, 0), (79, 24, 1), (80, 23, 1), (10, 5, 2),
    ])
    func writesOnlyCompact(width: Int, height: Int, written: Int) {
        let environment = EnvironmentValues(sizeClassesOfTerminalWidth: width, height: height)
        #expect(environment.storedValues.count == written)
    }

    @Test("The run loop's root environment is the same either side of a resize that crosses no threshold")
    func rootEnvironmentUnchangedByAResizeThatCrossesNothing() {
        let loop = RenderLoopHarness().loop(SceneApp())
        let before = loop.buildEnvironment(terminalWidth: 120, terminalHeight: 40)
        let after = loop.buildEnvironment(terminalWidth: 90, terminalHeight: 30)
        #expect(Set(before.storedValues.keys) == Set(after.storedValues.keys))
        #expect(before.horizontalSizeClass == .regular && after.horizontalSizeClass == .regular)
        let narrowed = loop.buildEnvironment(terminalWidth: 70, terminalHeight: 30)
        #expect(narrowed.horizontalSizeClass == .compact)
        #expect(Set(narrowed.storedValues.keys).count == Set(before.storedValues.keys).count + 1)
    }

    /// The same page twice: once with the classes the terminal gives, once
    /// with them pinned by a write of the same shape, so neither can move.
    /// Across a resize that crosses no threshold, the two count the same
    /// hits and misses: following the terminal costs nothing there.
    @Test("A resize that crosses no threshold costs the memos nothing more than a pinned class does")
    func nonCrossingResizeCostsNothing() {
        func counts(pinned: Bool) -> (steady: RenderCache.Stats, resized: RenderCache.Stats, screen: TestScreen) {
            let app = TestApp(width: 120, height: 40) {
                Page().transformEnvironment(\.horizontalSizeClass) { if pinned { $0 = .regular } }
            }
            _ = app.screen
            let cache = app.headless.renderCache
            let beforeSteady = cache.stats
            app.advance(by: .milliseconds(100))
            let steady = cache.stats.delta(since: beforeSteady)
            let beforeResize = cache.stats
            app.resize(width: 90, height: 30)
            _ = app.screen
            return (steady, cache.stats.delta(since: beforeResize), app.screen)
        }
        let derived = counts(pinned: false)
        let pinned = counts(pinned: true)
        #expect(derived.steady == pinned.steady, "a steady frame")
        #expect(derived.resized == pinned.resized, "the resize and its frames")
        #expect(derived.resized.hits > 0 || derived.resized.misses > 0, "the resize drew")
        #expect(derived.screen == pinned.screen)
    }
}

private extension String {
    var trimmingTrailingSpaces: String {
        var copy = self
        while copy.last == " " { copy.removeLast() }
        return copy
    }
}
