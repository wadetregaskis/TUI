//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationTrailAfterJumpTests.swift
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

/// The bar's trail after the path is replaced, not walked.
///
/// The names in the middle of the trail were kept by depth, and dropped only
/// when the screen on top reported another name at its own depth. A path set
/// in one go (a search result, a deep link) kept the names of the screens the
/// last visit had at those depths: after Inbox › Work › Budget and a return to
/// the root, `[home, holiday]` drew Inbox › Work › Holiday, and its Work crumb
/// went to Home.
@MainActor
@Suite("The navigation trail after a jump")
struct NavigationTrailAfterJumpTests {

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
                .navigationTitle("Inbox")
                .navigationDestination(for: Place.self) { place in
                    Text("at \(place.name)").navigationTitle(place.name)
                }
        }
    }

    /// The bar's row after a frame of `model`'s stack.
    private func bar(_ harness: InputChainHarness, _ model: Model) -> String {
        harness.frame(stack(model)).lines.first?.stripped ?? ""
    }

    @Test("A jump from the root names no screen of the last visit")
    func jumpFromTheRoot() {
        let model = Model()
        let harness = InputChainHarness(width: 60, height: 8)
        model.path = [Place(name: "Work")]
        _ = bar(harness, model)
        model.path.append(Place(name: "Budget"))
        #expect(bar(harness, model).contains("Inbox › Work › Budget"))
        model.path = []
        _ = bar(harness, model)

        model.path = [Place(name: "Home"), Place(name: "Holiday")]
        let jumped = bar(harness, model)
        #expect(!jumped.contains("Work"), "the trail names a screen that is not on the path: \(jumped)")
        #expect(jumped.contains("Inbox") && jumped.contains("Holiday"), "\(jumped)")
    }

    @Test("A path replaced at the same depth names none of the old screens")
    func replacedAtTheSameDepth() {
        let model = Model()
        let harness = InputChainHarness(width: 70, height: 8)
        for name in ["Work", "Budget", "Quarter"] {
            model.path.append(Place(name: name))
            _ = bar(harness, model)
        }
        #expect(bar(harness, model).contains("Inbox › Work › Budget › Quarter"))

        model.path = [Place(name: "Home"), Place(name: "Holiday"), Place(name: "Spain")]
        let jumped = bar(harness, model)
        #expect(!jumped.contains("Work") && !jumped.contains("Budget"), "\(jumped)")
        #expect(jumped.contains("Spain"), "\(jumped)")
    }

    @Test("A path that stands keeps its middle names, and a pop keeps those below it")
    func standingPathKeepsItsNames() {
        let model = Model()
        let harness = InputChainHarness(width: 70, height: 8)
        for name in ["Work", "Budget", "Quarter"] {
            model.path.append(Place(name: name))
            _ = bar(harness, model)
        }
        for _ in 0..<3 {
            #expect(bar(harness, model).contains("Inbox › Work › Budget › Quarter"))
        }
        model.path.removeLast()
        #expect(bar(harness, model).contains("Inbox › Work › Budget"))
        model.path.append(Place(name: "Notes"))
        #expect(bar(harness, model).contains("Inbox › Work › Budget › Notes"))
    }
}
