//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonActionMeasureKeyTests.swift
//
//  A button's measure was keyed by its action too: the measure memo hashes a
//  view's bytes, and a closure's are its function and its context, a fresh
//  allocation each time the body that makes the button runs. So a stack that
//  measured a line of buttons for its own size and again under the height it
//  dealt the line missed at every button the second time, whose line's body had
//  run again in between, and measured it afresh (H-99c,
//  `controls/buttons-200-live`). An action never changes a button's size,
//  and SwiftUI does not compare one either: the measure key leaves it out, and
//  the draw, which nothing serves, still registers the action it was given.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// What a press reached, and a word a closure captures beside it, so the
/// closure has a context of its own: a fresh allocation per closure made.
@MainActor
private final class Presses {
    var log: [String] = []
}

/// A button whose action logs `word`: each call makes a new closure, with a
/// context of its own, as a body that runs again makes its buttons.
@MainActor
private func loggingButton(_ presses: Presses, _ word: String, titled: Bool) -> AnyView {
    titled
        ? AnyView(Button("Save") { presses.log.append(word) })
        : AnyView(Button { presses.log.append(word) } label: { Text(verbatim: "Save") })
}

/// A view whose closures are all actions, one of them optional, beside a
/// word that sizes it.
private struct Actions: View, _SizedWithoutItsActions {
    let word: String
    let press: () -> Void
    let release: (() -> Void)?
    var body: some View { Text(verbatim: word) }
}

/// The same fields in a view that has not said its closures are actions.
private struct Closures: View {
    let word: String
    let press: () -> Void
    let release: (() -> Void)?
    var body: some View { Text(verbatim: word) }
}

@MainActor
@Suite("A button's measure is not keyed by its action")
struct ButtonActionMeasureKeyTests {
    /// The rule, on a view of the test's own: a measure's hash leaves out the
    /// closures of a type that declares them actions, and no other hash does.
    @Test("A measure's hash leaves out an action, an optional one too; no other hash does")
    func measureHashLeavesOutActions() {
        let plans = ValueHashPlans()
        let presses = Presses()
        let first = Actions(word: "Save", press: { presses.log.append("a") }, release: { presses.log.append("a") })
        let second = Actions(word: "Save", press: { presses.log.append("b") }, release: nil)
        let other = Actions(word: "Open", press: first.press, release: first.release)
        #expect(plans.plan(for: Actions.self).stepDescriptions.contains { $0.hasSuffix("action of 16 bytes") })
        #expect(
            viewValueHash(first, plans: plans, leavingOutActions: true)
                == viewValueHash(second, plans: plans, leavingOutActions: true))
        #expect(viewValueHash(first, plans: plans) != viewValueHash(second, plans: plans))
        #expect(
            viewValueHash(first, plans: plans, leavingOutActions: true)
                != viewValueHash(other, plans: plans, leavingOutActions: true))
        // Undeclared, a closure is a closure, a measure's or not.
        let closures = Closures(word: "Save", press: first.press, release: nil)
        let renewed = Closures(word: "Save", press: second.press, release: nil)
        #expect(
            viewValueHash(closures, plans: plans, leavingOutActions: true)
                != viewValueHash(renewed, plans: plans, leavingOutActions: true))
    }

    /// The count the change removes: the second measure of an equal button,
    /// made again with a closure of its own, was a miss.
    @Test("A button made again with a new action is served the size the last one measured", arguments: [true, false])
    func servedAcrossActions(titled: Bool) throws {
        let presses = Presses()
        let context = probeMemoisedContext(width: 40)
        let cache = try #require(context.renderCache)
        cache.beginRenderPass()
        let first = measureChild(loggingButton(presses, "a", titled: titled), proposal: .unspecified, context: context)
        let before = cache.measureMemoTotals
        let second = measureChild(loggingButton(presses, "b", titled: titled), proposal: .unspecified, context: context)
        #expect(second == first)
        #expect(cache.measureMemoTotals.misses == before.misses)
        #expect(cache.measureMemoTotals.hits == before.hits + 1)
    }

    /// The size is served; the press is not. Measured with one action and
    /// drawn with another in one pass, a press calls the one drawn.
    @Test("Measured with one action and drawn with another, a press calls the drawn one", arguments: [true, false])
    func drawnActionRuns(titled: Bool) throws {
        let presses = Presses()
        let context = probeMemoisedContext(width: 40)
        let cache = try #require(context.renderCache)
        let manager = try #require(context.environment.focusManager)
        manager.beginRenderPass()
        cache.beginRenderPass()
        _ = measureChild(loggingButton(presses, "measured", titled: titled), proposal: .unspecified, context: context)
        let before = cache.measureMemoTotals
        let drawn = loggingButton(presses, "drawn", titled: titled)
        _ = measureChild(drawn, proposal: .unspecified, context: context)
        #expect(cache.measureMemoTotals.misses == before.misses)
        _ = renderToScreen(drawn, context: context)
        manager.endRenderPass()
        #expect(manager.dispatchKeyEvent(KeyEvent(key: .enter)))
        #expect(presses.log == ["drawn"])
    }

    /// From one frame to the next, as an app's state moves what its buttons
    /// do: each frame's press calls that frame's action, though its second
    /// measure is served.
    @Test("Each frame's press calls that frame's action, its size served", arguments: [true, false])
    func eachFrameItsAction(titled: Bool) throws {
        let presses = Presses()
        let context = probeMemoisedContext(width: 40)
        let cache = try #require(context.renderCache)
        let manager = try #require(context.environment.focusManager)
        for frame in ["one", "two", "three"] {
            manager.beginRenderPass()
            cache.beginRenderPass()
            _ = measureChild(loggingButton(presses, frame, titled: titled), proposal: .unspecified, context: context)
            let before = cache.measureMemoTotals
            let drawn = loggingButton(presses, frame, titled: titled)
            _ = measureChild(drawn, proposal: .unspecified, context: context)
            #expect(cache.measureMemoTotals.misses == before.misses, "frame \(frame)")
            _ = renderToScreen(drawn, context: context)
            manager.endRenderPass()
            #expect(manager.dispatchKeyEvent(KeyEvent(key: .enter)))
        }
        #expect(presses.log == ["one", "two", "three"])
    }
}
