//  🖥️ TUI — A Terminal UI framework for Swift
//  ListButtonRowWorkTests.swift
//
//  What a `List` pays, a frame, for the separator guides of rows that hold a
//  button: nothing. A button reports its text baselines and no other guide, so
//  a row whose only view that may hold a guide is a button is answered from
//  its type when the list asks for `.listRowSeparatorLeading` and
//  `.listRowSeparatorTrailing`, and the row memo keeps its saving: a row it
//  serves is not built. Counted in rows built by the `ForEach` content
//  closure, deterministically.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("A list builds no row of a button for its separator guides", .rendersEnglishUI)
struct ListButtonRowWorkTests {

    /// Counts across frames. A class, not `@State`, so counting does not
    /// invalidate the rows being counted.
    final class Counter {
        var builds = 0
    }

    /// An item, `Equatable` so the row memo serves its row.
    struct Item: Identifiable, Equatable {
        let id: Int
    }

    /// The row, counted as it is built: a name, and a button beside it.
    static func row(_ item: Item, counter: Counter) -> some View {
        counter.builds += 1
        return HStack {
            Text("item \(item.id)")
            Button("Open") {}
        }
    }

    /// Frames through one state store and one render cache, each bracketed in
    /// the pass lifecycle the run loop brackets it in, so the row memo serves
    /// a steady frame as it would in the app.
    @MainActor
    final class Frames {
        let tui = TUIContext()
        var env = EnvironmentValues()
        let counter: Counter

        init(counter: Counter) {
            self.counter = counter
            env.focusManager = FocusManager()
            env.applyRuntimeServices(from: tui)
        }

        /// Renders one frame and returns how many rows it built and how many
        /// item rows it drew.
        func frame(_ view: some View) -> (builds: Int, drawn: Int) {
            let before = counter.builds
            tui.stateStorage.beginRenderPass()
            env.focusManager?.beginRenderPass()
            let context = RenderContext(
                availableWidth: 60, availableHeight: 24, environment: env, tuiContext: tui)
            context.renderCache?.beginRenderPass()
            let buffer = renderToBuffer(view, context: context)
            env.focusManager?.endRenderPass()
            tui.stateStorage.endRenderPass()
            context.renderCache?.removeInactive()
            let drawn = buffer.lines.filter { $0.stripped.contains("item ") }.count
            return (counter.builds - before, drawn)
        }

        /// The third frame: the first two fill the caches and settle focus.
        func steadyFrame(_ view: some View) -> (builds: Int, drawn: Int) {
            _ = frame(view)
            _ = frame(view)
            return frame(view)
        }
    }

    /// Each visible row was built three times a frame after the memo had
    /// served it: once to read its separator guides off it, and once for each
    /// of the two guides, asked of the memo.
    @Test(
        "A steady frame builds no row holding a button, in a list of the loop alone or of rows beside it",
        arguments: [false, true])
    func steadyFrameBuildsNoRow(mixed: Bool) {
        let counter = Counter()
        let items = (0..<100).map(Item.init)
        let frames = Frames(counter: counter)
        let cost =
            mixed
            ? frames.steadyFrame(
                List {
                    Text("All items")
                    ForEach(items) { Self.row($0, counter: counter) }
                })
            : frames.steadyFrame(
                List {
                    ForEach(items) { Self.row($0, counter: counter) }
                })
        #expect(cost.drawn > 0, "the list drew its rows")
        #expect(cost.builds == 0, "built \(cost.builds) rows for \(cost.drawn) drawn")
    }
}
