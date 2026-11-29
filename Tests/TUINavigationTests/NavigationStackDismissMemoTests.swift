//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationStackDismissMemoTests.swift
//
//  A pushed screen's `\.dismiss` goes back a screen, and is the same action
//  on every frame: made afresh on every render, it differed from the last on
//  every frame, and every composite of the app's own in a still pushed
//  screen, keyed by its environment's stamp, ran its body again on every
//  frame (FILEPANEL-MEMO, 2026-11-29).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUINavigation
import TUITesting
@testable import TUITestSupport

/// How often the pushed screen's `body` ran.
@MainActor
private final class BodyCount {
    var bodies = 0
}

/// A composite of the app's own, which the plain memo keys by its fields and
/// its environment's stamp, counting its bodies.
private struct PushedScreen: View {
    let count: BodyCount

    var body: some View {
        count.bodies += 1
        return Text("pushed")
    }
}

/// A stack with one screen pushed over its root from the start.
private struct PushedApp: App {
    let count: BodyCount

    init() { self.init(count: BodyCount()) }

    init(count: BodyCount) { self.count = count }

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: .constant([1])) {
                Text("root").navigationDestination(for: Int.self) { _ in PushedScreen(count: count) }
            }
        }
    }
}

/// A pushed screen whose button dismisses it.
private struct DismissingScreen: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button("leave") { dismiss() }
    }
}

@MainActor
@Suite("A pushed screen's dismiss action and the memos")
struct NavigationStackDismissMemoTests {
    private static let frame: Int64 = 16_666_667

    @Test("A composite in a still pushed screen is served: its dismiss action is the same every frame")
    func aPushedScreenIsServed() {
        let count = BodyCount()
        let headless = TestApp(PushedApp(count: count), width: 30, height: 8)
        headless.frame(atNanos: 0)
        headless.frame(atNanos: Self.frame)
        #expect(headless.screen.contains("pushed"), "\(headless.screen)")
        let settled = count.bodies
        for index in 2...4 { headless.frame(atNanos: Int64(index) * Self.frame) }
        #expect(count.bodies == settled, "the pushed screen ran its body \(count.bodies - settled) more times")
    }

    /// The box holds the coordinator weakly: going back still pops.
    @Test("The pushed screen's dismiss still goes back")
    func dismissGoesBack() throws {
        var path = [1]
        let binding = Binding(get: { path }, set: { path = $0 })
        let headless = TestApp(width: 30, height: 8) {
            NavigationStack(path: binding) {
                Text("root").navigationDestination(for: Int.self) { _ in DismissingScreen() }
            }
        }
        headless.advance(by: .zero)
        let button = try #require(headless.screen.location(of: "leave"), "\(headless.screen)")
        headless.click(at: button)
        #expect(path.isEmpty, "\(path)")
    }
}
