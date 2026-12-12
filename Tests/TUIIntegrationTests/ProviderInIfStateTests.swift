//  🖥️ TUI — A Terminal UI framework for Swift
//  ProviderInIfStateTests.swift
//
//  An `if` that goes false takes its views' `@State` with it, as SwiftUI's
//  does, whatever it held: one view, or structure that hands its members to
//  the stack — a `Group`, a `ForEach`, an `if`/`else`, a view whose modifier
//  is built as one (`.border()`), and any of them with a transition written
//  on it, which is put round each member. That structure took another route
//  through the `if` than one view does, and on it the `if` dropped nothing:
//  under a container that keeps its subtree's state, a lazy stack, a member
//  shown again came back with the state it had when it went.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIAppTestSupport
import TUIEffects
@testable import TUITestSupport

/// Observed: a body's read of a class nothing tracks stays as it was drawn,
/// as in SwiftUI (`PlainMemoCorrectnessTests.untrackedRead`).
@MainActor
@Observable
private final class Showing {
    var isShown = true
}

/// A button that counts its presses in its own `@State`, and shows the count
/// after its name.
private struct Counter: View {
    let name: String
    @State private var count = 0
    var body: some View {
        Button("\(name) \(count)") { count += 1 }
    }
}

/// What the `if` holds.
enum HeldStructure: String, CaseIterable, Sendable {
    /// One view: the control.
    case plain
    /// `Group { a; b }`.
    case group
    /// `ForEach` of two rows.
    case loop
    /// `if c { a } else { b }`, the true branch taken.
    case conditional
    /// `a.border()`: `.border()` is an `if`/`else` of its own.
    case bordered

    /// The members that each count a press, in focus order.
    var names: [String] {
        switch self {
        case .plain, .conditional, .bordered: ["a"]
        case .group, .loop: ["a", "b"]
        }
    }
}

/// The container the `if` stands in.
enum IfContainer: String, CaseIterable, Sendable {
    /// A stack, whose pass's end drops what was not drawn.
    case stack
    /// A lazy stack, which keeps its subtree's state while rows are windowed
    /// out: what the `if` drops is all that goes.
    case lazy
}

/// One shape the `if` holds: the structure, with a transition written on it
/// or not.
struct HeldShape: CustomTestStringConvertible, Sendable {
    let structure: HeldStructure
    let transitioned: Bool

    var testDescription: String { structure.rawValue + (transitioned ? ".transition(.opacity)" : "") }

    static let all: [Self] = HeldStructure.allCases.flatMap {
        [Self(structure: $0, transitioned: false), Self(structure: $0, transitioned: true)]
    }
}

/// `held` in an `if`, in `container`. Generic over what the `if` holds, so
/// that the `if` holds exactly that type: a `switch` in a builder would put a
/// conditional round even the plain view.
private struct InIf<Held: View>: View {
    let showing: Showing
    let container: IfContainer
    let held: Held

    var body: some View {
        switch container {
        case .stack:
            VStack(alignment: .leading, spacing: 0) {
                if showing.isShown { held }
                Text("----")
            }
        case .lazy:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if showing.isShown { held }
                    ForEach(0..<30, id: \.self) { Text("filler \($0)") }
                }
            }
        }
    }
}

/// How the `if` is hidden and shown again.
private enum Round {
    /// With no animation.
    case unanimated
    /// Under an animation, which plays the removal out before it is shown
    /// again.
    case animated
    /// Under an animation, shown again half-way through the removal.
    case midRemoval
}

/// An `if`/`else` written as one expression, the true branch taken.
@MainActor @ViewBuilder
private func either(_ condition: Bool) -> some View {
    if condition { Counter(name: "a") } else { Counter(name: "never") }
}

@MainActor
@Suite("A view an `if` removes loses its @State, whatever structure the `if` held")
struct ProviderInIfStateTests {
    private func screen(_ frame: FrameBuffer) -> String {
        frame.lines.map(\.stripped).joined(separator: "\n")
    }

    /// Plays `round` on `shape` in `container`.
    private func play(_ shape: HeldShape, in container: IfContainer, _ round: Round) {
        switch (shape.structure, shape.transitioned) {
        case (.plain, false): play(Counter(name: "a"), shape, container, round)
        case (.plain, true): play(Counter(name: "a").transition(.opacity), shape, container, round)
        case (.group, false): play(Group { Counter(name: "a"); Counter(name: "b") }, shape, container, round)
        case (.group, true):
            play(Group { Counter(name: "a"); Counter(name: "b") }.transition(.opacity), shape, container, round)
        case (.loop, false): play(ForEach(["a", "b"], id: \.self) { Counter(name: $0) }, shape, container, round)
        case (.loop, true):
            play(
                ForEach(["a", "b"], id: \.self) { Counter(name: $0) }.transition(.opacity), shape, container, round)
        case (.conditional, false): play(either(true), shape, container, round)
        case (.conditional, true): play(either(true).transition(.opacity), shape, container, round)
        case (.bordered, false): play(Counter(name: "a").border(), shape, container, round)
        case (.bordered, true): play(Counter(name: "a").border().transition(.opacity), shape, container, round)
        }
    }

    /// Presses every member's counter once, hides the `if` and shows it again
    /// as `round` says, and expects every member back at 0.
    private func play<Held: View>(_ held: Held, _ shape: HeldShape, _ container: IfContainer, _ round: Round) {
        let showing = Showing()
        let build = { InIf(showing: showing, container: container, held: held) }
        let harness = InputChainHarness(width: 30, height: 10) { $0.canAnimate = round != .unanimated }
        var keys: [KeyEvent] = []
        for index in shape.structure.names.indices {
            if index > 0 { keys.append(.init(key: .tab)) }
            keys.append(.init(key: .enter))
        }
        harness.play(keys, build)
        let pressed = screen(harness.frame(build()))
        for name in shape.structure.names {
            #expect(pressed.contains("\(name) 1"), "precondition: \(name) counted its press: \(pressed)")
        }

        if round != .unanimated { harness.transaction = Transaction(animation: .linear(duration: 1)) }
        showing.isShown = false
        harness.frame(build())
        harness.now += 500_000_000
        harness.frame(build())
        if round != .midRemoval {
            harness.now += 1_000_000_000
            harness.frame(build())
            harness.frame(build())
        }
        showing.isShown = true
        harness.frame(build())
        harness.now += 1_100_000_000
        let again = screen(harness.frame(build()))
        for name in shape.structure.names {
            #expect(again.contains("\(name) 0"), "\(name) came back with its state: \(again)")
        }
    }

    @Test(
        "Unanimated: hidden and shown again, every member is back afresh",
        arguments: HeldShape.all, IfContainer.allCases)
    func unanimated(shape: HeldShape, container: IfContainer) {
        play(shape, in: container, .unanimated)
    }

    /// Hidden under an animation, which plays its removal out: the state goes
    /// with the view, as on the frame it is removed with no animation, and the
    /// view shown once the removal has finished is a new one.
    @Test(
        "Animated: hidden, the removal played out, and shown again, every member is back afresh",
        arguments: HeldShape.all, IfContainer.allCases)
    func animated(shape: HeldShape, container: IfContainer) {
        play(shape, in: container, .animated)
    }

    /// Shown again half-way through its removal: the view that comes back is
    /// still a new one, as where the `if` holds one plain view.
    @Test(
        "Animated: shown again while the removal plays, every member is back afresh",
        arguments: HeldShape.all, IfContainer.allCases)
    func returnedMidRemoval(shape: HeldShape, container: IfContainer) {
        play(shape, in: container, .midRemoval)
    }
}
