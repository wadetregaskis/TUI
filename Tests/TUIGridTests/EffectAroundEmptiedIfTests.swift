//  🖥️ TUI — A Terminal UI framework for Swift
//  EffectAroundEmptiedIfTests.swift
//
//  An effect modifier written round an `if` without an `else` — on the
//  `Group` that holds it — keeps what it tracks when the `if` empties. The
//  `if` shares the modifier's identity, and dropped the state of the view it
//  held by everything at that identity and below: the value an `onChange(of:)`
//  compares against and the id a `task(id:)` last saw went with it. So the
//  change that emptied the `if` was taken for a first sight, or the one after
//  it was, and a task kept running for an id that had changed, or started
//  again for one that had not. An `AnyView` whose content changes type drops
//  the same way.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Effect modifiers round an if that empties")
struct EffectAroundEmptiedIfTests {

    @MainActor final class Counter {
        var value = 0
        func bump() { value += 1 }
    }

    /// The changes an `onChange(of:)` reported, in order.
    @MainActor final class Changes {
        var seen: [String] = []
        func note(_ old: Bool, _ new: Bool) { seen.append("\(old) to \(new)") }
    }

    /// A context whose state and lifecycle persist across frames, as the run
    /// loop's do.
    private func makeContext() -> RenderContext {
        makeRenderContext(width: 40, height: 12)
    }

    /// Renders `view` as one frame, bracketed as the run loop brackets a
    /// frame, letting the tasks it started finish. The state storage's pass
    /// too: it is what claims the `onChange` slots afresh for each frame, and
    /// what prunes the state the frame did not mark.
    private func draw<V: View>(_ view: V, context: RenderContext) async {
        let storage = context.environment.stateStorage!
        let lifecycle = context.environment.lifecycle!
        storage.beginRenderPass()
        lifecycle.beginRenderPass()
        _ = renderToBuffer(view, context: context)
        lifecycle.endRenderPass()
        storage.endRenderPass()
        await finishStartedTasks(of: lifecycle)
    }

    // MARK: - Taken apart by a stack

    @Test("An .onChange round an if in a stack runs for the change that empties the if")
    func onChangeSeesTheEmptyingChange() async {
        let changes = Changes()
        let context = makeContext()
        func frame(_ shown: Bool) async {
            await draw(
                VStack {
                    Group { if shown { Text("x") } }
                        .onChange(of: shown) { old, new in changes.note(old, new) }
                }, context: context)
        }
        await frame(true)
        await frame(true)
        #expect(changes.seen.isEmpty)
        await frame(false)
        #expect(changes.seen == ["true to false"])
        await frame(true)
        #expect(changes.seen == ["true to false", "false to true"])
    }

    @Test("A .task(id:) round an if in a stack starts again for an id that changes as the if empties")
    func taskRestartsForAnIDChangedWithTheEmptying() async {
        let starts = Counter()
        let context = makeContext()
        func frame(_ shown: Bool, id: Int) async {
            await draw(
                VStack {
                    Group { if shown { Text("x") } }
                        .task(id: id) { starts.bump() }
                }, context: context)
        }
        await frame(true, id: 1)
        #expect(starts.value == 1)
        await frame(false, id: 2)
        #expect(starts.value == 2, "the task for the new id")
    }

    @Test("A .task(id:) round an if in a stack does not start again when the if empties and the id stays")
    func taskKeepsRunningThroughTheEmptying() async {
        let starts = Counter()
        let context = makeContext()
        func frame(_ shown: Bool, id: Int) async {
            await draw(
                VStack {
                    Group { if shown { Text("x") } }
                        .task(id: id) { starts.bump() }
                }, context: context)
        }
        await frame(true, id: 1)
        await frame(true, id: 2)
        #expect(starts.value == 2, "once for each id")
        await frame(false, id: 2)
        await frame(false, id: 2)
        #expect(starts.value == 2, "the id did not change")
    }

    @Test("An .onChange round an AnyView in a stack runs for the change that swaps the AnyView's content")
    func onChangeSeesTheChangeThatSwapsErasedContent() async {
        let changes = Changes()
        let context = makeContext()
        func frame(_ wide: Bool) async {
            let erased =
                wide
                ? AnyView(Group { Text("a"); Text("b"); Text("c") })
                : AnyView(Group { Text("a"); Text("b") })
            await draw(
                VStack {
                    erased.onChange(of: wide) { old, new in changes.note(old, new) }
                }, context: context)
        }
        await frame(false)
        await frame(true)
        #expect(changes.seen == ["false to true"])
    }

    // MARK: - Drawn whole

    @Test("An .onChange round an if drawn whole runs for the change after the one that empties the if")
    func onChangeDrawnWholeSeesTheNextChange() async {
        let changes = Changes()
        let context = makeContext()
        func frame(_ shown: Bool) async {
            await draw(
                Group { if shown { Text("x") } }
                    .onChange(of: shown) { old, new in changes.note(old, new) }
                    .padding(), context: context)
        }
        await frame(true)
        await frame(false)
        #expect(changes.seen == ["true to false"])
        await frame(true)
        #expect(changes.seen == ["true to false", "false to true"])
    }

    @Test("A .task(id:) round an if drawn whole does not start again on the frame after the if empties")
    func taskDrawnWholeKeepsRunningThroughTheEmptying() async {
        let starts = Counter()
        let context = makeContext()
        func frame(_ shown: Bool, id: Int) async {
            await draw(
                Group { if shown { Text("x") } }
                    .task(id: id) { starts.bump() }
                    .padding(), context: context)
        }
        await frame(true, id: 1)
        await frame(true, id: 2)
        #expect(starts.value == 2, "once for each id")
        await frame(false, id: 2)
        await frame(false, id: 2)
        #expect(starts.value == 2, "the id did not change")
    }
}
