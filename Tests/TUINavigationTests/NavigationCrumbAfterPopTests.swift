//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationCrumbAfterPopTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
@testable import TUITestSupport

/// A crumb pressed after the path has shortened under it.
///
/// A crumb is drawn for the path of its frame and pressed later. Two Escapes
/// and the press can be read together, before any frame is drawn, and an app
/// may shorten its path from a task; the crumb then asked for a pop of fewer
/// than no screens, and the app trapped in `Array.removeLast(_:)`.
@MainActor
@Suite("A crumb pressed after the path shortened")
struct NavigationCrumbAfterPopTests {

    private struct Place: Hashable {
        let name: String
    }

    /// Where the test keeps the path.
    private final class Model {
        var path: [Place] = []
    }

    private func stack(_ model: Model) -> some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            Text("root")
                .navigationTitle("Root")
                .navigationDestination(for: Place.self) { place in
                    Text("at \(place.name)").navigationTitle(place.name)
                }
        }
    }

    @Test("A pop of fewer than no screens pops nothing")
    func popOfFewerThanNone() {
        var path: [AnyHashable] = [1]
        let coordinator = NavigationCoordinator()
        coordinator.read = { path }
        coordinator.write = { path = $0 }

        coordinator.pop(-1)
        #expect(path == [1])
        coordinator.pop(0)
        #expect(path == [1])
        coordinator.pop(5)
        #expect(path.isEmpty, "a pop of more than there are still stops at the root")
    }

    @Test("A crumb pressed behind two Escapes, read together, pops nothing more")
    func crumbPressedBehindEscapes() throws {
        let model = Model()
        let harness = InputChainHarness(width: 60, height: 8)
        // One at a time, as a person opens them, so the bar has every name.
        for name in ["Alpha", "Beta", "Gamma"] {
            model.path.append(Place(name: name))
            harness.frame(stack(model))
        }
        let bar = try #require(harness.frame(stack(model)).lines.first?.stripped)
        #expect(bar.contains("Root › Alpha › Beta › Gamma"), "the bar: \(bar)")
        // The crumb that goes back to Beta, the second screen.
        let column = try #require(bar.range(of: "Beta")).lowerBound.utf16Offset(in: bar) + 1

        let escape = KeyEvent(key: .escape)
        harness.batch(
            [
                .key(escape), .key(escape),
                .mouse(MouseEvent(button: .left, phase: .pressed, x: column, y: 0)),
                .mouse(MouseEvent(button: .left, phase: .released, x: column, y: 0)),
            ]
        ) { stack(model) }

        #expect(model.path == [Place(name: "Alpha")], "the two Escapes left one screen, and the crumb takes none")
    }
}
